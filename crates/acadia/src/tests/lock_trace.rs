// Copyright (c) Michael Grier.

use std::path::Path;
use std::sync::mpsc;
use std::time::{Duration, Instant};

use crate::model_trace::{LockAction, LockEvent, LockTrace};
use crate::{LockMode, LockSpan, MemFs, Vfs, VfsErrorKind};

const EXCLUSIVE: LockMode = LockMode::Exclusive;
const SHARED: LockMode = LockMode::Shared;
const FILE: LockSpan = LockSpan::File;

fn range(offset: u64, len: u64) -> LockSpan {
    LockSpan::Range { offset, len }
}

fn actions(trace: &LockTrace) -> Vec<(u64, LockAction)> {
    trace
        .events()
        .into_iter()
        .map(|event| (event.proc, event.action))
        .collect()
}

fn event(trace: &LockTrace, index: usize) -> LockEvent {
    trace.events().remove(index)
}

fn receive<T>(receiver: &mpsc::Receiver<T>) -> T {
    test_timers::mpsc::recv_timeout(receiver, Duration::from_secs(5)).unwrap()
}

#[test]
fn immediate_locks_have_distinct_acquisitions_even_on_one_process() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    assert_eq!(trace.source(), fs.same_process().trace_locks().source());
    assert_eq!(trace.source(), fs.another_process().trace_locks().source());
    let path = Path::new("file");
    let first = fs.try_lock(path, SHARED, FILE).unwrap();
    let second = fs.try_lock(path, SHARED, FILE).unwrap();
    drop(first);
    drop(second);
    assert_eq!(
        actions(&trace),
        vec![
            (1, LockAction::Request { mode: SHARED }),
            (1, LockAction::Grant),
            (2, LockAction::Request { mode: SHARED }),
            (2, LockAction::Grant),
            (1, LockAction::Release),
            (2, LockAction::Release),
        ]
    );
    assert!(
        trace
            .events()
            .iter()
            .all(|e| e.source == trace.source() && !e.bounded)
    );
    assert_eq!(
        trace.events().iter().map(|e| e.seq).collect::<Vec<_>>(),
        vec![1, 2, 3, 4, 5, 6]
    );
}

#[test]
fn never_waiting_refusal_has_no_request_and_does_not_release_another_guard() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    let path = Path::new("file");
    let holder = fs.lock(path, EXCLUSIVE, FILE).unwrap();
    let error = fs.try_lock(path, SHARED, FILE).unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::Locked);
    drop(holder);
    assert_eq!(
        actions(&trace),
        vec![
            (1, LockAction::Request { mode: EXCLUSIVE }),
            (1, LockAction::Grant),
            (2, LockAction::Refuse { mode: SHARED }),
            (1, LockAction::Release),
        ]
    );
}

#[test]
fn bounded_available_lock_is_granted_even_after_its_deadline() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    let held = fs
        .lock_until(
            Path::new("file"),
            SHARED,
            FILE,
            Instant::now() - Duration::from_secs(1),
        )
        .unwrap();
    drop(held);
    assert_eq!(
        actions(&trace),
        vec![
            (1, LockAction::Request { mode: SHARED }),
            (1, LockAction::Grant),
            (1, LockAction::Release),
        ]
    );
    assert!(trace.events().iter().all(|e| e.bounded));
}

#[test]
fn bounded_expiry_is_recorded_once_for_past_and_future_deadlines() {
    for deadline in [
        Instant::now() - Duration::from_secs(1),
        Instant::now() + Duration::from_millis(5),
    ] {
        let fs = MemFs::new();
        let trace = fs.trace_locks();
        let path = Path::new("file");
        let held = fs.try_lock(path, EXCLUSIVE, FILE).unwrap();
        assert_eq!(
            fs.lock_until(path, SHARED, FILE, deadline)
                .unwrap_err()
                .kind(),
            VfsErrorKind::TimedOut
        );
        assert_eq!(
            actions(&trace),
            vec![
                (1, LockAction::Request { mode: EXCLUSIVE }),
                (1, LockAction::Grant),
                (2, LockAction::Request { mode: SHARED }),
                (2, LockAction::Expire),
            ]
        );
        assert!(!event(&trace, 0).bounded);
        assert!(event(&trace, 2).bounded);
        drop(held);
        assert_eq!(event(&trace, 4).action, LockAction::Release);
    }
}

