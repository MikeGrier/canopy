// Copyright (c) Michael Grier.

//! [`CountNotification`](crate::coord::CountNotification) on Windows, notified by the operating
//! system instead of polling: a handle-caching opportunistic lock on the file holding the
//! published count, which the operating system breaks when a writer renames a fresh count over
//! it. The break arrives as an I/O completion on the thread pool, and the deadline as a pool
//! timer, so a waiting registration holds no thread and samples nothing.
//!
//! A read lock alone is not broken by the rename, and the break of a handle-caching one holds the
//! renaming writer until this side answers it. It is answered in the completion, at once, by
//! relinquishing the lock; a process that cannot run its pool's threads delays a writer's
//! publication until the operating system's break timeout passes, which is why a factory can be
//! made to poll instead ([`FileFactory::polled`](super::FileFactory::polled)).
//!
//! The break comes before the rename finishes, so a registration whose lock broke samples again
//! on short timers before it rings. Where the lock is not granted, or the root is not the
//! operating system's filesystem, [`register`] hands the ring back and the poller takes it.

use std::cell::Cell;
use std::io;
use std::os::windows::fs::OpenOptionsExt;
use std::os::windows::io::AsRawHandle;
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::mpsc::{self, Sender};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError, Weak};
use std::time::{Duration, Instant};

use windows_overlapped_io_sys::{Issued, Operation, Submitted, UnassociatedEndpoint};
use windows_sys::Win32::Foundation::{
    ERROR_IO_PENDING, ERROR_OPERATION_ABORTED, ERROR_OPLOCK_BREAK_IN_PROGRESS, HANDLE, NO_ERROR,
};
use windows_sys::Win32::Storage::FileSystem::{
    BY_HANDLE_FILE_INFORMATION, FILE_READ_ATTRIBUTES, GetFileInformationByHandle,
};
use windows_sys::Win32::System::IO::DeviceIoControl;
use windows_sys::Win32::System::Ioctl::{
    FSCTL_REQUEST_OPLOCK, OPLOCK_LEVEL_CACHE_HANDLE, OPLOCK_LEVEL_CACHE_READ,
    REQUEST_OPLOCK_CURRENT_VERSION, REQUEST_OPLOCK_INPUT_BUFFER, REQUEST_OPLOCK_INPUT_FLAG_ACK,
    REQUEST_OPLOCK_INPUT_FLAG_REQUEST, REQUEST_OPLOCK_OUTPUT_BUFFER,
};
use windows_threadpool_sys::io::{IoCompletion, ThreadpoolIo};
use windows_threadpool_sys::timer::ThreadpoolTimer;

use crate::coord::{ModCount, ModificationCount, Notice};

use super::{FileCoordination, Watcher};

#[cfg(test)]
mod tests;

type Ring = Box<dyn FnOnce() + Send>;

enum CleanupRing {
    None,
    Run(Ring),
    Discard(Ring),
}

struct Cleanup {
    timer: Option<ThreadpoolTimer>,
    io: Option<ThreadpoolIo>,
    ring: CleanupRing,
}

impl Cleanup {
    fn finish(self) {
        let Cleanup { timer, io, ring } = self;
        crate::coord::run_contained(|| {
            drop(timer);
            drop(io);
        });
        match ring {
            CleanupRing::None => {}
            CleanupRing::Run(ring) => crate::coord::run_contained(ring),
            CleanupRing::Discard(ring) => crate::coord::discard([ring]),
        }
    }
}

fn start_cleanup_worker() -> io::Result<Sender<Cleanup>> {
    let (sender, receiver) = mpsc::channel::<Cleanup>();
    std::thread::Builder::new()
        .name("acadia-oplock-release".into())
        .spawn(move || {
            while let Ok(cleanup) = receiver.recv() {
                cleanup.finish();
            }
        })?;
    Ok(sender)
}

