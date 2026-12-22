// Copyright (c) Michael Grier.

use super::*;

fn wait_for_unix_observation(
    path: &Path,
    mode: LockMode,
    span: LockSpan,
    predicate: impl Fn(crate::os::UnixWaitObservation) -> bool,
) -> crate::os::UnixWaitObservation {
    let deadline = Instant::now() + GRANTED;
    loop {
        if let Some(observation) = crate::os::observe_bounded_wait(path, mode, span)
            && predicate(observation)
        {
            return observation;
        }
        assert!(
            Instant::now() < deadline,
            "bounded queue reached the expected state"
        );
        test_timers::thread::sleep(Duration::from_millis(1));
    }
}

fn unix_bounded_wait_ended(path: &Path, mode: LockMode, span: LockSpan) {
    let deadline = Instant::now() + GRANTED;
    loop {
        if crate::os::observe_bounded_wait(path, mode, span)
            .is_none_or(|observation| !observation.worker_running)
        {
            return;
        }
        assert!(Instant::now() < deadline, "bounded queue worker ended");
        test_timers::thread::sleep(Duration::from_millis(1));
    }
}

#[test]
fn bounded_free_lock_is_granted() {
    on_os("bounded-unix-free", &|fs, root| {
        let path = root.join("free.lock");
        drop(
            fs.lock_until(&path, EXCLUSIVE, LockSpan::File, Instant::now() + GRANTED)
                .expect("a free lock is granted by the queue's worker"),
        );
    });
}

#[test]
fn an_elapsed_deadline_and_an_invalid_span_do_not_wait() {
    on_os("bounded-unix-immediate-refusal", &|fs, root| {
        let path = root.join("refusal.lock");
        let holder = fs
            .try_lock(&path, EXCLUSIVE, LockSpan::File)
            .expect("holder");
        assert_kind(
            fs.lock_until(
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() - Duration::from_secs(1),
            ),
            VfsErrorKind::TimedOut,
        );
        assert_kind(
            fs.lock_until(
                &path,
                EXCLUSIVE,
                range(0, 0),
                Instant::now() - Duration::from_secs(1),
            ),
            VfsErrorKind::InvalidInput,
        );
        drop(holder);
    });
}

#[test]
fn one_worker_handles_waiters_that_arrive_after_a_timeout() {
    on_os("bounded-unix-one-worker", &|fs, root| {
        let path = root.join("one-worker.lock");
        let holder = fs
            .try_lock(&path, EXCLUSIVE, LockSpan::File)
            .expect("holder");
        let caller = std::thread::current().id();
        let (worker_tx, worker_rx) = mpsc::channel();
        crate::os::before_next_kernel_lock_wait(&path, EXCLUSIVE, LockSpan::File, move || {
            let _ = worker_tx.send(std::thread::current().id());
        });
        std::thread::scope(|scope| {
            let first = bounded_waiter(
                scope,
                fs,
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() + Duration::from_millis(150),
            );
            let worker =
                test_timers::mpsc::recv_timeout(&worker_rx, GRANTED).expect("worker starts");
            assert_ne!(
                worker, caller,
                "the caller does not attempt the kernel lock itself"
            );
            let first_observation =
                wait_for_unix_observation(&path, EXCLUSIVE, LockSpan::File, |observation| {
                    observation.worker_running && observation.waiters == 1
                });
            assert_kind(
                test_timers::mpsc::recv_timeout(&first, GRANTED).expect("first times out"),
                VfsErrorKind::TimedOut,
            );
            let generation = first_observation.generation;
            let second = bounded_waiter(
                scope,
                fs,
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() + GRANTED,
            );
            let next = wait_for_unix_observation(&path, EXCLUSIVE, LockSpan::File, |observation| {
                observation.worker_running && observation.waiters == 1
            });
            assert_eq!(
                next.generation, generation,
                "the later waiter joins the worker"
            );
            drop(holder);
            drop(
                test_timers::mpsc::recv_timeout(&second, GRANTED)
                    .expect("second ends")
                    .expect("second is granted"),
            );
        });
    });
}

