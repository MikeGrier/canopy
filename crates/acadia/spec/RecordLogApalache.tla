\* Copyright (c) Michael Grier.
--------------------------- MODULE RecordLogApalache ---------------------
(***************************************************************************)
(* Finite, Apalache-compatible record-log projection. The exact recursive *)
(* parser remains the TLC oracle. Frames and parse steps are bounded here; *)
(* trace encoding is outside this proof projection.                       *)
(***************************************************************************)
EXTENDS Naturals, Sequences

CONSTANTS
    \* @type: Int;
    MaxRecords,
    \* @type: Int;
    PathId,
    \* @type: Str;
    Fault,
    \* The trace supplies opaque payload identities; exhaustive configurations use A and B.
    \* @type: Set(Str);
    Payloads,
    \* Exhaustive byte sequences; trace configurations instead supply encoded histories.
    \* @type: Set(Seq(Str));
    ValueSequences,
    \* @type: Int;
    MaxLen

LogPaths == {PathId}
LogPath == PathId
LogParents == [p \in LogPaths |-> 0]
DefaultPayloads == {"A", "B"}
\* @type: Set(Seq(Str));
EmptyValues == {value \in {<<>>} : FALSE}
\* @type: Set(Seq(Str));
HarnessValues == {<<>>}
Hex == {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
        "a", "b", "c", "d", "e", "f"}

ASSUME MaxRecords \in 1..3
ASSUME MaxLen \in 1..33
ASSUME PathId \in Nat \ {0}
ASSUME Fault \in {"none", "append-without-sync", "checksum-accepts-torn", "legacy", "corrupt"}
ASSUME Payloads # {}

\* @type: (Str) => Seq(Str);
Checksum(payload) ==
    IF payload = "A" THEN <<"e", "1", "6", "d", "c", "d", "e", "e">>
    ELSE IF payload = "B" THEN <<"f", "2", "3", "d", "3", "e", "1", "a">>
    ELSE IF payload = "C" THEN <<"0", "0", "5", "6", "b", "d", "1", "9">>
    ELSE <<"c", "0", "0", "0", "0", "0", "0", "0">>
\* @type: (Str) => Seq(Str);
Line(payload) == Checksum(payload) \o <<" ", payload>>
\* @type: (Str) => Seq(Str);
Frame(payload) == Line(payload) \o <<"\n">>
\* @type: Seq(Str);
ZeroLine == <<"0", "0", "0", "0", "0", "0", "0", "0", " ", "A">>
ZeroFrame == ZeroLine \o <<"\n">>
\* @type: Seq(Str);
LegacyFrame == <<"{", "o", "l", "d", "}", "\n">>

\* @type: (Seq(Str)) => Seq(Str);
Frames(records) ==
    IF Len(records) = 0 THEN <<>>
    ELSE IF Len(records) = 1 THEN Frame(records[1])
    ELSE IF Len(records) = 2 THEN Frame(records[1]) \o Frame(records[2])
    ELSE Frame(records[1]) \o Frame(records[2]) \o Frame(records[3])

\* @type: Set(Seq(Str));
Histories == {<<>>} \cup {<<p>> : p \in Payloads}
    \cup (IF MaxRecords >= 2 THEN {<<p, q>> : p, q \in Payloads} ELSE {})
    \cup (IF MaxRecords >= 3 THEN {<<p, q, r>> : p, q, r \in Payloads} ELSE {})
\* @type: (Int, Seq(Str)) => Set(Seq(Str));
Framed(n, bytes) == {bytes \o Frames(records) : records \in {h \in Histories : Len(h) <= n}}
\* @type: (Seq(Str)) => Set(Seq(Str));
Prefixes(bytes) == {IF n = 0 THEN <<>> ELSE SubSeq(bytes, 1, n) :
    n \in {i \in 0..33 : i <= Len(bytes)}}
\* @type: Set(Seq(Str));
DefaultValueSequences == UNION {Prefixes(bytes) : bytes \in Framed(MaxRecords, <<>>)}
ASSUME ValueSequences # {}

\* @type: Set(Seq(Str));
LogValues == {<<>>, <<"0">>} \cup
    (IF Fault = "checksum-accepts-torn" THEN {ZeroFrame}
     ELSE IF Fault = "legacy" THEN {LegacyFrame}
     ELSE IF Fault = "corrupt" THEN {ZeroFrame \o Frame("B")}
     ELSE {}) \cup ValueSequences
