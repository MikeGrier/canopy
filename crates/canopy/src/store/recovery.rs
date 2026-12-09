// Copyright (c) Michael Grier.

//! Resolving and recovering (canopy's DESIGN-NOTES.md, "Recovery is a run the caller drives").
//!
//! To *resolve* is to finish the unfinished work a writer left in the store's own data: the
//! transactions of the commit log, which the log alone decides (a prepared one rolls forward, a
//! begun one rolls back, and what each superseded is collected), the nonce claims of operations that
//! died, and the two things replaying the log must come after -- a pending document publication, and
//! the directories whose names were not yet made durable. To *recover* is the general case:
//! resolving, and making the coordination state trusted, which a fence alone does not need and a
//! host restart does. Opening does neither; it reports what it found, and both are the caller's.

use super::coordinated::Coordinated;
use super::surface::CLAIMS_DIR;
use super::*;
use acadia::coord::{CoordError, Waiting};
use std::time::{Duration, Instant};

/// What recovery does, in the order it does it.
///
/// The order is the design's: the store's own pending work and the commit log first, the claims
/// of operations that died next, and the coordination state last -- the count and the trusted state
/// published together, and the fence cleared as the very last act -- so that a stop or a death at
/// any step leaves the fence set and the next recovery starts from what the commit log says.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[non_exhaustive]
pub enum RecoveryPhase {
    /// Syncing the parent of each directory an earlier open may have created without making its
    /// name durable, then emptying the durable record of them.
    DirectorySyncDebt,
    /// Finishing the document publication a failed write left pending.
    Publication,
    /// Settling each transaction of the commit log: rolling a prepared one forward through its
    /// swaps and its end record, and a begun one back by sweeping its staging.
    Transactions,
    /// Collecting what each transaction superseded, which waits until every one is settled.
    Collection,
    /// Releasing the nonce claims of operations that died.
    Claims,
    /// Resuming caller-supplied migration units after interrupted journal work has settled.
    UpgradeBody,
    /// Publishing the even count and the trusted state, and clearing the fence last.
    Completion,
}

/// Where a [`Recovery`] is, as of its last step.
///
/// The directory record is one unit because it does not durably name per-directory progress. Every
/// other unit is one transaction, one pending publication, the settled log's collection, one claim
/// release, one upgrade unit or completion. The known total is measured from durable state at each
/// acquisition, and [`total_grew`](RecoveryProgress::total_grew) reports newly discovered work.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct RecoveryProgress {
    phase: RecoveryPhase,
    unit_phase: Option<RecoveryPhase>,
    done: u64,
    known: u64,
    total_grew: bool,
    finished: bool,
}

/// The result of one bounded recovery acquisition.
#[derive(Debug)]
#[must_use = "a timed-out step may be retried; a progressed step carries an independent stamp result"]
pub enum RecoveryStep {
    /// Exclusion was acquired and the step either did one unit or declared the run finished.
    Progress(WriteOutcome<RecoveryProgress>),
    /// The deadline passed before exclusion was acquired; the run did not change.
    TimedOut,
}

impl RecoveryStep {
    /// Returns the progressed outcome, or `None` when the step timed out.
    pub fn into_progress(self) -> Option<WriteOutcome<RecoveryProgress>> {
        match self {
            RecoveryStep::Progress(outcome) => Some(outcome),
            RecoveryStep::TimedOut => None,
        }
    }

    /// Returns whether the acquisition reached its deadline without changing the run.
    #[must_use]
    pub const fn timed_out(&self) -> bool {
        matches!(self, RecoveryStep::TimedOut)
    }

    /// Returns the progressed outcome when the caller supplied no timeout.
    ///
    /// # Panics
    ///
    /// Panics if a bounded acquisition timed out.
    pub fn expect_progress(self) -> WriteOutcome<RecoveryProgress> {
        self.into_progress()
            .expect("an unbounded recovery step timed out")
    }
}

