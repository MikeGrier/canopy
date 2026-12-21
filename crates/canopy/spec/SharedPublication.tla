\* Copyright (c) Michael Grier.
------------------------- MODULE SharedPublication -------------------------
(***************************************************************************)
(* The publication of several documents by processes that share one store *)
(* under the coordination contract (crates/canopy/DESIGN-NOTES.md,         *)
(* "Composing the publication model with the coordination contract").      *)
(*                                                                         *)
(* It extends Coordination.tla with documents and caller-driven recovery.  *)
(* Each recovery acquisition chooses its unit from durable state. Another  *)
(* holder can intervene between units, and the next acquisition chooses    *)
(* again from what is durable then. An I/O error inside a unit ends the    *)
(* instance that met it: the fence stays set, exclusion is released, and   *)
(* the failed instance halts; it may reopen while the durable marker stays  *)
(* absent. Other instances may recover, and completion recreates the marker. *)
(* configurations name a scenario of writers with no registry, no upgrade, *)
(* no clones, no reads and no discovery, and the contract's actions for    *)
(* those are left out.                                                     *)
(*                                                                         *)
(* A document is PointerPublication.tla's: pointer replicas, each with a   *)
(* live and a durable value, blob replicas holding sets of versions, and a *)
(* no separate publication record. A transaction publishes the version     *)
(* the version its holder's generation names. Only the holder of writer   *)
(* exclusion works on a document, so the work in progress is one set of   *)
(* variables, which a death of the holder or a crash discards.             *)
(*                                                                         *)
(* A write ingests while the transaction is begun, writes the               *)
(* prepare record naming the document and version, swaps the replicas and *)
(* writes no publication record. Either then collects what it superseded. *)
(* A failure is the contract's: before the first effect the operation ends *)
(* without one, and after it the operation fails unresolved.               *)
(*                                                                         *)
(* The guard's own work at the start of a write is not modelled. The contract's *)
(* fence makes every acquirer after an unresolved failure, a death or a    *)
(* restart run recovery first, and AHealthyHolderFindsEveryDocumentSettled *)
(* checks that a holder who is not told recovery is required finds nothing *)
(* for that work to do.                                                    *)
(*                                                                         *)
(* A prepared transaction is                                              *)
(* rolled forward from its prepare record while the contract makes its    *)
(* swaps. Each transaction's collection precedes completion's best-effort *)
(* log reset, count publication and fence clear. Empty transaction and     *)
(* collection phases take no unit.                                        *)
(*                                                                         *)
(* PubControl selects a fault to confirm the properties detect it:         *)
(*   "none"                       the composition.                         *)
(*   "open-settles"               a handle settles every record when it    *)
(*                                attaches.                                *)
(*   "recovery-skips-a-document"  recovery does its work on the first      *)
(*                                document only.                           *)
(*   "recovery-continues-after-empty"                                      *)
(*                                a run starts work after an empty       *)
(*                                acquisition.                            *)
(***************************************************************************)
EXTENDS Coordination

CONSTANTS
    \* @type: Set(Int);
    Docs,        \* the documents, 1..n
    \* @type: Int;
    NPtr,        \* pointer replicas of each document
    \* @type: Int;
    NBlob,       \* blob replicas of each document
    \* @type: Int;
    MaxWrites,
    \* @type: Int;
    InitialDirectoryDebt,
    \* @type: Bool;
    InitialNodeRemoved,
    \* @type: Str;
    TransactionPreconditions,
    \* @type: Int;
    MaxDamages,
    \* @type: Int;
    MaxBacklog,
    \* @type: Int;
    MaxStorageFaults,
    \* @type: Bool;
    StorageFaultsBudgeted, \* FALSE leaves existing closures unbudgeted
    \* @type: Str;
    PubControl   \* a fault in the publication or its recovery

ASSUME Docs = 1..Cardinality(Docs) /\ Docs # {}
ASSUME InitialDirectoryDebt \in Nat
ASSUME InitialNodeRemoved \in BOOLEAN
ASSUME TransactionPreconditions \in {"unconditional", "all"}
ASSUME MaxDamages \in Nat
ASSUME MaxBacklog \in Nat
ASSUME MaxStorageFaults \in Nat
ASSUME StorageFaultsBudgeted \in BOOLEAN
ASSUME NPtr \in Nat /\ NPtr % 2 = 1 /\ NBlob \in Nat \ {0}
ASSUME PubControl \in {"none", "recovery-continues-after-empty",
                       "repair-without-exclusion", "repair-stale-pointer",
                       "repair-unverified-blob", "repair-under-recovery",
                       "scrub-reports-removed", "content-ingest",
                       "ingest-quorum-skipped", "ingest-damage-fixture"}

ContentIngest == PubControl \in {"content-ingest", "ingest-quorum-skipped"}
IngestDamageFixture == PubControl = "ingest-damage-fixture"

Ptr == 1..NPtr
Blob == 1..NBlob
Vers == Nat
LastDoc == Cardinality(Docs)
NoPrep == <<>>
NoMajority == -2
Preconditions == {"unconditional", "digest", "absent"}
PreconditionChoices == IF TransactionPreconditions = "all"
                       THEN Preconditions ELSE {"unconditional"}
PreparedSwaps == [doc : Docs, ver : Vers, effect : {"write", "remove"},
                  precondition : Preconditions, expected : Vers \cup {NoVal},
                  fromStage : BOOLEAN]
\* @type: () => Seq(Int);
NamespaceRoot == <<1>>
DocumentEntry(d) == Append(NamespaceRoot, d)
DocumentBelow(d) == Append(DocumentEntry(d), 1)
NamespaceNodes == {NamespaceRoot} \cup {DocumentEntry(d) : d \in Docs}
                  \cup {DocumentBelow(d) : d \in Docs}
PathContains(parent, child) ==
    Len(parent) <= Len(child) /\ \A index \in 1..Len(parent) : parent[index] = child[index]

VARIABLES
    \* @type: Int -> (Int -> Int);
    ptrLive,     \* [Docs -> [Ptr -> Vers]]: each pointer replica's live value
    \* @type: Int -> (Int -> Int);
    ptrDur,      \* [Docs -> [Ptr -> Vers]]: what a crash would leave
    \* @type: Int -> (Int -> Set(Int));
    blobLive,    \* [Docs -> [Blob -> SUBSET Vers]]: versions on each blob replica
    \* @type: Int -> (Int -> Set(Int));
    blobDur,     \* [Docs -> [Blob -> SUBSET Vers]]
    \* @type: Int -> (Int -> Set(Int));
    blobDamage,  \* [Docs -> [Blob -> SUBSET Vers]]: replicas with bad content identity
    \* @type: Seq({doc: Int, ver: Int, effect: Str, precondition: Str, expected: Int, fromStage: Bool});
    prep,        \* staged swaps, or the durable prepare record's swap sequence
    \* @type: Seq(Seq(Int));
    removeNodes, \* node paths applied after the prepare's document swaps
    \* @type: Int -> (Int -> Bool);
    nodeLive,    \* [Docs -> [Ptr -> BOOLEAN]]: each replica's live target node
    \* @type: Int -> (Int -> Bool);
    nodeDur,     \* what a crash would leave of the target nodes
    \* @type: Str;
    wph,         \* the next step of the work in progress
    \* @type: Int;
    wdoc,        \* the document it is on, or 0
    \* @type: Int;
    wix,         \* the replica it is at
    \* @type: Set(Int);
    wkeep,       \* the versions a collection keeps
    \* @type: Int;
    txnDoc,
    \* @type: Int -> Bool;
    requestRecovery,
    \* @type: Int;
    directoryLive,
    \* @type: Int;
    directoryDurable,
    \* @type: Bool;
    directoryTorn,
    \* @type: Set(Int);
    directoryNamed,         \* the replicas whose node directory the live record names
    \* @type: Set(Int);
    directoryNamedDurable,  \* the replicas whose node directory the durable record names
    \* @type: Int;
    damages,
    \* @type: Set(Int);
    scrubListed,
    \* @type: Set(Int);
    scrubUnrepairable,
    \* @type: Seq({doc: Int, version: Int});
    repairBacklog,
    \* @type: Int;
    backlogDropped,
    \* @type: Int;
    storageFaults,
    \* @type: Int;
    writes,
    \* @type: Int;
    ingests,
    \* @type: Int;
    ordinaryRequests,
    \* @type: Int -> Int;
    stageVersion,
    \* @type: Int -> (Int -> Bool);
    stageLive,
    \* @type: Int -> (Int -> Bool);
    stageDur,
    \* @type: Int -> (Int -> Bool);
    stageDamageLive,
    \* @type: Int -> (Int -> Bool);
    stageDamageDur,
    \* @type: Int -> Str;
    stagePhase,
    \* @type: Int -> Int;
    stageReplica,
    \* @type: Int -> Bool;
    stageCopyDamaged,
    \* @type: Int;
    stageOwner,
    \* @type: Int -> Bool;
    stageSwept

ingest == <<stageVersion, stageLive, stageDur, stageDamageLive, stageDamageDur,
            stagePhase, stageReplica, stageCopyDamaged, stageOwner, stageSwept>>
docs == <<ptrLive, ptrDur, blobLive, blobDur, blobDamage, prep, removeNodes,
          nodeLive, nodeDur>>
work == <<wph, wdoc, wix, wkeep>>
spvars == <<vars, docs, work, txnDoc, ingest,
            requestRecovery, directoryLive, directoryDurable, directoryTorn,
            directoryNamed, directoryNamedDurable, damages,
            scrubListed, scrubUnrepairable,
            repairBacklog, backlogDropped, writes, ingests, ordinaryRequests,
            storageFaults>>

nonIngest == <<vars, docs, work, txnDoc,
               requestRecovery, directoryLive, directoryDurable, directoryTorn,
               directoryNamed, directoryNamedDurable, damages,
               scrubListed, scrubUnrepairable, repairBacklog, backlogDropped,
               writes, ingests, ordinaryRequests, storageFaults>>
nonIngestExceptDamage == <<vars, docs, work, txnDoc,
               requestRecovery, directoryLive, directoryDurable, directoryTorn,
               directoryNamed, directoryNamedDurable,
               scrubListed, scrubUnrepairable, repairBacklog, backlogDropped,
               writes, ingests, ordinaryRequests, storageFaults>>
nonIngestExceptIngestCount == <<vars, docs, work, txnDoc,
               requestRecovery, directoryLive, directoryDurable, directoryTorn,
               directoryNamed, directoryNamedDurable, damages,
               scrubListed, scrubUnrepairable, repairBacklog, backlogDropped,
               writes, ordinaryRequests, storageFaults>>

\* @type: (Int -> Int, Int) => Int;
Holding(f, v) == Cardinality({r \in Ptr : f[r] = v})
\* @type: (Int -> Int) => Int;
Majority(f) ==
    IF \E v \in {f[replica] : replica \in Ptr} : 2 * Holding(f, v) > NPtr
    THEN CHOOSE v \in {f[replica] : replica \in Ptr} : 2 * Holding(f, v) > NPtr
    ELSE NoMajority
\* @type: (Int -> Int) => Bool;
Unanimous(f) == \A r \in Ptr : f[r] = f[1]

\* The version the holder p publishes.
V(p) == mygen[p]

\* p holds writer exclusion and so is the only one working on a document.
W(p) == lockHolder = p

Phases == {"none", "planned",
           "ingRen", "ingSync", "skipIng", "staged", "recWrite", "recSync", "ptrRen",
           "ptrSync", "recClr", "recClrSync", "collRead", "collSync", "collRem",
           "collFsync", "done", "rvCollRead", "rvCollSync", "rvCollRem",
           "rvCollFsync",
           "rvDone", "txRen", "txSync", "txDone",
           "rbCollRead", "rbCollSync", "rbCollRem", "rbCollFsync", "rbDone",
           "dirAppend", "dirAppendSync", "dirAppendRepair", "dirAppendTorn", "dirCreate",
           "dirRename", "dirResync", "nodeRen", "nodeSync", "nodeDone",
           "unitStart", "unitTxnDone", "claimsDone", "dirSync", "dirClear", "dirClearSync", "dirDone",
           "ptrRepairRead", "ptrRepairRen", "ptrRepairSync",
           "blobRepairRead", "blobRepairRen", "blobRepairSync",
           "scrubList", "scrubVisit", "scrubFailed",
           "reportedDrain", "reportedRetry", "stageQuorum", "stagePlace"}

RunPhases == {"none", "directories", "transaction", "collection", "completion"}

NoWork ==
    /\ wph' = "none" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {}
    /\ UNCHANGED <<prep, txnDoc>>

StagedDocuments == {prep[index].doc : index \in DOMAIN prep}
PlannedRemovalTargets == {removeNodes[index] : index \in DOMAIN removeNodes}
SwapSetHasUniqueTargets == Len(prep) = Cardinality(StagedDocuments)
DocumentAfterTransaction(document) ==
    IF document \in StagedDocuments
    THEN \E index \in DOMAIN prep : prep[index].doc = document /\ prep[index].effect = "write"
    ELSE Majority(ptrLive[document]) \in Vers
RemovalIsBelowWrite(path) ==
    \E index \in DOMAIN prep :
        /\ prep[index].effect = "write"
        /\ (PathContains(path, DocumentEntry(prep[index].doc))
            \/ PathContains(DocumentEntry(prep[index].doc), path))
RemovalCrossesDocument(path) ==
    \E document \in Docs :
        Majority(ptrLive[document]) \in Vers
        /\ PathContains(DocumentEntry(document), path)
NodeRemovalPreconditionsHold ==
    \A path \in PlannedRemovalTargets :
        CASE path = NamespaceRoot ->
                 \A document \in Docs : ~DocumentAfterTransaction(document)
          [] OTHER -> ~RemovalCrossesDocument(path)
SwapSetPreconditionsHold ==
    /\ SwapSetHasUniqueTargets
    /\ ~\E path \in PlannedRemovalTargets : RemovalIsBelowWrite(path)
    /\ NodeRemovalPreconditionsHold

\* @type: ({doc: Int, ver: Int, effect: Str, precondition: Str, expected: Int, fromStage: Bool}) => Bool;
SwapPreconditionHolds(swap) ==
    CASE swap.precondition = "unconditional" -> TRUE
      [] swap.precondition = "digest" -> swap.expected \in Vers /\ Majority(ptrLive[swap.doc]) = swap.expected
      [] OTHER -> Majority(ptrLive[swap.doc]) \notin Vers
ExpectedMismatch(p, d) ==
    LET held == Majority(ptrLive[d])
    IN IF V(p) # held THEN V(p) ELSE V(p) + 1
PreconditionsHold ==
    \A index \in DOMAIN prep : SwapPreconditionHolds(prep[index])

PreparationTypeOK ==
    /\ ptrLive \in [Docs -> [Ptr -> Vers \cup {NoVal}]]
    /\ ptrDur \in [Docs -> [Ptr -> Vers \cup {NoVal}]]
    /\ prep \in Seq(PreparedSwaps)

RemovalTypeOK ==
    /\ removeNodes \in Seq(NamespaceNodes)
    /\ Cardinality({path : path \in {removeNodes[index] : index \in DOMAIN removeNodes}})
           = Len(removeNodes)

NodeTypeOK == nodeLive \in [Docs -> [Ptr -> BOOLEAN]] /\ nodeDur \in [Docs -> [Ptr -> BOOLEAN]]

NamespacePhaseTypeOK == wph \in Phases
NamespaceDocumentTypeOK == wdoc \in Docs \cup {0}
NamespaceReplicaTypeOK == wix \in Ptr \cup Blob
NamespaceIndexTypeOK == txnDoc \in 0..(Cardinality(Docs) + Len(removeNodes))
NamespaceWorkTypeOK == NamespacePhaseTypeOK /\ NamespaceDocumentTypeOK
    /\ NamespaceReplicaTypeOK /\ NamespaceIndexTypeOK

DirectoryTypeOK ==
    /\ directoryLive \in 0..(InitialDirectoryDebt + NPtr)
    /\ directoryDurable \in 0..(InitialDirectoryDebt + NPtr)
    /\ directoryTorn \in BOOLEAN
    /\ directoryNamed \in SUBSET Ptr
    /\ directoryNamedDurable \in SUBSET Ptr

NamespaceTypeOK == PreparationTypeOK /\ RemovalTypeOK /\ NodeTypeOK
    /\ NamespaceWorkTypeOK /\ DirectoryTypeOK

SpTypeOKCore ==
    /\ ptrLive \in [Docs -> [Ptr -> Vers \cup {NoVal}]]
    /\ ptrDur \in [Docs -> [Ptr -> Vers \cup {NoVal}]]
    /\ blobLive \in [Docs -> [Blob -> SUBSET Vers]]
    /\ blobDur \in [Docs -> [Blob -> SUBSET Vers]]
    /\ blobDamage \in [Docs -> [Blob -> SUBSET Vers]]
    /\ prep \in Seq(PreparedSwaps)
    /\ removeNodes \in Seq(NamespaceNodes)
    /\ Cardinality({path : path \in {removeNodes[index] : index \in DOMAIN removeNodes}})
           = Len(removeNodes)
    /\ nodeLive \in [Docs -> [Ptr -> BOOLEAN]]
    /\ nodeDur \in [Docs -> [Ptr -> BOOLEAN]]
    /\ wph \in Phases
    /\ wdoc \in Docs \cup {0}
    /\ wix \in Ptr \cup Blob
    /\ wkeep \in SUBSET Vers
    /\ txnDoc \in 0..Cardinality(Docs) + Len(removeNodes)
    /\ requestRecovery \in [Procs -> BOOLEAN]
    /\ directoryLive \in 0..InitialDirectoryDebt + NPtr
    /\ directoryDurable \in 0..InitialDirectoryDebt + NPtr
    /\ directoryTorn \in BOOLEAN
    /\ directoryNamed \in SUBSET Ptr
    /\ directoryNamedDurable \in SUBSET Ptr
    /\ damages \in 0..MaxDamages
    /\ scrubListed \in SUBSET Docs
    /\ scrubUnrepairable \in SUBSET Docs
    /\ repairBacklog \in Seq([doc : Docs, version : Vers])
    /\ Len(repairBacklog) <= MaxBacklog
    /\ backlogDropped \in Nat
    /\ writes \in 0..MaxRequests
    /\ ingests \in 0..MaxWrites
    /\ ordinaryRequests \in 0..MaxRequests
    /\ storageFaults \in IF StorageFaultsBudgeted THEN 0..MaxStorageFaults ELSE {0}
    /\ stageVersion \in [Procs -> Vers \cup {NoVal}]
    /\ stageLive \in [Procs -> [Blob -> BOOLEAN]]
    /\ stageDur \in [Procs -> [Blob -> BOOLEAN]]
    /\ stageDamageLive \in [Procs -> [Blob -> BOOLEAN]]
    /\ stageDamageDur \in [Procs -> [Blob -> BOOLEAN]]
    /\ stagePhase \in [Procs -> {"idle", "write", "sync"}]
    /\ stageReplica \in [Procs -> 0..NBlob]
    /\ stageCopyDamaged \in [Procs -> BOOLEAN]
    /\ stageOwner \in Procs \cup {0}
    /\ stageSwept \in [Procs -> BOOLEAN]

\* Audience: internal.
SpTypeOK ==
    /\ TypeOK
    /\ SpTypeOKCore

SpInit ==
    /\ Init
    /\ ptrLive = [d \in Docs |-> [r \in Ptr |-> IF InitialNodeRemoved THEN NoVal ELSE 0]]
    /\ ptrDur = ptrLive
    /\ blobLive = [d \in Docs |-> [k \in Blob |-> IF InitialNodeRemoved THEN {} ELSE {0}]]
    /\ blobDur = blobLive
    /\ blobDamage = [d \in Docs |-> [k \in Blob |->
                        IF IngestDamageFixture /\ d = 1 /\ k = 1 THEN {0} ELSE {}]]
    /\ prep = NoPrep /\ removeNodes = NoPrep
    /\ nodeLive = [d \in Docs |-> [r \in Ptr |-> ~InitialNodeRemoved]]
    /\ nodeDur = nodeLive
    /\ wph = "none" /\ wdoc = 0 /\ wix = 1 /\ wkeep = {}
    /\ txnDoc = 0
    /\ requestRecovery = [holder \in Procs |-> FALSE]
    /\ directoryLive = 0 /\ directoryDurable = InitialDirectoryDebt
    /\ directoryTorn = FALSE
    /\ directoryNamed = {} /\ directoryNamedDurable = {}
    /\ damages = IF IngestDamageFixture THEN 1 ELSE 0
    /\ scrubListed = {}
    /\ scrubUnrepairable = {}
    /\ repairBacklog = <<>>
    /\ backlogDropped = 0
    /\ writes = 0
    /\ ingests = 0
    /\ ordinaryRequests = 0
    /\ storageFaults = 0
    /\ stageVersion = [p \in Procs |-> NoVal]
    /\ stageLive = [p \in Procs |-> [k \in Blob |-> FALSE]]
    /\ stageDur = stageLive
    /\ stageDamageLive = stageLive
    /\ stageDamageDur = stageLive
    /\ stagePhase = [p \in Procs |-> "idle"]
    /\ stageReplica = [p \in Procs |-> 0]
    /\ stageCopyDamaged = [p \in Procs |-> FALSE]
    /\ stageOwner = 0
    /\ stageSwept = [p \in Procs |-> FALSE]


DurableRecoveryPhase ==
    IF directoryLive > 0 \/ directoryDurable > 0 THEN "directories"
    ELSE IF log \in {"prepared", "begun"}
    THEN "transaction"
    ELSE IF log # "empty" THEN "collection"
    ELSE IF Reported THEN "completion"
    ELSE "none"

RunUnitFinished(holder) ==
    /\ pc[holder] \in RecStates
    /\ \/ wph = "unitStart"
         \/ wph \in {"dirDone", "rvDone", "unitTxnDone"}
         \/ (wph = "txDone" /\ log # "empty")

StoreRootSettled ==
    /\ wph = "none"
    /\ directoryLive = 0 /\ ~directoryTorn
    /\ log = "empty" /\ prep = NoPrep

RecoveryRunCanEnd(holder) ==
    /\ ~Reported
    /\ StoreRootSettled
    /\ requestRecovery[holder]

SRunEnd(holder) ==
    /\ W(holder) /\ pc[holder] \in {"held", "told"}
    /\ DurableRecoveryPhase = "none"
    /\ RecoveryRunCanEnd(holder)
    /\ PubControl # "recovery-continues-after-empty"
    /\ pc' = Set(pc, holder, "told")
    /\ NoWork
    /\ lockHolder' = None /\ owner' = None
    /\ UNCHANGED <<adm, req, fence, trusted, count, gen,
                   store, handle, reader, terminatedIn, counts, docs>>

SRunStart(holder) ==
    /\ W(holder) /\ wph = "none"
    /\ pc[holder] \in {"held", "told"}
    /\ requestRecovery[holder]
    /\ (PubControl = "recovery-continues-after-empty" \/ ~RecoveryRunCanEnd(holder))
    /\ LET phase == DurableRecoveryPhase
       IN /\ pc' = Set(pc, holder,
                              CASE phase \in {"none", "directories"} -> "recEnd"
                   [] phase = "transaction" ->
                        IF log = "prepared" /\ Control # "recovery-rolls-back-a-prepared-transaction"
                        THEN "recSwap1" ELSE "recEnd"
                   [] OTHER -> "recReset")
          /\ wph' = CASE phase = "none" -> "unitStart"
                  [] phase = "directories" -> "dirSync"
                      [] phase = "completion" -> "txDone"
                      [] phase = "collection" -> IF prep = NoPrep THEN "txDone" ELSE "rvCollRead"
                      [] OTHER -> "none"
          /\ txnDoc' = IF phase = "collection" /\ prep # NoPrep THEN 1 ELSE txnDoc
          /\ wdoc' = IF phase = "collection" /\ prep # NoPrep THEN prep[1].doc ELSE 0
    /\ wix' = 1 /\ wkeep' = {}
    /\ fence' = IF Control = "fence-cleared-at-recovery-start" THEN FALSE ELSE fence
    /\ UNCHANGED <<adm, req, lockHolder, owner, trusted, count, gen,
                   store, handle, reader, terminatedIn, counts, docs, prep>>

RunUnitEnd(holder) ==
    /\ W(holder) /\ RunUnitFinished(holder)
    /\ pc' = Set(pc, holder, "told")
    /\ lockHolder' = None /\ owner' = None
    /\ NoWork
    /\ log' = IF wph = "txDone" /\ log # "empty" THEN "empty" ELSE log
    /\ UNCHANGED <<adm, req, fence, trusted, count, gen, a, b, shared, stage, ptgt,
                   handle, reader, terminatedIn, counts, docs>>

\* An I/O error inside a recovery unit ends the instance that met it (DESIGN-NOTES "An I/O
\* error inside a recovery unit ends the instance"), the engineer's signed-off clean stop for a
\* fault while handling a fault. It may meet the unit at any of its steps, the read that chooses
\* it and the reads after its work included. The fence stays set, exclusion and the ownership
\* record are released, and the handle refuses everything from then on: the process is detached,
\* its handle's state forgotten, and may attach again as a new instance, which may recover. What
\* the unit made durable stays. A release between completed units remains RunUnitEnd's.
RecoveryUnitFails(holder) ==
    /\ W(holder) /\ pc[holder] \in RecStates
    /\ rst[holder] = "out"
    /\ pc' = [p \in Procs |->
          IF Control = "double-fault-continues" THEN
              IF p = holder THEN "detached" ELSE pc[p]
          ELSE IF p = holder THEN "halted" ELSE pc[p]]
    /\ att' = Set(att, holder, "off")
    /\ lockHolder' = None /\ owner' = None
    /\ fence' = TRUE
    /\ Forget(holder)
    /\ wph' = "none" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {} /\ txnDoc' = 0
    /\ UNCHANGED <<areq, lease, reg, schema, req, trusted, count, gen, store,
                   terminatedIn, counts, docs>>

DirectorySync(holder) ==
    /\ W(holder) /\ wph = "dirSync"
    /\ wph' = "dirDone"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, prep, txnDoc>>

DirectoryClear(holder) ==
    /\ W(holder) /\ wph = "dirClear"
    /\ wph' = "dirClearSync"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, prep, txnDoc>>

DirectoryClearSync(holder) ==
    /\ W(holder) /\ wph = "dirClearSync"
    /\ wph' = "dirDone"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, prep, txnDoc>>

-----------------------------------------------------------------------------
(* The contract's steps that touch no document.                            *)

Quiet(A) == A /\ UNCHANGED <<docs, work, txnDoc>>

SAdmit(p) ==
    /\ Admit(p)
    /\ UNCHANGED docs
    /\ UNCHANGED <<work, txnDoc>>

-----------------------------------------------------------------------------
(* The contract's steps that end or fail the work.                         *)

\* An operation that ends before its first effect.
SEndEmpty(p) ==
    /\ EndEmpty(p)
    /\ wph \notin {"ptrRepairRead", "ptrRepairRen", "ptrRepairSync",
                   "blobRepairRead", "blobRepairRen", "blobRepairSync",
                   "scrubList", "scrubVisit"}
    /\ wph' = "done" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {}
    /\ UNCHANGED <<docs, txnDoc>>

SAbort(p) ==
    /\ Abort(p)
    /\ wph = "rbDone"
    /\ prep' = NoPrep /\ txnDoc' = 0
    /\ wph' = "done" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {}
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur>>

SFailUnresolved(p) == FailUnresolved(p) /\ NoWork /\ UNCHANGED docs

\* The closing raise begins once the work, collection included, is over.
SBeginClose(p) ==
    /\ BeginClose(p) /\ wph = "done"
    /\ prep' = NoPrep /\ txnDoc' = 0
    /\ wph' = "none" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {}
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur>>

\* The prepare record names every staged document and version; one whose append
\* failed may or may not be in the log, and the record says the same as the log.
\* A node directory created but whose name is not yet durable -- its creation stopped before the
\* parent sync -- has its parent synced before a pointer is published into it.
ApplyTargetPhase(index, replica) ==
    IF prep[index].effect = "write" /\ ~nodeLive[prep[index].doc][replica]
    THEN IF directoryTorn THEN "dirAppendRepair" ELSE "dirAppend"
    ELSE IF prep[index].effect = "write" /\ ~nodeDur[prep[index].doc][replica]
    THEN "dirResync"
    ELSE "txRen"

SPrepare(p) ==
    /\ Prepare(p)
    /\ wph = "staged" /\ (prep # NoPrep \/ removeNodes # NoPrep)
    /\ wph' = IF prep = NoPrep THEN "nodeRen" ELSE ApplyTargetPhase(1, 1)
    /\ txnDoc' = 1
    /\ wdoc' = IF prep = NoPrep THEN 0 ELSE prep[1].doc
    /\ wix' = 1
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, prep, wkeep>>

SPrepareFails(p) ==
    /\ PrepareFails(p)
    /\ wph = "staged"
    /\ NoWork
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, prep>>

SRollbackFails(p) ==
    /\ RollbackFails(p)
    /\ wph = "staged"
    /\ NoWork
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, prep>>

\* Phase 1 accepts every transaction precondition before Begin writes a log record.
IngestPhase(index) ==
    IF prep[index].effect = "write" /\ ~prep[index].fromStage
    THEN "ingRen" ELSE "skipIng"

StagedDocumentHasQuorum(index) ==
    \/ ~prep[index].fromStage
    \/ 2 * Cardinality({replica \in Blob : prep[index].ver \in blobDur[prep[index].doc][replica]}) > NBlob

TransactionPreconditionsHold ==
    /\ PreconditionsHold /\ SwapSetPreconditionsHold
    /\ PubControl = "ingest-quorum-skipped"
       \/ \A index \in DOMAIN prep : StagedDocumentHasQuorum(index)

SBegin(p) ==
    /\ Begin(p) /\ wph = "planned" /\ TransactionPreconditionsHold
    /\ txnDoc' = IF prep = NoPrep THEN 0 ELSE 1
    /\ wdoc' = IF prep = NoPrep THEN 0 ELSE prep[1].doc
    /\ wix' = 1 /\ wph' = IF prep = NoPrep THEN "staged" ELSE IngestPhase(1)
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, prep, wkeep>>

SReject(p) ==
    /\ EndEmpty(p) /\ wph = "planned" /\ ~TransactionPreconditionsHold
    /\ prep' = NoPrep /\ txnDoc' = 0
    /\ wph' = "done" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {}
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur>>

SIngest(p) == Ingest(p) /\ wph = "staged" /\ UNCHANGED <<docs, work, txnDoc>>

SEnd(p) ==
    /\ End(p)
    /\ wph \notin {"ptrRepairRead", "ptrRepairRen", "ptrRepairSync",
                   "blobRepairRead", "blobRepairRen", "blobRepairSync",
                   "scrubList", "scrubVisit"}
    /\ UNCHANGED <<docs, work, txnDoc>>

SRecSwap1(p) == RecSwap1(p) /\ wph = "txDone" /\ NoWork /\ UNCHANGED docs

SRecEnd(p) ==
    /\ RecEnd(p)
    /\ (log \in {"begun", "prepared"} \/ stage # 0) /\ wph = "none"
    /\ NoWork
    /\ UNCHANGED docs

SRecSweep(holder) ==
    /\ RecSweep(holder)
    /\ log \in {"begun", "ended"}
    /\ wph' = "unitTxnDone"
    /\ txnDoc' = 0 /\ wdoc' = 0 /\ wix' = 1
    /\ UNCHANGED <<docs, wkeep>>

SRunComplete(holder) ==
    /\ W(holder) /\ pc[holder] = "recReset" /\ wph = "txDone"
    /\ DurableRecoveryPhase = "completion"
    /\ lockHolder' = None /\ owner' = None
    /\ count' = RecoveredCount
    /\ trusted' = TRUE /\ fence' = FALSE
    /\ terminatedIn' = "none" /\ scache' = Cleared
    /\ pc' = Set(pc, holder, "closed")
    /\ prep' = NoPrep /\ txnDoc' = 0
    /\ wph' = "none" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {}
    /\ UNCHANGED <<adm, req, gen, store, handle,
                   rphase, rbefore, rseenA, rseenB, rpart, disc, counts,
                   a, b, shared, log, stage, ptgt, mygen, cache, ptrLive, ptrDur,
                   blobLive, blobDur, removeNodes, nodeLive, nodeDur>>

\* A completed recovery unit or run releases exclusion; the same handle can request again.
SRecoveryDone(holder) ==
    /\ lockHolder = None /\ owner = None
    /\ \/ pc[holder] = "closed" /\ requestRecovery[holder]
       \/ pc[holder] = "told" /\ wph = "none" /\ requestRecovery[holder]
    /\ pc' = Set(pc, holder, "idle")
    /\ UNCHANGED <<adm, req, coord, store, handle, reader, terminatedIn, counts,
                   docs, work, txnDoc>>

\* EXTERNAL: a process dies. The documents stay as the live filesystem has them,
\* and its work in progress is gone with it.
STerminate(p) ==
    /\ Terminate(p)
    /\ IF lockHolder = p
       THEN /\ prep' = IF log = "prepared" THEN prep ELSE NoPrep
            /\ wph' = "none" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {} /\ txnDoc' = 0
       ELSE UNCHANGED <<work, prep, removeNodes, txnDoc>>
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur>>

\* An instance that ends loses the staging it had in flight; what it staged durably stays for
\* the sweep.
StagingHandleEnds(p) ==
    /\ stagePhase' = Set(stagePhase, p, "idle")
    /\ stageReplica' = Set(stageReplica, p, 0)
    /\ stageCopyDamaged' = Set(stageCopyDamaged, p, FALSE)
    /\ stageOwner' = IF stageOwner = p THEN 0 ELSE stageOwner

SIngestTerminate(p) ==
    /\ ContentIngest
    /\ STerminate(p)
    /\ StagingHandleEnds(p)
    /\ UNCHANGED <<blobDamage, stageVersion, stageLive, stageDur,
                   stageDamageLive, stageDamageDur, stageSwept>>

-----------------------------------------------------------------------------
(* Replica damage and direct repair.                                       *)

MaintenanceReady(p) ==
    /\ (\/ W(p) /\ pc[p] = "open"
        \/ PubControl = "repair-without-exclusion" /\ lockHolder = None /\ pc[p] = "idle"
        \/ (PubControl = "repair-under-recovery" \/ ~healthy)
           /\ W(p) /\ pc[p] = "told" /\ requestRecovery[p])
    /\ wph = "none"
    /\ (~healthy \/ (prep = NoPrep /\ removeNodes = NoPrep))
    /\ (PubControl = "repair-under-recovery" \/ ~healthy \/ ~requestRecovery[p])

RepairIsWriterExcluded ==
    \/ \E p \in Procs : W(p) /\ pc[p] = "open"
    \/ PubControl = "repair-without-exclusion" /\ lockHolder = None
    \/ (PubControl = "repair-under-recovery" \/ ~healthy)
       /\ \E p \in Procs : W(p) /\ pc[p] = "told" /\ requestRecovery[p]

MaintenanceHolder(p) ==
    W(p) /\ (pc[p] = "open" \/ (~healthy /\ pc[p] = "told" /\ requestRecovery[p]))

MaintenanceEnd(p) ==
    /\ ~healthy /\ W(p) /\ pc[p] = "told" /\ requestRecovery[p] /\ wph = "done"
    /\ wph' = "none" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {}
    /\ prep' = IF log = "prepared" THEN prep ELSE NoPrep
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur, blobDamage,
                   nodeLive, nodeDur, txnDoc>>

RepairPhases == {"ptrRepairRead", "ptrRepairRen", "ptrRepairSync",
                 "blobRepairRead", "blobRepairRen", "blobRepairSync"}

PointerDamage(d, replica) ==
    /\ damages < MaxDamages /\ lockHolder = None /\ wph = "none"
    /\ Majority(ptrLive[d]) \in Vers
    /\ ptrLive[d][replica] = Majority(ptrLive[d])
    /\ Unanimous(ptrLive[d])
    /\ \A other \in Ptr : ptrLive[d][other] = ptrDur[d][other]
    /\ ptrLive' = [ptrLive EXCEPT ![d][replica] = NoVal]
    /\ ptrDur' = ptrLive'
    /\ UNCHANGED <<vars, blobLive, blobDur, prep, removeNodes,
                   nodeLive, nodeDur, work, txnDoc>>

BlobDamage(d, replica, version) ==
    /\ damages < MaxDamages /\ lockHolder = None /\ wph = "none"
    /\ version = Majority(ptrLive[d]) /\ version \in Vers
    /\ Unanimous(ptrLive[d]) /\ ptrLive[d] = ptrDur[d]
    /\ version \in blobLive[d][replica]
    /\ \E source \in Blob : source # replica /\ version \in blobLive[d][source]
    /\ \A source \in Blob :
         (version \in blobLive[d][source]) <=> (version \in blobDur[d][source])
    /\ blobLive' = [document \in Docs |-> [other \in Blob |->
         IF document = d /\ (other = replica \/ PubControl = "repair-unverified-blob")
         THEN blobLive[document][other] \ {version} ELSE blobLive[document][other]]]
    /\ blobDur' = blobLive'
    /\ UNCHANGED <<vars, ptrLive, ptrDur, prep, removeNodes,
                   nodeLive, nodeDur, work, txnDoc>>

StartPointerRepair(p, d, version) ==
    /\ MaintenanceReady(p)
    /\ \E replica \in Ptr : ptrLive[d][replica] = NoVal
    /\ version \in Vers /\ version <= gen
    /\ (version = Majority(ptrLive[d]) \/ PubControl = "repair-stale-pointer")
    /\ wph' = "ptrRepairRead" /\ wdoc' = d /\ wix' = 1 /\ wkeep' = {version}
    /\ UNCHANGED <<vars, docs, txnDoc>>

PointerRepairRead ==
    /\ RepairIsWriterExcluded
    /\ wph = "ptrRepairRead"
    /\ IF (wkeep = {Majority(ptrLive[wdoc])} \/ PubControl = "repair-stale-pointer")
            /\ \E replica \in Ptr : ptrLive[wdoc][replica] = NoVal
       THEN wph' = "ptrRepairRen" /\ wix' = 1 /\ UNCHANGED <<wdoc, wkeep>>
       ELSE NoWork
    /\ UNCHANGED <<vars, docs, txnDoc>>

PointerRepairRen ==
    /\ RepairIsWriterExcluded
    /\ wph = "ptrRepairRen"
    /\ IF ptrLive[wdoc][wix] = NoVal /\ nodeLive[wdoc][wix] /\ nodeDur[wdoc][wix]
       THEN /\ ptrLive' = [ptrLive EXCEPT ![wdoc][wix] = CHOOSE version \in wkeep : TRUE]
            /\ wph' = "ptrRepairSync"
            /\ UNCHANGED <<wdoc, wix, wkeep>>
       ELSE IF wix < NPtr
            THEN ptrLive' = ptrLive /\ wph' = "ptrRepairRen" /\ wix' = wix + 1
                 /\ UNCHANGED <<wdoc, wkeep>>
            ELSE ptrLive' = ptrLive /\ NoWork
    /\ UNCHANGED <<vars, ptrDur, blobLive, blobDur, prep,
                   removeNodes, nodeLive, nodeDur, txnDoc>>

PointerRepairSync ==
    /\ RepairIsWriterExcluded
    /\ wph = "ptrRepairSync"
    /\ ptrDur' = [ptrDur EXCEPT ![wdoc][wix] = ptrLive[wdoc][wix]]
    /\ IF wix < NPtr
       THEN wph' = "ptrRepairRen" /\ wix' = wix + 1
            /\ UNCHANGED <<wdoc, wkeep, prep, txnDoc>>
       ELSE NoWork
    /\ UNCHANGED <<vars, ptrLive, blobLive, blobDur, prep,
                   removeNodes, nodeLive, nodeDur>>

NamedDocumentVersions(d) ==
    ({ptrLive[d][replica] : replica \in Ptr}
     \cup {ptrDur[d][replica] : replica \in Ptr}
     \cup {version \in 0..gen :
            \E index \in DOMAIN prep : prep[index].doc = d /\ prep[index].ver = version}) \cap Vers

StartBlobRepair(p, d, version) ==
    /\ MaintenanceReady(p)
    /\ version \in NamedDocumentVersions(d)
    /\ (PubControl = "repair-unverified-blob"
        \/ (\E source \in Blob : version \in blobLive[d][source]
                                  /\ version \notin blobDamage[d][source]))
    /\ \E replica \in Blob : version \notin blobLive[d][replica]
                            \/ version \in blobDamage[d][replica]
    /\ wph' = "blobRepairRead" /\ wdoc' = d /\ wix' = 1 /\ wkeep' = {version}
    /\ UNCHANGED <<vars, docs, txnDoc>>

BlobRepairRead ==
    /\ RepairIsWriterExcluded
    /\ wph = "blobRepairRead"
    /\ LET version == CHOOSE value \in wkeep : TRUE
       IN IF (\E source \in Blob : version \in blobLive[wdoc][source]
                                         /\ version \notin blobDamage[wdoc][source])
             \/ PubControl = "repair-unverified-blob"
          THEN wph' = "blobRepairRen" /\ wix' = 1 /\ UNCHANGED <<wdoc, wkeep>>
          ELSE NoWork
    /\ UNCHANGED <<vars, docs, txnDoc>>

BlobRepairRen ==
    /\ RepairIsWriterExcluded
    /\ wph = "blobRepairRen"
    /\ LET version == CHOOSE value \in wkeep : TRUE
       IN IF version \notin blobLive[wdoc][wix]
             \/ version \in blobDamage[wdoc][wix]
          THEN /\ blobLive' = [blobLive EXCEPT ![wdoc][wix] = @ \cup {version}]
               /\ blobDamage' = [blobDamage EXCEPT ![wdoc][wix] = @ \ {version}]
               /\ wph' = "blobRepairSync"
               /\ UNCHANGED <<wdoc, wix, wkeep>>
          ELSE IF wix < NBlob
               THEN blobLive' = blobLive /\ blobDamage' = blobDamage
                    /\ wph' = "blobRepairRen" /\ wix' = wix + 1
                    /\ UNCHANGED <<wdoc, wkeep>>
               ELSE blobLive' = blobLive /\ blobDamage' = blobDamage /\ NoWork
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobDur, prep,
                   removeNodes, nodeLive, nodeDur, txnDoc>>

BlobRepairSync ==
    /\ RepairIsWriterExcluded
    /\ wph = "blobRepairSync"
    /\ blobDur' = [blobDur EXCEPT ![wdoc][wix] = blobLive[wdoc][wix]]
    /\ IF wix < NBlob
       THEN wph' = "blobRepairRen" /\ wix' = wix + 1
            /\ UNCHANGED <<wdoc, wkeep, prep, txnDoc>>
       ELSE NoWork
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, prep,
                   removeNodes, nodeLive, nodeDur>>

StartScrub(p) ==
    /\ MaintenanceReady(p)
    /\ (healthy \/ log \notin {"begun", "prepared"})
    /\ wph' = "scrubList"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, txnDoc>>

ScrubList(p) ==
    /\ MaintenanceHolder(p) /\ wph = "scrubList"
    /\ wph' = "done" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {}
    /\ UNCHANGED <<vars, docs, txnDoc>>

StartScrubVisit(p) ==
    /\ MaintenanceReady(p)
    /\ (healthy \/ log \notin {"begun", "prepared"})
    /\ scrubListed # {}
    /\ wph' = "scrubVisit" /\ wdoc' = CHOOSE d \in scrubListed :
         ~\E earlier \in scrubListed : earlier < d
    /\ wix' = 1 /\ wkeep' = {}
    /\ UNCHANGED <<vars, docs, txnDoc>>

ScrubVisit(p) ==
    /\ MaintenanceHolder(p) /\ wph = "scrubVisit"
    /\ LET version == Majority(ptrLive[wdoc])
           repairedPointers == [ptrLive EXCEPT ![wdoc] =
               [replica \in Ptr |-> IF version \in Vers /\ ptrLive[wdoc][replica] = NoVal /\ nodeLive[wdoc][replica] /\ nodeDur[wdoc][replica]
                                    THEN version ELSE ptrLive[wdoc][replica]]]
           sourceExists == version \in Vers
               /\ \E replica \in Blob : version \in blobLive[wdoc][replica]
                                      /\ version \notin blobDamage[wdoc][replica]
           repairedBlobs == [document \in Docs |-> [replica \in Blob |->
               IF document = wdoc /\ sourceExists
               THEN blobLive[document][replica] \cup {version}
               ELSE blobLive[document][replica]]]
       IN /\ ptrLive' = repairedPointers
          /\ ptrDur' = ptrLive'
          /\ blobLive' = repairedBlobs
          /\ blobDur' = blobLive'
          /\ blobDamage' = [document \in Docs |-> [replica \in Blob |->
                 IF document = wdoc /\ sourceExists
                 THEN blobDamage[document][replica] \ {version}
                 ELSE blobDamage[document][replica]]]
    /\ wph' = "done" /\ UNCHANGED <<wdoc, wix, wkeep>>
    /\ UNCHANGED <<vars, prep, removeNodes, nodeLive, nodeDur, txnDoc>>

ScrubFails(p) ==
    /\ MaintenanceHolder(p) /\ wph = "scrubVisit"
    /\ wph' = "scrubFailed"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, txnDoc>>

BacklogEntry(d, version) == [doc |-> d, version |-> version]

BacklogContains(entry) ==
    \E index \in DOMAIN repairBacklog : repairBacklog[index] = entry

ReportedReadAfter(p, d) ==
    /\ ReadAfter(p)
    /\ pc[p] = "idle" /\ rphase[p] = "after1"
    /\ LET version == Majority(ptrLive[d])
       IN /\ version \in Vers
          /\ \E replica \in Blob : version \in blobLive[d][replica]
          /\ \E replica \in Blob : version \notin blobLive[d][replica]
          /\ wdoc' = d /\ wkeep' = {version}
    /\ UNCHANGED <<docs, wph, wix, txnDoc>>

StartReportedRepair(p) ==
    /\ MaintenanceReady(p)
    /\ repairBacklog # <<>>
    /\ wdoc' = repairBacklog[1].doc
    /\ wkeep' = {repairBacklog[1].version}
    /\ wix' = 1
    /\ wph' = IF repairBacklog[1].version \in NamedDocumentVersions(repairBacklog[1].doc)
              THEN "reportedDrain" ELSE "reportedRetry"
    /\ UNCHANGED <<vars, docs, txnDoc>>

ReportedDrain(p) ==
    /\ W(p) /\ pc[p] = "open" /\ wph = "reportedDrain"
    /\ LET version == CHOOSE value \in wkeep : TRUE
           sourceExists == \E replica \in Blob : version \in blobLive[wdoc][replica]
       IN /\ blobLive' = [d \in Docs |-> [replica \in Blob |->
                 IF d = wdoc /\ sourceExists
                 THEN blobLive[d][replica] \cup {version}
                 ELSE blobLive[d][replica]]]
          /\ blobDur' = blobLive'
    /\ wph' = "done"
    /\ UNCHANGED <<vars, ptrLive, ptrDur, prep, removeNodes,
                   nodeLive, nodeDur, wdoc, wix, wkeep, txnDoc>>

ReportedRepairFails(p) ==
    /\ W(p) /\ pc[p] = "open" /\ wph = "reportedDrain"
    /\ wph' = "reportedRetry"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, txnDoc>>

ReportedRetry(p) ==
    /\ W(p) /\ pc[p] = "open" /\ wph = "reportedRetry"
    /\ wph' = "done"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, txnDoc>>

\* EXTERNAL: power loss. Every document reverts to what was durable.
SCrash ==
    /\ Crash
    /\ ptrLive' = ptrDur
    /\ blobLive' = blobDur
    /\ prep' = IF log = "prepared" THEN prep ELSE NoPrep
    /\ wph' = "none" /\ wdoc' = 0 /\ wix' = 1 /\ wkeep' = {} /\ txnDoc' = 0
    /\ UNCHANGED <<ptrDur, blobDur>>

SIngestCrash ==
    /\ SCrash
    /\ stageLive' = stageDur
    /\ stageDamageLive' = stageDamageDur
    /\ stagePhase' = [p \in Procs |-> "idle"]
    /\ stageReplica' = [p \in Procs |-> 0]
    /\ stageCopyDamaged' = [p \in Procs |-> FALSE]
    /\ stageOwner' = 0
    /\ UNCHANGED <<blobDamage, stageVersion, stageDur, stageDamageDur, stageSwept>>

-----------------------------------------------------------------------------
(* A write's work on its document.                                         *)

PlanTxn(p, d, precondition, matches, effect) ==
    /\ W(p) /\ pc[p] = "open" /\ wph \in {"none", "planned"}
    /\ d \notin StagedDocuments
    /\ prep' = Append(prep, [doc |-> d, ver |-> V(p), effect |-> effect,
                           precondition |-> precondition,
                           expected |-> CASE precondition = "unconditional" -> NoVal
                                        [] precondition = "digest" ->
                                             IF matches THEN Majority(ptrLive[d]) ELSE ExpectedMismatch(p, d)
                                        [] OTHER -> NoVal,
                           fromStage |-> FALSE])
    /\ (precondition # "absent" \/ ~matches)
    /\ (precondition # "digest" \/ ~matches \/ Majority(ptrLive[d]) \in Vers)
    /\ wph' = "planned" /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur,
                                       removeNodes, nodeLive, nodeDur,
                                       wdoc, wix, wkeep, txnDoc>>

PlanSwapCollision(p, d) ==
    /\ W(p) /\ pc[p] = "open" /\ wph = "planned"
    /\ SwapSetHasUniqueTargets
    /\ d \in StagedDocuments
    /\ prep' = Append(prep, [doc |-> d, ver |-> V(p), effect |-> "remove",
                           precondition |-> "unconditional", expected |-> NoVal,
                           fromStage |-> FALSE])
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur,
                   removeNodes, nodeLive, nodeDur, wph, wdoc, wix, wkeep, txnDoc>>

PlannedRemovalPaths == {NamespaceRoot, DocumentEntry(1), DocumentBelow(1)}

PlanNodeRemoval(p, path) ==
    /\ W(p) /\ pc[p] = "open" /\ wph \in {"none", "planned"}
    /\ path \in PlannedRemovalPaths
    /\ path \notin PlannedRemovalTargets
    /\ removeNodes' = Append(removeNodes, path)
    /\ wph' = "planned"
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur, prep,
                   nodeLive, nodeDur, wdoc, wix, wkeep, txnDoc>>

ClearStage(p) ==
    /\ stageVersion' = Set(stageVersion, p, NoVal)
    /\ stageLive' = Set(stageLive, p, [replica \in Blob |-> FALSE])
    /\ stageDur' = Set(stageDur, p, [replica \in Blob |-> FALSE])
    /\ stageDamageLive' = Set(stageDamageLive, p, [replica \in Blob |-> FALSE])
    /\ stageDamageDur' = Set(stageDamageDur, p, [replica \in Blob |-> FALSE])
    /\ stagePhase' = Set(stagePhase, p, "idle")
    /\ stageReplica' = Set(stageReplica, p, 0)
    /\ stageCopyDamaged' = Set(stageCopyDamaged, p, FALSE)

StageStart(p) ==
    /\ ContentIngest /\ att[p] = "attached"
    /\ stageVersion[p] = NoVal /\ stagePhase[p] = "idle"
    /\ stageOwner # p /\ ingests < MaxWrites
    /\ stageVersion' = Set(stageVersion, p, 0)
    /\ ingests' = ingests + 1
    /\ stagePhase' = Set(stagePhase, p, "write")
    /\ stageReplica' = Set(stageReplica, p, 1)
    /\ stageCopyDamaged' = Set(stageCopyDamaged, p, FALSE)
    /\ stageSwept' = Set(stageSwept, p, FALSE)
    /\ UNCHANGED <<nonIngestExceptIngestCount, stageLive, stageDur,
                   stageDamageLive, stageDamageDur, stageOwner>>

StageWrite(p) ==
    /\ ContentIngest /\ att[p] = "attached" /\ stagePhase[p] = "write"
    /\ LET replica == stageReplica[p]
       IN /\ stageLive' = [stageLive EXCEPT ![p][replica] = TRUE]
          /\ stageDamageLive' = [stageDamageLive EXCEPT ![p][replica] = stageCopyDamaged[p]]
    /\ stagePhase' = Set(stagePhase, p, "sync")
    /\ UNCHANGED <<nonIngest, stageVersion, stageDur, stageDamageDur,
                   stageReplica, stageCopyDamaged, stageOwner, stageSwept>>

StageSync(p) ==
    /\ ContentIngest /\ att[p] = "attached" /\ stagePhase[p] = "sync"
    /\ LET replica == stageReplica[p]
       IN /\ stageDur' = [stageDur EXCEPT ![p][replica] = TRUE]
          /\ stageDamageDur' = [stageDamageDur EXCEPT ![p][replica] = stageCopyDamaged[p]]
    /\ stagePhase' = Set(stagePhase, p, "idle")
    /\ stageReplica' = Set(stageReplica, p, 0)
    /\ UNCHANGED <<nonIngest, stageVersion, stageLive, stageDamageLive,
                   stageCopyDamaged, stageOwner, stageSwept>>

StageCopy(p, replica, damaged) ==
    /\ ContentIngest /\ att[p] = "attached" /\ stageVersion[p] # NoVal
    /\ stagePhase[p] = "idle" /\ ~stageLive[p][replica]
    /\ stageOwner # p
    /\ \E source \in Blob : stageDur[p][source] /\ ~stageDamageDur[p][source]
    /\ (~damaged \/ damages < MaxDamages)
    /\ stageLive' = [stageLive EXCEPT ![p][replica] = TRUE]
    /\ stageDur' = [stageDur EXCEPT ![p][replica] = TRUE]
    /\ stageDamageLive' = [stageDamageLive EXCEPT ![p][replica] = damaged]
    /\ stageDamageDur' = [stageDamageDur EXCEPT ![p][replica] = damaged]
    /\ UNCHANGED <<nonIngestExceptDamage, stageVersion, stagePhase, stageReplica,
                   stageCopyDamaged, stageOwner, stageSwept>>

SweepStaging(p) ==
    /\ ContentIngest /\ stageVersion[p] # NoVal /\ stagePhase[p] = "idle"
    /\ stageOwner # p
    /\ ClearStage(p)
    /\ stageSwept' = Set(stageSwept, p, TRUE)
    /\ UNCHANGED <<nonIngest, stageOwner>>

PlanStagedTxn(p, d) ==
    /\ W(p) /\ ContentIngest /\ pc[p] = "open" /\ wph = "none"
    /\ d \notin StagedDocuments /\ stageOwner = 0
    /\ (stageVersion[p] # NoVal \/ stageSwept[p])
    /\ prep' = Append(prep, [doc |-> d,
                               ver |-> V(p),
                               effect |-> "write", precondition |-> "unconditional",
                               expected |-> NoVal, fromStage |-> TRUE])
    /\ wdoc' = d
    /\ wph' = IF stageSwept[p] \/ (\A replica \in Blob : ~stageDur[p][replica])
              THEN IF PubControl = "ingest-quorum-skipped" /\ \E replica \in Blob : stageLive[p][replica]
                   THEN "stagePlace" ELSE "planned"
              ELSE IF PubControl = "ingest-quorum-skipped" THEN "stagePlace" ELSE "stageQuorum"
    /\ stageOwner' = IF (stageSwept[p] \/ (\A replica \in Blob : ~stageDur[p][replica]))
                         /\ PubControl # "ingest-quorum-skipped"
                     THEN 0 ELSE p
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur, blobDamage,
                   removeNodes, nodeLive, nodeDur, wix, wkeep, txnDoc,
                   stageVersion, stageLive, stageDur, stageDamageLive, stageDamageDur,
                   stagePhase, stageReplica, stageCopyDamaged, stageSwept>>

