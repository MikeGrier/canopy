// Copyright (c) Michael Grier.

//! `OsFs`'s copy paths on the host: which one the temporary volume takes, and that both write the
//! source's bytes at every size around a chunk boundary.

use std::fs;

use super::*;
use crate::tests::TempDir;

/// `len` bytes that differ from one position to the next.
fn pattern(len: usize) -> Vec<u8> {
    (0..len)
        .map(|i| (i % 251) as u8 ^ (i / 251) as u8)
        .collect()
}

/// The sizes around the chunk boundary, and past several chunks.
fn sizes() -> [usize; 7] {
    [
        0,
        1,
        17,
        COPY_CHUNK_BYTES - 1,
        COPY_CHUNK_BYTES,
        COPY_CHUNK_BYTES + 1,
        2 * COPY_CHUNK_BYTES + COPY_CHUNK_BYTES / 2 + 3,
    ]
}

/// The path a copy to `to` must take on this platform.
fn expected_path(to: &Path) -> CopyPath {
    #[cfg(target_os = "linux")]
    {
        let _ = to;
        CopyPath::Offloaded
    }
    #[cfg(windows)]
    {
        if destination_volume_cannot_share(to) {
            CopyPath::Offloaded
        } else {
            CopyPath::Chunked
        }
    }
    #[cfg(not(any(target_os = "linux", windows)))]
    {
        let _ = to;
        CopyPath::Chunked
    }
}

#[test]
fn same_path_and_hardlinks_are_refused_before_truncation_on_both_paths() {
    let tmp = TempDir::new("copy_same_file");
    for len in sizes() {
        let from = tmp.path().join(format!("source-{len}"));
        let to = tmp.path().join(format!("link-{len}"));
        let bytes = pattern(len);
        fs::write(&from, &bytes).unwrap();
        fs::hard_link(&from, &to).unwrap();
        assert_eq!(
            copy_file(&from, &from).unwrap_err().kind(),
            VfsErrorKind::InvalidInput
        );
        assert_eq!(
            copy_file(&from, &to).unwrap_err().kind(),
            VfsErrorKind::InvalidInput
        );
        for destination in [&from, &to] {
            let mut source = open_source(&from).unwrap();
            assert_eq!(
                copy_in_chunks(&mut source, &from, destination)
                    .unwrap_err()
                    .kind(),
                VfsErrorKind::InvalidInput
            );
            assert_eq!(fs::read(destination).unwrap(), bytes);
        }
    }
}

#[cfg(unix)]
#[test]
fn a_symbolic_link_to_the_source_is_also_refused() {
    let tmp = TempDir::new("copy_same_symlink");
    let from = tmp.path().join("source");
    let to = tmp.path().join("link");
    fs::write(&from, b"kept").unwrap();
    std::os::unix::fs::symlink(&from, &to).unwrap();
    assert_eq!(
        copy_file(&from, &to).unwrap_err().kind(),
        VfsErrorKind::InvalidInput
    );
    assert_eq!(fs::read(&from).unwrap(), b"kept");
}

#[test]
fn the_temporary_volume_takes_the_path_its_platform_guarantees() {
    let tmp = TempDir::new("copy_path_taken");
    let from = tmp.path().join("source");
    let to = tmp.path().join("copy");
    let bytes = pattern(COPY_CHUNK_BYTES + 5);
    fs::write(&from, &bytes).unwrap();
    let (copied, path) = copy_file(&from, &to).unwrap();
    assert_eq!(path, expected_path(&to));
    assert_eq!(copied, bytes.len() as u64);
    assert_eq!(fs::read(&to).unwrap(), bytes);
}

#[test]
fn the_platform_path_copies_every_size() {
    let tmp = TempDir::new("copy_platform_sizes");
    for len in sizes() {
        let from = tmp.path().join(format!("source-{len}"));
        let to = tmp.path().join(format!("copy-{len}"));
        let bytes = pattern(len);
        fs::write(&from, &bytes).unwrap();
        let (copied, path) = copy_file(&from, &to).unwrap();
        assert_eq!(path, expected_path(&to), "{len} bytes");
        assert_eq!(copied, len as u64, "{len} bytes");
        assert_eq!(fs::read(&to).unwrap(), bytes, "{len} bytes");
    }
}

#[test]
fn the_chunked_path_copies_every_size() {
    let tmp = TempDir::new("copy_chunked_sizes");
    for len in sizes() {
        let from = tmp.path().join(format!("source-{len}"));
        let to = tmp.path().join(format!("copy-{len}"));
        let bytes = pattern(len);
        fs::write(&from, &bytes).unwrap();
        let mut source = open_source(&from).unwrap();
        assert_eq!(copy_in_chunks(&mut source, &from, &to).unwrap(), len as u64);
        assert_eq!(fs::read(&to).unwrap(), bytes, "{len} bytes");
    }
}

