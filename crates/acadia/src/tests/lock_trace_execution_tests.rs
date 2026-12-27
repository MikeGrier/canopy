// Copyright (c) Michael Grier.

use std::path::Path;

use super::lock_trace_execution::{key, partitions, record_events, validate_events};
use super::lock_trace_validation::{Tlc, Verdict};
use crate::model_trace::{LockAction, LockEvent};
use crate::{LockMode, MemFs, Vfs};

fn event(file: u64, seq: u64) -> LockEvent {
    action_event(file, seq, seq, LockAction::Grant)
}

fn action_event(file: u64, seq: u64, proc: u64, action: LockAction) -> LockEvent {
    LockEvent {
        source: "test".into(),
        seq,
        proc,
        bounded: false,
        file,
        stray: None,
        action,
    }
}

#[test]
fn whole_file_events_partition_by_file_identity() {
    let events = vec![
        event(0, 1),
        event(0, 2),
        event(0, 3),
        event(1, 4),
        event(0, 5),
    ];
    let groups = partitions(events);
    assert_eq!(
        groups
            .iter()
            .map(|group| group.iter().map(|e| e.seq).collect::<Vec<_>>())
            .collect::<Vec<_>>(),
        vec![vec![1, 2, 3, 5], vec![4]]
    );
}

#[test]
fn a_whole_file_refusal_stays_with_its_file_events() {
    let events = vec![
        action_event(
            0,
            1,
            1,
            LockAction::Request {
                mode: LockMode::Exclusive,
            },
        ),
        action_event(0, 2, 1, LockAction::Grant),
        action_event(
            0,
            3,
            2,
            LockAction::Refuse {
                mode: LockMode::Exclusive,
            },
        ),
        action_event(
            0,
            4,
            3,
            LockAction::Request {
                mode: LockMode::Shared,
            },
        ),
        action_event(0, 5, 3, LockAction::Grant),
    ];
    let groups = partitions(events);
    assert_eq!(
        groups[0].iter().map(|e| e.seq).collect::<Vec<_>>(),
        vec![1, 2, 3, 4, 5]
    );
}

#[test]
fn cache_keys_rename_processes_but_keep_actions_modes_and_boundedness() {
    let left = vec![
        action_event(
            0,
            1,
            10,
            LockAction::Request {
                mode: LockMode::Exclusive,
            },
        ),
        action_event(0, 2, 10, LockAction::Grant),
        action_event(
            0,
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
    let events = vec![event(0, 1), event(1, 2)];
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
    let first = fs.try_lock(path, LockMode::Exclusive).unwrap();
    let second = fs.try_lock(path, LockMode::Exclusive).unwrap();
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
        let first = fs.try_lock(path, LockMode::Exclusive).unwrap();
        let second = fs.try_lock(path, LockMode::Exclusive).unwrap();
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
    let holder = fs.try_lock(&path, LockMode::Exclusive).unwrap();
    assert_eq!(
        fs.try_lock(&path, LockMode::Shared).unwrap_err().kind(),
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
    let small = event(0, 1);
    let large = event(u64::MAX, u64::MAX);
    let json = serde_json::to_value(&small).unwrap();
    assert_eq!(json["file"], 0);
    let json = serde_json::to_value(&large).unwrap();
    assert_eq!(json["file"], u64::MAX.to_string());
    assert_eq!(json["seq"], u64::MAX.to_string());
    assert_eq!(json["proc"], u64::MAX.to_string());
    assert_eq!(serde_json::from_value::<LockEvent>(json).unwrap(), large);
}
