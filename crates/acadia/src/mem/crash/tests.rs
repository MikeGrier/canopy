// Copyright (c) Michael Grier.

use std::path::Path;

use super::{CrashOutcome, CrashPolicy};
use crate::{
    Fault, FaultOp, FaultPolicy, FaultyFs, MemFs, PathMatcher, RecordLog, Vfs, VfsErrorKind, When,
};

fn synced(path: &Path, data: &[u8]) -> MemFs {
    let fs = MemFs::new();
    fs.write(path, data).unwrap();
    fs.fsync(path).unwrap();
    fs
}

#[test]
fn loss_is_the_default_and_is_independent_of_the_selected_policy() {
    let path = Path::new("file");
    let fs = synced(path, b"old");
    fs.write(path, b"new").unwrap();
    let lost = fs.fork().simulate_restart();
    assert_eq!(lost.read(path).unwrap(), b"old");
    let kept = fs.simulate_restart_with(&CrashPolicy::keep()).unwrap();
    assert_eq!(kept.read(path).unwrap(), b"new");
    assert_eq!(kept.simulate_restart().read(path).unwrap(), b"new");
}

#[test]
fn a_path_rule_keeps_its_name_and_bytes_but_not_other_paths() {
    let fs = MemFs::new();
    fs.create_dir(Path::new("dir")).unwrap();
    fs.write(Path::new("dir/keep"), b"keep").unwrap();
    fs.write(Path::new("dir/lose"), b"lose").unwrap();
    let policy = CrashPolicy::lose().rule(PathMatcher::exact("dir/keep"), CrashOutcome::Keep);
    let fs = fs.simulate_restart_with(&policy).unwrap();
    assert!(fs.exists(Path::new("dir")).unwrap());
    assert_eq!(fs.read(Path::new("dir/keep")).unwrap(), b"keep");
    assert!(!fs.exists(Path::new("dir/lose")).unwrap());
}

#[test]
fn path_rules_are_first_matching_and_do_not_consume_fault_schedules() {
    let fs = MemFs::new();
    fs.write(Path::new("file"), b"data").unwrap();
    let policy = FaultPolicy::new()
        .inject(
            FaultOp::Read,
            "file",
            Fault::Fail(VfsErrorKind::Other),
            When::Once,
        )
        .crash_rule(PathMatcher::file_name("file"), CrashOutcome::Keep)
        .crash_rule(PathMatcher::exact("file"), CrashOutcome::Lose);
    let fs = FaultyFs::new(fs, policy);
    let fs = fs.simulate_restart();
    assert_eq!(
        fs.read(Path::new("file")).unwrap_err().kind(),
        VfsErrorKind::Other
    );
    assert_eq!(fs.read(Path::new("file")).unwrap(), b"data");
}

#[test]
fn a_selected_directory_can_keep_only_selected_children() {
    let fs = MemFs::new();
    fs.create_dir(Path::new("dir")).unwrap();
    fs.write(Path::new("dir/a"), b"a").unwrap();
    fs.write(Path::new("dir/b"), b"b").unwrap();
    let policy = CrashPolicy::lose().rule(PathMatcher::exact("dir"), CrashOutcome::Keep);
    let fs = fs.simulate_restart_with(&policy).unwrap();
    assert!(fs.exists(Path::new("dir")).unwrap());
    assert!(!fs.exists(Path::new("dir/a")).unwrap());
    assert!(!fs.exists(Path::new("dir/b")).unwrap());
}

#[test]
fn keep_can_remove_an_unsynced_removal_and_preserve_a_synced_name() {
    let path = Path::new("file");
    let fs = synced(path, b"old");
    fs.remove_file(path).unwrap();
    let fs = fs.simulate_restart_with(&CrashPolicy::keep()).unwrap();
    assert!(!fs.exists(path).unwrap());
    assert!(!fs.simulate_restart().exists(path).unwrap());
}

#[test]
fn a_torn_append_keeps_its_synced_prefix_and_each_requested_point() {
    let path = Path::new("file");
    let fs = synced(path, b"A");
    fs.append(path, b"BC").unwrap();
    for (at, expected) in [
        (0, &b"A"[..]),
        (1, &b"AB"[..]),
        (2, &b"ABC"[..]),
        (8, &b"ABC"[..]),
    ] {
        let fs = fs
            .fork()
            .simulate_restart_with(&CrashPolicy::tear(at))
            .unwrap();
        assert_eq!(fs.read(path).unwrap(), expected);
    }
}

#[test]
fn whole_changes_are_lost_by_the_tear_policy_even_if_followed_by_an_append() {
    let path = Path::new("file");
    let fs = synced(path, b"old");
    fs.write(path, b"new").unwrap();
    fs.append(path, b"tail").unwrap();
    let fs = fs.simulate_restart_with(&CrashPolicy::tear(2)).unwrap();
    assert_eq!(fs.read(path).unwrap(), b"old");
}

