// Copyright (c) Michael Grier.

//! `Vfs::copy_file`: the contract on both backends, the durability of a copy, the faults
//! `FaultyFs` injects into one, and that a decorator forwards it rather than inheriting the
//! chunked default.

use std::sync::atomic::AtomicUsize;

use super::*;
use crate::{COPY_CHUNK_BYTES, DirEntry, LockMode, LockSpan, Metadata};

/// `len` bytes that differ from one position to the next, so a copy that drops, repeats or
/// reorders a chunk cannot match.
fn pattern(len: usize) -> Vec<u8> {
    (0..len)
        .map(|i| (i % 251) as u8 ^ (i / 251) as u8)
        .collect()
}

/// Writes `len` patterned bytes to `from`, copies them to `to`, and checks the copy.
fn copies_exactly(fs: &dyn Vfs, root: &Path, len: usize) {
    let from = root.join("source");
    let to = root.join("copy");
    let bytes = pattern(len);
    fs.write(&from, &bytes).unwrap();
    assert_eq!(fs.copy_file(&from, &to).unwrap(), len as u64);
    assert_eq!(fs.read(&to).unwrap(), bytes, "a copy of {len} bytes");
    assert_eq!(fs.read(&from).unwrap(), bytes, "the source is unchanged");
}

#[test]
fn copying_onto_the_source_is_refused_without_changing_it() {
    on_both("copy_same_path", |fs, root| {
        let from = root.join("source");
        assert_kind(fs.copy_file(&from, &from), VfsErrorKind::NotFound);
        for len in [
            0,
            17,
            COPY_CHUNK_BYTES,
            COPY_CHUNK_BYTES + 1,
            2 * COPY_CHUNK_BYTES + 3,
        ] {
            let bytes = pattern(len);
            fs.write(&from, &bytes).unwrap();
            assert_kind(fs.copy_file(&from, &from), VfsErrorKind::InvalidInput);
            assert_eq!(fs.read(&from).unwrap(), bytes);
        }
        let dir = root.join("directory");
        fs.create_dir(&dir).unwrap();
        assert_kind(fs.copy_file(&dir, &dir), VfsErrorKind::IsADirectory);
    });
}

#[test]
fn an_empty_file_copies_to_an_empty_file() {
    on_both("copy_empty", |fs, root| copies_exactly(fs, root, 0));
}

#[test]
fn a_file_smaller_than_a_chunk_copies() {
    on_both("copy_small", |fs, root| copies_exactly(fs, root, 17));
}

#[test]
fn a_file_of_exactly_one_chunk_copies() {
    on_both("copy_one_chunk", |fs, root| {
        copies_exactly(fs, root, COPY_CHUNK_BYTES);
    });
}

#[test]
fn a_file_one_byte_past_a_chunk_copies() {
    on_both("copy_chunk_plus_one", |fs, root| {
        copies_exactly(fs, root, COPY_CHUNK_BYTES + 1);
    });
}

#[test]
fn a_file_of_exactly_two_chunks_copies() {
    on_both("copy_two_chunks", |fs, root| {
        copies_exactly(fs, root, 2 * COPY_CHUNK_BYTES);
    });
}

#[test]
fn a_file_of_several_chunks_and_a_remainder_copies() {
    on_both("copy_several_chunks", |fs, root| {
        copies_exactly(fs, root, 2 * COPY_CHUNK_BYTES + COPY_CHUNK_BYTES / 2 + 3);
    });
}

#[test]
fn a_longer_destination_is_replaced_not_overwritten_in_place() {
    on_both("copy_over_longer", |fs, root| {
        let from = root.join("source");
        let to = root.join("copy");
        fs.write(&to, b"a destination longer than the source")
            .unwrap();
        fs.write(&from, b"short").unwrap();
        assert_eq!(fs.copy_file(&from, &to).unwrap(), 5);
        assert_eq!(fs.read(&to).unwrap(), b"short");
    });
}

#[test]
fn a_shorter_destination_is_replaced() {
    on_both("copy_over_shorter", |fs, root| {
        let from = root.join("source");
        let to = root.join("copy");
        fs.write(&to, b"old").unwrap();
        fs.write(&from, b"the new and longer contents").unwrap();
        fs.copy_file(&from, &to).unwrap();
        assert_eq!(fs.read(&to).unwrap(), b"the new and longer contents");
    });
}

