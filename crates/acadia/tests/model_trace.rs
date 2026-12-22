// Copyright (c) Michael Grier.

#![cfg(feature = "model-trace")]

use std::path::Path;

use acadia::model_trace::{LockAction, LockEvent};
use acadia::{LockMode, LockSpan, MemFs, Vfs, VfsErrorKind};

// The unit tests exercise the pure helpers; this target runs the JVM.
#[path = "../src/tests/lock_trace_validation.rs"]
mod runner;

use runner::{Tlc, Verdict, artifact_dir, artifact_root, assert_trace, fixture};

#[test]
fn the_checked_in_trace_is_accepted() {
    assert_trace(&fixture("accepted"));
}

#[test]
fn the_checked_in_control_is_rejected_and_its_trace_and_log_are_kept() {
    let Some(tlc) = Tlc::for_test() else { return };
    let validation = tlc.validate(&fixture("control")).unwrap();
    assert_eq!(
        validation.verdict,
        Verdict::Rejected,
        "{}",
        validation.output
    );
    assert!(validation.output.contains("trace rejected after event"));
    let trace = validation.artifact.unwrap();
    assert!(trace.starts_with(artifact_root()));
    assert_eq!(
        std::fs::read(&trace).unwrap(),
        std::fs::read(fixture("control")).unwrap()
    );
    assert_eq!(
        std::fs::read_to_string(trace.with_file_name("tlc.log")).unwrap(),
        validation.output
    );
    assert!(trace.with_file_name("dfs.log").is_file());
}

#[test]
fn real_memfs_events_are_accepted() {
    let Some(tlc) = Tlc::for_test() else { return };
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    let held = fs
        .try_lock(Path::new("file"), LockMode::Exclusive, LockSpan::File)
        .unwrap();
    let error = fs
        .try_lock(Path::new("file"), LockMode::Shared, LockSpan::File)
        .unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::Locked);
    drop(held);
    let dir = artifact_dir().unwrap();
    let path = dir.join("memfs.ndjson");
    trace.write_to(&path).unwrap();
    let validation = tlc.validate(&path).unwrap();
    assert_eq!(
        validation.verdict,
        Verdict::Accepted,
        "{}",
        validation.output
    );
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_rejection_after_the_dfs_prefix_is_still_checked_by_the_full_trace() {
    let Some(tlc) = Tlc::for_test() else { return };
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    for _ in 0..20 {
        drop(
            fs.try_lock(Path::new("long"), LockMode::Exclusive, LockSpan::File)
                .unwrap(),
        );
    }
    let mut events = trace.events();
    events[39].action = LockAction::Refuse {
        mode: LockMode::Exclusive,
    };
    let dir = artifact_dir().unwrap();
    let path = dir.join("long.ndjson");
    let mut output = std::io::BufWriter::new(std::fs::File::create(&path).unwrap());
    use std::io::Write;
    for event in &events {
        serde_json::to_writer(&mut output, event).unwrap();
        output.write_all(b"\n").unwrap();
    }
    output.flush().unwrap();
    drop(output);
    let validation = tlc.validate(&path).unwrap();
    assert_eq!(
        validation.verdict,
        Verdict::Rejected,
        "{}",
        validation.output
    );
    let artifact = validation.artifact.unwrap();
    let prefix = std::fs::read_to_string(artifact.with_file_name("dfs.ndjson")).unwrap();
    assert_eq!(prefix.lines().count(), 32);
    let prefix: Vec<LockEvent> = prefix
        .lines()
        .map(|line| serde_json::from_str(line).unwrap())
        .collect();
    assert_eq!(prefix, events[..32]);
    assert!(validation.output.contains("trace rejected after event"));
    std::fs::remove_dir_all(dir).unwrap();
}
