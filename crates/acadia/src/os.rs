// Copyright (c) Michael Grier.

//! The real operating-system [`Vfs`] backend (D55).
//!
//! [`OsFs`] is a thin passthrough that implements the [`Vfs`] contract over
//! `std::fs`. Normal filesystem operations reach the OS through this backend so
//! they can be mocked and fault-injected through [`Vfs`] (D55/D56). Native
//! integrations may inspect an OS capability outside the seam, as the Windows
//! count oplock does.
//!
//! Its single job beyond delegation is to translate `std::io::Error` into the
//! Canopy-owned [`VfsError`] taxonomy: the OS reports errno-flavored
//! [`io::ErrorKind`]s, and `map_kind` folds those onto the coarser
//! [`VfsErrorKind`] categories the store reasons about (design autonomy -- the
//! taxonomy is ours, `std` is merely the mechanism that satisfies it).

use std::ffi::OsString;
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
#[cfg(windows)]
use std::time::Instant;

use crate::{
    DirEntry, FileType, LockMode, Metadata, Vfs, VfsError, VfsErrorKind, VfsLock, VfsResult,
    validate_path_components,
};

#[cfg(not(any(unix, windows)))]
compile_error!("acadia's OsFs supports Unix and Windows targets only");

mod copy;
#[cfg(feature = "model-trace")]
mod durability_trace;
#[cfg(test)]
mod tests;
#[cfg(all(feature = "model-trace", any(windows, target_os = "linux")))]
mod trace;
#[cfg(unix)]
mod unix_wait;

#[cfg(all(unix, test))]
pub(crate) use unix_wait::Observation as UnixWaitObservation;

#[cfg(all(unix, test))]
pub(crate) fn observe_bounded_wait(path: &Path, mode: LockMode) -> Option<UnixWaitObservation> {
    unix_wait::observe(path, mode)
}

#[cfg(all(unix, test))]
pub(crate) fn before_next_bounded_claim(
    path: &Path,
    mode: LockMode,
    hook: impl Fn() + Send + Sync + 'static,
) {
    unix_wait::before_next_claim(path, mode, hook);
}

#[cfg(all(unix, test))]
pub(crate) fn before_next_kernel_lock_wait(
    path: &Path,
    mode: LockMode,
    hook: impl Fn() + Send + Sync + 'static,
) {
    unix_wait::before_next_kernel_wait(path, mode, hook);
}

#[cfg(all(target_os = "linux", feature = "model-trace", test))]
pub(crate) fn after_next_stray(
    path: &Path,
    mode: LockMode,
    hook: impl Fn() + Send + Sync + 'static,
) {
    unix_wait::after_next_stray(path, mode, hook);
}

/// The real filesystem: a [`Vfs`] implemented as a thin passthrough over
/// `std::fs`.
///
/// `OsFs` is stateless and cheap to clone/share; hand it out as
/// `Arc<dyn Vfs>`. All durability and atomicity guarantees are exactly those of
/// the underlying platform as described by the [`Vfs`] contract:
/// [`write`](Vfs::write)/[`append`](Vfs::append)/[`truncate`](Vfs::truncate)
/// are durable only after [`fsync`](Vfs::fsync), and [`rename`](Vfs::rename) is
/// atomic but its effect is durable only after the containing directory is
/// fsync'd.
///
/// # fsync portability
///
/// On Unix a directory is fsync'd by opening it and calling `sync_all`, which is
/// what makes a prior [`rename`](Vfs::rename) durable. On Windows the directory is
/// opened with backup semantics and write access and flushed with
/// `FlushFileBuffers`; a failure to open or flush it (restrictive ACLs, a filesystem
/// that refuses directory handles) is reported rather than ignored. Only Unix and
/// Windows are supported targets.
///
/// File fsync works on every platform, but the syncing handle must be opened
/// differently: Windows `FlushFileBuffers` (which `sync_all` calls) requires a
/// write-capable handle, whereas Unix flushes happily from a read handle, so the
/// file is opened for write on Windows and for read elsewhere.
#[derive(Debug, Clone, Copy, Default)]
pub struct OsFs;

impl OsFs {
    /// Creates a handle to the real filesystem.
    #[must_use]
    pub fn new() -> Self {
        OsFs
    }

    /// Records public durability actions beneath `root`, shared by all OsFs values.
    ///
    /// An existing tree is captured as the trace's initial state, not as evidence that its
    /// earlier syncs occurred. Keep the returned sink while observing operations.
    #[cfg(feature = "model-trace")]
    pub fn trace_durability(
        &self,
        root: &Path,
    ) -> io::Result<crate::model_trace::VfsDurabilityTrace> {
        durability_trace::register(root)
    }

    /// Records native whole-file lock transitions on `path` in this process.
    ///
    /// All `OsFs` values share the sink for this path; it is released when its caller and
    /// outstanding guards or workers are gone. The caller must keep the returned sink.
    #[cfg(all(feature = "model-trace", any(windows, target_os = "linux")))]
    pub fn trace_locks(&self, path: &Path) -> io::Result<crate::model_trace::LockTrace> {
        trace::register(path)
    }

    /// Records the Unix waiter queue's mechanism on one path and mode.
    #[cfg(all(target_os = "linux", feature = "model-trace"))]
    pub fn trace_waiter_queue(
        &self,
        path: &Path,
        mode: LockMode,
    ) -> io::Result<crate::model_trace::WaiterQueueTrace> {
        unix_wait::trace_queue(path, mode)
    }
}

/// The largest range `read_at` accepts into one owned buffer.
const MAX_READ_AT_BYTES: u64 = 256 * 1024 * 1024;

/// Maps a `std::io::ErrorKind` onto the Canopy-owned [`VfsErrorKind`] taxonomy.
///
/// `io::ErrorKind` is `#[non_exhaustive]`; kinds without a dedicated category --
/// including the network kinds, which the local filesystem never produces -- are
/// folded into [`VfsErrorKind::Other`].
fn map_kind(kind: io::ErrorKind) -> VfsErrorKind {
    match kind {
        io::ErrorKind::NotFound => VfsErrorKind::NotFound,
        io::ErrorKind::AlreadyExists => VfsErrorKind::AlreadyExists,
        io::ErrorKind::PermissionDenied | io::ErrorKind::ReadOnlyFilesystem => {
            VfsErrorKind::PermissionDenied
        }
        // A cross-filesystem rename is a caller error under our contract.
        io::ErrorKind::InvalidInput | io::ErrorKind::CrossesDevices => VfsErrorKind::InvalidInput,
        io::ErrorKind::UnexpectedEof => VfsErrorKind::UnexpectedEof,
        io::ErrorKind::WriteZero => VfsErrorKind::WriteZero,
        io::ErrorKind::StorageFull => VfsErrorKind::StorageFull,
        io::ErrorKind::Interrupted => VfsErrorKind::Interrupted,
        io::ErrorKind::Unsupported => VfsErrorKind::Unsupported,
        io::ErrorKind::NotADirectory => VfsErrorKind::NotADirectory,
        io::ErrorKind::IsADirectory => VfsErrorKind::IsADirectory,
        io::ErrorKind::DirectoryNotEmpty => VfsErrorKind::DirectoryNotEmpty,
        _ => VfsErrorKind::Other,
    }
}

