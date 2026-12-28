\* Copyright (c) Michael Grier.
---------------------------- MODULE BoundedLock ---------------------------
(***************************************************************************)
(* The public contract of a lock acquisition that may wait without a bound *)
(* or only until a caller-owned deadline, or may refuse at once rather     *)
(* than wait. Waiters have no order. A grant may be shared with holders of *)
(* shared mode and excludes every holder otherwise. A bounded waiter may   *)
(* expire holding nothing; a process may die and release what it holds. A  *)
(* bounded request may also hold the lock for no caller -- a stray hold -- *)
(* until a bounded waiter takes it over or it is released. Queue threads,  *)
(* files and deadlines are deliberately absent.                            *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets

CONSTANTS
    \* @type: Set(Int);
    Procs,
    \* @type: Set(Int);
    Bounded

ASSUME Procs # {} /\ Bounded \subseteq Procs

Modes == {"shared", "exclusive"}
None == "none"
States == {"idle", "waiting", "held", "finished", "timedout", "refused", "dead"}

VARIABLES
    \* @type: Int -> Str;
    pc,
    \* @type: Int -> Str;
    modes,
    \* @type: Str;
    stray,
    \* @type: Int -> Str;
    acquisition

vars == <<pc, modes, stray, acquisition>>

\* @type: (Int -> a, Int, a) => Int -> a;
Set(f, p, value) == [f EXCEPT ![p] = value]
Held(p) == pc[p] = "held"
Holders == {p \in Procs : Held(p)}

\* Compatibility with the callers' holds alone.
CompatibleBesideStray(mode) ==
    IF mode = "shared"
    THEN \A p \in Holders : modes[p] = "shared"
    ELSE Holders = {}

\* Compatibility with every hold, a stray one included.
Compatible(mode) ==
    /\ CompatibleBesideStray(mode)
    /\ stray \in {None, "shared"}
    /\ mode = "shared" \/ stray = None

Init ==
    /\ pc = [p \in Procs |-> "idle"]
    /\ modes \in [Procs -> Modes]
    /\ stray = None
    /\ acquisition = [p \in Procs |-> "none"]

Request(p, mode) ==
    /\ pc[p] = "idle"
    /\ mode \in Modes
    /\ pc' = Set(pc, p, "waiting")
    /\ modes' = Set(modes, p, mode)
    /\ acquisition' = IF p \in Bounded THEN Set(acquisition, p, "pending") ELSE acquisition
    /\ UNCHANGED stray

\* A bounded waiter may take over a stray hold; other waiting requests still need their own grant.
Grant(p) ==
    /\ pc[p] = "waiting"
    /\ pc' = Set(pc, p, "held")
    /\ \/ Compatible(modes[p]) /\ UNCHANGED stray
       \/ /\ p \in Bounded
          /\ stray = modes[p]
          /\ CompatibleBesideStray(modes[p])
          /\ stray' = None
    /\ acquisition' = [q \in Procs |->
          IF q = p /\ p \in Bounded THEN "spent"
          ELSE IF stray # None /\ stray' = None /\ q \in Bounded
                  /\ pc[q] = "waiting" /\ acquisition[q] = "spent"
          THEN "pending" ELSE acquisition[q]]
    /\ UNCHANGED modes

\* A call that will not wait is refused only by a hold its mode conflicts with.
Refuse(p, mode) ==
    /\ pc[p] = "idle"
    /\ mode \in Modes
    /\ ~Compatible(mode)
    /\ pc' = Set(pc, p, "refused")
    /\ modes' = Set(modes, p, mode)
    /\ UNCHANGED <<stray, acquisition>>

Release(p) ==
    /\ pc[p] = "held"
    /\ pc' = Set(pc, p, "finished")
    /\ UNCHANGED <<modes, stray, acquisition>>

Expire(p) ==
    /\ p \in Bounded
    /\ pc[p] = "waiting"
    /\ pc' = Set(pc, p, "timedout")
    /\ UNCHANGED <<modes, stray, acquisition>>

