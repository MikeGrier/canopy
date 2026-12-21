\* Copyright (c) Michael Grier.
----------------------- MODULE SharedPublicationCheck ----------------------
EXTENDS SharedPublication

ASSUME (MaxReads = 0 \/ MaxBacklog > 0) /\ MaxUpgrades = 0 /\ ~Callbacks /\ ~Notifications

\* A step of a process that has not acquired exclusion and is still attaching or requesting
\* it. The opening-settles control changes documents during admission, so that step stays in
\* the unreduced ordering.
SpWaitingProcessLocalCore(holder) ==
    /\ holder # lockHolder
    /\ \/ Quiet(BeginAttach(holder))
       \/ Quiet(TakeGateS(holder))
       \/ Quiet(TakeReaderS(holder))
       \/ Quiet(DropGate(holder))
       \/ Quiet(TakeWriterS(holder))
       \/ (SAdmit(holder) /\ PubControl # "open-settles")
       \/ Quiet(Request(holder))

SpWaitingProcessStagingCore(holder) ==
    /\ holder # lockHolder
    /\ \/ StageWrite(holder)
       \/ StageSync(holder)
       \/ \E replica \in Blob : StageCopy(holder, replica, FALSE)

SpWaitingProcessLocal(holder) ==
    /\ \/ (SpWaitingProcessLocalCore(holder) /\ UNCHANGED <<ingest, blobDamage>>)
       \/ SpWaitingProcessStagingCore(holder)
    /\ SpStepFrame

\* A holder transition is changing publication work, rather than observing a waiting process.
\* External events and waiting-process local steps remain unblocked.
SpHolderDocumentTransition ==
    /\ SpNext
    /\ lockHolder # None
    /\ (wph # "none" \/ wph' # "none")
    /\ ~(\E holder \in Procs : SpWaitingProcessLocal(holder))
    /\ terminations' = terminations
    /\ crashes' = crashes
    /\ damages' = damages

SpWaitingProcessCanStep ==
    \E holder \in Procs : ENABLED SpWaitingProcessLocal(holder)

\* An unbudgeted fault is unlimited, not disabled; faults can change recovery and later writes.
ObservableStorageFaultWorkRemains ==
    \/ ~StorageFaultsBudgeted \/ MaxStorageFaults > 0
    \/ ~healthy
    \/ Control \in {"double-faults", "double-fault-continues", "double-fault-transactional",
                    "double-fault-journal", "double-fault-sweep"}

\* External events observe the intermediate ordering, so a live fault budget keeps the
\* original relation until those choices are spent.
ObservableExternalWorkRemains ==
    terminations < MaxTerminations \/ crashes < MaxCrashes \/ damages < MaxDamages
    \/ ObservableStorageFaultWorkRemains

\* When no replica damage is budgeted, Blob replicas are symmetric: canonicalize
\* StageCopy and StageTopUp to fill the lowest-indexed missing replica first.
NonCanonicalStageReplicaStep ==
    /\ MaxDamages = 0
    /\ \E p \in Procs, r \in Blob :
          \/ /\ ~stageLive[p][r] /\ stageLive'[p][r]
             /\ stagePhase[p] = "idle"
             /\ \E k \in Blob : k < r /\ ~stageLive[p][k]
          \/ /\ ~stageDur[p][r] /\ stageDur'[p][r]
             /\ wph = "stageQuorum" /\ stageOwner = p
             /\ \E k \in Blob : k < r /\ ~stageDur[p][k]

\* Canonicalize commute-safe orders: finish a waiting process's local input before the
\* holder's next publication step, and fill symmetric staged replicas in index order.
\* SpNext stays unchanged as the side-by-side oracle.
SpReductionAdmissible ==
    IF ObservableStorageFaultWorkRemains THEN TRUE
    ELSE /\ ~(SpHolderDocumentTransition /\ SpWaitingProcessCanStep
               /\ ~ObservableExternalWorkRemains)
         /\ ~NonCanonicalStageReplicaStep

SpReducedNext ==
    /\ SpNext
    /\ SpReductionAdmissible

SpReducedSpec == SpInit /\ [][SpReducedNext]_spvars

\* Planning state (`prep` and `removeNodes`) is never read once an operation ends in
\* `wph = "done"` without a durable prepare record; `SBeginClose`, crash, or termination
\* discards both unconditionally.
PlanningResidueActive == ~(wph = "done" /\ log # "prepared")
RelevantPrep == IF PlanningResidueActive THEN prep ELSE NoPrep
RelevantRemoveNodes == IF PlanningResidueActive THEN removeNodes ELSE NoPrep

\* Versions something other than a blob replica names. A blob version outside this set is
\* never named again -- every step writes the generation or a version already named -- and
\* collection removes all of it together, so the view keeps only whether a replica holds any.
\* Damage recorded on such a version is never read again, so the view keeps none of it:
\* VersionRank is injective only on this set.
NamedVersions ==
    ({0, gen}
     \cup {RelevantPrep[index].ver : index \in DOMAIN RelevantPrep}
     \cup {ptrLive[document][replica] : document \in Docs, replica \in Ptr}
     \cup {ptrDur[document][replica] : document \in Docs, replica \in Ptr}
     \cup {repairBacklog[index].version : index \in DOMAIN repairBacklog}
     \cup {stageVersion[p] : p \in Procs}
     \cup wkeep) \cap Vers

ReferencedVersions ==
    NamedVersions
    \cup (((UNION {blobLive[document][replica] : document \in Docs, replica \in Blob})
           \cup (UNION {blobDur[document][replica] : document \in Docs, replica \in Blob})) \cap Vers)

VersionRank(version) ==
    IF version \in Vers
    THEN Cardinality({prior \in NamedVersions : prior < version})
    ELSE version

RankedVersions(versions) == {VersionRank(version) : version \in versions}

\* A blob replica's named versions, and whether it holds any version nothing names.
BlobClass(versions) ==
    <<RankedVersions(versions \cap NamedVersions), versions \ NamedVersions # {}>>

\* @type: (Seq({doc: Int, ver: Int, effect: Str, precondition: Str, expected: Int, fromStage: Bool})) => (Int -> {doc: Int, ver: Int, effect: Str, precondition: Str, expected: Int, fromStage: Bool});
RankedSwaps(swaps) ==
    [index \in DOMAIN swaps |->
        [doc |-> swaps[index].doc,
         ver |-> VersionRank(swaps[index].ver),
         effect |-> swaps[index].effect,
         precondition |-> swaps[index].precondition,
         expected |-> VersionRank(swaps[index].expected),
         fromStage |-> swaps[index].fromStage]]

RankedBacklog ==
    [index \in DOMAIN repairBacklog |->
        [doc |-> repairBacklog[index].doc,
         version |-> VersionRank(repairBacklog[index].version)]]

RankedDocuments ==
    <<[document \in Docs |-> [replica \in Ptr |-> VersionRank(ptrLive[document][replica])]],
      [document \in Docs |-> [replica \in Ptr |-> VersionRank(ptrDur[document][replica])]],
      [document \in Docs |-> [replica \in Blob |-> BlobClass(blobLive[document][replica])]],
      [document \in Docs |-> [replica \in Blob |-> BlobClass(blobDur[document][replica])]],
      [document \in Docs |-> [replica \in Blob |->
          RankedVersions(blobDamage[document][replica] \cap NamedVersions)]],
      RankedSwaps(RelevantPrep), RelevantRemoveNodes, nodeLive, nodeDur>>

RelativeTransaction ==
    <<a - b, log, stage # 0, IF stage = 0 THEN 0 ELSE stage - a,
      ptgt # 0, IF ptgt = 0 THEN 0 ELSE ptgt - a>>

RelativeCount(value) == IF value = NoVal THEN NoVal ELSE value - count
RelativeCell(value, cell) == IF value = NoVal THEN NoVal ELSE value - cell
ReaderView ==
    <<rphase,
      [holder \in Procs |-> RelativeCount(rbefore[holder])],
      [holder \in Procs |-> RelativeCell(rseenA[holder], a)],
      [holder \in Procs |-> RelativeCell(rseenB[holder], b)],
      [holder \in Procs |-> IF rpart[holder] = NoVal THEN NoVal
                            ELSE 2 * rpart[holder] - count],
      [holder \in Procs |-> RelativeCount(scache[holder])],
      disc>>

RememberedGenerations ==
    [holder \in Procs |-> mygen[holder] = gen]

RankedStaging ==
    <<[p \in Procs |-> VersionRank(stageVersion[p])], stageLive, stageDur,
      stageDamageLive, stageDamageDur, stagePhase, stageReplica,
      stageCopyDamaged, stageOwner, stageSwept>>

RelevantRequestIntent ==
    [holder \in Procs |-> pc[holder] \in InOperationStates /\ requestRecovery[holder]]

\* The removal cursor selects a successor at the last replica; a node removal changes no node bits.
QuotientView ==
    <<healthy, adm, pc, req, lockHolder, owner, fence, trusted, count % 2,
      VersionRank(gen), RelativeTransaction, ReaderView, terminatedIn, counts, RankedDocuments,
      wph, wdoc, wix, txnDoc, RankedVersions(wkeep), damages, scrubListed, scrubUnrepairable,
      RankedBacklog, backlogDropped, RelevantRequestIntent, directoryLive, directoryDurable,
    directoryTorn, directoryNamed, directoryNamedDurable,
    RememberedGenerations, RankedStaging,
    writes, ingests, ordinaryRequests, storageFaults>>

\* Per-process projection bundled with role and ownership flags so identical processes
\* canonicalize cleanly via a multiset without permuting integer constants (Docs, Ptr, gen).
ProcState(p) ==
    <<RoleOf[p], att[p], areq[p], rtier[p], pc[p], req[p], woken[p],
      lockHolder = p, owner = p, stageOwner = p,
      rphase[p], RelativeCount(rbefore[p]),
      RelativeCell(rseenA[p], a), RelativeCell(rseenB[p], b),
      IF rpart[p] = NoVal THEN NoVal ELSE 2 * rpart[p] - count,
      RelativeCount(scache[p]), disc[p],
      pc[p] \in InOperationStates /\ requestRecovery[p],
      mygen[p] = gen,
      VersionRank(stageVersion[p]), stageLive[p], stageDur[p],
      stageDamageLive[p], stageDamageDur[p], stagePhase[p],
      stageReplica[p], stageCopyDamaged[p], stageSwept[p]>>

ProcBag ==
    [s \in {ProcState(p) : p \in Procs} |->
        Cardinality({p \in Procs : ProcState(p) = s})]

SymmetricQuotientView ==
    <<healthy, ProcBag, recorded, fence, trusted, count % 2,
      VersionRank(gen), RelativeTransaction, terminatedIn,
      requests, terminations, crashes, reads, discoveries, upgrades, RankedDocuments,
      wph, wdoc, wix, txnDoc, RankedVersions(wkeep), damages, scrubListed, scrubUnrepairable,
      RankedBacklog, backlogDropped, directoryLive, directoryDurable,
      directoryTorn, directoryNamed, directoryNamedDurable,
      writes, ingests, ordinaryRequests, storageFaults>>

\* Audience: internal.
QuotientTypeOK ==
    /\ TypeOKCore
    /\ SpTypeOKCore
    /\ gen \in Nat
    /\ mygen \in [Procs -> Nat \cup {NoVal}]
    /\ storageFaults \in IF StorageFaultsBudgeted THEN 0..MaxStorageFaults ELSE {0}
    /\ \A holder \in Procs : pc[holder] \in {"opening", "open", "begun", "ingested", "prepared", "writing", "applied", "ended", "wrote", "closing"} => ~requestRecovery[holder]

\* Audience: internal.
DocumentWorkUsesCurrentGeneration ==
    wph # "none" /\ wph \notin {"damagePtr", "damageBlob"}
        => (lockHolder # None /\ mygen[lockHolder] = gen)

\* Audience: internal.
StoredVersionsNeverLeadTheGeneration ==
    \A version \in ReferencedVersions : version <= gen

\* Audience: internal.
OnlyOrdinaryRequestsConsumeTheBudget == requests = ordinaryRequests

\* Audience: internal. The facts the quotient obligations assume at every arbitrary state.
QuotientInductive ==
    /\ QuotientTypeOK
    /\ DocumentWorkUsesCurrentGeneration
    /\ StoredVersionsNeverLeadTheGeneration
    /\ OnlyOrdinaryRequestsConsumeTheBudget
    /\ WritesBounded

IsRecoveryRequest ==
    \E holder \in Procs : requestRecovery'[holder]
        /\ pc[holder] = "idle" /\ pc'[holder] = "waiting"

RecoveryRequest(holder) ==
    /\ CanWrite(holder)
    /\ pc[holder] = "idle" /\ rphase[holder] = "none"
    /\ pc' = Set(pc, holder, "waiting")
    /\ req' = Set(req, holder, "pending")
    /\ requestRecovery' = Set(requestRecovery, holder, TRUE)
    /\ UNCHANGED <<adm, coord, store, handle, reader, terminatedIn, counts,
                   docs, work, txnDoc, writes, ingests, ordinaryRequests, ingest, blobDamage,
                   storageFaults>>
    /\ MarkerFrame /\ TxnTargets /\ DirectoryState /\ RecoveryInterleaving
    /\ DamageCount /\ ScrubState /\ BacklogState

QuotientNext ==
    \/ SpNext /\ ~IsRecoveryRequest
    \/ \E holder \in Procs : RecoveryRequest(holder)

InductiveQuotientNext ==
    QuotientInductive /\ QuotientNext

InductiveInitStutter == UNCHANGED spvars

SpReducedQuotientNext ==
    \/ SpReducedNext /\ ~IsRecoveryRequest
    \/ \E holder \in Procs : RecoveryRequest(holder)

QuotientSpec == SpInit /\ [][QuotientNext]_spvars
SpReducedQuotientSpec == SpInit /\ [][SpReducedQuotientNext]_spvars

=============================================================================