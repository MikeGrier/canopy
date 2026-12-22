// Copyright (c) Michael Grier.

use std::path::Path;

use super::lock_trace_execution::{key, partitions, record_events, validate_events};
use super::lock_trace_validation::{Tlc, Verdict};
use crate::model_trace::{LockAction, LockEvent};
use crate::{LockMode, LockSpan, MemFs, Vfs};

fn event(file: u64, span: LockSpan, seq: u64) -> LockEvent {
    action_event(file, span, seq, seq, LockAction::Grant)
}

fn action_event(file: u64, span: LockSpan, seq: u64, proc: u64, action: LockAction) -> LockEvent {
    LockEvent {
        source: "test".into(),
        seq,
        proc,
        bounded: false,
        file,
        span,
        stray: None,
        action,
    }
}

fn range(offset: u64, len: u64) -> LockSpan {
    LockSpan::Range { offset, len }
}

#[test]
fn overlapping_ranges_are_one_trace_and_disjoint_ranges_are_independent() {
    let events = vec![
        event(0, range(8, 4), 1),
        event(0, range(0, 4), 2),
        event(0, range(4, 4), 3),
        event(0, range(20, 2), 4),
        event(1, range(0, 4), 5),
        event(0, range(2, 8), 6),
    ];
    let groups = partitions(events);
    assert_eq!(
        groups
            .iter()
            .map(|group| group.iter().map(|e| e.seq).collect::<Vec<_>>())
            .collect::<Vec<_>>(),
        vec![vec![2, 6], vec![3, 6], vec![1, 6], vec![4], vec![5]]
    );
}

#[test]
fn a_whole_file_span_bridges_all_its_ranges_but_not_other_files() {
    let events = vec![
        event(0, range(0, 1), 1),
        event(0, range(10, 1), 2),
        event(1, range(0, 1), 3),
        event(0, LockSpan::File, 4),
    ];
    let groups = partitions(events);
    assert_eq!(groups.len(), 3);
    assert_eq!(
        groups[0].iter().map(|e| e.seq).collect::<Vec<_>>(),
        vec![1, 4]
    );
    assert_eq!(
        groups[1].iter().map(|e| e.seq).collect::<Vec<_>>(),
        vec![2, 4]
    );
    assert_eq!(groups[2].iter().map(|e| e.seq).collect::<Vec<_>>(), vec![3]);
}

#[test]
fn a_broad_refusal_is_kept_only_where_a_holder_justified_it() {
    let far = range(10, 1);
    let low = range(0, 1);
    let events = vec![
        action_event(
            0,
            far,
            1,
            1,
            LockAction::Request {
                mode: LockMode::Exclusive,
            },
        ),
        action_event(0, far, 2, 1, LockAction::Grant),
        action_event(
            0,
            LockSpan::File,
            3,
            2,
            LockAction::Refuse {
                mode: LockMode::Exclusive,
            },
        ),
        action_event(
            0,
            low,
            4,
            3,
            LockAction::Request {
                mode: LockMode::Shared,
            },
        ),
        action_event(0, low, 5, 3, LockAction::Grant),
    ];
    let groups = partitions(events);
    assert_eq!(
        groups[0].iter().map(|e| e.seq).collect::<Vec<_>>(),
        vec![4, 5]
    );
    assert_eq!(
        groups[1].iter().map(|e| e.seq).collect::<Vec<_>>(),
        vec![1, 2, 3]
    );
}

#[test]
fn an_unjustified_broad_refusal_is_never_filtered_out() {
    let events = vec![
        action_event(
            0,
            LockSpan::File,
            1,
            1,
            LockAction::Refuse {
                mode: LockMode::Exclusive,
            },
        ),
        action_event(
            0,
            range(0, 1),
            2,
            2,
            LockAction::Request {
                mode: LockMode::Shared,
            },
        ),
    ];
    let groups = partitions(events);
    assert_eq!(groups.len(), 1);
    assert_eq!(
        groups[0].iter().map(|e| e.seq).collect::<Vec<_>>(),
        vec![1, 2]
    );
}

#[test]
fn cache_keys_rename_processes_but_keep_actions_modes_and_boundedness() {
    let left = vec![
        action_event(
            0,
            range(0, 1),
            1,
            10,
            LockAction::Request {
                mode: LockMode::Exclusive,
            },
        ),
        action_event(0, range(0, 1), 2, 10, LockAction::Grant),
        action_event(
            0,
            range(0, 1),
            3,
            20,
            LockAction::Refuse {
                mode: LockMode::Shared,
            },
        ),
    ];
    let mut right = left.clone();
    right[0].proc = 100;
    right[1].proc = 100;
    right[2].proc = 200;
    right[0].file = 99;
    right[0].span = range(10, 1);
    assert_eq!(key(&left), key(&right));
    right[0].action = LockAction::Request {
        mode: LockMode::Shared,
    };
    assert_ne!(key(&left), key(&right));
    right[0].action = LockAction::Request {
        mode: LockMode::Exclusive,
    };
    right[0].bounded = true;
    assert_ne!(key(&left), key(&right));
}

