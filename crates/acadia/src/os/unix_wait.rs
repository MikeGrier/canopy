// Copyright (c) Michael Grier.

//! Bounded Unix lock waits: one kernel waiter for every process-local set of callers on a lock.

mod protocol;

use std::collections::HashMap;
use std::path::{Path, PathBuf};
#[cfg(all(target_os = "linux", feature = "model-trace"))]
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, OnceLock, PoisonError, Weak};
use std::time::Instant;

use crate::{LockMode, LockSpan, VfsError, VfsErrorKind, VfsLock, VfsResult};

use self::protocol::State;

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct LockKey {
    path: PathBuf,
    mode: LockMode,
    span: LockSpan,
}

type Registry = Mutex<HashMap<LockKey, Weak<WaitQueue>>>;
type Grant = Box<dyn VfsLock>;

static QUEUES: OnceLock<Registry> = OnceLock::new();

struct WaitQueue {
    key: LockKey,
    state: Mutex<State<Grant, Instant, VfsError>>,
    changed: Condvar,
    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    trace: Mutex<QueueTrace>,
    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    mechanism: Mutex<MechanismTrace>,
}

#[cfg(all(target_os = "linux", feature = "model-trace"))]
static QUEUE_TRACES: OnceLock<
    Mutex<HashMap<LockKey, Weak<Mutex<crate::model_trace::QueueRecords>>>>,
> = OnceLock::new();
#[cfg(all(target_os = "linux", feature = "model-trace"))]
static NEXT_QUEUE_PROC: AtomicU64 = AtomicU64::new(0);

#[cfg(all(target_os = "linux", feature = "model-trace"))]
#[derive(Default)]
struct MechanismTrace {
    sink: Option<crate::model_trace::WaiterQueueTrace>,
    origin: Option<Instant>,
    ids: HashMap<u64, u64>,
    started: bool,
    due: Option<u64>,
}

#[cfg(all(target_os = "linux", feature = "model-trace"))]
struct QueueGuard {
    queue: Arc<WaitQueue>,
    id: u64,
    proc: u64,
    inner: Option<Grant>,
}

#[cfg(all(target_os = "linux", feature = "model-trace"))]
impl std::fmt::Debug for QueueGuard {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("QueueGuard")
            .field("proc", &self.proc)
            .finish()
    }
}

#[cfg(all(target_os = "linux", feature = "model-trace"))]
impl VfsLock for QueueGuard {}

#[cfg(all(target_os = "linux", feature = "model-trace"))]
impl Drop for QueueGuard {
    fn drop(&mut self) {
        let state = lock(&self.queue.state);
        drop(self.inner.take());
        self.queue.mechanism_event(
            crate::model_trace::QueueAction::Release,
            Some(self.id),
            &state,
        );
        lock(&self.queue.mechanism).ids.remove(&self.id);
    }
}

#[cfg(all(target_os = "linux", feature = "model-trace"))]
#[derive(Default)]
struct QueueTrace {
    entry: Option<Arc<super::trace::Entry>>,
    ids: HashMap<u64, u64>,
    expired: Option<u64>,
    stray: bool,
}

fn queues() -> &'static Registry {
    QUEUES.get_or_init(|| Mutex::new(HashMap::new()))
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

fn queue_for(key: LockKey) -> Arc<WaitQueue> {
    let mut queues = lock(queues());
    queues.retain(|_, queue| queue.strong_count() > 0);
    if let Some(queue) = queues.get(&key).and_then(Weak::upgrade) {
        return queue;
    }
    let queue = Arc::new(WaitQueue {
        key,
        state: Mutex::new(State::new()),
        changed: Condvar::new(),
        #[cfg(all(target_os = "linux", feature = "model-trace"))]
        trace: Mutex::new(QueueTrace::default()),
        #[cfg(all(target_os = "linux", feature = "model-trace"))]
        mechanism: Mutex::new(MechanismTrace::default()),
    });
    queues.insert(queue.key.clone(), Arc::downgrade(&queue));
    queue
}

#[cfg(all(target_os = "linux", feature = "model-trace"))]
pub(super) fn trace_queue(
    path: &Path,
    mode: LockMode,
    span: LockSpan,
) -> std::io::Result<crate::model_trace::WaiterQueueTrace> {
    let key = LockKey {
        path: super::trace::key(path)?,
        mode,
        span,
    };
    let mut traces = lock(QUEUE_TRACES.get_or_init(|| Mutex::new(HashMap::new())));
    traces.retain(|_, trace| trace.strong_count() > 0);
    if let Some(records) = traces.get(&key).and_then(Weak::upgrade) {
        return Ok(crate::model_trace::WaiterQueueTrace(records));
    }
    let trace = crate::model_trace::WaiterQueueTrace::new();
    traces.insert(key, Arc::downgrade(&trace.0));
    Ok(trace)
}

