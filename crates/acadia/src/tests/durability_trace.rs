// Copyright (c) Michael Grier.

use std::path::Path;
use std::sync::OnceLock;

use super::lock_trace_validation::{Tlc, Verdict, artifact_dir};
use crate::model_trace::{DurabilityAction, DurabilityTrace};
use crate::{CrashOutcome, CrashPolicy, MemFs, PathMatcher, Vfs, VfsErrorKind};

static TLC: OnceLock<Option<Tlc>> = OnceLock::new();

fn validate(trace: &DurabilityTrace) -> Option<Verdict> {
    trace.mark_manual();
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
fn selected_outcomes_are_recorded_and_replay_with_their_exact_offset() {
    for outcome in [
        CrashOutcome::Lose,
        CrashOutcome::Keep,
        CrashOutcome::Prefix(1),
        CrashOutcome::Zeros(1),
    ] {
        let path = Path::new("file");
        let fs = MemFs::new();
        let trace = fs.trace_durability().unwrap();
        fs.write(path, b"A").unwrap();
        fs.fsync(path).unwrap();
        fs.append(path, b"BC").unwrap();
        let policy = CrashPolicy::lose().rule(PathMatcher::exact(path), outcome);
        let fs = fs.simulate_restart_with(&policy).unwrap();
        let event = trace.events().pop().unwrap();
        let DurabilityAction::CrashOutcome { choices } = event.action else {
            panic!("missing crash choices");
        };
        assert_eq!(choices.len(), 1);
        assert_eq!(choices[0].outcome, outcome.name());
        assert_eq!(choices[0].at, outcome.at());
        assert_eq!(fs.read(path).unwrap().first(), Some(&b'A'));
        assert_modeled(&trace);
    }
    let path = Path::new("file");
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    fs.write(path, b"A").unwrap();
    fs.fsync(path).unwrap();
    fs.write(path, b"BC").unwrap();
    let policy = CrashPolicy::lose().rule(PathMatcher::exact(path), CrashOutcome::Nothing);
    let fs = fs.simulate_restart_with(&policy).unwrap();
    assert!(fs.read(path).unwrap().is_empty());
    assert_modeled(&trace);
}

/// A recorded crash over many paths that are not files is checked in one step: TLC forks a step on
/// a quantified disjunction true on both sides, which these paths would make 2^41 continuations
/// (DESIGN-NOTES.md, "A step never forks on a state predicate"). Every name is synced first, so each
/// path has one crash candidate and the contract's crash states are not what is measured.
#[test]
fn a_crash_outcome_over_many_directories_is_checked_without_forking() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let top = Path::new("/top");
    fs.create_dir(top).unwrap();
    for i in 0..40 {
        fs.create_dir(&top.join(format!("d{i}"))).unwrap();
    }
    let file = top.join("file");
    fs.write(&file, b"A").unwrap();
    fs.fsync(&file).unwrap();
    fs.fsync(top).unwrap();
    let fs = fs.simulate_restart_with(&CrashPolicy::keep()).unwrap();
    assert_eq!(fs.read(&file).unwrap(), b"A");
    assert!(fs.exists(&top.join("d39")).unwrap());
    assert!(matches!(
        trace.events().last().unwrap().action,
        DurabilityAction::CrashOutcome { .. }
    ));
    assert_modeled(&trace);
}

/// Opening a lock creates its file, and a crash after the file's name is synced keeps it, so the
/// creation must be recorded or the crash outcome names a file the model never saw.
#[test]
fn opening_a_lock_records_the_creation_of_its_file() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let dir = Path::new("/store");
    let lock_path = dir.join("LOCK");
    fs.create_dir(dir).unwrap();
    let lock = fs.lock_exclusive(&lock_path).unwrap();
    assert!(trace.events().iter().any(|event| matches!(
        &event.action,
        DurabilityAction::CreateFile { value, .. } if value.is_empty()
    )));
    fs.fsync(dir).unwrap();
    drop(lock);
    let fs = fs.simulate_restart_with(&CrashPolicy::keep()).unwrap();
    assert!(fs.read(&lock_path).unwrap().is_empty());
    assert_modeled(&trace);
}