Die(p) ==
    /\ pc[p] # "dead"
    /\ pc' = Set(pc, p, "dead")
    /\ UNCHANGED <<modes, stray, acquisition>>

\* A bounded request, whether or not its caller still waits, is granted for no caller.
TakeStray(mode) ==
    /\ stray = None
    /\ \E p \in Bounded : acquisition[p] = "pending" /\ modes[p] = mode
        /\ acquisition' = Set(acquisition, p, "spent")
    /\ Compatible(mode)
    /\ stray' = mode
    /\ UNCHANGED <<pc, modes>>

ReleaseStray ==
    /\ stray # None
    /\ stray' = None
    /\ UNCHANGED <<pc, modes, acquisition>>

Next ==
    \/ \E p \in Procs, mode \in Modes : Request(p, mode) \/ Refuse(p, mode)
    \/ \E p \in Procs : Grant(p) \/ Release(p) \/ Expire(p) \/ Die(p)
    \/ \E mode \in Modes : TakeStray(mode)
    \/ ReleaseStray

Spec == Init /\ [][Next]_vars

Expires == \/ \E p \in Bounded : Expire(p)
FairSpec == Spec /\ WF_vars(Expires) /\ WF_vars(ReleaseStray)

\* Audience: internal.
TypeOK ==
    /\ pc \in [Procs -> States]
    /\ modes \in [Procs -> Modes]
    /\ stray \in {None} \cup Modes
    /\ acquisition \in [Procs -> {"none", "pending", "spent"}]
    /\ \A p \in Procs : acquisition[p] # "none" => p \in Bounded

\* Audience: internal. A stray hold needs a bounded request, including one that timed out or died.
StrayHasARequest ==
    stray # None => \E p \in Bounded : acquisition[p] # "none"

\* Audience: internal.
StrayRequiresPendingAcquisition ==
    [][(stray = None /\ stray' # None) =>
        \E p \in Bounded : acquisition[p] = "pending"]_vars

Witness_ATimedOutAcquisitionCanBecomeStray ==
    [][~(\E p \in Bounded :
        pc[p] = "timedout" /\ acquisition[p] = "pending" /\ TakeStray(modes[p]))]_vars

\* Audience: client. A shared or exclusive lock never has incompatible holds, a stray one
\* included. Shows through: at most one writer and no reader beside a writer.
CompatibleHolders ==
    /\ \A p, q \in Procs :
        Held(p) /\ Held(q) /\ p # q => modes[p] = "shared" /\ modes[q] = "shared"
    /\ stray = "exclusive" => Holders = {}
    /\ stray = "shared" => \A p \in Holders : modes[p] = "shared"

\* Audience: client. A bounded wait leaves without holding a lock. Shows through: a call that
\* returns TimedOut has no lock guard.
TimedOutHoldsNothing == \A p \in Procs : pc[p] = "timedout" => ~Held(p)

\* Audience: client. Every bounded wait eventually returns or acquires. Shows through: a bounded
\* lock call returns or a writer enters its critical section.
EveryBoundedWaitEnds ==
    \A p \in Bounded : (pc[p] = "waiting") ~> (pc[p] \in {"held", "timedout", "dead"})

\* Audience: client. A stray hold that no bounded waiter remains to take over is released.
\* Shows through: after a bounded wait times out and its holder releases, a call that waits
\* is let in, even when no bounded wait is left to take the lock.
AStrayHoldEnds ==
    (stray # None /\ [](\A p \in Bounded : pc[p] # "waiting")) ~> (stray = None)

\* A waiter reached its deadline and left without a lock.
Witness_ATimedOutWaiter == \A p \in Bounded : pc[p] # "timedout"

\* A call that would not wait was refused by a stray hold while no caller held the lock.
Witness_ARefusalMeetsAStrayHold ==
    ~\E p \in Procs : pc[p] = "refused" /\ Holders = {} /\ stray # None

=============================================================================
