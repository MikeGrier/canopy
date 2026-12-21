// Copyright (c) Michael Grier.

use super::*;
use crate::coord::{
    Access, ArtifactMaker, CoordError, Coordination, Created, CreationNonce, CreationPlan,
    ModificationEnd, Purpose, ReaderSafety, Registration, WriterExclusion,
};
use std::time::Instant;

pub(super) fn opened(
    factory: &dyn CoordinationFactory,
    backend: &Backend,
) -> Box<dyn Coordination> {
    factory
        .open(backend.process(), &backend.root())
        .expect("open participant")
}

#[test]
fn public_count_and_generation_contract_on_every_implementation_and_backend() {
    on_every_contract("coord-contract-count", &|factory, backend| {
        let first = opened(factory, backend);
        let second = opened(factory, backend);
        assert!(!first.sample().unwrap().is_settled());
        let mut initial = first.acquire(crate::coord::Waiting::Never).unwrap();
        assert!(initial.acquired().recovery_required());
        assert!(matches!(
            initial.begin_modification(Purpose::Ordinary),
            Err(CoordError::RecoveryRequired)
        ));
        initial.complete_recovery().unwrap();
        let mut generation = initial.acquired().advanced_to();
        initial.release().unwrap();
        for _ in 0..12 {
            let before = second.sample().unwrap();
            let mut hold = first.acquire(crate::coord::Waiting::Never).unwrap();
            assert_eq!(hold.acquired().found(), generation);
            generation = hold.acquired().advanced_to();
            assert!(matches!(
                second.acquire(crate::coord::Waiting::Never),
                Err(CoordError::WouldWait)
            ));
            hold.begin_modification(Purpose::Ordinary).unwrap();
            hold.begin_modification(Purpose::Ordinary).unwrap();
            assert_eq!(second.sample().unwrap().get(), before.get() + 1);
            hold.end_modification(ModificationEnd::Settled).unwrap();
            assert!(!second.sample().unwrap().is_settled());
            hold.end_modification(ModificationEnd::Settled).unwrap();
            assert_eq!(second.sample().unwrap().get(), before.get() + 2);
            hold.release().unwrap();
        }
    });
}

#[test]
fn dead_file_participants_do_not_read_the_reservation() {
    let root = PathBuf::from(Backend::MEM_ROOT);
    for factory in implementations() {
        let reservation = root.join(".coord-reservation");
        let policy = FaultPolicy::new().inject(
            crate::FaultOp::Read,
            &reservation,
            crate::Fault::io_error(),
            crate::When::Once,
        );
        let fs = Arc::new(FaultyFs::new(Backend::mem(), policy));
        let dead = factory.open(fs.clone(), &root).unwrap();
        dead.abandon();
        assert!(matches!(
            dead.attach(Access::Read, crate::coord::Waiting::Never),
            Err(CoordError::Abandoned)
        ));
        assert!(matches!(
            dead.acquire(crate::coord::Waiting::Never),
            Err(CoordError::Abandoned)
        ));
        assert_eq!(
            fs.read(&reservation).unwrap_err().kind(),
            crate::VfsErrorKind::Other
        );
    }
}

#[test]
fn a_poisoned_file_participant_mutex_ends_the_participant() {
    on_every_implementation("coord-contract-poison-file", &|implementation, backend| {
        let participant = participant(implementation, backend);
        assert!(
            std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                let _ = participant.publishing(|_| -> crate::VfsResult<()> {
                    panic!("the publication panics while its mutex is held");
                });
            }))
            .is_err()
        );
        assert!(matches!(
            participant.acquire(crate::coord::Waiting::Never),
            Err(CoordError::Abandoned)
        ));
    });
}

#[test]
fn a_writer_hold_dropped_while_unwinding_ends_its_participant() {
    on_every_contract("coord-contract-panic-writer", &|factory, backend| {
        let participant = opened(factory, backend);
        let hold = participant.acquire(crate::coord::Waiting::Never).unwrap();
        assert!(
            std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                let _hold = hold;
                panic!("the caller unwinds while it holds exclusion");
            }))
            .is_err()
        );
        assert!(matches!(participant.sample(), Err(CoordError::Abandoned)));
        let reopened = opened(factory, backend);
        let mut hold = reopened.acquire(crate::coord::Waiting::Wait).unwrap();
        hold.complete_recovery().unwrap();
        hold.release().unwrap();
    });
}

