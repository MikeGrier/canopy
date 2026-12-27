// Copyright (c) Michael Grier.

//! `try_lock`: shared and exclusive whole-file locks, taken without
//! waiting, over both backends; and `MemFs`'s simulated processes and their abandonment.
//! What a real process's death does is the cross-process suite's, which spawns one.

use super::*;
use crate::LockMode;

const SHARED: LockMode = LockMode::Shared;
const EXCLUSIVE: LockMode = LockMode::Exclusive;

/// Whether `fs` refuses a seam read or write inside another holder's lock: Windows does and
/// `MemFs` does as Windows does, while Linux locks are advisory.
fn refuses_locked_bytes(fs: &dyn Vfs) -> bool {
    !fs.is_os_filesystem() || cfg!(windows)
}

#[test]
fn a_lock_creates_its_file_and_keeps_what_is_already_there() {
    on_both("lock-creates", |fs, root| {
        let fresh = root.join("fresh.lock");
        let held = fs.try_lock(&fresh, EXCLUSIVE).unwrap();
        assert!(fs.exists(&fresh).unwrap());
        drop(held);
        assert_eq!(fs.read_at(&fresh, 0, 1).unwrap(), b"");

        let data = root.join("data");
        fs.write(&data, b"kept").unwrap();
        let held = fs.try_lock(&data, SHARED).unwrap();
        assert_eq!(fs.read(&data).unwrap(), b"kept", "never truncated");
        drop(held);
    });
}

#[cfg(unix)]
#[test]
fn native_lock_open_does_not_follow_a_symlink() {
    use std::os::unix::fs::symlink;

    on_os("lock-no-symlink", &|fs: &dyn Vfs, root: &Path| {
        for exclusive in [false, true] {
            let target = root.join(if exclusive {
                "exclusive-target.lock"
            } else {
                "lock-target.lock"
            });
            let link = root.join(if exclusive {
                "exclusive-link.lock"
            } else {
                "lock-link.lock"
            });
            symlink(&target, &link).unwrap();
            let result = if exclusive {
                fs.lock_exclusive(&link)
            } else {
                fs.try_lock(&link, EXCLUSIVE)
            };
            assert!(result.is_err());
            assert!(!target.exists(), "locking a symlink created its target");
            assert!(link.symlink_metadata().unwrap().file_type().is_symlink());
        }
    });
}

#[test]
fn lock_existing_does_not_create_its_file() {
    on_both("lock-existing", |fs, root| {
        let path = root.join("existing.lock");
        assert_kind(fs.lock_existing(&path, EXCLUSIVE), VfsErrorKind::NotFound);
        assert!(!fs.exists(&path).unwrap());
        fs.write(&path, b"kept").unwrap();
        let guard = fs.lock_existing(&path, EXCLUSIVE).unwrap();
        drop(guard);
        assert_eq!(fs.read(&path).unwrap(), b"kept");
    });
}

#[test]
fn a_lock_follows_its_file_through_a_rename() {
    on_both("lock-follows-the-file", |fs, root| {
        let (first, second) = (root.join("a.lock"), root.join("b.lock"));
        let held = fs.try_lock(&first, EXCLUSIVE).unwrap();
        fs.rename(&first, &second).unwrap();
        assert_kind(fs.try_lock(&second, EXCLUSIVE), VfsErrorKind::Locked);
        let fresh = fs
            .try_lock(&first, EXCLUSIVE)
            .expect("a new file at the old name is not the locked one");
        drop((held, fresh));
        drop(fs.try_lock(&second, EXCLUSIVE).unwrap());
    });
}

#[test]
fn two_guards_in_one_process_are_two_holders() {
    on_both("lock-two-guards", |fs, root| {
        let path = root.join("one.lock");
        let held = fs.try_lock(&path, EXCLUSIVE).unwrap();
        assert_kind(fs.try_lock(&path, EXCLUSIVE), VfsErrorKind::Locked);
        assert_kind(fs.try_lock(&path, SHARED), VfsErrorKind::Locked);
        drop(held);
    });
}