#[test]
fn wakeups_record_one_request_and_a_grant_only_when_let_in() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    let path = Path::new("file");
    let held = fs.try_lock(path, EXCLUSIVE, FILE).unwrap();
    let waiter = fs.another_process();
    let (ready, waiting) = mpsc::channel();
    waiter.before_lock_wait(move || ready.send(()).unwrap());
    std::thread::scope(|scope| {
        let (done, granted) = mpsc::channel();
        scope.spawn(move || done.send(waiter.lock(path, SHARED, FILE).unwrap()).unwrap());
        receive(&waiting);
        assert_eq!(trace.events().len(), 3);
        drop(held);
        let held = receive(&granted);
        drop(held);
    });
    assert_eq!(
        actions(&trace),
        vec![
            (1, LockAction::Request { mode: EXCLUSIVE }),
            (1, LockAction::Grant),
            (2, LockAction::Request { mode: SHARED }),
            (1, LockAction::Release),
            (2, LockAction::Grant),
            (2, LockAction::Release),
        ]
    );
}

#[test]
fn process_end_records_held_and_waiting_acquisitions_before_their_guard_or_wakeup() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    let path = Path::new("file");
    let holder = fs.try_lock(path, EXCLUSIVE, FILE).unwrap();
    let waiter = fs.another_process();
    let (ready, waiting) = mpsc::channel();
    waiter.before_lock_wait(move || ready.send(()).unwrap());
    std::thread::scope(|scope| {
        let (done, ended) = mpsc::channel();
        let waiter_ref = &waiter;
        scope.spawn(move || {
            done.send(waiter_ref.lock(path, SHARED, FILE).unwrap_err())
                .unwrap()
        });
        receive(&waiting);
        waiter.abandon();
        assert_eq!(event(&trace, 3).action, LockAction::Die);
        assert_eq!(receive(&ended).kind(), VfsErrorKind::ProcessEnded);
    });
    fs.abandon();
    drop(holder);
    assert_eq!(
        actions(&trace),
        vec![
            (1, LockAction::Request { mode: EXCLUSIVE }),
            (1, LockAction::Grant),
            (2, LockAction::Request { mode: SHARED }),
            (2, LockAction::Die),
            (1, LockAction::Die),
        ]
    );
}

#[test]
fn crash_records_all_live_acquisitions_and_keeps_the_sink_for_the_fresh_view() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    let path = Path::new("file");
    let a = fs.try_lock(path, SHARED, FILE).unwrap();
    let b = fs.another_process().try_lock(path, SHARED, FILE).unwrap();
    let next = fs.simulate_restart();
    assert_eq!(trace.source(), next.trace_locks().source());
    drop((a, b));
    let held = next.try_lock(path, EXCLUSIVE, FILE).unwrap();
    drop(held);
    assert_eq!(
        actions(&trace),
        vec![
            (1, LockAction::Request { mode: SHARED }),
            (1, LockAction::Grant),
            (2, LockAction::Request { mode: SHARED }),
            (2, LockAction::Grant),
            (1, LockAction::Die),
            (2, LockAction::Die),
            (3, LockAction::Request { mode: EXCLUSIVE }),
            (3, LockAction::Grant),
            (3, LockAction::Release),
        ]
    );
}

#[test]
fn attaching_to_active_locks_replays_their_prefix_once() {
    let fs = MemFs::new();
    let path = Path::new("file");
    let held = fs.try_lock(path, EXCLUSIVE, FILE).unwrap();
    let waiter = fs.another_process();
    let (ready, waiting) = mpsc::channel();
    waiter.before_lock_wait(move || ready.send(()).unwrap());
    std::thread::scope(|scope| {
        let (done, granted) = mpsc::channel();
        let waiter_ref = &waiter;
        scope.spawn(move || {
            done.send(waiter_ref.lock(path, SHARED, FILE).unwrap())
                .unwrap()
        });
        receive(&waiting);
        let trace = fs.trace_locks();
        assert_eq!(
            actions(&trace),
            vec![
                (1, LockAction::Request { mode: EXCLUSIVE }),
                (1, LockAction::Grant),
                (2, LockAction::Request { mode: SHARED }),
            ]
        );
        assert_eq!(trace.events().len(), waiter.trace_locks().events().len());
        drop(held);
        let held = receive(&granted);
        drop(held);
        assert_eq!(trace.events().len(), 6);
    });
}

#[test]
fn file_identity_and_spans_are_preserved_across_rename() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    let old = Path::new("old");
    let new = Path::new("new");
    let span = range(10, 20);
    let held = fs.lock(old, EXCLUSIVE, span).unwrap();
    fs.rename(old, new).unwrap();
    let beside = fs.lock(new, EXCLUSIVE, range(30, 1)).unwrap();
    drop((held, beside));
    let events = trace.events();
    assert_eq!(event(&trace, 0).span, span);
    assert_eq!(event(&trace, 2).span, range(30, 1));
    assert!(events.iter().all(|e| e.file == events[0].file));
    assert_ne!(event(&trace, 0).proc, event(&trace, 2).proc);
}

