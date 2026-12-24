// Copyright (c) Michael Grier.

//! [`OsFs`](super::OsFs)'s file copy: offloaded only where the platform guarantees the copy shares
//! no storage with its source, and otherwise copied in chunks through a buffer of our own
//! (DESIGN-NOTES "A copy shares no storage with its source").
//!
//! `std::fs::copy` and `std::io::copy` between files are never used: on Linux they reach
//! `copy_file_range`, which reflinks on Btrfs and XFS, and on macOS they clone.

use std::fs::{File, OpenOptions};
use std::io::{self, Read, Write};
use std::path::Path;

use super::{err, file_op_err};
use crate::{COPY_CHUNK_BYTES, VfsError, VfsErrorKind, VfsResult};

#[cfg(test)]
mod tests;

/// How a copy was made.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum CopyPath {
    /// Without the bytes passing through this process.
    Offloaded,
    /// In chunks through this process's own buffer.
    Chunked,
}

/// Copies `from` to `to`, offloading where the platform guarantees no sharing, and reports how.
pub(crate) fn copy_file(from: &Path, to: &Path) -> VfsResult<(u64, CopyPath)> {
    copy_file_with(from, to, offloaded)
}

fn copy_file_with(
    from: &Path,
    to: &Path,
    offload: impl FnOnce(&File, &Path, &Path) -> VfsResult<Option<u64>>,
) -> VfsResult<(u64, CopyPath)> {
    let mut source = open_source(from)?;
    if from == to {
        return Err(same_file(to));
    }
    refuse_same_destination(&source, to)?;
    if let Some(copied) = offload(&source, from, to)? {
        return Ok((copied, CopyPath::Offloaded));
    }
    copy_in_chunks(&mut source, from, to).map(|copied| (copied, CopyPath::Chunked))
}

/// Opens the source, refusing a directory, before the destination is touched.
fn open_source(from: &Path) -> VfsResult<File> {
    let source = File::open(from).map_err(|e| file_op_err("copy_file", from, &e))?;
    let metadata = source.metadata().map_err(|e| err("copy_file", from, &e))?;
    if metadata.is_dir() {
        return Err(
            VfsError::new(VfsErrorKind::IsADirectory, "copy_file", "is a directory")
                .with_path(from),
        );
    }
    Ok(source)
}

/// The source and destination must not alias, even when their paths differ.
fn same_file(to: &Path) -> VfsError {
    VfsError::new(
        VfsErrorKind::InvalidInput,
        "copy_file",
        "source and destination name the same file",
    )
    .with_path(to)
}

fn refuse_same_destination(source: &File, to: &Path) -> VfsResult<()> {
    let destination = match File::open(to) {
        Ok(destination) => destination,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(()),
        Err(e) => return Err(err("copy_file", to, &e)),
    };
    refuse_same_handle(source, &destination, to)
}

fn refuse_same_handle(source: &File, destination: &File, to: &Path) -> VfsResult<()> {
    if same_handle(source, destination).map_err(|e| err("copy_file", to, &e))? {
        return Err(same_file(to));
    }
    Ok(())
}

#[cfg(unix)]
fn same_handle(source: &File, destination: &File) -> io::Result<bool> {
    use std::os::unix::fs::MetadataExt;
    let source = source.metadata()?;
    let destination = destination.metadata()?;
    Ok(source.dev() == destination.dev() && source.ino() == destination.ino())
}

#[cfg(windows)]
fn same_handle(source: &File, destination: &File) -> io::Result<bool> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Storage::FileSystem::{
        BY_HANDLE_FILE_INFORMATION, GetFileInformationByHandle,
    };
    fn identity(file: &File) -> io::Result<(u32, u64)> {
        let mut info: BY_HANDLE_FILE_INFORMATION = unsafe { std::mem::zeroed() };
        // SAFETY: the handle is open and info is a valid out-parameter.
        if unsafe { GetFileInformationByHandle(file.as_raw_handle(), &raw mut info) } == 0 {
            return Err(io::Error::last_os_error());
        }
        Ok((
            info.dwVolumeSerialNumber,
            u64::from(info.nFileIndexHigh) << 32 | u64::from(info.nFileIndexLow),
        ))
    }
    Ok(identity(source)? == identity(destination)?)
}

