// Copyright (c) Michael Grier.

use std::sync::Arc;

use acadia::coord::Coordination;
use acadia::{MemFs, Vfs};
use serde_json::{Map, Value};

use super::super::coordination::{process::Class as Contract, projection as contract};
use super::super::corpus::Trace;
use super::super::pointer_publication::class::Class as Document;
use super::action::{self, Action};
use super::process::{
    self, Class, Command, Implementation, PlannedEffect, PlannedNodeRemoval, PlannedPrecondition,
    PlannedSwap, Process, Reply,
};
use super::projection::{self, World};
use crate::Store;

#[derive(Debug)]
pub(super) struct Departure {
    pub(super) step: usize,
    pub(super) detail: String,
}

fn checkpoint(action: &Action, implementation: Implementation) -> Option<Class> {
    match action.name {
        "DirectoryIntentAppend" => return Some(Class::DirectoryIntentAppend),
        "DirectoryIntentTorn" => return Some(Class::DirectoryIntentAppend),
        "DirectoryIntentSync" => return Some(Class::DirectoryClearSync),
        "DirectoryCreate" => return Some(Class::DirectoryCreate),
        "DirectoryRename" | "DirectoryResync" | "DirectorySync" | "NodeSync" => {
            return Some(Class::DirectorySync);
        }
        "RecEnd" => return Some(Class::Document(Document::LogAppend)),
        "NodeRen" => return Some(Class::NodeRemove(action.replica.saturating_sub(1))),
        "DirectoryClear" => return Some(Class::DirectoryClear),
        "DirectoryClearSync" => return Some(Class::DirectoryClearSync),
        _ => {}
    }
    let replica = action.replica.saturating_sub(1);
    let contract = match action.name {
        "TakeGateS" => Some(Contract::Gate),
        "TakeReaderS" => Some(if implementation == Implementation::File {
            Contract::Tiers
        } else {
            Contract::ReaderTier
        }),
        "TakeWriterS" => Some(if implementation == Implementation::File {
            Contract::Tiers
        } else {
            Contract::WriterTier
        }),
        "Lock" => Some(Contract::Exclusion),
        "SetFence" => Some(Contract::Fence),
        "Record" => Some(Contract::Record),
        "Reject" | "EndOpen" | "EndClose" | "OpenFails" | "CloseFails" | "RecCount" => {
            Some(Contract::Count)
        }
        "RecClear" => Some(Contract::ClearFence),
        "Release" => Some(Contract::ClearRecord),
        _ => None,
    };
    if let Some(class) = contract {
        return Some(Class::Contract(class));
    }
    let document = match action.name {
        "IngRen" => Document::BlobRename(replica),
        "IngSync" | "CollFsync" | "RvCollFsync" | "RbCollFsync" => Document::BlobSync(replica),
        "RecWrite" => Document::RecordAppend,
        "RecSync" | "RecClrSync" | "RvClrSync" => Document::RecordSync,
        "RecClr" | "RvClr" => Document::RecordTruncate,
        "RvRecSync" => Document::RecordLook,
        "PtrRen" | "RvRen" | "RsRen" | "TxRen" | "PointerRepairRename" => {
            Document::PtrRename(replica)
        }
        "PtrSync" | "RvSync" | "RsSync" | "TxSync" | "CollSync" | "RvCollSync" | "RbCollSync"
        | "PointerRepairSync" => Document::PtrSync(replica),
        "PointerRepairRead" => Document::PtrRead,
        "BlobRepairRead" => Document::BlobRead(replica),
        "BlobRepairRename" => Document::BlobRename(replica),
        "BlobRepairSync" => Document::BlobSync(replica),
        "CollRead" | "RvCollRead" | "RbCollRead" => Document::PtrRead,
        "CollRem" | "RvCollRem" | "RbCollRem" => Document::BlobList(replica),
        "Begin" | "Prepare" | "End" => Document::LogAppend,
        "Quiesce" | "RecReset" | "RollbackBeforePrepare" => Document::LogTruncate,
        _ => return None,
    };
    Some(Class::Document(document))
}

pub(super) fn replay(trace: &Trace, implementation: Implementation) -> Result<(), Departure> {
    let mut replay =
        Replay::start(trace, implementation).map_err(|detail| Departure { step: 0, detail })?;
    for index in 0..trace.steps.len() {
        replay.step(index).map_err(|detail| Departure {
            step: index,
            detail,
        })?;
    }
    Ok(())
}

