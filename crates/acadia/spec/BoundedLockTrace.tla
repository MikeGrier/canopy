\* Copyright (c) Michael Grier.
------------------------- MODULE BoundedLockTrace ------------------------
(***************************************************************************)
(* Replays recorded lock acquisitions against BoundedLock. Each recorded   *)
(* process is one acquisition; the file and span select a separate trace.  *)
(* Unlogged values are reconstructed only where the model permits it.      *)
(***************************************************************************)
EXTENDS BoundedLock, Json, TLC, Sequences, Naturals

CONSTANT TraceFile

Trace == ndJsonDeserialize(TraceFile)
TraceProcs == {Trace[i].proc : i \in {j \in 1..Len(Trace) : "proc" \in DOMAIN Trace[j]}}
TraceBounded == {Trace[i].proc : i \in {j \in 1..Len(Trace) :
                    "proc" \in DOMAIN Trace[j] /\ "bounded" \in DOMAIN Trace[j] /\ Trace[j].bounded}}

LoggedMode(p) ==
    LET choices == {Trace[i].mode : i \in {j \in 1..Len(Trace) :
                       "proc" \in DOMAIN Trace[j] /\ Trace[j].proc = p /\ "mode" \in DOMAIN Trace[j]}}
    IN IF choices # {} THEN CHOOSE mode \in choices : TRUE ELSE "exclusive"

VARIABLE l

Event == IF l \in 1..Len(Trace) THEN Trace[l] ELSE [event |-> "end"]

IsEvent(name) ==
    /\ l \in 1..Len(Trace)
    /\ Event.event = name
    /\ l' = l + 1

Observed ==
    "stray" \in DOMAIN Event => stray' = Event.stray

TraceInit ==
    /\ l = 1
    /\ pc = [p \in Procs |-> "idle"]
    /\ modes = [p \in Procs |-> LoggedMode(p)]
    /\ stray = None
    /\ acquisition = [p \in Procs |-> "none"]

TraceNext ==
    /\ \/ IsEvent("Request") /\ Request(Event.proc, Event.mode)
       \/ IsEvent("Grant") /\ Grant(Event.proc)
       \/ IsEvent("Refuse") /\ Refuse(Event.proc, Event.mode)
       \/ IsEvent("Release") /\ Release(Event.proc)
       \/ IsEvent("Expire") /\ Expire(Event.proc)
       \/ IsEvent("Die") /\ Die(Event.proc)
       \/ IsEvent("Cancel") /\ Event.proc \in Bounded /\ pc[Event.proc] = "waiting" /\ UNCHANGED vars
       \/ IsEvent("TakeStray") /\ TakeStray(Event.mode)
       \/ IsEvent("ReleaseStray") /\ ReleaseStray
    /\ Observed

TraceSpec == TraceInit /\ [][TraceNext]_<<vars, l>>

\* The DFS goal; its violation means a behaviour consumed every event.
Witness_TraceComplete == l <= Len(Trace)

\* Audience: internal. The postcondition accepts only a behaviour that consumed every event.
TraceAccepted ==
    LET d == TLCGet("stats").diameter
    IN IF d - 1 = Len(Trace) THEN TRUE
       ELSE Print(<<"trace rejected after event", d - 1, "of", Len(Trace)>>, FALSE)
=============================================================================
