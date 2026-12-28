\* Copyright (c) Michael Grier.
--------------------------- MODULE RecordLog -----------------------------
(***************************************************************************)
(* The log is a layer over Vfs. A call's append and sync are distinct      *)
(* steps so a crash can interrupt them; opening a torn tail and clearing   *)
(* are durable operations. Byte tokens are one character each, including   *)
(* the eight CRC-32C digits. The abstract Vfs tail is also a possible torn *)
(* line; it is never promoted to a complete record.                        *)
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
    \* Concrete frame byte sequences; the trace adapter decodes index histories.
    \* @type: Set(Seq(Str));
    EncodedValues,
    \* @type: (Int) => Str;
    Token(_)

LogPaths == {PathId}
LogPath == PathId
LogParents == [p \in LogPaths |-> 0]
\* @type: Set({from: Int, to: Int, pairs: Set({old: Int, new: Int})});
LogMoves == {move \in {[from |-> PathId, to |-> PathId,
    pairs |-> {[old |-> PathId, new |-> PathId]}]} : FALSE}
\* @type: Set(Int);
LogStaging == {p \in LogPaths : FALSE}
DefaultPayloads == {"A", "B"}
Hex == {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
        "a", "b", "c", "d", "e", "f"}

ASSUME MaxRecordsPositive == MaxRecords \in Nat /\ MaxRecords > 0
ASSUME PathIdPositive == PathId \in Nat \ {0}
ASSUME Fault \in {"none", "append-without-sync", "checksum-accepts-torn", "legacy", "corrupt"}
ASSUME Payloads # {}
\* A payload is one string token and never the line terminator, so frames parse back to it.
ASSUME PayloadsAreTokens == Payloads \subseteq STRING /\ "\n" \notin Payloads
\* True of the language; stated because the proof backends cannot read these literals.
ASSUME UnreadableLiteralsAreStrings == {"\n", "{", "}"} \subseteq STRING
\* The log holds at most MaxRecords frames of eleven tokens, so no configured value is longer.
ASSUME ConfiguredValuesFitTheLog ==
    \A v \in ValueSequences \cup EncodedValues : v \in Seq(STRING) /\ Len(v) <= 11 * MaxRecords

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

\* Recursive functions keep the parser importable by TLAPS.
\* @type: (Seq(Str)) => Seq(Str);
Frames(records) ==
    LET frames[k \in 0..Len(records)] ==
        IF k = 0 THEN <<>> ELSE frames[k - 1] \o Frame(records[k])
    IN frames[Len(records)]

\* @type: (Int, Seq(Str)) => Set(Seq(Str));
Framed(n, bytes) ==
    IF n <= 0 THEN {bytes}
    ELSE LET framed[k \in 0..n] ==
                IF k = 0 THEN {bytes}
                ELSE framed[k - 1] \cup UNION {{v \o Frame(p) : v \in framed[k - 1]} : p \in Payloads}
         IN framed[n]
\* @type: (Seq(Str)) => Set(Seq(Str));
Prefixes(bytes) == {IF n = 0 THEN <<>> ELSE SubSeq(bytes, 1, n) : n \in 0..Len(bytes)}
\* @type: Set(Seq(Str));
DefaultValueSequences == IF EncodedValues # {} THEN {} ELSE
    UNION {Prefixes(bytes) : bytes \in Framed(MaxRecords, <<>>)}

\* @type: (Str) => Int;
Digit(c) ==
    CASE c = "0" -> 0 [] c = "1" -> 1 [] c = "2" -> 2 [] c = "3" -> 3 [] c = "4" -> 4
      [] c = "5" -> 5 [] c = "6" -> 6 [] c = "7" -> 7 [] c = "8" -> 8 [] c = "9" -> 9
\* @type: (Int) => Str;
UnusedToken(index) == CHOOSE token \in {s \in {"P"} : FALSE} : TRUE

\* @type: Set(Seq(Str));
LogValues == {<<>>, <<"0">>} \cup
    (IF Fault = "checksum-accepts-torn" THEN {ZeroFrame}
     ELSE IF Fault = "legacy" THEN {LegacyFrame}
     ELSE IF Fault = "corrupt" THEN {ZeroFrame \o Frame("B")}
     ELSE {}) \cup
    ValueSequences \cup
    (IF ValueSequences = {} /\ EncodedValues = {} THEN DefaultValueSequences ELSE {}) \cup
    UNION {Prefixes(value) : value \in EncodedValues}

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

Vfs == INSTANCE VfsDurability WITH
    Paths <- LogPaths, Values <- LogValues, ParentTable <- LogParents,
    Moves <- LogMoves, Staging <- LogStaging, NoStaleData <- TRUE, Control <- "none",
    live <- vfsLive, durable <- vfsDurable, synced <- vfsSynced,
    pending <- vfsPending, same <- vfsSame, staging <- vfsStaging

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
Lines(bytes, pos, records, acceptTorn) ==
    IF pos > Len(bytes) THEN Result(records, "ok", pos - 1)
    ELSE LET
                \* @type: () => (Int -> {records: Seq(Str), status: Str, cut: Int});
                parse[k \in pos..Len(bytes) + 1] ==
                IF k > Len(bytes) THEN Result(<<>>, "ok", Len(bytes))
                ELSE LET ends == {i \in k..Len(bytes) : bytes[i] = "\n"}
                     IN IF ends = {} THEN
                            LET line == SubSeq(bytes, k, Len(bytes))
                            IN IF k = 1 /\ ~ChecksumStart(line) THEN Result(<<>>, "legacy", 0)
                               ELSE Result(<<>>, "torn", k - 1)
                        ELSE LET end == CHOOSE i \in ends : \A j \in ends : i <= j
                                 line == SubSeq(bytes, k, end - 1)
                             IN IF k = 1 /\ ~ChecksumStart(line) THEN Result(<<>>, "legacy", 0)
                                ELSE IF ChecksumOK(line, acceptTorn) THEN
                                    Result(<<PayloadOf(line)>> \o parse[end + 1].records,
                                           parse[end + 1].status, parse[end + 1].cut)
                                ELSE IF end = Len(bytes) THEN Result(<<>>, "torn", k - 1)
                                ELSE Result(<<>>, "corrupt", k - 1)
         IN Result(records \o parse[pos].records, parse[pos].status, parse[pos].cut)

\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}, Bool) => {records: Seq(Str), status: Str, cut: Int};
ReadData(data, acceptTorn) ==
    IF data.kind \in {"absent", "none"} THEN EmptyRead
    ELSE LET known == Lines(data.value, 1, <<>>, acceptTorn)
         IN IF known.status # "ok" \/ ~data.tail \/ data.limit = 0 THEN known
            ELSE IF acceptTorn THEN Result(Append(known.records, "A"), "ok", Len(data.value))
            ELSE Result(known.records, "torn", known.cut)