fn phase_checkpoint(phase: &str, replica: usize, implementation: Implementation) -> Option<Class> {
    let name = match phase {
        "ingRen" => "IngRen",
        "ingSync" => "IngSync",
        "recWrite" => "RecWrite",
        "recSync" => "RecSync",
        "ptrRen" => "PtrRen",
        "ptrSync" => "PtrSync",
        "recClr" => "RecClr",
        "recClrSync" => "RecClrSync",
        "collRead" => "CollRead",
        "collSync" => "CollSync",
        "collRem" => "CollRem",
        "collFsync" => "CollFsync",
        "rvRecSync" => "RvRecSync",
        "rvRen" => "RvRen",
        "rvSync" => "RvSync",
        "rvClr" => "RvClr",
        "rvClrSync" => "RvClrSync",
        "rvCollRead" => "RvCollRead",
        "rvCollSync" => "RvCollSync",
        "rvCollRem" => "RvCollRem",
        "rvCollFsync" => "RvCollFsync",
        "rbCollRead" => "RbCollRead",
        "rbCollSync" => "RbCollSync",
        "rbCollRem" => "RbCollRem",
        "rbCollFsync" => "RbCollFsync",
        "staged" => "Prepare",
        "ptrRepairRead" => "PointerRepairRead",
        "ptrRepairRen" => "PointerRepairRename",
        "ptrRepairSync" => "PointerRepairSync",
        "blobRepairRead" => "BlobRepairRead",
        "blobRepairRen" => "BlobRepairRename",
        "blobRepairSync" => "BlobRepairSync",
        "txRen" => "TxRen",
        "txSync" => "TxSync",
        "rsRen" => "RsRen",
        "rsSync" => "RsSync",
        "dirAppend" | "dirAppendRepair" => "DirectoryIntentAppend",
        "dirAppendSync" => "DirectoryIntentSync",
        "dirCreate" => "DirectoryCreate",
        "dirRename" => "DirectoryRename",
        "dirResync" => "DirectoryResync",
        "nodeRen" => "NodeRen",
        "nodeSync" => "NodeSync",
        "nodeDone" => "End",
        "dirSync" => "DirectorySync",
        "dirClear" => "DirectoryClear",
        "dirClearSync" => "DirectoryClearSync",
        _ => return None,
    };
    checkpoint(
        &Action {
            name,
            actor: None,
            document: 0,
            replica,
        },
        implementation,
    )
}

struct Replay<'trace> {
    trace: &'trace Trace,
    actions: Vec<Action>,
    implementation: Implementation,
    world: Arc<World>,
    mem: Arc<MemFs>,
    keeper: Option<Store>,
    observer_process: Arc<MemFs>,
    observer: Box<dyn Coordination>,
    processes: Vec<Option<Process>>,
    seen: contract::Projection,
}

impl<'trace> Replay<'trace> {
    fn checkpoint(&self, index: usize) -> Option<Class> {
        let action = &self.actions[index];
        if matches!(action.name, "RecoveryBegin" | "RecoveryStep") {
            return Some(self.recovery_checkpoint(&self.trace.states[index + 1]));
        }
        if action.name == "RecoveryUnitEnd" {
            let state = &self.trace.states[index];
            let actor = action.actor?;
            if state["pc"][actor - 1] == "recReset" && state["log"] == "empty" {
                return Some(Class::Contract(Contract::Count));
            }
        }
        if matches!(action.name, "ReportedRepair" | "ReportedRepairFails") {
            let state = &self.trace.states[index];
            let version = state["wkeep"][0].as_u64()?;
            let blobs = state["blobLive"][action.document - 1].as_array()?;
            return blobs
                .iter()
                .position(|replica| {
                    !replica
                        .as_array()
                        .is_some_and(|versions| versions.iter().any(|value| value == version))
                })
                .map(|replica| Class::Document(Document::BlobRename(replica)))
                .or_else(|| {
                    (action.name == "ReportedRepairFails")
                        .then_some(Class::Contract(Contract::Count))
                });
        }
        if matches!(action.name, "ScrubVisit" | "ScrubFails") {
            let state = &self.trace.states[index];
            let document = action.document.saturating_sub(1);
            let pointers = state["ptrLive"][document].as_array()?;
            if let Some(replica) = pointers.iter().position(|value| value.as_i64() == Some(-1)) {
                return Some(Class::Document(Document::PtrRename(replica)));
            }
            let version = pointers[0].as_u64()?;
            let blobs = state["blobLive"][document].as_array()?;
            return blobs
                .iter()
                .position(|replica| {
                    !replica
                        .as_array()
                        .is_some_and(|versions| versions.iter().any(|value| value == version))
                })
                .map(|replica| Class::Document(Document::BlobRename(replica)))
                .or_else(|| {
                    (action.name == "ScrubFails").then_some(Class::Contract(Contract::Count))
                });
        }
        if action.name != "TxRen" {
            return checkpoint(action, self.implementation);
        }
        let state = &self.trace.states[index];
        let position = state["txnDoc"].as_u64().unwrap_or_default() as usize;
        let removed = state["prep"]
            .as_array()
            .and_then(|swaps| swaps.get(position.saturating_sub(1)))
            .and_then(|swap| swap.get("effect"))
            .and_then(|effect| effect.as_str())
            == Some("remove");
        if removed {
            Some(Class::Document(Document::PtrRemove(
                action.replica.saturating_sub(1),
            )))
        } else {
            checkpoint(action, self.implementation)
        }
    }

