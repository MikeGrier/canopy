// Copyright (c) Michael Grier.

use serde_json::{Map, Value};

const NO_HOLDER: usize = 0;

#[derive(Debug, PartialEq, Eq)]
pub(super) struct Action {
    pub(super) name: &'static str,
    pub(super) actor: Option<usize>,
    pub(super) document: usize,
    pub(super) replica: usize,
}

fn number(state: &Map<String, Value>, field: &str) -> Result<usize, String> {
    state
        .get(field)
        .and_then(Value::as_u64)
        .and_then(|value| usize::try_from(value).ok())
        .ok_or_else(|| format!("{field} is not a model index"))
}

fn text<'state>(state: &'state Map<String, Value>, field: &str) -> Result<&'state str, String> {
    state
        .get(field)
        .and_then(Value::as_str)
        .ok_or_else(|| format!("{field} is not a model phase"))
}

fn changed_replica(
    before: &Map<String, Value>,
    after: &Map<String, Value>,
    field: &str,
) -> Result<Option<(usize, usize)>, String> {
    let before = before
        .get(field)
        .and_then(Value::as_array)
        .ok_or_else(|| format!("{field} is not a model sequence"))?;
    let after = after
        .get(field)
        .and_then(Value::as_array)
        .ok_or_else(|| format!("{field} is not a model sequence"))?;
    let mut changed = None;
    for (document, (previous, next)) in before.iter().zip(after).enumerate() {
        let previous = previous
            .as_array()
            .ok_or_else(|| format!("{field} document is not a replica sequence"))?;
        let next = next
            .as_array()
            .ok_or_else(|| format!("{field} document is not a replica sequence"))?;
        for (replica, (previous, next)) in previous.iter().zip(next).enumerate() {
            if previous != next && changed.replace((document + 1, replica + 1)).is_some() {
                return Err(format!("{field} changes more than one replica"));
            }
        }
    }
    Ok(changed)
}

fn changed_actor(
    before: &Map<String, Value>,
    after: &Map<String, Value>,
    field: &str,
) -> Result<Option<usize>, String> {
    let values = |state: &Map<String, Value>| -> Result<Vec<Value>, String> {
        state
            .get(field)
            .and_then(Value::as_array)
            .cloned()
            .ok_or_else(|| format!("{field} is not a model sequence"))
    };
    let previous = values(before)?;
    let next = values(after)?;
    if previous.len() != next.len() {
        return Err(format!("{field} changes its participant count"));
    }
    let mut changed = previous
        .iter()
        .zip(&next)
        .enumerate()
        .filter_map(|(index, (previous, next))| (previous != next).then_some(index + 1));
    let actor = changed.next();
    if changed.next().is_some() {
        return Err(format!("{field} changes more than one participant"));
    }
    Ok(actor)
}

