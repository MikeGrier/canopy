\* Copyright (c) Michael Grier.
------------------------ MODULE WaiterQueueTrace -------------------------
(***************************************************************************)
(* Replays the Unix queue mutex's events. The native worker and local      *)
(* callers are observed; the external holder and asker are left idle.     *)
(***************************************************************************)
EXTENDS WaiterQueue, Json, Sequences, Integers

CONSTANT TraceFile

OtherRole == -1
WorkerRole == -2
AskerRole == -3
Trace == ndJsonDeserialize(TraceFile)
TraceLocal == {Trace[i].proc : i \in {j \in 1..Len(Trace) : Trace[j].event = "RequestLocal"}}
TraceMode == CHOOSE mode \in Modes : \E i \in 1..Len(Trace) :
                "mode" \in DOMAIN Trace[i] /\ Trace[i].mode = mode
TraceDeadline(p) ==
    LET i == CHOOSE j \in 1..Len(Trace) : Trace[j].event = "RequestLocal" /\ Trace[j].proc = p
    IN Trace[i].deadline

Before(a, b) ==
    IF a[1] # b[1] THEN a[1] < b[1]
    ELSE IF a[2] # b[2] THEN a[2] < b[2]
    ELSE IF a[3] # b[3] THEN a[3] < b[3]
    ELSE IF a[4] # b[4] THEN a[4] < b[4]
    ELSE IF a[5] # b[5] THEN a[5] < b[5]
    ELSE a[6] < b[6]

TraceRank == [p \in Local |-> 1 + Cardinality({q \in Local :
                 Before(TraceDeadline(q), TraceDeadline(p))})]

VARIABLE l
Event == IF l \in 1..Len(Trace) THEN Trace[l] ELSE [event |-> "end"]
IsEvent(name) == l \in 1..Len(Trace) /\ Event.event = name /\ l' = l + 1
ToSet(s) == {s[i] : i \in 1..Len(s)}

Observed ==
    /\ "waiters" \in DOMAIN Event => Queue' = ToSet(Event.waiters)
    /\ "due" \in DOMAIN Event => due' = ToSet(Event.due)
    /\ "worker" \in DOMAIN Event => worker' = Event.worker
    /\ "disposition" \in DOMAIN Event => disposition' = Event.disposition

TraceInit == l = 1 /\ Init

TraceNext ==
    /\ \/ IsEvent("RequestLocal") /\ RequestLocal(Event.proc)
       \/ IsEvent("StartWorker") /\ StartWorker
       \/ IsEvent("KernelGrant") /\ KernelGrant
       \/ IsEvent("Claim") /\ Claim(Event.proc)
       \/ IsEvent("ReleaseUnclaimed") /\ ReleaseUnclaimed
       \/ IsEvent("DeadlineArrives") /\ DeadlineArrives(Event.proc)
       \/ IsEvent("Expire") /\ Expire(Event.proc)
       \/ IsEvent("Release") /\ Release(Event.proc)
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
