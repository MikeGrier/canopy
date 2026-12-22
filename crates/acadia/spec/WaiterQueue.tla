\* Copyright (c) Michael Grier.
--------------------------- MODULE WaiterQueue ---------------------------
(***************************************************************************)
(* The Unix implementation of BoundedLock: one uninterruptible kernel wait *)
(* for a process's bounded callers of one lock, with a deadline-ordered    *)
(* waiter set, an unordered grant claim and a temporary hold that is       *)
(* released if every waiter has gone. The module refines BoundedLock: the  *)
(* worker's grant is the contract's stray hold, and the worker and its     *)
(* slot are otherwise invisible under the projection.                      *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets, TLC

CONSTANTS
    QueueMode,
    Control,
    Local,
    Other,
    Worker,
    Asker,
    DeadlineRank

ASSUME QueueMode \in {"shared", "exclusive"}
ASSUME Control \in {"none", "claim-and-release", "timeout-holds", "expose-slot",
                    "keeps-unclaimed", "hide-stray"}
ASSUME Other # Worker /\ Other # Asker /\ Worker # Asker
ASSUME {Other, Worker, Asker} \cap Local = {}
ASSUME DeadlineRank \in [Local -> Nat]
ASSUME \A p, q \in Local : p # q => DeadlineRank[p] # DeadlineRank[q]

Procs == Local \cup {Other, Asker}
ModelProcs == Procs \cup {Worker}
\* Defaults for the numbered exhaustive checks; named checks supply their own ranks.
IdentityRanks == [p \in Local |-> p]
NamedRanks == [p \in Local |-> IF p = "z" THEN 1 ELSE 2]
States == {"idle", "waiting", "held", "finished", "timedout", "refused", "dead"}
Modes == {"shared", "exclusive"}
WorkerStates == {"idle", "waiting", "grant"}
Dispositions == {"none", "pending", "claimed", "released", "both"}

VARIABLES
    pc,
    modes,
    held,
    worker,
    disposition,
    due,
    acquisition,
    sawTimeoutWhileWorkerWaits,
    sawUnclaimedReleased,
    sawClaimBeatsExpiry,
    sawTwoWaitersShareThread,
    sawNeverMeetsUnclaimedGrant

vars == <<pc, modes, held, worker, disposition, due, acquisition,
         sawTimeoutWhileWorkerWaits, sawUnclaimedReleased,
         sawClaimBeatsExpiry, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

Set(f, p, value) == [f EXCEPT ![p] = value]
Queue == {p \in Local : pc[p] = "waiting"}
KernelHolders == {p \in Procs : held[p]}

Compatible(mode) ==
    IF mode = "shared"
    THEN /\ \A p \in KernelHolders : modes[p] = "shared"
         /\ worker # "grant" \/ QueueMode = "shared"
    ELSE /\ KernelHolders = {}
         /\ worker # "grant"

\* Compatibility with the holds a caller can see: the processes' own, never the worker's grant.
VisiblyCompatible(mode) ==
    IF mode = "shared"
    THEN \A p \in KernelHolders : modes[p] = "shared"
    ELSE KernelHolders = {}

\* The smallest deadline rank is first; identities need not be ordered or numeric.
IsFirst(p) ==
    /\ p \in Queue
    /\ \A q \in Queue : DeadlineRank[p] <= DeadlineRank[q]

Init ==
    /\ pc = [p \in Procs |-> "idle"]
    /\ modes = [p \in Procs |-> "shared"]
    /\ held = [p \in Procs |-> FALSE]
    /\ worker = "idle"
    /\ disposition = "none"
    /\ due = {}
    /\ acquisition = [p \in Local |-> "none"]
    /\ sawTimeoutWhileWorkerWaits = FALSE
    /\ sawUnclaimedReleased = FALSE
    /\ sawClaimBeatsExpiry = FALSE
    /\ sawTwoWaitersShareThread = FALSE
    /\ sawNeverMeetsUnclaimedGrant = FALSE

RequestLocal(p) ==
    /\ pc[p] = "idle"
    /\ pc' = Set(pc, p, "waiting")
    /\ modes' = Set(modes, p, QueueMode)
    /\ acquisition' = Set(acquisition, p, "pending")
    /\ UNCHANGED <<held, worker, disposition, due,
                    sawTimeoutWhileWorkerWaits, sawUnclaimedReleased,
                    sawClaimBeatsExpiry, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

RequestOther(mode) ==
    /\ mode \in Modes
    /\ pc[Other] = "idle"
    /\ pc' = Set(pc, Other, "waiting")
    /\ modes' = Set(modes, Other, mode)
    /\ UNCHANGED <<held, worker, disposition, due, acquisition,
                    sawTimeoutWhileWorkerWaits, sawUnclaimedReleased,
                    sawClaimBeatsExpiry, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

StartWorker ==
    /\ worker = "idle"
    /\ Queue # {}
    /\ worker' = "waiting"
    /\ disposition' = "none"
    /\ sawTwoWaitersShareThread' =
        (sawTwoWaitersShareThread \/ Cardinality(Queue) = 2)
    /\ UNCHANGED <<pc, modes, held, due, acquisition, sawTimeoutWhileWorkerWaits,
                    sawUnclaimedReleased, sawClaimBeatsExpiry,
                    sawNeverMeetsUnclaimedGrant>>

\* A queued request owns the next grant; a request that died while the worker waited can still
\* produce it when no queued caller remains.
PendingGrant ==
    IF \E p \in Queue : acquisition[p] = "pending"
    THEN CHOOSE p \in Queue : acquisition[p] = "pending" /\ IsFirst(p)
    ELSE CHOOSE p \in Local : acquisition[p] = "pending"

\* The kernel grant is the public stray hold; a waiting request can still claim it or expire.
KernelGrant ==
    /\ worker = "waiting"
    /\ Compatible(QueueMode)
    /\ \E p \in Local : acquisition[p] = "pending"
    /\ worker' = "grant"
    /\ disposition' = "pending"
    /\ acquisition' = Set(acquisition, PendingGrant, "spent")
    /\ UNCHANGED <<pc, modes, held, due, sawTimeoutWhileWorkerWaits,
                    sawUnclaimedReleased, sawClaimBeatsExpiry,
                    sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

Claim(p) ==
    /\ p \in Queue
    /\ worker = "grant"
    /\ pc' = Set(pc, p, "held")
    /\ held' = Set(held, p, TRUE)
    /\ worker' = "idle"
    /\ disposition' = IF Control = "claim-and-release" THEN "both" ELSE "claimed"
    /\ due' = IF Control = "timeout-holds" THEN due ELSE due \ {p}
    \* The claimant spends its acquisition; a different queued caller still needs a later grant.
    /\ acquisition' = [q \in Local |->
          IF q = p THEN "spent" ELSE IF q \in Queue THEN "pending" ELSE acquisition[q]]
    /\ sawClaimBeatsExpiry' = (sawClaimBeatsExpiry \/ p \in due)
    /\ UNCHANGED <<modes, sawTimeoutWhileWorkerWaits,
                    sawUnclaimedReleased, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

ReleaseUnclaimed ==
    /\ Control # "keeps-unclaimed"
    /\ worker = "grant"
    /\ Queue = {}
    /\ worker' = "idle"
    /\ disposition' = "released"
    /\ sawUnclaimedReleased' = TRUE
    /\ UNCHANGED <<pc, modes, held, due, acquisition, sawTimeoutWhileWorkerWaits,
                    sawClaimBeatsExpiry, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

DeadlineArrives(p) ==
    /\ p \in Queue
    /\ due = {}
    /\ IsFirst(p)
    /\ due' = {p}
    /\ UNCHANGED <<pc, modes, held, worker, disposition, acquisition,
                    sawTimeoutWhileWorkerWaits, sawUnclaimedReleased,
                    sawClaimBeatsExpiry, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

Expire(p) ==
    /\ p \in due
    /\ pc[p] = "waiting"
    /\ pc' = Set(pc, p, "timedout")
    /\ due' = {}
    /\ sawTimeoutWhileWorkerWaits' =
        (sawTimeoutWhileWorkerWaits \/ (worker = "waiting" /\ Queue \ {p} # {}))
    /\ UNCHANGED <<modes, held, worker, disposition, acquisition,
                    sawUnclaimedReleased, sawClaimBeatsExpiry,
                    sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

TimeoutHolds(p) ==
    /\ Control = "timeout-holds"
    /\ p \in due
    /\ pc[p] = "held"
    /\ pc' = Set(pc, p, "timedout")
    /\ due' = {}
    /\ UNCHANGED <<modes, held, worker, disposition, acquisition,
                    sawTimeoutWhileWorkerWaits, sawUnclaimedReleased,
                    sawClaimBeatsExpiry, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

\* A call in the local process asks for the lock without waiting, as `Waiting::Never` does, and
\* is refused by a conflict. The step records whether a bounded wait had timed out and the
\* conflict was the worker's grant alone, with no hold the caller could see.
RefuseNever ==
    /\ pc[Asker] = "idle"
    /\ ~Compatible(QueueMode)
    /\ pc' = Set(pc, Asker, "refused")
    /\ modes' = Set(modes, Asker, QueueMode)
    /\ sawNeverMeetsUnclaimedGrant' =
        (sawNeverMeetsUnclaimedGrant
            \/ (VisiblyCompatible(QueueMode) /\ \E p \in Local : pc[p] = "timedout"))
    /\ UNCHANGED <<held, worker, disposition, due, acquisition,
                    sawTimeoutWhileWorkerWaits, sawUnclaimedReleased,
                    sawClaimBeatsExpiry, sawTwoWaitersShareThread>>

GrantOther ==
    /\ pc[Other] = "waiting"
    /\ Compatible(modes[Other])
    /\ pc' = Set(pc, Other, "held")
    /\ held' = Set(held, Other, TRUE)
    /\ UNCHANGED <<modes, worker, disposition, due, acquisition,
                    sawTimeoutWhileWorkerWaits, sawUnclaimedReleased,
                    sawClaimBeatsExpiry, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

Release(p) ==
    /\ p \in Procs
    /\ held[p]
    /\ pc[p] = "held"
    /\ held' = Set(held, p, FALSE)
    /\ pc' = Set(pc, p, "finished")
    /\ due' = due \ {p}
    /\ UNCHANGED <<modes, worker, disposition, acquisition,
                    sawTimeoutWhileWorkerWaits, sawUnclaimedReleased,
                    sawClaimBeatsExpiry, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

Die(p) ==
    /\ p \in Procs
    /\ pc[p] # "dead"
    /\ pc' = Set(pc, p, "dead")
    /\ held' = Set(held, p, FALSE)
    /\ due' = due \ {p}
    /\ UNCHANGED <<modes, worker, disposition, acquisition,
                    sawTimeoutWhileWorkerWaits, sawUnclaimedReleased,
                    sawClaimBeatsExpiry, sawTwoWaitersShareThread, sawNeverMeetsUnclaimedGrant>>

Next ==
    \/ \E p \in Local : RequestLocal(p) \/ Claim(p) \/ DeadlineArrives(p)
                         \/ Expire(p) \/ TimeoutHolds(p)
    \/ \E mode \in Modes : RequestOther(mode)
    \/ StartWorker \/ KernelGrant \/ ReleaseUnclaimed \/ GrantOther \/ RefuseNever
    \/ \E p \in Procs : Release(p) \/ Die(p)

Spec == Init /\ [][Next]_vars

WorkerStep == StartWorker \/ KernelGrant \/ ReleaseUnclaimed
FairSpec ==
    /\ Spec
    /\ \A p \in Local : WF_vars(DeadlineArrives(p) \/ Expire(p) \/ Claim(p))
    /\ \A p \in Procs : WF_vars(Release(p))
    /\ WF_vars(WorkerStep)
    /\ WF_vars(GrantOther)

\* Audience: internal. The variables always name a well-formed queue, lock and worker.
TypeOK ==
    /\ pc \in [Procs -> States]
    /\ modes \in [Procs -> Modes]
    /\ held \in [Procs -> BOOLEAN]
    /\ worker \in WorkerStates
    /\ disposition \in Dispositions
    /\ due \subseteq Local
    /\ acquisition \in [Local -> {"none", "pending", "spent"}]
    /\ \A p \in Local : pc[p] = "waiting" => acquisition[p] = "pending" \/ worker = "grant"
    /\ \A p \in Procs : held[p] => pc[p] \in {"held", "timedout"}
    /\ due = {}
       \/ \E p \in Local :
            due = {p}
            /\ (p \in Queue \/ (Control = "timeout-holds" /\ held[p]))

\* Audience: internal. Every grant has exactly one disposition: a claim or an unclaimed
\* release. A pending grant is the worker's hold; no ended grant is still pending.
GrantIsClaimedOrReleased ==
    /\ disposition # "both"
    /\ (worker = "grant") <=> (disposition = "pending")
    /\ (worker = "waiting") => (disposition = "none")

\* Audience: internal. A first waiter has the smallest configured deadline rank.
DeadlineOrderIsFirst ==
    \A p, q \in Queue : IsFirst(p) /\ p # q => DeadlineRank[p] < DeadlineRank[q]

\* Audience: client. A timed-out bounded call holds nothing. Shows through: a call returning
\* TimedOut returns no guard and other compatible calls can proceed.
TimedOutHoldsNothing == \A p \in Local : pc[p] = "timedout" => ~held[p]

\* Audience: client. Shared and exclusive holds remain mutually compatible. Shows through:
\* at most one writer enters and no writer enters beside a reader.
CompatibleKernelHolds ==
    \A p, q \in Procs :
        held[p] /\ held[q] /\ p # q => modes[p] = "shared" /\ modes[q] = "shared"

\* Audience: internal. A grant nobody can claim is released and the worker ends.
AnUnclaimedGrantIsReleased ==
    (worker = "grant" /\ [](Queue = {})) ~>
        (worker = "idle" /\ disposition = "released")

-----------------------------------------------------------------------------
(* The public BoundedLock contract under the projection.                      *)

ProjectedPc == [p \in ModelProcs |->
    IF p = Worker
    THEN IF Control = "expose-slot" /\ worker = "grant" THEN "held" ELSE "idle"
    ELSE pc[p]]
ProjectedModes == [p \in ModelProcs |->
    IF p = Worker THEN QueueMode ELSE modes[p]]
\* The worker's grant holds the lock for no caller until a waiter claims it or it is released.
ProjectedStray ==
    IF worker = "grant" /\ Control # "hide-stray" THEN QueueMode ELSE "none"

ProjectedAcquisition == [p \in ModelProcs |->
    IF p \in Local THEN acquisition[p] ELSE "none"]

Bounded == INSTANCE BoundedLock WITH
    Procs <- ModelProcs,
    Bounded <- Local,
    pc <- ProjectedPc,
    modes <- ProjectedModes,
    stray <- ProjectedStray,
    acquisition <- ProjectedAcquisition

\* Audience: internal. Every mechanism behaviour is one public BoundedLock step under a
\* projection that hides the worker and the claim slot.
BoundedLockRefined ==
    /\ Bounded!Init
    /\ [][Bounded!Next]_<<ProjectedPc, ProjectedModes, ProjectedStray, ProjectedAcquisition>>

\* Audience: client. Every bounded waiter either acquires or ends. Shows through: the bounded
\* lock call returns or its guarded work enters.
EveryBoundedWaitEnds == Bounded!EveryBoundedWaitEnds

\* Audience: client. The worker's grant is released once no bounded waiter remains to claim it.
\* Shows through: after a bounded wait times out and its holder releases, a call that waits is
\* let in.
AStrayHoldEnds == Bounded!AStrayHoldEnds

-----------------------------------------------------------------------------
(* Witnesses.                                                                *)

Witness_AWaiterTimesOutWhileTheWorkerWaits == ~sawTimeoutWhileWorkerWaits
Witness_AnUnclaimedGrantIsReleased == ~sawUnclaimedReleased
Witness_AClaimBeatsItsExpiry == ~sawClaimBeatsExpiry
Witness_TwoWaitersShareOneThread == ~sawTwoWaitersShareThread

Witness_AWaitingAcquisitionSurvivesAnotherClaim ==
    [][~(\E p, q \in Local :
        p # q /\ acquisition[p] = "spent" /\ pc[p] = "waiting"
        /\ Claim(q) /\ acquisition'[p] = "pending")]_vars
\* After a bounded wait times out, a call in the same process that will not wait, asking when no
\* hold it could see is left, is refused by the worker's grant.
Witness_ANonWaitingCallMeetsAnUnclaimedGrant == ~sawNeverMeetsUnclaimedGrant

=============================================================================
