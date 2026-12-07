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

SpWaitingProcessLocal(holder) ==
    SpWaitingProcessLocalCore(holder) /\ SpStepFrame

\* A holder transition is changing publication work, rather than observing a waiting process.
\* External events remain unreduced even when they interrupt the same phase.
SpHolderDocumentTransition ==
    /\ SpNext
    /\ lockHolder # None
    /\ (wph # "none" \/ wph' # "none")
    /\ terminations' = terminations
    /\ crashes' = crashes
    /\ damages' = damages

SpWaitingProcessCanStep ==
    \E holder \in Procs : ENABLED SpWaitingProcessLocal(holder)

\* External events observe the intermediate ordering, so a live fault budget keeps the
\* original relation until those choices are spent.
ObservableExternalWorkRemains ==
    terminations < MaxTerminations \/ crashes < MaxCrashes \/ damages < MaxDamages

\* Canonicalize the commute-safe order by finishing the waiting process's local input before
\* the holder's next publication step. SpNext stays unchanged as the side-by-side oracle.
SpReducedNext ==
    SpNext /\ ~(SpHolderDocumentTransition /\ SpWaitingProcessCanStep
                /\ ~ObservableExternalWorkRemains)

SpReducedSpec == SpInit /\ [][SpReducedNext]_spvars

\* Versions something other than a blob replica names. A blob version outside this set is
\* never named again -- every step writes the generation or a version already named -- and
\* collection removes all of it together, so the view keeps only whether a replica holds any.
NamedVersions ==
    ({0, gen}
     \cup {prep[index].ver : index \in DOMAIN prep}
     \cup {ptrLive[document][replica] : document \in Docs, replica \in Ptr}
     \cup {ptrDur[document][replica] : document \in Docs, replica \in Ptr}
     \cup {record[document].live : document \in Docs}
     \cup {record[document].dur : document \in Docs}
     \cup {repairBacklog[index].version : index \in DOMAIN repairBacklog}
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

\* @type: (Seq({doc: Int, ver: Int, effect: Str, precondition: Str, expected: Int})) => (Int -> {doc: Int, ver: Int, effect: Str, precondition: Str, expected: Int});
RankedSwaps(swaps) ==
    [index \in DOMAIN swaps |->
        [doc |-> swaps[index].doc,
         ver |-> VersionRank(swaps[index].ver),
         effect |-> swaps[index].effect,
         precondition |-> swaps[index].precondition,
         expected |-> VersionRank(swaps[index].expected)]]

RankedBacklog ==
    [index \in DOMAIN repairBacklog |->
        [doc |-> repairBacklog[index].doc,
         version |-> VersionRank(repairBacklog[index].version)]]

RankedDocuments ==
    <<[document \in Docs |-> [replica \in Ptr |-> VersionRank(ptrLive[document][replica])]],
      [document \in Docs |-> [replica \in Ptr |-> VersionRank(ptrDur[document][replica])]],
      [document \in Docs |-> [replica \in Blob |-> BlobClass(blobLive[document][replica])]],
      [document \in Docs |-> [replica \in Blob |-> BlobClass(blobDur[document][replica])]],
      [document \in Docs |-> [live |-> VersionRank(record[document].live),
                              dur |-> VersionRank(record[document].dur)]],
      RankedSwaps(prep), removeNodes, nodeLive, nodeDur>>

SavedCountClasses ==
    [holder \in Procs |-> IF runCount[holder] = NoVal THEN "none"
                          ELSE IF runCount[holder] = count THEN "current" ELSE "stale"]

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

RelevantRequestIntent ==
    [holder \in Procs |-> pc[holder] \in InOperationStates /\ requestRecovery[holder]]

RelevantUnitReadiness ==
    [holder \in Procs |-> pc[holder] \in {"held", "told"} /\ unitReady[holder]]

RelevantIntervention ==
    [holder \in Procs |-> pc[holder] \in {"held", "told"} /\ unitReady[holder]
                          /\ requestRecovery[holder] /\ unitIntervened[holder]]

QuotientView ==
    <<adm, pc, req, lockHolder, owner, fence, trusted, count % 2,
      VersionRank(gen), RelativeTransaction, ReaderView, terminatedIn, counts, RankedDocuments,
      wph, wdoc, wix, RankedVersions(wkeep), damages, scrubListed, scrubUnrepairable,
      RankedBacklog, backlogDropped, runPhase, SavedCountClasses,
    RelevantUnitReadiness, RelevantRequestIntent, directoryLive, directoryDurable,
    directoryTorn, directoryNamed, directoryNamedDurable, runDirectories, RelevantIntervention,
    RememberedGenerations,
    writes, ordinaryRequests, rkinds>>

\* Audience: internal.
QuotientTypeOK ==
    /\ TypeOKCore
    /\ SpTypeOKCore
    /\ gen \in Nat
    /\ mygen \in [Procs -> Nat \cup {NoVal}]
    /\ \A holder \in Procs : pc[holder] \in {"opening", "open", "begun", "ingested", "prepared", "writing", "applied", "ended", "wrote", "closing"} => ~requestRecovery[holder]

\* Audience: internal.
DocumentWorkUsesCurrentGeneration ==
    wph # "none" /\ wph \notin {"damagePtr", "damageBlob"}
        => (lockHolder # None /\ mygen[lockHolder] = gen)

\* Audience: internal.
SavedRecoveryCountNeverLeads ==
    \A holder \in Procs : runPhase[holder] # "none" => runCount[holder] <= count

\* Audience: internal.
StoredVersionsNeverLeadTheGeneration ==
    \A version \in ReferencedVersions : version <= gen

\* Audience: internal.
OnlyOrdinaryRequestsConsumeTheBudget == requests = ordinaryRequests

\* Audience: internal. The facts the quotient obligations assume at every arbitrary state.
QuotientInductive ==
    /\ QuotientTypeOK
    /\ DocumentWorkUsesCurrentGeneration
    /\ SavedRecoveryCountNeverLeads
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
                   docs, work, txnDoc, writes, ordinaryRequests>>
    /\ TxnTargets /\ RunState /\ Kinds /\ DirectoryState /\ RecoveryInterleaving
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