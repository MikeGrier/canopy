// Copyright (c) Michael Grier.

use std::path::Path;

use super::{RecordLog, RecordLogError, format};
use crate::{Fault, FaultOp, FaultPolicy, FaultyFs, MemFs, Vfs, VfsErrorKind, When};

fn bytes(values: &[&str]) -> Vec<Vec<u8>> {
    values
        .iter()
        .map(|value| value.as_bytes().to_vec())
        .collect()
}

#[cfg(feature = "model-trace")]
#[test]
fn an_external_torn_tail_is_not_recorded_again_after_a_crash() {
    use crate::model_trace::RecordLogAction;

    let fs = MemFs::new();
    let path = Path::new("log");
    let log = RecordLog::open(&fs, path).unwrap();
    log.append(b"A").unwrap();
    fs.append(path, b"00000000 A\n").unwrap();
    assert_eq!(log.records().unwrap(), bytes(&["A"]));
    let trace = log.trace();
    let fs = fs
        .simulate_restart_with(&crate::CrashPolicy::keep())
        .unwrap();
    trace.crash();
    let reopened = RecordLog::open_with_trace(&fs, path, trace.clone()).unwrap();
    assert_eq!(reopened.records().unwrap(), bytes(&["A"]));
    assert_eq!(
        trace
            .events()
            .iter()
            .filter(|event| matches!(event.action, RecordLogAction::TornTail { .. }))
            .count(),
        1
    );
}

#[test]
fn crc32c_known_vectors_and_exact_framing() {
    for (payload, expected) in [
        ("", "00000000"),
        ("A", "e16dcdee"),
        ("B", "f23d3e1a"),
        ("123456789", "e3069283"),
    ] {
        assert_eq!(format::checksum(payload.as_bytes()), expected.as_bytes());
    }
    assert_eq!(format::frame(b"A"), b"e16dcdee A\n");
    assert_eq!(format::frame(b""), b"00000000 \n");
}

#[test]
fn missing_open_creates_and_durably_names_the_file() {
    let fs = MemFs::new();
    let path = Path::new("log");
    let log = RecordLog::open(&fs, path).unwrap();
    assert_eq!(log.path(), path);
    assert!(log.records().unwrap().is_empty());
    assert_eq!(fs.read(path).unwrap(), b"");
    let fs = fs.simulate_restart();
    assert_eq!(fs.read(path).unwrap(), b"");
}

#[test]
fn nested_name_syncs_file_then_parent() {
    let fs = MemFs::new();
    fs.create_dir(Path::new("/dir")).unwrap();
    fs.fsync(Path::new("/dir")).unwrap();
    let log = RecordLog::open(&fs, "/dir/log").unwrap();
    log.append(b"first").unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(
        fs.read(Path::new("/dir/log")).unwrap(),
        format::frame(b"first")
    );
}

#[test]
fn appends_are_individual_records_in_order_and_durable() {
    let fs = MemFs::new();
    let log = RecordLog::open(&fs, "log").unwrap();
    for payload in ["first", "", "with space", "line\rreturn", "雪"] {
        log.append(payload.as_bytes()).unwrap();
    }
    assert_eq!(
        log.records().unwrap(),
        bytes(&["first", "", "with space", "line\rreturn", "雪"])
    );
    let fs = fs.simulate_restart();
    let log = RecordLog::open(&fs, "log").unwrap();
    assert_eq!(log.records().unwrap().len(), 5);
}

#[test]
fn invalid_utf8_and_newlines_are_refused_without_mutation() {
    let fs = MemFs::new();
    let log = RecordLog::open(&fs, "log").unwrap();
    for payload in [&b"\xff"[..], &b"\xc3"[..], &b"a\nb"[..], &b"\n"[..]] {
        assert!(matches!(
            log.append(payload),
            Err(RecordLogError::InvalidPayload(_))
        ));
    }
    assert!(log.records().unwrap().is_empty());
    assert_eq!(fs.read(Path::new("log")).unwrap(), b"");
}