/// Builds a [`VfsError`] for operation `op` on `path` from an `io::Error`.
fn err(op: &'static str, path: &Path, e: &io::Error) -> VfsError {
    // A Windows read or write refused by another handle's lock or share mode is contention.
    let kind = if is_contention(e) {
        VfsErrorKind::Locked
    } else {
        map_kind(e.kind())
    };
    VfsError::new(kind, op, e.to_string()).with_path(path)
}

/// Converts a `std::fs::FileType` into the seam's [`FileType`].
fn file_type_of(ft: fs::FileType) -> FileType {
    if ft.is_file() {
        FileType::File
    } else if ft.is_dir() {
        FileType::Dir
    } else {
        FileType::Other
    }
}

/// One positioned read from `file` at absolute `offset`, which does not move a shared seek cursor.
#[cfg(windows)]
fn read_positioned(file: &fs::File, buf: &mut [u8], offset: u64) -> io::Result<usize> {
    use std::os::windows::fs::FileExt;
    file.seek_read(buf, offset)
}

/// One positioned read from `file` at absolute `offset`.
#[cfg(unix)]
fn read_positioned(file: &fs::File, buf: &mut [u8], offset: u64) -> io::Result<usize> {
    use std::os::unix::fs::FileExt;
    file.read_at(buf, offset)
}

/// A held [`OsFs`] lock (`D116`): the open handle *is* the lock.
///
/// The handle is never read or written. Dropping it -- or the process exiting by
/// any means, including a hard kill -- closes it, and the OS releases the lock at
/// that instant. That is the whole reason this is an OS lock rather than a marker
/// file recording a pid: the kernel cleans up after an owner that ran no
/// destructor, where a marker file would linger and wedge the store.
#[derive(Debug)]
struct OsLock {
    #[cfg_attr(
        windows,
        allow(dead_code, reason = "held for its share mode, never read")
    )]
    handle: fs::File,
}

impl VfsLock for OsLock {}

#[cfg(unix)]
impl Drop for OsLock {
    fn drop(&mut self) {
        release_unix_lock(&self.handle);
    }
}

/// Releases the `flock` or open-file-description lock on `file`'s description before the
/// handle closes.
///
/// Closing alone is not enough: a child forked by another thread holds a duplicate of the
/// description until it execs, and the lock lasts as long as the description does, so the
/// lock would outlive the guard for that window.
#[cfg(unix)]
fn release_unix_lock(file: &fs::File) {
    use std::os::unix::io::AsRawFd;

    // SAFETY: the descriptor is open for both calls; each only releases locks.
    unsafe {
        libc::flock(file.as_raw_fd(), libc::LOCK_UN);
        #[cfg(target_os = "linux")]
        {
            let mut whole: libc::flock = std::mem::zeroed();
            whole.l_type = libc::F_UNLCK as libc::c_short;
            whole.l_whence = libc::SEEK_SET as libc::c_short;
            libc::fcntl(file.as_raw_fd(), libc::F_OFD_SETLK, &whole);
        }
    }
}

/// Opens or creates `path` without following a final symlink or reparse point, and refuses
/// anything except a regular file. `exclusive_share` requests Windows handle exclusion.
fn open_lock_file(
    path: &Path,
    exclusive_share: bool,
    create: bool,
    overlapped: bool,
) -> io::Result<fs::File> {
    let mut options = OpenOptions::new();
    options
        .read(true)
        .write(true)
        .create(create)
        .truncate(false);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        let _ = exclusive_share;
        options.custom_flags(libc::O_NOFOLLOW);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        use windows_sys::Win32::Storage::FileSystem::{
            FILE_FLAG_OPEN_REPARSE_POINT, FILE_FLAG_OVERLAPPED,
        };

        let mut flags = FILE_FLAG_OPEN_REPARSE_POINT;
        if overlapped {
            flags |= FILE_FLAG_OVERLAPPED;
        }
        options.custom_flags(flags);
        if exclusive_share {
            options.share_mode(0);
        }
    }
    #[cfg(not(windows))]
    let _ = overlapped;
    let file = options.open(path)?;
    if !file.metadata()?.is_file() {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "lock path is not a regular file",
        ));
    }
    Ok(file)
}

/// Opens `path` such that the returned handle holds an exclusive lock on it.
///
/// Windows has no advisory-lock call to make here: the exclusion *is* the share
/// mode. Opening with `share_mode(0)` means a second opener is refused by the
/// object manager with a sharing violation, so acquisition and open are one
/// operation and cannot race.
#[cfg(windows)]
fn open_exclusive(path: &Path) -> io::Result<fs::File> {
    open_lock_file(path, true, true, false)
}

/// Opens `path` and takes a non-blocking exclusive `flock` on the handle.
///
/// Unlike Windows, the open itself excludes nothing on Unix, so the lock is a
/// second step. `LOCK_NB` keeps it from blocking: a contended root must fail, not
/// hang.
#[cfg(unix)]
fn open_exclusive(path: &Path) -> io::Result<fs::File> {
    use std::os::unix::io::AsRawFd;

    let handle = open_lock_file(path, false, true, false)?;
    // SAFETY: `handle` owns a valid open descriptor for the duration of the call.
    if unsafe { libc::flock(handle.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(handle)
}

/// A held [`OsFs::try_lock`] lock: a handle of its own, so the lock's holder is this guard.
#[derive(Debug)]
struct OsFileLock {
    file: fs::File,
    #[cfg(all(feature = "model-trace", any(windows, target_os = "linux")))]
    trace: Option<trace::Guard>,
    #[cfg(windows)]
    start: u64,
    #[cfg(windows)]
    len: u64,
    #[cfg(windows)]
    overlapped: bool,
}

impl VfsLock for OsFileLock {}

impl Drop for OsFileLock {
    fn drop(&mut self) {
        // Windows releases a closed handle's locks only when the system gets to it, so a
        // successor taking the lock straight after the drop could still be refused.
        #[cfg(windows)]
        {
            #[cfg(feature = "model-trace")]
            if let Some(trace) = &self.trace {
                trace.release(|| {
                    let _ = unlock_range(&self.file, self.start, self.len, self.overlapped);
                });
                return;
            }
            let _ = unlock_range(&self.file, self.start, self.len, self.overlapped);
        }
        #[cfg(unix)]
        {
            #[cfg(all(target_os = "linux", feature = "model-trace"))]
            if let Some(trace) = &self.trace {
                trace.release(|| release_unix_lock(&self.file));
                return;
            }
            release_unix_lock(&self.file);
        }
    }
}

/// The `OVERLAPPED` that names file position `offset` to `LockFileEx` and `UnlockFileEx`.
#[cfg(windows)]
fn overlapped_at(offset: u64) -> windows_sys::Win32::System::IO::OVERLAPPED {
    use windows_sys::Win32::System::IO::{OVERLAPPED, OVERLAPPED_0, OVERLAPPED_0_0};
    OVERLAPPED {
        Internal: 0,
        InternalHigh: 0,
        Anonymous: OVERLAPPED_0 {
            Anonymous: OVERLAPPED_0_0 {
                Offset: offset as u32,
                OffsetHigh: (offset >> 32) as u32,
            },
        },
        hEvent: std::ptr::null_mut(),
    }
}

/// Locks `len` bytes of `file` from `start`, waiting for a conflicting holder if `wait`.
#[cfg(windows)]
fn lock_range(file: &fs::File, mode: LockMode, start: u64, len: u64, wait: bool) -> io::Result<()> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Storage::FileSystem::{
        LOCKFILE_EXCLUSIVE_LOCK, LOCKFILE_FAIL_IMMEDIATELY, LockFileEx,
    };

    let mut flags = if wait { 0 } else { LOCKFILE_FAIL_IMMEDIATELY };
    if mode == LockMode::Exclusive {
        flags |= LOCKFILE_EXCLUSIVE_LOCK;
    }
    let mut overlapped = overlapped_at(start);
    // SAFETY: the handle is open for the whole call, and the handle is synchronous, so the
    // call is complete before it returns and `overlapped` is not used after that.
    let locked = unsafe {
        LockFileEx(
            file.as_raw_handle(),
            flags,
            0,
            len as u32,
            (len >> 32) as u32,
            &mut overlapped,
        )
    };
    if locked == 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(())
    }
}

