// Copyright (c) Michael Grier.

use std::path::Path;
use std::sync::OnceLock;

use super::lock_trace_validation::{Tlc, Verdict, artifact_dir};
use crate::model_trace::{DurabilityAction, DurabilityTrace};
use crate::{MemFs, Vfs, VfsErrorKind};

static TLC: OnceLock<Option<Tlc>> = OnceLock::new();

fn validate(trace: &DurabilityTrace) -> Option<Verdict> {
    let gaps = trace.gaps();
    if !gaps.is_empty() {
        eprintln!("DURABILITY COVERAGE GAPS: {}", gaps.join(", "));
    }
    let Some(tlc) = TLC.get_or_init(Tlc::for_test) else {
        return None;
    };
    let dir = artifact_dir().unwrap();
    let path = dir.join("durability.ndjson");
    trace.write_to(&path).unwrap();
    let result = tlc.validate_durability(&path).unwrap();
    if result.verdict == Verdict::Rejected {
        eprintln!("DURABILITY TRACE REJECTED: {}", result.output);
    } else {
        std::fs::remove_dir_all(dir).unwrap();
    }
    Some(result.verdict)
}

pub(super) fn assert_modeled(trace: &DurabilityTrace) {
    assert!(
        trace.gaps().is_empty(),
        "unmodeled durability operations: {:?}",
        trace.gaps()
    );
    if let Some(verdict) = validate(trace) {
        assert_eq!(verdict, Verdict::Accepted);
    }
}

#[test]
fn records_writes_renames_removals_syncs_and_crashes_in_tree_order() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let dir = Path::new("/d");
    let source = Path::new("/d/source");
    let target = Path::new("/d/target");
    fs.create_dir(dir).unwrap();
    fs.fsync(dir).unwrap();
    fs.write(source, b"first").unwrap();
    fs.write(source, b"second").unwrap();
    fs.fsync(source).unwrap();
    fs.rename(source, target).unwrap();
    fs.fsync(dir).unwrap();
    let fs = fs.simulate_restart();
    fs.remove_file(target).unwrap();
    fs.fsync(dir).unwrap();
    fs.remove_dir(dir).unwrap();
    let events = trace.events();
    assert!(matches!(
        events[0].action,
        DurabilityAction::CreateDir { .. }
    ));
    assert!(matches!(
        events[2].action,
        DurabilityAction::CreateFile { .. }
    ));
    assert!(
        matches!(events[3].action, DurabilityAction::WriteFile { ref value, .. } if value == "7365636f6e64")
    );
    assert!(matches!(events[5].action, DurabilityAction::Move { .. }));
    assert!(matches!(events[7].action, DurabilityAction::Crash));
    assert!(matches!(
        events[8].action,
        DurabilityAction::RemoveFile { .. }
    ));
    assert!(matches!(
        events[10].action,
        DurabilityAction::RemoveEmptyDir { .. }
    ));
    assert_eq!(
        events.iter().map(|event| event.seq).collect::<Vec<_>>(),
        (1..=11).collect::<Vec<_>>()
    );
    assert_modeled(&trace);
}

#[test]
fn a_crash_logs_changed_paths_and_bytes_not_an_entire_snapshot() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let dir = Path::new("/d");
    let file = Path::new("/d/f");
    fs.create_dir(dir).unwrap();
    fs.fsync(dir).unwrap();
    fs.write(file, b"durable").unwrap();
    fs.fsync(file).unwrap();
    fs.fsync(dir).unwrap();
    fs.write(file, b"volatile").unwrap();
    fs.write(Path::new("/d/extra"), b"lost").unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(fs.read(file).unwrap(), b"durable");
    let crash = trace.events().pop().unwrap();
    assert!(matches!(crash.action, DurabilityAction::Crash));
    assert_eq!(crash.live.len(), 1);
    assert_eq!(crash.live[0].kind, "absent");
    assert_eq!(crash.live_data.len(), 1);
    assert_eq!(crash.live_data[0].value, "64757261626c65");
    assert_modeled(&trace);
}