    fn start(trace: &'trace Trace, implementation: Implementation) -> Result<Self, String> {
        let world = Arc::new(World::of(trace));
        let (mem, keeper) = super::tests::initialized_with(&world, implementation);
        world.seed_directory_debt(&mem);
        let observer_process = Arc::new(mem.another_process());
        let observer = process::factory(implementation, None)
            .open(observer_process.clone(), &world.root)
            .map_err(|error| error.to_string())?;
        let seen = contract::observe(&mem, implementation, observer.as_ref());
        let initial = contract::model(&trace.states[0]);
        if let Some(error) = contract::differ(&initial, &initial, &seen, &seen) {
            return Err(error);
        }
        if projection::observe(&world, &mem)? != projection::model(&world, &trace.states[0]) {
            return Err("the initial documents differ from the model".to_owned());
        }
        let actions = trace
            .states
            .windows(2)
            .map(|states| action::infer(&states[0], &states[1]))
            .collect::<Result<Vec<_>, _>>()?;
        let participants = trace.states[0]["pc"]
            .as_array()
            .ok_or("pc is not a sequence")?
            .len();
        Ok(Self {
            trace,
            actions,
            implementation,
            world,
            mem,
            keeper: Some(keeper),
            observer_process,
            observer,
            processes: (0..participants).map(|_| None).collect(),
            seen,
        })
    }

    fn process(&self, actor: usize) -> Result<&Process, String> {
        self.processes[actor - 1]
            .as_ref()
            .ok_or_else(|| format!("participant {actor} has no process"))
    }

    fn check_before(&self, index: usize) -> Result<(), String> {
        let expected = projection::model(&self.world, &self.trace.states[index]);
        let observed = projection::observe(&self.world, &self.mem)?;
        if observed != expected {
            let paused = self
                .processes
                .iter()
                .map(|process| process.as_ref().and_then(Process::paused))
                .collect::<Vec<_>>();
            return Err(format!(
                "before {}: {observed:?}, expected {expected:?}; paused {paused:?}",
                self.actions[index].name
            ));
        }
        let expected = contract::model(&self.trace.states[index]);
        let observed = contract::observe(&self.mem, self.implementation, self.observer.as_ref());
        if let Some(error) = contract::differ(&expected, &expected, &self.seen, &observed) {
            return Err(error);
        }
        Ok(())
    }

    fn check_after(&mut self, index: usize) -> Result<(), String> {
        let expected = projection::model(&self.world, &self.trace.states[index + 1]);
        let observed = projection::observe(&self.world, &self.mem)?;
        if observed != expected {
            let record = self.world.directory_record();
            let live_debt = self.mem.read(&record).unwrap_or_default();
            let durable = self.mem.fork().simulate_restart();
            let durable_debt = durable.read(&record).unwrap_or_default();
            let paused = self
                .processes
                .iter()
                .map(|process| process.as_ref().and_then(Process::paused))
                .collect::<Vec<_>>();
            return Err(format!(
                "after {}: {observed:?}, expected {expected:?}; paused {paused:?}; live debt {:?}, durable debt {:?}",
                self.actions[index].name,
                String::from_utf8_lossy(&live_debt),
                String::from_utf8_lossy(&durable_debt)
            ));
        }
        let previous = contract::model(&self.trace.states[index]);
        let expected = contract::model(&self.trace.states[index + 1]);
        let observed = contract::observe(&self.mem, self.implementation, self.observer.as_ref());
        if let Some(error) = contract::differ(&previous, &expected, &self.seen, &observed) {
            let reply = self.actions[index]
                .actor
                .and_then(|actor| self.process(actor).ok())
                .and_then(Process::returned);
            return Err(format!("{error}; Store reply {reply:?}"));
        }
        self.seen = observed;
        if matches!(
            self.actions[index].name,
            "ReportedRead" | "ReportedRepair" | "ReportedRepairRetry"
        ) && let Some(actor) = self.actions[index].actor
        {
            let expected_backlog = &self.trace.states[index + 1]["repairBacklog"];
            let expected = (
                expected_backlog
                    .as_array()
                    .expect("repair backlog is a sequence")
                    .len(),
                self.trace.states[index + 1]["backlogDropped"]
                    .as_u64()
                    .expect("backlog dropped count is natural"),
            );
            let actual = self.process(actor)?.repair_backlog()?;
            if actual != expected {
                return Err(format!(
                    "after {}: Store backlog {actual:?}, expected {expected:?}",
                    self.actions[index].name
                ));
            }
        }
        Ok(())
    }