#[test]
fn the_platform_path_replaces_a_longer_destination() {
    let tmp = TempDir::new("copy_platform_replace");
    let from = tmp.path().join("source");
    let to = tmp.path().join("copy");
    fs::write(&to, pattern(COPY_CHUNK_BYTES * 2)).unwrap();
    fs::write(&from, b"short").unwrap();
    assert_eq!(copy_file(&from, &to).unwrap().0, 5);
    assert_eq!(fs::read(&to).unwrap(), b"short");
}

#[test]
fn the_chunked_path_replaces_a_longer_destination() {
    let tmp = TempDir::new("copy_chunked_replace");
    let from = tmp.path().join("source");
    let to = tmp.path().join("copy");
    fs::write(&to, pattern(COPY_CHUNK_BYTES * 2)).unwrap();
    fs::write(&from, b"short").unwrap();
    let mut source = open_source(&from).unwrap();
    assert_eq!(copy_in_chunks(&mut source, &from, &to).unwrap(), 5);
    assert_eq!(fs::read(&to).unwrap(), b"short");
}

#[test]
fn the_source_is_unchanged_by_either_path() {
    let tmp = TempDir::new("copy_source_unchanged");
    let from = tmp.path().join("source");
    let bytes = pattern(COPY_CHUNK_BYTES + 3);
    fs::write(&from, &bytes).unwrap();
    copy_file(&from, &tmp.path().join("one")).unwrap();
    let mut source = open_source(&from).unwrap();
    copy_in_chunks(&mut source, &from, &tmp.path().join("two")).unwrap();
    assert_eq!(fs::read(&from).unwrap(), bytes);
}

#[test]
fn a_declined_offload_falls_back_to_the_chunked_copy() {
    let tmp = TempDir::new("copy_declined_offload");
    let from = tmp.path().join("source");
    let to = tmp.path().join("copy");
    let bytes = pattern(COPY_CHUNK_BYTES + 7);
    fs::write(&from, &bytes).unwrap();
    fs::write(&to, b"old destination").unwrap();
    let mut attempts = 0;
    let result = copy_file_with(&from, &to, |source, from, to| {
        attempts += 1;
        assert_eq!(source.metadata().unwrap().len(), bytes.len() as u64);
        assert_eq!(from, &tmp.path().join("source"));
        assert_eq!(to, &tmp.path().join("copy"));
        Ok(None)
    })
    .unwrap();
    assert_eq!(attempts, 1);
    assert_eq!(result, (bytes.len() as u64, CopyPath::Chunked));
    assert_eq!(fs::read(&to).unwrap(), bytes);
    assert_eq!(fs::read(&from).unwrap(), bytes);
}

#[test]
fn public_refusals_leave_the_source_and_destination_unchanged() {
    let tmp = TempDir::new("copy_public_refusals");
    let fs = crate::OsFs::new();
    let from = tmp.path().join("source");
    let to = tmp.path().join("copy");
    let source_dir = tmp.path().join("source-dir");
    let target_dir = tmp.path().join("target-dir");
    fs::write(&from, b"source").unwrap();
    fs::write(&to, b"destination").unwrap();
    fs::create_dir(&source_dir).unwrap();
    fs::write(source_dir.join("child"), b"child").unwrap();
    fs::create_dir(&target_dir).unwrap();
    fs::write(target_dir.join("child"), b"child").unwrap();
    let error = crate::Vfs::copy_file(&fs, &source_dir, &to).unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::IsADirectory);
    assert_eq!(error.op(), "copy_file");
    assert_eq!(error.path(), Some(source_dir.as_path()));
    let error = crate::Vfs::copy_file(&fs, &tmp.path().join("missing"), &to).unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::NotFound);
    assert_eq!(error.path(), Some(tmp.path().join("missing").as_path()));
    let error = crate::Vfs::copy_file(&fs, &from, &tmp.path().join("missing/copy")).unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::NotFound);
    assert_eq!(
        error.path(),
        Some(tmp.path().join("missing/copy").as_path())
    );
    let write_error = crate::Vfs::write(&fs, &target_dir, b"not written").unwrap_err();
    let error = crate::Vfs::copy_file(&fs, &from, &target_dir).unwrap_err();
    assert_eq!(error.kind(), write_error.kind());
    assert_eq!(error.op(), "copy_file");
    assert_eq!(error.path(), Some(target_dir.as_path()));
    assert_eq!(std::fs::read(&from).unwrap(), b"source");
    assert_eq!(std::fs::read(&to).unwrap(), b"destination");
    assert_eq!(std::fs::read(target_dir.join("child")).unwrap(), b"child");
    assert_eq!(std::fs::read(source_dir.join("child")).unwrap(), b"child");
}