#[test]
fn an_attachment_dropped_while_unwinding_ends_its_participant() {
    on_every_contract("coord-contract-panic-attachment", &|factory, backend| {
        let participant = opened(factory, backend);
        let mut attachment = participant
            .attach(Access::Read, crate::coord::Waiting::Never)
            .unwrap();
        attachment.register(b"registered").unwrap();
        assert!(
            std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                let _attachment = attachment;
                panic!("the caller unwinds while attached");
            }))
            .is_err()
        );
        assert!(matches!(participant.sample(), Err(CoordError::Abandoned)));
        let _ = opened(factory, backend)
            .attach(Access::Read, crate::coord::Waiting::Never)
            .unwrap();
    });
}

#[test]
fn an_upgrade_dropped_while_unwinding_ends_its_participant() {
    on_every_contract("coord-contract-panic-upgrade", &|factory, backend| {
        let participant = opened(factory, backend);
        let attachment = participant
            .attach(Access::Read, crate::coord::Waiting::Never)
            .unwrap();
        let upgrade = attachment
            .upgrade(ReaderSafety::Safe, crate::coord::Waiting::Never)
            .unwrap();
        assert!(
            std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                let _upgrade = upgrade;
                panic!("the caller unwinds while upgrading");
            }))
            .is_err()
        );
        assert!(matches!(participant.sample(), Err(CoordError::Abandoned)));
        let _ = opened(factory, backend)
            .attach(Access::Read, crate::coord::Waiting::Never)
            .unwrap();
    });
}

#[test]
fn a_discovery_inspection_that_unwinds_ends_its_participant() {
    on_every_contract("coord-contract-panic-discovery", &|factory, backend| {
        let participant = opened(factory, backend);
        let mut recovered = participant.acquire(crate::coord::Waiting::Never).unwrap();
        recovered.complete_recovery().unwrap();
        recovered.release().unwrap();
        assert!(
            std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                let _ = participant.discover_recovery_with(&mut || panic!("inspection unwinds"));
            }))
            .is_err()
        );
        assert!(matches!(participant.sample(), Err(CoordError::Abandoned)));
        let _ = opened(factory, backend).discover_recovery().unwrap();
    });
}

#[test]
fn creation_dropped_while_unwinding_ends_its_participant() {
    struct PanicMaker;
    impl ArtifactMaker for PanicMaker {
        fn make(&mut self, _: &str, _: &[u8]) -> crate::coord::CoordResult<()> {
            panic!("artifact creation unwinds");
        }

        fn marker(&mut self, _: &str, _: &[u8]) -> crate::coord::CoordResult<Vec<u8>> {
            unreachable!("creation stops in the first artifact")
        }
    }
    on_every_contract("coord-contract-panic-creation", &|factory, backend| {
        let participant = opened(factory, backend);
        let names = ["data", "marker"];
        let plan = CreationPlan {
            inputs: b"inputs",
            nonce: CreationNonce::from_bytes([1; 16]),
            artifacts: &names,
        };
        assert!(
            std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                let _ = participant.create(&plan, &mut PanicMaker);
            }))
            .is_err()
        );
        assert!(matches!(participant.sample(), Err(CoordError::Abandoned)));
    });
}

#[test]
fn no_participant_takes_exclusion_or_attaches_on_a_root_reserved_for_another_implementation() {
    on_every_contract("coord-contract-identity", &|owner, backend| {
        opened(owner, backend)
            .reserve(b"inputs", CreationNonce::from_bytes([1; 16]))
            .unwrap();
        let others: Vec<Box<dyn CoordinationFactory>> = vec![
            Box::new(FileFactory::new()),
            Box::new(FileFactory::alternate()),
            Box::new(crate::coord::shared::SharedFactory::new()),
        ];
        for other in others
            .iter()
            .filter(|other| other.implementation() != owner.implementation())
        {
            let participant = opened(other.as_ref(), backend);
            assert!(
                matches!(
                    participant.acquire(crate::coord::Waiting::Never),
                    Err(CoordError::ImplementationMismatch { .. })
                ),
                "{} acquired on {}'s root",
                other.implementation(),
                owner.implementation()
            );
            assert!(
                matches!(
                    participant.attach(Access::Read, crate::coord::Waiting::Never),
                    Err(CoordError::ImplementationMismatch { .. })
                ),
                "{} attached on {}'s root",
                other.implementation(),
                owner.implementation()
            );
        }
        let own = opened(owner, backend);
        drop(own.acquire(crate::coord::Waiting::Never).unwrap());
        drop(
            own.attach(Access::Read, crate::coord::Waiting::Never)
                .unwrap(),
        );
    });
}