\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => {records: Seq(Str), status: Str, cut: Int};
Read(node) == ReadData(node, Fault = "checksum-accepts-torn")
\* A torn file is stated on its frames, never through the reader it is used to check: after k
\* valid frames comes one final line that is not a frame, unless it is a first line without a
\* checksum, which is a legacy file.
\* @type: (Seq(Str), Int) => Bool;
TornAfter(v, k) ==
    /\ 11 * k < Len(v)
    /\ \A j \in 1..k : \E p \in Payloads : SubSeq(v, 11 * (j - 1) + 1, 11 * j) = Frame(p)
    /\ \A i \in (11 * k + 1)..(Len(v) - 1) : v[i] # "\n"
    /\ \A p \in Payloads : SubSeq(v, 11 * k + 1, Len(v)) # Frame(p)
    /\ ~(k = 0 /\ v[1] \notin Hex)
\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Bool;
RawTorn(node) == node.kind = "file" /\
    \/ node.tail /\ node.limit > 0
    \/ \E k \in 0..(Len(node.value) \div 11) : TornAfter(node.value, k)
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

Spec == Init /\ [][Next]_vars

\* Audience: internal.
TypeOK ==
    /\ Vfs!TypeOK
    /\ Len(history) <= MaxRecords /\ \A i \in 1..Len(history) : history[i] \in Payloads
    /\ Len(acknowledged) <= MaxRecords /\ \A i \in 1..Len(acknowledged) : acknowledged[i] \in Payloads
    /\ opened \in BOOLEAN /\ phase \in {"ready", "create", "append", "cut", "clear"}
    /\ Len(observed.records) <= MaxRecords /\ \A i \in 1..Len(observed.records) : observed.records[i] \in Payloads
    /\ observed.status \in {"ok", "torn", "corrupt", "legacy"}
    /\ observed.cut \in 0..Vfs!MaxLen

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