impl RecoveryProgress {
    /// The phase the next step belongs to, or completion once the run has finished.
    ///
    /// A run reads nothing until its first step, so before then this is completion although the
    /// run has not finished. It is chosen from durable state when the last step ended; the next
    /// step chooses again, so another recoverer's work in between can change it.
    #[must_use]
    pub const fn phase(&self) -> RecoveryPhase {
        self.phase
    }

    /// The phase of the unit the step that reported this ran, or `None` when that step ran no
    /// unit: before the first step, and for a step that found no work left.
    #[must_use]
    pub const fn unit_phase(&self) -> Option<RecoveryPhase> {
        self.unit_phase
    }

    /// Units of work done so far.
    #[must_use]
    pub const fn done(&self) -> u64 {
        self.done
    }

    /// Units of work known so far, those done included.
    #[must_use]
    pub const fn known(&self) -> u64 {
        self.known
    }

    /// Whether the known total grew in the step that reported this.
    #[must_use]
    pub const fn total_grew(&self) -> bool {
        self.total_grew
    }

    /// Whether recovery has completed: the count is published, the state trusted and the fence
    /// cleared.
    #[must_use]
    pub const fn finished(&self) -> bool {
        self.finished
    }
}

/// Whether recovery is required, and why, and whether writers left work to resolve.
///
/// It reports abandoned work and never work in progress: a live writer's transaction is not
/// reported, and a recovery that has not finished is, since the fence stays set until it does.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct RecoveryNeed {
    fenced: bool,
    state_untrusted: bool,
    holder_died: bool,
    unresolved_work: Option<bool>,
}

impl RecoveryNeed {
    pub(super) fn set_unresolved_work(&mut self, work: Option<bool>) {
        self.unresolved_work = work;
    }

    pub(super) fn observed(need: acadia::coord::RecoveryNeed) -> Self {
        Self {
            fenced: need.fenced(),
            state_untrusted: need.untrusted().is_some(),
            holder_died: need.holder_died(),
            unresolved_work: None,
        }
    }

    /// Whether recovery is required, for any reason.
    #[must_use]
    pub const fn required(&self) -> bool {
        self.fenced || self.state_untrusted || self.holder_died
    }

    /// Whether the fence is set: a transaction failed unresolved, a writer died holding exclusion
    /// and another acquired it, or a recovery began and has not finished.
    #[must_use]
    pub const fn fenced(&self) -> bool {
        self.fenced
    }

    /// Whether the coordination state cannot be vouched for: it was never made trusted by a
    /// recovery, or the host has restarted since.
    #[must_use]
    pub const fn state_untrusted(&self) -> bool {
        self.state_untrusted
    }

    /// Whether a writer died holding exclusion: nobody has acquired it since, or, as
    /// [`open`](Store::open) reports it, the acquisition that opened this handle was the first.
    #[must_use]
    pub const fn holder_died(&self) -> bool {
        self.holder_died
    }

    /// Whether writers left work on the store root's work list for [`resolve`](Store::resolve) --
    /// directories whose names are not yet durable, a pending document publication, records in the
    /// commit log, or nonce claims -- or `None` when this handle cannot tell work left behind from a
    /// live operation's: exclusion was occupied during the observation.
    ///
    /// Work left behind does not by itself require recovery: a write settles a pending publication
    /// and the directory names before it acts, and a claim refuses only its own nonce.
    #[must_use]
    pub const fn unresolved_work(&self) -> Option<bool> {
        self.unresolved_work
    }
}