#[test]
fn a_participant_that_used_a_root_before_another_implementation_reserved_it_is_refused_after() {
    on_every_contract("coord-contract-identity-later", &|owner, backend| {
        let others: Vec<Box<dyn CoordinationFactory>> = vec![
            Box::new(FileFactory::new()),
            Box::new(FileFactory::alternate()),
            Box::new(crate::coord::shared::SharedFactory::new()),
        ];
        let early: Vec<Box<dyn Coordination>> = others
            .iter()
            .filter(|other| other.implementation() != owner.implementation())
            .map(|other| opened(other.as_ref(), backend))
            .collect();
        for participant in &early {
            participant.sample().unwrap();
        }
        opened(owner, backend)
            .reserve(b"inputs", CreationNonce::from_bytes([1; 16]))
            .unwrap();
        for participant in &early {
            assert!(
                matches!(
                    participant.acquire(crate::coord::Waiting::Never),
                    Err(CoordError::ImplementationMismatch { .. })
                ),
                "{} acquired on {}'s root",
                participant.implementation(),
                owner.implementation()
            );
            assert!(
                matches!(
                    participant.attach(Access::Read, crate::coord::Waiting::Never),
                    Err(CoordError::ImplementationMismatch { .. })
                ),
                "{} attached on {}'s root",
                participant.implementation(),
                owner.implementation()
            );
        }
    });
}

#[test]
fn a_creator_abandoned_while_it_publishes_its_marker_publishes_none_after() {
    struct Maker {
        fs: Arc<dyn Vfs>,
        root: PathBuf,
    }
    impl ArtifactMaker for Maker {
        fn make(&mut self, name: &str, inputs: &[u8]) -> crate::coord::CoordResult<()> {
            let path = self.root.join(name);
            self.fs.write(&path, inputs)?;
            self.fs.fsync(&path)?;
            Ok(())
        }

        fn marker(&mut self, _: &str, inputs: &[u8]) -> crate::coord::CoordResult<Vec<u8>> {
            Ok(inputs.to_vec())
        }
    }
    let factories: Vec<Box<dyn CoordinationFactory>> = vec![
        Box::new(FileFactory::new()),
        Box::new(crate::coord::shared::SharedFactory::new()),
    ];
    for factory in factories {
        let mem = MemFs::new();
        let root = PathBuf::from(Backend::MEM_ROOT);
        mem.create_dir_all(&root).unwrap();
        let marker = root.join("marker");
        let participant: Arc<std::sync::OnceLock<Arc<dyn Coordination>>> = Arc::default();
        let observed: Arc<std::sync::Mutex<Option<bool>>> = Arc::default();
        let abandoning: Arc<std::sync::Mutex<Option<std::thread::JoinHandle<()>>>> = Arc::default();
        let (reached, seen, spawned) = (
            Arc::clone(&participant),
            Arc::clone(&observed),
            Arc::clone(&abandoning),
        );
        let policy = FaultPolicy::new().inject(
            crate::FaultOp::PublishNew,
            marker.clone(),
            crate::Fault::observe_with(move |_, _| {
                let target = Arc::clone(reached.get().expect("installed"));
                let (started, starting) = std::sync::mpsc::channel();
                let (done, finished) = std::sync::mpsc::channel();
                *spawned.lock().unwrap() = Some(std::thread::spawn(move || {
                    let _ = started.send(());
                    target.abandon();
                    let _ = done.send(());
                }));
                starting.recv().expect("the abandonment starts");
                let returned_during = recv_timeout(&finished, Duration::from_millis(200)).is_ok();
                *seen.lock().unwrap() = Some(returned_during);
            }),
            crate::When::Once,
        );
        let vfs: Arc<dyn Vfs> = Arc::new(FaultyFs::new(mem.another_process(), policy));
        let opened: Arc<dyn Coordination> = Arc::from(factory.open(vfs, &root).unwrap());
        let _ = participant.set(Arc::clone(&opened));
        let names = ["data", "marker"];
        let plan = CreationPlan {
            inputs: b"inputs",
            nonce: CreationNonce::from_bytes([1; 16]),
            artifacts: &names,
        };
        let created = opened.create(
            &plan,
            &mut Maker {
                fs: Arc::new(mem.another_process()),
                root: root.clone(),
            },
        );
        let returned_during = observed
            .lock()
            .unwrap()
            .expect("the marker's publication was reached");
        abandoning
            .lock()
            .unwrap()
            .take()
            .expect("spawned")
            .join()
            .unwrap();
        assert!(
            !returned_during,
            "{}: abandon returned while the marker was being published",
            factory.implementation()
        );
        assert!(
            matches!(created, Ok(Created::Created) | Err(CoordError::Abandoned)),
            "{}: {created:?}",
            factory.implementation()
        );
        assert!(
            mem.exists(&marker).unwrap(),
            "{}: the publication completed before abandon returned",
            factory.implementation()
        );
    }
}