    fn plan(&self, index: usize, actor: usize) -> Command {
        if self.trace.states[index + 1]["requestRecovery"][actor - 1] == true {
            return Command::RecoveryUnit;
        }
        let mut swaps = Vec::new();
        let mut node_removals = Vec::new();
        let mut version = self.trace.states[index]["mygen"][actor - 1]
            .as_u64()
            .and_then(|value| usize::try_from(value).ok())
            .unwrap_or_default();
        let mut modification = false;
        let mut logged = false;
        let mut picked = false;
        let mut ingested = false;
        let mut empty = false;
        let mut rejected = false;
        let mut quiesce_before = false;
        let mut quiesce_after = false;
        let mut repair = None;
        let mut scrub_list = false;
        let mut scrub_visit = None;
        let mut repair_reported = false;
        for (offset, action) in self.actions.iter().enumerate().skip(index + 1) {
            if action.actor != Some(actor) {
                continue;
            }
            match action.name {
                "Release" | "ProcessEnds" => break,
                "RecoveryBegin" | "RecoveryStep" | "RecoveryEnd" | "RecoveryUnitEnd" => {
                    if self.trace.states[offset]["requestRecovery"][actor - 1] == true {
                        return Command::RecoveryUnit;
                    }
                }
                "RecStart" => return Command::Recover,
                "Record" => {
                    version = self.trace.states[offset + 1]["mygen"][actor - 1]
                        .as_u64()
                        .unwrap_or_default() as usize
                }
                "BeginOpen" => modification = true,
                "Begin" => logged = true,
                "PlanTxn" => {
                    logged = true;
                    let prepared = self.trace.states[offset + 1]["prep"]
                        .as_array()
                        .expect("transaction plan is a sequence");
                    let swap = prepared.last().expect("planning adds a transaction swap");
                    let document = swap["doc"]
                        .as_u64()
                        .and_then(|value| usize::try_from(value).ok())
                        .expect("planned document is an index");
                    let expected = swap["expected"]
                        .as_u64()
                        .and_then(|value| usize::try_from(value).ok());
                    let precondition = match swap["precondition"].as_str() {
                        Some("unconditional") => PlannedPrecondition::Unconditional,
                        Some("digest") => PlannedPrecondition::ExpectedDigest(
                            expected.expect("digest precondition has an expected version"),
                        ),
                        Some("absent") => PlannedPrecondition::ExpectedAbsent,
                        _ => panic!("planned swap has an unknown precondition"),
                    };
                    let effect = match swap.get("effect").and_then(|value| value.as_str()) {
                        Some("remove") => PlannedEffect::Remove,
                        Some("write") | None => PlannedEffect::Write,
                        _ => panic!("planned swap has an unknown effect"),
                    };
                    swaps.push(PlannedSwap {
                        document,
                        effect,
                        precondition,
                    });
                    picked = true;
                }
                "PlanRemoveNode" => node_removals.push(PlannedNodeRemoval::Node),
                "PlanRemoveAtDocument" => {
                    node_removals.push(PlannedNodeRemoval::AtDocument);
                }
                "PlanRemoveBelowDocument" => {
                    node_removals.push(PlannedNodeRemoval::BelowDocument);
                }
                "Pick" => {
                    swaps.push(PlannedSwap {
                        document: action.document,
                        effect: PlannedEffect::Write,
                        precondition: PlannedPrecondition::Unconditional,
                    });
                    picked = true;
                }
                "IngRen" | "IngSync" => ingested = true,
                "PointerRepairStart" => repair = Some((false, action.document)),
                "BlobRepairStart" => repair = Some((true, action.document)),
                "ScrubListStart" => scrub_list = true,
                "ScrubVisitStart" => scrub_visit = Some(action.document),
                "ReportedRepairStart" => repair_reported = true,
                "Reject" => rejected = true,
                "EndEmpty" => empty = true,
                "Quiesce" if modification => quiesce_after = true,
                "Quiesce" => quiesce_before = true,
                _ => {}
            }
        }
        if repair_reported {
            Command::RepairReported
        } else if let Some((blob, document)) = repair {
            if blob {
                Command::RepairBlob { document }
            } else {
                Command::RepairPointer { document }
            }
        } else if scrub_list {
            Command::ScrubList
        } else if let Some(document) = scrub_visit {
            Command::ScrubVisit { document }
        } else if rejected || empty && !ingested {
            Command::Empty
        } else if picked || logged {
            Command::BracketedWrite {
                swaps,
                node_removals,
                version,
                logged,
                quiesce_before,
                quiesce_after,
            }
        } else if modification {
            Command::Empty
        } else if quiesce_before {
            Command::Quiesce
        } else {
            Command::Acquire
        }
    }