#[test]
fn shared_holders_coexist_and_exclude_an_exclusive_one() {
    on_both("lock-shared", |fs, root| {
        let path = root.join("shared.lock");
        let first = fs.try_lock(&path, SHARED).unwrap();
        let second = fs.try_lock(&path, SHARED).unwrap();
        assert_kind(fs.try_lock(&path, EXCLUSIVE), VfsErrorKind::Locked);
        drop(first);
        assert_kind(fs.try_lock(&path, EXCLUSIVE), VfsErrorKind::Locked);
        drop(second);
        drop(fs.try_lock(&path, EXCLUSIVE).unwrap());
    });
}

#[test]
fn dropping_a_guard_releases_only_its_own_lock() {
    on_both("lock-drop", |fs, root| {
        let path = root.join("drop.lock");
        let first = fs.try_lock(&path, SHARED).unwrap();
        let second = fs.try_lock(&path, SHARED).unwrap();
        drop(first);
        assert_kind(fs.try_lock(&path, EXCLUSIVE), VfsErrorKind::Locked);
        drop(second);
        drop(fs.try_lock(&path, EXCLUSIVE).unwrap());
    });
}

#[test]
fn locks_on_different_files_are_independent() {
    on_both("lock-files", |fs, root| {
        let a = fs.try_lock(&root.join("a"), EXCLUSIVE).unwrap();
        let b = fs.try_lock(&root.join("b"), EXCLUSIVE).unwrap();
        drop((a, b));
    });
}

#[test]
fn a_directory_cannot_be_locked() {
    on_mem(&|fs, root| {
        let dir = root.join("dir");
        fs.create_dir(&dir).unwrap();
        assert_kind(fs.try_lock(&dir, SHARED), VfsErrorKind::IsADirectory);
    });
}

#[test]
fn an_exclusive_lock_refuses_reads_where_the_platform_does() {
    on_both("lock-refuse-read", |fs, root| {
        let path = root.join("refused");
        fs.write(&path, b"0123456789").unwrap();
        let held = fs.try_lock(&path, EXCLUSIVE).unwrap();
        if refuses_locked_bytes(fs) {
            assert_kind(fs.read(&path), VfsErrorKind::Locked);
            assert_kind(fs.read_at(&path, 3, 2), VfsErrorKind::Locked);
        } else {
            assert_eq!(fs.read(&path).unwrap(), b"0123456789");
        }
        drop(held);
        assert_eq!(fs.read(&path).unwrap(), b"0123456789");
    });
}

#[test]
fn a_locked_file_refuses_writes_where_the_platform_does() {
    for mode in [SHARED, EXCLUSIVE] {
        on_both("lock-refuse-write", |fs, root| {
            let path = root.join("growing");
            fs.write(&path, b"0123456789").unwrap();
            let held = fs.try_lock(&path, mode).unwrap();
            if refuses_locked_bytes(fs) {
                assert_kind(fs.append(&path, b"!"), VfsErrorKind::Locked);
                drop(held);
                assert_eq!(fs.read_at(&path, 0, 100).unwrap(), b"0123456789");
            } else {
                fs.append(&path, b"!").unwrap();
                drop(held);
            }
            fs.append(&path, b"?").unwrap();
        });
    }
}

#[test]
fn a_shared_lock_admits_reads() {
    on_both("lock-shared-read", |fs, root| {
        let path = root.join("shared-data");
        fs.write(&path, b"0123456789").unwrap();
        let held = fs.try_lock(&path, SHARED).unwrap();
        assert_eq!(fs.read(&path).unwrap(), b"0123456789");
        assert_eq!(fs.read_at(&path, 5, 5).unwrap(), b"56789");
        drop(held);
    });
}