#[test]
fn alias_refusals_never_reach_the_offload() {
    let tmp = TempDir::new("copy_alias_before_offload");
    let from = tmp.path().join("source");
    let to = tmp.path().join("link");
    fs::write(&from, b"source").unwrap();
    fs::hard_link(&from, &to).unwrap();
    for destination in [&from, &to] {
        let error = copy_file_with(&from, destination, |_, _, _| {
            panic!("an alias must be refused before offload");
        })
        .unwrap_err();
        assert_eq!(error.kind(), VfsErrorKind::InvalidInput);
        assert_eq!(error.path(), Some(destination.as_path()));
        assert_eq!(fs::read(destination).unwrap(), b"source");
    }
}

#[cfg(target_os = "linux")]
#[test]
fn unsupported_sendfile_falls_back_before_any_bytes_are_copied() {
    let tmp = TempDir::new("copy_sendfile_unsupported");
    let from = tmp.path().join("source");
    let bytes = pattern(COPY_CHUNK_BYTES + 9);
    fs::write(&from, &bytes).unwrap();
    for code in [libc::EINVAL, libc::ENOSYS, libc::EOPNOTSUPP] {
        let to = tmp.path().join(format!("copy-{code}"));
        fs::write(&to, b"old").unwrap();
        let mut attempts = 0;
        let result = copy_file_with(&from, &to, |source, _, to| {
            offloaded_with(source, to, |_, _| {
                attempts += 1;
                Err(io::Error::from_raw_os_error(code))
            })
        })
        .unwrap();
        assert_eq!(attempts, 1);
        assert_eq!(result, (bytes.len() as u64, CopyPath::Chunked));
        assert_eq!(fs::read(&to).unwrap(), bytes);
    }
    assert_eq!(fs::read(&from).unwrap(), bytes);
}

#[cfg(target_os = "linux")]
#[test]
fn a_sendfile_interruption_and_partial_transfer_resume_without_fallback() {
    let tmp = TempDir::new("copy_sendfile_partial");
    let from = tmp.path().join("source");
    let to = tmp.path().join("copy");
    let bytes = pattern(COPY_CHUNK_BYTES + 11);
    fs::write(&from, &bytes).unwrap();
    let mut attempts = 0;
    let result = copy_file_with(&from, &to, |source, _, to| {
        offloaded_with(source, to, |source, destination| {
            attempts += 1;
            match attempts {
                1 => Err(io::Error::from_raw_os_error(libc::EINTR)),
                2 => {
                    let mut source = source;
                    let mut destination = destination;
                    let mut prefix = [0; 7];
                    source.read_exact(&mut prefix)?;
                    destination.write_all(&prefix)?;
                    Ok(prefix.len())
                }
                _ => sendfile(source, destination),
            }
        })
    })
    .unwrap();
    assert_eq!(attempts, 4);
    assert_eq!(result, (bytes.len() as u64, CopyPath::Offloaded));
    assert_eq!(fs::read(&to).unwrap(), bytes);
    assert_eq!(fs::read(&from).unwrap(), bytes);
}

#[cfg(target_os = "linux")]
#[test]
fn sendfile_failures_do_not_fall_back_after_progress() {
    let tmp = TempDir::new("copy_sendfile_failure");
    let from = tmp.path().join("source");
    let to = tmp.path().join("copy");
    fs::write(&from, b"a source with a prefix").unwrap();
    for (name, copied, code) in [("before", 0, libc::EIO), ("after", 7, libc::EINVAL)] {
        fs::write(&to, b"old").unwrap();
        let mut attempts = 0;
        let error = copy_file_with(&from, &to, |source, _, to| {
            offloaded_with(source, to, |source, destination| {
                attempts += 1;
                if attempts == 1 && copied > 0 {
                    let mut source = source;
                    let mut destination = destination;
                    let mut prefix = [0; 7];
                    source.read_exact(&mut prefix)?;
                    destination.write_all(&prefix)?;
                    return Ok(prefix.len());
                }
                Err(io::Error::from_raw_os_error(code))
            })
        })
        .unwrap_err();
        assert_eq!(attempts, if copied == 0 { 1 } else { 2 }, "{name}");
        assert_eq!(error.op(), "copy_file");
        assert_eq!(error.path(), Some(to.as_path()));
        assert_eq!(fs::read(&to).unwrap(), &b"a source with a prefix"[..copied]);
        assert_eq!(fs::read(&from).unwrap(), b"a source with a prefix");
    }
}

#[cfg(windows)]
#[test]
fn a_volume_that_cannot_be_asked_is_not_trusted() {
    let tmp = TempDir::new("copy_volume_unasked");
    assert!(!destination_volume_cannot_share(
        &tmp.path().join("absent").join("copy")
    ));
    assert!(!destination_volume_cannot_share(Path::new("copy")));
}
