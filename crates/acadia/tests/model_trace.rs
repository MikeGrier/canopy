// Copyright (c) Michael Grier.

#![cfg(feature = "model-trace")]

use std::path::Path;

#[cfg(any(windows, target_os = "linux"))]
use acadia::OsFs;
use acadia::model_trace::{LockAction, LockEvent};
use acadia::{
    Fault, FaultOp, FaultPolicy, FaultyFs, LockMode, MemFs, RecordLog, Vfs, VfsErrorKind, When,
};

// The unit tests exercise the pure helpers; this target runs the JVM.
#[path = "../src/tests/lock_trace_validation.rs"]
mod runner;
#[cfg(any(windows, target_os = "linux"))]
#[path = "model_trace/vfs_durability.rs"]
mod vfs_durability;

use runner::{
    Tlc, Verdict, artifact_dir, artifact_root, assert_trace, configuration, directory, fixture,
};

#[test]
fn memfs_case_only_renames_replay_as_in_place() {
    let fs = MemFs::new_case_insensitive();
    let trace = fs.trace_durability().unwrap();
    fs.create_dir(Path::new("Dir")).unwrap();
    fs.write(Path::new("Dir/Mixed"), b"x").unwrap();
    fs.fsync(Path::new("dir/mixed")).unwrap();
    fs.rename(Path::new("DIR/MIXED"), Path::new("dIR/mIxEd"))
        .unwrap();
    fs.fsync(Path::new("DIR/mIXED")).unwrap();
    fs.fsync(Path::new("dir")).unwrap();
    fs.rename(Path::new("dir"), Path::new("dIR")).unwrap();
    fs.fsync(Path::new("DIR")).unwrap();
    fs.write(Path::new("DiR/MIXED"), b"y").unwrap();
    assert!(trace.gaps().is_empty());
    let events = trace.events();
    assert!(matches!(
        events[3].action,
        acadia::model_trace::DurabilityAction::Rename { .. }
    ));
    assert!(matches!(
        events[6].action,
        acadia::model_trace::DurabilityAction::Rename { .. }
    ));
    if let Some(tlc) = Tlc::for_test() {
        let dir = artifact_dir().unwrap();
        let path = dir.join("memfs-case.ndjson");
        trace.write_to(&path).unwrap();
        let verdict = tlc.validate_durability(&path).unwrap();
        assert_eq!(verdict.verdict, Verdict::Accepted, "{}", verdict.output);
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn automatic_long_durability_trace_replays_every_event() {
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    for n in 0..10 {
        fs.write(Path::new("file"), &[n]).unwrap();
    }
    assert_eq!(trace.events().len(), 10);
    if let Some(tlc) = Tlc::for_test() {
        let dir = artifact_dir().unwrap();
        let path = dir.join("automatic-long.ndjson");
        trace.write_to(&path).unwrap();
        let verdict = tlc.validate_durability_auto(&path).unwrap();
        assert_eq!(verdict.verdict, Verdict::Accepted, "{}", verdict.output);
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn wsl_trace_handoff() {
    if let Some(dir) = directory("ACADIA_TLC_RECORD_DIR") {
        if std::env::consts::OS != "linux" {
            panic!("the recording host must be Linux");
        }
        std::fs::create_dir_all(&dir).unwrap();
        let fs = MemFs::new();
        let trace = fs.trace_locks();
        let path = Path::new("wsl-handoff");
        let held = fs.try_lock(path, LockMode::Exclusive).unwrap();
        assert_eq!(
            fs.try_lock(path, LockMode::Shared).unwrap_err().kind(),
            VfsErrorKind::Locked
        );
        drop(held);
        trace.write_to(&dir.join("wsl.ndjson")).unwrap();
        let manifest = serde_json::json!({
            "host": "linux",
            "wsl": std::env::var("WSL_DISTRO_NAME").ok(),
        });
        std::fs::write(
            dir.join("wsl-host.json"),
            serde_json::to_vec(&manifest).unwrap(),
        )
        .unwrap();
        return;
    }
    if let Some(dir) = directory("ACADIA_TLC_REPLAY_DIR") {
        if std::env::consts::OS != "windows" {
            panic!("the replay host must be Windows");
        }
        let manifest = std::fs::read(dir.join("wsl-host.json")).expect("WSL recording manifest");
        let manifest: serde_json::Value = serde_json::from_slice(&manifest).unwrap();
        assert_eq!(manifest["host"], "linux");
        assert!(
            manifest["wsl"]
                .as_str()
                .is_some_and(|name| !name.is_empty())
        );
        let tlc = Tlc::for_test().expect("Windows must provide TLC for WSL replay");
        assert!(tlc.replay_directory(&dir).unwrap() > 0);
        return;
    }
    eprintln!("SKIPPED: set ACADIA_TLC_RECORD_DIR or ACADIA_TLC_REPLAY_DIR for the WSL handoff");
}

#[test]
fn the_checked_in_trace_is_accepted() {
    assert_trace(&fixture("accepted"));
}

#[test]
fn bounded_configuration_still_names_its_process_sets() {
    let text = configuration(Path::new("trace.ndjson")).unwrap();
    assert!(text.contains("Procs <- TraceProcs"));
    assert!(text.contains("Bounded <- TraceBounded"));
}

#[test]
fn the_checked_in_queue_trace_is_accepted_and_its_control_is_rejected() {
    let Some(tlc) = Tlc::for_test() else { return };
    let dir = artifact_dir().unwrap();
    let accepted = dir.join("accepted.ndjson");
    let control = dir.join("control.ndjson");
    std::fs::copy(
        Path::new(env!("CARGO_MANIFEST_DIR")).join("spec/traces/WaiterQueueTrace-accepted.ndjson"),
        &accepted,
    )
    .unwrap();
    std::fs::copy(
        Path::new(env!("CARGO_MANIFEST_DIR")).join("spec/traces/WaiterQueueTrace-control.ndjson"),
        &control,
    )
    .unwrap();
    assert_eq!(
        tlc.validate_queue(&accepted).unwrap().verdict,
        Verdict::Accepted
    );
    assert!(tlc.replay_directory(&dir).unwrap_err().contains("control"));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn durability_replay_dispatches_checked_traces_and_real_memfs_events() {
    let Some(tlc) = Tlc::for_test() else { return };
    let dir = artifact_dir().unwrap();
    let spec = Path::new(env!("CARGO_MANIFEST_DIR")).join("spec/traces");
    std::fs::copy(
        spec.join("MemFsDurabilityTrace-accepted.ndjson"),
        dir.join("accepted.ndjson"),
    )
    .unwrap();
    assert_eq!(tlc.replay_directory(&dir).unwrap(), 1);
    std::fs::copy(
        spec.join("MemFsDurabilityTrace-control.ndjson"),
        dir.join("control.ndjson"),
    )
    .unwrap();
    assert!(tlc.replay_directory(&dir).unwrap_err().contains("control"));
    std::fs::remove_file(dir.join("control.ndjson")).unwrap();
    let fs = MemFs::new();
    let trace = fs.trace_durability().unwrap();
    fs.create_dir(Path::new("/d")).unwrap();
    fs.fsync(Path::new("/d")).unwrap();
    fs.write(Path::new("/d/f"), b"data").unwrap();
    fs.fsync(Path::new("/d/f")).unwrap();
    fs.fsync(Path::new("/d")).unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(fs.read(Path::new("/d/f")).unwrap(), b"data");
    trace.write_to(&dir.join("real.ndjson")).unwrap();
    assert_eq!(tlc.replay_directory(&dir).unwrap(), 2);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn vfs_durability_replay_dispatches_accepted_and_rejected_contract_traces() {
    let Some(tlc) = Tlc::for_test() else { return };
    let dir = artifact_dir().unwrap();
    let spec = Path::new(env!("CARGO_MANIFEST_DIR")).join("spec/traces");
    let accepted = dir.join("accepted.ndjson");
    let control = dir.join("control.ndjson");
    std::fs::copy(spec.join("VfsDurabilityTrace-accepted.ndjson"), &accepted).unwrap();
    std::fs::copy(spec.join("VfsDurabilityTrace-control.ndjson"), &control).unwrap();
    assert_eq!(
        tlc.validate_vfs_durability(&accepted).unwrap().verdict,
        Verdict::Accepted
    );
    assert_eq!(
        tlc.validate_vfs_durability(&control).unwrap().verdict,
        Verdict::Rejected
    );
    let wrong_order = dir.join("wrong-order.ndjson");
    std::fs::copy(
        spec.join("VfsDurabilityTrace-wrong-order.ndjson"),
        &wrong_order,
    )
    .unwrap();
    assert_eq!(
        tlc.validate_vfs_durability(&wrong_order).unwrap().verdict,
        Verdict::Rejected
    );
    std::fs::remove_file(&wrong_order).unwrap();
    assert!(tlc.replay_directory(&dir).unwrap_err().contains("control"));
    std::fs::remove_file(&control).unwrap();
    assert_eq!(tlc.replay_directory(&dir).unwrap(), 1);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn record_log_configuration_supplies_typed_histories_and_token_encoding() {
    let dir = artifact_dir().unwrap();
    let file = dir.join("typed-histories.ndjson");
    std::fs::write(
        &file,
        concat!(
            "{\"model\":\"RecordLog\",\"event\":\"Append\",\"payload\":\"A\",\"checksum\":\"e16dcdee\",\"index\":1}\n",
            "{\"model\":\"RecordLog\",\"event\":\"Append\",\"payload\":\"B\",\"checksum\":\"f23d3e1a\",\"index\":12}\n"
        ),
    )
    .unwrap();
    let config = runner::configuration_for(runner::Model::RecordLog, &file).unwrap();
    assert!(config.contains("Token <- TraceToken"));
    assert!(config.contains("EncodedValues <- TraceEncodedValues"));
    assert!(config.contains("EncodedStrings = {\"~1\", \"~12\", \"~1~12\"}"));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn record_log_memfs_operations_replay_against_the_record_contract() {
    let Some(tlc) = Tlc::for_test() else { return };
    let fs = MemFs::new();
    let path = Path::new("log");
    let log = RecordLog::open(&fs, path).unwrap();
    let trace = log.trace();
    log.append(b"A").unwrap();
    log.sync().unwrap();
    log.append(b"B").unwrap();
    assert_eq!(log.records().unwrap(), vec![b"A".to_vec(), b"B".to_vec()]);
    log.clear().unwrap();
    log.append(b"after clear").unwrap();
    let fs = fs.simulate_restart();
    trace.crash();
    let log = RecordLog::open_with_trace(&fs, path, trace.clone()).unwrap();
    assert_eq!(log.records().unwrap(), vec![b"after clear".to_vec()]);
    let dir = artifact_dir().unwrap();
    let file = dir.join("record.ndjson");
    trace.write_to(&file).unwrap();
    let result = tlc.validate_record_log(&file).unwrap();
    assert_eq!(result.verdict, Verdict::Accepted, "{}", result.output);
    assert_eq!(tlc.replay_directory(&dir).unwrap(), 1);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn record_log_trace_rejects_a_wrong_frame() {
    use acadia::model_trace::RecordLogAction;
    use std::io::Write;

    let Some(tlc) = Tlc::for_test() else { return };
    let fs = MemFs::new();
    let log = RecordLog::open(&fs, "log").unwrap();
    log.append(b"A").unwrap();
    let mut events = log.trace().events();
    let RecordLogAction::Append { frame, .. } = &mut events[2].action else {
        panic!("third event is the append");
    };
    frame.replace_range(0..2, "00");
    let dir = artifact_dir().unwrap();
    let file = dir.join("bad-frame.ndjson");
    let mut output = std::fs::File::create(&file).unwrap();
    for event in events {
        serde_json::to_writer(&mut output, &event).unwrap();
        output.write_all(b"\n").unwrap();
    }
    let result = tlc.validate_record_log(&file).unwrap();
    assert_eq!(result.verdict, Verdict::Rejected, "{}", result.output);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn record_log_trace_replays_failed_sync_and_torn_append_repair() {
    let Some(tlc) = Tlc::for_test() else { return };
    let mem = MemFs::new();
    let path = Path::new("log");
    let policy = FaultPolicy::new()
        .inject(FaultOp::Fsync, path, Fault::io_error(), When::OnCall(2))
        .inject(
            FaultOp::Append,
            path,
            Fault::short_write(4),
            When::OnCall(3),
        );
    let fs = FaultyFs::new(mem.another_process(), policy);
    let log = RecordLog::open(&fs, path).unwrap();
    let trace = log.trace();
    assert!(log.append(b"A").is_err());
    assert!(log.append(b"B").is_err());
    assert_eq!(log.records().unwrap(), vec![b"A".to_vec()]);
    log.append(b"C").unwrap();
    let mem = mem.simulate_restart();
    trace.crash();
    let log = RecordLog::open_with_trace(&mem, path, trace.clone()).unwrap();
    assert_eq!(log.records().unwrap(), vec![b"A".to_vec(), b"C".to_vec()]);
    let dir = artifact_dir().unwrap();
    let file = dir.join("faults.ndjson");
    trace.write_to(&file).unwrap();
    let result = tlc.validate_record_log(&file).unwrap();
    assert_eq!(result.verdict, Verdict::Accepted, "{}", result.output);
    std::fs::remove_dir_all(dir).unwrap();
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn record_log_osfs_operations_replay_against_the_record_contract() {
    let tlc = Tlc::for_test();
    let dir = artifact_dir().unwrap();
    let log_path = dir.join("log");
    let fs = OsFs::new();
    let log = RecordLog::open(&fs, &log_path).unwrap();
    let trace = log.trace();
    log.append(b"A").unwrap();
    log.sync().unwrap();
    log.append(b"B").unwrap();
    assert_eq!(log.records().unwrap(), [b"A".to_vec(), b"B".to_vec()]);
    log.clear().unwrap();
    assert!(log.records().unwrap().is_empty());
    log.append(b"after clear").unwrap();
    let reopened = RecordLog::open_with_trace(&fs, &log_path, trace.clone()).unwrap();
    assert_eq!(reopened.records().unwrap(), [b"after clear".to_vec()]);
    let file = dir.join("record.ndjson");
    trace.write_to(&file).unwrap();
    if let Some(tlc) = tlc {
        let result = tlc.validate_record_log(&file).unwrap();
        assert_eq!(result.verdict, Verdict::Accepted, "{}", result.output);
        assert_eq!(tlc.replay_directory(&dir).unwrap(), 1);
    }
    std::fs::remove_dir_all(dir).unwrap();
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn record_log_osfs_torn_tail_is_repaired_and_replays_on_reopen() {
    use acadia::model_trace::RecordLogAction;

    let tlc = Tlc::for_test();
    for tail in [&b"e16d"[..], &b"00000000 A\n"[..], &b"000000000000"[..]] {
        let dir = artifact_dir().unwrap();
        let log_path = dir.join("log");
        let fs = OsFs::new();
        let log = RecordLog::open(&fs, &log_path).unwrap();
        let trace = log.trace();
        log.append(b"A").unwrap();
        fs.append(&log_path, tail).unwrap();
        assert_eq!(log.records().unwrap(), [b"A".to_vec()]);
        let reopened = RecordLog::open_with_trace(&fs, &log_path, trace.clone()).unwrap();
        assert_eq!(reopened.records().unwrap(), [b"A".to_vec()]);
        assert_eq!(fs.read(&log_path).unwrap(), b"e16dcdee A\n");
        let actions = trace.events();
        assert!(
            actions
                .iter()
                .any(|event| matches!(event.action, RecordLogAction::SyncCut { ok: true }))
        );
        let file = dir.join("torn.ndjson");
        trace.write_to(&file).unwrap();
        if let Some(tlc) = &tlc {
            let result = tlc.validate_record_log(&file).unwrap();
            assert_eq!(result.verdict, Verdict::Accepted, "{}", result.output);
        }
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn record_log_osfs_failed_sync_and_short_append_replay_against_the_contract() {
    use acadia::model_trace::RecordLogAction;

    let tlc = Tlc::for_test();
    let dir = artifact_dir().unwrap();
    let log_path = dir.join("log");
    let policy = FaultPolicy::new()
        .inject(
            FaultOp::Fsync,
            &log_path,
            Fault::io_error(),
            When::OnCall(2),
        )
        .inject(
            FaultOp::Append,
            &log_path,
            Fault::short_write(4),
            When::OnCall(3),
        );
    let fs = FaultyFs::new(OsFs::new(), policy);
    let log = RecordLog::open(&fs, &log_path).unwrap();
    let trace = log.trace();
    assert!(log.append(b"A").is_err());
    assert!(log.append(b"B").is_err());
    assert_eq!(log.records().unwrap(), [b"A".to_vec()]);
    log.append(b"C").unwrap();
    assert_eq!(log.records().unwrap(), [b"A".to_vec(), b"C".to_vec()]);
    let actions = trace.events();
    assert!(
        actions
            .iter()
            .any(|event| matches!(event.action, RecordLogAction::SyncAppend { ok: false }))
    );
    assert!(
        actions
            .iter()
            .any(|event| matches!(event.action, RecordLogAction::Append { ok: false, .. }))
    );
    assert!(
        actions
            .iter()
            .any(|event| matches!(event.action, RecordLogAction::SyncCut { ok: true }))
    );
    let file = dir.join("faults.ndjson");
    trace.write_to(&file).unwrap();
    if let Some(tlc) = tlc {
        let result = tlc.validate_record_log(&file).unwrap();
        assert_eq!(result.verdict, Verdict::Accepted, "{}", result.output);
    }
    std::fs::remove_dir_all(dir).unwrap();
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn record_log_osfs_trace_rejects_a_wrong_frame() {
    use acadia::model_trace::RecordLogAction;
    use std::io::Write;

    let tlc = Tlc::for_test();
    let dir = artifact_dir().unwrap();
    let fs = OsFs::new();
    let log = RecordLog::open(&fs, dir.join("log")).unwrap();
    log.append(b"A").unwrap();
    let mut events = log.trace().events();
    let RecordLogAction::Append { frame, .. } = &mut events[2].action else {
        panic!("third event is append");
    };
    assert!(frame.starts_with("65"));
    frame.replace_range(0..2, "00");
    let file = dir.join("wrong-frame.ndjson");
    let mut output = std::fs::File::create(&file).unwrap();
    for event in events {
        serde_json::to_writer(&mut output, &event).unwrap();
        output.write_all(b"\n").unwrap();
    }
    if let Some(tlc) = tlc {
        let result = tlc.validate_record_log(&file).unwrap();
        assert_eq!(result.verdict, Verdict::Rejected, "{}", result.output);
    }
    std::fs::remove_dir_all(dir).unwrap();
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
    let held = fs.try_lock(Path::new("file"), LockMode::Exclusive).unwrap();
    let error = fs
        .try_lock(Path::new("file"), LockMode::Shared)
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
        drop(fs.try_lock(Path::new("long"), LockMode::Exclusive).unwrap());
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

#[test]
fn replay_directory_checks_every_trace_and_refuses_an_empty_directory() {
    let Some(tlc) = Tlc::for_test() else { return };
    let dir = artifact_dir().unwrap();
    assert!(
        tlc.replay_directory(&dir)
            .unwrap_err()
            .contains("no NDJSON")
    );
    std::fs::copy(fixture("accepted"), dir.join("one.ndjson")).unwrap();
    std::fs::copy(fixture("accepted"), dir.join("two.ndjson")).unwrap();
    assert_eq!(tlc.replay_directory(&dir).unwrap(), 2);
    std::fs::copy(fixture("control"), dir.join("three.ndjson")).unwrap();
    let error = tlc.replay_directory(&dir).unwrap_err();
    assert!(error.contains("three.ndjson"));
    std::fs::remove_dir_all(dir).unwrap();
}

#[cfg(windows)]
#[test]
fn windows_native_lock_trace_validates_grant_expiry_and_cancel() {
    use std::time::{Duration, Instant};

    let Some(tlc) = Tlc::for_test() else { return };
    let dir = artifact_dir().unwrap();
    let fs = OsFs::new();
    let path = dir.join("native.lock");
    let trace = fs.trace_locks(&path).unwrap();
    let holder = fs.try_lock(&path, LockMode::Exclusive).unwrap();
    assert_eq!(
        fs.lock_until(
            &path,
            LockMode::Exclusive,
            Instant::now() + Duration::from_millis(50)
        )
        .unwrap_err()
        .kind(),
        VfsErrorKind::TimedOut
    );
    drop(holder);
    drop(
        fs.lock_until(
            &path,
            LockMode::Exclusive,
            Instant::now() - Duration::from_secs(1),
        )
        .unwrap(),
    );
    let events = trace.events();
    assert!(events.iter().any(|e| matches!(
        e.action,
        LockAction::Cancel {
            outcome: acadia::model_trace::Cancellation::Submitted
        }
    )));
    assert!(events.iter().any(|e| e.action == LockAction::Expire));
    assert!(
        events
            .iter()
            .filter(|e| e.action == LockAction::Grant)
            .count()
            == 2
    );
    let path = dir.join("native.ndjson");
    trace.write_to(&path).unwrap();
    assert_eq!(tlc.validate(&path).unwrap().verdict, Verdict::Accepted);
    std::fs::remove_dir_all(dir).unwrap();
}

#[cfg(target_os = "linux")]
#[test]
fn linux_os_lock_trace() {
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::time::{Duration, Instant};

    static NEXT: AtomicU64 = AtomicU64::new(0);
    let dir = std::env::temp_dir().join(format!(
        "acadia-os-trace-{}-{}",
        std::process::id(),
        NEXT.fetch_add(1, Ordering::AcqRel)
    ));
    std::fs::create_dir_all(&dir).unwrap();
    let fs = OsFs::new();
    let record = directory("ACADIA_TLC_RECORD_DIR");
    let validate = |name: &str, trace: &acadia::model_trace::LockTrace| {
        if let Some(record) = &record {
            std::fs::create_dir_all(record).unwrap();
            trace
                .write_to(&record.join(format!("os-{name}.ndjson")))
                .unwrap();
        } else {
            let path = dir.join(format!("{name}.ndjson"));
            trace.write_to(&path).unwrap();
            assert_trace(&path);
        }
    };

    let path = dir.join("immediate");
    let trace = fs.trace_locks(&path).unwrap();
    let held = fs.try_lock(&path, LockMode::Exclusive).unwrap();
    assert_eq!(
        fs.try_lock(&path, LockMode::Shared).unwrap_err().kind(),
        VfsErrorKind::Locked
    );
    drop(held);
    validate("immediate", &trace);

    let path = dir.join("bounded");
    let trace = fs.trace_locks(&path).unwrap();
    let held = fs.try_lock(&path, LockMode::Exclusive).unwrap();
    std::thread::scope(|scope| {
        let (done, received) = std::sync::mpsc::channel();
        let fs = &fs;
        let path = &path;
        scope.spawn(move || {
            done.send(
                fs.lock_until(
                    path,
                    LockMode::Exclusive,
                    Instant::now() + Duration::from_secs(5),
                )
                .unwrap(),
            )
            .unwrap()
        });
        let deadline = Instant::now() + Duration::from_secs(5);
        while trace.events().len() < 3 {
            assert!(
                Instant::now() < deadline,
                "bounded request reached the queue"
            );
            test_timers::thread::sleep(Duration::from_millis(1));
        }
        drop(held);
        let held = test_timers::mpsc::recv_timeout(&received, Duration::from_secs(5)).unwrap();
        drop(held);
    });
    validate("bounded", &trace);

    let path = dir.join("stray");
    let trace = fs.trace_locks(&path).unwrap();
    let held = fs.try_lock(&path, LockMode::Exclusive).unwrap();
    assert_eq!(
        fs.lock_until(
            &path,
            LockMode::Exclusive,
            Instant::now() + Duration::from_millis(100)
        )
        .unwrap_err()
        .kind(),
        VfsErrorKind::TimedOut
    );
    drop(held);
    let deadline = Instant::now() + Duration::from_secs(5);
    while !trace
        .events()
        .iter()
        .any(|event| event.action == LockAction::ReleaseStray)
    {
        assert!(
            Instant::now() < deadline,
            "worker released the unclaimed grant"
        );
        test_timers::thread::sleep(Duration::from_millis(1));
    }
    validate("stray", &trace);
    std::fs::remove_dir_all(dir).unwrap();
}

#[cfg(target_os = "linux")]
#[test]
fn linux_waiter_queue_trace() {
    use acadia::model_trace::QueueAction;
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::time::{Duration, Instant};

    static NEXT: AtomicU64 = AtomicU64::new(0);
    let dir = std::env::temp_dir().join(format!(
        "acadia-queue-trace-{}-{}",
        std::process::id(),
        NEXT.fetch_add(1, Ordering::AcqRel)
    ));
    std::fs::create_dir_all(&dir).unwrap();
    let fs = OsFs::new();
    let record = directory("ACADIA_TLC_RECORD_DIR");
    let validate = |name: &str, trace: &acadia::model_trace::WaiterQueueTrace| {
        if let Some(record) = &record {
            std::fs::create_dir_all(record).unwrap();
            trace
                .write_to(&record.join(format!("queue-{name}.ndjson")))
                .unwrap();
        } else {
            let path = dir.join(format!("{name}.ndjson"));
            trace.write_to(&path).unwrap();
            if let Some(tlc) = Tlc::for_test() {
                assert_eq!(
                    tlc.validate_queue(&path).unwrap().verdict,
                    Verdict::Accepted
                );
            }
        }
    };
    let path = dir.join("claim");
    let trace = fs.trace_waiter_queue(&path, LockMode::Exclusive).unwrap();
    let holder = fs.try_lock(&path, LockMode::Exclusive).unwrap();
    std::thread::scope(|scope| {
        let (done, received) = std::sync::mpsc::channel();
        let fs = &fs;
        let path = &path;
        scope.spawn(move || {
            done.send(
                fs.lock_until(
                    path,
                    LockMode::Exclusive,
                    Instant::now() + Duration::from_secs(5),
                )
                .unwrap(),
            )
            .unwrap()
        });
        let deadline = Instant::now() + Duration::from_secs(5);
        while trace.events().len() < 2 {
            assert!(Instant::now() < deadline, "queue started");
            test_timers::thread::sleep(Duration::from_millis(1));
        }
        drop(holder);
        let held = test_timers::mpsc::recv_timeout(&received, Duration::from_secs(5)).unwrap();
        drop(held);
    });
    assert_eq!(
        trace.events().iter().map(|e| e.action).collect::<Vec<_>>(),
        vec![
            QueueAction::RequestLocal,
            QueueAction::StartWorker,
            QueueAction::KernelGrant,
            QueueAction::Claim,
            QueueAction::Release
        ]
    );
    validate("claim", &trace);

    let path = dir.join("stray");
    let trace = fs.trace_waiter_queue(&path, LockMode::Exclusive).unwrap();
    let holder = fs.try_lock(&path, LockMode::Exclusive).unwrap();
    assert_eq!(
        fs.lock_until(
            &path,
            LockMode::Exclusive,
            Instant::now() + Duration::from_millis(100)
        )
        .unwrap_err()
        .kind(),
        VfsErrorKind::TimedOut
    );
    drop(holder);
    let deadline = Instant::now() + Duration::from_secs(5);
    while !trace
        .events()
        .iter()
        .any(|e| e.action == QueueAction::ReleaseUnclaimed)
    {
        assert!(
            Instant::now() < deadline,
            "worker released the unclaimed grant"
        );
        test_timers::thread::sleep(Duration::from_millis(1));
    }
    assert_eq!(
        trace.events().iter().map(|e| e.action).collect::<Vec<_>>(),
        vec![
            QueueAction::RequestLocal,
            QueueAction::StartWorker,
            QueueAction::DeadlineArrives,
            QueueAction::Expire,
            QueueAction::KernelGrant,
            QueueAction::ReleaseUnclaimed
        ]
    );
    validate("stray", &trace);

    let path = dir.join("two");
    let trace = fs.trace_waiter_queue(&path, LockMode::Exclusive).unwrap();
    let holder = fs.try_lock(&path, LockMode::Exclusive).unwrap();
    std::thread::scope(|scope| {
        let (done, received) = std::sync::mpsc::channel();
        for delay in [5, 6] {
            let done = done.clone();
            let fs = &fs;
            let path = &path;
            scope.spawn(move || {
                done.send(
                    fs.lock_until(
                        path,
                        LockMode::Exclusive,
                        Instant::now() + Duration::from_secs(delay),
                    )
                    .unwrap(),
                )
                .unwrap()
            });
        }
        let deadline = Instant::now() + Duration::from_secs(5);
        while trace
            .events()
            .iter()
            .filter(|e| e.action == QueueAction::RequestLocal)
            .count()
            < 2
        {
            assert!(Instant::now() < deadline, "both callers joined");
            test_timers::thread::sleep(Duration::from_millis(1));
        }
        drop(holder);
        for _ in 0..2 {
            drop(test_timers::mpsc::recv_timeout(&received, Duration::from_secs(5)).unwrap());
        }
    });
    assert_eq!(
        trace
            .events()
            .iter()
            .filter(|e| e.action == QueueAction::StartWorker)
            .count(),
        2
    );
    assert_eq!(
        trace
            .events()
            .iter()
            .filter(|e| e.action == QueueAction::Claim)
            .count(),
        2
    );
    validate("two", &trace);
    std::fs::remove_dir_all(dir).unwrap();
}
