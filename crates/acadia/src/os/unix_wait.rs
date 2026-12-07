// Copyright (c) Michael Grier.

//! Bounded Unix lock waits: one kernel waiter for every process-local set of callers on a lock.

mod protocol;

use std::collections::HashMap;
use std::path::{Path, PathBuf};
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
    });
    queues.insert(queue.key.clone(), Arc::downgrade(&queue));
    queue
}

impl WaitQueue {
    fn acquire(self: &Arc<Self>, deadline: Instant) -> VfsResult<Grant> {
        let id = lock(&self.state).join(deadline);
        let mut state = lock(&self.state);
        let start = !state.worker_running && state.failure.is_none();
        if start {
            state.worker_running = true;
            state.generation += 1;
        }
        drop(state);
        if start {
            let queue = Arc::clone(self);
            if let Err(error) = std::thread::Builder::new()
                .name("acadia-bounded-lock".into())
                .spawn(move || queue.run_worker())
            {
                let mut state = lock(&self.state);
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
                self.changed.notify_all();
                return Err(error);
            }
            if state.grant.is_some() {
                drop(state);
                #[cfg(test)]
                run_before_claim_hook(&self.key);
                state = lock(&self.state);
                if let Some(grant) = state.claim(id) {
                    self.changed.notify_all();
                    return Ok(grant);
                }
            }
            if state.contains(id) {
                let remaining = deadline.saturating_duration_since(Instant::now());
                if remaining.is_zero() {
                    if state.expire(id) {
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

    fn run_worker(self: Arc<Self>) {
        loop {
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
                    if state.waiters.is_empty() {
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
                            state.release_unclaimed();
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