/// Waits for `event`, without waking early, until it is signalled or `deadline` has passed.
#[cfg(windows)]
fn wait_for_lock_event(event: &win_sync_sys::Event, deadline: Instant) -> io::Result<bool> {
    use std::os::windows::io::AsHandle;
    use std::time::Duration;
    use win_sync_sys::{WaitOutcome, wait_for_single_object};

    const LONGEST_WAIT: Duration = Duration::from_millis(u32::MAX as u64 - 1);
    loop {
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            return Ok(false);
        }
        match wait_for_single_object(event.as_handle(), Some(remaining.min(LONGEST_WAIT)))? {
            WaitOutcome::Signalled => return Ok(true),
            WaitOutcome::TimedOut => {}
            other => {
                return Err(io::Error::other(format!(
                    "a wait on a lock event ended as {other:?}"
                )));
            }
        }
    }
}

#[cfg(windows)]
fn finish_overlapped_lock(
    file: &fs::File,
    overlapped: &mut windows_sys::Win32::System::IO::OVERLAPPED,
) -> io::Result<()> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::System::IO::GetOverlappedResult;

    let mut transferred = 0;
    // SAFETY: the handle is live and the overlapped operation has been submitted; the call owns
    // the same stack storage until the kernel reports the terminal result.
    if unsafe {
        GetOverlappedResult(
            file.as_raw_handle(),
            overlapped,
            &mut transferred,
            true.into(),
        )
    } != 0
    {
        Ok(())
    } else {
        Err(io::Error::last_os_error())
    }
}

/// Locks a range on an overlapped handle, returning false only when the deadline's cancel won.
#[cfg(windows)]
enum CancelOutcome {
    Submitted,
    NotFound,
    Failed,
}

#[cfg(windows)]
fn lock_range_until_before_cancel(
    file: &fs::File,
    mode: LockMode,
    start: u64,
    len: u64,
    deadline: Instant,
    before_cancel: impl FnOnce(&win_sync_sys::Event),
    on_cancel: impl FnOnce(CancelOutcome),
) -> io::Result<bool> {
    use std::os::windows::io::{AsHandle, AsRawHandle};
    use win_sync_sys::ResetMode;
    use windows_sys::Win32::Foundation::{
        ERROR_IO_PENDING, ERROR_NOT_FOUND, ERROR_OPERATION_ABORTED,
    };
    use windows_sys::Win32::Storage::FileSystem::{LOCKFILE_EXCLUSIVE_LOCK, LockFileEx};
    use windows_sys::Win32::System::IO::CancelIoEx;

    let event = win_sync_sys::Event::new(ResetMode::Manual, false)?;
    let mut overlapped = overlapped_at(start);
    overlapped.hEvent = event.as_handle().as_raw_handle();
    let flags = if mode == LockMode::Exclusive {
        LOCKFILE_EXCLUSIVE_LOCK
    } else {
        0
    };
    // SAFETY: the handle and OVERLAPPED, including its event, stay live until the submitted
    // operation completes or is cancelled and completion has been observed.
    let started = unsafe {
        LockFileEx(
            file.as_raw_handle(),
            flags,
            0,
            len as u32,
            (len >> 32) as u32,
            &mut overlapped,
        )
    };
    if started != 0 {
        return Ok(true);
    }
    let submitted = io::Error::last_os_error();
    if submitted.raw_os_error() != Some(ERROR_IO_PENDING as i32) {
        return Err(submitted);
    }
    if wait_for_lock_event(&event, deadline)? {
        finish_overlapped_lock(file, &mut overlapped)?;
        return Ok(true);
    }
    before_cancel(&event);

    // SAFETY: CancelIoEx targets exactly this outstanding request on this live handle.
    let cancelled = unsafe { CancelIoEx(file.as_raw_handle(), &overlapped) };
    let cancellation_error = if cancelled == 0 {
        let error = io::Error::last_os_error();
        if error.raw_os_error() == Some(ERROR_NOT_FOUND as i32) {
            on_cancel(CancelOutcome::NotFound);
            None
        } else {
            on_cancel(CancelOutcome::Failed);
            Some(error)
        }
    } else {
        on_cancel(CancelOutcome::Submitted);
        None
    };
    match finish_overlapped_lock(file, &mut overlapped) {
        Ok(()) => Ok(true),
        Err(error) if error.raw_os_error() == Some(ERROR_OPERATION_ABORTED as i32) => Ok(false),
        Err(error) => Err(cancellation_error.unwrap_or(error)),
    }
}

/// Releases the lock `file` holds.
#[cfg(windows)]
fn unlock_range(file: &fs::File, start: u64, len: u64, overlapped: bool) -> io::Result<()> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Foundation::ERROR_IO_PENDING;
    use windows_sys::Win32::Storage::FileSystem::UnlockFileEx;

    let mut operation = overlapped_at(start);
    // SAFETY: the handle and operation stay live until this function observes completion.
    let unlocked = unsafe {
        UnlockFileEx(
            file.as_raw_handle(),
            0,
            len as u32,
            (len >> 32) as u32,
            &mut operation,
        )
    };
    if unlocked != 0 {
        return Ok(());
    }
    let error = io::Error::last_os_error();
    if !overlapped || error.raw_os_error() != Some(ERROR_IO_PENDING as i32) {
        return Err(error);
    }
    finish_overlapped_lock(file, &mut operation)
}