StagingQuorum(p) ==
    2 * Cardinality({replica \in Blob : stageDur[p][replica]}) > NBlob

StageTopUp(p, replica, damaged) ==
    /\ W(p) /\ wph = "stageQuorum" /\ stageOwner = p
    /\ ~stageDur[p][replica]
    /\ \E source \in Blob : stageDur[p][source] /\ ~stageDamageDur[p][source]
    /\ (~damaged \/ damages < MaxDamages)
    /\ stageLive' = [stageLive EXCEPT ![p][replica] = TRUE]
    /\ stageDur' = [stageDur EXCEPT ![p][replica] = TRUE]
    /\ stageDamageLive' = [stageDamageLive EXCEPT ![p][replica] = damaged]
    /\ stageDamageDur' = [stageDamageDur EXCEPT ![p][replica] = damaged]
    /\ UNCHANGED <<nonIngestExceptDamage, stageVersion, stagePhase, stageReplica,
                   stageCopyDamaged, stageOwner, stageSwept>>

StageQuorumDone(p) ==
    /\ W(p) /\ wph = "stageQuorum" /\ stageOwner = p
    /\ (StagingQuorum(p) \/ PubControl = "ingest-quorum-skipped")
    /\ wph' = "stagePlace"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, txnDoc, ingest>>