    fn next_stop(&self, index: usize, actor: usize) -> Option<Class> {
        let mut frontier = index + 1;
        for (position, action) in self.actions.iter().enumerate().skip(index + 1) {
            if action.name == "Crash" || action.actor == Some(actor) && action.name == "ProcessEnds"
            {
                break;
            }
            if action.actor != Some(actor) {
                continue;
            }
            if action.name == "Request" {
                break;
            }
            frontier = position + 1;
            if action.name == "SkipIng" {
                return Some(self.after_skipped_ingest_checkpoint(&self.trace.states[position]));
            }
            if let Some(class) = self.failure_checkpoint(position) {
                return Some(class);
            }
            let observable = projection::model(&self.world, &self.trace.states[position])
                != projection::model(&self.world, &self.trace.states[position + 1])
                || contract::model(&self.trace.states[position])
                    != contract::model(&self.trace.states[position + 1]);
            if (observable || matches!(action.name, "TakeGateS" | "TakeReaderS" | "TakeWriterS"))
                && let Some(class) = self.checkpoint(position)
            {
                return Some(class);
            }
        }
        let state = &self.trace.states[frontier];
        let phase = state["pc"][actor - 1].as_str().unwrap_or_default();
        let replica = state["wix"].as_u64().unwrap_or(1) as usize;
        let next = match phase {
            "applied" | "ingested" => Some(Class::Document(Document::LogAppend)),
            "opening" | "open" | "wrote" | "closing" => Some(Class::Contract(Contract::Count)),
            "recClear" => Some(Class::Contract(Contract::ClearFence)),
            "closed" | "told" | "held" => Some(Class::Contract(Contract::ClearRecord)),
            "recReset" if state["log"] == "empty" => Some(Class::Contract(Contract::Count)),
            "recReset" => Some(Class::Document(Document::LogRead)),
            "recEnd" | "recWhole" => Some(self.recovery_checkpoint(state)),
            "recSwap1" => Some(Class::Document(Document::PtrRename(0))),
            _ => None,
        };
        let work = state["wph"].as_str().unwrap_or_default();
        if work == "skipIng" {
            return Some(self.after_skipped_ingest_checkpoint(state));
        }
        let position = state["txnDoc"].as_u64().unwrap_or_default() as usize;
        let removed = state["prep"]
            .as_array()
            .and_then(|swaps| swaps.get(position.saturating_sub(1)))
            .and_then(|swap| swap.get("effect"))
            .and_then(|effect| effect.as_str())
            == Some("remove");
        if work == "txRen" && removed {
            Some(Class::Document(Document::PtrRemove(replica - 1)))
        } else {
            phase_checkpoint(work, replica, self.implementation)
        }
        .or(next)
    }

    fn after_skipped_ingest_checkpoint(
        &self,
        state: &serde_json::Map<String, serde_json::Value>,
    ) -> Class {
        let next_position = state["txnDoc"].as_u64().unwrap_or_default() as usize;
        if state["prep"]
            .as_array()
            .into_iter()
            .flatten()
            .skip(next_position)
            .any(|swap| swap["effect"] == "write")
        {
            Class::Document(Document::BlobRename(0))
        } else {
            Class::Document(Document::LogAppend)
        }
    }

