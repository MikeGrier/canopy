\* Copyright (c) Michael Grier.
--------------------- MODULE MemFsDurabilityTrace -----------------------
(***************************************************************************)
(* The first NDJSON record is metadata; the remaining records name actions. *)
(* Paths and moves are converted from JSON sequences to model sets. The    *)
(* action count bounds unobserved inode allocation; observed IDs are kept. *)
(***************************************************************************)
EXTENDS MemFsDurability, Json, TLC, Sequences

CONSTANT TraceFile

Log == ndJsonDeserialize(TraceFile)
Header == Log[1]
Trace == Tail(Log)
ToSet(sequence) == {sequence[i] : i \in 1..Len(sequence)}

TracePaths == ToSet(Header.paths)
\* TLC evaluates a definition substituted for a model constant before it caches this module's
\* definitions, so the sorted entries are bound once here; each path's entry is then found by
\* binary search rather than by filtering every entry.
TraceParentEntries == SortSeq(Header.parents, LAMBDA a, b : a.path < b.path)
TraceParents ==
    LET entries == TraceParentEntries
        RECURSIVE Search(_, _, _)
        Search(p, lo, hi) ==
            IF lo > hi THEN 0
            ELSE LET mid == (lo + hi) \div 2
                 IN IF entries[mid].path = p THEN mid
                    ELSE IF entries[mid].path < p THEN Search(p, mid + 1, hi)
                    ELSE Search(p, lo, mid - 1)
    IN [p \in TracePaths |-> entries[Search(p, 1, Len(entries))].parent]
TraceMove(move) == [from |-> move.from, to |-> move.to,
    pairs |-> {[old |-> pair.old, new |-> pair.new] : pair \in ToSet(move.pairs)}]
TraceMoves == {TraceMove(move) : move \in ToSet(Header.moves)}
TraceFieldInodes(field) == UNION {
    IF field \in DOMAIN event THEN {entry.inode : entry \in ToSet(event[field])} ELSE {}
    : event \in ToSet(Trace)}
TraceInodes == {1, Len(Trace)} \cup
    UNION {TraceFieldInodes(field) : field \in {"live", "durable", "liveData", "durableData"}}
TraceMaxInodes == LET inodes == TraceInodes IN CHOOSE n \in inodes : \A m \in inodes : m <= n
TraceFieldValues(field) == UNION {
    IF field \in DOMAIN event THEN {entry.value : entry \in ToSet(event[field])} ELSE {}
    : event \in ToSet(Trace)}
TraceValues ==
    LET trace == Trace
        logged == {trace[i].value : i \in {j \in 1..Len(trace) : "value" \in DOMAIN trace[j]}}
                  \cup {trace[i].suffix : i \in {j \in 1..Len(trace) : "suffix" \in DOMAIN trace[j]}}
                  \cup TraceFieldValues("liveData") \cup TraceFieldValues("durableData")
    IN logged \cup {""}

ASSUME Header.event = "Metadata"
\* Strictly increasing sorted entries, as many as the paths and each naming one, give every path
\* exactly one parent entry. The entries are bound once so the check sorts them once.
ASSUME LET entries == TraceParentEntries
       IN /\ Len(entries) = Cardinality(TracePaths)
          /\ \A i \in 1..(Len(entries) - 1) : entries[i].path < entries[i + 1].path
          /\ \A i \in 1..Len(entries) : entries[i].path \in TracePaths

VARIABLE l

\* The trace may be a tree: the traces of a family that share a history, merged so the history is
\* checked once. An event with `next` names the events that may follow it, and one with `end` is
\* where a member trace ends; an event with neither is followed by the next one, and a linear trace
\* has neither. A member's end is a position past the events, distinct for each end.
Successors(i) ==
    (IF "next" \in DOMAIN Trace[i] THEN ToSet(Trace[i].next)
     ELSE IF i < Len(Trace) THEN {i + 1} ELSE {Len(Trace) + 1})
    \cup (IF "end" \in DOMAIN Trace[i] THEN {Len(Trace) + i} ELSE {})

Event == IF l \in 1..Len(Trace) THEN Trace[l] ELSE [event |-> "end"]
EventPairs == {[old |-> pair.old, new |-> pair.new] : pair \in ToSet(Event.pairs)}
IsEvent(name) == l \in 1..Len(Trace) /\ Event.event = name /\ l' \in Successors(l)