#[test]
fn formerly_gapped_operations_are_modeled_and_copy_does_not_emit_nested_writes() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let source = Path::new("source");
    let target = Path::new("target");
    fs.write(source, b"source").unwrap();
    fs.append(source, b"more").unwrap();
    fs.copy_file(source, target).unwrap();
    fs.publish_new(Path::new("published"), b"published")
        .unwrap();
    fs.metadata(source).unwrap();
    fs.exists(source).unwrap();
    fs.truncate(source, 2).unwrap();
    assert!(trace.gaps().is_empty());
    assert_eq!(trace.events().len(), 7);
    assert!(matches!(
        trace.events()[2].action,
        DurabilityAction::CopyFile { .. }
    ));
    if let Some(verdict) = validate(&trace) {
        assert_eq!(verdict, Verdict::Accepted);
    }
}

#[test]
fn an_unknown_gap_remains_in_the_raw_trace_and_is_rejected() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    trace.record(
        DurabilityAction::Gap {
            operation: "unknown".into(),
            path: None,
            from: None,
            to: None,
            value: None,
            len: None,
        },
        Vec::new(),
        Vec::new(),
        Vec::new(),
        Vec::new(),
    );
    assert_eq!(trace.gaps(), ["unknown"]);
    if let Some(verdict) = validate(&trace) {
        assert_eq!(verdict, Verdict::Rejected);
    }
}

#[test]
fn a_fork_keeps_independent_history_and_process_views_share_the_sink() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    fs.write(Path::new("one"), b"one").unwrap();
    let other = fs.another_process();
    assert_eq!(other.trace_durability().unwrap().source(), trace.source());
    let fork = fs.fork();
    let fork_trace = fork.trace_durability().unwrap();
    assert_ne!(fork_trace.source(), trace.source());
    assert_eq!(fork_trace.events().len(), 1);
    fork.write(Path::new("two"), b"two").unwrap();
    assert_eq!(trace.events().len(), 1);
    assert_eq!(fork_trace.events().len(), 2);
    assert_eq!(fs.trace_durability().unwrap().source(), trace.source());
}

#[test]
fn a_sink_must_start_on_an_untouched_filesystem() {
    let fs = MemFs::new();
    fs.write(Path::new("prior"), b"x").unwrap();
    assert_eq!(
        fs.trace_durability().unwrap_err().kind(),
        VfsErrorKind::InvalidInput
    );
}

#[test]
fn failed_modeled_operations_do_not_emit_transitions() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    assert!(fs.fsync(Path::new("missing")).is_err());
    assert!(fs.rename(Path::new("missing"), Path::new("other")).is_err());
    assert!(fs.remove_dir(Path::new("missing")).is_err());
    assert!(fs.remove_file(Path::new("missing")).is_err());
    assert!(trace.events().is_empty());
    assert_modeled(&trace);
}

#[test]
fn directory_moves_include_all_live_descendants_and_repeated_shapes() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    fs.create_dir_all(Path::new("/d/src/a/b")).unwrap();
    fs.write(Path::new("/d/src/a/b/f"), b"x").unwrap();
    fs.rename(Path::new("/d/src"), Path::new("/d/dst")).unwrap();
    fs.rename(Path::new("/d/dst"), Path::new("/d/src")).unwrap();
    let moves: Vec<_> = trace
        .events()
        .into_iter()
        .filter_map(|event| match event.action {
            DurabilityAction::Move { from, to, pairs } => Some((from, to, pairs)),
            _ => None,
        })
        .collect();
    assert_eq!(moves.len(), 2);
    assert_eq!(moves[0].2.len(), 4);
    assert_eq!(moves[1].2.len(), 4);
    assert_eq!(moves[0].0, moves[1].1);
    assert_eq!(moves[0].1, moves[1].0);
    assert_modeled(&trace);
}

#[test]
fn implicit_root_file_sync_names_the_file() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    fs.write(Path::new("file"), b"root").unwrap();
    fs.fsync(Path::new("file")).unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(fs.read(Path::new("file")).unwrap(), b"root");
    assert!(trace.gaps().is_empty());
    assert!(matches!(
        trace.events()[1].action,
        DurabilityAction::SyncFile { .. }
    ));
    if let Some(verdict) = validate(&trace) {
        assert_eq!(verdict, Verdict::Accepted);
    }
}