#[cfg(all(target_os = "linux", feature = "model-trace"))]
fn chunks(value: u64) -> [u32; 3] {
    const MASK: u64 = (1 << 21) - 1;
    [
        (value >> 42) as u32,
        ((value >> 21) & MASK) as u32,
        (value & MASK) as u32,
    ]
}

impl WaitQueue {
    fn acquire(self: &Arc<Self>, deadline: Instant) -> VfsResult<Grant> {
        let mut state = lock(&self.state);
        let id = state.join(deadline);
        #[cfg(all(target_os = "linux", feature = "model-trace"))]
        self.trace_request(id);
        #[cfg(all(target_os = "linux", feature = "model-trace"))]
        self.mechanism_request(id, deadline, &state);
        let start = !state.worker_running && state.failure.is_none();
        if start {
            state.worker_running = true;
            state.generation += 1;
            #[cfg(all(target_os = "linux", feature = "model-trace"))]
            self.mechanism_start(&state);
        }
        drop(state);
        if start {
            let queue = Arc::clone(self);
            if let Err(error) = std::thread::Builder::new()
                .name("acadia-bounded-lock".into())
                .spawn(move || queue.run_worker())
            {
                let mut state = lock(&self.state);
                #[cfg(all(target_os = "linux", feature = "model-trace"))]
                self.trace_remove(id);
                state.worker_running = false;
                state.failure = Some(
                    VfsError::new(VfsErrorKind::Other, "lock_until", error.to_string())
                        .with_path(&self.key.path),
                );
                self.changed.notify_all();
            }
        }

        loop {
            let mut state = lock(&self.state);
            if let Some(error) = state.failure.clone() {
                state.expire(id);
                #[cfg(all(target_os = "linux", feature = "model-trace"))]
                self.trace_remove(id);
                self.changed.notify_all();
                return Err(error);
            }
            if state.grant.is_some() {
                drop(state);
                #[cfg(test)]
                run_before_claim_hook(&self.key);
                state = lock(&self.state);
                if let Some(grant) = state.claim(id) {
                    #[cfg(all(target_os = "linux", feature = "model-trace"))]
                    let grant = self.trace_claim(id, grant);
                    #[cfg(all(target_os = "linux", feature = "model-trace"))]
                    let grant = self.mechanism_claim(id, &state, grant);
                    self.changed.notify_all();
                    return Ok(grant);
                }
            }
            if state.contains(id) {
                let remaining = deadline.saturating_duration_since(Instant::now());
                if remaining.is_zero() {
                    #[cfg(all(target_os = "linux", feature = "model-trace"))]
                    if state.waiters.first().is_some_and(|waiter| waiter.id == id) {
                        self.mechanism_deadline(id, &state);
                    }
                    if state.expire(id) {
                        #[cfg(all(target_os = "linux", feature = "model-trace"))]
                        self.trace_expire(id, state.grant.is_some());
                        #[cfg(all(target_os = "linux", feature = "model-trace"))]
                        self.mechanism_expire(id, &state);
                        self.changed.notify_all();
                        return Err(VfsError::new(
                            VfsErrorKind::TimedOut,
                            "lock_until",
                            "the lock wait's deadline passed",
                        )
                        .with_path(&self.key.path));
                    }
                    state = self
                        .changed
                        .wait(state)
                        .unwrap_or_else(PoisonError::into_inner);
                    continue;
                }
                let (next, timeout) = self
                    .changed
                    .wait_timeout(state, remaining)
                    .unwrap_or_else(PoisonError::into_inner);
                state = next;
                if timeout.timed_out() {
                    continue;
                }
                continue;
            }
            return Err(VfsError::new(
                VfsErrorKind::Other,
                "lock_until",
                "the waiter was removed without a grant",
            )
            .with_path(&self.key.path));
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn trace_request(&self, id: u64) {
        let mut trace = lock(&self.trace);
        if trace.entry.is_none() {
            trace.entry = super::trace::find(&self.key.path);
        }
        if let Some(entry) = trace.entry.clone() {
            let proc = entry.acquisition();
            trace.ids.insert(id, proc);
            entry.record(
                proc,
                true,
                self.key.span,
                crate::model_trace::LockAction::Request {
                    mode: self.key.mode,
                },
            );
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn trace_remove(&self, id: u64) {
        lock(&self.trace).ids.remove(&id);
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn trace_claim(&self, id: u64, grant: Grant) -> Grant {
        let mut trace = lock(&self.trace);
        let proc = trace.ids.remove(&id);
        if let (Some(entry), Some(proc)) = (trace.entry.clone(), proc) {
            entry.record(
                proc,
                true,
                self.key.span,
                crate::model_trace::LockAction::Grant,
            );
            trace.stray = false;
            trace.expired = None;
            return Box::new(entry.bounded_guard(proc, self.key.span, grant));
        }
        grant
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn trace_expire(&self, id: u64, granted: bool) {
        let mut trace = lock(&self.trace);
        let proc = trace.ids.remove(&id);
        if let (Some(entry), Some(proc)) = (trace.entry.clone(), proc) {
            entry.record(
                proc,
                true,
                self.key.span,
                crate::model_trace::LockAction::Expire,
            );
            trace.expired = Some(proc);
            if granted && !trace.stray {
                entry.record(
                    proc,
                    true,
                    self.key.span,
                    crate::model_trace::LockAction::TakeStray {
                        mode: self.key.mode,
                    },
                );
                trace.stray = true;
            }
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn trace_stray(&self, grant: bool) {
        let mut trace = lock(&self.trace);
        if let (Some(entry), Some(proc)) = (trace.entry.clone(), trace.expired) {
            if trace.stray == grant {
                return;
            }
            let action = if grant {
                crate::model_trace::LockAction::TakeStray {
                    mode: self.key.mode,
                }
            } else {
                crate::model_trace::LockAction::ReleaseStray
            };
            entry.record(proc, true, self.key.span, action);
            trace.stray = grant;
            if !grant {
                trace.expired = None;
            }
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn mechanism_sink(&self, trace: &mut MechanismTrace) {
        if trace.sink.is_none() {
            let key = LockKey {
                path: super::trace::key(&self.key.path)
                    .ok()
                    .unwrap_or_else(|| self.key.path.clone()),
                mode: self.key.mode,
                span: self.key.span,
            };
            if let Some(records) = lock(QUEUE_TRACES.get_or_init(|| Mutex::new(HashMap::new())))
                .get(&key)
                .and_then(Weak::upgrade)
            {
                trace.sink = Some(crate::model_trace::WaiterQueueTrace(records));
                trace.origin = Some(Instant::now());
            }
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn mechanism_request(
        &self,
        id: u64,
        deadline: Instant,
        state: &State<Grant, Instant, VfsError>,
    ) {
        let mut trace = lock(&self.mechanism);
        self.mechanism_sink(&mut trace);
        if let Some(sink) = trace.sink.clone() {
            let proc = NEXT_QUEUE_PROC
                .fetch_add(1, Ordering::AcqRel)
                .checked_add(1)
                .expect("waiter queue model process exhausted");
            trace.ids.insert(id, proc);
            let origin = trace.origin.expect("trace origin");
            let duration = deadline.saturating_duration_since(origin).as_nanos();
            let duration = u64::try_from(duration).unwrap_or(u64::MAX);
            let d = chunks(duration);
            let t = chunks(id);
            let mut event = self.queue_event(
                &trace,
                &state.waiters,
                Some(proc),
                crate::model_trace::QueueAction::RequestLocal,
            );
            event.deadline = Some([d[0], d[1], d[2], t[0], t[1], t[2]]);
            sink.record(event);
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn queue_event(
        &self,
        trace: &MechanismTrace,
        waiters: &[protocol::Waiter<Instant>],
        proc: Option<u64>,
        action: crate::model_trace::QueueAction,
    ) -> crate::model_trace::QueueEvent {
        crate::model_trace::QueueEvent {
            model: String::new(),
            source: String::new(),
            seq: 0,
            proc,
            mode: self.key.mode,
            deadline: None,
            waiters: Some(
                waiters
                    .iter()
                    .filter_map(|w| trace.ids.get(&w.id).copied())
                    .collect(),
            ),
            due: Some(
                trace
                    .due
                    .and_then(|id| trace.ids.get(&id).copied())
                    .into_iter()
                    .collect(),
            ),
            worker: None,
            disposition: None,
            action,
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn mechanism_event(
        &self,
        action: crate::model_trace::QueueAction,
        id: Option<u64>,
        state: &State<Grant, Instant, VfsError>,
    ) {
        let trace = lock(&self.mechanism);
        if let Some(sink) = &trace.sink {
            let proc = id.and_then(|id| trace.ids.get(&id).copied());
            let mut event = self.queue_event(&trace, &state.waiters, proc, action);
            match action {
                crate::model_trace::QueueAction::StartWorker => {
                    event.worker = Some("waiting".into());
                    event.disposition = Some("none".into());
                }
                crate::model_trace::QueueAction::KernelGrant => {
                    event.worker = Some("grant".into());
                    event.disposition = Some("pending".into());
                }
                crate::model_trace::QueueAction::Claim => {
                    event.worker = Some("idle".into());
                    event.disposition = Some("claimed".into());
                }
                crate::model_trace::QueueAction::ReleaseUnclaimed => {
                    event.worker = Some("idle".into());
                    event.disposition = Some("released".into());
                }
                _ => {}
            }
            sink.record(event);
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn mechanism_start(&self, state: &State<Grant, Instant, VfsError>) {
        let started = {
            let mut trace = lock(&self.mechanism);
            if trace.sink.is_some() && !trace.started && !state.waiters.is_empty() {
                trace.started = true;
                true
            } else {
                false
            }
        };
        if started {
            self.mechanism_event(crate::model_trace::QueueAction::StartWorker, None, state);
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn mechanism_deadline(&self, id: u64, state: &State<Grant, Instant, VfsError>) {
        let due = {
            let mut trace = lock(&self.mechanism);
            if trace.sink.is_some() && trace.due.is_none() {
                trace.due = Some(id);
                true
            } else {
                false
            }
        };
        if due {
            self.mechanism_event(
                crate::model_trace::QueueAction::DeadlineArrives,
                Some(id),
                state,
            );
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn mechanism_expire(&self, id: u64, state: &State<Grant, Instant, VfsError>) {
        let mut trace = lock(&self.mechanism);
        if trace.due == Some(id) {
            trace.due = None;
        }
        drop(trace);
        self.mechanism_event(crate::model_trace::QueueAction::Expire, Some(id), state);
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn mechanism_claim(
        self: &Arc<Self>,
        id: u64,
        state: &State<Grant, Instant, VfsError>,
        grant: Grant,
    ) -> Grant {
        let (sink, proc) = {
            let mut trace = lock(&self.mechanism);
            if trace.due == Some(id) {
                trace.due = None;
            }
            trace.started = false;
            (trace.sink.clone(), trace.ids.get(&id).copied())
        };
        if let (Some(_), Some(proc)) = (sink, proc) {
            self.mechanism_event(crate::model_trace::QueueAction::Claim, Some(id), state);
            Box::new(QueueGuard {
                queue: Arc::clone(self),
                id,
                proc,
                inner: Some(grant),
            })
        } else {
            grant
        }
    }

    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    fn mechanism_unclaimed(&self, state: &State<Grant, Instant, VfsError>) {
        lock(&self.mechanism).started = false;
        self.mechanism_event(
            crate::model_trace::QueueAction::ReleaseUnclaimed,
            None,
            state,
        );
    }

    fn run_worker(self: Arc<Self>) {
        loop {
            #[cfg(all(target_os = "linux", feature = "model-trace"))]
            {
                let state = lock(&self.state);
                self.mechanism_start(&state);
            }
            #[cfg(test)]
            run_before_kernel_wait_hook(&self.key);
            let result = super::take_span_lock(
                &self.key.path,
                "lock_until",
                self.key.mode,
                self.key.span,
                true,
                true,
            );
            match result {
                Err(error) => {
                    let mut state = lock(&self.state);
                    state.worker_running = false;
                    state.failure = Some(error);
                    self.changed.notify_all();
                    return;
                }
                Ok(grant) => {
                    let mut state = lock(&self.state);
                    #[cfg(all(target_os = "linux", feature = "model-trace"))]
                    self.mechanism_event(
                        crate::model_trace::QueueAction::KernelGrant,
                        None,
                        &state,
                    );
                    if state.waiters.is_empty() {
                        #[cfg(all(target_os = "linux", feature = "model-trace"))]
                        {
                            self.trace_stray(true);
                            #[cfg(test)]
                            run_after_stray_hook(&self.key);
                            drop(grant);
                            self.trace_stray(false);
                        }
                        #[cfg(not(all(target_os = "linux", feature = "model-trace")))]
                        drop(grant);
                        #[cfg(all(target_os = "linux", feature = "model-trace"))]
                        self.mechanism_unclaimed(&state);
                        state.worker_running = false;
                        self.changed.notify_all();
                        return;
                    }
                    state.publish(grant);
                    self.changed.notify_all();
                    loop {
                        if state.grant.is_none() {
                            break;
                        }
                        if state.waiters.is_empty() {
                            #[cfg(all(target_os = "linux", feature = "model-trace"))]
                            {
                                self.trace_stray(true);
                                #[cfg(test)]
                                run_after_stray_hook(&self.key);
                                drop(state.release_unclaimed());
                                self.trace_stray(false);
                            }
                            #[cfg(not(all(target_os = "linux", feature = "model-trace")))]
                            drop(state.release_unclaimed());
                            #[cfg(all(target_os = "linux", feature = "model-trace"))]
                            self.mechanism_unclaimed(&state);
                            state.worker_running = false;
                            self.changed.notify_all();
                            return;
                        }
                        state = self
                            .changed
                            .wait(state)
                            .unwrap_or_else(PoisonError::into_inner);
                    }
                    if state.waiters.is_empty() {
                        state.worker_running = false;
                        self.changed.notify_all();
                        return;
                    }
                }
            }
        }
    }
}

pub(super) fn lock_until(
    path: &Path,
    mode: LockMode,
    span: LockSpan,
    deadline: Instant,
) -> VfsResult<Grant> {
    let Some(_) = span.bounds() else {
        return Err(VfsError::new(
            VfsErrorKind::InvalidInput,
            "lock_until",
            "a range must be non-empty and end at or before LockSpan::MAX_END",
        )
        .with_path(path));
    };
    queue_for(LockKey {
        path: path.to_path_buf(),
        mode,
        span,
    })
    .acquire(deadline)
}

#[cfg(test)]
type Hook = Arc<dyn Fn() + Send + Sync>;
#[cfg(test)]
static BEFORE_CLAIM: OnceLock<Mutex<HashMap<LockKey, Hook>>> = OnceLock::new();
#[cfg(test)]
static BEFORE_KERNEL_WAIT: OnceLock<Mutex<HashMap<LockKey, Hook>>> = OnceLock::new();
#[cfg(all(target_os = "linux", feature = "model-trace", test))]
static AFTER_STRAY: OnceLock<Mutex<HashMap<LockKey, Hook>>> = OnceLock::new();

#[cfg(test)]
pub(super) fn before_next_claim(
    path: &Path,
    mode: LockMode,
    span: LockSpan,
    hook: impl Fn() + Send + Sync + 'static,
) {
    lock(BEFORE_CLAIM.get_or_init(|| Mutex::new(HashMap::new()))).insert(
        LockKey {
            path: path.to_path_buf(),
            mode,
            span,
        },
        Arc::new(hook),
    );
}

#[cfg(test)]
pub(super) fn before_next_kernel_wait(
    path: &Path,
    mode: LockMode,
    span: LockSpan,
    hook: impl Fn() + Send + Sync + 'static,
) {
    lock(BEFORE_KERNEL_WAIT.get_or_init(|| Mutex::new(HashMap::new()))).insert(
        LockKey {
            path: path.to_path_buf(),
            mode,
            span,
        },
        Arc::new(hook),
    );
}

#[cfg(all(target_os = "linux", feature = "model-trace", test))]
pub(super) fn after_next_stray(
    path: &Path,
    mode: LockMode,
    span: LockSpan,
    hook: impl Fn() + Send + Sync + 'static,
) {
    lock(AFTER_STRAY.get_or_init(|| Mutex::new(HashMap::new()))).insert(
        LockKey {
            path: path.to_path_buf(),
            mode,
            span,
        },
        Arc::new(hook),
    );
}

#[cfg(test)]
fn run_hook(slot: &'static OnceLock<Mutex<HashMap<LockKey, Hook>>>, key: &LockKey) {
    let hook = lock(slot.get_or_init(|| Mutex::new(HashMap::new()))).remove(key);
    if let Some(hook) = hook {
        hook();
    }
}

#[cfg(test)]
fn run_before_claim_hook(key: &LockKey) {
    run_hook(&BEFORE_CLAIM, key);
}

#[cfg(test)]
fn run_before_kernel_wait_hook(key: &LockKey) {
    run_hook(&BEFORE_KERNEL_WAIT, key);
}

#[cfg(all(target_os = "linux", feature = "model-trace", test))]
fn run_after_stray_hook(key: &LockKey) {
    run_hook(&AFTER_STRAY, key);
}

#[cfg(test)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Observation {
    pub waiters: usize,
    pub grant_pending: bool,
    pub worker_running: bool,
    pub generation: u64,
}

#[cfg(test)]
pub(super) fn observe(path: &Path, mode: LockMode, span: LockSpan) -> Option<Observation> {
    let key = LockKey {
        path: path.to_path_buf(),
        mode,
        span,
    };
    let queue = lock(queues()).get(&key)?.upgrade()?;
    let state = lock(&queue.state);
    Some(Observation {
        waiters: state.waiters.len(),
        grant_pending: state.grant.is_some(),
        worker_running: state.worker_running,
        generation: state.generation,
    })
}

#[cfg(test)]
mod tests;