PlaceStaged(p) ==
    /\ W(p) /\ wph = "stagePlace" /\ stageOwner = p
    /\ prep # NoPrep /\ prep[Len(prep)].fromStage
    /\ LET version == prep[Len(prep)].ver
           document == prep[Len(prep)].doc
       IN /\ blobLive' = [blobLive EXCEPT ![document] =
                         [replica \in Blob |->
                            IF stageLive[p][replica]
                            THEN @ [replica] \cup {version} ELSE @ [replica]]]
          /\ blobDur' = [blobDur EXCEPT ![document] =
                       [replica \in Blob |->
                          IF stageDur[p][replica]
                          THEN @ [replica] \cup {version} ELSE @ [replica]]]
          /\ blobDamage' = [blobDamage EXCEPT ![document] =
                          [replica \in Blob |->
                             IF stageLive[p][replica] /\ stageDamageLive[p][replica]
                             THEN @ [replica] \cup {version} ELSE @ [replica]]]
    /\ ClearStage(p)
    /\ wph' = "planned" /\ stageOwner' = 0
    /\ UNCHANGED <<vars, ptrLive, ptrDur, prep, removeNodes, nodeLive, nodeDur,
                   wdoc, wix, wkeep, txnDoc, stageSwept>>

\* A transaction's write ingests while it is begun.
AfterIngest == "staged"