#[test]
fn the_memory_backend_refuses_mutations_during_a_lock() {
    on_mem(&|fs, root| {
        let path = root.join("cut");
        fs.write(&path, b"0123456789").unwrap();
        let held = fs.try_lock(&path, SHARED).unwrap();
        assert_kind(fs.truncate(&path, 4), VfsErrorKind::Locked);
        assert_kind(fs.write(&path, b"short"), VfsErrorKind::Locked);
        drop(held);
        fs.truncate(&path, 4).unwrap();
        assert_eq!(fs.read(&path).unwrap(), b"0123");
    });
}

// -- Simulated processes and their death ------------------------------------------------------

#[test]
fn another_process_shares_the_tree_and_contends_for_its_locks() {
    let first = MemFs::new();
    first.create_dir_all(Path::new("/d")).unwrap();
    let second = first.another_process();
    second.write(Path::new("/d/f"), b"seen").unwrap();
    assert_eq!(first.read(Path::new("/d/f")).unwrap(), b"seen");

    let held = first.try_lock(Path::new("/d/f.lock"), EXCLUSIVE).unwrap();
    assert_kind(
        second.try_lock(Path::new("/d/f.lock"), SHARED),
        VfsErrorKind::Locked,
    );
    drop(held);
    drop(second.try_lock(Path::new("/d/f.lock"), SHARED).unwrap());
}

#[test]
fn abandoning_a_process_releases_its_locks_and_refuses_later_operations() {
    let survivor = MemFs::new();
    survivor.create_dir_all(Path::new("/d")).unwrap();
    let dying = survivor.another_process();
    let lock = Path::new("/d/x.lock");
    let root_lock = Path::new("/d/.lock");
    let guard = dying.try_lock(lock, EXCLUSIVE).unwrap();
    let root_guard = dying.lock_exclusive(root_lock).unwrap();

    dying.abandon();

    let taken = survivor.try_lock(lock, EXCLUSIVE).unwrap();
    let root_taken = survivor.lock_exclusive(root_lock).unwrap();
    // The dead process's guards release nothing: the locks are the survivor's now.
    drop((guard, root_guard));
    assert_kind(dying.try_lock(lock, SHARED), VfsErrorKind::ProcessEnded);
    assert_kind(dying.lock_exclusive(root_lock), VfsErrorKind::ProcessEnded);
    drop((taken, root_taken));
}

#[test]
fn abandoning_one_process_leaves_every_other_process_its_locks() {
    let first = MemFs::new();
    first.create_dir_all(Path::new("/d")).unwrap();
    let second = first.another_process();
    let third = first.another_process();
    let lock = Path::new("/d/shared.lock");
    let kept = first.try_lock(lock, SHARED).unwrap();
    let lost = second.try_lock(lock, SHARED).unwrap();

    second.abandon();

    assert_kind(third.try_lock(lock, EXCLUSIVE), VfsErrorKind::Locked);
    drop(kept);
    drop(third.try_lock(lock, EXCLUSIVE).unwrap());
    drop(lost);
}

#[test]
fn a_crash_loses_storage_and_releases_every_lock() {
    let fs = MemFs::new();
    fs.create_dir_all(Path::new("/d")).unwrap();
    let kept = fs.try_lock(Path::new("/d/kept.lock"), EXCLUSIVE).unwrap();
    // A direct entry of the implicit root is durable once it is itself synced.
    fs.fsync(Path::new("/d")).unwrap();
    let lost = fs.try_lock(Path::new("/d/lost.lock"), EXCLUSIVE).unwrap();
    let fs = fs.simulate_restart();
    drop(
        fs.try_lock(Path::new("/d/kept.lock"), EXCLUSIVE)
            .expect("the old lock was released"),
    );
    // The crash lost the file the lock was on; the name's new file is another one.
    drop(fs.try_lock(Path::new("/d/lost.lock"), EXCLUSIVE).unwrap());
    drop((kept, lost));
}