#[test]
fn recording_without_tlc_keeps_each_partition_and_never_overwrites() {
    let dir = super::lock_trace_validation::artifact_dir().unwrap();
    let events = vec![event(0, range(0, 1), 1), event(1, range(0, 1), 2)];
    assert_eq!(
        record_events(Path::new(""), &events).unwrap_err().kind(),
        std::io::ErrorKind::InvalidInput
    );
    assert_eq!(record_events(&dir, &events).unwrap(), 2);
    assert_eq!(record_events(&dir, &events).unwrap(), 2);
    let files = std::fs::read_dir(&dir)
        .unwrap()
        .collect::<Result<Vec<_>, _>>()
        .unwrap();
    assert_eq!(files.len(), 4);
    for file in files {
        let text = std::fs::read_to_string(file.path()).unwrap();
        assert_eq!(text.lines().count(), 1);
        let event: LockEvent = serde_json::from_str(text.trim_end()).unwrap();
        assert!(event.file == 0 || event.file == 1);
    }
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_neutered_memfs_conflict_rule_produces_a_trace_tlc_rejects() {
    let fs = MemFs::new();
    fs.ignore_lock_conflicts_for_model_trace();
    fs.disable_auto_lock_trace_validation();
    let trace = fs.trace_locks();
    let path = Path::new("mutated");
    let first = fs
        .try_lock(path, LockMode::Exclusive, LockSpan::File)
        .unwrap();
    let second = fs
        .try_lock(path, LockMode::Exclusive, LockSpan::File)
        .unwrap();
    drop((first, second));
    let Some(verdicts) = validate_events(&trace) else {
        return;
    };
    assert_eq!(verdicts, vec![Verdict::Rejected]);
}

#[test]
fn automatic_validation_rejects_a_neutered_lock_at_the_end_of_its_test() {
    if Tlc::for_test().is_none() {
        return;
    }

    let result = std::panic::catch_unwind(|| {
        let fs = MemFs::new();
        fs.ignore_lock_conflicts_for_model_trace();
        let path = Path::new("automatic-mutation");
        let first = fs
            .try_lock(path, LockMode::Exclusive, LockSpan::File)
            .unwrap();
        let second = fs
            .try_lock(path, LockMode::Exclusive, LockSpan::File)
            .unwrap();
        drop((first, second));
    });
    let panic = result.expect_err("the last MemFs reference validates its recorded execution");
    let message = panic
        .downcast_ref::<String>()
        .map(String::as_str)
        .or_else(|| panic.downcast_ref::<&str>().copied())
        .unwrap();
    assert!(message.contains("a recorded MemFs lock violated BoundedLock"));
}

#[cfg(target_os = "linux")]
#[test]
fn native_lock_refusal_and_release_are_ordered_with_the_holder() {
    let dir = super::TempDir::new("native-lock-trace");
    let path = dir.path().join("lock");
    let fs = crate::OsFs::new();
    let trace = fs.trace_locks(&path).unwrap();
    let holder = fs
        .try_lock(&path, LockMode::Exclusive, LockSpan::File)
        .unwrap();
    assert_eq!(
        fs.try_lock(&path, LockMode::Shared, LockSpan::File)
            .unwrap_err()
            .kind(),
        crate::VfsErrorKind::Locked
    );
    drop(holder);
    let events = trace.events();
    assert_eq!(
        events.iter().map(|e| e.action).collect::<Vec<_>>(),
        vec![
            LockAction::Request {
                mode: LockMode::Exclusive
            },
            LockAction::Grant,
            LockAction::Refuse {
                mode: LockMode::Shared
            },
            LockAction::Release
        ]
    );
}

#[test]
fn numbers_tlc_cannot_decode_are_strings_but_round_trip_exactly() {
    let small = event(0, range(i32::MAX as u64, 1), 1);
    let large = event(u64::MAX, range(i32::MAX as u64 + 1, u64::MAX), u64::MAX);
    let json = serde_json::to_value(&small).unwrap();
    assert_eq!(json["span"]["offset"], i32::MAX);
    assert_eq!(json["span"]["len"], 1);
    let json = serde_json::to_value(&large).unwrap();
    assert_eq!(json["span"]["offset"], (i32::MAX as u64 + 1).to_string());
    assert_eq!(json["span"]["len"], u64::MAX.to_string());
    assert_eq!(json["file"], u64::MAX.to_string());
    assert_eq!(json["seq"], u64::MAX.to_string());
    assert_eq!(json["proc"], u64::MAX.to_string());
    assert_eq!(serde_json::from_value::<LockEvent>(json).unwrap(), large);
}