SkipIng(p) ==
    /\ W(p) /\ wph = "skipIng"
    /\ IF txnDoc < Len(prep)
       THEN txnDoc' = txnDoc + 1 /\ wdoc' = prep[txnDoc + 1].doc
            /\ wix' = 1 /\ wph' = IngestPhase(txnDoc + 1)
       ELSE wph' = "staged" /\ UNCHANGED <<txnDoc, wdoc, wix>>
    /\ UNCHANGED <<vars, docs, wkeep>>

IngRen(p) ==
    /\ W(p) /\ wph = "ingRen" /\ pc[p] = "begun"
    /\ blobLive' = [blobLive EXCEPT ![wdoc][wix] = @ \cup {V(p)}]
    /\ wph' = "ingSync"
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobDur, prep, wdoc, wix, wkeep,
                   prep, txnDoc>>

IngSync(p) ==
    /\ W(p) /\ wph = "ingSync"
    /\ blobDur' = [blobDur EXCEPT ![wdoc][wix] = blobLive[wdoc][wix]]
    /\ IF wix < NBlob
          THEN wix' = wix + 1 /\ wph' = "ingRen"
               /\ UNCHANGED <<prep, txnDoc, wdoc>>
          ELSE IF txnDoc < Len(prep)
               THEN txnDoc' = txnDoc + 1 /\ wdoc' = prep[txnDoc + 1].doc
                    /\ wix' = 1 /\ wph' = IngestPhase(txnDoc + 1) /\ UNCHANGED prep
               ELSE wix' = 1 /\ wph' = AfterIngest
                    /\ UNCHANGED <<prep, txnDoc, wdoc>>
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, wkeep>>

\* The first rename is the first effect when nothing before it was.
PtrRen(p) ==
    /\ W(p) /\ wph = "ptrRen"
    /\ IF pc[p] \in {"open", "prepared"} THEN FirstEffect(p) ELSE UNCHANGED vars
    /\ ptrLive' = [ptrLive EXCEPT ![wdoc][wix] = V(p)]
    /\ wph' = "ptrSync"
    /\ UNCHANGED <<ptrDur, blobLive, blobDur, prep, wdoc, wix, wkeep,
                   prep, txnDoc>>

PtrSync(p) ==
    /\ W(p) /\ wph = "ptrSync"
    /\ ptrDur' = [ptrDur EXCEPT ![wdoc][wix] = ptrLive[wdoc][wix]]
    /\ IF wix < NPtr
          THEN wix' = wix + 1 /\ wph' = "ptrRen" /\ UNCHANGED vars
       ELSE wix' = 1 /\ wph' = "collRead" /\ LastEffect(p)
    /\ UNCHANGED <<ptrLive, blobLive, blobDur, prep, wdoc, wkeep,
                   prep, txnDoc>>

-----------------------------------------------------------------------------
(* Collection of what the write superseded, once its operation is done.    *)

CollNext ==
    IF txnDoc < Len(prep)
    THEN txnDoc' = txnDoc + 1 /\ wdoc' = prep[txnDoc + 1].doc
         /\ wix' = 1 /\ wph' = "collRead"
    ELSE txnDoc' = 0 /\ wdoc' = 0 /\ wix' = 1 /\ wph' = "done"

CollRead(p) ==
    /\ W(p) /\ pc[p] = "wrote" /\ wph = "collRead"
    /\ LET m == Majority(ptrLive[wdoc])
       IN  /\ wkeep' = IF m \in Vers THEN {m} ELSE {}
           /\ wph' = "collSync" /\ wix' = 1
           /\ UNCHANGED <<wdoc, txnDoc>>
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur, prep,
                   removeNodes, nodeLive, nodeDur>>
CollSync(p) ==
    /\ W(p) /\ wph = "collSync"
    /\ ptrDur' = [ptrDur EXCEPT ![wdoc][wix] = ptrLive[wdoc][wix]]
    /\ IF wix < NPtr
          THEN wix' = wix + 1 /\ wph' = "collSync"
          ELSE wix' = 1 /\ wph' = "collRem"
    /\ UNCHANGED <<vars, ptrLive, blobLive, blobDur, prep, wdoc, wkeep, txnDoc>>

CollReplicaNext ==
    IF wix < NBlob
    THEN wix' = wix + 1 /\ wph' = "collRem"
         /\ UNCHANGED <<txnDoc, wdoc>>
    ELSE CollNext

CollRem(p) ==
    /\ W(p) /\ wph = "collRem"
    /\ IF blobLive[wdoc][wix] \subseteq wkeep
          THEN CollReplicaNext /\ UNCHANGED blobLive
          ELSE /\ blobLive' = [blobLive EXCEPT ![wdoc][wix] = @ \cap wkeep]
               /\ wph' = "collFsync"
               /\ UNCHANGED <<wix, txnDoc, wdoc>>
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobDur, prep, wkeep>>

CollFsync(p) ==
    /\ W(p) /\ wph = "collFsync"
    /\ blobDur' = [blobDur EXCEPT ![wdoc][wix] = blobLive[wdoc][wix]]
    /\ CollReplicaNext
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, prep, wkeep>>

\* A collection that fails leaves the rest of the garbage behind.
CollFails(p) ==
    /\ W(p) /\ wph \in {"collRead", "collSync", "collRem", "collFsync"}
    /\ pc[p] = "wrote"
    /\ wph' = "done"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, prep, txnDoc>>