#[test]
fn zeros_keep_the_synced_prefix_and_fill_only_the_requested_tail() {
    let path = Path::new("file");
    let fs = synced(path, b"A");
    fs.append(path, b"BC").unwrap();
    for (at, expected) in [
        (0, &b"A"[..]),
        (1, &b"A\0"[..]),
        (2, &b"A\0\0"[..]),
        (8, &b"A\0\0"[..]),
    ] {
        let policy = CrashPolicy::lose().rule(PathMatcher::exact(path), CrashOutcome::Zeros(at));
        let fs = fs.fork().simulate_restart_with(&policy).unwrap();
        assert_eq!(fs.read(path).unwrap(), expected);
    }
}

#[test]
fn nothing_resolves_an_unsynced_whole_file_but_never_discards_a_synced_append_prefix() {
    let path = Path::new("file");
    let fs = synced(path, b"old");
    fs.write(path, b"new").unwrap();
    let policy = CrashPolicy::lose().rule(PathMatcher::exact(path), CrashOutcome::Nothing);
    let result = fs.fork().simulate_restart_with(&policy).unwrap();
    assert_eq!(result.read(path).unwrap(), b"");
    let fs = synced(path, b"old");
    fs.append(path, b"tail").unwrap();
    assert_eq!(
        fs.simulate_restart_with(&policy).unwrap_err().kind(),
        VfsErrorKind::InvalidInput
    );
    assert_eq!(fs.read(path).unwrap(), b"oldtail");
}

#[test]
fn iterator_counts_distinct_outcomes_for_an_append_and_for_independent_paths() {
    let one = Path::new("one");
    let two = Path::new("two");
    let fs = synced(one, b"A");
    fs.append(one, b"BC").unwrap();
    let states: Vec<_> = fs
        .crash_outcomes()
        .map(|policy| {
            fs.fork()
                .simulate_restart_with(&policy)
                .unwrap()
                .read(one)
                .unwrap()
        })
        .collect();
    assert_eq!(
        states,
        [
            b"A".to_vec(),
            b"ABC".to_vec(),
            b"AB".to_vec(),
            b"A\0".to_vec(),
            b"A\0\0".to_vec()
        ]
    );
    let fs = synced(one, b"A");
    fs.write(two, b"A").unwrap();
    fs.fsync(two).unwrap();
    fs.append(one, b"B").unwrap();
    fs.append(two, b"B").unwrap();
    assert_eq!(fs.crash_outcomes().count(), 9);
}

#[test]
fn iterator_handles_new_names_whole_changes_and_unchanged_files() {
    let path = Path::new("file");
    let fs = MemFs::new();
    assert_eq!(fs.crash_outcomes().count(), 1);
    fs.write(path, b"new").unwrap();
    assert_eq!(fs.crash_outcomes().count(), 6);
    fs.fsync(path).unwrap();
    assert_eq!(fs.crash_outcomes().count(), 1);
}

#[test]
fn a_torn_and_zero_filled_record_tail_are_repaired_before_reopening() {
    for (tail, zeros) in [(3, false), (8, false), (3, true), (8, true)] {
        let path = Path::new("log");
        let fs = MemFs::new();
        let log = RecordLog::open(&fs, path).unwrap();
        log.append(b"first").unwrap();
        let baseline = fs.read(path).unwrap();
        fs.append(path, b"bad-record\n").unwrap();
        let outcome = if zeros {
            CrashOutcome::Zeros(tail)
        } else {
            CrashOutcome::Prefix(tail)
        };
        let policy = CrashPolicy::lose().rule(PathMatcher::exact(path), outcome);
        let fs = fs.simulate_restart_with(&policy).unwrap();
        let recovered = RecordLog::open(&fs, path).unwrap();
        assert_eq!(recovered.records().unwrap(), [b"first".to_vec()]);
        assert_eq!(fs.read(path).unwrap(), baseline);
    }
}

#[test]
fn configured_faults_and_crashes_leave_processes_ended() {
    let fs = MemFs::new();
    let peer = fs.another_process();
    fs.write(Path::new("file"), b"data").unwrap();
    let policy = FaultPolicy::new().crash_policy(CrashPolicy::keep());
    let fs = FaultyFs::new(fs, policy);
    let next = fs.try_simulate_restart().unwrap();
    assert_eq!(next.read(Path::new("file")).unwrap(), b"data");
    assert_eq!(
        peer.read(Path::new("file")).unwrap_err().kind(),
        VfsErrorKind::ProcessEnded
    );
    assert_eq!(
        fs.read(Path::new("file")).unwrap_err().kind(),
        VfsErrorKind::ProcessEnded
    );
}

#[test]
fn crash_with_policy_ends_the_current_view_and_invalid_rules_are_atomic() {
    let path = Path::new("file");
    let fs = synced(path, b"old");
    fs.append(path, b"tail").unwrap();
    let invalid = CrashPolicy::lose().rule(PathMatcher::exact(path), CrashOutcome::Nothing);
    assert_eq!(
        fs.simulate_crash_with(&invalid).unwrap_err().kind(),
        VfsErrorKind::InvalidInput
    );
    assert_eq!(fs.read(path).unwrap(), b"oldtail");
    fs.simulate_crash_with(&CrashPolicy::keep()).unwrap();
    assert_eq!(
        fs.read(path).unwrap_err().kind(),
        VfsErrorKind::ProcessEnded
    );
}