\* A step that consumes the last event of a member trace prints that event's position; a tree is
\* accepted when every member's end is printed. Printing rather than a TLC register keeps the ends
\* reached before a checkpoint in a resumed run's log, since TLC does not checkpoint registers.
EndReached == IF l' > Len(Trace) THEN PrintT(<<"trace end reached at event", l>>) ELSE TRUE

TraceCreatedInode(p) ==
    IF "live" \in DOMAIN Event
    THEN LET ids == {entry.inode : entry \in {e \in ToSet(Event.live) :
                        e.path = p /\ e.kind = "file"}}
         IN IF ids # {} THEN CHOOSE id \in ids : TRUE
            ELSE IF FreeInodes # {} THEN Fresh ELSE 0
    ELSE IF FreeInodes # {} THEN Fresh ELSE 0

TraceCreate(p, value) == CreateFileAt(p, value, TraceCreatedInode(p))
TraceAppend(p, suffix, value) ==
    IF live[p] = Absent THEN AppendFileAt(p, suffix, value, TraceCreatedInode(p))
    ELSE AppendFile(p, suffix, value)
TraceCopy(from, to, value) ==
    IF live[to] = Absent THEN CopyFileAt(from, to, value, TraceCreatedInode(to))
    ELSE CopyFile(from, to, value)
TracePublish(p, value) == PublishNewAt(p, value, TraceCreatedInode(p))

TraceChoice(p) ==
    LET entries == {entry \in ToSet(Event.choices) : entry.path = p}
    IN IF entries = {} THEN "lose" ELSE (CHOOSE entry \in entries : TRUE).outcome
TraceOutcomeChoice == [p \in Paths |-> TraceChoice(p)]

\* The bytes the event records for each surviving file; an inode it does not record holds none.
\* CrashOutcomeWith checks them against the outcomes the model allows, so taking them from the
\* event selects one outcome rather than enumerating every assignment of data to inodes.
TraceOutcomeData ==
    LET recorded == IF "durableData" \in DOMAIN Event THEN ToSet(Event.durableData) ELSE {}
    IN [i \in Inodes |->
        LET entries == {entry \in recorded : entry.inode = i}
        IN IF entries = {} THEN None ELSE (CHOOSE entry \in entries : TRUE).value]

TraceOutcome(choice) ==
    /\ \A entry \in ToSet(Event.choices) : entry.path \in Paths
    /\ \A p \in Paths : choice[p] = TraceChoice(p)
    /\ OutcomeCrashWith(choice, TraceOutcomeData)
    /\ \A entry \in ToSet(Event.choices) :
        IF "at" \notin DOMAIN entry \/ live[entry.path].kind # "file" THEN TRUE
        ELSE LET id == live[entry.path].inode
                 current == IF liveData[id] = None THEN "" ELSE liveData[id]
                 old == IF durableData[id] = None THEN "" ELSE durableData[id]
                 base == IF abstractPending[entry.path] = "append" /\ StartsWith(old, current)
                         THEN old ELSE ""
                 available == ByteLength(current) - ByteLength(base)
                 n == IF entry.at > available THEN available ELSE entry.at
             IN IF live'[entry.path].kind # "file" THEN TRUE
                ELSE IF current = old /\ durableData[id] # None THEN liveData'[id] = current
                ELSE IF entry.outcome = "prefix" THEN liveData'[id] =
                         IF Len(base) + 2 * n = 0 THEN "" ELSE SubSeq(current, 1, Len(base) + 2 * n)
                ELSE IF entry.outcome = "zeros" THEN liveData'[id] = base \o OutcomeZeros(n)
                ELSE TRUE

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

\* The contract's directory sync and move restated to evaluate only the paths each can change
\* (VfsDurabilityFast), under the same substitutions as Vfs. A trace configuration names these
\* in place of the contract's actions -- SyncDir <- [VfsDurability] FastSyncDir and
\* Move <- [VfsDurability] FastMove -- since TLC resolves such an override in this module.
VfsFast == INSTANCE VfsDurabilityFast WITH
    Paths <- Paths,
    Values <- ContractValues,
    ParentTable <- ParentTable,
    Moves <- Moves,
    Staging <- {},
    NoStaleData <- TRUE,
    Control <- "none",
    live <- ProjectedLive,
    durable <- ProjectedDurable,
    synced <- ProjectedSynced,
    pending <- ProjectedPending,
    same <- ProjectedSame,
    staging <- ProjectedStaging