-----------------------------------------------------------------------------
(* Recovery's work on the documents, before it ends the log.               *)

RvCollected ==
    IF DurableRecoveryPhase = "collection" /\ txnDoc < Len(prep)
    THEN wph' = "rvCollRead" /\ txnDoc' = txnDoc + 1
         /\ wdoc' = prep[txnDoc + 1].doc /\ wix' = 1 /\ UNCHANGED prep
    ELSE IF DurableRecoveryPhase = "collection"
    THEN wph' = "txDone" /\ txnDoc' = 0 /\ wdoc' = 0 /\ wix' = 1
         /\ UNCHANGED prep
    ELSE wph' = "txDone" /\ txnDoc' = 0 /\ wdoc' = 0 /\ wix' = 1
         /\ UNCHANGED prep

\* What the roll-forward superseded is collected as a write's collection is: the
\* entry is synced on every replica, then every other version removed.
RvCollRead(p) ==
    /\ W(p) /\ wph = "rvCollRead"
    /\ LET m == Majority(ptrLive[wdoc])
       IN  IF m \in Vers
           THEN wkeep' = {m} /\ wph' = "rvCollSync" /\ wix' = 1
                /\ UNCHANGED <<wdoc, prep, txnDoc>>
            ELSE RvCollected /\ UNCHANGED wkeep
    /\ UNCHANGED <<vars, docs>>

RvCollSync(p) ==
    /\ W(p) /\ wph = "rvCollSync"
    /\ ptrDur' = [ptrDur EXCEPT ![wdoc][wix] = ptrLive[wdoc][wix]]
    /\ IF wix < NPtr
          THEN wix' = wix + 1 /\ wph' = "rvCollSync"
          ELSE wix' = 1 /\ wph' = "rvCollRem"
    /\ UNCHANGED <<vars, ptrLive, blobLive, blobDur, prep, wdoc, wkeep,
                   prep, txnDoc>>

RvCollNext ==
    IF wix < NBlob
    THEN wix' = wix + 1 /\ wph' = "rvCollRem"
         /\ UNCHANGED <<wdoc, prep, txnDoc>>
    ELSE RvCollected

RvCollRem(p) ==
    /\ W(p) /\ wph = "rvCollRem"
    /\ IF blobLive[wdoc][wix] \subseteq wkeep
          THEN RvCollNext /\ UNCHANGED blobLive
          ELSE /\ blobLive' = [blobLive EXCEPT ![wdoc][wix] = @ \cap wkeep]
               /\ wph' = "rvCollFsync"
               /\ UNCHANGED <<wix, wdoc, txnDoc>>
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobDur, prep, wkeep>>

RvCollFsync(p) ==
    /\ W(p) /\ wph = "rvCollFsync"
    /\ blobDur' = [blobDur EXCEPT ![wdoc][wix] = blobLive[wdoc][wix]]
    /\ RvCollNext
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, prep, wkeep>>

\* A rollback collects the targets `begin` names, which are the writes: a removal ingests nothing.
RbWrites(after) == {i \in DOMAIN prep : i > after /\ prep[i].effect = "write"}

RbCollectFrom(after) ==
    IF RbWrites(after) = {}
    THEN /\ wph' = (IF pc[lockHolder] = "recEnd" THEN "rvDone" ELSE "rbDone")
         /\ txnDoc' = 0 /\ wdoc' = 0
    ELSE LET next == CHOOSE i \in RbWrites(after) : \A j \in RbWrites(after) : i <= j
         IN wph' = "rbCollRead" /\ txnDoc' = next /\ wdoc' = prep[next].doc

RbBegin(holder) ==
    /\ W(holder) /\ pc[holder] \in {"begun", "ingested"}
    /\ wph \in {"none", "ingRen", "ingSync"}
    /\ stage' = 0
    /\ pc' = Set(pc, holder, "begun")
    /\ RbCollectFrom(0)
    /\ wix' = 1
    /\ UNCHANGED <<adm, req, coord, a, b, shared, log, ptgt,
                   handle, reader, terminatedIn, counts, docs, wkeep, prep>>

RbNext == RbCollectFrom(txnDoc) /\ wix' = 1

RbCollected == RbNext

RbCollRead(holder) ==
    /\ W(holder) /\ wph = "rbCollRead"
    /\ LET majority == Majority(ptrLive[wdoc])
       IN IF majority \in Vers
          THEN wkeep' = {majority} /\ wph' = "rbCollSync" /\ wix' = 1
               /\ UNCHANGED <<wdoc, prep, txnDoc>>
          ELSE RbCollected /\ UNCHANGED wkeep
    /\ UNCHANGED <<vars, docs>>

RbCollSync(holder) ==
    /\ W(holder) /\ wph = "rbCollSync"
    /\ ptrDur' = [ptrDur EXCEPT ![wdoc][wix] = ptrLive[wdoc][wix]]
    /\ IF wix < NPtr
          THEN wix' = wix + 1 /\ wph' = "rbCollSync"
          ELSE wix' = 1 /\ wph' = "rbCollRem"
    /\ UNCHANGED <<vars, ptrLive, blobLive, blobDur, prep, wdoc, wkeep,
                   prep, txnDoc>>

RbCollNext ==
    IF wix < NBlob
    THEN wix' = wix + 1 /\ wph' = "rbCollRem"
         /\ UNCHANGED <<txnDoc, wdoc>>
    ELSE RbNext

RbCollRem(holder) ==
    /\ W(holder) /\ wph = "rbCollRem"
    /\ IF blobLive[wdoc][wix] \subseteq wkeep
          THEN RbCollNext /\ UNCHANGED blobLive
          ELSE /\ blobLive' = [blobLive EXCEPT ![wdoc][wix] = @ \cap wkeep]
               /\ wph' = "rbCollFsync"
               /\ UNCHANGED <<wix, txnDoc, wdoc>>
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobDur, prep, wkeep>>

RbCollFsync(holder) ==
    /\ W(holder) /\ wph = "rbCollFsync"
    /\ blobDur' = [blobDur EXCEPT ![wdoc][wix] = blobLive[wdoc][wix]]
    /\ RbCollNext
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, prep, wkeep>>

RbCollFails(holder) ==
    /\ W(holder) /\ pc[holder] \in {"begun", "ingested"}
    /\ wph \in {"rbCollRead", "rbCollSync", "rbCollRem", "rbCollFsync"}
    /\ pc' = [p \in Procs |->
          IF Control = "double-fault-continues" THEN
              IF p = holder THEN "told" ELSE pc[p]
          ELSE IF p = holder THEN "halted" ELSE pc[p]]
    /\ att' = Set(att, holder, "off")
    /\ fence' = TRUE
    /\ lockHolder' = None /\ owner' = None
    /\ NoWork
    /\ UNCHANGED <<areq, lease, reg, schema, req, trusted, count, gen,
                   store, handle, reader, terminatedIn, counts, docs>>

\* A prepared transaction is rolled forward from its prepare record while the
\* contract makes its swaps.
TxBegin(p) ==
    /\ W(p) /\ pc[p] = "recSwap1" /\ wph = "none"
    /\ (prep # NoPrep \/ removeNodes # NoPrep)
    /\ txnDoc' = 1
    /\ wph' = IF prep = NoPrep THEN "nodeRen" ELSE ApplyTargetPhase(1, 1)
    /\ wdoc' = IF prep = NoPrep THEN 0 ELSE prep[1].doc
    /\ wix' = 1
    /\ UNCHANGED <<vars, docs, wkeep>>

TxRen(p) ==
    /\ W(p) /\ wph = "txRen"
    /\ IF pc[p] = "prepared" THEN FirstEffect(p) ELSE UNCHANGED vars
    /\ ptrLive' = [ptrLive EXCEPT ![wdoc][wix] =
                       IF prep[txnDoc].effect = "write" THEN prep[txnDoc].ver ELSE NoVal]
    /\ wph' = "txSync"
    /\ UNCHANGED <<ptrDur, blobLive, blobDur, prep, wdoc, wix, wkeep,
                   prep, txnDoc>>

TxSync(p) ==
    /\ W(p) /\ wph = "txSync"
    /\ ptrDur' = [ptrDur EXCEPT ![wdoc][wix] = ptrLive[wdoc][wix]]
    /\ IF wix < NPtr
          THEN wix' = wix + 1 /\ wph' = ApplyTargetPhase(txnDoc, wix + 1)
               /\ UNCHANGED <<txnDoc, wdoc>> /\ UNCHANGED vars
          ELSE IF txnDoc < Len(prep)
               THEN txnDoc' = txnDoc + 1 /\ wdoc' = prep[txnDoc + 1].doc
                    /\ wix' = 1 /\ wph' = ApplyTargetPhase(txnDoc + 1, 1) /\ UNCHANGED vars
               ELSE IF removeNodes # NoPrep
                    THEN wph' = "nodeRen" /\ txnDoc' = 1 /\ wdoc' = 0 /\ wix' = 1
                         /\ UNCHANGED vars
                    ELSE IF pc[p] = "writing"
                         THEN /\ LastEffect(p)
                              /\ txnDoc' = 1 /\ wdoc' = prep[1].doc /\ wix' = 1 /\ wph' = "collRead"
                         ELSE /\ wph' = "txDone" /\ txnDoc' = 1 /\ wdoc' = prep[1].doc
                              /\ wix' = 1 /\ UNCHANGED vars
    /\ UNCHANGED <<ptrLive, blobLive, blobDur, prep, wkeep>>

DirectoryIntentAppend(p) ==
    /\ W(p) /\ wph \in {"dirAppend", "dirAppendRepair"}
    /\ wph' = "dirAppendSync"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, txnDoc>>

DirectoryIntentTorn(p) ==
    /\ FailUnresolved(p) /\ wph = "dirAppend"
    /\ NoWork
    /\ UNCHANGED docs

DirectoryIntentSync(p) ==
    /\ W(p) /\ wph = "dirAppendSync"
    /\ wph' = "dirCreate"
    /\ UNCHANGED <<vars, docs, wdoc, wix, wkeep, txnDoc>>

DirectoryCreate(p) ==
    /\ W(p) /\ wph = "dirCreate"
    /\ wph' = "dirRename"
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur, prep,
                   removeNodes, nodeDur, wdoc, wix, wkeep, txnDoc>>

DirectoryRename(p) ==
    /\ W(p) /\ wph = "dirRename"
    /\ wph' = "txRen"
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur, prep,
                   removeNodes, nodeLive, wdoc, wix, wkeep, txnDoc>>

\* Leaves the intent record alone: the directory already exists, so nothing is created and
\* nothing truncates it.
DirectoryResync(p) ==
    /\ W(p) /\ wph = "dirResync"
    /\ wph' = "txRen"
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur, prep,
                   removeNodes, nodeLive, wdoc, wix, wkeep, txnDoc>>

NodeRen(p) ==
    /\ W(p) /\ wph = "nodeRen"
    /\ IF pc[p] = "prepared" THEN FirstEffect(p) ELSE UNCHANGED vars
    /\ wph' = "nodeSync"
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, prep,
                   removeNodes, nodeDur, wdoc, wix, wkeep, txnDoc>>

NodeSync(p) ==
    /\ W(p) /\ wph = "nodeSync"
    /\ IF wix < NPtr
       THEN wix' = wix + 1 /\ wph' = "nodeRen"
            /\ UNCHANGED <<txnDoc, wdoc>>
       ELSE IF txnDoc < Len(removeNodes)
            THEN txnDoc' = txnDoc + 1 /\ wix' = 1 /\ wph' = "nodeRen"
                 /\ UNCHANGED wdoc
            ELSE wph' = "nodeDone" /\ txnDoc' = 0 /\ wdoc' = 0 /\ wix' = 1
    /\ UNCHANGED <<vars, ptrLive, ptrDur, blobLive, blobDur, prep,
                   removeNodes, nodeLive, wkeep>>

NodeDone(p) ==
    /\ W(p) /\ wph = "nodeDone"
    /\ IF pc[p] = "writing"
       THEN LastEffect(p)
            /\ IF prep = NoPrep
               THEN wph' = "done" /\ txnDoc' = 0 /\ wdoc' = 0 /\ wix' = 1
               ELSE wph' = "collRead" /\ txnDoc' = 1 /\ wdoc' = prep[1].doc /\ wix' = 1
       ELSE wph' = "txDone" /\ txnDoc' = 1 /\ wdoc' = 0
            /\ wix' = 1 /\ UNCHANGED vars
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, prep, wkeep>>

-----------------------------------------------------------------------------

\* Records, under MixedWrites, each kind of write whose residue recovery has rolled forward.
TxnTargets ==
    /\ \/ (wph \in {"none", "planned"} /\ wph' = "planned")
       \/ removeNodes' = CASE wph = "planned" /\ wph' = "done" -> NoPrep
                           [] wph = "rbDone" /\ wph' = "done" -> NoPrep
                           [] wph = "done" /\ wph' = "none" -> NoPrep
                           [] wph = "txDone" /\ wph' = "none" -> NoPrep
                           [] OTHER -> removeNodes
    /\ nodeLive' = IF crashes' # crashes THEN nodeDur
                   ELSE IF wph = "dirCreate" /\ wph' = "dirRename"
                        THEN [d \in Docs |-> [r \in Ptr |-> IF r = wix THEN TRUE ELSE nodeLive[d][r]]]
                   ELSE IF wph = "nodeRen" /\ wph' = "nodeSync"
                        THEN [d \in Docs |-> [r \in Ptr |->
                                  IF r = wix /\ removeNodes[txnDoc] = NamespaceRoot
                                  THEN FALSE
                                  ELSE nodeLive[d][r]]]
                   ELSE nodeLive
    /\ nodeDur' = IF wph \in {"dirRename", "dirResync"} /\ wph' = "txRen"
                  THEN [d \in Docs |-> [r \in Ptr |-> IF r = wix THEN nodeLive[d][r] ELSE nodeDur[d][r]]]
                  ELSE IF wph = "nodeSync" /\ wph' \in {"nodeRen", "nodeDone"}
                       THEN [d \in Docs |-> [r \in Ptr |-> IF r = wix THEN nodeLive[d][r] ELSE nodeDur[d][r]]]
                       ELSE nodeDur

RequestIntent ==
    IF \E holder \in Procs : pc[holder] = "idle" /\ pc'[holder] = "waiting"
    THEN \E holder \in Procs, recovering \in BOOLEAN :
            /\ pc[holder] = "idle" /\ pc'[holder] = "waiting"
            /\ requestRecovery' = Set(requestRecovery, holder, recovering)
    ELSE requestRecovery' = [holder \in Procs |->
            IF \/ pc[holder] \in RecStates /\ pc'[holder] \in {"detached", "halted"}
               \/ pc[holder] \in {"closed", "told"} /\ pc'[holder] = "idle"
            THEN FALSE ELSE requestRecovery[holder]]

DirectoryState ==
    /\ directoryTorn' = CASE wph = "dirSync" /\ wph' = "dirDone" -> FALSE
                         [] wph = "dirAppend" /\ wph' = "none" -> TRUE
                         [] wph \in {"dirAppend", "dirAppendRepair"} /\ wph' = "dirAppendSync" -> FALSE
                         [] OTHER -> directoryTorn
    \* An append of a chain the live record already names adds nothing: a retry after a
    \* failure past the append would otherwise grow the record without bound.
    /\ directoryLive' = IF wph = "dirSync" /\ wph' = "dirDone" THEN 0
                         ELSE IF crashes' # crashes THEN directoryDurable
                         ELSE IF wph \in {"dirAppend", "dirAppendRepair"} /\ wph' = "dirAppendSync"
                              THEN IF wix \in directoryNamed THEN directoryLive ELSE directoryLive + 1
                         ELSE IF wph = "dirRename" /\ wph' = "txRen" THEN 0
                         ELSE IF wph = "dirClear" /\ wph' = "dirClearSync" THEN 0
                         ELSE directoryLive
    /\ directoryNamed' = IF wph = "dirSync" /\ wph' = "dirDone" THEN {}
                          ELSE IF crashes' # crashes THEN directoryNamedDurable
                          ELSE IF wph \in {"dirAppend", "dirAppendRepair"} /\ wph' = "dirAppendSync"
                               THEN directoryNamed \cup {wix}
                          ELSE IF wph = "dirRename" /\ wph' = "txRen" THEN {}
                          ELSE IF wph = "dirClear" /\ wph' = "dirClearSync" THEN {}
                          ELSE directoryNamed
    /\ directoryDurable' = IF wph = "dirSync" /\ wph' = "dirDone" THEN 0
                            ELSE IF wph = "dirAppendSync" /\ wph' = "dirCreate" THEN directoryLive
                            ELSE IF wph = "dirClearSync" /\ wph' = "dirDone" THEN directoryLive
                            ELSE directoryDurable
    /\ directoryNamedDurable' = IF wph = "dirSync" /\ wph' = "dirDone" THEN {}
                                 ELSE IF wph = "dirAppendSync" /\ wph' = "dirCreate" THEN directoryNamed
                                 ELSE IF wph = "dirClearSync" /\ wph' = "dirDone" THEN directoryNamed
                                 ELSE directoryNamedDurable