/// Takes an open-file-description lock on `len` bytes of `file` from `start`, waiting for a
/// conflicting holder if `wait`; a `len` of zero runs to the end of every position the file
/// could have.
///
/// Never a process-associated `fcntl` lock: any close of the file by its process releases
/// those, which would let one guard's drop release another's lock.
#[cfg(target_os = "linux")]
fn lock_range(file: &fs::File, mode: LockMode, start: u64, len: u64, wait: bool) -> io::Result<()> {
    use std::os::unix::io::AsRawFd;

    // SAFETY: `flock` is a plain C struct for which all-zero bytes are a valid value.
    let mut lock: libc::flock = unsafe { std::mem::zeroed() };
    lock.l_type = match mode {
        LockMode::Shared => libc::F_RDLCK,
        LockMode::Exclusive => libc::F_WRLCK,
    } as libc::c_short;
    lock.l_whence = libc::SEEK_SET as libc::c_short;
    let offset = |value: u64| {
        libc::off_t::try_from(value).map_err(|_| {
            io::Error::new(
                io::ErrorKind::InvalidInput,
                "the range lies past what this platform's file offsets hold",
            )
        })
    };
    lock.l_start = offset(start)?;
    lock.l_len = offset(len)?;
    let command = if wait {
        libc::F_OFD_SETLKW
    } else {
        libc::F_OFD_SETLK
    };
    loop {
        // SAFETY: the descriptor is open for the call and `lock` outlives it.
        if unsafe { libc::fcntl(file.as_raw_fd(), command, &lock) } == 0 {
            return Ok(());
        }
        let error = io::Error::last_os_error();
        if error.kind() != io::ErrorKind::Interrupted {
            return Err(error);
        }
    }
}

/// Takes a whole-file `flock` on `file`, waiting for a conflicting holder if `wait`, for a Unix
/// without open-file-description locks.
#[cfg(all(unix, not(target_os = "linux")))]
fn lock_whole_file(file: &fs::File, mode: LockMode, wait: bool) -> io::Result<()> {
    use std::os::unix::io::AsRawFd;

    let mut operation = match mode {
        LockMode::Shared => libc::LOCK_SH,
        LockMode::Exclusive => libc::LOCK_EX,
    };
    operation |= libc::LOCK_NB;
    loop {
        // SAFETY: the descriptor is open for the call.
        if unsafe { libc::flock(file.as_raw_fd(), operation) } == 0 {
            return Ok(());
        }
        let error = io::Error::last_os_error();
        if error.kind() == io::ErrorKind::Interrupted {
            continue;
        }
        if !wait || !is_contention(&error) {
            return Err(error);
        }
        #[expect(
            clippy::disallowed_methods,
            reason = "a waiting whole-file lock polls for grantability because flock does not wake every shared waiter"
        )]
        std::thread::sleep(std::time::Duration::from_millis(1));
    }
}

/// Locks all of `file`, which is open for reading and writing, waiting for a conflicting
/// holder if `wait`.
fn lock_file(file: &fs::File, mode: LockMode, wait: bool) -> io::Result<()> {
    #[cfg(windows)]
    {
        lock_range(file, mode, 0, u64::MAX, wait)
    }
    #[cfg(target_os = "linux")]
    {
        lock_range(file, mode, 0, 0, wait)
    }
    #[cfg(all(unix, not(target_os = "linux")))]
    {
        lock_whole_file(file, mode, wait)
    }
}

/// Whether `e`, from taking a lock, means another holder has the file.
fn is_lock_contention(e: &io::Error) -> bool {
    #[cfg(target_os = "linux")]
    {
        // An open-file-description lock reports a conflict as either.
        matches!(e.raw_os_error(), Some(libc::EAGAIN) | Some(libc::EACCES))
    }
    #[cfg(not(target_os = "linux"))]
    {
        is_contention(e)
    }
}

/// Opens the file at `path` on a handle of its own and locks all of it, waiting for a
/// conflicting holder if `wait`.
fn take_file_lock(
    path: &Path,
    op: &'static str,
    mode: LockMode,
    wait: bool,
    create: bool,
) -> VfsResult<Box<dyn VfsLock>> {
    let file = open_lock_file(path, false, create, false).map_err(|e| err(op, path, &e))?;
    #[cfg(all(feature = "model-trace", any(windows, target_os = "linux")))]
    let trace = if op == "lock_until" {
        None
    } else {
        trace::find(path)
    };
    #[cfg(all(feature = "model-trace", any(windows, target_os = "linux")))]
    let acquisition = trace.as_ref().map(|trace| trace.acquisition());
    #[cfg(all(feature = "model-trace", any(windows, target_os = "linux")))]
    if wait && let Some(trace) = &trace {
        trace.request(acquisition.expect("acquisition"), mode);
    }
    #[cfg(all(feature = "model-trace", any(windows, target_os = "linux")))]
    let result = if let Some(trace) = &trace
        && !wait
    {
        trace.immediate(acquisition.expect("acquisition"), mode, || {
            lock_file(&file, mode, wait)
        })
    } else {
        lock_file(&file, mode, wait)
    };
    #[cfg(not(all(feature = "model-trace", any(windows, target_os = "linux"))))]
    let result = lock_file(&file, mode, wait);
    match result {
        Ok(()) => {
            #[cfg(all(feature = "model-trace", any(windows, target_os = "linux")))]
            if wait && let Some(trace) = &trace {
                trace.grant(acquisition.expect("acquisition"));
            }
            Ok(Box::new(OsFileLock {
                file,
                #[cfg(all(feature = "model-trace", any(windows, target_os = "linux")))]
                trace: trace
                    .zip(acquisition)
                    .map(|(trace, proc)| trace.guard(proc)),
                #[cfg(windows)]
                start: 0,
                #[cfg(windows)]
                len: u64::MAX,
                #[cfg(windows)]
                overlapped: false,
            }))
        }
        Err(e) if is_lock_contention(&e) => {
            Err(VfsError::new(VfsErrorKind::Locked, op, e.to_string()).with_path(path))
        }
        Err(e) => Err(err(op, path, &e)),
    }
}

#[cfg(windows)]
fn take_file_lock_until(
    path: &Path,
    mode: LockMode,
    deadline: Instant,
) -> VfsResult<Box<dyn VfsLock>> {
    take_file_lock_until_before_cancel(path, mode, deadline, |_| {})
}

#[cfg(all(windows, test))]
pub(crate) fn lock_until_before_cancel(
    path: &Path,
    mode: LockMode,
    deadline: Instant,
    before_cancel: impl FnOnce(&win_sync_sys::Event),
) -> VfsResult<Box<dyn VfsLock>> {
    take_file_lock_until_before_cancel(path, mode, deadline, before_cancel)
}