ASSUME \A v \in LogValues : Len(v) <= MaxLen
LogMaxLen == MaxLen
\* @type: Seq(Str);
ZeroBlock == <<"0", "0", "0", "0", "0", "0", "0", "0">>
\* @type: Seq(Str);
AllZeroes == ZeroBlock \o ZeroBlock \o ZeroBlock \o ZeroBlock \o ZeroBlock
LogZeroes == SubSeq(AllZeroes, 1, LogMaxLen)
LogAncestors == [p \in LogPaths |-> {q \in LogPaths : FALSE}]
LogMoves == {move \in {[from |-> PathId, to |-> PathId,
    pairs |-> {[old |-> PathId, new |-> PathId]}]} : FALSE}
LogStaging == {p \in LogPaths : FALSE}

VARIABLES
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    vfsLive,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    vfsDurable,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    vfsSynced,
    \* @type: Int -> Str;
    vfsPending,
    \* @type: Int -> Bool;
    vfsSame,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    vfsStaging,
    \* Attempts include interrupted appends; acknowledgements are calls that returned.
    \* @type: Seq(Str);
    history,
    \* @type: Seq(Str);
    acknowledged,
    \* @type: Bool;
    opened,
    \* @type: Str;
    phase,
    \* @type: {records: Seq(Str), status: Str, cut: Int};
    observed

Vfs == INSTANCE VfsDurabilityApalache WITH
    Paths <- LogPaths, Values <- LogValues, ParentTable <- LogParents,
    Moves <- LogMoves, Staging <- LogStaging, NoStaleData <- TRUE, Control <- "none",
    MaxLen <- LogMaxLen, AncestorTable <- LogAncestors, Zeroes <- LogZeroes,
    live <- vfsLive, durable <- vfsDurable, synced <- vfsSynced,
    pending <- vfsPending, same <- vfsSame, staging <- vfsStaging

ProjectionMaxLen == LogMaxLen
vfsVars == <<vfsLive, vfsDurable, vfsSynced, vfsPending, vfsSame, vfsStaging>>
vars == <<vfsVars, history, acknowledged, opened, phase, observed>>

\* @type: (Seq(Str), Str, Int) => {records: Seq(Str), status: Str, cut: Int};
Result(records, status, cut) == [records |-> records, status |-> status, cut |-> cut]
\* @type: {records: Seq(Str), status: Str, cut: Int};
EmptyRead == Result(<<>>, "ok", 0)
\* @type: (Seq(Str), Seq(Str)) => Bool;
Prefix(prefix, value) == Vfs!Prefix(prefix, value)

\* @type: (Seq(Str), Bool) => Bool;
ChecksumOK(line, acceptTorn) ==
    (\E payload \in Payloads : line = Line(payload))
    \/ (acceptTorn /\ line = ZeroLine)

\* @type: (Seq(Str)) => Bool;
ChecksumStart(line) == line # <<>> /\ line[1] \in Hex
\* @type: (Seq(Str)) => Str;
PayloadOf(line) == line[10]

\* @type: (Seq(Str), Int, Seq(Str), Bool) => {records: Seq(Str), status: Str, cut: Int};
ReadLine(bytes, pos, records, acceptTorn) ==
    IF pos > Len(bytes) THEN Result(records, "ok", pos - 1)
    ELSE LET end == IF pos <= Len(bytes) /\ bytes[pos] = "\n" THEN pos
                    ELSE IF pos + 10 <= Len(bytes) /\ bytes[pos + 10] = "\n" THEN pos + 10
                    ELSE IF pos = 1 /\ Len(bytes) >= 6 /\ bytes[6] = "\n" THEN 6
                    ELSE 0
         IN IF end = 0 THEN
                LET line == SubSeq(bytes, pos, Len(bytes))
                IN IF pos = 1 /\ ~ChecksumStart(line) THEN Result(records, "legacy", 0)
                   ELSE Result(records, "torn", pos - 1)
            ELSE LET line == IF end = pos THEN <<>> ELSE SubSeq(bytes, pos, end - 1)
                 IN IF pos = 1 /\ ~ChecksumStart(line) THEN Result(records, "legacy", 0)
                    ELSE IF ChecksumOK(line, acceptTorn) THEN
                         Result(Append(records, PayloadOf(line)), "ok", end)
                    ELSE IF end = Len(bytes) THEN Result(records, "torn", pos - 1)
                    ELSE Result(records, "corrupt", pos - 1)

