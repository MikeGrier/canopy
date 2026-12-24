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
    \* @type: Set(Str);
    EncodedValues

LogPaths == {PathId}
LogPath == PathId
LogParents == [p \in LogPaths |-> 0]
DefaultPayloads == {"A", "B"}
Hex == {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
        "a", "b", "c", "d", "e", "f"}

ASSUME MaxRecords \in Nat /\ MaxRecords > 0
ASSUME PathId \in Nat \ {0}
ASSUME Fault \in {"none", "append-without-sync", "checksum-accepts-torn", "legacy", "corrupt"}
ASSUME Payloads # {}

Checksum(payload) ==
    IF payload = "A" THEN <<"e", "1", "6", "d", "c", "d", "e", "e">>
    ELSE IF payload = "B" THEN <<"f", "2", "3", "d", "3", "e", "1", "a">>
    ELSE IF payload = "C" THEN <<"0", "0", "5", "6", "b", "d", "1", "9">>
    ELSE <<"c", "0", "0", "0", "0", "0", "0", "0">>
Line(payload) == Checksum(payload) \o <<" ", payload>>
Frame(payload) == Line(payload) \o <<"\n">>
ZeroLine == <<"0", "0", "0", "0", "0", "0", "0", "0", " ", "A">>
ZeroFrame == ZeroLine \o <<"\n">>
LegacyFrame == <<"{", "o", "l", "d", "}", "\n">>

RECURSIVE Framed(_, _)
Framed(n, bytes) ==
    IF n = 0 THEN {bytes}
    ELSE {bytes} \cup UNION {Framed(n - 1, bytes \o Frame(payload)) : payload \in Payloads}
Prefixes(bytes) == {IF n = 0 THEN <<>> ELSE SubSeq(bytes, 1, n) : n \in 0..Len(bytes)}
DefaultValueSequences == IF EncodedValues # {} THEN {} ELSE
    UNION {Prefixes(bytes) : bytes \in Framed(MaxRecords, <<>>)}

Digit(c) ==
    CASE c = "0" -> 0 [] c = "1" -> 1 [] c = "2" -> 2 [] c = "3" -> 3 [] c = "4" -> 4
      [] c = "5" -> 5 [] c = "6" -> 6 [] c = "7" -> 7 [] c = "8" -> 8 [] c = "9" -> 9
RECURSIVE Number(_)
Number(value) == IF Len(value) = 0 THEN 0 ELSE IF Len(value) = 1 THEN Digit(value)
    ELSE Number(SubSeq(value, 1, Len(value) - 1)) * 10 + Digit(SubSeq(value, Len(value), Len(value)))
DigitString(n) ==
    CASE n = 0 -> "0" [] n = 1 -> "1" [] n = 2 -> "2" [] n = 3 -> "3" [] n = 4 -> "4"
      [] n = 5 -> "5" [] n = 6 -> "6" [] n = 7 -> "7" [] n = 8 -> "8" [] n = 9 -> "9"
RECURSIVE NumberString(_)
NumberString(n) == IF n < 10 THEN DigitString(n)
    ELSE NumberString(n \div 10) \o DigitString(n % 10)
Token(index) == "P" \o NumberString(index)

RECURSIVE DecodeAt(_, _, _, _)
DecodeAt(value, pos, current, records) ==
    IF pos > Len(value) THEN IF current = 0 THEN records ELSE Append(records, Token(current))
    ELSE LET c == SubSeq(value, pos, pos)
         IN IF c = "~" THEN
                IF current = 0 THEN DecodeAt(value, pos + 1, 0, records)
                ELSE DecodeAt(value, pos + 1, 0, Append(records, Token(current)))
            ELSE DecodeAt(value, pos + 1, current * 10 + Digit(c), records)
Decode(value) == DecodeAt(value, 1, 0, <<>>)

RECURSIVE Frames(_)
Frames(records) ==
    IF Len(records) = 0 THEN <<>>
    ELSE Frame(Head(records)) \o Frames(Tail(records))

LogValues == {<<>>, <<"0">>} \cup
    (IF Fault = "checksum-accepts-torn" THEN {ZeroFrame}
     ELSE IF Fault = "legacy" THEN {LegacyFrame}
     ELSE IF Fault = "corrupt" THEN {ZeroFrame \o Frame("B")}
     ELSE {}) \cup
    ValueSequences \cup
    (IF ValueSequences = {} /\ EncodedValues = {} THEN DefaultValueSequences ELSE {}) \cup
    UNION {Prefixes(Frames(Decode(value))) : value \in EncodedValues}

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
    Moves <- {}, Staging <- {}, NoStaleData <- TRUE, Control <- "none",
    live <- vfsLive, durable <- vfsDurable, synced <- vfsSynced,
    pending <- vfsPending, same <- vfsSame, staging <- vfsStaging

