\* Copyright (c) Michael Grier.
--------------------- MODULE MemFsDurabilityTrace -----------------------
(***************************************************************************)
(* The first NDJSON record is metadata; the remaining records name actions. *)
(* Paths and moves are converted from JSON sequences to model sets. The    *)
(* action count bounds both model steps and inode allocation.              *)
(***************************************************************************)
EXTENDS MemFsDurability, Json, TLC, Sequences

CONSTANT TraceFile

Log == ndJsonDeserialize(TraceFile)
Header == Log[1]
Trace == Tail(Log)
ToSet(sequence) == {sequence[i] : i \in 1..Len(sequence)}

TracePaths == ToSet(Header.paths)
TraceParents == [p \in TracePaths |->
    LET entries == {entry \in ToSet(Header.parents) : entry.path = p}
    IN (CHOOSE entry \in entries : TRUE).parent]
TraceMove(move) == [from |-> move.from, to |-> move.to,
    pairs |-> {[old |-> pair.old, new |-> pair.new] : pair \in ToSet(move.pairs)}]
TraceMoves == {TraceMove(move) : move \in ToSet(Header.moves)}
TraceMaxSteps == Len(Trace)
TraceValues ==
    LET logged == {Trace[i].value : i \in {j \in 1..Len(Trace) : "value" \in DOMAIN Trace[j]}}
    IN IF logged = {} THEN {""} ELSE logged

ASSUME Header.event = "Metadata"
ASSUME Cardinality(ToSet(Header.parents)) = Cardinality(TracePaths)
ASSUME \A p \in TracePaths : Cardinality({entry \in ToSet(Header.parents) : entry.path = p}) = 1
ASSUME \A entry \in ToSet(Header.parents) : entry.path \in TracePaths

VARIABLE l

Event == IF l \in 1..Len(Trace) THEN Trace[l] ELSE [event |-> "end"]
EventPairs == {[old |-> pair.old, new |-> pair.new] : pair \in ToSet(Event.pairs)}
IsEvent(name) == l \in 1..Len(Trace) /\ Event.event = name /\ l' = l + 1

NodesMatch(state, entries) ==
    \A entry \in ToSet(entries) :
        state[entry.path] = [kind |-> entry.kind, inode |-> entry.inode]
DataMatch(state, entries) ==
    \A entry \in ToSet(entries) : state[entry.inode] = entry.value

Observed ==
    /\ "live" \in DOMAIN Event => NodesMatch(live', Event.live)
    /\ "durable" \in DOMAIN Event => NodesMatch(durable', Event.durable)
    /\ "liveData" \in DOMAIN Event => DataMatch(liveData', Event.liveData)
    /\ "durableData" \in DOMAIN Event => DataMatch(durableData', Event.durableData)

TraceInit == Init /\ l = 1

TraceNext ==
    /\ \/ IsEvent("CreateDir") /\ CreateDir(Event.path)
       \/ IsEvent("CreateFile") /\ CreateFile(Event.path, Event.value)
       \/ IsEvent("WriteFile") /\ WriteFile(Event.path, Event.value)
       \/ IsEvent("Append") /\ AppendFile(Event.path, Event.suffix, Event.value)
       \/ IsEvent("Truncate") /\ TruncateFile(Event.path, Event.len, Event.value)
       \/ IsEvent("CopyFile") /\ CopyFile(Event.from, Event.to, Event.value)
       \/ IsEvent("PublishNew") /\ PublishNew(Event.path, Event.value)
       \/ IsEvent("Metadata") /\ Metadata(Event.path, Event.kind)
       \/ IsEvent("RemoveFile") /\ RemoveFile(Event.path)
       \/ IsEvent("RemoveEmptyDir") /\ RemoveEmptyDir(Event.path)
       \/ IsEvent("RemoveTree") /\ RemoveTree(Event.path)
       \/ IsEvent("SyncFile") /\ IF Parent(Event.path) = 0
                                  THEN SyncRootFile(Event.path) ELSE SyncFile(Event.path)
       \/ IsEvent("SyncDir") /\ SyncDir(Event.path)
       \/ IsEvent("Move") /\ \E move \in AvailableMoves :
            /\ move.from = Event.from /\ move.to = Event.to
            /\ "pairs" \in DOMAIN Event => move.pairs = EventPairs
            /\ Move(move)
       \/ IsEvent("Crash") /\ Crash
    /\ Observed

TraceSpec == TraceInit /\ [][TraceNext]_<<vars, l>>

\* Audience: internal. Every recorded action consumes exactly one model step and the trace bounds it.
TraceBound == MaxSteps = Len(Trace) /\ steps = l - 1

\* The DFS goal; its violation means a behaviour consumed every event.
Witness_TraceComplete == l <= Len(Trace)

\* Audience: internal. The postcondition accepts only a behaviour that consumed every event.
TraceAccepted ==
    LET d == TLCGet("stats").diameter
    IN IF d - 1 = Len(Trace) THEN TRUE
       ELSE Print(<<"trace rejected after event", d - 1, "of", Len(Trace)>>, FALSE)
=============================================================================
