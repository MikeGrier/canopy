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

#[cfg(windows)]
#[test]
fn a_volume_that_cannot_be_asked_is_not_trusted() {
    let tmp = TempDir::new("copy_volume_unasked");
    assert!(!destination_volume_cannot_share(
        &tmp.path().join("absent").join("copy")
    ));
    assert!(!destination_volume_cannot_share(Path::new("copy")));
}