#[test]
fn a_shared_participant_abandoned_while_its_first_use_waits_changes_nothing_after() {
    let mem = MemFs::new();
    let root = PathBuf::from(Backend::MEM_ROOT);
    let directory = root.join(".coord-shared");
    mem.create_dir_all(&directory).unwrap();
    let setup = mem
        .another_process()
        .lock(
            &directory.join("setup.lock"),
            crate::LockMode::Exclusive,
            crate::LockSpan::File,
        )
        .unwrap();
    let (attempt, attempted) = std::sync::mpsc::channel();
    let policy = FaultPolicy::new().inject(
        crate::FaultOp::Lock,
        directory.join("setup.lock"),
        crate::Fault::observe_with(move |_, _| attempt.send(()).unwrap()),
        crate::When::Once,
    );
    let participant: Arc<dyn Coordination> = Arc::from(
        crate::coord::shared::SharedFactory::new()
            .open(
                Arc::new(FaultyFs::new(mem.another_process(), policy)),
                &root,
            )
            .unwrap(),
    );
    let sampler = Arc::clone(&participant);
    let (done, finished) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let _ = done.send(sampler.sample());
    });
    recv_timeout(&attempted, LONG).expect("first use reached the held setup lock");
    let (abandoned_tx, abandoned) = std::sync::mpsc::channel();
    let target = Arc::clone(&participant);
    std::thread::spawn(move || {
        target.abandon();
        let _ = abandoned_tx.send(());
    });
    recv_timeout(&abandoned, Duration::from_secs(5)).expect("abandon does not wait for setup");
    drop(setup);
    let sampled = recv_timeout(&finished, Duration::from_secs(5)).expect("the first use returns");
    assert!(matches!(sampled, Err(CoordError::Abandoned)));
    assert!(
        !mem.exists(&directory.join("epoch")).unwrap(),
        "an abandoned first use began an epoch"
    );
}

#[test]
fn a_shared_participant_abandoned_before_its_first_use_makes_no_state() {
    let mem = MemFs::new();
    let root = PathBuf::from(Backend::MEM_ROOT);
    mem.create_dir_all(&root).unwrap();
    let slot: Arc<std::sync::OnceLock<Arc<dyn Coordination>>> = Arc::default();
    let target = Arc::clone(&slot);
    // The implementation check reads the reservation before the state directory is made.
    let policy = FaultPolicy::new().inject(
        crate::FaultOp::Read,
        root.join(".coord-reservation"),
        crate::Fault::observe_with(move |_, _| target.get().expect("installed").abandon()),
        crate::When::Once,
    );
    let participant: Arc<dyn Coordination> = Arc::from(
        crate::coord::shared::SharedFactory::new()
            .open(
                Arc::new(FaultyFs::new(mem.another_process(), policy)),
                &root,
            )
            .unwrap(),
    );
    let _ = slot.set(Arc::clone(&participant));
    assert!(matches!(participant.sample(), Err(CoordError::Abandoned)));
    assert!(
        !mem.exists(&root.join(".coord-shared")).unwrap(),
        "an abandoned first use made the state directory"
    );
}

