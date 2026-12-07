\* Copyright (c) Michael Grier.
---------------------------- MODULE BoundedLock ---------------------------
(***************************************************************************)
(* The public contract of a lock acquisition that may wait without a bound *)
(* or only until a caller-owned deadline. Waiters have no order. A grant  *)
(* may be shared with holders of shared mode and excludes every holder    *)
(* otherwise. A bounded waiter may expire holding nothing; a process may  *)
(* die and release what it holds. Queue threads, files and deadlines are  *)
(* deliberately absent from this module.                                  *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets

CONSTANTS
    Procs,
    Bounded

ASSUME Procs # {} /\ Bounded \subseteq Procs

Modes == {"shared", "exclusive"}
None == "none"
States == {"idle", "waiting", "held", "finished", "timedout", "dead"}

VARIABLES
    pc,
    modes

vars == <<pc, modes>>

Set(f, p, value) == [f EXCEPT ![p] = value]
Held(p) == pc[p] = "held"
Holders == {p \in Procs : Held(p)}
Compatible(mode) ==
    IF mode = "shared"
    THEN \A p \in Holders : modes[p] = "shared"
    ELSE Holders = {}

Init == pc = [p \in Procs |-> "idle"] /\ modes \in [Procs -> Modes]

Request(p, mode) ==
    /\ pc[p] = "idle"
    /\ mode \in Modes
    /\ pc' = Set(pc, p, "waiting")
    /\ modes' = Set(modes, p, mode)

Grant(p) ==
    /\ pc[p] = "waiting"
    /\ Compatible(modes[p])
    /\ pc' = Set(pc, p, "held")
    /\ UNCHANGED modes

Release(p) ==
    /\ pc[p] = "held"
    /\ pc' = Set(pc, p, "finished")
    /\ UNCHANGED modes

Expire(p) ==
    /\ p \in Bounded
    /\ pc[p] = "waiting"
    /\ pc' = Set(pc, p, "timedout")
    /\ UNCHANGED modes

Die(p) ==
    /\ pc[p] # "dead"
    /\ pc' = Set(pc, p, "dead")
    /\ UNCHANGED modes

Next ==
    \/ \E p \in Procs, mode \in Modes : Request(p, mode)
    \/ \E p \in Procs : Grant(p) \/ Release(p) \/ Expire(p) \/ Die(p)

Spec == Init /\ [][Next]_vars

Expires == \/ \E p \in Bounded : Expire(p)
FairSpec == Spec /\ WF_vars(Expires)

\* Audience: internal.
TypeOK == pc \in [Procs -> States] /\ modes \in [Procs -> Modes]

\* Audience: client. A shared or exclusive lock never has incompatible holders.
\* Shows through: at most one writer and no reader beside a writer.
CompatibleHolders ==
    \A p, q \in Procs :
        Held(p) /\ Held(q) /\ p # q => modes[p] = "shared" /\ modes[q] = "shared"

\* Audience: client. A bounded wait leaves without holding a lock. Shows through: a call that
\* returns TimedOut has no lock guard.
TimedOutHoldsNothing == \A p \in Procs : pc[p] = "timedout" => ~Held(p)

\* Audience: client. Every bounded wait eventually returns or acquires. Shows through: a bounded
\* lock call returns or a writer enters its critical section.
EveryBoundedWaitEnds ==
    \A p \in Bounded : (pc[p] = "waiting") ~> (pc[p] \in {"held", "timedout", "dead"})

\* A waiter reached its deadline and left without a lock.
Witness_ATimedOutWaiter == \A p \in Bounded : pc[p] # "timedout"

=============================================================================