#[test]
fn the_first_scheduled_waiter_claims_a_grant() {
    on_os("bounded-unix-unordered-claim", &|fs, root| {
        let path = root.join("claim.lock");
        let held = fs
            .try_lock(&path, EXCLUSIVE, LockSpan::File)
            .expect("holder");
        let (entered_tx, entered_rx) = mpsc::channel();
        let (resume_tx, resume_rx) = mpsc::channel::<()>();
        let resume = std::sync::Mutex::new(resume_rx);
        crate::os::before_next_bounded_claim(&path, EXCLUSIVE, LockSpan::File, move || {
            let _ = entered_tx.send(());
            let _ = resume.lock().unwrap().recv();
        });
        std::thread::scope(|scope| {
            let first = bounded_waiter(
                scope,
                fs,
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() + GRANTED,
            );
            assert_still_waiting_result(&first);
            drop(held);
            test_timers::mpsc::recv_timeout(&entered_rx, GRANTED).expect("first reaches claim");
            let second = bounded_waiter(
                scope,
                fs,
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() + GRANTED,
            );
            let second_guard = test_timers::mpsc::recv_timeout(&second, GRANTED)
                .expect("second ends")
                .expect("a scheduled waiter claims");
            let _ = resume_tx.send(());
            assert_still_waiting_result(&first);
            drop(second_guard);
            drop(
                test_timers::mpsc::recv_timeout(&first, GRANTED)
                    .expect("first ends")
                    .expect("first is granted after the next release"),
            );
        });
    });
}

#[test]
fn a_grant_before_the_deadline_is_kept_after_it() {
    on_os("bounded-unix-grant-race", &|fs, root| {
        let path = root.join("grant-race.lock");
        let held = fs
            .try_lock(&path, EXCLUSIVE, LockSpan::File)
            .expect("holder");
        let (entered_tx, entered_rx) = mpsc::channel();
        let (resume_tx, resume_rx) = mpsc::channel::<()>();
        let resume = std::sync::Mutex::new(resume_rx);
        crate::os::before_next_bounded_claim(&path, EXCLUSIVE, LockSpan::File, move || {
            let _ = entered_tx.send(());
            let _ = resume.lock().unwrap().recv();
        });
        std::thread::scope(|scope| {
            let waiter = bounded_waiter(
                scope,
                fs,
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() + Duration::from_millis(200),
            );
            drop(held);
            test_timers::mpsc::recv_timeout(&entered_rx, GRANTED).expect("grant reaches waiter");
            test_timers::thread::sleep(Duration::from_millis(250));
            let _ = resume_tx.send(());
            drop(
                test_timers::mpsc::recv_timeout(&waiter, GRANTED)
                    .expect("wait ends")
                    .expect("the grant that won the race is kept"),
            );
        });
    });
}

#[test]
fn an_unclaimed_grant_is_released_and_the_worker_ends() {
    on_os("bounded-unix-unclaimed", &|fs, root| {
        let path = root.join("unclaimed.lock");
        let holder = fs
            .try_lock(&path, EXCLUSIVE, LockSpan::File)
            .expect("holder");
        std::thread::scope(|scope| {
            let waiter = bounded_waiter(
                scope,
                fs,
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() + Duration::from_millis(50),
            );
            assert_kind(
                test_timers::mpsc::recv_timeout(&waiter, GRANTED).expect("waiter ends"),
                VfsErrorKind::TimedOut,
            );
            drop(holder);
        });
        unix_bounded_wait_ended(&path, EXCLUSIVE, LockSpan::File);
        drop(
            fs.try_lock(&path, EXCLUSIVE, LockSpan::File)
                .expect("the late grant was released"),
        );
    });
}