#[cfg(windows)]
fn take_file_lock_until_before_cancel(
    path: &Path,
    mode: LockMode,
    deadline: Instant,
    before_cancel: impl FnOnce(&win_sync_sys::Event),
) -> VfsResult<Box<dyn VfsLock>> {
    let file = open_lock_file(path, false, true, true).map_err(|e| err("lock_until", path, &e))?;
    #[cfg(feature = "model-trace")]
    let trace = trace::find(path);
    #[cfg(feature = "model-trace")]
    let acquisition = trace.as_ref().map(|trace| trace.acquisition());
    #[cfg(feature = "model-trace")]
    if let Some(trace) = &trace {
        trace.bounded_request(acquisition.expect("acquisition"), mode);
    }
    let result = lock_range_until_before_cancel(
        &file,
        mode,
        0,
        u64::MAX,
        deadline,
        before_cancel,
        |outcome| {
            #[cfg(feature = "model-trace")]
            if let Some(trace) = &trace {
                use crate::model_trace::{Cancellation, LockAction};
                let outcome = match outcome {
                    CancelOutcome::Submitted => Cancellation::Submitted,
                    CancelOutcome::NotFound => Cancellation::NotFound,
                    CancelOutcome::Failed => Cancellation::Failed,
                };
                trace.record(
                    acquisition.expect("acquisition"),
                    true,
                    LockAction::Cancel { outcome },
                );
            }
            #[cfg(not(feature = "model-trace"))]
            let _ = outcome;
        },
    );
    match result {
        Ok(true) => {
            #[cfg(feature = "model-trace")]
            if let Some(trace) = &trace {
                trace.record(
                    acquisition.expect("acquisition"),
                    true,
                    crate::model_trace::LockAction::Grant,
                );
            }
            Ok(Box::new(OsFileLock {
                file,
                #[cfg(feature = "model-trace")]
                trace: trace
                    .zip(acquisition)
                    .map(|(trace, proc)| trace.bounded_guard(proc)),
                start: 0,
                len: u64::MAX,
                overlapped: true,
            }))
        }
        Ok(false) => {
            #[cfg(feature = "model-trace")]
            if let Some(trace) = &trace {
                trace.record(
                    acquisition.expect("acquisition"),
                    true,
                    crate::model_trace::LockAction::Expire,
                );
            }
            Err(VfsError::new(
                VfsErrorKind::TimedOut,
                "lock_until",
                "the lock wait's deadline passed",
            )
            .with_path(path))
        }
        Err(e) => Err(err("lock_until", path, &e)),
    }
}

/// How many staging names a publication tries before giving up. A name is already taken only when
/// a crashed process that had this one's process id left its staging sibling behind.
const STAGING_ATTEMPTS: usize = 16;

/// Publishes `contents` at `path` through the first staging sibling `next_staging` names that is
/// free, trying at most [`STAGING_ATTEMPTS`] of them. A taken staging name is skipped, never
/// removed: it may belong to a live process in another process-id namespace.
fn publish_staged(
    path: &Path,
    contents: &[u8],
    next_staging: impl FnMut() -> Option<PathBuf>,
) -> VfsResult<()> {
    publish_staged_with(path, contents, next_staging, |staging| {
        fs::remove_file(staging)
    })
}

fn publish_staged_with(
    path: &Path,
    contents: &[u8],
    mut next_staging: impl FnMut() -> Option<PathBuf>,
    mut remove_staging: impl FnMut(&Path) -> io::Result<()>,
) -> VfsResult<()> {
    let mut opened = None;
    for _ in 0..STAGING_ATTEMPTS {
        let Some(staging) = next_staging() else {
            return Err(VfsError::new(
                VfsErrorKind::InvalidInput,
                "publish_new",
                "the path names no file",
            )
            .with_path(path));
        };
        match OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&staging)
        {
            Ok(file) => {
                opened = Some((file, staging));
                break;
            }
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => {}
            Err(e) => return Err(err("publish_new", path, &e)),
        }
    }
    // Not `AlreadyExists`: that would claim the target is taken.
    let Some((mut file, staging)) = opened else {
        return Err(VfsError::new(
            VfsErrorKind::Other,
            "publish_new",
            "every staging name tried was taken",
        )
        .with_path(path));
    };
    let staged = file.write_all(contents).and_then(|()| file.sync_all());
    drop(file);
    let published = staged.and_then(|()| place_without_replacing(&staging, path, contents));
    // Unix placement leaves two names; cleanup is part of publication, not a best-effort step.
    #[cfg(not(windows))]
    let published = published.and_then(|()| remove_staging(&staging));
    if published.is_err() {
        let _ = remove_staging(&staging);
    }
    published.map_err(|e| err("publish_new", path, &e))
}

/// Gives the staged file the name `path`, failing where anything has that name.
///
/// A hard link, which a replacing rename would not be. The caller removes the staging name so
/// the file has only one name when publication returns success.
#[cfg(not(windows))]
fn place_without_replacing(staging: &Path, path: &Path, _contents: &[u8]) -> io::Result<()> {
    fs::hard_link(staging, path)?;
    #[cfg(feature = "model-trace")]
    durability_trace::publish(path, _contents);
    Ok(())
}

/// Gives the staged file the name `path`, failing where anything has that name.
///
/// A move without `MOVEFILE_REPLACE_EXISTING`, not a hard link: Windows refuses for a while to
/// remove the last name of a file whose other name was removed while an outside opener (a scanner
/// of new files) still held it, so a linked-then-unlinked file could not be replaced by a rename.
#[cfg(windows)]
fn place_without_replacing(staging: &Path, path: &Path, _contents: &[u8]) -> io::Result<()> {
    use windows_sys::Win32::Storage::FileSystem::MoveFileExW;

    let (from, to) = (wide_path(staging)?, wide_path(path)?);
    // SAFETY: both are NUL-terminated wide strings that outlive the call.
    if unsafe { MoveFileExW(from.as_ptr(), to.as_ptr(), 0) } == 0 {
        return Err(io::Error::last_os_error());
    }
    #[cfg(feature = "model-trace")]
    durability_trace::publish(path, _contents);
    Ok(())
}

