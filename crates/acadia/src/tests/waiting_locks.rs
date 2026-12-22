// Copyright (c) Michael Grier.

//! `lock`: the waiting form of `try_lock`, over both backends; a release, and a simulated
//! process's death, wake a waiter. A real process's death waking one is the cross-process
//! suite's.

use std::sync::mpsc;
use std::time::{Duration, Instant};

use super::*;
use crate::{LockMode, LockSpan, VfsLock};

const SHARED: LockMode = LockMode::Shared;
const EXCLUSIVE: LockMode = LockMode::Exclusive;

/// Long enough that a waiter which is going to be let in is let in well before it.
const GRANTED: Duration = Duration::from_secs(10);

/// Short enough to keep the suite fast, long enough that a waiter that was not blocked would
/// have reported in.
const STILL_WAITING: Duration = Duration::from_millis(100);

fn range(offset: u64, len: u64) -> LockSpan {
    LockSpan::Range { offset, len }
}

/// Starts a waiter for `mode` on `span` of `path` on its own thread, which reports on the
/// returned channel once it is granted.
fn waiter<'scope>(
    scope: &'scope std::thread::Scope<'scope, '_>,
    fs: &'scope dyn Vfs,
    path: &'scope Path,
    mode: LockMode,
    span: LockSpan,
) -> mpsc::Receiver<Box<dyn VfsLock>> {
    let (granted, receive) = mpsc::channel();
    scope.spawn(move || {
        let held = fs.lock(path, mode, span).expect("the lock is granted");
        let _ = granted.send(held);
    });
    receive
}

fn assert_still_waiting(waiting: &mpsc::Receiver<Box<dyn VfsLock>>) {
    assert!(
        test_timers::mpsc::recv_timeout(waiting, STILL_WAITING).is_err(),
        "the waiter was granted a lock another holder has"
    );
}

fn granted(waiting: &mpsc::Receiver<Box<dyn VfsLock>>) -> Box<dyn VfsLock> {
    test_timers::mpsc::recv_timeout(waiting, GRANTED).expect("the waiter was let in")
}

fn bounded_waiter<'scope>(
    scope: &'scope std::thread::Scope<'scope, '_>,
    fs: &'scope dyn Vfs,
    path: &'scope Path,
    mode: LockMode,
    span: LockSpan,
    deadline: Instant,
) -> mpsc::Receiver<VfsResult<Box<dyn VfsLock>>> {
    let (done, receive) = mpsc::channel();
    scope.spawn(move || {
        let _ = done.send(fs.lock_until(path, mode, span, deadline));
    });
    receive
}

#[cfg(windows)]
#[test]
fn windows_bounded_wait_observes_modes_and_disjoint_spans() {
    on_os("bounded-windows-spans", &|fs, root| {
        let path = root.join("spans.lock");
        let first = fs.try_lock(&path, SHARED, range(0, 8)).expect("first");
        let second = fs
            .lock_until(
                &path,
                SHARED,
                range(4, 8),
                Instant::now() + Duration::from_millis(50),
            )
            .expect("shared overlap");
        let beside = fs
            .lock_until(
                &path,
                EXCLUSIVE,
                range(12, 8),
                Instant::now() - Duration::from_secs(1),
            )
            .expect("disjoint span");
        assert_kind(
            fs.lock_until(
                &path,
                EXCLUSIVE,
                range(2, 2),
                Instant::now() + Duration::from_millis(50),
            ),
            VfsErrorKind::TimedOut,
        );
        drop((first, second, beside));
    });
}

#[cfg(windows)]
#[test]
fn windows_invalid_bounded_span_is_refused_before_any_wait() {
    on_os("bounded-windows-invalid", &|fs, root| {
        let path = root.join("invalid.lock");
        let held = fs
            .try_lock(&path, EXCLUSIVE, LockSpan::File)
            .expect("holder");
        assert_kind(
            fs.lock_until(
                &path,
                EXCLUSIVE,
                range(0, 0),
                Instant::now() - Duration::from_secs(1),
            ),
            VfsErrorKind::InvalidInput,
        );
        drop(held);
    });
}

#[cfg(windows)]
#[test]
fn windows_bounded_free_lock_is_granted_after_its_deadline() {
    on_os("bounded-windows-free", &|fs, root| {
        let path = root.join("free.lock");
        let held = fs
            .lock_until(
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() - Duration::from_secs(1),
            )
            .expect("an immediately available lock is granted");
        drop(held);
    });
}

