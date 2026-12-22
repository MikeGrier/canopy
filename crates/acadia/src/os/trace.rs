// Copyright (c) Michael Grier.

//! Native range-lock recording. The syscall and its event share the path's trace mutex.

use std::collections::HashMap;
use std::io;
use std::path::{Component, Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError, Weak};

use crate::model_trace::{LockAction, LockTrace};
use crate::{LockMode, LockSpan};

static NEXT: AtomicU64 = AtomicU64::new(0);
static TRACES: OnceLock<Mutex<HashMap<PathBuf, Weak<Entry>>>> = OnceLock::new();

#[derive(Debug)]
pub(super) struct Entry {
    sink: LockTrace,
    order: Mutex<()>,
}

#[derive(Debug)]
pub(super) struct Guard {
    entry: Arc<Entry>,
    proc: u64,
    span: LockSpan,
    bounded: bool,
    #[cfg(target_os = "linux")]
    inner: Option<Box<dyn crate::VfsLock>>,
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

pub(super) fn key(path: &Path) -> io::Result<PathBuf> {
    let absolute = std::path::absolute(path)?;
    let mut result = PathBuf::new();
    for component in absolute.components() {
        match component {
            Component::CurDir => {}
            Component::ParentDir => {
                result.pop();
            }
            other => result.push(other.as_os_str()),
        }
    }
    Ok(result)
}

pub(super) fn register(path: &Path) -> io::Result<LockTrace> {
    let key = key(path)?;
    let mut traces = lock(TRACES.get_or_init(|| Mutex::new(HashMap::new())));
    traces.retain(|_, trace| trace.strong_count() > 0);
    if let Some(entry) = traces.get(&key).and_then(Weak::upgrade) {
        return Ok(entry.sink.with_owner(entry.clone()));
    }
    let entry = Arc::new(Entry {
        sink: LockTrace::named("osfs"),
        order: Mutex::new(()),
    });
    let sink = entry.sink.with_owner(entry.clone());
    traces.insert(key, Arc::downgrade(&entry));
    Ok(sink)
}

pub(super) fn find(path: &Path) -> Option<Arc<Entry>> {
    let key = key(path).ok()?;
    lock(TRACES.get_or_init(|| Mutex::new(HashMap::new())))
        .get(&key)?
        .upgrade()
}

impl Entry {
    pub(super) fn acquisition(&self) -> u64 {
        NEXT.fetch_add(1, Ordering::AcqRel)
            .checked_add(1)
            .expect("native model acquisition exhausted")
    }

    pub(super) fn record(&self, proc: u64, bounded: bool, span: LockSpan, action: LockAction) {
        let _order = lock(&self.order);
        self.sink.record(proc, bounded, 0, span, action);
    }

    pub(super) fn request(&self, proc: u64, mode: LockMode, span: LockSpan) {
        self.record(proc, false, span, LockAction::Request { mode });
    }

    #[cfg(windows)]
    pub(super) fn bounded_request(&self, proc: u64, mode: LockMode, span: LockSpan) {
        self.record(proc, true, span, LockAction::Request { mode });
    }

    pub(super) fn grant(&self, proc: u64, span: LockSpan) {
        self.record(proc, false, span, LockAction::Grant);
    }

    pub(super) fn immediate(
        &self,
        proc: u64,
        mode: LockMode,
        span: LockSpan,
        action: impl FnOnce() -> io::Result<()>,
    ) -> io::Result<()> {
        let _order = lock(&self.order);
        let result = action();
        if result.is_ok() {
            self.sink
                .record(proc, false, 0, span, LockAction::Request { mode });
            self.sink.record(proc, false, 0, span, LockAction::Grant);
        } else if result.as_ref().is_err_and(super::is_lock_contention) {
            self.sink
                .record(proc, false, 0, span, LockAction::Refuse { mode });
        }
        result
    }

    pub(super) fn guard(self: Arc<Self>, proc: u64, span: LockSpan) -> Guard {
        Guard {
            entry: self,
            proc,
            span,
            bounded: false,
            #[cfg(target_os = "linux")]
            inner: None,
        }
    }

    #[cfg(windows)]
    pub(super) fn bounded_guard(self: Arc<Self>, proc: u64, span: LockSpan) -> Guard {
        Guard {
            entry: self,
            proc,
            span,
            bounded: true,
        }
    }

    #[cfg(target_os = "linux")]
    pub(super) fn bounded_guard(
        self: Arc<Self>,
        proc: u64,
        span: LockSpan,
        inner: Box<dyn crate::VfsLock>,
    ) -> Guard {
        Guard {
            entry: self,
            proc,
            span,
            bounded: true,
            inner: Some(inner),
        }
    }
}

impl Guard {
    pub(super) fn release(&self, release: impl FnOnce()) {
        let _order = lock(&self.entry.order);
        release();
        self.entry
            .sink
            .record(self.proc, self.bounded, 0, self.span, LockAction::Release);
    }
}

#[cfg(target_os = "linux")]
impl crate::VfsLock for Guard {}

#[cfg(target_os = "linux")]
impl Drop for Guard {
    fn drop(&mut self) {
        if let Some(inner) = self.inner.take() {
            self.release(|| drop(inner));
        }
    }
}