#[test]
fn a_copy_into_another_directory_lands_there() {
    on_both("copy_across_dirs", |fs, root| {
        fs.create_dir_all(&root.join("a")).unwrap();
        fs.create_dir_all(&root.join("b/c")).unwrap();
        fs.write(&root.join("a/f"), b"payload").unwrap();
        fs.copy_file(&root.join("a/f"), &root.join("b/c/g"))
            .unwrap();
        assert_eq!(fs.read(&root.join("b/c/g")).unwrap(), b"payload");
        let listed: Vec<String> = fs
            .read_dir(&root.join("b/c"))
            .unwrap()
            .into_iter()
            .map(|entry| entry.file_name)
            .collect();
        assert_eq!(listed, vec!["g".to_owned()]);
    });
}

#[test]
fn a_missing_source_is_not_found_and_leaves_the_destination() {
    on_both("copy_missing_source", |fs, root| {
        let to = root.join("copy");
        assert_kind(
            fs.copy_file(&root.join("absent"), &to),
            VfsErrorKind::NotFound,
        );
        assert!(!fs.exists(&to).unwrap(), "no destination was created");
        fs.write(&to, b"kept").unwrap();
        assert_kind(
            fs.copy_file(&root.join("absent"), &to),
            VfsErrorKind::NotFound,
        );
        assert_eq!(fs.read(&to).unwrap(), b"kept");
    });
}

#[test]
fn a_directory_source_is_refused_and_leaves_the_destination() {
    on_both("copy_dir_source", |fs, root| {
        let dir = root.join("dir");
        let to = root.join("copy");
        fs.create_dir(&dir).unwrap();
        fs.write(&to, b"kept").unwrap();
        assert_kind(fs.copy_file(&dir, &to), VfsErrorKind::IsADirectory);
        assert_eq!(fs.read(&to).unwrap(), b"kept");
    });
}

#[test]
fn a_destination_whose_parent_is_missing_is_not_found() {
    on_both("copy_missing_parent", |fs, root| {
        let from = root.join("source");
        fs.write(&from, b"payload").unwrap();
        assert_kind(
            fs.copy_file(&from, &root.join("absent/copy")),
            VfsErrorKind::NotFound,
        );
    });
}

#[test]
fn a_copy_is_lost_to_a_crash_until_it_and_its_name_are_synced() {
    let fs = durability_fs();
    let dir = Path::new("/d");
    fs.create_dir(dir).unwrap();
    fs.fsync(dir).unwrap();
    fs.write(&dir.join("source"), b"payload").unwrap();
    fs.fsync(&dir.join("source")).unwrap();
    fs.fsync(dir).unwrap();

    fs.copy_file(&dir.join("source"), &dir.join("copy"))
        .unwrap();
    let after_crash = fs.simulate_restart();
    validate_durability(&after_crash);
    assert!(!after_crash.exists(&dir.join("copy")).unwrap());

    after_crash
        .copy_file(&dir.join("source"), &dir.join("copy"))
        .unwrap();
    after_crash.fsync(&dir.join("copy")).unwrap();
    after_crash.fsync(dir).unwrap();
    let after_second_crash = after_crash.simulate_restart();
    validate_durability(&after_second_crash);
    assert_eq!(
        after_second_crash.read(&dir.join("copy")).unwrap(),
        b"payload"
    );
}

#[test]
fn mem_copy_refuses_two_names_of_the_same_inode() {
    let fs = MemFs::new();
    let left = Path::new("/d/l");
    let right = Path::new("/d/r");
    fs.create_dir(Path::new("/d")).unwrap();
    fs.fsync(Path::new("/d")).unwrap();
    fs.create_dir(left).unwrap();
    fs.create_dir(right).unwrap();
    fs.fsync(Path::new("/d")).unwrap();
    let source = left.join("f");
    let target = right.join("f");
    fs.write(&source, b"one").unwrap();
    fs.fsync(&source).unwrap();
    fs.fsync(left).unwrap();
    fs.rename(&source, &target).unwrap();
    fs.fsync(right).unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(fs.read(&source).unwrap(), b"one");
    assert_eq!(fs.read(&target).unwrap(), b"one");
    assert_kind(fs.copy_file(&source, &target), VfsErrorKind::InvalidInput);
    assert_eq!(fs.read(&source).unwrap(), b"one");
    assert_eq!(fs.read(&target).unwrap(), b"one");
}