#[cfg(windows)]
#[test]
fn windows_bounded_wait_is_granted_when_the_holder_releases() {
    on_os("bounded-windows-release", &|fs, root| {
        let path = root.join("release.lock");
        let held = fs
            .try_lock(&path, EXCLUSIVE, LockSpan::File)
            .expect("holder");
        std::thread::scope(|scope| {
            let waiting = bounded_waiter(
                scope,
                fs,
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() + GRANTED,
            );
            assert_still_waiting_result(&waiting);
            drop(held);
            drop(
                test_timers::mpsc::recv_timeout(&waiting, GRANTED)
                    .expect("wait ends")
                    .expect("the lock is granted"),
            );
        });
    });
}

#[cfg(windows)]
#[test]
fn windows_bounded_wait_cancels_a_pending_lock_request() {
    on_os("bounded-windows-cancel", &|fs, root| {
        let path = root.join("cancel.lock");
        let held = fs
            .try_lock(&path, EXCLUSIVE, LockSpan::File)
            .expect("holder");
        assert_kind(
            fs.lock_until(
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() + Duration::from_millis(50),
            ),
            VfsErrorKind::TimedOut,
        );
        drop(held);
        drop(
            fs.try_lock(&path, EXCLUSIVE, LockSpan::File)
                .expect("the cancelled request holds nothing"),
        );
    });
}

#[cfg(windows)]
#[test]
fn windows_a_grant_wins_the_cancel_race_and_is_kept() {
    use std::os::windows::io::AsHandle;
    use std::sync::{Arc, Mutex};
    use win_sync_sys::{WaitOutcome, wait_for_single_object};

    on_os("bounded-windows-race", &|_, root| {
        let path = root.join("race.lock");
        let fs = OsFs::new();
        #[cfg(feature = "model-trace")]
        let trace = fs.trace_locks(&path).unwrap();
        let held = Arc::new(Mutex::new(Some(
            fs.try_lock(&path, EXCLUSIVE, LockSpan::File)
                .expect("holder"),
        )));
        let release = Arc::clone(&held);
        let granted = crate::os::lock_until_before_cancel(
            &path,
            EXCLUSIVE,
            LockSpan::File,
            Instant::now() + Duration::from_millis(50),
            move |event| {
                drop(release.lock().unwrap().take());
                assert!(matches!(
                    wait_for_single_object(event.as_handle(), Some(GRANTED)).expect("wait event"),
                    WaitOutcome::Signalled
                ));
            },
        )
        .expect("the grant that wins cancellation is kept");
        drop(granted);
        drop(held);
        drop(
            fs.try_lock(&path, EXCLUSIVE, LockSpan::File)
                .expect("a released bounded guard lets a successor in at once"),
        );
        #[cfg(feature = "model-trace")]
        {
            use super::lock_trace_validation::{Tlc, Verdict, artifact_dir};
            use crate::model_trace::{Cancellation, LockAction};
            let events = trace.events();
            assert!(events.iter().any(|e| matches!(
                e.action,
                LockAction::Cancel {
                    outcome: Cancellation::NotFound
                }
            )));
            assert!(events.iter().any(|e| e.action == LockAction::Grant));
            assert!(!events.iter().any(|e| e.action == LockAction::Expire));
            if let Some(tlc) = Tlc::for_test() {
                let dir = artifact_dir().unwrap();
                let input = dir.join("race.ndjson");
                trace.write_to(&input).unwrap();
                assert_eq!(tlc.validate(&input).unwrap().verdict, Verdict::Accepted);
                std::fs::remove_dir_all(dir).unwrap();
            }
        }
    });
}

#[cfg(windows)]
const WINDOWS_LOCK_HOLDER_PATH: &str = "ACADIA_BOUNDED_LOCK_HOLDER_PATH";

#[cfg(windows)]
#[test]
#[ignore = "a helper process the bounded cross-process case starts"]
fn windows_bounded_lock_holder_helper() {
    use std::io::Write;

    let Ok(path) = std::env::var(WINDOWS_LOCK_HOLDER_PATH) else {
        return;
    };
    let _held = OsFs::new()
        .try_lock(Path::new(&path), EXCLUSIVE, LockSpan::File)
        .expect("helper holds the lock");
    println!("ready");
    std::io::stdout().flush().expect("flush readiness");
    loop {
        std::thread::park();
    }
}