type RecoveryUnit<'callback> =
    dyn FnMut(&super::MigrationUnit<'_>) -> Result<(), StoreError> + 'callback;

/// A recovery of one store, run a step at a time.
///
/// Every step chooses bounded, idempotent work from what is durable, so a run that is dropped
/// part-way leaves no progress a later step depends on. A later run -- from this process or, after
/// a death, another -- chooses the same next unit from the same durable state. Dropping a run
/// changes no state of the handle: it still needs recovery until one reaches its last step. A
/// step whose unit fails ends the store instance instead: see [`Recovery::step`].
pub struct Recovery {
    store: Store,
    done: u64,
    known: u64,
    grew: bool,
    phase: RecoveryPhase,
    unit_phase: Option<RecoveryPhase>,
    finished: bool,
}

struct RecoveryPlan {
    phase: RecoveryPhase,
    remaining: u64,
    directories: Vec<PathBuf>,
    directory_record: bool,
    records: Vec<LogRecord>,
}

impl RecoveryPlan {
    fn finished(&self) -> bool {
        self.remaining == 0
    }
}

/// Makes the modifications a step begins recovery's, which a state that requires recovery does
/// not refuse, and ordinary again when the step ends.
struct RecoveringScope<'a>(&'a Coordinated, bool);

impl<'a> RecoveringScope<'a> {
    fn enter(coordination: &'a Coordinated) -> Self {
        let previous = coordination.is_recovering();
        coordination.set_recovering(true);
        RecoveringScope(coordination, previous)
    }
}

impl Drop for RecoveringScope<'_> {
    fn drop(&mut self) {
        self.0.set_recovering(self.1);
    }
}

/// Ends the store instance when a recovery unit fails or panics while it holds exclusion, the
/// signed-off clean stop (DESIGN-NOTES "An I/O error inside a recovery unit ends the
/// instance"): disarmed when the unit's step returns normally.
struct EndsInstanceOnFailure<'a> {
    store: &'a Store,
    armed: bool,
}

impl<'a> EndsInstanceOnFailure<'a> {
    fn armed(store: &'a Store) -> Self {
        EndsInstanceOnFailure { store, armed: true }
    }

    fn disarm(&mut self) {
        self.armed = false;
    }
}

impl Drop for EndsInstanceOnFailure<'_> {
    fn drop(&mut self) {
        if self.armed {
            tracing::warn!(target: "canopy::recovery", event = "instance_stopped",
                root = ?self.store.root,
                "a recovery unit failed; this store instance refuses writes and recovery from now on");
            self.store.writer.mark_stopped();
        }
    }
}

impl Recovery {
    fn begin(store: &Store) -> Result<Recovery, StoreError> {
        store.refuse_if_read_only()?;
        Ok(Recovery {
            store: store.clone(),
            done: 0,
            known: 0,
            grew: false,
            phase: RecoveryPhase::Completion,
            unit_phase: None,
            finished: false,
        })
    }

    /// Where the run is as of its last step.
    #[must_use]
    pub fn progress(&self) -> RecoveryProgress {
        RecoveryProgress {
            phase: self.phase,
            unit_phase: self.unit_phase,
            done: self.done,
            known: self.known,
            total_grew: self.grew,
            finished: self.finished,
        }
    }

    /// Does one unit of work, or declares the run finished when its next acquisition finds neither
    /// recovery required nor unresolved work.
    ///
    /// `timeout` bounds the wait for writer exclusion. `None` waits without bound, and
    /// `Some(Duration::ZERO)` acquires only when exclusion is immediately available. A timed-out
    /// acquisition returns [`RecoveryStep::TimedOut`] and changes neither this run nor the store.
    /// A step on a finished run does nothing. A progressed step carries an independent stamp
    /// result in [`WriteOutcome`].
    ///
    /// A step whose unit fails -- an I/O error, or a panic, while it holds exclusion -- ends this
    /// store instance: exclusion is released with the fence still set, and every handle of the
    /// instance refuses writes and recovery steps from then on with
    /// [`StoreError::InstanceStopped`]. What the unit made durable stays; a newly opened instance
    /// recovers from it.
    ///
    /// # Errors
    ///
    /// The failure of the step's own work, after which the instance has stopped;
    /// [`StoreError::InstanceStopped`] once it has; and [`StoreError::UpgradeBodyRequired`] when
    /// the next unit is an upgrade body and no unit was supplied, which leaves the instance usable.
    pub fn step(&mut self, timeout: Option<Duration>) -> Result<RecoveryStep, StoreError> {
        self.step_with_unit(timeout, None)
    }