#[test]
fn mem_copy_is_one_checked_transition_before_a_waiting_destination_write() {
    use std::sync::{Arc, Mutex, mpsc};

    let fs = MemFs::new();
    let other = fs.another_process();
    let source = Path::new("/source");
    let target = Path::new("/target");
    let bytes = pattern(2 * COPY_CHUNK_BYTES + 7);
    fs.write(source, &bytes).unwrap();
    fs.write(target, b"old").unwrap();
    let (checked, checking) = mpsc::channel();
    let (release, paused) = mpsc::channel::<()>();
    let paused = Mutex::new(paused);
    let checks = Arc::new(AtomicUsize::new(0));
    let hook_checks = Arc::clone(&checks);
    fs.after_lock_check(move || {
        if hook_checks.fetch_add(1, Ordering::Relaxed) == 0 {
            checked.send(()).unwrap();
            paused.lock().unwrap().recv().unwrap();
        }
    });
    std::thread::scope(|scope| {
        let copy = scope.spawn(|| fs.copy_file(source, target));
        checking.recv().unwrap();
        let (attempted, attempting) = mpsc::channel();
        let write = scope.spawn(move || {
            attempted.send(()).unwrap();
            other.write(target, b"writer")
        });
        attempting.recv().unwrap();
        release.send(()).unwrap();
        assert_eq!(copy.join().unwrap().unwrap(), bytes.len() as u64);
        write.join().unwrap().unwrap();
    });
    assert_eq!(checks.load(Ordering::Relaxed), 2);
    assert_eq!(fs.read(target).unwrap(), b"writer");
    assert_eq!(fs.read(source).unwrap(), bytes);
}

#[test]
fn mem_copy_checks_source_and_destination_locks_without_mutation() {
    let fs = MemFs::new();
    let source = Path::new("/source");
    let target = Path::new("/target");
    fs.write(source, b"source").unwrap();
    fs.write(target, b"old").unwrap();
    let source_lock = fs
        .try_lock(source, LockMode::Exclusive, LockSpan::File)
        .unwrap();
    assert_kind(fs.copy_file(source, target), VfsErrorKind::Locked);
    assert_eq!(fs.read(target).unwrap(), b"old");
    drop(source_lock);
    let target_lock = fs
        .try_lock(target, LockMode::Shared, LockSpan::File)
        .unwrap();
    assert_kind(fs.copy_file(source, target), VfsErrorKind::Locked);
    assert_eq!(fs.read(target).unwrap(), b"old");
    drop(target_lock);
    assert_eq!(fs.copy_file(source, target).unwrap(), 6);
    assert_eq!(fs.read(target).unwrap(), b"source");
}

/// Runs `body` against a [`FaultyFs`] over each backend, with `fault` on the copy's
/// destination, after seeding the source with `bytes`.
fn with_copy_fault(tag: &str, fault: Fault, bytes: &[u8], body: impl Fn(&dyn Vfs, &Path, &Path)) {
    let policy =
        |to: &Path| FaultPolicy::new().inject(FaultOp::CopyFile, to, fault.clone(), When::Once);
    let run = |fs: &dyn Vfs, root: &Path| {
        let from = root.join("source");
        fs.write(&from, bytes).unwrap();
        body(fs, &from, &root.join("copy"));
    };

    let mem = MemFs::new();
    let mem_root = Path::new("/data");
    mem.create_dir_all(mem_root).unwrap();
    run(
        &FaultyFs::new(mem, policy(&mem_root.join("copy"))),
        mem_root,
    );

    let tmp = TempDir::new(tag);
    run(
        &FaultyFs::new(OsFs::new(), policy(&tmp.path().join("copy"))),
        tmp.path(),
    );
}

#[test]
fn an_injected_failure_writes_no_destination() {
    with_copy_fault(
        "copy_fault_fail",
        Fault::Fail(VfsErrorKind::StorageFull),
        b"payload",
        |fs, from, to| {
            assert_kind(fs.copy_file(from, to), VfsErrorKind::StorageFull);
            assert!(!fs.exists(to).unwrap());
            fs.copy_file(from, to).expect("the rule fired once");
            assert_eq!(fs.read(to).unwrap(), b"payload");
        },
    );
}

#[test]
fn a_short_copy_leaves_a_prefix_and_reports_write_zero() {
    with_copy_fault(
        "copy_fault_short",
        Fault::ShortWrite { persist: 3 },
        b"payload",
        |fs, from, to| {
            assert_kind(fs.copy_file(from, to), VfsErrorKind::WriteZero);
            assert_eq!(fs.read(to).unwrap(), b"pay");
        },
    );
}