#[test]
fn a_discovery_in_progress_does_not_hide_a_dead_holder_from_another() {
    on_every_contract("coord-contract-two-observers", &|factory, backend| {
        let first = opened(factory, backend);
        let mut recovering = first.acquire(crate::coord::Waiting::Never).unwrap();
        recovering.complete_recovery().unwrap();
        recovering.release().unwrap();
        let dying = opened(factory, backend);
        let held = dying.acquire(crate::coord::Waiting::Never).unwrap();
        dying.abandon();
        drop(held);
        let second = opened(factory, backend);
        let mut seen_by_second = None;
        let seen_by_first = first
            .discover_recovery_with(&mut || {
                seen_by_second = Some(second.discover_recovery().unwrap());
            })
            .unwrap();
        assert!(seen_by_first.holder_died(), "{}", factory.implementation());
        let seen_by_second = seen_by_second.expect("the inspection ran");
        assert!(
            seen_by_second.holder_died(),
            "{}: a concurrent discovery hid the dead holder",
            factory.implementation()
        );
    });
}

#[test]
fn a_recovery_publishes_a_count_above_every_sample_taken_before_it() {
    on_every_contract("coord-contract-recovered-count", &|factory, backend| {
        let participant = opened(factory, backend);
        let before = participant.sample().unwrap();
        let mut hold = participant.acquire(crate::coord::Waiting::Never).unwrap();
        hold.complete_recovery().unwrap();
        let after = participant.sample().unwrap();
        assert!(after.is_settled());
        assert!(
            after.get() > before.get(),
            "{}: sampled {before:?}, then {after:?}",
            factory.implementation()
        );
        hold.complete_recovery().unwrap();
        assert_eq!(participant.sample().unwrap().get(), after.get());
        hold.release().unwrap();
    });
}

#[test]
fn a_holder_that_dies_mid_modification_is_reported_dead_and_not_fenced() {
    on_every_contract("coord-contract-dead-unfenced", &|factory, backend| {
        let observer = opened(factory, backend);
        let mut first = observer.acquire(crate::coord::Waiting::Never).unwrap();
        first.complete_recovery().unwrap();
        first.release().unwrap();
        let dying = opened(factory, backend);
        let mut hold = dying.acquire(crate::coord::Waiting::Never).unwrap();
        hold.begin_modification(Purpose::Ordinary).unwrap();
        dying.abandon();
        drop(hold);
        let need = observer.discover_recovery().unwrap();
        assert!(need.holder_died(), "{}", factory.implementation());
        assert!(
            !need.fenced(),
            "{}: only an acquirer sets the fence",
            factory.implementation()
        );
        assert!(need.required());
    });
}

#[test]
fn an_abandonment_waits_for_a_discovery_inspection_in_progress() {
    on_every_contract("coord-contract-inspect-abandon", &|factory, backend| {
        let participant: Arc<dyn Coordination> = Arc::from(opened(factory, backend));
        participant
            .acquire(crate::coord::Waiting::Never)
            .unwrap()
            .release()
            .unwrap();
        let target = Arc::clone(&participant);
        let mut returned_during_inspection = None;
        let discovered = participant.discover_recovery_with(&mut || {
            let target = Arc::clone(&target);
            let (done, finished) = std::sync::mpsc::channel();
            std::thread::spawn(move || {
                target.abandon();
                let _ = done.send(());
            });
            returned_during_inspection =
                Some(recv_timeout(&finished, Duration::from_millis(200)).is_ok());
        });
        assert_eq!(
            returned_during_inspection,
            Some(false),
            "{}: abandon returned while the inspection ran",
            factory.implementation()
        );
        assert!(matches!(discovered, Ok(_) | Err(CoordError::Abandoned)));
    });
}

#[test]
fn an_abandoned_conversion_no_longer_reports_holding_the_gate() {
    on_every_contract(
        "coord-contract-conversion-abandoned",
        &|factory, backend| {
            let participant = opened(factory, backend);
            let attachment = participant
                .attach(Access::Read, crate::coord::Waiting::Never)
                .unwrap();
            let mut conversion = attachment.begin_conversion().unwrap();
            assert!(conversion.poll_gate().unwrap());
            participant.abandon();
            assert!(matches!(conversion.poll_gate(), Err(CoordError::Abandoned)));
            assert!(matches!(
                conversion.poll_tiers(ReaderSafety::Safe),
                Err(CoordError::Abandoned | CoordError::Malformed { .. })
            ));
        },
    );
}