fn cleanup_worker() -> io::Result<Sender<Cleanup>> {
    static WORKER: std::sync::OnceLock<Mutex<Option<Sender<Cleanup>>>> = std::sync::OnceLock::new();
    let worker = WORKER.get_or_init(|| Mutex::new(start_cleanup_worker().ok()));
    lock(worker)
        .as_ref()
        .cloned()
        .ok_or_else(|| io::Error::other("the oplock cleanup worker could not start"))
}

/// The oplock level requested: read and handle caching, the level the rename breaks.
const REQUESTED_LEVEL: u32 = OPLOCK_LEVEL_CACHE_READ | OPLOCK_LEVEL_CACHE_HANDLE;
/// The level an acknowledgement keeps: none, so the lock is wholly given up.
const RELINQUISH: u32 = 0;

/// The phase of a registration that is waiting for the lock to break or the deadline to pass.
const WAITING: u32 = 0;
/// The first settling interval after a break; each later one is twice the one before.
const SETTLE_FIRST: Duration = Duration::from_micros(250);
/// How many settling samples a break is given before it rings regardless: a rename that follows
/// its break finishes within a few milliseconds.
const SETTLE_STEPS: u32 = 6;

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    // This registration can still be withdrawn safely after one of its callbacks panics.
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

thread_local! {
    /// Whether this thread is running one of this module's callbacks, from which a registration
    /// cannot be torn down in place: tearing it down waits for its callbacks.
    static IN_CALLBACK: Cell<bool> = const { Cell::new(false) };
}