/// `path` made absolute as a NUL-terminated wide string for a Win32 call that takes a name, with
/// the long-path prefix when it is longer than `MAX_PATH`.
#[cfg(windows)]
fn wide_path(path: &Path) -> io::Result<Vec<u16>> {
    use std::os::windows::ffi::OsStrExt;
    use std::path::{Component, Prefix};
    use windows_sys::Win32::Foundation::MAX_PATH;

    let absolute = std::path::absolute(path)?;
    let mut units: Vec<_> = absolute.as_os_str().encode_wide().chain(Some(0)).collect();
    if units.len() > MAX_PATH as usize
        && let Some(Component::Prefix(prefix)) = absolute.components().next()
    {
        match prefix.kind() {
            Prefix::Disk(_) => {
                units.splice(..0, r"\\?\".encode_utf16());
            }
            Prefix::UNC(_, _) => {
                units.splice(..2, r"\\?\UNC\".encode_utf16());
            }
            _ => {}
        }
    }
    Ok(units)
}

/// A sibling of `path` to stage a publication in, unique to this process and call.
fn publishing_path(path: &Path) -> Option<PathBuf> {
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let mut name: OsString = path.file_name()?.to_os_string();
    name.push(format!(
        "{}{}-{}",
        crate::PUBLISHING_INFIX,
        std::process::id(),
        NEXT.fetch_add(1, Ordering::Relaxed)
    ));
    Some(path.with_file_name(name))
}

/// Opens a directory handle that `sync_all` can flush.
#[cfg(unix)]
fn open_dir_for_sync(path: &Path) -> io::Result<fs::File> {
    fs::File::open(path)
}

/// `FILE_FLAG_BACKUP_SEMANTICS` -- required to open a directory handle at all.
#[cfg(windows)]
const FILE_FLAG_BACKUP_SEMANTICS: u32 = 0x0200_0000;

/// Opens a directory handle that `sync_all` (`FlushFileBuffers`) can flush.
///
/// `FlushFileBuffers` needs a write-capable handle, and a directory handle needs
/// backup semantics. Win32 does not document what flushing a directory handle
/// persists; this is the strongest request the platform offers for the directory's
/// entries, and any failure is surfaced to the caller.
#[cfg(windows)]
fn open_dir_for_sync(path: &Path) -> io::Result<fs::File> {
    use std::os::windows::fs::OpenOptionsExt;

    OpenOptions::new()
        .read(true)
        .write(true)
        .custom_flags(FILE_FLAG_BACKUP_SEMANTICS)
        .open(path)
}

/// `ERROR_SHARING_VIOLATION` -- another handle holds the file with an
/// incompatible share mode.
#[cfg(windows)]
const ERROR_SHARING_VIOLATION: i32 = 32;

/// `ERROR_LOCK_VIOLATION` -- a byte-range lock refused the access.
#[cfg(windows)]
const ERROR_LOCK_VIOLATION: i32 = 33;

/// Whether `e` means "someone else holds this", as opposed to a real failure.
///
/// Contention arrives as a platform-specific errno that `io::ErrorKind` does not
/// name, so it must be recognised here rather than left to fold into
/// [`VfsErrorKind::Other`] -- the caller's whole decision turns on this
/// distinction.
fn is_contention(e: &io::Error) -> bool {
    #[cfg(windows)]
    {
        matches!(
            e.raw_os_error(),
            Some(ERROR_SHARING_VIOLATION) | Some(ERROR_LOCK_VIOLATION)
        )
    }
    #[cfg(unix)]
    {
        // `flock` reports contention as `EWOULDBLOCK` only. `EACCES` comes from the
        // open that precedes it, so it is a permission problem, not a holder.
        e.raw_os_error() == Some(libc::EWOULDBLOCK)
    }
}

/// The error of a file operation on `path`: Windows refuses to open or remove a directory as a
/// file with access denied, which the contract reports as [`VfsErrorKind::IsADirectory`].
fn file_op_err(op: &'static str, path: &Path, e: &io::Error) -> VfsError {
    if e.kind() == io::ErrorKind::PermissionDenied
        && fs::metadata(path).is_ok_and(|metadata| metadata.is_dir())
    {
        return VfsError::new(VfsErrorKind::IsADirectory, op, "is a directory").with_path(path);
    }
    err(op, path, e)
}

impl Vfs for OsFs {
    fn read(&self, path: &Path) -> VfsResult<Vec<u8>> {
        validate_path_components(path, "read")?;
        fs::read(path).map_err(|e| file_op_err("read", path, &e))
    }

    fn read_at(&self, path: &Path, offset: u64, len: usize) -> VfsResult<Vec<u8>> {
        validate_path_components(path, "read_at")?;
        let file = fs::File::open(path).map_err(|e| file_op_err("read_at", path, &e))?;
        let metadata = file.metadata().map_err(|e| err("read_at", path, &e))?;
        // Unix opens a directory for reading; checked before the range so an empty or
        // past-the-end read cannot succeed on one.
        if metadata.is_dir() {
            return Err(
                VfsError::new(VfsErrorKind::IsADirectory, "read_at", "is a directory")
                    .with_path(path),
            );
        }
        let file_len = metadata.len();
        // Bounded by what the file holds, so a `len` larger than the file allocates nothing
        // for the difference.
        let wanted = file_len
            .saturating_sub(offset)
            .min(u64::try_from(len).unwrap_or(u64::MAX));
        let no_room = || {
            VfsError::new(
                VfsErrorKind::StorageFull,
                "read_at",
                "the range is larger than memory can hold",
            )
            .with_path(path)
        };
        if wanted > MAX_READ_AT_BYTES {
            return Err(no_room());
        }
        let wanted = usize::try_from(wanted).map_err(|_| no_room())?;
        let mut bytes = Vec::new();
        bytes.try_reserve_exact(wanted).map_err(|_| no_room())?;
        bytes.resize(wanted, 0);
        let mut filled = 0usize;
        while filled < bytes.len() {
            let read = read_positioned(&file, &mut bytes[filled..], offset + filled as u64)
                .map_err(|e| err("read_at", path, &e))?;
            if read == 0 {
                // The file shrank under the read; what was there is what there is.
                break;
            }
            filled += read;
        }
        bytes.truncate(filled);
        Ok(bytes)
    }

    fn write(&self, path: &Path, contents: &[u8]) -> VfsResult<()> {
        validate_path_components(path, "write")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        let result = fs::write(path, contents).map_err(|e| err("write", path, &e));
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let Some(trace) = &trace
        {
            trace.record(crate::model_trace::VfsDurabilityAction::Write {
                path: durability_trace::path(trace, path),
                value: crate::model_trace::durability::contents(contents),
            });
        }
        result
    }

    fn append(&self, path: &Path, contents: &[u8]) -> VfsResult<()> {
        validate_path_components(path, "append")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        #[cfg(feature = "model-trace")]
        let mut value = if trace.is_some() {
            let mut value = durability_trace::bytes(path).map_err(|e| err("append", path, &e))?;
            value.try_reserve(contents.len()).map_err(|_| {
                VfsError::new(
                    VfsErrorKind::StorageFull,
                    "append",
                    "durability trace result too large",
                )
                .with_path(path)
            })?;
            value.extend_from_slice(contents);
            Some(value)
        } else {
            None
        };
        let mut file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(path)
            .map_err(|e| err("append", path, &e))?;
        let result = file
            .write_all(contents)
            .map_err(|e| err("append", path, &e));
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let (Some(trace), Some(value)) = (&trace, value.take())
        {
            trace.record(crate::model_trace::VfsDurabilityAction::AppendFile {
                path: durability_trace::path(trace, path),
                suffix: crate::model_trace::durability::contents(contents),
                value: crate::model_trace::durability::contents(&value),
            });
        }
        result
    }

    fn truncate(&self, path: &Path, len: u64) -> VfsResult<()> {
        validate_path_components(path, "truncate")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        #[cfg(feature = "model-trace")]
        let value = if trace.is_some() {
            let size = usize::try_from(len).map_err(|_| {
                VfsError::new(
                    VfsErrorKind::InvalidInput,
                    "truncate",
                    "durability trace result too large",
                )
                .with_path(path)
            })?;
            let mut value = durability_trace::bytes(path).map_err(|e| err("truncate", path, &e))?;
            value
                .try_reserve(size.saturating_sub(value.len()))
                .map_err(|_| {
                    VfsError::new(
                        VfsErrorKind::StorageFull,
                        "truncate",
                        "durability trace result too large",
                    )
                    .with_path(path)
                })?;
            value.resize(size, 0);
            Some(value)
        } else {
            None
        };
        let file = OpenOptions::new()
            .write(true)
            .open(path)
            .map_err(|e| err("truncate", path, &e))?;
        let result = file.set_len(len).map_err(|e| err("truncate", path, &e));
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let (Some(trace), Some(value)) = (&trace, value)
        {
            trace.record(crate::model_trace::VfsDurabilityAction::Truncate {
                path: durability_trace::path(trace, path),
                len,
                value: crate::model_trace::durability::contents(&value),
            });
        }
        result
    }

    fn fsync(&self, path: &Path) -> VfsResult<()> {
        validate_path_components(path, "fsync")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        let meta = fs::metadata(path).map_err(|e| err("fsync", path, &e))?;
        let result = if meta.is_dir() {
            open_dir_for_sync(path)
                .and_then(|dir| dir.sync_all())
                .map_err(|e| err("fsync", path, &e))
        } else {
            // Windows FlushFileBuffers needs a write-capable handle; Unix syncs
            // fine from a read handle (and read avoids failing on read-only
            // files that have no pending writes to flush).
            #[cfg(windows)]
            let opened = OpenOptions::new().write(true).open(path);
            #[cfg(not(windows))]
            let opened = OpenOptions::new().read(true).open(path);
            let file = opened.map_err(|e| err("fsync", path, &e))?;
            file.sync_all().map_err(|e| err("fsync", path, &e))
        };
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let Some(trace) = &trace
        {
            let path = durability_trace::path(trace, path);
            trace.record(if meta.is_dir() {
                crate::model_trace::VfsDurabilityAction::SyncDir { path }
            } else {
                crate::model_trace::VfsDurabilityAction::SyncFile { path }
            });
        }
        result
    }

    fn rename(&self, from: &Path, to: &Path) -> VfsResult<()> {
        validate_path_components(from, "rename")?;
        validate_path_components(to, "rename")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[from, to]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        #[cfg(feature = "model-trace")]
        let pairs = if let Some(trace) = &trace {
            if durability_trace::key_exact(from).map_err(|e| err("rename", from, &e))?
                == durability_trace::key_exact(to).map_err(|e| err("rename", to, &e))?
            {
                None
            } else if durability_trace::key(from).map_err(|e| err("rename", from, &e))?
                == durability_trace::key(to).map_err(|e| err("rename", to, &e))?
            {
                // A spelling-only rename has no move pairs; it is recorded as Rename below.
                Some(Vec::new())
            } else {
                Some(
                    durability_trace::move_pairs(trace, from, to)
                        .map_err(|e| err("rename", from, &e))?,
                )
            }
        } else {
            None
        };
        let result = fs::rename(from, to).map_err(|e| err("rename", from, &e));
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let (Some(trace), Some(pairs)) = (&trace, pairs)
        {
            let from = durability_trace::path(trace, from);
            let to = durability_trace::path(trace, to);
            trace.record(if from == to {
                crate::model_trace::VfsDurabilityAction::Rename { path: from }
            } else {
                crate::model_trace::VfsDurabilityAction::Move { from, to, pairs }
            });
        }
        result
    }

    fn copy_file(&self, from: &Path, to: &Path) -> VfsResult<u64> {
        validate_path_components(from, "copy_file")?;
        validate_path_components(to, "copy_file")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[from, to]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        let result = copy::copy_file(from, to).map(|(copied, _)| copied);
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let Some(trace) = &trace
        {
            trace.record(crate::model_trace::VfsDurabilityAction::Copy {
                from: durability_trace::path(trace, from),
                to: durability_trace::path(trace, to),
                value: None,
            });
        }
        result
    }

    fn remove_file(&self, path: &Path) -> VfsResult<()> {
        validate_path_components(path, "remove_file")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        let result = fs::remove_file(path).map_err(|e| file_op_err("remove_file", path, &e));
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let Some(trace) = &trace
        {
            trace.record(crate::model_trace::VfsDurabilityAction::RemoveFile {
                path: durability_trace::path(trace, path),
            });
        }
        result
    }

    fn create_dir(&self, path: &Path) -> VfsResult<()> {
        validate_path_components(path, "create_dir")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        let result = fs::create_dir(path).map_err(|e| err("create_dir", path, &e));
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let Some(trace) = &trace
        {
            trace.record(crate::model_trace::VfsDurabilityAction::CreateDir {
                path: durability_trace::path(trace, path),
            });
        }
        result
    }

    fn create_dir_all(&self, path: &Path) -> VfsResult<()> {
        validate_path_components(path, "create_dir_all")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        #[cfg(feature = "model-trace")]
        let existed = if trace.is_some() {
            durability_trace::exists(path).map_err(|e| err("create_dir_all", path, &e))?
        } else {
            false
        };
        let result = fs::create_dir_all(path).map_err(|e| err("create_dir_all", path, &e));
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && !existed
            && let Some(trace) = &trace
        {
            trace.record(crate::model_trace::VfsDurabilityAction::CreateDirAll {
                path: durability_trace::path(trace, path),
            });
        }
        result
    }

    fn remove_dir(&self, path: &Path) -> VfsResult<()> {
        validate_path_components(path, "remove_dir")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        let result = fs::remove_dir(path).map_err(|e| err("remove_dir", path, &e));
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let Some(trace) = &trace
        {
            trace.record(crate::model_trace::VfsDurabilityAction::RemoveDir {
                path: durability_trace::path(trace, path),
            });
        }
        result
    }

    fn remove_dir_all(&self, path: &Path) -> VfsResult<()> {
        validate_path_components(path, "remove_dir_all")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        let result = fs::remove_dir_all(path).map_err(|e| err("remove_dir_all", path, &e));
        #[cfg(feature = "model-trace")]
        if result.is_ok()
            && let Some(trace) = &trace
        {
            trace.record(crate::model_trace::VfsDurabilityAction::RemoveTree {
                path: durability_trace::path(trace, path),
            });
        }
        result
    }

    fn read_dir(&self, path: &Path) -> VfsResult<Vec<DirEntry>> {
        validate_path_components(path, "read_dir")?;
        let mut entries = Vec::new();
        for entry in fs::read_dir(path).map_err(|e| err("read_dir", path, &e))? {
            let entry = entry.map_err(|e| err("read_dir", path, &e))?;
            let file_type = file_type_of(entry.file_type().map_err(|e| err("read_dir", path, &e))?);
            let file_name = entry.file_name().into_string().map_err(|_| {
                VfsError::new(
                    VfsErrorKind::InvalidInput,
                    "read_dir",
                    "a directory entry is not valid UTF-8",
                )
                .with_path(path)
            })?;
            entries.push(DirEntry {
                file_name,
                file_type,
            });
        }
        Ok(entries)
    }

    fn metadata(&self, path: &Path) -> VfsResult<Metadata> {
        validate_path_components(path, "metadata")?;
        let meta = fs::metadata(path).map_err(|e| err("metadata", path, &e))?;
        let file_type = file_type_of(meta.file_type());
        Ok(Metadata {
            file_type,
            // The platform's size of a directory is its own bookkeeping, not a length.
            len: if file_type == FileType::Dir {
                0
            } else {
                meta.len()
            },
        })
    }

    fn lock_exclusive(&self, path: &Path) -> VfsResult<Box<dyn VfsLock>> {
        validate_path_components(path, "lock_exclusive")?;
        match open_exclusive(path) {
            Ok(handle) => Ok(Box::new(OsLock { handle })),
            Err(e) if is_contention(&e) => {
                Err(
                    VfsError::new(VfsErrorKind::Locked, "lock_exclusive", e.to_string())
                        .with_path(path),
                )
            }
            Err(e) => Err(err("lock_exclusive", path, &e)),
        }
    }

    fn try_lock(&self, path: &Path, mode: LockMode) -> VfsResult<Box<dyn VfsLock>> {
        validate_path_components(path, "try_lock")?;
        take_file_lock(path, "try_lock", mode, false, true)
    }

    fn lock(&self, path: &Path, mode: LockMode) -> VfsResult<Box<dyn VfsLock>> {
        validate_path_components(path, "lock")?;
        take_file_lock(path, "lock", mode, true, true)
    }

    #[cfg(windows)]
    fn lock_until(
        &self,
        path: &Path,
        mode: LockMode,
        deadline: Instant,
    ) -> VfsResult<Box<dyn VfsLock>> {
        validate_path_components(path, "lock_until")?;
        take_file_lock_until(path, mode, deadline)
    }

    #[cfg(unix)]
    fn lock_until(
        &self,
        path: &Path,
        mode: LockMode,
        deadline: std::time::Instant,
    ) -> VfsResult<Box<dyn VfsLock>> {
        validate_path_components(path, "lock_until")?;
        unix_wait::lock_until(path, mode, deadline)
    }

    fn lock_existing(&self, path: &Path, mode: LockMode) -> VfsResult<Box<dyn VfsLock>> {
        validate_path_components(path, "lock_existing")?;
        take_file_lock(path, "lock_existing", mode, true, false)
    }

    fn publish_new(&self, path: &Path, contents: &[u8]) -> VfsResult<()> {
        validate_path_components(path, "publish_new")?;
        #[cfg(feature = "model-trace")]
        let trace = durability_trace::find(&[path]);
        #[cfg(feature = "model-trace")]
        let _order = trace.as_ref().map(|trace| trace.order());
        publish_staged(path, contents, || publishing_path(path))
    }

    fn is_os_filesystem(&self) -> bool {
        true
    }

    fn boot_identity(&self) -> VfsResult<Vec<u8>> {
        boot_identity()
    }

    fn open_output(&self, path: &Path) -> VfsResult<fs::File> {
        validate_path_components(path, "open_output")?;
        // `std`'s default share mode on Windows already admits concurrent readers
        // and Unix imposes none, so a tailing reader can open the file meanwhile.
        OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(true)
            .open(path)
            .map_err(|e| err("open_output", path, &e))
    }
}

/// The identity the kernel generates for each boot.
#[cfg(target_os = "linux")]
fn boot_identity() -> VfsResult<Vec<u8>> {
    const BOOT_ID: &str = "/proc/sys/kernel/random/boot_id";
    let mut id = fs::read(BOOT_ID).map_err(|e| err("boot_identity", Path::new(BOOT_ID), &e))?;
    id.truncate(id.trim_ascii_end().len());
    Ok(id)
}

/// The boot sequence number the kernel keeps in `KUSER_SHARED_DATA`, which it advances at every
/// boot.
#[cfg(windows)]
fn boot_identity() -> VfsResult<Vec<u8>> {
    use windows_sys::Wdk::System::SystemServices::KUSER_SHARED_DATA;
    /// Where the kernel maps `KUSER_SHARED_DATA` in every user-mode process
    /// (`MM_SHARED_USER_DATA_VA`).
    const SHARED_USER_DATA: usize = 0x7FFE_0000;
    let boot_id: *const u32 = std::ptr::with_exposed_provenance(
        SHARED_USER_DATA + std::mem::offset_of!(KUSER_SHARED_DATA, BootId),
    );
    // SAFETY: the kernel maps the shared data read-only at this address in every user-mode process
    // for the process's whole life, and `BootId` is an aligned `u32` within it.
    let boot_id = unsafe { boot_id.read_volatile() };
    Ok(boot_id.to_le_bytes().to_vec())
}

/// The kernel boot time, represented as the same fixed-width pair on every Apple target.
#[cfg(any(target_os = "macos", target_os = "ios", target_os = "tvos"))]
fn boot_identity() -> VfsResult<Vec<u8>> {
    // SAFETY: `sysctl` writes one `timeval` when the buffer and length describe it.
    let mut value: libc::timeval = unsafe { std::mem::zeroed() };
    let mut length = std::mem::size_of_val(&value);
    let mut name = [libc::CTL_KERN, libc::KERN_BOOTTIME];
    let result = unsafe {
        libc::sysctl(
            name.as_mut_ptr(),
            name.len() as u32,
            (&mut value as *mut libc::timeval).cast(),
            &mut length,
            std::ptr::null_mut(),
            0,
        )
    };
    if result != 0 {
        return Err(err(
            "boot_identity",
            Path::new(""),
            &io::Error::last_os_error(),
        ));
    }
    if length != std::mem::size_of::<libc::timeval>() {
        return Err(VfsError::new(
            VfsErrorKind::Other,
            "boot_identity",
            "the kernel returned an incomplete boot time",
        ));
    }
    let mut identity = Vec::with_capacity(16);
    identity.extend_from_slice(&(value.tv_sec as i64).to_le_bytes());
    identity.extend_from_slice(&(value.tv_usec as i64).to_le_bytes());
    Ok(identity)
}

#[cfg(not(any(
    target_os = "linux",
    windows,
    target_os = "macos",
    target_os = "ios",
    target_os = "tvos"
)))]
fn boot_identity() -> VfsResult<Vec<u8>> {
    Err(VfsError::new(
        VfsErrorKind::Unsupported,
        "boot_identity",
        "this platform offers no boot identity",
    ))
}