#[test]
fn ending_a_modification_when_none_is_open_changes_nothing() {
    on_every_contract("coord-contract-end-none", &|factory, backend| {
        let first = opened(factory, backend);
        let second = opened(factory, backend);
        let mut hold = first.acquire(crate::coord::Waiting::Never).unwrap();
        hold.complete_recovery().unwrap();
        for end in [ModificationEnd::Settled, ModificationEnd::Unresolved] {
            assert!(matches!(
                hold.end_modification(end),
                Err(CoordError::NoModificationOpen)
            ));
        }
        hold.begin_modification(Purpose::Ordinary)
            .expect("refusing the end left the hold unfenced");
        hold.end_modification(ModificationEnd::Settled).unwrap();
        hold.release().unwrap();
        assert!(!second.discover_recovery().unwrap().fenced());
        assert!(second.sample().unwrap().is_settled());
    });
}

#[test]
fn public_abandonment_and_unresolved_work_preserve_recovery_on_every_backend() {
    on_every_contract("coord-contract-abandon", &|factory, backend| {
        let first = opened(factory, backend);
        let second = opened(factory, backend);
        let mut hold = first.acquire(crate::coord::Waiting::Wait).unwrap();
        second.sample().unwrap();
        hold.complete_recovery().unwrap();
        hold.begin_modification(Purpose::Ordinary).unwrap();
        first.abandon();
        assert!(second.discover_recovery().unwrap().holder_died());
        let mut next = second.acquire(crate::coord::Waiting::Wait).unwrap();
        assert!(next.acquired().holder_died());
        assert!(next.acquired().fenced());
        drop(hold);
        assert!(matches!(
            next.begin_modification(Purpose::Ordinary),
            Err(CoordError::RecoveryRequired)
        ));
        next.complete_recovery().unwrap();
        next.begin_modification(Purpose::Ordinary).unwrap();
        next.begin_modification(Purpose::Ordinary).unwrap();
        next.end_modification(ModificationEnd::Unresolved).unwrap();
        assert!(second.discover_recovery().unwrap().fenced());
        next.end_modification(ModificationEnd::Settled).unwrap();
        assert!(!second.sample().unwrap().is_settled());
        next.complete_recovery().unwrap();
        assert!(second.sample().unwrap().is_settled());
    });
}

#[test]
fn public_admission_conversion_and_membership_contract_on_every_backend() {
    on_every_contract("coord-contract-tiers", &|factory, backend| {
        let first = opened(factory, backend);
        let second = opened(factory, backend);
        let mut read = second
            .attach(Access::Read, crate::coord::Waiting::Never)
            .unwrap();
        let token = read.register(b"read member").unwrap();
        assert_eq!(read.register(b"updated member").unwrap(), token);
        let listing = first.list().unwrap();
        assert_eq!(listing.live.len(), 1);
        assert_eq!(listing.live[0].payload, b"updated member");
        let writer = first
            .attach(Access::Write, crate::coord::Waiting::Never)
            .unwrap();
        let safe = writer
            .upgrade(ReaderSafety::Safe, crate::coord::Waiting::Never)
            .unwrap();
        assert!(
            second
                .attach(Access::Read, crate::coord::Waiting::Never)
                .is_ok()
        );
        assert!(matches!(
            second.attach(Access::Write, crate::coord::Waiting::Never),
            Err(CoordError::WouldWait)
        ));
        drop(safe);
        drop(read);
        assert!(first.list().unwrap().live.is_empty());
        let blocker = second
            .attach(Access::Read, crate::coord::Waiting::Never)
            .unwrap();
        let mut conversion = first
            .attach(Access::Write, crate::coord::Waiting::Never)
            .unwrap()
            .begin_conversion()
            .unwrap();
        assert!(conversion.poll_gate().unwrap());
        assert!(
            conversion
                .poll_tiers(ReaderSafety::Unsafe)
                .unwrap()
                .is_none()
        );
        assert!(matches!(
            second.attach(Access::Read, crate::coord::Waiting::Never),
            Err(CoordError::WouldWait)
        ));
        drop(blocker);
        let mut upgrade = conversion
            .poll_tiers(ReaderSafety::Unsafe)
            .unwrap()
            .unwrap();
        assert!(matches!(
            upgrade.register(b"upgrader").unwrap(),
            Registration::Registered(_)
        ));
        assert_eq!(second.list().unwrap().live[0].payload, b"upgrader");
        drop(upgrade);
        assert!(second.list().unwrap().live.is_empty());
        assert!(
            second
                .attach(Access::Write, crate::coord::Waiting::Never)
                .is_ok()
        );
    });
}