#[cfg(windows)]
#[test]
fn windows_a_killed_holder_lets_a_bounded_waiter_in() {
    use std::io::{BufRead, BufReader};
    use std::process::{Command, Stdio};

    let temp = TempDir::new("bounded-windows-process-death");
    let path = temp.path().join("process.lock");
    let test = format!(
        "{}::windows_bounded_lock_holder_helper",
        module_path!().split_once("::").expect("a crate path").1
    );
    let mut child = Command::new(std::env::current_exe().expect("test binary"))
        .args([test.as_str(), "--exact", "--ignored", "--nocapture"])
        .args(["--test-threads", "1"])
        .env(WINDOWS_LOCK_HOLDER_PATH, &path)
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .expect("start lock holder");
    let stdout = child.stdout.take().expect("holder stdout");
    let (ready, receive) = mpsc::channel();
    std::thread::spawn(move || {
        for line in BufReader::new(stdout).lines().map_while(Result::ok) {
            if line.ends_with("ready") {
                let _ = ready.send(());
            }
        }
    });
    if let Err(error) = test_timers::mpsc::recv_timeout(&receive, GRANTED) {
        let _ = child.kill();
        let _ = child.wait();
        panic!("holder is ready: {error:?}");
    }

    let fs = OsFs::new();
    std::thread::scope(|scope| {
        let waiting = bounded_waiter(
            scope,
            &fs,
            &path,
            EXCLUSIVE,
            LockSpan::File,
            Instant::now() + GRANTED,
        );
        assert_still_waiting_result(&waiting);
        child.kill().expect("kill holder");
        child.wait().expect("reap holder");
        drop(
            test_timers::mpsc::recv_timeout(&waiting, GRANTED)
                .expect("wait ends")
                .expect("the dead holder released the lock"),
        );
    });
}

#[cfg(unix)]
mod unix;

#[test]
fn a_bounded_free_lock_is_granted_even_after_the_deadline() {
    let fs = MemFs::new();
    let path = Path::new("/free.lock");
    let held = fs
        .lock_until(
            path,
            EXCLUSIVE,
            LockSpan::File,
            Instant::now() - Duration::from_secs(1),
        )
        .expect("a free lock is immediately grantable");
    drop(held);
}

#[test]
fn a_bounded_waiter_is_granted_before_its_deadline() {
    let fs = MemFs::new();
    let path = Path::new("/bounded.lock");
    let mut held = Some(
        fs.try_lock(path, EXCLUSIVE, LockSpan::File)
            .expect("first holder"),
    );
    std::thread::scope(|scope| {
        let waiting = bounded_waiter(
            scope,
            &fs,
            path,
            EXCLUSIVE,
            LockSpan::File,
            Instant::now() + GRANTED,
        );
        assert_still_waiting_result(&waiting);
        drop(held.take());
        let taken = test_timers::mpsc::recv_timeout(&waiting, GRANTED)
            .expect("wait ends")
            .expect("the lock is granted");
        drop(taken);
    });
}

#[test]
fn a_bounded_waiter_times_out_holding_nothing() {
    let fs = MemFs::new();
    let path = Path::new("/bounded-timeout.lock");
    let held = fs
        .try_lock(path, EXCLUSIVE, LockSpan::File)
        .expect("holder");
    assert_kind(
        fs.lock_until(
            path,
            EXCLUSIVE,
            LockSpan::File,
            Instant::now() + Duration::from_millis(50),
        ),
        VfsErrorKind::TimedOut,
    );
    assert_kind(
        fs.try_lock(path, SHARED, LockSpan::File),
        VfsErrorKind::Locked,
    );
    drop(held);
}

#[test]
fn an_elapsed_deadline_does_not_wait_when_the_lock_is_held() {
    let fs = MemFs::new();
    let path = Path::new("/bounded-past.lock");
    let held = fs
        .try_lock(path, EXCLUSIVE, LockSpan::File)
        .expect("holder");
    assert_kind(
        fs.lock_until(
            path,
            EXCLUSIVE,
            LockSpan::File,
            Instant::now() - Duration::from_millis(1),
        ),
        VfsErrorKind::TimedOut,
    );
    drop(held);
}