    /// Supplies the idempotent unit required when recovery reaches an interrupted upgrade body,
    /// with the same bounded acquisition and outcome semantics as [`Recovery::step`].
    pub fn step_upgrade(
        &mut self,
        timeout: Option<Duration>,
        mut unit: impl FnMut(&super::MigrationUnit<'_>) -> Result<(), StoreError>,
    ) -> Result<RecoveryStep, StoreError> {
        self.store.refuse_unit_control()?;
        self.step_with_unit(timeout, Some(&mut unit))
    }

    fn step_with_unit(
        &mut self,
        timeout: Option<Duration>,
        unit: Option<&mut RecoveryUnit<'_>>,
    ) -> Result<RecoveryStep, StoreError> {
        let store = self.store.clone();
        let _lease = store.operation_lease()?;
        if self.finished {
            self.unit_phase = None;
            return Ok(RecoveryStep::Progress(WriteOutcome::new(
                self.progress(),
                Ok(()),
            )));
        }
        let waiting = match timeout {
            Some(duration) => {
                let Some(deadline) = Instant::now().checked_add(duration) else {
                    return Ok(RecoveryStep::TimedOut);
                };
                Waiting::Until(deadline)
            }
            None => Waiting::Wait,
        };
        let _writer = match store.enter_exclusion_waiting(waiting) {
            Ok(writer) => writer,
            Err(StoreError::Coordination(CoordError::TimedOut)) => {
                return Ok(RecoveryStep::TimedOut);
            }
            Err(error) => return Err(error),
        };
        // Declared after the writer guard so that, dropped first, it ends the instance before
        // exclusion is released and no other thread of this instance can enter in between.
        let mut ending = EndsInstanceOnFailure::armed(&store);
        let result = self.unit_under_exclusion(&store, unit);
        // Being asked for an upgrade unit the caller did not supply is a refusal of the call,
        // not a failure of the unit's work, and leaves the instance usable.
        if matches!(result, Ok(_) | Err(StoreError::UpgradeBodyRequired { .. })) {
            ending.disarm();
        }
        result
    }

    fn unit_under_exclusion(
        &mut self,
        store: &Store,
        mut unit: Option<&mut RecoveryUnit<'_>>,
    ) -> Result<RecoveryStep, StoreError> {
        let unresolved_work = store.has_unresolved_work()?;
        let coordination_untrusted = !store.coordination.state_was_vouched();
        self.unit_phase = None;
        if !store.writer.is_unresolved() && (unresolved_work || coordination_untrusted) {
            let _recovering = RecoveringScope::enter(&store.coordination);
            store.coordination.begin(&store.root)?;
            store.coordination.fence_modification()?;
            store.writer.mark_unresolved();
        }
        if !store.writer.is_unresolved() && !unresolved_work && !coordination_untrusted {
            self.finish_without_work();
            return Ok(RecoveryStep::Progress(
                store.stamped(self.progress(), false),
            ));
        }
        let plan = self.plan()?;
        self.phase = plan.phase;
        self.finished = plan.finished();
        if self.finished {
            self.known = self.done;
            self.grew = false;
            return Ok(RecoveryStep::Progress(
                store.stamped(self.progress(), false),
            ));
        }
        let changed;
        let known_before = self.known;
        self.grew = false;
        {
            let _recovering = RecoveringScope::enter(&store.coordination);
            if plan.phase == RecoveryPhase::UpgradeBody {
                let callback = unit
                    .as_mut()
                    .ok_or_else(|| StoreError::UpgradeBodyRequired {
                        root: store.root.clone(),
                    })?;
                let outcome = store.run_upgrade_unit(|context| callback(context), true)?;
                self.done += 1;
                self.unit_phase = Some(RecoveryPhase::UpgradeBody);
                let next = self.plan()?;
                self.phase = next.phase;
                self.known = self.known.max(self.done + next.remaining);
                self.finished = next.finished();
                self.grew = self.known > known_before;
                return Ok(RecoveryStep::Progress(WriteOutcome::new(
                    self.progress(),
                    outcome.agent_stamp,
                )));
            }
            let unit_phase = plan.phase;
            changed = self.run_unit(store, plan)?;
            self.done += 1;
            self.unit_phase = Some(unit_phase);
        }
        let next = self.plan()?;
        self.phase = next.phase;
        self.known = self.known.max(self.done + next.remaining);
        self.finished = next.finished();
        self.grew = self.known > known_before;
        Ok(RecoveryStep::Progress(
            store.stamped(self.progress(), changed),
        ))
    }

    fn finish_without_work(&mut self) {
        self.phase = RecoveryPhase::Completion;
        self.known = self.done;
        self.grew = false;
        self.finished = true;
    }

    /// Chooses the first phase with durable work and counts all work visible now.
    fn plan(&self) -> Result<RecoveryPlan, StoreError> {
        let (directories, directory_record) = self.store.unsynced_dirs_to_discharge()?;
        let directory_units = u64::from(!directories.is_empty() || directory_record);
        let publication_units = u64::from(self.store.publication_pending()?);
        let records = self.store.commit_log().read()?;
        let transactions = group_by_transaction(&records);
        let mut unsettled = 0;
        for transaction in &transactions {
            if !transaction.ended {
                unsettled += 1;
            }
        }
        let collection_units = u64::from(!records.is_empty());
        let claim_units = u64::from(self.store.claims_left()?);
        let upgrade_units = self.store.upgrade_units_remaining()?;
        let completion_units = u64::from(
            self.store.writer.is_unresolved()
                || self
                    .store
                    .vfs
                    .exists(&self.store.root.join(super::UPGRADE_INTENT_NAME))?
                || Store::read_genesis(&self.store.vfs, &self.store.root)?
                    .metadata
                    .transition
                    .is_some(),
        );
        let remaining = directory_units
            + publication_units
            + unsettled
            + collection_units
            + claim_units
            + upgrade_units
            + completion_units;
        let phase = if directory_units != 0 {
            RecoveryPhase::DirectorySyncDebt
        } else if publication_units != 0 {
            RecoveryPhase::Publication
        } else if unsettled != 0 {
            RecoveryPhase::Transactions
        } else if collection_units != 0 {
            RecoveryPhase::Collection
        } else if claim_units != 0 {
            RecoveryPhase::Claims
        } else if upgrade_units != 0 {
            RecoveryPhase::UpgradeBody
        } else {
            RecoveryPhase::Completion
        };
        Ok(RecoveryPlan {
            phase,
            remaining,
            directories,
            directory_record,
            records,
        })
    }

    fn run_unit(&mut self, store: &Store, plan: RecoveryPlan) -> Result<bool, StoreError> {
        match plan.phase {
            RecoveryPhase::DirectorySyncDebt => {
                for dir in plan.directories.iter().rev() {
                    store.sync_parent_of(dir)?;
                }
                if plan.directory_record {
                    store.empty_dir_record()?;
                }
                Ok(true)
            }
            RecoveryPhase::Publication => store.settle_publication(),
            RecoveryPhase::Transactions => {
                let txns = group_by_transaction(&plan.records);
                let mut selected = None;
                for transaction in &txns {
                    if !transaction.ended {
                        selected = Some(transaction);
                        break;
                    }
                }
                let txn = selected.expect("a transaction unit has unsettled durable staging");
                store.settle_transaction(txn)?;
                Ok(true)
            }
            RecoveryPhase::Collection => {
                for transaction in group_by_transaction(&plan.records) {
                    store.collect_transaction(&transaction)?;
                }
                store.commit_log().reset()?;
                Ok(true)
            }
            RecoveryPhase::Claims => {
                let changed = store.claims_left()?;
                store.release_stale_claims()?;
                Ok(changed)
            }
            RecoveryPhase::Completion => {
                let changed = store.finish_schema_transition()? || store.writer.is_unresolved();
                if store.writer.is_unresolved() {
                    store.coordination.complete_recovery()?;
                    store.writer.clear_unresolved();
                }
                Ok(changed)
            }
            RecoveryPhase::UpgradeBody => Err(StoreError::UpgradeBodyRequired {
                root: store.root.clone(),
            }),
        }
    }
}

impl Store {
    /// Resolves what writers left on the store root's work list, and, when the coordination state
    /// was vouched for and so a fence was all that required recovery, completes it -- publishes the
    /// even count and clears the fence -- which is the one part of recovery that follows from
    /// resolving alone.
    ///
    /// The directory names come first and the publication next, then the log, which is emptied once
    /// every transaction in it is settled and collected, then the claims: a
    /// write that creates a directory empties the durable record of names not yet synced, and an
    /// operation that acts on the namespace settles a pending publication before it acts, since a
    /// replay over a document whose replicas a failed write left disagreeing would strand its vote.
    /// Every claim found is released, which is sound because this handle's writer gate excludes its
    /// own operations and coordination exclusion every other writer.
    ///
    /// Anything else a recovery does is left to [`recover`](Store::recover): a store whose state
    /// cannot be vouched for stays needing it. A store with nothing to resolve is left as it was.
    ///
    /// # Errors
    ///
    /// [`StoreError::ReadOnly`] for a handle opened only to read, and the failure of the work, which
    /// a later call does again.
    pub fn resolve(&self) -> Result<WriteOutcome<()>, StoreError> {
        self.refuse_unit_control()?;
        let _lease = self.operation_lease()?;
        self.refuse_if_read_only()?;
        let _writer = self.enter_exclusion()?;
        let changed = self.has_unresolved_work()?
            || (self.writer.is_unresolved() && self.coordination.state_was_vouched());
        {
            let _writer = self.writer.enter();
            let _recovering = RecoveringScope::enter(&self.coordination);
            self.resolve_data_work()?;
            self.finish_schema_transition()?;
        }
        if self.writer.is_unresolved() && self.coordination.state_was_vouched() {
            self.coordination.complete_recovery()?;
            self.writer.clear_unresolved();
        }
        Ok(self.stamped((), changed))
    }

