\* Copyright (c) Michael Grier.
----------------------- MODULE VfsDurabilityTrace ------------------------
(***************************************************************************)
(* The public Vfs contract replayed without MemFs inode bookkeeping.      *)
(* Metadata names paths, parents, moves and optional staging paths. Data  *)
(* is lowercase hex; 00 is the contract's zero token. Append and truncate  *)
(* carry their resulting value, so the finite alphabet includes it.       *)
(* Optional live/durable observations name path kinds and known bytes.    *)
(* Optional initial entries seed an existing OsFs scope as a baseline.     *)
(***************************************************************************)
EXTENDS VfsDurability, Json, TLC, Sequences

CONSTANT TraceFile

Log == ndJsonDeserialize(TraceFile)
Header == Log[1]
Trace == Tail(Log)
ToSet(sequence) == {sequence[i] : i \in 1..Len(sequence)}

TracePaths == ToSet(Header.paths)
\* TLC evaluates a definition substituted for a contract constant before it caches this module's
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
    IN [p \in TracePaths |->
            LET i == Search(p, 1, Len(entries)) IN IF i = 0 THEN 0 ELSE entries[i].parent]
TraceStaging == IF "staging" \in DOMAIN Header THEN ToSet(Header.staging) ELSE {}

TraceMove(move) ==
    [from |-> move.from, to |-> move.to,
     pairs |-> IF "pairs" \in DOMAIN move
               THEN {[old |-> pair.old, new |-> pair.new] : pair \in ToSet(move.pairs)}
               ELSE {[old |-> move.from, new |-> move.to]}]
TraceMoves ==
    (IF "moves" \in DOMAIN Header THEN {TraceMove(move) : move \in ToSet(Header.moves)} ELSE {})
    \cup {TraceMove(event) : event \in {e \in ToSet(Trace) : e.event = "Move"}}

Bytes(value) ==
    [i \in 1..((Len(value) + 1) \div 2) |->
        LET token == SubSeq(value, 2 * i - 1, IF 2 * i <= Len(value) THEN 2 * i ELSE 2 * i - 1)
        IN IF token = "00" THEN "0" ELSE token]

FieldValues(field) ==
    UNION {IF field \in DOMAIN event
           THEN {entry.value : entry \in {e \in ToSet(event[field]) : "value" \in DOMAIN e}}
           ELSE {} : event \in ToSet(Trace)}
TraceData ==
    {event.value : event \in {e \in ToSet(Trace) : "value" \in DOMAIN e}}
    \cup {event.suffix : event \in {e \in ToSet(Trace) : "suffix" \in DOMAIN e}}
    \cup FieldValues("live") \cup FieldValues("durable")
    \cup (IF "initial" \in DOMAIN Header
         THEN {entry.value : entry \in {e \in ToSet(Header.initial) : "value" \in DOMAIN e}}
         ELSE {})
\* Every prefix of every recorded value, as one set over (value, length) pairs so that TLC
\* deduplicates it once, by sorting. UNION over each value's prefix set instead checks every new
\* prefix against all those already collected, quadratic in the hundreds of thousands of prefixes
\* a long trace records.
TraceValues ==
    LET data == TraceData
        bytes == [value \in data |-> Bytes(value)]
        lengths == {Len(bytes[value]) : value \in data}
        longest == IF lengths = {} THEN 0 ELSE CHOOSE m \in lengths : \A k \in lengths : k <= m
    IN {<<>>, <<"0">>} \cup
       {IF n <= Len(bytes[value]) THEN SubSeq(bytes[value], 1, n) ELSE <<>> :
            value \in data, n \in 1..longest}

ASSUME Header.event = "Metadata" /\ Header.model = "VfsDurability"
ASSUME Cardinality(TracePaths) = Len(Header.paths)
\* Strictly increasing sorted entries, as many as the paths and each naming one, give every path
\* exactly one parent entry. The entries are bound once so the check sorts them once.
ASSUME LET entries == TraceParentEntries
       IN /\ Len(entries) = Cardinality(TracePaths)
          /\ \A i \in 1..(Len(entries) - 1) : entries[i].path < entries[i + 1].path
          /\ \A i \in 1..Len(entries) :
                /\ entries[i].path \in TracePaths
                /\ entries[i].parent = 0 \/ entries[i].parent \in TracePaths
ASSUME TraceStaging \subseteq TracePaths
ASSUME "initial" \in DOMAIN Header =>
    \A entry \in ToSet(Header.initial) :
        entry.path \in TracePaths /\ entry.kind \in {"file", "dir"} /\
        (entry.kind = "file" => "value" \in DOMAIN entry)
ASSUME "initial" \in DOMAIN Header =>
    Cardinality(ToSet(Header.initial)) = Cardinality({entry.path : entry \in ToSet(Header.initial)})

VARIABLE l

Event == IF l \in 1..Len(Trace) THEN Trace[l] ELSE [event |-> "end"]
IsEvent(name) == l \in 1..Len(Trace) /\ Event.event = name /\ l' = l + 1
KnownPath(p) == p \in Paths
Has(field) == field \in DOMAIN Event
EventPairs == {[old |-> pair.old, new |-> pair.new] : pair \in ToSet(Event.pairs)}

Matches(node, entry) ==
    /\ node.kind = entry.kind
    /\ (entry.kind = "file" /\ "value" \in DOMAIN entry) =>
        IF node.tail
        THEN IF "tail" \in DOMAIN entry /\ entry.tail
             THEN node.value = Bytes(entry.value)
             ELSE Prefix(node.value, Bytes(entry.value)) /\
                  Len(Bytes(entry.value)) - Len(node.value) <= node.limit
        ELSE node.value = Bytes(entry.value)
    /\ (entry.kind = "file" /\ "tail" \in DOMAIN entry) => node.tail = entry.tail
    /\ (entry.kind = "file" /\ "limit" \in DOMAIN entry) => node.limit = entry.limit

Observations(state, entries) ==
    \A entry \in ToSet(entries) : entry.path \in Paths /\ Matches(state[entry.path], entry)
Observed ==
    /\ Has("live") => Observations(live', Event.live)
    /\ Has("durable") => Observations(durable', Event.durable)

Result(p) ==
    Has("value") => Matches(live'[p], [kind |-> "file", value |-> Event.value])

TraceMoveAction ==
    /\ KnownPath(Event.from) /\ KnownPath(Event.to)
    /\ \E move \in AvailableMoves :
        /\ move.from = Event.from /\ move.to = Event.to
        /\ Has("pairs") => move.pairs = EventPairs
        /\ Move(move)

InitialEntries(p) ==
    IF "initial" \in DOMAIN Header THEN {entry \in ToSet(Header.initial) : entry.path = p}
    ELSE {}
InitialNode(p) ==
    LET entries == InitialEntries(p)
    IN IF entries = {} THEN Absent
       ELSE LET entry == CHOOSE e \in entries : TRUE
            IN IF entry.kind = "dir" THEN Directory ELSE File(Known(Bytes(entry.value)))
InitialSynced(p) == Data(InitialNode(p))
InitialSame(p) == InitialEntries(p) # {}
TraceInit ==
    /\ l = 1
    /\ IF "initial" \notin DOMAIN Header THEN Init
       ELSE /\ live = [p \in Paths |-> InitialNode(p)]
            /\ durable = live
            /\ synced = [p \in Paths |-> InitialSynced(p)]
            /\ same = [p \in Paths |-> InitialSame(p)]
            /\ pending = NoPending /\ staging = NoStaging

TraceNext ==
    /\ \/ IsEvent("Write") /\ KnownPath(Event.path) /\ Has("value") /\
            Write(Event.path, Bytes(Event.value))
       \/ IsEvent("AppendFile") /\ KnownPath(Event.path) /\ Has("suffix") /\ Has("value") /\
            AppendFile(Event.path, Bytes(Event.suffix)) /\ Result(Event.path)
       \/ IsEvent("Truncate") /\ KnownPath(Event.path) /\ Has("len") /\ Has("value") /\
            Truncate(Event.path, Event.len) /\ Result(Event.path)
       \/ IsEvent("Copy") /\ KnownPath(Event.from) /\ KnownPath(Event.to) /\
            Copy(Event.from, Event.to) /\ Result(Event.to)
       \/ IsEvent("CreateDir") /\ KnownPath(Event.path) /\ CreateDir(Event.path)
       \/ IsEvent("CreateDirAll") /\ KnownPath(Event.path) /\ CreateDirAll(Event.path)
       \/ IsEvent("RemoveFile") /\ KnownPath(Event.path) /\ RemoveFile(Event.path)
       \/ IsEvent("RemoveDir") /\ KnownPath(Event.path) /\ RemoveDir(Event.path)
       \/ IsEvent("RemoveTree") /\ KnownPath(Event.path) /\ RemoveTree(Event.path)
       \/ IsEvent("SyncFile") /\ KnownPath(Event.path) /\ SyncFile(Event.path)
       \/ IsEvent("SyncDir") /\ KnownPath(Event.path) /\ SyncDir(Event.path)
       \/ IsEvent("Move") /\ TraceMoveAction
       \/ IsEvent("Rename") /\ KnownPath(Event.path) /\ Rename(Event.path, Event.path)
       \/ IsEvent("PublishNew") /\ KnownPath(Event.path) /\ Has("value") /\
            PublishNew(Event.path, Bytes(Event.value))
       \/ IsEvent("Crash") /\ Crash
       \/ IsEvent("Observe") /\ (Has("live") \/ Has("durable")) /\ UNCHANGED vars
    /\ Observed
    /\ TreeShape(live')
    /\ Has("seq") => Event.seq = l

TraceSpec == TraceInit /\ [][TraceNext]_<<vars, l>>

\* Audience: internal. The trace cursor and each supplied sequence advance together.
TraceBound ==
    /\ l \in 1..Len(Trace) + 1
    /\ Has("seq") => Event.seq = l

\* The DFS goal; its violation means a behaviour consumed every event.
Witness_TraceComplete == l <= Len(Trace)

\* Audience: internal. Only a behaviour consuming every event is accepted.
TraceAccepted ==
    LET d == TLCGet("stats").diameter
    IN IF d - 1 = Len(Trace) THEN TRUE
       ELSE Print(<<"trace rejected after event", d - 1, "of", Len(Trace)>>, FALSE)
=============================================================================