vfsVars == <<vfsLive, vfsDurable, vfsSynced, vfsPending, vfsSame, vfsStaging>>
vars == <<vfsVars, history, acknowledged, opened, phase, observed>>

Result(records, status, cut) == [records |-> records, status |-> status, cut |-> cut]
EmptyRead == Result(<<>>, "ok", 0)
Prefix(prefix, value) == Vfs!Prefix(prefix, value)

ChecksumOK(line, acceptTorn) ==
    (\E payload \in Payloads : line = Line(payload))
    \/ (acceptTorn /\ line = ZeroLine)

ChecksumStart(line) == line # <<>> /\ line[1] \in Hex
PayloadOf(line) == line[10]

RECURSIVE Lines(_, _, _, _)
Lines(bytes, pos, records, acceptTorn) ==
    IF pos > Len(bytes) THEN Result(records, "ok", pos - 1)
    ELSE LET ends == {i \in pos..Len(bytes) : bytes[i] = "\n"}
         IN IF ends = {} THEN
                LET line == SubSeq(bytes, pos, Len(bytes))
                IN IF pos = 1 /\ ~ChecksumStart(line) THEN Result(records, "legacy", 0)
                   ELSE Result(records, "torn", pos - 1)
            ELSE LET end == CHOOSE i \in ends : \A j \in ends : i <= j
                     line == SubSeq(bytes, pos, end - 1)
                 IN IF pos = 1 /\ ~ChecksumStart(line) THEN Result(records, "legacy", 0)
                    ELSE IF ChecksumOK(line, acceptTorn) THEN
                         Lines(bytes, end + 1, Append(records, PayloadOf(line)), acceptTorn)
                    ELSE IF end = Len(bytes) THEN Result(records, "torn", pos - 1)
                    ELSE Result(records, "corrupt", pos - 1)

ReadData(data, acceptTorn) ==
    IF data.kind \in {"absent", "none"} THEN EmptyRead
    ELSE LET known == Lines(data.value, 1, <<>>, acceptTorn)
         IN IF known.status # "ok" \/ ~data.tail \/ data.limit = 0 THEN known
            ELSE IF acceptTorn THEN Result(Append(known.records, "A"), "ok", Len(data.value))
            ELSE Result(known.records, "torn", known.cut)

Read(node) == ReadData(node, Fault = "checksum-accepts-torn")
RawTorn(node) == node.kind = "file" /\
    (IF node.tail /\ node.limit > 0 THEN TRUE ELSE ReadData(node, FALSE).status = "torn")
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

\* Audience: client. A crash leaves synced records and a prefix of later records; a final torn record is recognised.
\* Shows through: a crash preserves acknowledged appends and never presents a torn line as complete.
CrashPrefix ==
    [][Crash =>
        LET after == Read(vfsLive'[LogPath])
        IN /\ Prefix(DurableRecords, after.records)
           /\ Prefix(acknowledged, after.records)
           /\ Prefix(after.records, history)
           /\ after.status \in {"ok", "torn"}
           /\ (RawTorn(vfsLive'[LogPath]) => after.status = "torn")
    ]_vars

\* Audience: client. A final failing checksum or incomplete line is torn, never a complete record.
\* Shows through: a torn final line is reported as torn and is cut only at its start on open.
TornTailRecognized ==
    [] (RawTorn(vfsLive[LogPath]) => Current.status = "torn")

\* Audience: client. Opening cuts a torn tail and syncs the cut before it returns.
\* Shows through: a cut starts at the first byte of the torn line and its sync makes the prefix durable.
OpenCutsTorn ==
    [][ /\ (Open /\ observed'.status = "torn") =>
            vfsLive'[LogPath] = Vfs!File(Vfs!Known(
                IF observed'.cut = 0 THEN <<>> ELSE SubSeq(vfsLive[LogPath].value, 1, observed'.cut)))
        /\ SyncCut => vfsSynced'[LogPath] = Vfs!Known(vfsLive'[LogPath].value)
    ]_vars

\* Audience: client. Opening a missing log durably names the file it creates.
\* Shows through: a successful open leaves the empty file and its name synced.
OpenNamesFile ==
    [][SyncCreate =>
        /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(<<>>))
        /\ vfsDurable'[LogPath] = vfsLive'[LogPath]
        /\ vfsSame'[LogPath]
    ]_vars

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