    fn failure_checkpoint(&self, index: usize) -> Option<Class> {
        let action = &self.actions[index];
        if action.name == "EndEmpty" {
            let actor = action.actor?;
            let ingested = self.actions[..index]
                .iter()
                .rev()
                .take_while(|previous| previous.actor != Some(actor) || previous.name != "Request")
                .any(|previous| {
                    previous.actor == Some(actor) && matches!(previous.name, "IngRen" | "IngSync")
                });
            if !ingested {
                return None;
            }
        } else if !matches!(
            action.name,
            "RecStop"
                | "RecoveryUnitFails"
                | "FailUnresolved"
                | "DirectoryIntentTorn"
                | "PrepareFails"
                | "RollbackStart"
                | "RollbackCollectionFails"
                | "CollFails"
                | "ScrubFails"
                | "OpenFails"
                | "CloseFails"
        ) {
            return None;
        }
        if matches!(action.name, "OpenFails" | "CloseFails") {
            return Some(Class::Contract(Contract::Count));
        }
        if action.name == "PrepareFails" {
            return Some(Class::Document(Document::LogAppend));
        }
        let state = &self.trace.states[index];
        if action.name == "ScrubFails" {
            return self.checkpoint(index);
        }
        if matches!(action.name, "RecStop" | "RecoveryUnitFails")
            && let Some(actor) = action.actor
            && (state["pc"][actor - 1] == "recCount"
                || state["pc"][actor - 1] == "recReset" && state["log"] == "empty")
        {
            return Some(Class::Contract(Contract::Count));
        }
        // From `ended` the step that fails is the staging sweep; collection follows it.
        if action.name == "FailUnresolved"
            && let Some(actor) = action.actor
            && state["pc"][actor - 1] == "ended"
        {
            return Some(Class::Document(Document::StagingSweep));
        }
        if let Some(class) = phase_checkpoint(
            state["wph"].as_str().unwrap_or_default(),
            action.replica,
            self.implementation,
        ) {
            return Some(class);
        }
        Some(self.recovery_checkpoint(state))
    }

    fn recovery_checkpoint(&self, state: &Map<String, Value>) -> Class {
        if state
            .get("directoryLive")
            .and_then(Value::as_u64)
            .unwrap_or_default()
            > 0
            || state
                .get("directoryDurable")
                .and_then(Value::as_u64)
                .unwrap_or_default()
                > 0
        {
            return Class::DirectoryRead;
        }
        if self.trace.constant("Fix") == "\"resolve\""
            || state
                .get("record")
                .and_then(Value::as_array)
                .is_some_and(|records| {
                    records.iter().any(|record| {
                        record
                            .get("live")
                            .and_then(Value::as_i64)
                            .is_some_and(|version| version >= 0)
                            || record
                                .get("dur")
                                .and_then(Value::as_i64)
                                .is_some_and(|version| version >= 0)
                    })
                })
        {
            Class::Document(Document::RecordLook)
        } else {
            Class::Document(Document::LogRead)
        }
    }

