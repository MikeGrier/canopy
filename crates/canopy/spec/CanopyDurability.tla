\* Copyright (c) Michael Grier.
------------------------- MODULE CanopyDurability -------------------------
(***************************************************************************)
(* Canopy's writer and recovery order above three independent Acadia logs.  *)
(* Each log owns its Vfs history and root name; Canopy owns when a log is   *)
(* consulted, when its bytes may move a pointer, and when recovery settles. *)
(***************************************************************************)
EXTENDS Naturals, Sequences

CONSTANTS MaxRecords, Fault, Scenario
ASSUME MaxRecords \in Nat /\ MaxRecords >= 3
ASSUME Fault \in {"none", "append-without-sync", "checksum-accepts-torn",
                  "publication-before-sync", "commit-before-sync"}
ASSUME Scenario \in {"normal", "pending"}

VARIABLES
    cLive, cDurable, cSynced, cPending, cSame, cStaging, cHistory, cAck, cOpened, cPhase, cObserved,
    dLive, dDurable, dSynced, dPending, dSame, dStaging, dHistory, dAck, dOpened, dPhase, dObserved,
    pLive, pDurable, pSynced, pPending, pSame, pStaging, pHistory, pAck, pOpened, pPhase, pObserved,
    work, writer, pointerLive, pointerDurable

Commit == INSTANCE RecordLog WITH
    MaxRecords <- MaxRecords, PathId <- 1,
    Fault <- IF Fault = "append-without-sync" THEN "append-without-sync" ELSE "none",
    Payloads <- {"A", "B", "C"},
    ValueSequences <- {}, EncodedValues <- {},
    vfsLive <- cLive, vfsDurable <- cDurable, vfsSynced <- cSynced, vfsPending <- cPending,
    vfsSame <- cSame, vfsStaging <- cStaging, history <- cHistory, acknowledged <- cAck,
    opened <- cOpened, phase <- cPhase, observed <- cObserved
Debt == INSTANCE RecordLog WITH
    MaxRecords <- MaxRecords, PathId <- 2, Fault <- "none", Payloads <- {"A"},
    ValueSequences <- {}, EncodedValues <- {},
    vfsLive <- dLive, vfsDurable <- dDurable, vfsSynced <- dSynced, vfsPending <- dPending,
    vfsSame <- dSame, vfsStaging <- dStaging, history <- dHistory, acknowledged <- dAck,
    opened <- dOpened, phase <- dPhase, observed <- dObserved
Publication == INSTANCE RecordLog WITH
    MaxRecords <- MaxRecords, PathId <- 3,
    Fault <- IF Fault = "checksum-accepts-torn" THEN "checksum-accepts-torn" ELSE "none",
    Payloads <- {"A", "B"},
    ValueSequences <- {}, EncodedValues <- {},
    vfsLive <- pLive, vfsDurable <- pDurable, vfsSynced <- pSynced, vfsPending <- pPending,
    vfsSame <- pSame, vfsStaging <- pStaging, history <- pHistory, acknowledged <- pAck,
    opened <- pOpened, phase <- pPhase, observed <- pObserved

commitVars == <<cLive, cDurable, cSynced, cPending, cSame, cStaging, cHistory, cAck, cOpened, cPhase, cObserved>>
debtVars == <<dLive, dDurable, dSynced, dPending, dSame, dStaging, dHistory, dAck, dOpened, dPhase, dObserved>>
publicationVars == <<pLive, pDurable, pSynced, pPending, pSame, pStaging, pHistory, pAck, pOpened, pPhase, pObserved>>
vars == <<commitVars, debtVars, publicationVars, work, writer, pointerLive, pointerDurable>>

BeginRecord == "A"
PrepareRecord == "B"
EndRecord == "C"
DirectoryIntent == "A"
PublicationRecord == "B"
Has(records, record) == \E index \in 1..Len(records) : records[index] = record
\* One Acadia payload represents the JSON array of paths from one directory intent.
IntentPaths(record) == IF record = DirectoryIntent THEN <<"namespace/p0/TICKETS", "namespace/p1/TICKETS">>
                       ELSE <<>>

Init ==
    /\ Commit!Init /\ Debt!Init /\ Publication!Init
    /\ work = "open" /\ writer = FALSE /\ pointerLive = FALSE /\ pointerDurable = FALSE

OpenLogs ==
    /\ work = "open" /\ ~writer
    /\ Commit!Open /\ Debt!Open /\ Publication!Open
    /\ work' = "openSync" /\ UNCHANGED <<writer, pointerLive, pointerDurable>>

SyncOpen ==
    /\ work = "openSync" /\ ~writer
    /\ Commit!SyncCreate /\ Debt!SyncCreate /\ Publication!SyncCreate
    /\ work' = "idle" /\ UNCHANGED <<writer, pointerLive, pointerDurable>>

StartCommit ==
    /\ Scenario = "normal" /\ work = "idle" /\ ~writer /\ cHistory = <<>>
    /\ work' = "commitBegin" /\ writer' = TRUE
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, pointerLive, pointerDurable>>

CommitBegin ==
    /\ work = "commitBegin" /\ writer
    /\ Commit!AppendRecord(BeginRecord)
    /\ work' = "commitBeginSync"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

CommitBeginSync ==
    /\ work = "commitBeginSync" /\ writer
    /\ Commit!SyncAppend
    /\ work' = "commitPrepare"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

CommitPrepare ==
    /\ work = "commitPrepare" /\ writer
    /\ Commit!AppendRecord(PrepareRecord)
    /\ work' = "commitPrepareSync"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

CommitPrepareSync ==
    /\ work = "commitPrepareSync" /\ writer
    /\ Commit!SyncAppend
    /\ work' = "commitMove"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

CommitMove ==
    /\ (work = "commitMove" \/ (Fault = "commit-before-sync" /\ work = "commitPrepareSync")) /\ writer
    /\ (Fault = "commit-before-sync" \/ Has(Commit!DurableRecords, PrepareRecord))
    /\ pointerLive' = TRUE /\ work' = "commitPointerSync"
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, writer, pointerDurable>>

CommitPointerSync ==
    /\ work = "commitPointerSync" /\ writer
    /\ pointerDurable' = pointerLive /\ work' = "commitEnd"
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, writer, pointerLive>>

CommitEnd ==
    /\ work = "commitEnd" /\ writer
    /\ Commit!AppendRecord(EndRecord)
    /\ work' = "commitEndSync"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

CommitEndSync ==
    /\ work = "commitEndSync" /\ writer
    /\ Commit!SyncAppend
    /\ work' = "commitClear"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

CommitClear ==
    /\ work = "commitClear" /\ writer
    /\ Commit!Clear
    /\ work' = "commitClearSync"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

CommitClearSync ==
    /\ work = "commitClearSync" /\ writer
    /\ Commit!SyncClear
    /\ work' = "idle" /\ writer' = FALSE
    /\ UNCHANGED <<debtVars, publicationVars, pointerLive, pointerDurable>>

StartPublication ==
    /\ Scenario = "normal" /\ work = "idle" /\ ~writer /\ pHistory = <<>>
    /\ work' = "publicationAppend" /\ writer' = TRUE
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, pointerLive, pointerDurable>>

PublicationAppend ==
    /\ work = "publicationAppend" /\ writer
    /\ Publication!AppendRecord(PublicationRecord)
    /\ work' = "publicationSync"
    /\ UNCHANGED <<commitVars, debtVars, writer, pointerLive, pointerDurable>>

PublicationSync ==
    /\ work = "publicationSync" /\ writer
    /\ Publication!SyncAppend
    /\ work' = "publicationMove"
    /\ UNCHANGED <<commitVars, debtVars, writer, pointerLive, pointerDurable>>

PublicationMove ==
    /\ (work = "publicationMove" \/ (Fault = "publication-before-sync" /\ work = "publicationSync")) /\ writer
    /\ (Fault = "publication-before-sync" \/ Has(Publication!DurableRecords, PublicationRecord))
    /\ pointerLive' = TRUE /\ work' = "publicationPointerSync"
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, writer, pointerDurable>>

PublicationPointerSync ==
    /\ work = "publicationPointerSync" /\ writer
    /\ pointerDurable' = pointerLive /\ work' = "publicationClear"
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, writer, pointerLive>>

PublicationClear ==
    /\ work = "publicationClear" /\ writer
    /\ Publication!Clear
    /\ work' = "publicationClearSync"
    /\ UNCHANGED <<commitVars, debtVars, writer, pointerLive, pointerDurable>>

PublicationClearSync ==
    /\ work = "publicationClearSync" /\ writer
    /\ Publication!SyncClear
    /\ work' = "idle" /\ writer' = FALSE
    /\ UNCHANGED <<commitVars, debtVars, pointerLive, pointerDurable>>

StartDebt ==
    /\ Scenario = "normal" /\ work = "idle" /\ ~writer /\ dHistory = <<>>
    /\ work' = "debtAppend" /\ writer' = TRUE
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, pointerLive, pointerDurable>>

DebtAppend ==
    /\ work = "debtAppend" /\ writer
    /\ Debt!AppendRecord(DirectoryIntent)
    /\ work' = "debtSync"
    /\ UNCHANGED <<commitVars, publicationVars, writer, pointerLive, pointerDurable>>

DebtSync ==
    /\ work = "debtSync" /\ writer
    /\ Debt!SyncAppend
    /\ work' = "debtReady"
    /\ UNCHANGED <<commitVars, publicationVars, writer, pointerLive, pointerDurable>>

DebtClear ==
    /\ work = "debtReady" /\ writer
    /\ Debt!Clear
    /\ work' = "debtClearSync"
    /\ UNCHANGED <<commitVars, publicationVars, writer, pointerLive, pointerDurable>>

DebtClearSync ==
    /\ work = "debtClearSync" /\ writer
    /\ Debt!SyncClear
    /\ work' = "idle" /\ writer' = FALSE
    /\ UNCHANGED <<commitVars, publicationVars, pointerLive, pointerDurable>>

SeedPending ==
    /\ Scenario = "pending" /\ work = "idle" /\ ~writer
    /\ Commit!AppendRecord(BeginRecord) /\ Debt!AppendRecord(DirectoryIntent)
       /\ Publication!AppendRecord(PublicationRecord)
    /\ work' = "seedSync" /\ writer' = TRUE
    /\ UNCHANGED <<pointerLive, pointerDurable>>

SeedSync ==
    /\ work = "seedSync" /\ writer
    /\ Commit!SyncAppend /\ Debt!SyncAppend /\ Publication!SyncAppend
    /\ work' = "seedPrepare"
    /\ UNCHANGED <<writer, pointerLive, pointerDurable>>

SeedPrepare ==
    /\ work = "seedPrepare" /\ writer
    /\ Commit!AppendRecord(PrepareRecord)
    /\ work' = "seedPrepareSync"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

SeedPrepareSync ==
    /\ work = "seedPrepareSync" /\ writer
    /\ Commit!SyncAppend
    /\ work' = "seeded"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

Crash ==
    /\ work # "open" /\ work # "openSync"
    /\ (Scenario = "normal" \/ work = "seeded")
    /\ Commit!Crash /\ Debt!Crash /\ Publication!Crash
    /\ work' = "reopen" /\ writer' = FALSE /\ pointerLive' = pointerDurable
    /\ UNCHANGED pointerDurable

Reopen ==
    /\ work = "reopen" /\ ~writer
    /\ Commit!Open /\ Debt!Open /\ Publication!Open
    /\ work' = "reopenSync" /\ writer' = TRUE
    /\ UNCHANGED <<pointerLive, pointerDurable>>

SyncRecoveryCuts ==
    /\ work = "reopenSync" /\ writer
    /\ IF cPhase = "cut" THEN Commit!SyncCut
       ELSE IF cOpened THEN Commit!SyncExisting ELSE UNCHANGED commitVars
    /\ IF dPhase = "cut" THEN Debt!SyncCut
       ELSE IF dOpened THEN Debt!SyncExisting ELSE UNCHANGED debtVars
    /\ IF pPhase = "cut" THEN Publication!SyncCut
       ELSE IF pOpened THEN Publication!SyncExisting ELSE UNCHANGED publicationVars
    /\ work' = "recoverDebt"
    /\ UNCHANGED <<writer, pointerLive, pointerDurable>>

RecoverDebt ==
    /\ work = "recoverDebt" /\ writer
    /\ IF Debt!Current.records # <<>>
       THEN Debt!Clear /\ work' = "recoverDebtSync"
       ELSE UNCHANGED debtVars /\ work' = "recoverPublication"
    /\ UNCHANGED <<commitVars, publicationVars, writer, pointerLive, pointerDurable>>

RecoverDebtSync ==
    /\ work = "recoverDebtSync" /\ writer
    /\ Debt!SyncClear
    /\ work' = "recoverPublication"
    /\ UNCHANGED <<commitVars, publicationVars, writer, pointerLive, pointerDurable>>

RecoverPublication ==
    /\ work = "recoverPublication" /\ writer
    /\ IF Publication!Current.records # <<>>
       THEN work' = "recoverPublicationMove"
       ELSE work' = "recoverCommit"
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, writer, pointerLive, pointerDurable>>

RecoverPublicationMove ==
    /\ work = "recoverPublicationMove" /\ writer
    /\ Has(Publication!DurableRecords, PublicationRecord)
    /\ pointerLive' = TRUE /\ work' = "recoverPublicationPointerSync"
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, writer, pointerDurable>>

RecoverPublicationPointerSync ==
    /\ work = "recoverPublicationPointerSync" /\ writer
    /\ pointerDurable' = pointerLive /\ work' = "recoverPublicationClear"
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, writer, pointerLive>>

RecoverPublicationClear ==
    /\ work = "recoverPublicationClear" /\ writer
    /\ Publication!Clear /\ work' = "recoverPublicationClearSync"
    /\ UNCHANGED <<commitVars, debtVars, writer, pointerLive, pointerDurable>>

RecoverPublicationClearSync ==
    /\ work = "recoverPublicationClearSync" /\ writer
    /\ Publication!SyncClear /\ work' = "recoverCommit"
    /\ UNCHANGED <<commitVars, debtVars, writer, pointerLive, pointerDurable>>

RecoverCommit ==
    /\ work = "recoverCommit" /\ writer
    /\ IF Has(Commit!Current.records, PrepareRecord) /\ ~Has(Commit!Current.records, EndRecord)
       THEN work' = "recoverCommitMove"
       ELSE IF Commit!Current.records # <<>> THEN work' = "recoverCommitClear"
       ELSE work' = "idle" /\ writer' = FALSE
    /\ (work' # "idle" => writer' = TRUE)
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, pointerLive, pointerDurable>>

RecoverCommitMove ==
    /\ work = "recoverCommitMove" /\ writer
    /\ Has(Commit!DurableRecords, PrepareRecord)
    /\ pointerLive' = TRUE /\ work' = "recoverCommitPointerSync"
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, writer, pointerDurable>>

RecoverCommitPointerSync ==
    /\ work = "recoverCommitPointerSync" /\ writer
    /\ pointerDurable' = pointerLive /\ work' = "recoverCommitEnd"
    /\ UNCHANGED <<commitVars, debtVars, publicationVars, writer, pointerLive>>

RecoverCommitEnd ==
    /\ work = "recoverCommitEnd" /\ writer
    /\ Commit!AppendRecord(EndRecord)
    /\ work' = "recoverCommitEndSync"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

RecoverCommitEndSync ==
    /\ work = "recoverCommitEndSync" /\ writer
    /\ Commit!SyncAppend
    /\ work' = "recoverCommitClear"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

RecoverCommitClear ==
    /\ work = "recoverCommitClear" /\ writer
    /\ Commit!Clear /\ work' = "recoverCommitClearSync"
    /\ UNCHANGED <<debtVars, publicationVars, writer, pointerLive, pointerDurable>>

RecoverCommitClearSync ==
    /\ work = "recoverCommitClearSync" /\ writer
    /\ Commit!SyncClear
    /\ work' = "idle" /\ writer' = FALSE
    /\ UNCHANGED <<debtVars, publicationVars, pointerLive, pointerDurable>>

Next ==
    \/ OpenLogs \/ SyncOpen
    \/ StartCommit \/ CommitBegin \/ CommitBeginSync \/ CommitPrepare \/ CommitPrepareSync
       \/ CommitMove \/ CommitPointerSync \/ CommitEnd \/ CommitEndSync \/ CommitClear \/ CommitClearSync
    \/ StartPublication \/ PublicationAppend \/ PublicationSync \/ PublicationMove
       \/ PublicationPointerSync \/ PublicationClear \/ PublicationClearSync
    \/ StartDebt \/ DebtAppend \/ DebtSync \/ DebtClear \/ DebtClearSync
    \/ SeedPending \/ SeedSync \/ SeedPrepare \/ SeedPrepareSync
    \/ Crash \/ Reopen \/ SyncRecoveryCuts \/ RecoverDebt \/ RecoverDebtSync
       \/ RecoverPublication \/ RecoverPublicationMove \/ RecoverPublicationPointerSync
       \/ RecoverPublicationClear \/ RecoverPublicationClearSync
       \/ RecoverCommit \/ RecoverCommitMove \/ RecoverCommitPointerSync \/ RecoverCommitEnd
       \/ RecoverCommitEndSync \/ RecoverCommitClear \/ RecoverCommitClearSync

Spec == Init /\ [][Next]_vars

\* Audience: internal.
TypeOK ==
    /\ Commit!TypeOK /\ Debt!TypeOK /\ Publication!TypeOK
    /\ writer \in BOOLEAN /\ pointerLive \in BOOLEAN /\ pointerDurable \in BOOLEAN
    /\ work \in {"open", "openSync", "idle", "commitBegin", "commitBeginSync", "commitPrepare",
        "commitPrepareSync", "commitMove", "commitPointerSync", "commitEnd", "commitEndSync",
        "commitClear", "commitClearSync", "publicationAppend", "publicationSync", "publicationMove",
        "publicationPointerSync", "publicationClear", "publicationClearSync", "debtAppend",
        "debtSync", "debtReady", "debtClear", "debtClearSync", "reopen", "reopenSync",
        "recoverDebt", "recoverDebtSync", "recoverPublication", "recoverPublicationMove",
        "recoverPublicationPointerSync", "recoverPublicationClear", "recoverPublicationClearSync",
        "recoverCommit", "recoverCommitMove", "recoverCommitPointerSync", "recoverCommitEnd",
        "recoverCommitEndSync", "recoverCommitClear", "recoverCommitClearSync",
        "seedSync", "seedPrepare", "seedPrepareSync", "seeded"}

\* Audience: client. A publication moves a pointer only after its own record is durable.
\* Shows through: a failed publication append never moves the pointer.
PublicationFence ==
    [][(PublicationMove \/ RecoverPublicationMove) => Has(Publication!DurableRecords, PublicationRecord)]_vars

\* Audience: client. A commit moves a pointer only after its prepare record is durable.
\* Shows through: recovery and a live transaction both respect the commit point.
CommitFence ==
    [][(CommitMove \/ RecoverCommitMove) => Has(Commit!DurableRecords, PrepareRecord)]_vars

\* Audience: client. Recovery settles directory debt and publication before it handles the commit log.
\* Shows through: commit recovery cannot overtake an outstanding publication.
RecoveryOrder ==
    [][(RecoverCommit \/ RecoverCommitMove \/ RecoverCommitEnd) =>
        Debt!Current.records = <<>> /\ Publication!Current.records = <<>>]_vars

\* Audience: client. Each log preserves its own synced records across a crash.
\* Shows through: a crash cannot erase a synced commit, debt or publication record.
LogCrashPrefix == Commit!CrashPrefix /\ Debt!CrashPrefix /\ Publication!CrashPrefix

\* Audience: client. A crash cannot lose a commit record acknowledged as durable.
\* Shows through: a crash after the prepare sync retains that prepare record.
SyncedCommitSurvives ==
    [][Crash => (Has(cAck, PrepareRecord) => Has(Commit!Read(cLive'[1]).records, PrepareRecord))]_vars

\* Audience: client. An abstract or concrete torn publication line is never a complete record.
\* Shows through: opening after a crash reports a torn publication tail as torn.
TornNeverComplete ==
    [] (Publication!RawTorn(pLive[3]) => Publication!Current.status = "torn")

\* Audience: internal.
Witness_PublicationRecovery == ~(work = "recoverPublicationMove")

\* Audience: internal.
Witness_CommitRecovery == ~(work = "recoverCommitMove")

\* Audience: internal.
Witness_DebtRecovery == ~(work = "recoverDebtSync")

\* Audience: internal.
Witness_TornPublication == ~(work = "reopenSync" /\ pPhase = "cut" /\ pObserved.status = "torn")

\* Audience: internal.
Witness_GroupedDebt == ~(dHistory = <<DirectoryIntent>> /\ Len(IntentPaths(DirectoryIntent)) = 2)

\* Audience: internal.
Witness_RecoveryOrder == ~(work = "recoverCommit" /\ Has(cHistory, PrepareRecord)
    /\ dHistory = <<>> /\ pHistory = <<>>)

=============================================================================