\* @type: (Seq(Str), {records: Seq(Str), status: Str, cut: Int}, Bool) => {records: Seq(Str), status: Str, cut: Int};
ReadNext(bytes, result, acceptTorn) ==
    IF result.status # "ok" \/ result.cut = Len(bytes) THEN result
    ELSE ReadLine(bytes, result.cut + 1, result.records, acceptTorn)

\* @type: (Seq(Str), Int, Seq(Str), Bool) => {records: Seq(Str), status: Str, cut: Int};
Lines(bytes, pos, records, acceptTorn) ==
    LET first == ReadLine(bytes, pos, records, acceptTorn)
        second == ReadNext(bytes, first, acceptTorn)
        third == ReadNext(bytes, second, acceptTorn)
        fourth == ReadNext(bytes, third, acceptTorn)
    IN IF MaxRecords = 1 /\ Fault # "corrupt" THEN second
       ELSE IF MaxRecords = 2 THEN third ELSE fourth

\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}, Bool) => {records: Seq(Str), status: Str, cut: Int};
ReadData(data, acceptTorn) ==
    IF data.kind \in {"absent", "none"} THEN EmptyRead
    ELSE LET known == Lines(data.value, 1, <<>>, acceptTorn)
         IN IF known.status # "ok" \/ ~data.tail \/ data.limit = 0 THEN known
            ELSE IF acceptTorn THEN Result(Append(known.records, "A"), "ok", Len(data.value))
            ELSE Result(known.records, "torn", known.cut)

\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => {records: Seq(Str), status: Str, cut: Int};
Read(node) == ReadData(node, Fault = "checksum-accepts-torn")
\* RecordLog.tla's frame-level torn file, with every range bounded by a constant.
\* @type: (Seq(Str), Int) => Bool;
TornAfter(v, k) ==
    /\ 11 * k < Len(v)
    /\ \A j \in 1..MaxRecords : j <= k =>
        \E p \in Payloads : SubSeq(v, 11 * (j - 1) + 1, 11 * j) = Frame(p)
    /\ \A i \in 1..MaxLen : (11 * k < i /\ i < Len(v)) => v[i] # "\n"
    /\ \A p \in Payloads : SubSeq(v, 11 * k + 1, Len(v)) # Frame(p)
    /\ ~(k = 0 /\ v[1] \notin Hex)
\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Bool;
RawTorn(node) == node.kind = "file" /\
    \/ node.tail /\ node.limit > 0
    \/ \E k \in 0..MaxRecords : 11 * k <= Len(node.value) /\ TornAfter(node.value, k)
Current == Read(vfsLive[LogPath])
DurableRecords == Read(vfsSynced[LogPath]).records

Init ==
    /\ Vfs!Init
    /\ history = <<>> /\ acknowledged = <<>> /\ opened = FALSE
    /\ phase = "ready" /\ observed = EmptyRead

Open ==
    /\ phase = "ready"
    /\ LET read == Current
       IN /\ IF vfsLive[LogPath] = Vfs!Absent THEN
           /\ Vfs!AppendFile(LogPath, <<>>)
                  /\ phase' = "create" /\ opened' = FALSE
                  /\ history' = <<>>
              ELSE IF read.status = "torn" THEN
                  /\ Vfs!Truncate(LogPath, read.cut)
                  /\ phase' = "cut" /\ opened' = FALSE
                  /\ history' = read.records
              ELSE
                  /\ UNCHANGED vfsVars
                  /\ phase' = "ready" /\ opened' = (read.status = "ok")
                  /\ history' = read.records
          /\ observed' = read
    /\ UNCHANGED acknowledged

SyncCreate ==
    /\ phase = "create"
    /\ Vfs!SyncFile(LogPath)
    /\ phase' = "ready" /\ opened' = TRUE /\ observed' = EmptyRead
    /\ UNCHANGED <<history, acknowledged>>

SyncCut ==
    /\ phase = "cut"
    /\ Vfs!SyncFile(LogPath)
    /\ phase' = "ready" /\ opened' = TRUE /\ observed' = Read(vfsLive'[LogPath])
    /\ UNCHANGED <<history, acknowledged>>