    fn step(&mut self, index: usize) -> Result<(), String> {
        let action = &self.actions[index];
        let actor = action.actor.unwrap_or_default();
        let recovery_actor = self.trace.states[index]["lockHolder"]
            .as_u64()
            .and_then(|value| usize::try_from(value).ok())
            .filter(|actor| *actor != 0);
        let recovery_returned = recovery_actor
            .and_then(|actor| self.processes[actor - 1].as_ref())
            .is_some_and(|process| {
                process.returned().is_some()
                    || process.paused() == Some(Class::Contract(Contract::ClearRecord))
            });
        let pick_continuation = action.name == "Pick"
            && self
                .process(actor)
                .is_ok_and(|process| matches!(process.returned(), Some(Reply::Done)));
        // A repair the model's request continues into a write is its own Store call, which has
        // returned and released exclusion by the repair's last step, whichever step that is.
        let repair_continuation = (action.name.starts_with("PointerRepair")
            || action.name.starts_with("BlobRepair"))
            && self
                .process(actor)
                .is_ok_and(|process| matches!(process.returned(), Some(Reply::Done)));
        let atomic_continuation = action.name == "RecReset"
            || action.name.starts_with("RvColl") && recovery_returned
            || action.name == "RecoveryUnitEnd"
            || action.name == "RvRecSync"
            || pick_continuation
            || repair_continuation;
        if !atomic_continuation {
            self.check_before(index)?;
        }
        match action.name {
            "BeginAttach" => {
                self.processes[actor - 1] = Some(Process::start(
                    &self.mem,
                    self.world.clone(),
                    self.implementation,
                    actor,
                ));
                self.process(actor)?
                    .command(Command::Open, Some(Class::Contract(Contract::Gate)))?;
            }
            "Request" => self.process(actor)?.command(
                self.plan(index, actor),
                Some(Class::Contract(Contract::Exclusion)),
            )?,
            "Pick"
                if self
                    .process(actor)
                    .is_ok_and(|process| matches!(process.returned(), Some(Reply::Done))) =>
            {
                self.process(actor)?.command(
                    self.plan(index.saturating_sub(1), actor),
                    self.next_stop(index, actor),
                )?;
            }
            "Record" if self.trace.states[index]["requestRecovery"][actor - 1] == true => {
                self.process(actor)?
                    .step(Some(Class::DirectoryRead), false)?;
            }
            "RecoveryBegin" | "RecoveryStep" => {
                if self.process(actor)?.paused() != Some(Class::DirectoryRead) {
                    return Err(format!(
                        "{action:?} reached {:?}, not the recovery plan boundary",
                        self.process(actor)?.paused()
                    ));
                }
            }
            "RecoveryUnitEnd" if self.process(actor)?.returned().is_none() => {
                self.process(actor)?.step(None, false)?;
            }
            "RecoveryUnitEnd" => {}
            "RecReset" => {}
            "RvCollRead" | "RvCollSync" | "RvCollRem" | "RvCollFsync" if recovery_returned => {}
            "RecoveryEnd" if self.process(actor)?.returned().is_none() => {
                self.process(actor)?.step(None, false)?;
            }
            "RecoveryEnd" => {}
            "Release"
                if matches!(
                    self.process(actor)?.returned(),
                    Some(Reply::Recovery { .. })
                ) => {}
            // A detached process's handle was dropped when its recovery unit failed.
            "Exit" if self.trace.states[index]["pc"][actor - 1] == "detached" => {}
            "Exit" => self.process(actor)?.command(Command::Close, None)?,
            "RecoveryUnitFails" => {
                let class = self
                    .failure_checkpoint(index)
                    .expect("a failed recovery unit has a failure checkpoint");
                let process = self.process(actor)?;
                if process.paused().is_none() {
                    return Err(format!(
                        "no recovery call is in progress to fail at {class:?}; it returned {:?}",
                        process.returned()
                    ));
                }
                if process.paused() != Some(class) {
                    process.step(Some(class), false)?;
                    self.check_before(index)?;
                }
                process.step(None, true)?;
                if !matches!(process.returned(), Some(Reply::Failed(_))) {
                    return Err(format!(
                        "the failed unit's call returned {:?}",
                        process.returned()
                    ));
                }
                // The stopped instance refuses a recovery step and writer exclusion; the model's
                // detached process holds nothing, which dropping the handle makes so.
                let stopped = crate::StoreError::InstanceStopped {
                    root: self.world.root.clone(),
                }
                .to_string();
                for command in [Command::RecoveryUnit, Command::Acquire] {
                    process.command(command.clone(), None)?;
                    if process.returned() != Some(Reply::Failed(stopped.clone())) {
                        return Err(format!(
                            "the stopped instance answered {command:?} with {:?}",
                            process.returned()
                        ));
                    }
                }
                process.command(Command::Close, None)?;
                self.processes[actor - 1] = None;
            }
            "ProcessEnds" => {
                if let Some(process) = &mut self.processes[actor - 1] {
                    process.end();
                }
                self.processes[actor - 1] = None;
            }
            "ReportedRead" => {
                self.process(actor)?.command(
                    Command::ReadReported {
                        document: action.document,
                    },
                    None,
                )?;
            }
            "PointerDamage" => {
                let entry = self.world.entry(action.document - 1, action.replica - 1);
                self.mem
                    .remove_file(&entry)
                    .map_err(|error| error.to_string())?;
                self.mem
                    .fsync(entry.parent().expect("a pointer entry has a parent"))
                    .map_err(|error| error.to_string())?;
            }
            "BlobDamage" => {
                let version = self.trace.states[index]["ptrLive"][action.document - 1][0]
                    .as_u64()
                    .and_then(|value| usize::try_from(value).ok())
                    .expect("blob damage follows a settled pointer");
                let entry = self.world.blob_entry(
                    self.mem.as_ref(),
                    action.document - 1,
                    action.replica - 1,
                    version,
                )?;
                self.mem
                    .remove_file(&entry)
                    .map_err(|error| error.to_string())?;
                self.mem
                    .fsync(entry.parent().expect("a blob entry has a parent"))
                    .map_err(|error| error.to_string())?;
            }
            "Crash" => {
                for process in self.processes.iter_mut().flatten() {
                    process.end();
                }
                self.processes
                    .iter_mut()
                    .for_each(|process| *process = None);
                if let Some(keeper) = self.keeper.take() {
                    keeper.abandon_for_replay();
                }
                self.observer.abandon();
                self.observer_process.abandon();
                if self.implementation == Implementation::File {
                    let after = &self.trace.states[index + 1];
                    contract::settle_crash(
                        &self.mem,
                        after["owner"].as_u64().unwrap_or_default() != 0,
                        after["fence"].as_bool().expect("the fence is boolean"),
                    );
                }
                self.mem = Arc::new(self.mem.simulate_restart());
                self.observer_process = Arc::new(self.mem.another_process());
                self.observer = process::factory(self.implementation, None)
                    .open(self.observer_process.clone(), &self.world.root)
                    .map_err(|error| error.to_string())?;
                self.observer.trust().map_err(|error| error.to_string())?;
            }
            _ if self.failure_checkpoint(index).is_some() => {
                let class = self
                    .failure_checkpoint(index)
                    .expect("the step has a failure checkpoint");
                let process = self.process(actor)?;
                if process.paused() != Some(class) {
                    process.step(Some(class), false)?;
                    self.check_before(index)?;
                }
                let next = self.next_stop(index, actor);
                let landed = action.name == "PrepareFails"
                    && self.trace.states[index]["log"] != "prepared"
                    && self.trace.states[index + 1]["log"] == "prepared";
                // A stop between a directory's creation and its parent sync keeps the directory:
                // the model's other outcome, the directory removed, is a stop before the creation.
                // Store keeps it only when its removal fails as well.
                let kept_directory = (self.trace.states[index]["wph"] == "dirRename")
                    .then(|| self.trace.states[index]["wix"].as_u64())
                    .flatten()
                    .and_then(|replica| usize::try_from(replica).ok())
                    .map(|replica| Class::NodeRemove(replica - 1));
                if landed {
                    process.step_failing_after(next)?;
                } else if let Some(removal) = kept_directory {
                    process.step(Some(removal), true)?;
                    process.step(next, true)?;
                } else {
                    process.step(next, true)?;
                }
            }
            _ => {
                let changed = projection::model(&self.world, &self.trace.states[index])
                    != projection::model(&self.world, &self.trace.states[index + 1])
                    || contract::model(&self.trace.states[index])
                        != contract::model(&self.trace.states[index + 1]);
                let attachment = matches!(action.name, "TakeGateS" | "TakeReaderS" | "TakeWriterS");
                if let Some(class) = self.checkpoint(index)
                    && (changed || attachment)
                {
                    let process = self.process(actor)?;
                    if process.paused() != Some(class) {
                        if process.paused().is_none() {
                            return Err(format!(
                                "{} needs {class:?}, but the call returned {:?}",
                                action.name,
                                process.returned()
                            ));
                        }
                        process.step(Some(class), false)?;
                        self.check_before(index)?;
                    }
                    if process.paused() != Some(class) {
                        return Err(format!("{} did not reach {class:?}", action.name));
                    }
                    process.step(self.next_stop(index, actor), false)?;
                } else if changed && action.name != "RecoveryUnitEnd" {
                    return Err(format!(
                        "{} changes the model without a bound call",
                        action.name
                    ));
                }
            }
        }
        let recovery_returned = recovery_actor
            .and_then(|actor| self.processes[actor - 1].as_ref())
            .is_some_and(|process| {
                process.returned().is_some()
                    || process.paused() == Some(Class::Contract(Contract::ClearRecord))
            });
        if pick_continuation {
            self.seen = contract::observe(&self.mem, self.implementation, self.observer.as_ref());
            return Ok(());
        }
        let repair_returned = (action.name.starts_with("PointerRepair")
            || action.name.starts_with("BlobRepair"))
            && self
                .process(actor)
                .is_ok_and(|process| matches!(process.returned(), Some(Reply::Done)));
        if repair_returned
            || action.name.starts_with("RvColl") && recovery_returned
            || action.name == "RecReset"
        {
            Ok(())
        } else {
            self.check_after(index)
        }
    }
}