#[test]
fn bounded_waits_observe_modes_and_disjoint_spans() {
    let fs = MemFs::new();
    let path = Path::new("/bounded-spans.lock");
    let first = fs.try_lock(path, SHARED, range(0, 8)).expect("first");
    let second = fs
        .lock_until(
            path,
            SHARED,
            range(4, 8),
            Instant::now() + Duration::from_millis(50),
        )
        .expect("shared overlap");
    let beside = fs
        .lock_until(
            path,
            EXCLUSIVE,
            range(12, 8),
            Instant::now() - Duration::from_millis(1),
        )
        .expect("disjoint span");
    assert_kind(
        fs.lock_until(
            path,
            EXCLUSIVE,
            range(2, 2),
            Instant::now() + Duration::from_millis(50),
        ),
        VfsErrorKind::TimedOut,
    );
    drop((first, second, beside));
}

#[test]
fn a_free_lock_is_granted_without_waiting() {
    on_both("wait-free", |fs, root| {
        let path = root.join("free.lock");
        let held = fs.lock(&path, EXCLUSIVE, LockSpan::File).unwrap();
        assert_kind(
            fs.try_lock(&path, SHARED, LockSpan::File),
            VfsErrorKind::Locked,
        );
        drop(held);
    });
}

#[test]
fn a_waiter_is_granted_when_the_holder_drops_its_guard() {
    on_both("wait-drop", |fs, root| {
        let path = root.join("x.lock");
        let held = fs.try_lock(&path, EXCLUSIVE, LockSpan::File).unwrap();
        std::thread::scope(|scope| {
            let waiting = waiter(scope, fs, &path, EXCLUSIVE, LockSpan::File);
            assert_still_waiting(&waiting);
            drop(held);
            let taken = granted(&waiting);
            assert_kind(
                fs.try_lock(&path, SHARED, LockSpan::File),
                VfsErrorKind::Locked,
            );
            drop(taken);
        });
    });
}

#[test]
fn every_shared_waiter_is_granted_by_one_release() {
    on_both("wait-shared", |fs, root| {
        let path = root.join("shared.lock");
        let held = fs.try_lock(&path, EXCLUSIVE, range(0, 8)).unwrap();
        std::thread::scope(|scope| {
            let first = waiter(scope, fs, &path, SHARED, range(0, 8));
            let second = waiter(scope, fs, &path, SHARED, range(4, 8));
            assert_still_waiting(&first);
            assert_still_waiting(&second);
            drop(held);
            drop((granted(&first), granted(&second)));
        });
    });
}

#[test]
fn a_waiter_for_bytes_nobody_holds_does_not_wait() {
    on_both("wait-disjoint", |fs, root| {
        let path = root.join("ranges");
        let held = fs.try_lock(&path, EXCLUSIVE, range(0, 8)).unwrap();
        let beside = fs.lock(&path, EXCLUSIVE, range(8, 8)).unwrap();
        drop((held, beside));
    });
}

#[test]
fn an_ended_raw_memfs_process_precedes_other_operation_errors() {
    let fs = MemFs::new();
    let ended = fs.another_process();
    ended.abandon();

    assert_kind(ended.read(Path::new("")), VfsErrorKind::ProcessEnded);
    assert_kind(
        ended.try_lock(Path::new(""), EXCLUSIVE, range(0, 0)),
        VfsErrorKind::ProcessEnded,
    );
    assert_kind(ended.open_output(Path::new("")), VfsErrorKind::ProcessEnded);
}

#[test]
fn an_invalid_span_is_refused_before_any_wait() {
    on_both("wait-invalid", |fs, root| {
        let path = root.join("invalid.lock");
        let held = fs.try_lock(&path, EXCLUSIVE, LockSpan::File).unwrap();
        assert_kind(
            fs.lock(&path, EXCLUSIVE, range(0, 0)),
            VfsErrorKind::InvalidInput,
        );
        drop(held);
    });
}

#[test]
fn an_invalid_bounded_span_is_refused_before_any_wait() {
    let fs = MemFs::new();
    let path = Path::new("/bounded-invalid.lock");
    let held = fs
        .try_lock(path, EXCLUSIVE, LockSpan::File)
        .expect("holder");
    assert_kind(
        fs.lock_until(
            path,
            EXCLUSIVE,
            range(0, 0),
            Instant::now() - Duration::from_secs(1),
        ),
        VfsErrorKind::InvalidInput,
    );
    drop(held);
}