#[test]
fn open_cuts_every_partial_final_line_durably() {
    for tail in [
        &b"e"[..],
        &b"e16d"[..],
        &b"e16dcdee "[..],
        &b"e16dcdee A"[..],
    ] {
        let fs = MemFs::new();
        let path = Path::new("log");
        let mut raw = format::frame(b"first");
        raw.extend_from_slice(tail);
        fs.write(path, &raw).unwrap();
        fs.fsync(path).unwrap();
        let log = RecordLog::open(&fs, path).unwrap();
        assert_eq!(log.records().unwrap(), bytes(&["first"]));
        assert_eq!(fs.read(path).unwrap(), format::frame(b"first"));
        let fs = fs.simulate_restart();
        assert_eq!(fs.read(path).unwrap(), format::frame(b"first"));
    }
}

#[test]
fn final_bad_checksum_invalid_utf8_and_zeros_are_torn() {
    for tail in [
        &b"00000000 A\n"[..],
        &b"e16dcdee B\n"[..],
        &b"00000000 \xff\n"[..],
        &b"0000000000000000"[..],
    ] {
        let fs = MemFs::new();
        let path = Path::new("log");
        let mut raw = format::frame(b"first");
        raw.extend_from_slice(tail);
        fs.write(path, &raw).unwrap();
        let log = RecordLog::open(&fs, path).unwrap();
        assert_eq!(log.records().unwrap(), bytes(&["first"]));
        assert_eq!(fs.read(path).unwrap(), format::frame(b"first"));
    }
}

#[test]
fn a_failing_line_with_a_complete_line_after_it_is_corruption() {
    let fs = MemFs::new();
    let path = Path::new("log");
    let mut raw = format::frame(b"first");
    let offset = raw.len() as u64;
    raw.extend_from_slice(b"00000000 A\n");
    raw.extend_from_slice(&format::frame(b"last"));
    fs.write(path, &raw).unwrap();
    assert!(matches!(
        RecordLog::open(&fs, path),
        Err(RecordLogError::Corrupt { offset: found }) if found == offset
    ));
    assert_eq!(fs.read(path).unwrap(), raw);
}

#[test]
fn a_pre_checksum_first_line_is_recognized_without_mutation() {
    for raw in [&b"{\"old\":true}\n"[..], &b"legacy"[..], &b"\n"[..]] {
        let fs = MemFs::new();
        let path = Path::new("log");
        fs.write(path, raw).unwrap();
        assert!(matches!(
            RecordLog::open(&fs, path),
            Err(RecordLogError::LegacyFormat)
        ));
        assert_eq!(fs.read(path).unwrap(), raw);
    }
}

#[test]
fn records_excludes_a_torn_tail_without_cutting_it() {
    let fs = MemFs::new();
    let path = Path::new("log");
    let log = RecordLog::open(&fs, path).unwrap();
    log.append(b"first").unwrap();
    fs.append(path, b"e16d").unwrap();
    assert_eq!(log.records().unwrap(), bytes(&["first"]));
    assert_eq!(
        fs.read(path).unwrap().len(),
        format::frame(b"first").len() + 4
    );
    log.append(b"second").unwrap();
    assert_eq!(log.records().unwrap(), bytes(&["first", "second"]));
}

#[test]
fn failed_short_append_is_repaired_before_the_next_append() {
    let mem = MemFs::new();
    let path = Path::new("log");
    let policy = FaultPolicy::new().inject(
        FaultOp::Append,
        path,
        Fault::short_write(4),
        When::OnCall(2),
    );
    let fs = FaultyFs::new(mem, policy);
    let log = RecordLog::open(&fs, path).unwrap();
    assert!(
        matches!(log.append(b"first"), Err(RecordLogError::Vfs(error)) if error.kind() == VfsErrorKind::WriteZero)
    );
    assert!(log.records().unwrap().is_empty());
    log.append(b"second").unwrap();
    assert_eq!(log.records().unwrap(), bytes(&["second"]));
}

#[test]
fn failed_sync_is_reported_and_a_later_sync_makes_the_record_durable() {
    let mem = MemFs::new();
    let path = Path::new("log");
    let policy =
        FaultPolicy::new().inject(FaultOp::Fsync, path, Fault::io_error(), When::OnCall(2));
    let fs = FaultyFs::new(mem, policy);
    let log = RecordLog::open(&fs, path).unwrap();
    assert!(
        matches!(log.append(b"first"), Err(RecordLogError::Vfs(error)) if error.kind() == VfsErrorKind::Other)
    );
    log.append(b"second").unwrap();
    assert_eq!(log.records().unwrap(), bytes(&["first", "second"]));
}

