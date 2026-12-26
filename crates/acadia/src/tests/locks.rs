// Copyright (c) Michael Grier.

//! `try_lock`: shared and exclusive whole-file locks taken without waiting, over both
//! backends; and `MemFs`'s simulated processes and their abandonment.
//! What a real process's death does is the cross-process suite's, which spawns one.

use super::*;
use crate::LockMode;

const SHARED: LockMode = LockMode::Shared;
const EXCLUSIVE: LockMode = LockMode::Exclusive;

/// Whether `fs` refuses a seam read or write inside another holder's lock: Windows does and
/// `MemFs` does as Windows does, while Unix advisory locks do not.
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
fn shared_lock_holders_are_released_independently() {
    on_both("lock-shared-release", |fs, root| {
        let path = root.join("shared-release.lock");
        let first = fs.try_lock(&path, SHARED).unwrap();
        let second = fs.try_lock(&path, SHARED).unwrap();

        drop(first);
        drop(fs.try_lock(&path, SHARED).unwrap());
        assert_kind(fs.try_lock(&path, EXCLUSIVE), VfsErrorKind::Locked);

        drop(second);
        drop(fs.try_lock(&path, EXCLUSIVE).unwrap());
    });
}

#[test]
fn taking_an_exclusive_lock_after_release_succeeds() {
    on_both("lock-exclusive-release", |fs, root| {
        let path = root.join("exclusive-release.lock");
        let held = fs.try_lock(&path, EXCLUSIVE).unwrap();
        assert_kind(fs.try_lock(&path, EXCLUSIVE), VfsErrorKind::Locked);
        drop(held);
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
fn same_file_spelling_normalizes_before_contention() {
    on_mem(&|fs, root| {
        let path = root.join("same.lock");
        fs.create_dir(&root.join("dir")).unwrap();
        let held = fs.try_lock(&path, EXCLUSIVE).unwrap();
        assert_kind(
            fs.try_lock(&root.join("dir/../same.lock"), SHARED),
            VfsErrorKind::Locked,
        );
        drop(held);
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
fn an_exclusive_file_lock_refuses_reads_where_the_platform_does() {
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
                if mode == SHARED {
                    assert_eq!(fs.read_at(&path, 0, 100).unwrap(), b"0123456789");
                }
            } else {
                fs.append(&path, b"!").unwrap();
            }
            drop(held);
            fs.append(&path, b"?").unwrap();
        });
    }
}

#[test]
fn a_shared_file_lock_admits_reads() {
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
fn dropping_a_shared_file_lock_allows_an_exclusive_writer() {
    on_both("lock-mode-change", |fs, root| {
        let path = root.join("mode-change.lock");
        let shared = fs.try_lock(&path, SHARED).unwrap();
        assert_kind(fs.try_lock(&path, EXCLUSIVE), VfsErrorKind::Locked);
        drop(shared);
        drop(fs.try_lock(&path, EXCLUSIVE).unwrap());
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
        assert_kind(fs.append(&path, b"!"), VfsErrorKind::Locked);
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
fn abandoning_a_process_releases_its_locks_without_its_guards() {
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
    assert_kind(dying.try_lock(lock, SHARED), VfsErrorKind::Locked);
    assert_kind(dying.lock_exclusive(root_lock), VfsErrorKind::Locked);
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
fn a_crash_loses_storage_and_leaves_the_locks_held() {
    let fs = MemFs::new();
    fs.create_dir_all(Path::new("/d")).unwrap();
    let held = fs.try_lock(Path::new("/d/x.lock"), EXCLUSIVE).unwrap();
    fs.simulate_crash();
    assert_kind(
        fs.try_lock(Path::new("/d/x.lock"), EXCLUSIVE),
        VfsErrorKind::Locked,
    );
    drop(held);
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
    drop(faulty.try_lock(lock, SHARED).unwrap());
    drop(held);
}