#[cfg(not(any(unix, windows)))]
fn same_handle(_source: &File, _destination: &File) -> io::Result<bool> {
    Ok(false)
}

/// Creates the destination, checking identity before truncating it for writing.
fn open_destination(source: &File, to: &Path) -> VfsResult<File> {
    let destination = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(false)
        .open(to)
        .map_err(|e| err("copy_file", to, &e))?;
    refuse_same_handle(source, &destination, to)?;
    destination
        .set_len(0)
        .map_err(|e| err("copy_file", to, &e))?;
    Ok(destination)
}

/// Copies the rest of `source` to `to` through a buffer of this process's, as new data.
pub(crate) fn copy_in_chunks(source: &mut File, from: &Path, to: &Path) -> VfsResult<u64> {
    let mut destination = open_destination(source, to)?;
    let mut buffer = vec![0u8; COPY_CHUNK_BYTES];
    let mut copied = 0u64;
    loop {
        let read = match source.read(&mut buffer) {
            Ok(0) => break,
            Ok(read) => read,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(err("copy_file", from, &e)),
        };
        destination
            .write_all(&buffer[..read])
            .map_err(|e| err("copy_file", to, &e))?;
        copied += read as u64;
    }
    Ok(copied)
}

/// The most `sendfile` moves in one call on Linux.
#[cfg(target_os = "linux")]
const SENDFILE_MAX_BYTES: usize = 0x7fff_f000;

/// `sendfile` moves the bytes inside the kernel as ordinary writes to the destination and never
/// remaps the source's extents, unlike `copy_file_range`. A refusal before anything is copied --
/// a file system that does not support it -- leaves the copy to the chunked path.
#[cfg(target_os = "linux")]
fn offloaded(source: &File, _from: &Path, to: &Path) -> VfsResult<Option<u64>> {
    offloaded_with(source, to, sendfile)
}

#[cfg(target_os = "linux")]
fn sendfile(source: &File, destination: &File) -> io::Result<usize> {
    use std::os::fd::AsRawFd;

    // SAFETY: both descriptors are open for the duration of the call, and a null offset
    // makes the kernel read from, and advance, the source's own position.
    let sent = unsafe {
        libc::sendfile(
            destination.as_raw_fd(),
            source.as_raw_fd(),
            std::ptr::null_mut(),
            SENDFILE_MAX_BYTES,
        )
    };
    if sent < 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(sent as usize)
    }
}

#[cfg(target_os = "linux")]
fn offloaded_with(
    source: &File,
    to: &Path,
    mut send: impl FnMut(&File, &File) -> io::Result<usize>,
) -> VfsResult<Option<u64>> {
    let destination = open_destination(source, to)?;
    let mut copied = 0u64;
    loop {
        match send(source, &destination) {
            Ok(0) => return Ok(Some(copied)),
            Ok(sent) => copied += sent as u64,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => {
                let unsupported = matches!(
                    e.raw_os_error(),
                    Some(libc::EINVAL | libc::ENOSYS | libc::EOPNOTSUPP)
                );
                if copied == 0 && unsupported {
                    return Ok(None);
                }
                return Err(err("copy_file", to, &e));
            }
        }
    }
}