AppendRecord(payload) ==
    /\ phase = "ready" /\ opened /\ Current.status = "ok"
    /\ payload \in Payloads /\ Len(history) < MaxRecords
    /\ Vfs!AppendFile(LogPath, Frame(payload))
    /\ history' = Append(history, payload) /\ phase' = "append"
    /\ UNCHANGED <<acknowledged, opened, observed>>

SyncAppend ==
    /\ phase = "append"
    /\ IF Fault = "append-without-sync" THEN UNCHANGED vfsVars ELSE Vfs!SyncFile(LogPath)
    /\ phase' = "ready" /\ acknowledged' = history
    /\ UNCHANGED <<history, opened, observed>>

Records ==
    /\ phase = "ready" /\ opened
    /\ UNCHANGED vfsVars
    /\ observed' = Current
    /\ UNCHANGED <<history, acknowledged, opened, phase>>

Clear ==
    /\ phase = "ready" /\ opened
    /\ IF vfsLive[LogPath] = Vfs!Absent THEN Vfs!Write(LogPath, <<>>)
       ELSE Vfs!Truncate(LogPath, 0)
    /\ phase' = "clear"
    /\ UNCHANGED <<history, acknowledged, opened, observed>>

SyncClear ==
    /\ phase = "clear"
    /\ Vfs!SyncFile(LogPath)
    /\ phase' = "ready" /\ history' = <<>> /\ acknowledged' = <<>> /\ observed' = EmptyRead
    /\ UNCHANGED opened

\* Syncs existing bytes before recovery acts on a record from a call that may not have returned.
SyncExisting ==
    /\ phase = "ready" /\ opened
    /\ Vfs!SyncFile(LogPath)
    /\ UNCHANGED <<history, acknowledged, opened, phase, observed>>

\* The crash boundary for open's creation and cut, and clear, is their durable completion.
\* An interrupted append remains visible and is the boundary checked below.
Crash ==
    /\ phase \in {"ready", "append"}
    /\ Vfs!Crash
    /\ opened' = FALSE /\ phase' = "ready"
    /\ UNCHANGED <<history, acknowledged, observed>>

\* The checksum control supplies a concrete zero-filled final line to the reader.
SeedTornLine ==
    /\ Fault = "checksum-accepts-torn" /\ vfsLive[LogPath] = Vfs!Absent
    /\ Vfs!Write(LogPath, ZeroFrame)
    /\ opened' = TRUE
    /\ UNCHANGED <<history, acknowledged, phase, observed>>

SeedInput ==
    /\ Fault \in {"legacy", "corrupt"} /\ vfsLive[LogPath] = Vfs!Absent
    /\ Vfs!Write(LogPath, IF Fault = "legacy" THEN LegacyFrame ELSE ZeroFrame \o Frame("B"))
    /\ opened' = TRUE
    /\ UNCHANGED <<history, acknowledged, phase, observed>>

Next ==
    IF Fault = "checksum-accepts-torn" THEN SeedTornLine \/ Records
    ELSE IF Fault \in {"legacy", "corrupt"} THEN SeedInput \/ Records
    ELSE Open \/ SyncCreate \/ SyncCut \/ (\E payload \in Payloads : AppendRecord(payload)) \/ SyncAppend
         \/ Records \/ Clear \/ SyncClear \/ SyncExisting \/ Crash

ApalacheStep == Open

ApalacheNext ==
    IF Fault = "checksum-accepts-torn" THEN SeedTornLine \/ Records
    ELSE IF Fault \in {"legacy", "corrupt"} THEN SeedInput \/ Records
    ELSE Open \/ SyncCreate \/ SyncCut \/ (\E payload \in Payloads : AppendRecord(payload)) \/ SyncAppend
         \/ Records \/ Clear \/ SyncClear \/ SyncExisting

Spec == Init /\ [][Next]_vars

\* Audience: internal.
TypeOK ==
    /\ Vfs!TypeOK
    /\ Len(history) <= MaxRecords /\ \A i \in {n \in 1..3 : n <= Len(history)} : history[i] \in Payloads
    /\ Len(acknowledged) <= MaxRecords /\ \A i \in {n \in 1..3 : n <= Len(acknowledged)} : acknowledged[i] \in Payloads
    /\ opened \in BOOLEAN /\ phase \in {"ready", "create", "append", "cut", "clear"}
    /\ Len(observed.records) <= MaxRecords /\ \A i \in {n \in 1..3 : n <= Len(observed.records)} : observed.records[i] \in Payloads
    /\ observed.status \in {"ok", "torn", "corrupt", "legacy"}
    /\ observed.cut \in Vfs!Lengths