#[test]
fn clear_is_durable_and_reusable() {
    let fs = MemFs::new();
    let path = Path::new("log");
    let log = RecordLog::open(&fs, path).unwrap();
    log.append(b"first").unwrap();
    log.clear().unwrap();
    assert!(log.records().unwrap().is_empty());
    let fs = fs.simulate_restart();
    let log = RecordLog::open(&fs, path).unwrap();
    assert!(log.records().unwrap().is_empty());
    log.append(b"second").unwrap();
    assert_eq!(log.records().unwrap(), bytes(&["second"]));
}

#[test]
fn clear_and_open_failures_are_surfaced() {
    let mem = MemFs::new();
    let path = Path::new("log");
    let policy = FaultPolicy::new()
        .inject(FaultOp::Truncate, path, Fault::io_error(), When::Once)
        .inject(FaultOp::Fsync, path, Fault::io_error(), When::OnCall(2));
    let fs = FaultyFs::new(mem, policy);
    let log = RecordLog::open(&fs, path).unwrap();
    assert!(matches!(log.clear(), Err(RecordLogError::Vfs(_))));
    assert!(matches!(log.clear(), Err(RecordLogError::Vfs(_))));
}

#[cfg(feature = "model-trace")]
#[test]
fn trace_records_open_append_records_clear_and_recovery() {
    use crate::model_trace::RecordLogAction;

    let fs = MemFs::new();
    let path = Path::new("log");
    let log = RecordLog::open(&fs, path).unwrap();
    let trace = log.trace();
    log.append(b"A").unwrap();
    log.records().unwrap();
    log.clear().unwrap();
    let fs = fs.simulate_restart();
    trace.crash();
    let log = RecordLog::open_with_trace(&fs, path, trace.clone()).unwrap();
    assert!(log.records().unwrap().is_empty());
    let actions: Vec<_> = trace
        .events()
        .into_iter()
        .map(|event| event.action)
        .collect();
    assert!(matches!(
        actions[0],
        RecordLogAction::Open { created: true, .. }
    ));
    assert!(matches!(
        actions[1],
        RecordLogAction::SyncCreate { ok: true }
    ));
    assert!(matches!(
        actions[2],
        RecordLogAction::Append { ok: true, .. }
    ));
    assert!(matches!(
        actions[3],
        RecordLogAction::SyncAppend { ok: true }
    ));
    assert!(matches!(actions[4], RecordLogAction::Records { .. }));
    assert!(matches!(actions[5], RecordLogAction::Clear { ok: true }));
    assert!(matches!(
        actions[6],
        RecordLogAction::SyncClear { ok: true }
    ));
    assert!(matches!(actions[7], RecordLogAction::Crash));
    assert!(matches!(
        actions[8],
        RecordLogAction::Open { created: false, .. }
    ));
}

#[test]
fn attached_logs_share_name_durability_without_an_eager_creation() {
    use std::sync::Arc;
    use std::sync::atomic::{AtomicBool, Ordering};

    let fs = MemFs::new();
    fs.create_dir(Path::new("dir")).unwrap();
    let path = Path::new("dir/log");
    let flag = Arc::new(AtomicBool::new(false));
    let log = RecordLog::attach_shared(&fs, path, Arc::clone(&flag));
    assert!(!fs.exists(path).unwrap());
    assert!(log.records().unwrap().is_empty());
    log.append(b"A").unwrap();
    assert!(flag.load(Ordering::Acquire));
    let reopened = RecordLog::open_shared(&fs, path, Arc::clone(&flag)).unwrap();
    assert_eq!(reopened.records().unwrap(), bytes(&["A"]));
}

#[test]
fn legacy_probe_is_read_only_and_distinguishes_torn_checksums() {
    let fs = MemFs::new();
    let path = Path::new("log");
    assert!(!RecordLog::is_legacy(&fs, path).unwrap());
    fs.write(path, b"legacy\n").unwrap();
    assert!(RecordLog::is_legacy(&fs, path).unwrap());
    assert_eq!(fs.read(path).unwrap(), b"legacy\n");
    fs.write(path, b"e16d").unwrap();
    assert!(!RecordLog::is_legacy(&fs, path).unwrap());
}