#[test]
fn a_fork_starts_with_no_locks() {
    let fs = MemFs::new();
    fs.create_dir_all(Path::new("/d")).unwrap();
    let held = fs.try_lock(Path::new("/d/x.lock"), EXCLUSIVE).unwrap();
    let copy = fs.fork();
    drop(copy.try_lock(Path::new("/d/x.lock"), EXCLUSIVE).unwrap());
    drop(held);
}

// -- Faults -----------------------------------------------------------------------------------

#[test]
fn a_lock_can_be_made_to_fail_and_is_otherwise_forwarded() {
    let lock = Path::new("/d/x.lock");
    let faulty = FaultyFs::new(
        MemFs::new(),
        FaultPolicy::new().inject(
            FaultOp::TryLock,
            lock,
            Fault::error(VfsErrorKind::PermissionDenied),
            When::Once,
        ),
    );
    faulty.create_dir_all(Path::new("/d")).unwrap();
    assert_kind(
        faulty.try_lock(lock, SHARED),
        VfsErrorKind::PermissionDenied,
    );
    assert!(
        !faulty.exists(lock).unwrap(),
        "a failed lock creates nothing"
    );
    let held = faulty.try_lock(lock, EXCLUSIVE).unwrap();
    assert_kind(faulty.try_lock(lock, SHARED), VfsErrorKind::Locked);
    faulty.inner().abandon();
    assert_kind(faulty.try_lock(lock, SHARED), VfsErrorKind::ProcessEnded);
    drop(held);
}

#[test]
fn a_mem_lock_taken_while_a_write_is_checked_waits_for_that_write() {
    use std::sync::atomic::AtomicBool;
    use std::sync::{Mutex, mpsc};
    use std::time::Duration;

    let fs = MemFs::new();
    let path = Path::new("/f");
    fs.write(path, b"old").unwrap();
    let reader = fs.another_process();
    let (checked_tx, checked) = mpsc::channel();
    let (go, go_rx) = mpsc::channel::<()>();
    let go_rx = Mutex::new(go_rx);
    let armed = AtomicBool::new(true);
    fs.after_lock_check(move || {
        if armed.swap(false, Ordering::AcqRel) {
            checked_tx.send(()).unwrap();
            go_rx.lock().unwrap().recv().unwrap();
        }
    });
    let (locked_tx, locked) = mpsc::channel();
    let (reread, reread_rx) = mpsc::channel::<()>();
    std::thread::scope(|scope| {
        let writer = scope.spawn(|| fs.write(path, b"new"));
        checked.recv().unwrap();
        let reader = &reader;
        let holder = scope.spawn(move || {
            let lock = reader.try_lock(path, SHARED).unwrap();
            let first = reader.read(path).unwrap();
            locked_tx.send(()).unwrap();
            reread_rx.recv().unwrap();
            let second = reader.read(path).unwrap();
            drop(lock);
            (first, second)
        });
        let locked_early =
            test_timers::mpsc::recv_timeout(&locked, Duration::from_millis(100)).is_ok();
        go.send(()).unwrap();
        let written = writer.join().unwrap();
        if !locked_early {
            let _ = locked.recv();
        }
        // Released before any assertion, so a failure cannot leave the holder parked.
        let _ = reread.send(());
        let (first, second) = holder.join().unwrap();
        written.expect("the checked write lands");
        assert_eq!(
            first, second,
            "a shared lock's bytes changed while it was held"
        );
        assert_eq!(first, b"new", "the lock was taken after the checked write");
    });
}

#[test]
fn a_mem_operation_that_touches_no_bytes_is_not_refused_by_a_lock() {
    let fs = MemFs::new();
    let path = Path::new("/f");
    fs.write(path, b"0123456789").unwrap();
    assert_eq!(fs.read_at(path, 5, 0).unwrap(), b"");
    assert_eq!(fs.read_at(path, 10, 1).unwrap(), b"");
    assert_eq!(fs.read_at(path, 20, 4).unwrap(), b"");
    fs.append(path, b"").unwrap();
    fs.truncate(path, 10).unwrap();
    assert_eq!(fs.read(path).unwrap(), b"0123456789");
}