SpExistingNextCore ==
    \/ \E p \in Procs :
          \/ Quiet(Exit(p)) \/ Quiet(BeginAttach(p)) \/ Quiet(TakeGateS(p))
          \/ Quiet(TakeReaderS(p)) \/ Quiet(DropGate(p)) \/ Quiet(TakeWriterS(p))
          \/ SAdmit(p) \/ Quiet(GiveUp(p))
          \/ Quiet(Request(p)) \/ Quiet(Withdraw(p)) \/ Quiet(Lock(p)) \/ Quiet(SetFence(p))
          \/ Quiet(Record(p))
          \/ (Quiet(BeginOpen(p)) /\ ~requestRecovery[p]) \/ Quiet(EndOpen(p)) \/ Quiet(OpenFails(p))
          \/ SEndEmpty(p) \/ SFailUnresolved(p) \/ SBeginClose(p)
          \/ Quiet(EndClose(p)) \/ Quiet(CloseFails(p))
          \/ (Quiet(Release(p)) /\ ~requestRecovery[p]) \/ Quiet(Unlock(p))
          \/ \E d \in Docs, condition \in PreconditionChoices, matches \in BOOLEAN,
                effect \in {"write", "remove"} :
                PlanTxn(p, d, condition, matches, effect)
          \/ \E d \in Docs : PlanSwapCollision(p, d)
          \/ \E path \in PlannedRemovalPaths :
                PlanNodeRemoval(p, path)
          \/ SBegin(p) \/ SReject(p) \/ SIngest(p) \/ SkipIng(p)
              \/ SPrepare(p)
          \/ SAbort(p) \/ SEnd(p)
          \/ Quiet(ReadBefore(p)) \/ Quiet(ReadBefore2(p))
              \/ Quiet(ObserveA(p)) \/ Quiet(ObserveB(p))
              \/ Quiet(ReadAfter(p)) \/ Quiet(ReadAfter1(p)) \/ Quiet(ReadAfter2(p))
          \/ \E d \in Docs : ReportedReadAfter(p, d)
          \/ Quiet(Sweep(p)) \/ (Quiet(Quiesce(p)) /\ ~requestRecovery[p])
            \/ SRunStart(p) \/ SRunEnd(p) \/ RunUnitEnd(p)
            \/ SRecSwap1(p)
              \/ DirectorySync(p) \/ DirectoryClear(p) \/ DirectoryClearSync(p)
            \/ Quiet(RecSwap2(p)) \/ SRecEnd(p) \/ SRunComplete(p) \/ SRecoveryDone(p)
            \/ SRecSweep(p)
          \/ (STerminate(p) /\ ~ContentIngest)
          \/ IngRen(p) \/ IngSync(p)
          \/ PtrRen(p) \/ PtrSync(p)
          \/ CollRead(p) \/ CollSync(p) \/ CollRem(p) \/ CollFsync(p) \/ CollFails(p)
          \/ \E d \in Docs, version \in 0..gen :
                  \/ StartPointerRepair(p, d, version)
                  \/ StartBlobRepair(p, d, version)
          \/ MaintenanceEnd(p) \/ StartScrub(p) \/ ScrubList(p) \/ StartScrubVisit(p)
              \/ ScrubFails(p)
          \/ StartReportedRepair(p) \/ ReportedDrain(p)
              \/ ReportedRepairFails(p) \/ ReportedRetry(p)
          \/ RvCollRead(p) \/ RvCollSync(p) \/ RvCollRem(p) \/ RvCollFsync(p)
          \/ TxBegin(p) \/ DirectoryIntentAppend(p) \/ DirectoryIntentTorn(p)
          \/ DirectoryIntentSync(p) \/ DirectoryCreate(p) \/ DirectoryRename(p)
          \/ DirectoryResync(p)
          \/ TxRen(p) \/ TxSync(p)
          \/ NodeRen(p) \/ NodeSync(p) \/ NodeDone(p)
            \/ RbBegin(p) \/ RbCollRead(p) \/ RbCollSync(p)
            \/ RbCollRem(p) \/ RbCollFsync(p)
    \/ \E d \in Docs, replica \in Ptr : PointerDamage(d, replica)
    \/ \E d \in Docs, replica \in Blob, version \in 0..gen :
         BlobDamage(d, replica, version)
    \/ PointerRepairRead \/ PointerRepairRen \/ PointerRepairSync
    \/ BlobRepairRead \/ BlobRepairSync
    \/ (SCrash /\ ~ContentIngest)
    \/ Quiet(Terminal)

SpIngestNextCore ==
    \/ \E p \in Procs :
          \/ StageStart(p) \/ StageWrite(p) \/ StageSync(p) \/ SweepStaging(p)
          \/ \E d \in Docs : PlanStagedTxn(p, d)
          \/ StageQuorumDone(p) \/ PlaceStaged(p)
          \/ SIngestTerminate(p)
          \/ SIngestCrash
          \/ \E replica \in Blob, damaged \in BOOLEAN :
                \/ StageCopy(p, replica, damaged)
                \/ StageTopUp(p, replica, damaged)

SpBlobDamageNextCore ==
    \/ (BlobRepairRen /\ UNCHANGED ingest)
    \/ \E p \in Procs : ScrubVisit(p) /\ UNCHANGED ingest

SpNextCore ==
    \/ SpExistingNextCore /\ UNCHANGED ingest /\ UNCHANGED blobDamage
    \/ SpBlobDamageNextCore
    \/ SpIngestNextCore

WritesBounded == writes <= MaxWrites /\ ordinaryRequests <= MaxWrites

UnbudgetedStorageFaultOrderingFocus ==
    /\ WritesBounded
    /\ pc[2] = "new"

NodeRemovalAtAbsentDocumentFocus ==
    /\ WritesBounded
    /\ (prep = NoPrep
        \/ /\ Len(prep) = 1
           /\ prep[1].doc = 1
           /\ prep[1].effect = "remove"
           /\ prep[1].precondition = "unconditional")
    /\ (removeNodes = NoPrep \/ removeNodes = <<DocumentEntry(1)>>)

TwoNonRootRemovalsFocus ==
    /\ WritesBounded
    /\ prep = NoPrep
    /\ removeNodes \in {NoPrep, <<DocumentEntry(1)>>,
                        <<DocumentEntry(1), DocumentBelow(1)>>}

AbsentDigestRemovalFocus ==
    /\ WritesBounded
    /\ (prep = NoPrep \/ ( /\ Len(prep) = 1
                          /\ prep[1].doc = 1
                          /\ prep[1].effect = "remove"
                          /\ prep[1].precondition = "digest"))
    /\ removeNodes = NoPrep

RecoveryInterleaving == TRUE

\* The write budget is a guard: a step that would take either count past MaxWrites is not taken,
\* rather than generated and then discarded by the WritesBounded constraint. TLC never stored those
\* states, so the closure is the same; only the successors generated fall, by 4 percent in the
\* one-process HealthyTransactions closure.
OperationCounts ==
    /\ writes' = writes + Cardinality({holder \in Procs :
                    pc[holder] = "opening" /\ pc'[holder] = "open"})
    /\ ordinaryRequests' = ordinaryRequests + Cardinality({holder \in Procs :
                    pc[holder] = "idle" /\ pc'[holder] = "waiting" /\ ~requestRecovery'[holder]})
    /\ ingests' = ingests + Cardinality({client \in Procs :
                    stageVersion[client] = NoVal /\ stageVersion'[client] # NoVal})
    /\ writes' <= MaxWrites /\ ingests' <= MaxWrites /\ ordinaryRequests' <= MaxWrites

\* A storage fault is an I/O failure inside an operation. Client abandonment and a
\* host process termination are separate controls and are not charged here.
StorageFaultStep ==
    \E p \in Procs :
        \/ SFailUnresolved(p)
        \/ SPrepareFails(p)
        \/ SRollbackFails(p)
        \/ RbCollFails(p)
        \/ RecoveryUnitFails(p)
        \/ CollFails(p)
        \/ DirectoryIntentTorn(p)
        \/ ScrubFails(p)
        \/ ReportedRepairFails(p)

StorageFaultBudget ==
    /\ IF ~StorageFaultsBudgeted
       THEN storageFaults' = 0
       ELSE /\ storageFaults' = storageFaults + IF StorageFaultStep THEN 1 ELSE 0
            /\ storageFaults' <= MaxStorageFaults