    fn claims_left(&self) -> Result<bool, StoreError> {
        match self.vfs.read_dir(&self.root.join(CLAIMS_DIR)) {
            Ok(entries) => Ok(!entries.is_empty()),
            Err(error) if error.kind() == VfsErrorKind::NotFound => Ok(false),
            Err(error) => Err(error.into()),
        }
    }

    pub(crate) fn resolve_data_work(&self) -> Result<(), StoreError> {
        let (dirs, record) = self.unsynced_dirs_to_discharge()?;
        for dir in dirs.iter().rev() {
            self.sync_parent_of(dir)?;
        }
        if record {
            self.empty_dir_record()?;
        }
        self.settle_publication()?;
        let records = self.commit_log().read()?;
        let txns = group_by_transaction(&records);
        for txn in &txns {
            self.settle_transaction(txn)?;
        }
        for txn in &txns {
            self.collect_transaction(txn)?;
        }
        let _ = self.commit_log().reset();
        self.release_stale_claims()?;
        Ok(())
    }

    /// Whether recovery is required, and why, as one observation of the coordination state that
    /// changes nothing, so any handle -- one opened only to read included -- may ask.
    ///
    /// The observation is consistent: it reads the fence, the restart state and the ownership
    /// record while no writer can come between the readings, or reports from the fence and the
    /// restart state alone when a writer holds exclusion, so a live writer's transaction is never
    /// reported as abandoned while its holder acquires or releases. The work list is read inside
    /// that same observation only when exclusion is free, for read-only handles too.
    ///
    /// # Errors
    ///
    /// [`StoreError::Coordination`] if the coordination state cannot be observed, and the failure
    /// to read the work list.
    pub fn recovery_need(&self) -> Result<RecoveryNeed, StoreError> {
        let _lease = self.operation_lease()?;
        let mut work = None;
        let need = self.coordination.discover_with(&mut || {
            work = Some(Self::root_has_unresolved_work(&self.vfs, &self.root));
        })?;
        let unresolved_work = work.transpose()?;
        Ok(RecoveryNeed {
            fenced: need.fenced(),
            state_untrusted: need.untrusted().is_some(),
            holder_died: need.holder_died(),
            unresolved_work,
        })
    }