#[test]
fn public_notification_contract_on_every_implementation_and_backend() {
    on_every_contract("coord-contract-notice", &|factory, backend| {
        let first = opened(factory, backend);
        let second = opened(factory, backend);
        let mut hold = first.acquire(crate::coord::Waiting::Wait).unwrap();
        hold.complete_recovery().unwrap();
        let before = second.sample().unwrap();
        let (sender, receiver) = mpsc::channel();
        let notice = second
            .notify(
                before,
                Instant::now() + LONG,
                Box::new(move || {
                    let _ = sender.send(());
                }),
            )
            .unwrap();
        hold.begin_modification(Purpose::Ordinary).unwrap();
        recv_timeout(&receiver, LONG).unwrap();
        assert!(!second.sample().unwrap().is_settled());
        assert!(receiver.try_recv().is_err());
        hold.end_modification(ModificationEnd::Settled).unwrap();
        drop(notice);
        let (sender, receiver) = mpsc::channel();
        let deadline = second
            .notify(
                second.sample().unwrap(),
                Instant::now(),
                Box::new(move || {
                    let _ = sender.send(());
                }),
            )
            .unwrap();
        recv_timeout(&receiver, LONG).unwrap();
        drop(deadline);
    });
}

#[test]
fn failed_payload_updates_keep_the_previous_registration_across_implementations() {
    let factories: Vec<Box<dyn CoordinationFactory>> = vec![
        Box::new(FileFactory::new()),
        Box::new(FileFactory::alternate()),
        Box::new(crate::coord::shared::SharedFactory::new()),
    ];
    for factory in factories {
        let mem = MemFs::new();
        mem.create_dir_all(Path::new("/failed-update")).unwrap();
        let gate = crate::FaultGate::closed();
        let policy = FaultPolicy::new()
            .inject_gated(
                crate::FaultOp::Write,
                crate::PathMatcher::predicate(|_| true),
                crate::Fault::short_write(1),
                crate::When::Always,
                gate.clone(),
            )
            .inject_gated(
                crate::FaultOp::PublishNew,
                crate::PathMatcher::predicate(|_| true),
                crate::Fault::io_error(),
                crate::When::Always,
                gate.clone(),
            );
        let fs = Arc::new(FaultyFs::new(mem, policy));
        let participant = factory.open(fs, Path::new("/failed-update")).unwrap();
        let mut attachment = participant
            .attach(Access::Read, crate::coord::Waiting::Never)
            .unwrap();
        let token = attachment.register(b"original payload").unwrap();
        gate.open();
        assert!(attachment.register(b"replacement payload").is_err());
        gate.close();
        let listing = participant.list().unwrap();
        assert_eq!(
            listing.live.len(),
            1,
            "{} lost a live registration after an update failure",
            factory.implementation()
        );
        assert_eq!(listing.live[0].payload, b"original payload");
        assert_eq!(Registration::Registered(listing.live[0].token), token);
    }
}

#[test]
fn public_creation_reservation_contract_on_every_implementation_and_backend() {
    on_every_contract("coord-contract-create", &|factory, backend| {
        let participant = opened(factory, backend);
        let fs = backend.process();
        struct Maker {
            fs: Arc<dyn Vfs>,
            root: PathBuf,
        }
        impl ArtifactMaker for Maker {
            fn make(&mut self, name: &str, inputs: &[u8]) -> crate::coord::CoordResult<()> {
                let path = self.root.join(name);
                self.fs.write(&path, inputs)?;
                self.fs.fsync(&path)?;
                Ok(())
            }

            fn marker(&mut self, _: &str, inputs: &[u8]) -> crate::coord::CoordResult<Vec<u8>> {
                Ok(inputs.to_vec())
            }
        }
        let names = ["data", "marker"];
        let plan = CreationPlan {
            inputs: b"inputs",
            nonce: CreationNonce::from_bytes([1; 16]),
            artifacts: &names,
        };
        assert_eq!(
            participant
                .create(
                    &plan,
                    &mut Maker {
                        fs,
                        root: backend.root()
                    }
                )
                .unwrap(),
            Created::Created
        );
        participant.confirm_created("marker").unwrap();
        assert!(matches!(
            participant.reserve(b"different", CreationNonce::from_bytes([2; 16])),
            Err(CoordError::Reserved)
        ));
    });
}