/// `CopyFile2` with offload refused, on a destination volume that cannot share blocks: one that is
/// local and does not report `FILE_SUPPORTS_BLOCK_REFCOUNTING`. Any other volume, or one that
/// cannot be asked, leaves the copy to the chunked path.
#[cfg(windows)]
fn offloaded(_source: &File, from: &Path, to: &Path) -> VfsResult<Option<u64>> {
    use windows_sys::Win32::Storage::FileSystem::{
        COPY_FILE_NO_OFFLOAD, COPYFILE2_EXTENDED_PARAMETERS, CopyFile2,
    };

    if !destination_volume_cannot_share(to) {
        return Ok(None);
    }
    let from_wide = super::wide_path(from).map_err(|e| err("copy_file", from, &e))?;
    let to_wide = super::wide_path(to).map_err(|e| err("copy_file", to, &e))?;
    let parameters = COPYFILE2_EXTENDED_PARAMETERS {
        dwSize: std::mem::size_of::<COPYFILE2_EXTENDED_PARAMETERS>() as u32,
        dwCopyFlags: COPY_FILE_NO_OFFLOAD,
        ..Default::default()
    };
    // SAFETY: both names are NUL-terminated wide strings and the parameters a fully initialized
    // structure, all outliving the call; no progress routine or cancel flag is passed.
    let result = unsafe { CopyFile2(from_wide.as_ptr(), to_wide.as_ptr(), &parameters) };
    if result < 0 {
        return Err(err("copy_file", to, &hresult_error(result)));
    }
    let copied = std::fs::metadata(to)
        .map_err(|e| err("copy_file", to, &e))?
        .len();
    Ok(Some(copied))
}

/// The `io::Error` for a failed `HRESULT`: the Win32 error it wraps when it wraps one.
#[cfg(windows)]
fn hresult_error(result: windows_sys::core::HRESULT) -> io::Error {
    /// The facility and severity bits of an `HRESULT` that wraps a Win32 error code.
    const FACILITY_WIN32_FAILURE: u32 = 0x8007_0000;
    let bits = result as u32;
    if bits & 0xFFFF_0000 == FACILITY_WIN32_FAILURE {
        io::Error::from_raw_os_error((bits & 0xFFFF) as i32)
    } else {
        io::Error::other(format!("CopyFile2 failed with {bits:#010x}"))
    }
}

/// Whether the volume `to` would be created on is local and cannot share blocks between files.
///
/// Asked of the destination's parent directory through a handle, so a mount point or link on the
/// way is followed to the volume the file will be on. Any failure to ask answers no.
#[cfg(windows)]
pub(crate) fn destination_volume_cannot_share(to: &Path) -> bool {
    use std::os::windows::fs::OpenOptionsExt;
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Storage::FileSystem::{
        FILE_REMOTE_PROTOCOL_INFO, FileRemoteProtocolInfo, GetFileInformationByHandleEx,
        GetVolumeInformationByHandleW,
    };
    use windows_sys::Win32::System::SystemServices::FILE_SUPPORTS_BLOCK_REFCOUNTING;

    let Some(parent) = to.parent() else {
        return false;
    };
    let Ok(directory) = OpenOptions::new()
        .read(true)
        .custom_flags(super::FILE_FLAG_BACKUP_SEMANTICS)
        .open(parent)
    else {
        return false;
    };
    let handle = directory.as_raw_handle();

    let mut remote = FILE_REMOTE_PROTOCOL_INFO::default();
    // SAFETY: the handle is open, and the buffer is a structure of the size passed.
    let is_remote = unsafe {
        GetFileInformationByHandleEx(
            handle,
            FileRemoteProtocolInfo,
            (&raw mut remote).cast(),
            std::mem::size_of::<FILE_REMOTE_PROTOCOL_INFO>() as u32,
        )
    } != 0;
    if is_remote {
        return false;
    }

    let mut flags = 0u32;
    // SAFETY: the handle is open; only the flags are asked for, into a live `u32`, and the
    // buffers not asked for are null with zero length.
    let answered = unsafe {
        GetVolumeInformationByHandleW(
            handle,
            std::ptr::null_mut(),
            0,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            &mut flags,
            std::ptr::null_mut(),
            0,
        )
    } != 0;
    answered && flags & FILE_SUPPORTS_BLOCK_REFCOUNTING == 0
}

/// No platform guarantee is relied on elsewhere: the chunked copy.
#[cfg(not(any(target_os = "linux", windows)))]
fn offloaded(_source: &File, _from: &Path, _to: &Path) -> VfsResult<Option<u64>> {
    Ok(None)
}