#[test]
fn invalid_requests_are_not_model_actions() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    assert_eq!(
        fs.try_lock(Path::new(""), EXCLUSIVE, FILE)
            .unwrap_err()
            .kind(),
        VfsErrorKind::InvalidInput
    );
    assert_eq!(
        fs.lock(Path::new("file"), EXCLUSIVE, range(0, 0))
            .unwrap_err()
            .kind(),
        VfsErrorKind::InvalidInput
    );
    assert_eq!(
        fs.lock_existing(Path::new("missing"), SHARED, FILE)
            .unwrap_err()
            .kind(),
        VfsErrorKind::NotFound
    );
    assert!(trace.events().is_empty());
}

#[test]
fn snapshots_are_independent_and_writing_ndjson_does_not_hold_the_sink() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    let held = fs.try_lock(Path::new("file"), SHARED, FILE).unwrap();
    let snapshot = trace.events();
    let mut bytes = Vec::new();
    trace.write(&mut bytes).unwrap();
    let json = String::from_utf8(bytes).unwrap();
    assert_eq!(json.lines().count(), 2);
    let decoded: Vec<LockEvent> = json
        .lines()
        .map(|line| serde_json::from_str(line).unwrap())
        .collect();
    assert_eq!(decoded, snapshot);
    assert_eq!(
        serde_json::from_str::<serde_json::Value>(json.lines().next().unwrap()).unwrap()["event"],
        "Request"
    );
    let file = std::env::temp_dir().join(format!(
        "acadia-lock-trace-{}-{}",
        std::process::id(),
        trace.source()
    ));
    trace.write_to(&file).unwrap();
    assert_eq!(std::fs::read_to_string(&file).unwrap(), json);
    std::fs::remove_file(file).unwrap();
    drop(held);
    assert_eq!(snapshot.len(), 2);
    assert_eq!(trace.events().len(), 3);
}

#[test]
fn fork_has_an_independent_source_and_empty_trace() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    drop(fs.try_lock(Path::new("file"), SHARED, FILE).unwrap());
    let fork = fs.fork();
    let other = fork.trace_locks();
    assert_ne!(trace.source(), other.source());
    assert!(other.events().is_empty());
    drop(fork.try_lock(Path::new("file"), SHARED, FILE).unwrap());
    assert_eq!(trace.events().len(), 3);
    assert_eq!(other.events().len(), 3);
    assert_eq!(event(&other, 0).proc, event(&trace, 0).proc);
}

#[test]
fn exclusive_and_existing_locks_are_recorded_through_the_same_table() {
    let fs = MemFs::new();
    let trace = fs.trace_locks();
    let path = Path::new("file");
    let held = fs.lock_exclusive(path).unwrap();
    drop(held);
    let held = fs.lock_existing(path, SHARED, FILE).unwrap();
    drop(held);
    assert_eq!(
        actions(&trace),
        vec![
            (1, LockAction::Request { mode: EXCLUSIVE }),
            (1, LockAction::Grant),
            (1, LockAction::Release),
            (2, LockAction::Request { mode: SHARED }),
            (2, LockAction::Grant),
            (2, LockAction::Release),
        ]
    );
}

#[test]
fn writing_a_snapshot_releases_the_recorder_lock_and_reports_writer_errors() {
    struct Reentrant<'a> {
        fs: &'a MemFs,
        entered: bool,
    }

    impl std::io::Write for Reentrant<'_> {
        fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
            if !self.entered {
                self.entered = true;
                drop(
                    self.fs
                        .try_lock(Path::new("other"), EXCLUSIVE, FILE)
                        .unwrap(),
                );
            }
            Ok(bytes.len())
        }

        fn flush(&mut self) -> std::io::Result<()> {
            Ok(())
        }
    }

    struct Refused;

    impl std::io::Write for Refused {
        fn write(&mut self, _: &[u8]) -> std::io::Result<usize> {
            Err(std::io::ErrorKind::BrokenPipe.into())
        }

        fn flush(&mut self) -> std::io::Result<()> {
            Ok(())
        }
    }

    let fs = MemFs::new();
    let trace = fs.trace_locks();
    drop(fs.try_lock(Path::new("first"), SHARED, FILE).unwrap());
    assert_eq!(
        trace.write(Refused).unwrap_err().kind(),
        std::io::ErrorKind::BrokenPipe
    );
    let mut writer = Reentrant {
        fs: &fs,
        entered: false,
    };
    trace.write(&mut writer).unwrap();
    assert!(writer.entered);
    assert_eq!(trace.events().len(), 6);
}