    /// What acquiring writer exclusion found when this handle was opened, with the work list as it
    /// stands: what [`open`](Store::open) reports.
    pub(super) fn found_on_opening(&self) -> Result<RecoveryNeed, StoreError> {
        self.recovery_need()
    }

    /// Whether the root's work list holds anything for [`resolve`](Store::resolve). It only reads:
    /// the directories this process remembers stay remembered.
    fn has_unresolved_work(&self) -> Result<bool, StoreError> {
        let remembered = !self
            .unsynced_dirs
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .dirs
            .is_empty();
        Ok(remembered || Self::root_has_unresolved_work(&self.vfs, &self.root)?)
    }

    pub(super) fn root_has_unresolved_work(
        vfs: &Arc<dyn Vfs>,
        root: &Path,
    ) -> Result<bool, StoreError> {
        let holds = |name: &str| -> Result<bool, StoreError> {
            match vfs.read(&root.join(name)) {
                Ok(bytes) => Ok(!bytes.is_empty()),
                Err(error) if error.kind() == VfsErrorKind::NotFound => Ok(false),
                Err(error) => Err(StoreError::Vfs(error)),
            }
        };
        let claims = match vfs.read_dir(&root.join(CLAIMS_DIR)) {
            Ok(entries) => !entries.is_empty(),
            Err(error) if error.kind() == VfsErrorKind::NotFound => false,
            Err(error) => return Err(StoreError::Vfs(error)),
        };
        Ok(claims
            || holds(DIR_SYNC_DEBT_NAME)?
            || holds(PUBLICATION_RECORD_NAME)?
            || !CommitLog::new(Arc::clone(vfs), root).read()?.is_empty()
            || vfs.exists(&root.join(super::UPGRADE_INTENT_NAME))?
            || Self::read_genesis(vfs, root)?.metadata.transition.is_some())
    }