/// A file whose name a crash keeps but whose bytes were never synced reads as empty, and the crash
/// outcome records it as empty rather than leaving its data out. A policy that loses everything is
/// resolved as the default crash, which keeps only synced bytes, but it is still recorded as an
/// outcome whose data the model checks.
#[test]
fn a_crash_outcome_records_a_kept_file_without_durable_bytes_as_empty() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let dir = Path::new("/store");
    let lock_path = dir.join("LOCK");
    fs.create_dir(dir).unwrap();
    drop(fs.lock_exclusive(&lock_path).unwrap());
    fs.fsync(dir).unwrap();
    let fs = fs.simulate_restart();
    let fs = fs.simulate_restart_with(&CrashPolicy::lose()).unwrap();
    assert!(fs.read(&lock_path).unwrap().is_empty());
    let event = trace.events().pop().unwrap();
    assert!(matches!(
        event.action,
        DurabilityAction::CrashOutcome { .. }
    ));
    assert!(event.durable_data.iter().any(|data| data.value.is_empty()));
    assert_modeled(&trace);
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
fn formerly_gapped_mutations_are_modeled_without_nested_writes_or_reads() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let source = Path::new("source");
    let target = Path::new("target");
    fs.write(source, b"source").unwrap();
    // The sync keeps the append from extending the write's event, so it is recorded on its own.
    fs.fsync(source).unwrap();
    fs.append(source, b"more").unwrap();
    fs.copy_file(source, target).unwrap();
    fs.publish_new(Path::new("published"), b"published")
        .unwrap();
    fs.metadata(source).unwrap();
    fs.exists(source).unwrap();
    fs.truncate(source, 2).unwrap();
    assert!(trace.gaps().is_empty());
    assert_eq!(trace.events().len(), 6);
    assert!(matches!(
        trace.events()[2].action,
        DurabilityAction::Append { .. }
    ));
    assert!(matches!(
        trace.events()[3].action,
        DurabilityAction::CopyFile { .. }
    ));
    assert!(matches!(
        trace.events()[5].action,
        DurabilityAction::Truncate { .. }
    ));
    if let Some(verdict) = validate(&trace) {
        assert_eq!(verdict, Verdict::Accepted);
    }
}

#[test]
fn appends_directly_after_a_write_extend_its_event() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let file = Path::new("file");
    fs.write(file, b"ab").unwrap();
    fs.append(file, b"cd").unwrap();
    fs.append(file, b"ef").unwrap();
    fs.fsync(file).unwrap();
    fs.append(file, b"gh").unwrap();
    fs.append(file, b"ij").unwrap();
    let events = trace.events();
    assert_eq!(events.len(), 3, "{events:#?}");
    let DurabilityAction::CreateFile { value, .. } = &events[0].action else {
        panic!("expected the creation to carry the appends: {events:#?}");
    };
    assert_eq!(value, "616263646566");
    assert_eq!(events[0].live_data[0].value, "616263646566");
    assert!(matches!(
        events[1].action,
        DurabilityAction::SyncFile { .. }
    ));
    let DurabilityAction::Append { suffix, value, .. } = &events[2].action else {
        panic!("expected one append after the sync: {events:#?}");
    };
    assert_eq!(suffix, "6768696a");
    assert_eq!(value, "6162636465666768696a");
    assert_eq!(events[2].live_data[0].value, "6162636465666768696a");
    assert_modeled(&trace);
}

#[test]
fn an_append_after_another_files_event_is_recorded_on_its_own() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    fs.write(Path::new("a"), b"1").unwrap();
    fs.write(Path::new("b"), b"2").unwrap();
    fs.append(Path::new("a"), b"3").unwrap();
    fs.append(Path::new("b"), b"4").unwrap();
    let events = trace.events();
    assert_eq!(events.len(), 4, "{events:#?}");
    assert!(matches!(events[2].action, DurabilityAction::Append { .. }));
    assert!(matches!(events[3].action, DurabilityAction::Append { .. }));
    assert_modeled(&trace);
}

#[test]
fn a_stream_of_small_appends_records_one_event_in_linear_time() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let file = Path::new("stream");
    fs.write(file, &[]).unwrap();
    for n in 0..20_000u32 {
        fs.append(file, &[(n % 251) as u8]).unwrap();
    }
    let events = trace.events();
    assert_eq!(events.len(), 1);
    let DurabilityAction::CreateFile { value, .. } = &events[0].action else {
        panic!("expected one creation carrying the stream");
    };
    assert_eq!(value.len(), 40_000);
    assert_eq!(value, &events[0].live_data[0].value);
}

#[test]
fn metadata_and_exists_do_not_record_events_or_register_read_only_paths() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    fs.create_dir(Path::new("/dir")).unwrap();
    fs.write(Path::new("/dir/file"), b"data").unwrap();
    let mutations = trace.events();
    for _ in 0..4 {
        assert!(fs.metadata(Path::new("/dir")).unwrap().is_dir());
        assert_eq!(fs.metadata(Path::new("/dir/file")).unwrap().len, 4);
        assert!(fs.exists(Path::new("/dir/file")).unwrap());
        assert!(!fs.exists(Path::new("/dir/missing")).unwrap());
        assert!(!fs.exists(Path::new("/unknown")).unwrap());
        assert_eq!(
            fs.metadata(Path::new("/dir/missing")).unwrap_err().kind(),
            VfsErrorKind::NotFound
        );
    }
    assert_eq!(trace.events(), mutations);
    assert!(trace.gaps().is_empty());
    let mut output = Vec::new();
    trace.write(&mut output).unwrap();
    let header = std::str::from_utf8(&output)
        .unwrap()
        .lines()
        .next()
        .unwrap();
    let header: serde_json::Value = serde_json::from_str(header).unwrap();
    assert_eq!(header["paths"], serde_json::json!([1, 2]));
    assert_modeled(&trace);
}