#[cfg(feature = "model-trace")]
#[test]
fn a_native_stray_is_observed_before_a_refusal_and_released_afterward() {
    use crate::model_trace::LockAction;

    on_os("bounded-unix-traced-stray", &|fs, root| {
        let path = root.join("stray.lock");
        let trace = crate::OsFs::new().trace_locks(&path).unwrap();
        let holder = fs.try_lock(&path, EXCLUSIVE, LockSpan::File).unwrap();
        let (stray_tx, stray_rx) = mpsc::channel();
        let (resume_tx, resume_rx) = mpsc::channel();
        let resume = std::sync::Mutex::new(resume_rx);
        crate::os::after_next_stray(&path, EXCLUSIVE, LockSpan::File, move || {
            stray_tx.send(()).unwrap();
            resume.lock().unwrap().recv().unwrap();
        });
        std::thread::scope(|scope| {
            let waiting = bounded_waiter(
                scope,
                fs,
                &path,
                EXCLUSIVE,
                LockSpan::File,
                Instant::now() + Duration::from_millis(100),
            );
            assert_kind(
                test_timers::mpsc::recv_timeout(&waiting, GRANTED).unwrap(),
                VfsErrorKind::TimedOut,
            );
            drop(holder);
            test_timers::mpsc::recv_timeout(&stray_rx, GRANTED).unwrap();
            assert_kind(
                fs.try_lock(&path, SHARED, LockSpan::File),
                VfsErrorKind::Locked,
            );
            resume_tx.send(()).unwrap();
        });
        unix_bounded_wait_ended(&path, EXCLUSIVE, LockSpan::File);
        assert_eq!(
            trace.events().iter().map(|e| e.action).collect::<Vec<_>>(),
            vec![
                LockAction::Request { mode: EXCLUSIVE },
                LockAction::Grant,
                LockAction::Request { mode: EXCLUSIVE },
                LockAction::Expire,
                LockAction::Release,
                LockAction::TakeStray { mode: EXCLUSIVE },
                LockAction::Refuse { mode: SHARED },
                LockAction::ReleaseStray,
            ]
        );
        assert_eq!(trace.events()[5].stray.as_deref(), Some("exclusive"));
        assert_eq!(trace.events()[7].stray.as_deref(), Some("none"));
    });
}

#[test]
fn different_ranges_have_different_workers() {
    on_os("bounded-unix-ranges", &|fs, root| {
        let path = root.join("ranges.lock");
        let holder = fs
            .try_lock(&path, EXCLUSIVE, LockSpan::File)
            .expect("holder");
        std::thread::scope(|scope| {
            let reader = bounded_waiter(
                scope,
                fs,
                &path,
                SHARED,
                range(0, 1),
                Instant::now() + GRANTED,
            );
            let writer = bounded_waiter(
                scope,
                fs,
                &path,
                EXCLUSIVE,
                range(1, 1),
                Instant::now() + GRANTED,
            );
            let reader_state = wait_for_unix_observation(&path, SHARED, range(0, 1), |state| {
                state.worker_running && state.waiters == 1
            });
            let writer_state = wait_for_unix_observation(&path, EXCLUSIVE, range(1, 1), |state| {
                state.worker_running && state.waiters == 1
            });
            assert_eq!(reader_state.generation, 1);
            assert_eq!(writer_state.generation, 1);
            drop(holder);
            drop(
                test_timers::mpsc::recv_timeout(&reader, GRANTED)
                    .expect("reader ends")
                    .expect("reader is granted"),
            );
            drop(
                test_timers::mpsc::recv_timeout(&writer, GRANTED)
                    .expect("writer ends")
                    .expect("writer is granted"),
            );
        });
    });
}

const UNIX_LOCK_HOLDER_PATH: &str = "ACADIA_BOUNDED_UNIX_LOCK_HOLDER_PATH";

#[test]
#[ignore = "a helper process the bounded cross-process case starts"]
fn bounded_lock_holder_helper() {
    use std::io::Write;

    let Ok(path) = std::env::var(UNIX_LOCK_HOLDER_PATH) else {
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

#[test]
fn a_killed_holder_lets_a_bounded_waiter_in() {
    use std::io::{BufRead, BufReader};
    use std::process::{Command, Stdio};

    let temp = TempDir::new("bounded-unix-process-death");
    let path = temp.path().join("process.lock");
    let test = format!(
        "{}::bounded_lock_holder_helper",
        module_path!().split_once("::").expect("a crate path").1
    );
    let mut child = Command::new(std::env::current_exe().expect("test binary"))
        .args([test.as_str(), "--exact", "--ignored", "--nocapture"])
        .args(["--test-threads", "1"])
        .env(UNIX_LOCK_HOLDER_PATH, &path)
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
        let waiter = bounded_waiter(
            scope,
            &fs,
            &path,
            EXCLUSIVE,
            LockSpan::File,
            Instant::now() + GRANTED,
        );
        assert_still_waiting_result(&waiter);
        child.kill().expect("kill holder");
        child.wait().expect("reap holder");
        drop(
            test_timers::mpsc::recv_timeout(&waiter, GRANTED)
                .expect("wait ends")
                .expect("the dead holder released the lock"),
        );
    });
}