#[test]
fn an_abandoned_holder_grants_a_bounded_waiter() {
    let fs = MemFs::new();
    let holder = fs.another_process();
    let waiter = fs.another_process();
    let path = Path::new("/bounded-death.lock");
    let mut held = Some(
        holder
            .try_lock(path, EXCLUSIVE, LockSpan::File)
            .expect("holder"),
    );
    std::thread::scope(|scope| {
        let (entered, entered_rx) = mpsc::channel();
        waiter.before_lock_wait(move || {
            let _ = entered.send(());
        });
        let waiting = bounded_waiter(
            scope,
            &waiter,
            path,
            EXCLUSIVE,
            LockSpan::File,
            Instant::now() + GRANTED,
        );
        test_timers::mpsc::recv_timeout(&entered_rx, GRANTED).expect("waiter entered the wait");
        holder.abandon();
        let taken = test_timers::mpsc::recv_timeout(&waiting, GRANTED)
            .expect("wait ends")
            .expect("the abandoned holder released the lock");
        drop(taken);
    });
    drop(held.take());
}

#[test]
fn an_ended_process_view_ends_its_bounded_wait() {
    let fs = MemFs::new();
    let holder = fs.another_process();
    let waiter = fs.another_process();
    let path = Path::new("/bounded-ended.lock");
    let held = holder
        .try_lock(path, EXCLUSIVE, LockSpan::File)
        .expect("holder");
    std::thread::scope(|scope| {
        let (entered, entered_rx) = mpsc::channel();
        waiter.before_lock_wait(move || {
            let _ = entered.send(());
        });
        let waiting = bounded_waiter(
            scope,
            &waiter,
            path,
            EXCLUSIVE,
            LockSpan::File,
            Instant::now() + GRANTED,
        );
        test_timers::mpsc::recv_timeout(&entered_rx, GRANTED).expect("waiter entered the wait");
        waiter.abandon();
        assert_kind(
            test_timers::mpsc::recv_timeout(&waiting, GRANTED).expect("wait ends"),
            VfsErrorKind::ProcessEnded,
        );
    });
    drop(held);
}

#[test]
fn a_crash_ends_old_waiters_and_a_new_process_locks_the_recreated_file() {
    let before = MemFs::new();
    before.create_dir_all(Path::new("/d")).unwrap();
    before.fsync(Path::new("/d")).unwrap();
    let holder = before.another_process();
    let waiter = before.another_process();
    let path = Path::new("/d/crash.lock");
    let mut held = Some(holder.try_lock(path, EXCLUSIVE, LockSpan::File).unwrap());
    std::thread::scope(|scope| {
        let (entered, entered_rx) = mpsc::channel();
        waiter.before_lock_wait(move || {
            let _ = entered.send(());
        });
        let (done, finished) = mpsc::channel();
        let waiter_view = &waiter;
        scope.spawn(move || {
            let _ = done.send(waiter_view.lock(path, EXCLUSIVE, LockSpan::File));
        });
        if let Err(error) = test_timers::mpsc::recv_timeout(&entered_rx, GRANTED) {
            drop(held.take());
            panic!("waiter entered the wait: {error:?}");
        }
        assert_still_waiting_result(&finished);
        let before = before.simulate_restart();
        let result = match test_timers::mpsc::recv_timeout(&finished, GRANTED) {
            Ok(result) => result,
            Err(error) => {
                drop(held.take());
                panic!("wait ends: {error:?}");
            }
        };
        assert_kind(result, VfsErrorKind::ProcessEnded);
        let successor = before.another_process();
        let taken = successor
            .try_lock(path, EXCLUSIVE, LockSpan::File)
            .expect("new lock file");
        drop(taken);
    });
    drop(held);
}