fn in_callback(work: impl FnOnce()) {
    struct Restore(bool);
    impl Drop for Restore {
        fn drop(&mut self) {
            IN_CALLBACK.set(self.0);
        }
    }

    let restore = Restore(IN_CALLBACK.replace(true));
    crate::coord::run_contained(work);
    drop(restore);
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Kind {
    Request,
    Acknowledgement,
}

/// What one `FSCTL_REQUEST_OPLOCK` reads and writes, which the kernel owns until it completes.
struct Buffers {
    kind: Kind,
    input: REQUEST_OPLOCK_INPUT_BUFFER,
    output: std::cell::UnsafeCell<REQUEST_OPLOCK_OUTPUT_BUFFER>,
}

// SAFETY: the input is never written after construction, and the output is written only by the
// kernel while the operation is outstanding and never read by this code.
unsafe impl Sync for Buffers {}

/// Issues one `FSCTL_REQUEST_OPLOCK` on `io`'s handle: a request for the lock, or the
/// acknowledgement of its break.
fn issue(io: &ThreadpoolIo, kind: Kind) -> io::Result<()> {
    let (flags, level) = match kind {
        Kind::Request => (REQUEST_OPLOCK_INPUT_FLAG_REQUEST, REQUESTED_LEVEL),
        Kind::Acknowledgement => (REQUEST_OPLOCK_INPUT_FLAG_ACK, RELINQUISH),
    };
    let input_size = size_of::<REQUEST_OPLOCK_INPUT_BUFFER>();
    let output_size = size_of::<REQUEST_OPLOCK_OUTPUT_BUFFER>();
    // SAFETY: both buffers are plain integers, for which all zeroes is a valid value.
    let mut output: REQUEST_OPLOCK_OUTPUT_BUFFER = unsafe { std::mem::zeroed() };
    output.StructureVersion = REQUEST_OPLOCK_CURRENT_VERSION as u16;
    output.StructureLength = output_size as u16;
    let buffers = Arc::new(Buffers {
        kind,
        input: REQUEST_OPLOCK_INPUT_BUFFER {
            StructureVersion: REQUEST_OPLOCK_CURRENT_VERSION as u16,
            StructureLength: input_size as u16,
            RequestedOplockLevel: level,
            Flags: flags,
        },
        output: std::cell::UnsafeCell::new(output),
    });
    let input = &raw const buffers.input;
    let output = buffers.output.get();
    // SAFETY: the closure starts exactly one overlapped `DeviceIoControl` on the operation's own
    // `OVERLAPPED`, and reports `Pending` when a completion will arrive -- for the lock request
    // and for the acknowledgement, which on a handle not in skip-on-success mode delivers one
    // whether it finishes at once or not -- and `Err` when none will. The buffers are held by the
    // operation's payload, which lives until the completion is claimed, and the closure cannot
    // unwind.
    let submitted = unsafe {
        io.submit(Operation::new(buffers), |handle, overlapped| {
            let started = DeviceIoControl(
                handle.as_raw_handle(),
                FSCTL_REQUEST_OPLOCK,
                input.cast(),
                input_size as u32,
                output.cast(),
                output_size as u32,
                ptr::null_mut(),
                // The endpoint's `OVERLAPPED` comes from an older `windows-sys` than this
                // crate's; both are the Win32 structure's `repr(C)` layout.
                overlapped.cast(),
            );
            if started != 0 {
                return Ok(Issued::Pending);
            }
            let error = io::Error::last_os_error();
            if error.raw_os_error() == Some(ERROR_IO_PENDING as i32) {
                Ok(Issued::Pending)
            } else {
                Err(error)
            }
        })
    };
    match submitted {
        Submitted::Pending(_) => Ok(()),
        Submitted::Failed { error, .. } => Err(error),
        Submitted::Completed { .. } => Err(io::Error::other(
            "an oplock request completed with no completion to come",
        )),
    }
}

/// The volume and file a handle names, which two handles share only if they name one file.
fn identity(handle: HANDLE) -> io::Result<(u32, u64)> {
    // SAFETY: plain integers, for which all zeroes is a valid value.
    let mut info: BY_HANDLE_FILE_INFORMATION = unsafe { std::mem::zeroed() };
    // SAFETY: `handle` is a live handle and `info` a valid out-parameter.
    if unsafe { GetFileInformationByHandle(handle, &raw mut info) } == 0 {
        return Err(io::Error::last_os_error());
    }
    let index = u64::from(info.nFileIndexHigh) << 32 | u64::from(info.nFileIndexLow);
    Ok((info.dwVolumeSerialNumber, index))
}

struct Registration {
    ring: Option<Ring>,
    io: Option<ThreadpoolIo>,
    timer: Option<ThreadpoolTimer>,
    cleanup: Option<Sender<Cleanup>>,
}

/// One registration's state, shared by its notice and the callbacks of its lock and its timer.
///
/// The callbacks hold it weakly, so the lock and the timer it owns do not keep it alive. Every
/// resource and the ring move through one owner when the registration stops.
struct Shared {
    participant: FileCoordination,
    sampled: ModCount,
    deadline: Instant,
    registration: Mutex<Registration>,
    stopped: AtomicBool,
    /// [`WAITING`] until the lock breaks, then the number of the settling sample due next.
    phase: AtomicU32,
}

impl Shared {
    fn fire(&self) {
        if self.stopped.load(Ordering::Acquire) {
            return;
        }
        let ring = lock(&self.registration).ring.take();
        if let Some(ring) = ring {
            crate::coord::run_contained(ring);
        }
    }

    /// Answers a break whose acknowledgement failed by closing the handle, the other answer, and
    /// rings once it is closed, so a ring that waits for the renaming writer cannot hold it.
    fn release_and_ring(&self) {
        stop_then(self, StopRing::Ring);
    }

    fn on_timer(&self) {
        match self.phase.load(Ordering::Acquire) {
            WAITING => self.fire(),
            step => self.settle(step),
        }
    }

    fn on_completion(&self, completion: &IoCompletion) {
        // SAFETY: every operation submitted through this registration's `ThreadpoolIo` carries
        // `Arc<Buffers>`, and each completion is claimed once, here.
        let operation = unsafe { completion.claim::<Arc<Buffers>>() };
        if operation.payload().kind == Kind::Acknowledgement {
            if completion.io_result() != NO_ERROR && !self.stopped.load(Ordering::Acquire) {
                self.release_and_ring();
            }
            return;
        }
        if self.stopped.load(Ordering::Acquire) {
            return;
        }
        match completion.io_result() {
            ERROR_OPERATION_ABORTED => {}
            NO_ERROR | ERROR_OPLOCK_BREAK_IN_PROGRESS => {
                self.phase.store(1, Ordering::Release);
                // The renaming writer waits for this, so it comes before anything else.
                let registration = lock(&self.registration);
                let acknowledged = match &registration.io {
                    Some(io) => issue(io, Kind::Acknowledgement).is_ok(),
                    None => true,
                };
                drop(registration);
                if !acknowledged {
                    self.release_and_ring();
                    return;
                }
                self.settle(1);
            }
            // A lock that failed after it was granted: the caller samples and meets the cause.
            _ => self.fire(),
        }
    }

    /// Rings once the count differs from what was sampled, or after the last settling sample or
    /// the deadline; otherwise samples again after a longer interval.
    fn settle(&self, step: u32) {
        let unmoved = crate::coord::catch_contained(|| self.participant.sample())
            .is_some_and(|sample| sample.is_ok_and(|count| count == self.sampled));
        if !unmoved || step > SETTLE_STEPS || Instant::now() >= self.deadline {
            self.fire();
            return;
        }
        self.phase.store(step + 1, Ordering::Release);
        if let Some(timer) = &lock(&self.registration).timer {
            timer.set_after(SETTLE_FIRST * (1 << (step - 1)));
        }
    }

    /// Whether the file the lock is held on is still the one published at the count's path, so
    /// that a later rename over it breaks the lock.
    fn lock_is_on_the_published_file(&self) -> bool {
        let registration = lock(&self.registration);
        let Some(io) = &registration.io else {
            return false;
        };
        let current = std::fs::OpenOptions::new()
            .access_mode(FILE_READ_ATTRIBUTES)
            .open(self.participant.layout().count());
        match (current, identity(io.handle().as_raw_handle())) {
            (Ok(current), Ok(held)) => identity(current.as_raw_handle()).is_ok_and(|id| id == held),
            _ => false,
        }
    }
}

impl Watcher for Shared {
    /// A participant whose operations are refused samples nothing, so its registrations ring and
    /// their callers meet the refusal.
    fn abandoned(&self) {
        self.phase.store(1, Ordering::Release);
        if let Some(timer) = &lock(&self.registration).timer {
            timer.set_after(Duration::ZERO);
        }
    }
}

/// Registers with the operating system, or gives `ring` back for the poller.
///
/// The ring goes back whenever the registration cannot be made as the operating system's: the
/// filesystem is not the operating system's or the factory polls, the count has no file yet, the
/// lock is not granted, or the count has moved by the time the lock is held.
pub(super) fn register(
    participant: &FileCoordination,
    sampled: ModCount,
    deadline: Instant,
    ring: Ring,
) -> Result<Box<dyn Notice>, Ring> {
    if participant.polled || !participant.vfs().is_os_filesystem() {
        return Err(ring);
    }
    let Some(delay) = deadline
        .checked_duration_since(Instant::now())
        .filter(|delay| !delay.is_zero())
    else {
        return Err(ring);
    };
    let Ok(endpoint) = UnassociatedEndpoint::open(participant.layout().count(), true, false, 0)
    else {
        return Err(ring);
    };
    let shared = Arc::new(Shared {
        participant: participant.same_participant(),
        sampled,
        deadline,
        registration: Mutex::new(Registration {
            ring: Some(ring),
            io: None,
            timer: None,
            cleanup: None,
        }),
        stopped: AtomicBool::new(false),
        phase: AtomicU32::new(WAITING),
    });
    let notice = OplockNotice {
        shared: Arc::clone(&shared),
    };
    let watcher: Weak<Shared> = Arc::downgrade(&shared);
    if participant.holds.watch(watcher) {
        shared.abandoned();
    }
    match hold_lock(&shared, endpoint, delay) {
        Ok(true) => Ok(Box::new(notice)),
        Ok(false) => {
            stop_then(&shared, StopRing::Ring);
            Ok(Box::new(notice))
        }
        Err(_) => {
            stop_then(&shared, StopRing::Preserve);
            // A ring that already ran is not run again, and the registration stands as rung.
            match lock(&shared.registration).ring.take() {
                Some(ring) => Err(ring),
                None => Ok(Box::new(notice)),
            }
        }
    }
}

/// Starts the deadline timer, takes the lock on `endpoint`'s file, and checks that the count
/// has not moved and the file is still the published one.
fn hold_lock(
    shared: &Arc<Shared>,
    endpoint: UnassociatedEndpoint,
    delay: Duration,
) -> io::Result<bool> {
    let cleanup = cleanup_worker()?;
    let weak: Weak<Shared> = Arc::downgrade(shared);
    let timer = {
        let weak = weak.clone();
        ThreadpoolTimer::new(
            move |_| {
                if let Some(shared) = weak.upgrade() {
                    in_callback(|| shared.on_timer());
                }
            },
            None,
        )?
    };
    let io = ThreadpoolIo::new(
        endpoint,
        move |completion| {
            if let Some(shared) = weak.upgrade() {
                in_callback(|| shared.on_completion(completion));
            }
        },
        None,
    )?;
    // Held before the request is made, so a break cannot arrive without its cleanup owner.
    let mut registration = lock(&shared.registration);
    registration.cleanup = Some(cleanup);
    registration.timer = Some(timer);
    registration.io = Some(io);
    registration
        .timer
        .as_ref()
        .expect("installed timer")
        .set_after(delay);
    issue(
        registration.io.as_ref().expect("installed I/O"),
        Kind::Request,
    )?;
    drop(registration);
    // The lock was granted on the file that was open, which a rename may already have replaced,
    // after which nothing would break it.
    let unmoved = crate::coord::catch_contained(|| shared.participant.sample())
        .is_some_and(|sample| sample.is_ok_and(|count| count == shared.sampled));
    Ok(unmoved && shared.lock_is_on_the_published_file())
}

/// Stops a registration: its callbacks no longer ring, and its lock and timer are released.
#[derive(Clone, Copy)]
enum StopRing {
    Preserve,
    Withdraw,
    Ring,
}

fn stop(shared: &Shared) {
    stop_then(shared, StopRing::Withdraw);
}

/// Stops and owns or preserves the pending ring with the native resources as one operation.
fn stop_then(shared: &Shared, ring_action: StopRing) {
    let run = |ring: Option<Ring>| {
        if let Some(ring) = ring {
            crate::coord::run_contained(ring);
        }
    };
    shared.stopped.store(true, Ordering::Release);
    let (timer, io, sender, ring, withdrawn) = {
        let mut registration = lock(&shared.registration);
        let timer = registration.timer.take();
        let io = registration.io.take();
        let sender = registration.cleanup.take();
        let (ring, withdrawn) = match ring_action {
            StopRing::Preserve => (None, None),
            StopRing::Withdraw => (None, registration.ring.take()),
            StopRing::Ring => (registration.ring.take(), None),
        };
        (timer, io, sender, ring, withdrawn)
    };
    if timer.is_none()
        && io.is_none()
        && !IN_CALLBACK.get()
        && !matches!(ring_action, StopRing::Ring)
    {
        crate::coord::run_contained(|| {
            drop(timer);
            drop(io);
        });
        drop(sender);
        crate::coord::run_contained(|| drop(withdrawn));
        run(ring);
        return;
    }
    let cleanup_ring = withdrawn.map_or_else(
        || ring.map_or(CleanupRing::None, CleanupRing::Run),
        CleanupRing::Discard,
    );
    let cleanup = Cleanup {
        timer,
        io,
        ring: cleanup_ring,
    };
    let Some(sender) = sender else {
        std::thread::spawn(move || cleanup.finish());
        return;
    };
    if let Err(unsent) = sender.send(cleanup) {
        std::thread::spawn(move || unsent.0.finish());
    }
}

/// A registration made through [`register`], withdrawn when dropped.
struct OplockNotice {
    shared: Arc<Shared>,
}

impl std::fmt::Debug for OplockNotice {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("OplockNotice").finish_non_exhaustive()
    }
}

impl Notice for OplockNotice {}

impl Drop for OplockNotice {
    fn drop(&mut self) {
        stop(&self.shared);
    }
}