FastSyncDir(p) == VfsFast!SyncDirFast(p)
FastMove(move) == VfsFast!MoveFast(move)

TraceInit == Init /\ l = 1

TraceNext ==
    /\ \/ IsEvent("CreateDir") /\ CreateDir(Event.path) /\ Vfs!CreateDir(Event.path)
       \/ IsEvent("CreateFile") /\ TraceCreate(Event.path, Event.value) /\ Vfs!Write(Event.path, Bytes(Event.value))
       \/ IsEvent("WriteFile") /\ WriteFile(Event.path, Event.value) /\ Vfs!Write(Event.path, Bytes(Event.value))
       \/ IsEvent("Append") /\ TraceAppend(Event.path, Event.suffix, Event.value) /\ Vfs!AppendFile(Event.path, Bytes(Event.suffix))
       \/ IsEvent("Truncate") /\ TruncateFile(Event.path, Event.len, Event.value) /\ Vfs!Truncate(Event.path, Event.len)
       \/ IsEvent("CopyFile") /\ TraceCopy(Event.from, Event.to, Event.value) /\ Vfs!Copy(Event.from, Event.to)
       \/ IsEvent("PublishNew") /\ TracePublish(Event.path, Event.value) /\ Vfs!PublishNew(Event.path, Bytes(Event.value))
       \/ IsEvent("Metadata") /\ Metadata(Event.path, Event.kind) /\ UNCHANGED contract
       \/ IsEvent("RemoveFile") /\ RemoveFile(Event.path) /\ Vfs!RemoveFile(Event.path)
       \/ IsEvent("RemoveEmptyDir") /\ RemoveEmptyDir(Event.path) /\ Vfs!RemoveDir(Event.path)
       \/ IsEvent("RemoveTree") /\ RemoveTree(Event.path) /\ Vfs!RemoveTree(Event.path)
       \/ IsEvent("SyncFile") /\ (IF Parent(Event.path) = 0
                                  THEN SyncRootFile(Event.path) ELSE SyncFile(Event.path)) /\ Vfs!SyncFile(Event.path)
       \/ IsEvent("SyncDir") /\ SyncDir(Event.path) /\ Vfs!SyncDir(Event.path)
       \/ IsEvent("Move") /\ \E move \in AvailableMoves :
            /\ move.from = Event.from /\ move.to = Event.to
            /\ "pairs" \in DOMAIN Event => move.pairs = EventPairs
            /\ Move(move) /\ Vfs!Move(move)
       \/ IsEvent("Rename") /\ Event.path \in Paths /\ live[Event.path] # Absent /\
            UNCHANGED vars /\ Vfs!Rename(Event.path, Event.path)
       \/ IsEvent("Crash") /\ Crash /\ Vfs!Crash /\ ContractMatches' /\ CrashDataMatches
       \/ IsEvent("CrashOutcome") /\ TraceOutcome(TraceOutcomeChoice)
    /\ Observed
    /\ EndReached

TraceSpec == TraceInit /\ [][TraceNext]_<<vars, l>>

\* Audience: internal. Every recorded action consumes exactly one event of a linear trace and the
\* trace bounds it; a tree's events are numbered in merge order, not by their recorded sequence.
TraceBound ==
    /\ l \in 1..Len(Trace) + 1
    /\ ("seq" \in DOMAIN Event) => Event.seq = l

\* The DFS goal; its violation means a behaviour consumed every event.
Witness_TraceComplete == l <= Len(Trace)

\* Audience: internal. The postcondition accepts only a behaviour that consumed every event of a
\* linear trace. A tree has no single length; its runner accepts it by the ends EndReached prints.
TraceAccepted ==
    LET d == TLCGet("stats").diameter
    IN IF d - 1 = Len(Trace) THEN TRUE
       ELSE Print(<<"trace rejected after event", d - 1, "of", Len(Trace)>>, FALSE)
=============================================================================