ExternalDamageStep ==
    /\ crashes' = crashes /\ lockHolder = None
    /\ wph = "none" /\ wph' = "none"
    /\ (ptrLive' # ptrLive \/ blobLive' # blobLive)

IngestDamageStep ==
    \E p \in Procs, replica \in Blob :
        \/ (~stageDamageLive[p][replica] /\ stageDamageLive'[p][replica])
        \/ (~stageDamageDur[p][replica] /\ stageDamageDur'[p][replica])

DamageCount ==
    damages' = damages + IF ExternalDamageStep \/ IngestDamageStep THEN 1 ELSE 0

ScrubVisitUnrepairable ==
    /\ wph = "scrubVisit"
    /\ (\/ (\A replica \in Ptr : ptrLive[wdoc][replica] = NoVal)
           /\ PubControl = "scrub-reports-removed"
        \/ ~(\A replica \in Ptr : ptrLive[wdoc][replica] = NoVal)
           /\ \/ Majority(ptrLive[wdoc]) \notin Vers
              \/ \A replica \in Blob : Majority(ptrLive[wdoc]) \notin blobLive[wdoc][replica])

ScrubState ==
    /\ scrubListed' = CASE wph # "scrubList" /\ wph' = "scrubList" -> Docs
                            [] wph = "scrubVisit" /\ wph' = "done" -> scrubListed \ {wdoc}
                            [] OTHER -> scrubListed
    /\ scrubUnrepairable' = CASE wph # "scrubList" /\ wph' = "scrubList" -> {}
                                   [] wph = "scrubVisit" /\ wph' = "done"
                                       /\ ScrubVisitUnrepairable ->
                                            scrubUnrepairable \cup {wdoc}
                                   [] OTHER -> scrubUnrepairable

BacklogReadStep ==
    /\ \E p \in Procs : rphase[p] = "after1" /\ rphase'[p] = "none"
    /\ wdoc' \in Docs /\ wkeep' # {}

\* The in-memory backlog is lost with any instance that ends: an exit, a termination, a
\* crash, a halt at a double fault, or a failed recovery unit that detaches.
BacklogLost ==
    \/ crashes' # crashes
    \/ \E p \in Procs : pc[p] # "exited" /\ pc'[p] = "exited"
    \/ \E p \in Procs : pc[p] # "terminated" /\ pc'[p] = "terminated"
    \/ \E p \in Procs : pc[p] # "halted" /\ pc'[p] = "halted"
    \/ \E p \in Procs : pc[p] \in RecStates /\ pc'[p] = "detached"

BacklogEntryFromRead ==
    BacklogEntry(wdoc', CHOOSE version \in wkeep' : TRUE)

BacklogState ==
    /\ repairBacklog' = CASE BacklogLost -> <<>>
                          [] BacklogReadStep /\ ~BacklogContains(BacklogEntryFromRead) ->
                               IF MaxBacklog = 0 THEN repairBacklog
                               ELSE IF Len(repairBacklog) = MaxBacklog
                                    THEN Tail(repairBacklog) \o <<BacklogEntryFromRead>>
                                    ELSE repairBacklog \o <<BacklogEntryFromRead>>
                          [] wph = "reportedDrain" /\ wph' = "done" ->
                               IF repairBacklog = <<>> THEN <<>> ELSE Tail(repairBacklog)
                          [] wph = "reportedRetry" /\ wph' = "done" ->
                               IF repairBacklog = <<>> THEN <<>>
                               ELSE Tail(repairBacklog) \o <<repairBacklog[1]>>
                          [] OTHER -> repairBacklog
    /\ backlogDropped' = CASE BacklogLost -> 0
                            [] BacklogReadStep /\ MaxBacklog > 0
                                 /\ Len(repairBacklog) = MaxBacklog
                                 /\ ~BacklogContains(BacklogEntryFromRead) ->
                                     backlogDropped + 1
                            [] OTHER -> backlogDropped

SpStepFrame ==
    MarkerFrame /\ RequestIntent /\ TxnTargets /\ DirectoryState
    /\ RecoveryInterleaving /\ OperationCounts /\ DamageCount /\ StorageFaultBudget
    /\ ScrubState /\ BacklogState

\* A double fault that ends its instance -- a halt, or a failed recovery unit that detaches --
\* ends its staging handle with it, so a reopened instance starts with none in flight.
SpDoubleFault ==
    /\ \E p \in Procs :
          /\ \/ SPrepareFails(p)
             \/ SRollbackFails(p)
             \/ RbCollFails(p)
             \/ RecoveryUnitFails(p)
          /\ IF pc'[p] \in {"halted", "detached"}
             THEN StagingHandleEnds(p)
             ELSE UNCHANGED <<stagePhase, stageReplica, stageCopyDamaged, stageOwner>>
    /\ UNCHANGED <<blobDamage, stageVersion, stageLive, stageDur, stageDamageLive,
                   stageDamageDur, stageSwept>>

SpTransactionalStep ==
    \/ TransactionalStep
    \/ \E p \in Procs :
          \/ SBegin(p) \/ SReject(p) \/ SIngest(p) \/ SPrepare(p) \/ SAbort(p) \/ SEnd(p)
          \/ SEndEmpty(p) \/ SBeginClose(p) \/ IngRen(p) \/ IngSync(p) \/ PtrRen(p) \/ PtrSync(p)
          \/ (pc[p] \notin RecStates /\ (TxRen(p) \/ TxSync(p) \/ NodeRen(p) \/ NodeSync(p) \/ NodeDone(p)))
          \/ \E d \in Docs, condition \in PreconditionChoices, matches \in BOOLEAN,
                effect \in {"write", "remove"} : PlanTxn(p, d, condition, matches, effect)
          \/ \E d \in Docs : PlanSwapCollision(p, d)
          \/ \E path \in PlannedRemovalPaths : PlanNodeRemoval(p, path)

SpNext ==
    (SpNextCore \/ SpDoubleFault) /\ SpStepFrame
    /\ (healthy \/ Control \in {"double-fault-continues", "double-fault-transactional"} \/ ~SpTransactionalStep)

SpSpec == SpInit /\ [][SpNext]_spvars

SpFileNext == SpNext /\ (crashes' # crashes /\ ~fence => ~fence')

SpFileSpec == SpInit /\ [][SpFileNext]_spvars

\* Under shared coordination the completion unit's count publication is an atomic step that
\* cannot fail, so neither a stop nor a failed unit is taken there; a stop also needs an I/O step.
SpSharedAdmissible ==
    ~\E holder \in Procs :
        /\ pc[holder] \in RecStates
        /\ \/ pc'[holder] = "told" /\ (wph' = wph \/ DurableRecoveryPhase = "completion")
           \/ DurableRecoveryPhase = "completion" /\ RecoveryUnitFails(holder)

SpSharedNext == SpNext /\ SpSharedAdmissible

SpSharedSpec == SpInit /\ [][SpSharedNext]_spvars

\* Fairness for every client except process 1, which may stall indefinitely at any point.
SpStallProgressStep(p) ==
    /\ healthy
    /\ \/ (\/ Quiet(Withdraw(p))
           \/ Quiet(GiveUp(p))
           \/ Quiet(DropGate(p))
           \/ SAdmit(p)
           \/ Quiet(ReadBefore2(p))
           \/ Quiet(ObserveA(p))
           \/ Quiet(ObserveB(p))
           \/ Quiet(ReadAfter(p))
           \/ Quiet(ReadAfter1(p))
           \/ Quiet(ReadAfter2(p)))
          /\ UNCHANGED <<ingest, blobDamage>>
       \/ StageWrite(p)
       \/ StageSync(p)
    /\ SpStepFrame

SpStallFairSpec ==
    SpSpec /\ \A p \in Procs \ {1} : WF_spvars(SpStallProgressStep(p))

\* Audience: client. When another client stalls, a waiting writer's request ends
\* (granted or withdrawn). Shows through: a client waiting for exclusion never hangs.
AWaitersRequestEndsDespiteStall ==
    \A p \in Procs \ {1} : (pc[p] = "waiting") ~> (pc[p] # "waiting")

\* Audience: client. When another client stalls, a read in progress completes
\* (accepted or rejected). Shows through: a read never hangs on a stalled writer.
AReadCompletesDespiteStall ==
    \A p \in Procs \ {1} : (rphase[p] # "none") ~> (rphase[p] = "none")

\* Audience: client. When another client stalls, an in-progress staged ingest
\* finishes its local write and sync steps. Shows through: streaming ingest never
\* blocks on a stalled writer.
AnIngestCompletesDespiteStall ==
    \A p \in Procs \ {1} :
        (stagePhase[p] \in {"write", "sync"})
            ~> (stagePhase[p] = "idle" \/ pc[p] \in {"exited", "terminated"})

-----------------------------------------------------------------------------
(* Properties.                                                             *)

\* Audience: internal.
\* A budgeted configuration can take its first storage fault.
Witness_AStorageFaultIsTaken == [][storageFaults = 0]_spvars

Witness_UnbudgetedStorageFaultOrdering ==
    [][~(SpDoubleFault /\ ~StorageFaultsBudgeted
         /\ \E holder \in Procs : holder # lockHolder /\ pc[holder] = "new"
             /\ ENABLED BeginAttach(holder))]_spvars

Witness_AWriterWaits ==
    ~(\E writer \in Procs :
        pc[writer] = "waiting" /\ lockHolder \in Procs /\ lockHolder # writer)

Witness_EachWriterPublishes ==
    ~(\A writer \in Procs :
        RoleOf[writer] = "writer"
            => mygen[writer] > 0 /\ \E d \in Docs : Majority(ptrDur[d]) = mygen[writer])

Witness_AReaderObservesAnotherClientsWrite ==
    [][~(\E p \in Procs :
        Accepted(p) /\ rseenA[p] > 0 /\ rseenA[p] # mygen[p])]_spvars

Witness_AClientTerminatesWhileWaiting ==
    [][~(\E p \in Procs :
        pc[p] = "waiting" /\ pc'[p] = "terminated")]_spvars

Witness_AHolderTerminatesBeforeBegin ==
    [][~(\E p \in Procs :
        W(p) /\ pc[p] \in {"held", "opening", "open"} /\ pc'[p] = "terminated")]_spvars

Witness_AHolderTerminatesBeforePrepare ==
    [][~(\E p \in Procs :
        W(p) /\ pc[p] \in {"begun", "ingested"} /\ pc'[p] = "terminated")]_spvars

Witness_AHolderTerminatesDuringSwaps ==
    [][~(\E p \in Procs :
        W(p) /\ pc[p] \in {"prepared", "writing"} /\ pc'[p] = "terminated")]_spvars

Witness_AHolderTerminatesDuringCollection ==
    [][~(\E p \in Procs :
        W(p) /\ wph \in {"collRead", "collSync", "collRem", "collFsync"}
        /\ pc'[p] = "terminated")]_spvars

Witness_AClientTerminatesMidIngestBesideExclusion ==
    [][~(\E p \in Procs :
        stagePhase[p] \in {"write", "sync"}
        /\ lockHolder \in Procs /\ lockHolder # p
        /\ pc'[p] = "terminated")]_spvars

Witness_ARecovererTerminatesDuringRecoveryStep ==
    [][~(\E p \in Procs :
        W(p) /\ pc[p] \in RecStates /\ pc'[p] = "terminated")]_spvars

\* Audience: internal. Publication work, including planning, cannot continue after a double fault.
SpNoTransactionalAfterDoubleFault == [][~healthy => ~SpTransactionalStep]_spvars

\* Audience: internal.
\* A halted instance has no staging in flight, and cannot start or continue staging.
HaltedInstancesDoNotStage ==
    \A p \in Procs : pc[p] = "halted" =>
        /\ stagePhase[p] = "idle"
        /\ ~ENABLED StageStart(p)
        /\ ~ENABLED StageWrite(p)
        /\ ~ENABLED StageSync(p)
        /\ \A replica \in Blob, damaged \in BOOLEAN : ~ENABLED StageCopy(p, replica, damaged)

\* Audience: internal.
DoubleFaultRecoveryEnabled ==
    \A p \in Procs : (~healthy /\ W(p) /\ pc[p] = "told" /\ requestRecovery[p]
                      /\ wph = "none" /\ fence) => ENABLED SRunStart(p)

\* Audience: internal.
DoubleFaultRepairEnabled ==
    \A p \in Procs, d \in Docs :
        (~healthy /\ W(p) /\ pc[p] = "told" /\ requestRecovery[p] /\ wph = "none"
         /\ \E replica \in Ptr : ptrLive[d][replica] = NoVal
         /\ Majority(ptrLive[d]) \in Vers /\ Majority(ptrLive[d]) <= gen)
            => ENABLED StartPointerRepair(p, d, Majority(ptrLive[d]))

\* Audience: internal.
DoubleFaultScrubEnabled ==
    \A p \in Procs : (~healthy /\ W(p) /\ pc[p] = "told" /\ requestRecovery[p]
                      /\ wph = "none" /\ log \notin {"begun", "prepared"})
        => ENABLED StartScrub(p)

\* Audience: internal.
RecoveryUnitFailureEndsOnlyItsInstance ==
    [][\A holder \in Procs :
        (pc[holder] \in RecStates /\ pc'[holder] = "halted") =>
            /\ ~healthy' /\ fence' /\ lockHolder' = None /\ owner' = None
            /\ att'[holder] = "off"
            /\ \A other \in Procs \ {holder} : pc'[other] = pc[other] /\ att'[other] = att[other]]_spvars

Witness_AWriteSucceedsAfterDoubleFaultRecovery ==
    ~(healthy /\ \E failed, writer \in Procs : failed # writer /\ pc[failed] = "halted"
         /\ pc[writer] = "wrote")

Witness_RepairAfterDoubleFault == ~(~healthy /\ wph \in RepairPhases)
Witness_ScrubAfterDoubleFault == ~(~healthy /\ wph \in {"scrubList", "scrubVisit"})

Witness_ARecoveryRetriesAfterUnitFailure ==
    ~(~healthy /\ \E failed, recoverer \in Procs : failed # recoverer
        /\ pc[failed] = "halted" /\ pc[recoverer] \in RecStates)

\* The dedicated controls restrict the double fault to a failed prepare's rollback.
PrepareRollbackWitnessConstraint ==
    /\ WritesBounded /\ writes <= 1
    /\ (pc[2] = "new" \/ \E p \in Procs : pc[p] = "halted")
    /\ (healthyMarker \/ pc[1] # "attaching")
    /\ (pc[2] = "waiting" => requestRecovery[2])
    /\ pc[1] \notin RecStates
    /\ wph \notin {"rbCollRead", "rbCollSync", "rbCollRem", "rbCollFsync", "rbDone",
                   "scrubList", "scrubVisit", "scrubFailed", "ptrRepairRead", "ptrRepairRen",
                   "ptrRepairSync", "blobRepairRead", "blobRepairRen", "blobRepairSync",
                   "reportedDrain", "reportedRetry"}

Witness_PrepareRollbackFailureRecovers ==
    [][~(healthy /\ log = "empty" /\ \E failed, recoverer \in Procs :
        failed # recoverer /\ pc[failed] = "halted" /\ mygen[failed] # NoVal
        /\ pc[recoverer] = "closed" /\ requestRecovery[recoverer])]_spvars

\* Audience: internal.
\* A budgeted storage fault spends exactly one unit; an unbudgeted one spends none.
StorageFaultUsesItsBudget ==
    [][StorageFaultStep =>
        IF StorageFaultsBudgeted
        THEN storageFaults' = storageFaults + 1
        ELSE storageFaults' = 0]_spvars

\* Audience: internal.
\* Every Store-level double fault leaves the healthy marker absent.
DoubleFaultsMarkStoreUnhealthy ==
    [][
        \A holder \in Procs :
            (\/ pc[holder] \in {"begun", "ingested"}
                 /\ (pc'[holder] = "told" \/ pc'[holder] = "halted")
                 /\ log' = "begun"
             \/ pc[holder] \in RecStates
                 /\ (pc'[holder] = "detached" \/ pc'[holder] = "halted")
            ) => ~healthy'
    ]_spvars

\* Audience: client. After any crash, the version a document is published at still has its
\* content. Shows through: a read of a document after a crash.
DurablePointerHasBlob ==
    \A d \in Docs :
        Majority(ptrDur[d]) \in Vers => \E k \in Blob : Majority(ptrDur[d]) \in blobDur[d][k]

\* Audience: client. The version a document is published at always has its content for a reader.
\* Shows through: a read of a document.
LivePointerHasBlob ==
    \A d \in Docs :
        Majority(ptrLive[d]) \in Vers => \E k \in Blob : Majority(ptrLive[d]) \in blobLive[d][k]

\* Audience: client. A prepared transaction that names staged content has a durable body quorum.
\* Shows through: acceptance of the transaction.
PreparedIngestHasDurableQuorumStep ==
    (log # "prepared" /\ log' = "prepared") =>
        \A index \in DOMAIN prep' :
            \/ ~prep'[index].fromStage
            \/ 2 * Cardinality({replica \in Blob :
                    prep'[index].ver \in blobDur'[prep'[index].doc][replica]}) > NBlob

\* Audience: client. A prepared transaction that names staged content has a durable body quorum.
\* Shows through: acceptance of the transaction.
PreparedIngestHasDurableQuorum ==
    [][PreparedIngestHasDurableQuorumStep]_spvars

\* Audience: client. A document read has a healthy body replica, even when a copied replica is damaged.
\* Shows through: a verified read after staged content is named.
NamedContentHasAHealthyReplica ==
    \A d \in Docs :
        Majority(ptrLive[d]) \in Vers =>
            \E replica \in Blob : Majority(ptrLive[d]) \in blobLive[d][replica]
                                /\ Majority(ptrLive[d]) \notin blobDamage[d][replica]

\* Audience: internal.
LivePointersHaveTheirNode ==
    \A d \in Docs, replica \in Ptr : ptrLive[d][replica] \in Vers => nodeLive[d][replica]

\* Audience: internal.
DurablePointersHaveTheirNode ==
    \A d \in Docs, replica \in Ptr : ptrDur[d][replica] \in Vers => nodeDur[d][replica]

\* Audience: client. A read is never told to wait for a writer that does not exist. Shows through:
\* the outcome of a read.
\* STRANDED-VOTE: with nobody holding writer exclusion, every document has a majority.
EveryDocumentHasAMajority ==
    (lockHolder = None /\ \A d \in Docs, replica \in Ptr : ptrLive[d][replica] # NoVal)
        => \A d \in Docs : Majority(ptrLive[d]) # NoMajority

\* Audience: client. Once recovery has run, the version a document reads as is the one a crash
\* would leave, and it changes only by a write. Shows through: a read after a write whose holder
\* was told recovery is required, once recovery has run.
OutcomeIsFixedOnceRecovered ==
    (lockHolder = None /\ owner = None /\ ~fence /\ trusted)
        => /\ prep = NoPrep
           /\ \A d \in Docs : Majority(ptrLive[d]) = Majority(ptrDur[d])

\* A unit starts when its holder leaves "held" or "told" for a recovery state; whether it had
\* anything to do is judged then. Within a unit the work can remove the reason for recovery --
\* the completion publishes the trusted state before clearing the fence -- so the judgement is
\* of the step that starts a unit, not of every state inside one.
ARecoveryWithNothingToDoDoesNotStartAUnitStep ==
    \A holder \in Procs :
        (pc[holder] \in {"held", "told"} /\ pc'[holder] \in RecStates)
            => ~(requestRecovery[holder] /\ StoreRootSettled /\ ~Reported)

\* Audience: client. A recovery step that acquires exclusion after all work is gone ends there,
\* without starting publication, collection or completion work. Shows through: a completed
\* recovery that did no work.
ARecoveryWithNothingToDoDoesNotStartAUnit ==
    [][ARecoveryWithNothingToDoDoesNotStartAUnitStep]_spvars

\* Audience: internal.
\* A holder that is not told recovery is required finds every document settled, so the
\* guard's work at the start of a write -- a settle or a resolve -- has nothing to do.
AHealthyHolderFindsEveryDocumentSettled ==
    \A p \in Procs :
        (W(p) /\ pc[p] \in {"held", "open", "begun"} /\ wph = "none")
            => /\ prep = NoPrep
               /\ \A d \in Docs : /\ ptrLive[d] = ptrDur[d]
                                 /\ (Unanimous(ptrLive[d]) \/ damages > 0)

OnlyAHolderChangesADocumentStep ==
    (docs' # docs /\ crashes' = crashes /\ damages' = damages) => \E p \in Procs : W(p)

\* Audience: internal.
\* Only the holder of writer exclusion changes a document; a crash only loses what was not
\* durable. Attaching, the open of a handle, changes nothing.
OnlyAHolderChangesADocument == [][OnlyAHolderChangesADocumentStep]_spvars

\* Audience: internal.
RepairHoldsExclusionWithAnOddCount ==
    wph \in RepairPhases => RepairIsWriterExcluded
        /\ (Odd(Visible) \/ (~healthy /\ \E p \in Procs : W(p) /\ pc[p] = "told" /\ requestRecovery[p]))

\* Audience: internal.
RepairRefusesRecoveryRequired ==
    wph \in RepairPhases => ~healthy \/ ~\E p \in Procs : requestRecovery[p]

\* Audience: internal.
PointerRepairOnlyFillsTheMissingReplicaWithTheReadStep ==
    (wph = "ptrRepairRen" /\ ptrLive' # ptrLive)
       => \A d \in Docs, replica \in Ptr : ptrLive'[d][replica] # ptrLive[d][replica]
            => /\ ptrLive[d][replica] = NoVal
               /\ {ptrLive'[d][replica]} = wkeep
               /\ ptrLive'[d][replica] = Majority(ptrLive[wdoc])

\* Audience: internal.
PointerRepairOnlyFillsTheMissingReplicaWithTheRead ==
    [][PointerRepairOnlyFillsTheMissingReplicaWithTheReadStep]_spvars

\* Audience: internal.
BlobRepairCopiesOnlyANamedVersionWithAVerifiedSourceStep ==
    (wph = "blobRepairRen" /\ blobLive' # blobLive)
       => LET version == CHOOSE value \in wkeep : TRUE
          IN /\ version \in NamedDocumentVersions(wdoc)
             /\ \E replica \in Blob : version \in blobLive[wdoc][replica]

\* Audience: internal.
BlobRepairCopiesOnlyANamedVersionWithAVerifiedSource ==
    [][BlobRepairCopiesOnlyANamedVersionWithAVerifiedSourceStep]_spvars

\* Audience: internal.
ScrubHoldsExclusionWithAnOddCount ==
    wph \in {"scrubList", "scrubVisit"} => \E p \in Procs : MaintenanceHolder(p)
        /\ (Odd(Visible) \/ (~healthy /\ pc[p] = "told" /\ requestRecovery[p]))

\* Audience: client. A document removed between listing and visiting is skipped, not reported as
\* damaged. Shows through: a scrub report after a concurrent removal.
ScrubDoesNotReportRemovedDocuments ==
    \A d \in scrubUnrepairable : ~\A replica \in Ptr : ptrLive[d][replica] = NoVal

ScrubVisitOnlyRepairsListedDamageStep ==
    (wph = "scrubVisit" /\ wph' = "done") =>
        /\ wdoc \in scrubListed
        /\ \A d \in Docs, replica \in Ptr : ptrLive'[d][replica] # ptrLive[d][replica]
              => d = wdoc /\ ptrLive[d][replica] = NoVal
                 /\ ptrLive'[d][replica] = Majority(ptrLive[d])
        /\ \A d \in Docs, replica \in Blob, version \in 0..gen :
              version \in blobLive'[d][replica] /\ version \notin blobLive[d][replica]
              => d = wdoc /\ version = Majority(ptrLive[d])
                 /\ \E source \in Blob : version \in blobLive[d][source]

\* Audience: internal.
ScrubVisitOnlyRepairsListedDamage == [][ScrubVisitOnlyRepairsListedDamageStep]_spvars

\* Audience: internal.
RepairBacklogIsBoundedAndDistinct ==
    /\ Len(repairBacklog) <= MaxBacklog
    /\ Cardinality({repairBacklog[index] : index \in DOMAIN repairBacklog}) = Len(repairBacklog)

BacklogEvictionChangesNoReplicasStep ==
    backlogDropped' > backlogDropped => ptrLive' = ptrLive /\ blobLive' = blobLive

\* Audience: internal.
BacklogEvictionChangesNoReplicas == [][BacklogEvictionChangesNoReplicasStep]_spvars

ReportedDrainCopiesOnlyAVerifiedNamedBlobStep ==
    (wph = "reportedDrain" /\ wph' = "done") =>
        LET version == CHOOSE value \in wkeep : TRUE
        IN /\ version \in NamedDocumentVersions(wdoc)
           /\ \A d \in Docs, replica \in Blob :
                blobLive'[d][replica] # blobLive[d][replica]
                => d = wdoc
                   /\ (\/ version \in blobLive[d][replica]
                       \/ \E source \in Blob : version \in blobLive[d][source])

\* Audience: internal.
ReportedDrainCopiesOnlyAVerifiedNamedBlob ==
    [][ReportedDrainCopiesOnlyAVerifiedNamedBlobStep]_spvars

-----------------------------------------------------------------------------
(* Witnesses: each is violated by a reachable state or step it names.      *)

AScrubSkippedARemovedDocument ==
    /\ wph = "scrubVisit"
    /\ \A replica \in Ptr : ptrLive[wdoc][replica] = NoVal
    /\ wph' = "done"
    /\ ptrLive' = ptrLive /\ blobLive' = blobLive

Witness_AScrubSkippedARemovedDocument == [][~AScrubSkippedARemovedDocument]_spvars
AScrubRepairsAPointer == wph = "scrubVisit" /\ wph' = "done" /\ ptrLive' # ptrLive
Witness_AScrubRepairsAPointer == [][~AScrubRepairsAPointer]_spvars
AScrubRepairsABlob == wph = "scrubVisit" /\ wph' = "done" /\ blobLive' # blobLive
Witness_AScrubRepairsABlob == [][~AScrubRepairsABlob]_spvars
Witness_AScrubFailedWithWorkRemaining == ~(wph = "scrubFailed" /\ scrubListed # {})
Witness_AScrubCompleted == ~(writes > 0 /\ scrubListed = {} /\ wph = "done")
Witness_ABlobIsReported == ~(repairBacklog # <<>>)
Witness_ABacklogOverflows == ~(backlogDropped > 0)
Witness_AReportedBlobIsDrained ==
    [][~(wph = "reportedDrain" /\ wph' = "done" /\ blobLive' # blobLive)]_spvars
AReportFailsAndIsRequeued ==
    /\ wph = "reportedRetry" /\ wph' = "done"
    /\ repairBacklog' = Tail(repairBacklog) \o <<repairBacklog[1]>>
Witness_AReportIsRequeued == [][~AReportFailsAndIsRequeued]_spvars
ABacklogIsLost == repairBacklog # <<>> /\ repairBacklog' = <<>> /\ BacklogLost
Witness_ABacklogIsLost == [][~ABacklogIsLost]_spvars

Witness_AHaltLosesTheBacklog ==
    [][~(ABacklogIsLost /\ \E p \in Procs : pc[p] # "halted" /\ pc'[p] = "halted")]_spvars
AClientStagesBesideExclusion ==
    \E client \in Procs, holder \in Procs :
        client # holder /\ stageVersion[client] # NoVal /\ lockHolder = holder

Witness_AClientStagesBesideExclusion == ~AClientStagesBesideExclusion
Witness_AStagedCopyIsDamaged ==
    ~(\E p \in Procs, replica \in Blob : stageDamageDur[p][replica])
Witness_AStagedCopyStartsDamaged ==
    ~(\E p \in Procs : stagePhase[p] = "write" /\ stageCopyDamaged[p])
Witness_AStagedCopyBecomesDamaged ==
    ~(\E p \in Procs, replica \in Blob : stageDamageLive[p][replica])
Witness_AStagedCopyExists ==
    ~(\E p \in Procs : Cardinality({replica \in Blob : stageDur[p][replica]}) > 1)

ATransactionTopsUpStagedContent ==
    \E p \in Procs :
        /\ W(p) /\ wph = "stageQuorum"
        /\ Cardinality({replica \in Blob : stageDur'[p][replica]})
             > Cardinality({replica \in Blob : stageDur[p][replica]})

Witness_ATransactionTopsUpStagedContent ==
    [][~ATransactionTopsUpStagedContent]_spvars

ANamingOfSweptStagedContentIsRefused ==
    \E p \in Procs :
        /\ stageSwept[p] /\ pc[p] = "open" /\ pc'[p] = "wrote"
        /\ wph = "planned" /\ wph' = "done"
        /\ \E index \in DOMAIN prep : prep[index].fromStage
        /\ log' = log /\ ptrLive' = ptrLive /\ ptrDur' = ptrDur

Witness_ANamingOfSweptStagedContentIsRefused ==
    [][~ANamingOfSweptStagedContentIsRefused]_spvars

ADamagedIngestIsNamed ==
    log = "prepared" /\ \E index \in DOMAIN prep, d \in Docs, replica \in Blob :
        prep[index].fromStage /\ prep[index].doc = d
        /\ prep[index].ver \in blobDamage[d][replica]

Witness_ADamagedIngestIsNamed == ~ADamagedIngestIsNamed

ADamagedIngestIsRepaired ==
    \E d \in Docs, replica \in Blob, version \in 0..gen :
        version \in blobDamage[d][replica]
        /\ version \notin blobDamage'[d][replica]
        /\ wph = "blobRepairRen" /\ wph' = "blobRepairSync"

Witness_ADamagedIngestIsRepaired == [][~ADamagedIngestIsRepaired]_spvars

ADamagedIngestIsScrubbed ==
    \E d \in Docs, replica \in Blob, version \in 0..gen :
        version \in blobDamage[d][replica]
        /\ version \notin blobDamage'[d][replica]
        /\ wph = "scrubVisit" /\ wph' = "done"

Witness_ADamagedIngestIsScrubbed == [][~ADamagedIngestIsScrubbed]_spvars

Witness_APointerReplicaIsLost ==
    ~(\E d \in Docs, replica \in Ptr : ptrLive[d][replica] = NoVal)

Witness_APointerRepairSyncs == ~(wph = "ptrRepairSync")

Witness_ABlobReplicaIsLost ==
    ~(\E d \in Docs, replica \in Blob :
         Majority(ptrLive[d]) \in Vers
         /\ Majority(ptrLive[d]) \notin blobLive[d][replica])

Witness_ABlobRepairSyncs == ~(wph = "blobRepairSync")

ATransactionRejectsDigestMismatch ==
    \E p \in Procs :
        /\ SReject(p)
        /\ \E index \in DOMAIN prep :
             prep[index].precondition = "digest" /\ ~SwapPreconditionHolds(prep[index])
        /\ log' = log
        /\ ptrLive' = ptrLive /\ ptrDur' = ptrDur
        /\ blobLive' = blobLive /\ blobDur' = blobDur

Witness_ATransactionRejectsDigestMismatch ==
    [][~ATransactionRejectsDigestMismatch]_spvars

\* Audience: internal.
DigestPreconditionsNameVersions ==
    \A index \in DOMAIN prep : prep[index].precondition = "digest" => prep[index].expected \in Vers

Witness_AnAbsentDocumentRejectsDigestRemoval ==
    [][~(\E p \in Procs :
        /\ prep # NoPrep /\ prep[1].precondition = "digest" /\ prep[1].effect = "remove"
        /\ Majority(ptrLive[1]) \notin Vers /\ ~ENABLED SBegin(p)
        /\ SReject(p))]_spvars

ATransactionRejectsExpectedAbsent ==
    \E p \in Procs :
        /\ SReject(p)
        /\ \E index \in DOMAIN prep : prep[index].precondition = "absent"
        /\ log' = log
        /\ ptrLive' = ptrLive /\ ptrDur' = ptrDur
        /\ blobLive' = blobLive /\ blobDur' = blobDur

Witness_ATransactionRejectsExpectedAbsent ==
    [][~ATransactionRejectsExpectedAbsent]_spvars

Witness_ATransactionPlansDigestPreconditions ==
    ~(Len(prep) = 2 /\ \A index \in DOMAIN prep : prep[index].precondition = "digest")

Witness_ATransactionAcceptsDigestPreconditions ==
    ~(Len(prep) = 2 /\ log = "prepared"
      /\ \A index \in DOMAIN prep : prep[index].precondition = "digest")

Witness_ATransactionPreparesTwoDocuments ==
    ~(Len(prep) = 2 /\ log = "prepared")

Witness_ACrashLeavesTwoTransactionSwapsPrepared ==
    ~(crashes = 1 /\ Len(prep) = 2)

Witness_ARecoveryAppliesTheSecondTransactionSwap ==
    ~(\E p \in Procs : pc[p] = "recSwap1" /\ wph = "txRen" /\ txnDoc = 2)

Witness_ARecoveryRollsATransactionForward ==
    ~(wph = "txRen")

Witness_ARecoveryRollsBackAPreparedTransaction ==
    [][~(\E holder \in Procs :
        pc[holder] = "recEnd" /\ wph = "none" /\ log = "prepared"
            /\ Control = "recovery-rolls-back-a-prepared-transaction")]_spvars

Witness_ARecoveryCompletesAllUnits ==
    ~(\E holder \in Procs : pc[holder] = "closed")

Witness_ARecoveryRunEndsAfterAnotherCompletes ==
    ~(\E holder \in Procs :
        /\ requestRecovery[holder]
        /\ pc[holder] = "told"
        /\ StoreRootSettled /\ ~Reported
        /\ Cardinality({other \in Procs : requestRecovery[other]}) >= 2)

ARecoveryUnitFails ==
    \E holder \in Procs :
        pc[holder] \in RecStates
        /\ (pc'[holder] = "detached" \/ pc'[holder] = "halted")

Witness_ARecoveryUnitFails == [][~ARecoveryUnitFails]_spvars

Witness_ARecoveryCompletionFails ==
    [][~(\E holder \in Procs :
        DurableRecoveryPhase = "completion" /\ RecoveryUnitFails(holder))]_spvars

\* Nothing but a failed recovery unit detaches a process here, so a detached process is a
\* stopped instance; another instance has then completed recovery.
Witness_AnotherInstanceRecoversAfterAUnitFails ==
    ~(\E holder \in Procs : pc[holder] \in {"detached", "halted"} /\ ~fence /\ trusted)

Witness_ADirectoryDebtUnitRuns == ~(wph = "dirSync")

ADirectoryDebtUnitClearsTheRecord ==
    wph = "dirSync" /\ wph' = "dirDone"
        /\ directoryLive' = 0 /\ directoryDurable' = 0
        /\ directoryNamed' = {} /\ directoryNamedDurable' = {}

Witness_ADirectoryDebtUnitClearsTheRecord ==
    [][~ADirectoryDebtUnitClearsTheRecord]_spvars

ALiveRollbackCollects == wph = "rbCollRem" /\ blobLive' # blobLive

Witness_ALiveRollbackCollects == [][~ALiveRollbackCollects]_spvars

AWriteCollects == wph = "collRem" /\ blobLive' # blobLive

Witness_AWriteCollects == [][~AWriteCollects]_spvars

ARecoveryCollectsACommittedTransaction ==
    wph = "rvCollRem" /\ log = "ended" /\ blobLive' # blobLive

Witness_ARecoveryCollectsACommittedTransaction ==
    [][~ARecoveryCollectsACommittedTransaction]_spvars

ARollbackCollectionFailureRequiresRecovery ==
    /\ wph \in {"rbCollRead", "rbCollSync", "rbCollRem", "rbCollFsync"}
    /\ \E holder \in Procs :
        \/ pc'[holder] = "told" /\ pc[holder] # "told"
        \/ pc'[holder] = "halted"

Witness_ARollbackCollectionFailureRequiresRecovery ==
    [][~ARollbackCollectionFailureRequiresRecovery]_spvars

Witness_AWriterIsRefusedBetweenRecoveryUnits ==
    ~(\E writer, recoverer \in Procs :
        /\ writer # recoverer /\ W(writer) /\ pc[writer] = "told"
        /\ ~requestRecovery[writer]
        /\ requestRecovery[recoverer] /\ pc[recoverer] = "told")

AWriteRemoveCollisionIsRejected ==
    /\ lockHolder \in Procs
    /\ pc'[lockHolder] = "wrote" /\ pc[lockHolder] = "open"
    /\ wph = "planned" /\ ~SwapSetHasUniqueTargets

Witness_AWriteRemoveCollisionIsRejected ==
    [][~AWriteRemoveCollisionIsRejected]_spvars

AWriteBeneathRemovedNodeIsRejected ==
    /\ lockHolder \in Procs
    /\ pc'[lockHolder] = "wrote" /\ pc[lockHolder] = "open"
    /\ wph = "planned" /\ \E path \in PlannedRemovalTargets : RemovalIsBelowWrite(path)

Witness_AWriteBeneathRemovedNodeIsRejected ==
    [][~AWriteBeneathRemovedNodeIsRejected]_spvars

ARemovalAtExistingDocumentIsRejected ==
    /\ lockHolder \in Procs
    /\ pc'[lockHolder] = "wrote" /\ pc[lockHolder] = "open"
    /\ wph = "planned" /\ DocumentEntry(1) \in PlannedRemovalTargets
    /\ DocumentAfterTransaction(1)

Witness_ARemovalAtExistingDocumentIsRejected ==
    [][~ARemovalAtExistingDocumentIsRejected]_spvars

ARemovalBeneathExistingDocumentIsRejected ==
    /\ lockHolder \in Procs
    /\ pc'[lockHolder] = "wrote" /\ pc[lockHolder] = "open"
    /\ wph = "planned" /\ DocumentBelow(1) \in PlannedRemovalTargets
    /\ DocumentAfterTransaction(1)

Witness_ARemovalBeneathExistingDocumentIsRejected ==
    [][~ARemovalBeneathExistingDocumentIsRejected]_spvars

ANodeRemovalAtAnAbsentDocumentKeepsOtherDocumentsLive ==
    /\ wph = "nodeDone" /\ log = "prepared" /\ prep = NoPrep
    /\ DocumentEntry(1) \in PlannedRemovalTargets
    /\ Majority(ptrLive[1]) \notin Vers
    /\ \E document \in Docs \ {1} :
        /\ Majority(ptrLive[document]) \in Vers
        /\ \A replica \in Ptr : nodeLive[document][replica]

Witness_ANodeRemovalAtAnAbsentDocumentKeepsOtherDocumentsLive ==
    ~ANodeRemovalAtAnAbsentDocumentKeepsOtherDocumentsLive

Witness_ATransactionRemovesANode == ~(wph = "nodeDone" /\ log = "prepared")
Witness_TwoNonRootRemovalsComplete ==
    ~(wph = "nodeDone" /\ log = "prepared" /\ Len(removeNodes) = 2)

ATransactionEndsWithoutRecovery ==
    \E p \in Procs : pc[p] = "ended" /\ log = "ended" /\ ~fence

Witness_ATransactionEndsWithoutRecovery == ~ATransactionEndsWithoutRecovery
Witness_ARecoveryRemovesANode ==
    ~(\E p \in Procs : pc[p] = "recSwap1" /\ wph = "nodeDone")

ADirectoryIntentTears == wph = "dirAppend" /\ wph' = "none" /\ directoryTorn'
Witness_ADirectoryIntentTears == [][~ADirectoryIntentTears]_spvars

ADirectoryIntentIsRepaired == wph = "dirAppendRepair" /\ wph' = "dirAppendSync"
Witness_ADirectoryIntentIsRepaired == [][~ADirectoryIntentIsRepaired]_spvars

Witness_ADirectoryIsCreatedAndRenamed ==
    ~(wph = "txRen" /\ nodeDur[1][1])

Witness_ARecoveryCreatesADirectory ==
    ~(\E p \in Procs : pc[p] = "recSwap1" /\ wph = "dirAppend")

=============================================================================