pub(super) fn infer(
    before: &Map<String, Value>,
    after: &Map<String, Value>,
) -> Result<Action, String> {
    let document = number(before, "wdoc")?;
    let replica = number(before, "wix")?;
    if number(after, "crashes")? > number(before, "crashes")? {
        return Ok(Action {
            name: "Crash",
            actor: None,
            document,
            replica,
        });
    }
    let work = text(before, "wph")?;
    let next_work = text(after, "wph")?;
    let old_damage = before.get("damages").and_then(Value::as_u64).unwrap_or(0);
    let new_damage = after.get("damages").and_then(Value::as_u64).unwrap_or(0);
    if let (Some(before_backlog), Some(after_backlog)) = (
        before.get("repairBacklog").and_then(Value::as_array),
        after.get("repairBacklog").and_then(Value::as_array),
    ) && after_backlog.len() > before_backlog.len()
        && before.get("rphase") != after.get("rphase")
    {
        return Ok(Action {
            name: "ReportedRead",
            actor: changed_actor(before, after, "rphase")?,
            document: number(after, "wdoc")?,
            replica: number(after, "wix")?,
        });
    }
    if before.get("rphase") != after.get("rphase") {
        let actor = changed_actor(before, after, "rphase")?;
        let next = after
            .get("rphase")
            .and_then(Value::as_array)
            .and_then(|phases| phases.get(actor.unwrap_or(1) - 1))
            .and_then(Value::as_str)
            .ok_or("rphase has no next phase")?;
        let name = match next {
            "obsA" => "ReadBefore",
            "obsB" => "ObserveA",
            "after1" => "ObserveB",
            "none" => "ReadAfter",
            _ => return Err(format!("unrecognized read phase {next}")),
        };
        return Ok(Action {
            name,
            actor,
            document,
            replica,
        });
    }
    if new_damage > old_damage {
        if let Some((document, replica)) = changed_replica(before, after, "ptrLive")? {
            return Ok(Action {
                name: "PointerDamage",
                actor: None,
                document,
                replica,
            });
        }
        if let Some((document, replica)) = changed_replica(before, after, "blobLive")? {
            return Ok(Action {
                name: "BlobDamage",
                actor: None,
                document,
                replica,
            });
        }
        return Err("damage increments without changing a replica".to_owned());
    }
    let actor = changed_actor(before, after, "pc")?
        .or(changed_actor(before, after, "att")?)
        .or_else(|| {
            number(before, "lockHolder")
                .ok()
                .filter(|holder| *holder != NO_HOLDER)
        })
        .or_else(|| {
            number(after, "lockHolder")
                .ok()
                .filter(|holder| *holder != NO_HOLDER)
        });
    if before == after {
        return Ok(Action {
            name: "Terminal",
            actor,
            document,
            replica,
        });
    }
    let actor = actor.ok_or("a changing step has no participant")?;
    let phase_of = |state: &Map<String, Value>, field: &str| -> Result<String, String> {
        state
            .get(field)
            .and_then(Value::as_array)
            .and_then(|values| values.get(actor - 1))
            .and_then(Value::as_str)
            .map(str::to_owned)
            .ok_or_else(|| format!("{field} has no phase for participant {actor}"))
    };
    let previous = phase_of(before, "pc")?;
    let next = phase_of(after, "pc")?;
    let completed_unit = before
        .get("runPhase")
        .and_then(|phases| phases.get(actor - 1))
        .and_then(Value::as_str)
        .is_some_and(|phase| {
            matches!(
                (phase, work),
                ("none", "unitStart")
                    | ("directories", "dirDone")
                    | ("publication", "rvDone")
                    | ("transaction", "unitTxnDone")
                    | ("collection", "txDone")
                    | ("claims", "claimsDone")
            )
        });
    let result = |name| {
        Ok(Action {
            name,
            actor: Some(actor),
            document,
            replica,
        })
    };
    if number(after, "terminations")? > number(before, "terminations")? {
        return result("ProcessEnds");
    }
    if previous == "open"
        && next == "open"
        && work == "none"
        && matches!(
            next_work,
            "ptrRepairRead" | "blobRepairRead" | "scrubVisit" | "reportedDrain" | "reportedRetry"
        )
    {
        return Ok(Action {
            name: match next_work {
                "ptrRepairRead" => "PointerRepairStart",
                "blobRepairRead" => "BlobRepairStart",
                "scrubVisit" => "ScrubVisitStart",
                "reportedDrain" | "reportedRetry" => "ReportedRepairStart",
                _ => unreachable!(),
            },
            actor: Some(actor),
            document: number(after, "wdoc")?,
            replica: number(after, "wix")?,
        });
    }
    if previous == "open" && next == "open" && next_work == "scrubList" {
        return result("ScrubListStart");
    }
    if previous == "open"
        && next == "open"
        && (next_work == "planRemove"
            || next_work == "planRemoveAtDocument"
            || next_work == "planRemoveBelowDocument")
    {
        return result(if next_work == "planRemoveAtDocument" {
            "PlanRemoveAtDocument"
        } else if next_work == "planRemoveBelowDocument" {
            "PlanRemoveBelowDocument"
        } else {
            "PlanRemoveNode"
        });
    }
    if previous == "open"
        && next == "open"
        && work.starts_with("planRemove")
        && next_work == "planned"
    {
        return result("FinishNodePlan");
    }
    if previous == "open"
        && next == "open"
        && next_work == "planned"
        && before.get("prep") != after.get("prep")
    {
        return result("PlanTxn");
    }
    if previous == "open" && next == "wrote" && work == "planned" {
        return result("Reject");
    }
    if previous == "open" && next == "wrote" {
        return result("EndEmpty");
    }
    if matches!(previous.as_str(), "held" | "told")
        && next == "told"
        && work == "none"
        && next_work == "none"
        && before
            .get("requestRecovery")
            .and_then(Value::as_array)
            .and_then(|recovery| recovery.get(actor - 1))
            .and_then(Value::as_bool)
            == Some(true)
        && phase_of(after, "runPhase")? == "none"
    {
        return result("RecoveryEnd");
    }
    if next == "told" && previous != "told" && previous != "locked" {
        return result(if previous.starts_with("rec") {
            if before.get("runPhase") != after.get("runPhase") || completed_unit {
                "RecoveryUnitEnd"
            } else {
                "RecStop"
            }
        } else if work == "dirAppend" {
            "DirectoryIntentTorn"
        } else if work.starts_with("rbColl") {
            "RollbackCollectionFails"
        } else if previous == "ingested" {
            "PrepareFails"
        } else if previous == "closing" {
            "CloseFails"
        } else {
            "FailUnresolved"
        });
    }
    if matches!(previous.as_str(), "held" | "told") && next.starts_with("rec") {
        return result(if next_work == "unitStart" {
            "RecoveryBegin"
        } else if before.contains_key("runPhase") {
            "RecoveryStep"
        } else {
            "RecStart"
        });
    }
    if work == "none" && next_work == "ingRen" {
        return Ok(Action {
            name: "Pick",
            actor: Some(actor),
            document: number(after, "wdoc")?,
            replica,
        });
    }
    if matches!(previous.as_str(), "begun" | "ingested")
        && matches!(next_work, "rbCollRead" | "rbDone")
    {
        return result("RollbackStart");
    }
    let work_action = match work {
        "ingRen" => Some("IngRen"),
        "ingSync" => Some("IngSync"),
        "skipIng" => Some("SkipIng"),
        "recWrite" => Some("RecWrite"),
        "recSync" => Some("RecSync"),
        "ptrRen" => Some("PtrRen"),
        "ptrSync" => Some("PtrSync"),
        "recClr" => Some("RecClr"),
        "recClrSync" => Some("RecClrSync"),
        // A collection that ends keeps no document; one that fails stops where it stood.
        "collRead" | "collSync" | "collRem" | "collFsync"
            if next_work == "done" && before.get("wdoc") == after.get("wdoc") =>
        {
            Some("CollFails")
        }
        "collRead" => Some("CollRead"),
        "collSync" => Some("CollSync"),
        "collRem" => Some("CollRem"),
        "collFsync" => Some("CollFsync"),
        "rvRecSync" => Some("RvRecSync"),
        "rvRen" => Some("RvRen"),
        "rvSync" => Some("RvSync"),
        "rvClr" => Some("RvClr"),
        "rvClrSync" => Some("RvClrSync"),
        "rvCollRead" => Some("RvCollRead"),
        "rvCollSync" => Some("RvCollSync"),
        "rvCollRem" => Some("RvCollRem"),
        "rvCollFsync" => Some("RvCollFsync"),
        "rsRen" => Some("RsRen"),
        "rsSync" => Some("RsSync"),
        "txRen" => Some("TxRen"),
        "txSync" => Some("TxSync"),
        "rbCollRead" => Some("RbCollRead"),
        "rbCollSync" => Some("RbCollSync"),
        "rbCollRem" => Some("RbCollRem"),
        "rbCollFsync" => Some("RbCollFsync"),
        "ptrRepairRead" => Some("PointerRepairRead"),
        "ptrRepairRen" => Some("PointerRepairRename"),
        "ptrRepairSync" => Some("PointerRepairSync"),
        "blobRepairRead" => Some("BlobRepairRead"),
        "blobRepairRen" => Some("BlobRepairRename"),
        "blobRepairSync" => Some("BlobRepairSync"),
        "scrubList" => Some("ScrubList"),
        "scrubVisit" => Some(if next_work == "scrubFailed" {
            "ScrubFails"
        } else {
            "ScrubVisit"
        }),
        "reportedDrain" => Some(if next_work == "reportedRetry" {
            "ReportedRepairFails"
        } else {
            "ReportedRepair"
        }),
        "reportedRetry" => Some("ReportedRepairRetry"),
        "dirAppend" | "dirAppendRepair" => Some(if next_work == "dirAppendTorn" {
            "DirectoryIntentTorn"
        } else {
            "DirectoryIntentAppend"
        }),
        "dirAppendSync" => Some("DirectoryIntentSync"),
        "dirCreate" => Some("DirectoryCreate"),
        "dirRename" => Some("DirectoryRename"),
        "dirResync" => Some("DirectoryResync"),
        "nodeRen" => Some("NodeRen"),
        "nodeSync" => Some("NodeSync"),
        "nodeDone" => Some("NodeDone"),
        "dirSync" => Some("DirectorySync"),
        "dirClear" => Some("DirectoryClear"),
        "dirClearSync" => Some("DirectoryClearSync"),
        _ => None,
    };
    let document_changed = [
        "ptrLive",
        "ptrDur",
        "blobLive",
        "blobDur",
        "record",
        "removeNodes",
        "nodeLive",
        "nodeDur",
        "directoryLive",
        "directoryDurable",
        "directoryTorn",
        "directoryNamed",
        "directoryNamedDurable",
        "wkeep",
        "wdoc",
        "wix",
    ]
    .iter()
    .any(|field| before.get(*field) != after.get(*field));
    if let Some(name) = work_action
        && number(before, "lockHolder")? == actor
        && (work != next_work || document_changed)
    {
        return result(name);
    }
    let name = match (previous.as_str(), next.as_str()) {
        ("new" | "detached", "attaching") => "BeginAttach",
        ("attaching", "idle") => "Admit",
        ("idle" | "detached", "exited") => "Exit",
        ("idle", "waiting") => "Request",
        ("waiting", "locked") => "Lock",
        ("locked", "held" | "told") => "Record",
        ("held", "opening") => "BeginOpen",
        ("opening", "open") => "EndOpen",
        ("opening", "closed") => "OpenFails",
        ("open", "begun") => "Begin",
        ("begun", "ingested") => "Ingest",
        ("ingested", "prepared") => "Prepare",
        ("applied", "ended") => "End",
        ("ended", "wrote") => "Sweep",
        ("open", "wrote") => "EndEmpty",
        ("begun" | "ingested", "wrote") => "RollbackBeforePrepare",
        ("wrote", "closing") => "BeginClose",
        ("closing", "closed") => "EndClose",
        ("held" | "closed" | "told", "releasing") => "Release",
        ("releasing", "idle") => "Unlock",
        ("recWhole", "recEnd") => "RecWhole",
        ("recSwap1", "recSwap2") => "RecSwap1",
        ("recSwap2", "recEnd") => "RecSwap2",
        ("recEnd", "recSweep" | "recReset") => "RecEnd",
        ("recSweep", "recCount" | "recReset") => "RecSweep",
        ("recReset", "recSweep" | "recCount") => "RecReset",
        ("recCount", "recClear") => "RecCount",
        ("recClear", "closed") => "RecClear",
        _ => match (
            phase_of(before, "att")?.as_str(),
            phase_of(after, "att")?.as_str(),
        ) {
            ("wGate", "hasGate") => "TakeGateS",
            ("hasGate", "gateRd") => "TakeReaderS",
            ("gateRd", "rd") => "DropGate",
            ("rd", "tiers") => "TakeWriterS",
            _ if before.get("fence") != after.get("fence") => "SetFence",
            _ if before.get("log") != after.get("log") => "Quiesce",
            _ if work == "none" && matches!(next_work, "rvRecSync" | "rsRen" | "rvDone") => {
                "RvBegin"
            }
            _ if work == "none"
                && matches!(
                    next_work,
                    "txRen" | "dirAppend" | "dirAppendRepair" | "dirResync" | "nodeRen"
                ) =>
            {
                "TxBegin"
            }
            _ => {
                return Err(format!(
                    "unrecognized transition for {actor}: {previous}/{work} -> {next}/{next_work}"
                ));
            }
        },
    };
    result(name)
}