#[test]
fn an_abandoned_process_refuses_later_operations_and_a_wait_in_progress() {
    let survivor = MemFs::new();
    survivor.create_dir_all(Path::new("/d")).unwrap();
    let ended = survivor.another_process();
    let path = Path::new("/d/writer.lock");
    let mut held = Some(survivor.try_lock(path, EXCLUSIVE, LockSpan::File).unwrap());
    std::thread::scope(|scope| {
        let (entered, entered_rx) = mpsc::channel();
        ended.before_lock_wait(move || {
            let _ = entered.send(());
        });
        let (done, finished) = mpsc::channel();
        let waiting = &ended;
        scope.spawn(move || {
            let _ = done.send(waiting.lock(path, EXCLUSIVE, LockSpan::File));
        });
        if let Err(error) = test_timers::mpsc::recv_timeout(&entered_rx, GRANTED) {
            drop(held.take());
            panic!("waiter entered the wait: {error:?}");
        }
        assert_still_waiting_result(&finished);
        ended.abandon();
        let result = match test_timers::mpsc::recv_timeout(&finished, GRANTED) {
            Ok(result) => result,
            Err(error) => {
                drop(held.take());
                panic!("wait ends: {error:?}");
            }
        };
        assert_kind(result, VfsErrorKind::ProcessEnded);
    });
    assert_kind(
        ended.read(Path::new("/d/writer.lock")),
        VfsErrorKind::ProcessEnded,
    );
    drop(held);
}

fn assert_still_waiting_result(waiting: &mpsc::Receiver<VfsResult<Box<dyn VfsLock>>>) {
    assert!(
        test_timers::mpsc::recv_timeout(waiting, STILL_WAITING).is_err(),
        "the waiter returned"
    );
}

#[test]
fn repeated_crashes_keep_one_ended_prefix_and_bound_individual_abandons() {
    let fs = MemFs::new();
    let oldest = fs.another_process();
    let mut previous_prefix = 0;
    for _ in 0..32 {
        let abandoned = fs.another_process();
        abandoned.abandon();
        assert_eq!(fs.ended_process_bookkeeping().1, 1);
        let fs = fs.simulate_restart();
        let (prefix, individual) = fs.ended_process_bookkeeping();
        assert!(prefix.is_some_and(|prefix| prefix > previous_prefix));
        previous_prefix = prefix.expect("a crash records the ended prefix");
        assert_eq!(individual, 0);
        assert_kind(
            oldest.read(Path::new("/lost-process.lock")),
            VfsErrorKind::ProcessEnded,
        );
    }
}

#[test]
fn a_dead_holder_lets_a_waiter_in_another_process_in() {
    let survivor = MemFs::new();
    survivor.create_dir_all(Path::new("/d")).unwrap();
    let dying = survivor.another_process();
    let path = Path::new("/d/writer.lock");
    let held = dying.try_lock(path, EXCLUSIVE, LockSpan::File).unwrap();
    std::thread::scope(|scope| {
        let waiting = waiter(scope, &survivor, path, EXCLUSIVE, LockSpan::File);
        assert_still_waiting(&waiting);
        dying.abandon();
        let taken = granted(&waiting);
        drop(held);
        assert_kind(
            dying.try_lock(path, SHARED, LockSpan::File),
            VfsErrorKind::ProcessEnded,
        );
        drop(taken);
    });
}

#[test]
fn the_death_of_some_other_process_lets_no_waiter_in() {
    let holder = MemFs::new();
    holder.create_dir_all(Path::new("/d")).unwrap();
    let bystander = holder.another_process();
    let waiting_process = holder.another_process();
    let path = Path::new("/d/writer.lock");
    let held = holder.try_lock(path, EXCLUSIVE, LockSpan::File).unwrap();
    let unrelated = bystander
        .try_lock(
            &Path::new("/d").join("other.lock"),
            EXCLUSIVE,
            LockSpan::File,
        )
        .unwrap();
    std::thread::scope(|scope| {
        let waiting = waiter(scope, &waiting_process, path, EXCLUSIVE, LockSpan::File);
        bystander.abandon();
        assert_still_waiting(&waiting);
        drop(held);
        drop(granted(&waiting));
    });
    drop(unrelated);
}

#[test]
fn a_lock_can_be_made_to_fail_without_waiting() {
    let path = Path::new("/d/x.lock");
    let faulty = FaultyFs::new(
        MemFs::new(),
        FaultPolicy::new().inject(FaultOp::Lock, path, Fault::io_error(), When::Once),
    );
    faulty.create_dir_all(Path::new("/d")).unwrap();
    let held = faulty.try_lock(path, EXCLUSIVE, LockSpan::File).unwrap();
    assert_kind(
        faulty.lock(path, EXCLUSIVE, LockSpan::File),
        VfsErrorKind::Other,
    );
    drop(held);
    drop(faulty.lock(path, EXCLUSIVE, LockSpan::File).unwrap());
}