#[test]
fn a_corrupted_copy_reports_success_with_altered_bytes() {
    with_copy_fault(
        "copy_fault_corrupt",
        Fault::Corrupt(Corruption::FlipByte { offset: 1 }),
        b"payload",
        |fs, from, to| {
            assert_eq!(fs.copy_file(from, to).unwrap(), 7);
            let copied = fs.read(to).unwrap();
            assert_ne!(copied, b"payload");
            assert_eq!(copied[1], b'a' ^ 0xFF);
            assert_eq!(
                fs.read(from).unwrap(),
                b"payload",
                "the source is unchanged"
            );
        },
    );
}

#[test]
fn a_copy_rule_matches_the_destination_not_the_source() {
    let mem = MemFs::new();
    mem.create_dir_all(Path::new("/d")).unwrap();
    let fs = FaultyFs::new(
        mem,
        FaultPolicy::new().inject(
            FaultOp::CopyFile,
            "/d/source",
            Fault::Fail(VfsErrorKind::Other),
            When::Always,
        ),
    );
    fs.write(Path::new("/d/source"), b"payload").unwrap();
    fs.copy_file(Path::new("/d/source"), Path::new("/d/copy"))
        .expect("a rule naming the source does not fire");
    assert_eq!(fs.read(Path::new("/d/copy")).unwrap(), b"payload");
}

/// A backend with a copy of its own over [`MemFs`], counting how often it is asked to copy.
#[derive(Debug)]
struct NativeCopy {
    mem: MemFs,
    copies: AtomicUsize,
}

impl Vfs for NativeCopy {
    fn read(&self, path: &Path) -> VfsResult<Vec<u8>> {
        self.mem.read(path)
    }
    fn read_at(&self, path: &Path, offset: u64, len: usize) -> VfsResult<Vec<u8>> {
        self.mem.read_at(path, offset, len)
    }
    fn write(&self, path: &Path, contents: &[u8]) -> VfsResult<()> {
        self.mem.write(path, contents)
    }
    fn append(&self, path: &Path, contents: &[u8]) -> VfsResult<()> {
        self.mem.append(path, contents)
    }
    fn truncate(&self, path: &Path, len: u64) -> VfsResult<()> {
        self.mem.truncate(path, len)
    }
    fn fsync(&self, path: &Path) -> VfsResult<()> {
        self.mem.fsync(path)
    }
    fn rename(&self, from: &Path, to: &Path) -> VfsResult<()> {
        self.mem.rename(from, to)
    }
    fn copy_file(&self, from: &Path, to: &Path) -> VfsResult<u64> {
        self.copies.fetch_add(1, Ordering::Relaxed);
        self.mem.copy_file(from, to)
    }
    fn remove_file(&self, path: &Path) -> VfsResult<()> {
        self.mem.remove_file(path)
    }
    fn create_dir(&self, path: &Path) -> VfsResult<()> {
        self.mem.create_dir(path)
    }
    fn create_dir_all(&self, path: &Path) -> VfsResult<()> {
        self.mem.create_dir_all(path)
    }
    fn remove_dir(&self, path: &Path) -> VfsResult<()> {
        self.mem.remove_dir(path)
    }
    fn remove_dir_all(&self, path: &Path) -> VfsResult<()> {
        self.mem.remove_dir_all(path)
    }
    fn read_dir(&self, path: &Path) -> VfsResult<Vec<DirEntry>> {
        self.mem.read_dir(path)
    }
    fn metadata(&self, path: &Path) -> VfsResult<Metadata> {
        self.mem.metadata(path)
    }
}

#[test]
fn a_decorator_forwards_to_the_wrapped_backends_copy() {
    let inner = NativeCopy {
        mem: MemFs::new(),
        copies: AtomicUsize::new(0),
    };
    inner.create_dir_all(Path::new("/d")).unwrap();
    let fs = FaultyFs::new(inner, FaultPolicy::new());
    fs.write(Path::new("/d/source"), b"payload").unwrap();
    fs.copy_file(Path::new("/d/source"), Path::new("/d/copy"))
        .unwrap();
    assert_eq!(fs.inner().copies.load(Ordering::Relaxed), 1);
    assert_eq!(fs.read(Path::new("/d/copy")).unwrap(), b"payload");
}
