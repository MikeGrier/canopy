\* Copyright (c) Michael Grier.
---------------------------- MODULE PointerPublication ----------------------------
(***************************************************************************)
(* One document's transactional write, blob collection, crash, and reopen, *)
(* at the granularity of the store's individual Vfs calls                 *)
(* (the formal-model decision in crates/canopy/DESIGN-NOTES.md). Each     *)
(* action names the function it abstracts.                                 *)
(*                                                                         *)
(* Every step that calls the filesystem may instead fail (Fail), which     *)
(* ends the operation with an error before that step's effect. A crash     *)
(* (Crash) may happen between any two steps and reverts every live state   *)
(* to its durable state.                                                   *)
(*                                                                         *)
(* Pointer replicas hold a version or None. A pointer write renames into   *)
(* the live namespace and then fsyncs the parent, which is what makes it   *)
(* durable. Blob replicas hold sets of versions, made live by a rename and *)
(* durable by a shard fsync; removal is the reverse.                       *)
(*                                                                         *)
(* Control selects a fault to confirm the transaction properties detect it. *)
(*                                                                         *)
(* Maintenance adds the operations that read or repair a document without  *)
(* publishing to it -- a precondition check, a collection pass, a repair   *)
(* and a scrub -- and the loss of a pointer replica, which a repair fills  *)
(* with the vote's version.                                                *)
(*                                                                         *)
(* The transaction writes its begin record, prepares the pointer swap, its  *)
(* end record and the                                                     *)
(* collection that follows, and a recovery that rolls a prepared           *)
(* transaction forward. It runs the same guard as an unlogged write, and   *)
(* One that fails after its begin and before                              *)
(* its prepare is rolled back: what it ingested is collected and the log   *)
(* emptied.                                                                *)
(*                                                                         *)
(* Recovery ends by emptying the log.                                      *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets

CONSTANTS
    NPtr,               \* pointer replicas (GenesisConfig pointer_replica_count)
    NBlob,              \* blob replicas (GenesisConfig blob_replica_count)
    Versions,           \* bodies a write can place
    Initial,            \* the version durable everywhere at the start
    MaxWrites,          \* bound on writes, to keep the model finite
    MaxCrashes,         \* bound on crashes
    SyncBeforeCollect,  \* collect_document_blobs syncs the entry before deleting
    Maintenance,        \* checks, collection, repair and scrub, and a lost pointer replica
    Control             \* a fault to confirm the properties detect it

ASSUME Initial \in Versions
\* with_pointer_replica_count refuses an even count, so two values can never tie.
ASSUME NPtr \in Nat /\ NPtr % 2 = 1 /\ NBlob \in Nat \ {0}
ASSUME Control \in {"none", "logged-write-skips-the-guard",
                    "check-skips-the-settle", "collect-skips-the-settle",
                    "repair-skips-the-settle", "scrub-skips-the-settle"}
ASSUME Maintenance \in BOOLEAN
ASSUME Control \in {"check-skips-the-settle", "collect-skips-the-settle",
                    "repair-skips-the-settle", "scrub-skips-the-settle"} => Maintenance

None == "none"
NoMajority == "no-majority"
\* A transaction whose begin record is in the log, with no prepare record yet.
Begun == "begun"
Values == Versions \cup {None}
Ptr == 1..NPtr
Blob == 1..NBlob

VARIABLES
    ptrLive,     \* [Ptr -> Values]: the live namespace entry per replica
    ptrDur,      \* [Ptr -> Values]: what a crash would leave
    blobLive,    \* [Blob -> SUBSET Versions]: blob files present per replica
    blobDur,     \* [Blob -> SUBSET Versions]
    mode,        \* "up" | "down" (no open handle) | "recovering" (Store::open)
    task,        \* "none" | "write" | "recover"
    phase,       \* the next step of task
    ver,         \* the version the current write places
    idx,         \* the replica the current step is at
    keep,        \* the keep-set collection read from the namespace
    journalled,  \* an ended transaction for this document is still in the log
    txPrep,      \* the version a prepared transaction names, Begun, or None
    target,
    fenced,      \* "fence": writes refused until reopen (process memory)
    writes,
    crashes

vars == <<ptrLive, ptrDur, blobLive, blobDur, mode, task, phase, ver, idx, keep,
          journalled, txPrep, target, fenced, writes, crashes>>

-----------------------------------------------------------------------------
(* The pointer vote (namespace.rs read_pointer, pointer_majority): a value *)
(* held by a strict majority of replicas, absence included.                *)
Holding(f, v) == Cardinality({r \in Ptr : f[r] = v})
Majority(f) ==
    IF \E v \in Values : 2 * Holding(f, v) > NPtr
    THEN CHOOSE v \in Values : 2 * Holding(f, v) > NPtr
    ELSE NoMajority
Unanimous(f) == \A r \in Ptr : f[r] = f[1]

Writing == task = "txwrite"

\* A repair or a scrub: both fill a missing pointer replica with the vote's version.
Maintaining == task \in {"repair", "scrub"}

\* Where a recovery begins.
RecoverPhase ==
    IF txPrep \in Versions THEN "txRfRename"
    ELSE IF txPrep = Begun THEN "txRfEnd"
    ELSE "collRead"

\* Audience: internal.
TypeOK ==
    /\ ptrLive \in [Ptr -> Values]
    /\ ptrDur \in [Ptr -> Values]
    /\ blobLive \in [Blob -> SUBSET Versions]
    /\ blobDur \in [Blob -> SUBSET Versions]
    /\ mode \in {"up", "down", "recovering"}
    /\ task \in {"none", "txwrite", "rollback", "recover", "check", "collect", "repair",
                 "scrub"}
    /\ ver \in Versions
    /\ idx \in Ptr \cup Blob
    /\ keep \in SUBSET Versions
    /\ journalled \in BOOLEAN
    /\ txPrep \in Values \cup {Begun}
    /\ target \in Values
    /\ fenced \in BOOLEAN

Init ==
    /\ ptrLive = [r \in Ptr |-> Initial]
    /\ ptrDur = ptrLive
    /\ blobLive = [b \in Blob |-> {Initial}]
    /\ blobDur = blobLive
    /\ mode = "up"
    /\ task = "none"
    /\ phase = "none"
    /\ ver = Initial
    /\ idx = 1
    /\ keep = {}
    \* The write that placed Initial was a transaction whose ended record is
    \* still in the log, so every reopen re-runs its collection (store.rs recover).
    /\ journalled = TRUE
    /\ txPrep = None
    /\ target = Initial
    /\ fenced = FALSE
    /\ writes = 0
    /\ crashes = 0

-----------------------------------------------------------------------------
(* Ending an operation. A failed recovery fails Store::open. A failed      *)
(* write leaves the store up; under "fence" it also refuses further       *)
(* writes once any pointer replica has been renamed.                       *)
Finish ==
    /\ task' = "none"
    /\ phase' = "none"
    /\ mode' = IF mode = "recovering" THEN "up" ELSE mode

\* How an operation's last step ends it: a recovery and a rollback each empty the log first.
End ==
    CASE task = "recover"  -> phase' = "recReset" /\ UNCHANGED <<task, mode>>
      [] task = "rollback" -> phase' = "rbReset" /\ UNCHANGED <<task, mode>>
      [] OTHER             -> Finish

Publishing == phase = "ptrSync" \/ (phase = "ptrRename" /\ idx > 1)

\* apply.rs rollback_unprepared: a transaction write that fails after its begin record and before
\* its prepare record is durable is rolled back, collecting what it ingested and emptying the log.
RollsBack == task = "txwrite" /\ phase \in {"txBegin", "ingestRename", "ingestSync", "txPrepare"}

\* A failed rollback leaves the store needing recovery, which collects what the begin names. A
\* recovery empties the log best-effort, so that step cannot fail.
Fail ==
    /\ task # "none"
    /\ (task # "rollback" \/ txPrep = Begun)
    /\ phase # "recReset"
    /\ (task # "scrub" \/ phase # "repRead")
    /\ (~Maintaining \/ phase # "repRename" \/ \E r \in Ptr : ptrLive[r] = None)
    /\ IF RollsBack
          THEN /\ task' = "rollback" /\ idx' = 1
               /\ phase' = IF txPrep = Begun THEN "collRead" ELSE "rbReset"
               /\ UNCHANGED <<mode, txPrep>>
          ELSE /\ task' = "none" /\ phase' = "none"
               /\ mode' = IF mode = "recovering" \/ task = "recover"
                          THEN "down" ELSE mode
               /\ UNCHANGED txPrep
               /\ UNCHANGED idx
    /\ fenced' = fenced
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, ver, keep,
                   journalled, target, writes, crashes>>

-----------------------------------------------------------------------------
(* document.rs write_document_replicated: guard, ingest, publish, collect. *)
\* Where a write's own work begins: a transaction's with its begin record.
StartTx(v) ==
    /\ mode = "up" /\ task = "none" /\ writes < MaxWrites /\ ~fenced /\ txPrep = None
    /\ task' = "txwrite"
    /\ phase' = "txBegin"
    /\ ver' = v /\ idx' = 1
    /\ writes' = writes + 1
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, mode, keep, journalled, txPrep,
                   target, fenced, crashes>>

\* A check, a collection pass, a repair or a scrub of the document. Under the "record" guard it
\* settles a pending record first.
StartOp(k) ==
    /\ Maintenance
    /\ mode = "up" /\ task = "none" /\ txPrep = None
    /\ task' = k /\ idx' = 1
    /\ phase' = CASE k = "check"   -> "chkRead"
                    [] k = "collect" -> "collRead"
                    [] OTHER         -> "repRead"
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, mode, ver, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

\* blob.rs ingest_blob phase 3: rename the staged replica into its shard ...
IngestRename ==
    /\ Writing /\ phase = "ingestRename"
    /\ blobLive' = [blobLive EXCEPT ![idx] = @ \cup {ver}]
    /\ phase' = "ingestSync"
    /\ UNCHANGED <<ptrLive, ptrDur, blobDur, mode, task, ver, idx, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

\* ... then fsync the shard, replica by replica.
IngestSync ==
    /\ Writing /\ phase = "ingestSync"
    /\ blobDur' = [blobDur EXCEPT ![idx] = blobLive[idx]]
    /\ IF idx < NBlob
       THEN idx' = idx + 1 /\ phase' = "ingestRename"
       ELSE idx' = 1 /\ phase' = "txPrepare"
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, mode, task, ver, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

\* namespace.rs write_pointer: every replica staged first (a failure there is
\* Fail at the first rename), then per replica rename into place ...
PtrRename ==
    /\ Writing /\ phase = "ptrRename"
    /\ ptrLive' = [ptrLive EXCEPT ![idx] = ver]
    /\ phase' = "ptrSync"
    /\ UNCHANGED <<ptrDur, blobLive, blobDur, mode, task, ver, idx, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

\* ... and fsync the entry's parent.
PtrSync ==
    /\ Writing /\ phase = "ptrSync"
    /\ ptrDur' = [ptrDur EXCEPT ![idx] = ptrLive[idx]]
    /\ IF idx < NPtr
       THEN idx' = idx + 1 /\ phase' = "ptrRename"
       ELSE idx' = 1 /\ phase' = "txEnd"
    /\ UNCHANGED <<ptrLive, blobLive, blobDur, mode, task, ver, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

\* What follows a settled record: a write goes on to ingest, a recovery rolls a prepared
\* transaction forward, then goes to collection when a transaction ended, and otherwise it
\* is over.
-----------------------------------------------------------------------------
(* A transaction's write of the document, and recovery of one.             *)

\* apply.rs apply_transaction_gated: the begin appended and fsynced before anything is
\* ingested, names the document, so that recovery can collect what an unprepared transaction
\* left (D329).
TxBegin ==
    /\ task = "txwrite" /\ phase = "txBegin"
    /\ txPrep' = Begun
    /\ phase' = "ingestRename"
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, mode, task, ver, idx, keep, journalled,
                   target, fenced, writes, crashes>>

\* The prepare record is in the log, which is durable once appended.
TxPrepare ==
    /\ task = "txwrite" /\ phase = "txPrepare"
    /\ txPrep' = ver
    /\ phase' = "ptrRename"
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, mode, task, ver, idx, keep, journalled,
                   target, fenced, writes, crashes>>

\* The end record follows the last swap, and what the write superseded is then collected.
TxEnd ==
    /\ task = "txwrite" /\ phase = "txEnd"
    /\ txPrep' = None
    /\ journalled' = TRUE
    /\ phase' = "collRead"
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, mode, task, ver, idx, keep,
                   target, fenced, writes, crashes>>

\* Recovery sets every replica to the version the prepare record names, syncs each, and
\* then writes the end record.
TxRfRename ==
    /\ task = "recover" /\ phase = "txRfRename"
    /\ ptrLive' = [ptrLive EXCEPT ![idx] = txPrep]
    /\ phase' = "txRfSync"
    /\ UNCHANGED <<ptrDur, blobLive, blobDur, mode, task, ver, idx, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

TxRfSync ==
    /\ task = "recover" /\ phase = "txRfSync"
    /\ ptrDur' = [ptrDur EXCEPT ![idx] = ptrLive[idx]]
    /\ IF idx < NPtr
       THEN idx' = idx + 1 /\ phase' = "txRfRename"
       ELSE idx' = 1 /\ phase' = "txRfEnd"
    /\ UNCHANGED <<ptrLive, blobLive, blobDur, mode, task, ver, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

TxRfEnd ==
    /\ task = "recover" /\ phase = "txRfEnd"
    /\ txPrep' = None
    /\ UNCHANGED journalled
    /\ phase' = "collRead"
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, mode, task, ver, idx, keep,
                   target, fenced, writes, crashes>>

\* recovery.rs Completion: once every transaction is settled and collected the log is emptied,
\* best-effort, so a recovery's last step cannot fail.
RecReset ==
    /\ task = "recover" /\ phase = "recReset"
    /\ journalled' = FALSE /\ txPrep' = None
    /\ Finish
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, ver, idx, keep, target, fenced,
                   writes, crashes>>

\* The rollback empties the log (quiesce_commit_log), once what the begin names is collected.
RbReset ==
    /\ task = "rollback" /\ phase = "rbReset"
    /\ journalled' = FALSE /\ txPrep' = None
    /\ Finish
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, ver, idx, keep, target, fenced,
                   writes, crashes>>

\* A holder that is told recovery is required runs it without reopening the store.
Recover ==
    /\ mode = "up" /\ task = "none" /\ txPrep # None
    /\ task' = "recover" /\ idx' = 1 /\ phase' = RecoverPhase
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, mode, ver, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

-----------------------------------------------------------------------------
(* A check, a repair and a scrub, and the loss of a pointer replica.       *)

\* A precondition check reads the document and ends.
ChkRead ==
    /\ task = "check" /\ phase = "chkRead"
    /\ Finish
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, ver, idx, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

\* What follows a replica a repair has looked at: the next one, or the end.
RepNext ==
    IF idx < NPtr
    THEN idx' = idx + 1 /\ phase' = "repRename" /\ UNCHANGED <<task, mode>>
    ELSE Finish /\ UNCHANGED idx

\* store/repair.rs repair_pointer: read the vote again, and write its version to every replica
\* that has none.
RepRead ==
    /\ Maintaining /\ phase = "repRead"
    /\ LET m == Majority(ptrLive)
       IN  IF m \in Versions /\ \E r \in Ptr : ptrLive[r] = None
           THEN keep' = {m} /\ idx' = 1 /\ phase' = "repRename" /\ UNCHANGED <<task, mode>>
           ELSE Finish /\ UNCHANGED <<keep, idx>>
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, ver, journalled, txPrep, target,
                   fenced, writes, crashes>>

RepRename ==
    /\ Maintaining /\ phase = "repRename"
    /\ IF ptrLive[idx] = None
       THEN /\ ptrLive' = [ptrLive EXCEPT ![idx] = CHOOSE v \in keep : TRUE]
            /\ phase' = "repSync"
            /\ UNCHANGED <<task, mode, idx>>
       ELSE ptrLive' = ptrLive /\ RepNext
    /\ UNCHANGED <<ptrDur, blobLive, blobDur, ver, keep, journalled, txPrep, target,
                   fenced, writes, crashes>>

RepSync ==
    /\ Maintaining /\ phase = "repSync"
    /\ ptrDur' = [ptrDur EXCEPT ![idx] = ptrLive[idx]]
    /\ RepNext
    /\ UNCHANGED <<ptrLive, blobLive, blobDur, ver, keep, journalled, txPrep, target,
                   fenced, writes, crashes>>

\* EXTERNAL: a pointer replica of a document that is whole and settled is lost, live and
\* durable. The loss is the first fault; at most one replica is missing at a time.
Damage(r) ==
    /\ Maintenance
    /\ mode = "up" /\ task = "none" /\ txPrep = None
    /\ ptrLive = ptrDur /\ Unanimous(ptrLive)
    /\ \A p \in Ptr : ptrLive[p] # None
    /\ ptrLive' = [ptrLive EXCEPT ![r] = None]
    /\ ptrDur' = [ptrDur EXCEPT ![r] = None]
    /\ UNCHANGED <<blobLive, blobDur, mode, task, phase, ver, idx, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

-----------------------------------------------------------------------------
(* blob.rs collect_document_blobs, shared by a write and recovery.         *)

Coll(s, step) == step

CollDone(s) == End /\ UNCHANGED idx

\* Read the keep-set from the live namespace. Every replica absent keeps
\* nothing; a majority keeps its version; anything else skips collection.
CollectFrom(s, k) ==
    /\ keep' = k
    /\ idx' = 1
    /\ phase' = Coll(s, IF SyncBeforeCollect THEN "collSync" ELSE "collRemove")
    /\ UNCHANGED <<task, mode>>

CollReadIn(s) ==
    /\ task # "none"
    /\ phase = Coll(s, "collRead")
    /\ LET m == Majority(ptrLive)
       IN  CASE \A r \in Ptr : ptrLive[r] = None -> CollectFrom(s, {})
             [] m \in Versions                   -> CollectFrom(s, {m})
             [] OTHER                            -> CollDone(s) /\ UNCHANGED keep
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, ver, journalled, txPrep, target,
                   fenced, writes, crashes>>

\* namespace.rs sync_pointer_entry: fsync each replica's entry parent.
CollSyncIn(s) ==
    /\ task # "none" /\ phase = Coll(s, "collSync")
    /\ ptrDur' = [ptrDur EXCEPT ![idx] = ptrLive[idx]]
    /\ IF idx < NPtr
       THEN idx' = idx + 1 /\ phase' = Coll(s, "collSync")
       ELSE idx' = 1 /\ phase' = Coll(s, "collRemove")
    /\ UNCHANGED <<ptrLive, blobLive, blobDur, mode, task, ver, keep, journalled, txPrep,
                   target, fenced, writes, crashes>>

\* blob.rs retain_blobs: per replica, remove every blob not kept, and fsync
\* the shard only if something was removed.
NextBlobOrDone(s) ==
    IF idx < NBlob
    THEN idx' = idx + 1 /\ phase' = Coll(s, "collRemove") /\ UNCHANGED <<task, mode>>
    ELSE CollDone(s)

CollRemoveIn(s) ==
    /\ task # "none" /\ phase = Coll(s, "collRemove")
    /\ IF blobLive[idx] \subseteq keep
       THEN NextBlobOrDone(s) /\ UNCHANGED blobLive
       ELSE /\ blobLive' = [blobLive EXCEPT ![idx] = @ \cap keep]
            /\ phase' = Coll(s, "collFsync")
            /\ UNCHANGED <<task, mode, idx>>
    /\ UNCHANGED <<ptrLive, ptrDur, blobDur, ver, keep, journalled, txPrep, target,
                   fenced, writes, crashes>>

CollFsyncIn(s) ==
    /\ task # "none" /\ phase = Coll(s, "collFsync")
    /\ blobDur' = [blobDur EXCEPT ![idx] = blobLive[idx]]
    /\ NextBlobOrDone(s)
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, ver, keep, journalled, txPrep, target,
                   fenced, writes, crashes>>

CollRead == CollReadIn(FALSE)
CollSync == CollSyncIn(FALSE)
CollRemove == CollRemoveIn(FALSE)
CollFsync == CollFsyncIn(FALSE)
-----------------------------------------------------------------------------
(* Process lifecycle.                                                      *)

\* EXTERNAL: power loss. Everything not durable is gone, and so is the process.
Crash ==
    /\ crashes < MaxCrashes
    /\ ptrLive' = ptrDur
    /\ blobLive' = blobDur
    /\ mode' = "down" /\ task' = "none" /\ phase' = "none"
    /\ fenced' = FALSE
    /\ crashes' = crashes + 1
    /\ UNCHANGED <<ptrDur, blobDur, ver, idx, keep, journalled, txPrep, target, writes>>

\* The last handle is dropped without a crash.
Close ==
    /\ mode = "up" /\ task = "none"
    /\ mode' = "down"
    /\ fenced' = FALSE
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, task, phase, ver, idx, keep,
                   journalled, txPrep, target, writes, crashes>>

\* store.rs Store::open -> recover: transaction recovery and collection are
\* re-run from the commit log.
Open ==
    /\ mode = "down"
    /\ idx' = 1
    /\ IF txPrep # None \/ journalled
          THEN mode' = "recovering" /\ task' = "recover" /\ phase' = RecoverPhase
          ELSE mode' = "up" /\ UNCHANGED <<task, phase>>
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, ver, keep, journalled, txPrep, target,
                   fenced, writes, crashes>>

\* The quiescence reset empties the log.
Quiesce ==
    /\ mode = "up" /\ task = "none" /\ journalled /\ txPrep = None
    /\ journalled' = FALSE
    /\ UNCHANGED <<ptrLive, ptrDur, blobLive, blobDur, mode, task, phase, ver, idx,
                   keep, txPrep, target, fenced, writes, crashes>>

Next ==
    \/ \E v \in Versions : StartTx(v)
    \/ IngestRename \/ IngestSync
    \/ PtrRename \/ PtrSync
    \/ TxBegin \/ TxPrepare \/ TxEnd \/ TxRfRename \/ TxRfSync \/ TxRfEnd \/ Recover
    \/ RecReset \/ RbReset
    \/ \E k \in {"check", "collect", "repair", "scrub"} : StartOp(k)
    \/ ChkRead \/ RepRead \/ RepRename \/ RepSync \/ \E r \in Ptr : Damage(r)
    \/ CollRead \/ CollSync \/ CollRemove \/ CollFsync
    \/ Fail \/ Crash \/ Close \/ Open \/ Quiesce

Spec == Init /\ [][Next]_vars

-----------------------------------------------------------------------------
(* Properties.                                                             *)

\* Audience: client. After any crash, the version a document is published at still has its
\* content. Shows through: a read of a document after a crash.
\* DANGLING-DURABLE: whatever a crash would leave, a pointer majority names a
\* blob that survives on some replica.
DurablePointerHasBlob ==
    Majority(ptrDur) \in Versions => \E b \in Blob : Majority(ptrDur) \in blobDur[b]

\* Audience: client. The version a document is published at always has its content for a reader.
\* Shows through: a read of a document.
\* The same for the live state a reader sees.
LivePointerHasBlob ==
    Majority(ptrLive) \in Versions => \E b \in Blob : Majority(ptrLive) \in blobLive[b]

\* Audience: client. A read is never told to wait for a writer that does not exist. Shows through:
\* the outcome of a read.
\* STRANDED-VOTE: with no operation in progress, the namespace has a majority --
\* a version or absence -- so a read is never told to wait for a writer that
\* does not exist.
IdleImpliesSettled ==
    (mode = "up" /\ task = "none" /\ txPrep = None) => Majority(ptrLive) # NoMajority

\* Audience: client. As IdleImpliesSettled, except while a replica is lost: a publication that fails
\* part-way in a document that has lost a replica leaves three values, two faults that the
\* guards are not asked to absorb. Shows through: the outcome of a read.
IdleImpliesSettledUnlessAReplicaIsLost ==
    (mode = "up" /\ task = "none" /\ txPrep = None /\ \A r \in Ptr : ptrLive[r] # None)
        => Majority(ptrLive) # NoMajority

\* Audience: internal.
\* A repair or a scrub writes only the vote's version, and only to a replica that has none.
RepairOnlyFillsAMissingReplicaWithTheVote ==
    [][(phase = "repRename" /\ crashes' = crashes)
          => \A r \in Ptr : ptrLive'[r] # ptrLive[r]
              => ptrLive[r] = None /\ ptrLive'[r] = Majority(ptrLive)]_vars

-----------------------------------------------------------------------------
(* Witnesses: each is violated by a reachable state it names.              *)

Witness_APreparedTransactionIsRolledForward ==
    ~(task = "recover" /\ phase = "txRfEnd")

Witness_APointerReplicaIsLost ==
    ~(\E r \in Ptr : ptrLive[r] = None)

Witness_ARepairFillsAMissingReplica ==
    ~(Maintaining /\ phase = "repSync")

=============================================================================