\* Audience: internal. The bounded checker can inspect this without expanding the Vfs node domain.
BoundedInvariant == Vfs!BoundedInvariant
    /\ phase \in {"ready", "create", "append", "cut", "clear"}
    /\ opened \in BOOLEAN /\ observed.status \in {"ok", "torn", "corrupt", "legacy"}

\* Audience: internal. Every bounded complete frame history parses to itself.
FramingInvariant ==
    /\ ReadLine(Frame("A"), 1, <<>>, FALSE) = Result(<<"A">>, "ok", 11)
    /\ ReadLine(Frame("B"), 1, <<>>, FALSE) = Result(<<"B">>, "ok", 11)
    /\ ReadLine(ZeroFrame, 1, <<>>, FALSE) = Result(<<>>, "torn", 0)
    /\ ReadLine(LegacyFrame, 1, <<>>, FALSE) = Result(<<>>, "legacy", 0)

\* Audience: internal. Complete, partial, final-invalid and middle-invalid framing are distinct.
FramingLemma ==
    /\ opened \in BOOLEAN
    /\ \A p \in {"A", "B"} :
        /\ ChecksumOK(Line(p), FALSE)
        /\ Lines(Frame(p), 1, <<>>, FALSE) = Result(<<p>>, "ok", Len(Frame(p)))
        /\ \A n \in 1..10 : Lines(SubSeq(Frame(p), 1, n), 1, <<>>, FALSE) = Result(<<>>, "torn", 0)
    /\ ~ChecksumOK(ZeroLine, FALSE) /\ ChecksumOK(ZeroLine, TRUE)
    /\ Lines(ZeroFrame, 1, <<>>, FALSE) = Result(<<>>, "torn", 0)
    /\ Lines(Frame("A") \o ZeroFrame, 1, <<>>, FALSE) = Result(<<"A">>, "torn", Len(Frame("A")))
    /\ Lines(Frame("A") \o SubSeq(Frame("B"), 1, 5), 1, <<>>, FALSE) =
        Result(<<"A">>, "torn", Len(Frame("A")))
    /\ Lines(ZeroFrame \o Frame("B"), 1, <<>>, FALSE) = Result(<<>>, "corrupt", 0)
    /\ Lines(LegacyFrame, 1, <<>>, FALSE) = Result(<<>>, "legacy", 0)
    /\ ReadData(Vfs!File(Vfs!Known(ZeroFrame)), Fault = "checksum-accepts-torn").status = "torn"
    /\ ReadData(Vfs!File(Vfs!TornData(Frame("A"), 1)), FALSE) =
        Result(<<"A">>, "torn", Len(Frame("A")))

\* Audience: internal. Complete and final-invalid frames agree at the configured record depth.
ScaleFramingInvariant ==
    IF MaxRecords = 1 THEN
        /\ Lines(Frame("A"), 1, <<>>, FALSE) = Result(<<"A">>, "ok", 11)
        /\ Lines(ZeroFrame, 1, <<>>, FALSE) = Result(<<>>, "torn", 0)
    ELSE IF MaxRecords = 2 THEN
        /\ Lines(Frame("A") \o Frame("B"), 1, <<>>, FALSE) = Result(<<"A", "B">>, "ok", 22)
        /\ Lines(Frame("A") \o ZeroFrame, 1, <<>>, FALSE) = Result(<<"A">>, "torn", 11)
    ELSE
        /\ Lines(Frame("A") \o Frame("B") \o Frame("A"), 1, <<>>, FALSE) =
            Result(<<"A", "B", "A">>, "ok", 33)
        /\ Lines(Frame("A") \o Frame("B") \o ZeroFrame, 1, <<>>, FALSE) =
            Result(<<"A", "B">>, "torn", 22)

\* Audience: internal. The negative control must fail when open enters creation.
BoundedMutant == phase # "create"