#[test]
fn copy_records_the_destination_transition_once_for_new_and_existing_names() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let source = Path::new("/source");
    let target = Path::new("/target");
    fs.write(source, b"abc").unwrap();
    fs.copy_file(source, target).unwrap();
    fs.write(source, b"xyz").unwrap();
    fs.copy_file(source, target).unwrap();
    assert!(fs.copy_file(source, source).is_err());
    assert!(fs.copy_file(Path::new("/absent"), target).is_err());
    let events = trace.events();
    assert_eq!(events.len(), 4);
    for (index, value) in [(1, "616263"), (3, "78797a")] {
        let event = &events[index];
        assert!(
            matches!(&event.action, DurabilityAction::CopyFile { value: recorded, .. } if recorded == value)
        );
        assert_eq!(event.live.len(), 1);
        assert_eq!(event.live[0].kind, "file");
        assert_eq!(event.live_data.len(), 1);
        assert_eq!(event.live_data[0].inode, event.live[0].inode);
        assert_eq!(event.live_data[0].value, value);
    }
    assert_eq!(events[1].live[0], events[3].live[0]);
    assert_modeled(&trace);
}

#[test]
fn copy_orders_its_event_before_a_waiting_destination_write() {
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Mutex, mpsc};

    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let other = fs.another_process();
    let source = Path::new("/source");
    let target = Path::new("/target");
    fs.write(source, b"source").unwrap();
    fs.write(target, b"old").unwrap();
    let (checked, checking) = mpsc::channel();
    let (release, paused) = mpsc::channel::<()>();
    let paused = Mutex::new(paused);
    let armed = AtomicBool::new(true);
    fs.after_lock_check(move || {
        if armed.swap(false, Ordering::AcqRel) {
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
        copy.join().unwrap().unwrap();
        write.join().unwrap().unwrap();
    });
    let events = trace.events();
    assert_eq!(events.len(), 4);
    assert!(matches!(
        events[2].action,
        DurabilityAction::CopyFile { .. }
    ));
    assert!(
        matches!(&events[3].action, DurabilityAction::WriteFile { value, .. } if value == "777269746572")
    );
    assert_eq!(events[2].live[0], events[3].live[0]);
    assert_modeled(&trace);
}

#[test]
fn recorded_inode_identities_are_kept_when_a_new_file_takes_a_freed_path() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let first = Path::new("/first");
    let second = Path::new("/second");
    fs.write(first, b"old").unwrap();
    fs.remove_file(first).unwrap();
    fs.write(second, b"new").unwrap();
    fs.fsync(second).unwrap();
    let events = trace.events();
    assert_ne!(events[0].live[0].inode, events[2].live[0].inode);
    assert_eq!(events[2].live[0].inode, events[3].durable_data[0].inode);
    assert_modeled(&trace);
}

#[test]
fn syncing_a_root_file_over_a_durable_directory_records_its_removed_descendants() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    let root = Path::new("/root");
    let child = Path::new("/root/child");
    fs.create_dir(root).unwrap();
    fs.create_dir(child).unwrap();
    fs.fsync(root).unwrap();
    fs.remove_dir_all(root).unwrap();
    fs.write(root, b"file").unwrap();
    fs.fsync(root).unwrap();
    let events = trace.events();
    let sync = events.last().unwrap();
    assert!(matches!(sync.action, DurabilityAction::SyncFile { .. }));
    assert_eq!(sync.durable.len(), 2);
    assert_eq!(sync.durable[0].kind, "file");
    assert_eq!(sync.durable[1].kind, "absent");
    let fs = fs.simulate_restart();
    assert_eq!(fs.read(root).unwrap(), b"file");
    assert_eq!(
        fs.metadata(child).unwrap_err().kind(),
        VfsErrorKind::NotADirectory
    );
    assert_modeled(&trace);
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
fn a_sink_includes_mutations_before_it_was_requested() {
    let fs = MemFs::new();
    fs.write(Path::new("prior"), b"x").unwrap();
    let trace = fs.trace_durability().unwrap();
    assert!(matches!(
        trace.events()[0].action,
        DurabilityAction::CreateFile { .. }
    ));
    assert_modeled(&trace);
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