    /// Begins a recovery of this store, to be run a step at a time with [`Recovery::step`].
    ///
    /// Construction reads and changes nothing. Each unit acquires and releases exclusion and
    /// re-reads durable state; no hold remains across caller calls.
    ///
    /// # Errors
    ///
    /// [`StoreError::ReadOnly`] for a handle opened only to read, and
    /// [`StoreError::InstanceStopped`] once a failed recovery unit has ended this instance.
    pub fn recovery(&self) -> Result<Recovery, StoreError> {
        self.refuse_unit_control()?;
        let _lease = self.operation_lease()?;
        self.refuse_if_stopped()?;
        Recovery::begin(self)
    }

    /// Recovers the store, running every step to the end.
    ///
    /// A store that needs none is left as it was found. A store with only unresolved data work
    /// recovers that work without requiring an untrusted coordination state.
    ///
    /// # Errors
    ///
    /// The failure of a step, which ends this instance as [`Recovery::step`] describes: a newly
    /// opened instance resumes the recovery from what the failed step left durable.
    pub fn recover(&self) -> Result<WriteOutcome<()>, StoreError> {
        let _lease = self.operation_lease()?;
        let mut stamp = Ok(());
        let mut run = self.recovery()?;
        while !run.progress().finished() {
            let outcome = run.step(None)?.expect_progress();
            if stamp.is_ok() {
                stamp = outcome.agent_stamp;
            }
        }
        Ok(WriteOutcome::new((), stamp))
    }
}