\* The state and action consequents are exposed separately for induction.
\* Named temporal bodies stay explicit so TLC reports the client property on violations.
CrashPrefixStep ==
    LET after == Read(vfsLive'[LogPath])
    IN /\ Prefix(DurableRecords, after.records)
       /\ Prefix(acknowledged, after.records)
       /\ Prefix(after.records, history)
       /\ after.status \in {"ok", "torn"}
       /\ (RawTorn(vfsLive'[LogPath]) => after.status = "torn")

\* Audience: client. A crash leaves synced records and a prefix of later records; a final torn record is recognised.
\* Shows through: a crash preserves acknowledged appends and never presents a torn line as complete.
CrashPrefix == [][Crash => CrashPrefixStep]_vars

TornTailState == RawTorn(vfsLive[LogPath]) => Current.status = "torn"

\* Audience: client. A final failing checksum or incomplete line is torn, never a complete record.
\* Shows through: a torn final line is reported as torn and is cut only at its start on open.
TornTailRecognized == [] (RawTorn(vfsLive[LogPath]) => Current.status = "torn")

OpenCutStep ==
    (Open /\ observed'.status = "torn") =>
        vfsLive'[LogPath] = Vfs!File(Vfs!Known(
            IF observed'.cut = 0 THEN <<>> ELSE SubSeq(vfsLive[LogPath].value, 1, observed'.cut)))
SyncCutStep == SyncCut => vfsSynced'[LogPath] = Vfs!Known(vfsLive'[LogPath].value)

\* Audience: client. Opening cuts a torn tail and syncs the cut before it returns.
\* Shows through: a cut starts at the first byte of the torn line and its sync makes the prefix durable.
OpenCutsTorn == [][OpenCutStep /\ SyncCutStep]_vars

SyncCreateStep ==
    SyncCreate =>
        /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(<<>>))
        /\ vfsDurable'[LogPath] = vfsLive'[LogPath]
        /\ vfsSame'[LogPath]

\* Audience: client. Opening a missing log durably names the file it creates.
\* Shows through: a successful open leaves the empty file and its name synced.
OpenNamesFile ==
    [][SyncCreate =>
        /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(<<>>))
        /\ vfsDurable'[LogPath] = vfsLive'[LogPath]
        /\ vfsSame'[LogPath]
    ]_vars

SyncClearStep ==
    SyncClear =>
        /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(<<>>))
        /\ vfsSynced'[LogPath] = Vfs!Known(<<>>)
        /\ vfsDurable'[LogPath] = vfsLive'[LogPath]
        /\ acknowledged' = <<>>

\* Audience: client. Clear durably empties the log.
\* Shows through: clear's sync leaves an empty named file and no acknowledged records.
ClearDurable ==
    [][SyncClear =>
        /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(<<>>))
        /\ vfsSynced'[LogPath] = Vfs!Known(<<>>)
        /\ vfsDurable'[LogPath] = vfsLive'[LogPath]
        /\ acknowledged' = <<>>
    ]_vars

\* Audience: internal.
Witness_TornTail == ~(phase = "cut" /\ observed.status = "torn" /\ vfsPending[LogPath] = "write")

\* Audience: internal.
Witness_TornTailAfterSynced == ~(phase = "cut" /\ observed.status = "torn" /\ observed.records # <<>>
    /\ vfsLive[LogPath] = Vfs!File(Vfs!Known(Frames(observed.records))))

\* Audience: internal.
Witness_KnownTornTail == ~(phase = "cut" /\ observed.status = "torn"
    /\ vfsDurable[LogPath].kind = "file" /\ ~vfsDurable[LogPath].tail
    /\ Len(vfsDurable[LogPath].value) > observed.cut)

\* Audience: internal.
Witness_Legacy == ~(Fault = "legacy" /\ observed.status = "legacy")

\* Audience: internal.
Witness_Corrupt == ~(Fault = "corrupt" /\ observed.status = "corrupt")

\* Audience: internal.
Witness_KeptAppend == ~(~opened /\ vfsPending[LogPath] = "none" /\ history # <<>>
    /\ vfsLive[LogPath] = Vfs!File(Vfs!Known(Frames(history))) /\ acknowledged = <<>>)

\* Audience: internal.
Witness_LostAppend == ~(~opened /\ vfsPending[LogPath] = "none" /\ history # <<>>
    /\ vfsLive[LogPath] = Vfs!File(Vfs!Known(<<>>)))

\* Audience: internal.
Witness_Clear == ~(phase = "clear" /\ history # <<>>
    /\ vfsLive[LogPath] = Vfs!File(Vfs!Known(<<>>)))

=============================================================================
