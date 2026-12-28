\* Copyright (c) Michael Grier.
---------------------- MODULE RecordLogShapeTheorems -----------------------
(***************************************************************************)
(* RecordShape holds always: every record action keeps the log file's live,*)
(* synced and durable state in the shape its phase fixes, and every file   *)
(* holds a prefix of the attempted history's frames. Torn tails are then   *)
(* recognised because the parser's closed form applies to every file.     *)
(***************************************************************************)
EXTENDS RecordLogVfsTheorems, RecordLogCrashProof

THEOREM PrefixesForm ==
    ASSUME NEW S, NEW h \in Seq(S), NEW v
    PROVE v \in Prefixes(Frames(h)) <=> \E n \in 0..11 * Len(h) : v = FramePrefix(h, n)
<1>1. Len(h) \in Nat /\ Len(Frames(h)) = 11 * Len(h)
  BY FramesPrefixes, LenProperties
<1>2. \A n \in 0..11 * Len(h) : (IF n = 0 THEN <<>> ELSE SubSeq(Frames(h), 1, n)) = FramePrefix(h, n)
  BY FramesPrefixes
<1> QED
  BY <1>1, <1>2 DEF Prefixes

\* Histories that agree on their first k records agree on their first 11 * k frame bytes.
THEOREM FramePrefixAgree ==
    ASSUME NEW S, NEW h \in Seq(S), NEW g \in Seq(S), NEW k \in 0..Len(h), k <= Len(g),
           \A j \in 1..k : h[j] = g[j], NEW n \in 0..11 * k
    PROVE FramePrefix(h, n) = FramePrefix(g, n)
<1>1. Len(h) \in Nat /\ Len(g) \in Nat
  BY LenProperties
<1>2. \A i \in 1..n : FrameByte(h, i) = FrameByte(g, i)
  <2> SUFFICES ASSUME NEW i \in 1..n PROVE FrameByte(h, i) = FrameByte(g, i)
    OBVIOUS
  <2>1. ((i - 1) \div 11) + 1 \in 1..k
    BY <1>1
  <2> QED
    BY <2>1 DEF FrameByte
<1> QED
  BY <1>2 DEF FramePrefix

THEOREM FramesOfPrefix ==
    ASSUME NEW S, NEW h \in Seq(S), NEW m \in 0..Len(h)
    PROVE /\ SubSeq(h, 1, m) \in Seq(S) /\ Len(SubSeq(h, 1, m)) = m
          /\ Frames(SubSeq(h, 1, m)) = FramePrefix(h, 11 * m)
          /\ \A n \in 0..11 * m : FramePrefix(SubSeq(h, 1, m), n) = FramePrefix(h, n)
<1>1. Len(h) \in Nat
  BY LenProperties
<1>2. SubSeq(h, 1, m) \in Seq(S) /\ Len(SubSeq(h, 1, m)) = m /\ \A j \in 1..m : SubSeq(h, 1, m)[j] = h[j]
  <2>1. \A i \in 1..m : h[i] \in S
    BY <1>1, ElementOfSeq
  <2> QED
    BY <1>1, <2>1, SubSeqProperties
<1>3. \A n \in 0..11 * m : FramePrefix(SubSeq(h, 1, m), n) = FramePrefix(h, n)
  BY <1>1, <1>2, FramePrefixAgree
<1>4. Frames(SubSeq(h, 1, m)) = FramePrefix(SubSeq(h, 1, m), 11 * m)
  BY <1>2, FramesPrefixes
<1> QED
  BY <1>1, <1>2, <1>3, <1>4

THEOREM FramesOfAppend ==
    ASSUME NEW S, NEW h \in Seq(S), NEW p \in S
    PROVE /\ Append(h, p) \in Seq(S) /\ Len(Append(h, p)) = Len(h) + 1
          /\ Frames(Append(h, p)) = Frames(h) \o Frame(p)
          /\ \A n \in 0..11 * Len(h) : FramePrefix(Append(h, p), n) = FramePrefix(h, n)
          /\ Frames(h) \in Prefixes(Frames(Append(h, p)))
<1> DEFINE g == Append(h, p)
<1>1. Len(h) \in Nat /\ g \in Seq(S) /\ Len(g) = Len(h) + 1 /\ \A j \in 1..Len(h) : g[j] = h[j] /\ g[Len(h) + 1] = p
  BY AppendProperties, LenProperties
<1>2. \A n \in 0..11 * Len(h) : FramePrefix(g, n) = FramePrefix(h, n)
  BY <1>1, FramePrefixAgree
<1>3. Frames(g) = FramesTo(g, Len(h) + 1) /\ Frames(h) = FramesTo(h, Len(h))
  BY <1>1, FramesForm
<1>4. FramesTo(g, Len(h) + 1) = FramesTo(g, Len(h)) \o Frame(g[Len(h) + 1])
  BY <1>1, FramesStep
<1>5. FramesTo(g, Len(h)) = FramesTo(h, Len(h))
  BY <1>2 DEF FramesTo, FramePrefix
<1>6. Frames(h) = FramePrefix(g, 11 * Len(h))
  BY <1>2, <1>3, <1>5 DEF FramesTo, FramePrefix
<1>7. Frames(h) \in Prefixes(Frames(g))
  BY <1>1, <1>6, PrefixesForm
<1> QED
  BY <1>1, <1>2, <1>3, <1>4, <1>5, <1>7

THEOREM PrefixesEnds ==
    ASSUME NEW S, NEW h \in Seq(S)
    PROVE <<>> \in Prefixes(Frames(h)) /\ Frames(h) \in Prefixes(Frames(h))
<1>1. Len(h) \in Nat /\ Frames(h) = FramePrefix(h, 11 * Len(h)) /\ FramePrefix(h, 0) = <<>>
  BY FramesPrefixes, LenProperties DEF FramePrefix
<1> QED
  BY <1>1, PrefixesForm

THEOREM ReadFramePrefix ==
    ASSUME NEW h \in Seq(Payloads), NEW data, data.kind \notin {"absent", "none"},
           data.value \in Prefixes(Frames(h)), data.tail \in BOOLEAN
    PROVE /\ ReadData(data, FALSE).records = SubSeq(h, 1, Len(data.value) \div 11)
          /\ ReadData(data, FALSE).status \in {"ok", "torn"}
          /\ (ReadData(data, FALSE).status = "ok" <=>
                Len(data.value) % 11 = 0 /\ ~(data.tail /\ data.limit # 0))
          /\ ReadData(data, FALSE).cut =
                IF Len(data.value) % 11 = 0 THEN Len(data.value) ELSE 11 * (Len(data.value) \div 11)
<1>1. PICK n \in 0..11 * Len(h) : data.value = FramePrefix(h, n)
  BY PrefixesForm
<1>2. Len(FramePrefix(h, n)) = n
  BY FramePrefixShape
<1>3. NL \notin Payloads
  BY PayloadsAreTokens, Zenon DEF NL
<1>4. ReadData(data, FALSE) = ReadPrefix(h, n, data)
  BY <1>1, <1>3, ReadDataPrefix
<1> QED
  BY <1>1, <1>2, <1>4 DEF ReadPrefix, Result

THEOREM EntryFacts ==
    /\ Vfs!Absent = Vfs!Entry("absent", <<>>, FALSE, 0) /\ Vfs!NoData = Vfs!Entry("none", <<>>, FALSE, 0)
    /\ \A x : Vfs!File(x) = Vfs!Entry("file", x.value, x.tail, x.limit)
    /\ \A x : Vfs!Data(Vfs!File(x)) = Vfs!Entry("data", x.value, x.tail, x.limit)
    /\ \A v : Vfs!Known(v) = Vfs!Entry("data", v, FALSE, 0)
    /\ \A v, n : Vfs!TornData(v, n) = Vfs!Entry("data", v, TRUE, n)
    /\ \A kd, v, tl, lm : /\ Vfs!Entry(kd, v, tl, lm).kind = kd /\ Vfs!Entry(kd, v, tl, lm).value = v
                          /\ Vfs!Entry(kd, v, tl, lm).tail = tl /\ Vfs!Entry(kd, v, tl, lm).limit = lm
  BY DEF Vfs!Absent, Vfs!NoData, Vfs!File, Vfs!Data, Vfs!Known, Vfs!TornData, Vfs!Entry

THEOREM LogPathFacts == LogPaths = {LogPath} /\ LogPath \in LogPaths /\ Vfs!Parent(LogPath) = 0
  BY DEF LogPaths, LogPath, Vfs!Parent, LogParents

THEOREM SubSeqAgree ==
    ASSUME NEW S, NEW h \in Seq(S), NEW g \in Seq(S), NEW a \in 0..Len(h), a <= Len(g),
           \A j \in 1..a : h[j] = g[j]
    PROVE SubSeq(h, 1, a) = SubSeq(g, 1, a)
<1>1. Len(h) \in Nat /\ Len(g) \in Nat
  BY LenProperties
<1>2. \A i \in 1..a : h[i] \in S /\ g[i] \in S
  BY <1>1, ElementOfSeq
<1>3. /\ SubSeq(h, 1, a) \in Seq(S) /\ Len(SubSeq(h, 1, a)) = a /\ \A i \in 1..a : SubSeq(h, 1, a)[i] = h[i]
      /\ SubSeq(g, 1, a) \in Seq(S) /\ Len(SubSeq(g, 1, a)) = a /\ \A i \in 1..a : SubSeq(g, 1, a)[i] = g[i]
  BY <1>1, <1>2, SubSeqProperties
<1>4. DOMAIN SubSeq(h, 1, a) = 1..a /\ DOMAIN SubSeq(g, 1, a) = 1..a
  BY <1>3, LenProperties
<1> QED
  BY <1>3, <1>4

THEOREM SubSeqWhole ==
    ASSUME NEW S, NEW h \in Seq(S)
    PROVE SubSeq(h, 1, Len(h)) = h
<1>1. Len(h) \in Nat /\ DOMAIN h = 1..Len(h) /\ \A i \in 1..Len(h) : h[i] \in S
  BY LenProperties, ElementOfSeq
<1>2. SubSeq(h, 1, Len(h)) \in Seq(S) /\ Len(SubSeq(h, 1, Len(h))) = Len(h) /\
      \A i \in 1..Len(h) : SubSeq(h, 1, Len(h))[i] = h[i]
  BY <1>1, SubSeqProperties
<1>3. DOMAIN SubSeq(h, 1, Len(h)) = 1..Len(h)
  BY <1>2, LenProperties
<1> QED
  BY <1>1, <1>2, <1>3, LenProperties

LogDomains ==
    /\ DOMAIN vfsLive = LogPaths /\ DOMAIN vfsDurable = LogPaths /\ DOMAIN vfsSynced = LogPaths
    /\ DOMAIN vfsPending = LogPaths /\ DOMAIN vfsSame = LogPaths /\ DOMAIN vfsStaging = LogPaths

THEOREM DomainsFromVfs == RecordVfsInvariant => LogDomains
<1> SUFFICES ASSUME RecordVfsInvariant PROVE LogDomains
  OBVIOUS
<1>1. VA!TypedState
  BY VAAssumptions, VA!TypeInvariantUnfold DEF RecordVfsInvariant
<1> QED
  BY <1>1 DEF VA!TypedState, VA!StateDomains, LogDomains

\* A root-level file sync of the log file, as the record actions use it.
THEOREM SyncLog ==
    ASSUME LogDomains, Vfs!SyncFile(LogPath)
    PROVE /\ vfsLive' = vfsLive /\ LogLive.kind = "file"
          /\ vfsSynced'[LogPath] = Vfs!Data(LogLive) /\ vfsDurable'[LogPath] = LogLive
          /\ vfsSame'[LogPath] = TRUE
          /\ vfsPending'[LogPath] =
                IF ~vfsSame[LogPath] /\ LogPending = "rename-write" THEN "rename"
                ELSE IF ~vfsSame[LogPath] /\ LogPending \in {"rename", "publish"} THEN LogPending ELSE "none"
<1>1. LogPath \in LogPaths /\ Vfs!Parent(LogPath) = 0
  BY LogPathFacts
<1> QED
  BY <1>1 DEF Vfs!SyncFile, LogLive, LogPending, LogDomains

THEOREM DataOfKnownFile ==
    ASSUME NEW v
    PROVE /\ Vfs!Data(Vfs!File(Vfs!Known(v))) = Vfs!Known(v)
          /\ Vfs!File(Vfs!Known(v)).kind = "file" /\ Vfs!Known(v).tail = FALSE /\ Vfs!Known(v).value = v
          /\ Vfs!Known(v) = Vfs!Entry("data", v, FALSE, 0) /\ Vfs!Known(v).limit = 0
  BY EntryFacts

\* Facts every action proof reads from the shape.
ShapeHistory ==
    /\ history \in Seq(Payloads) /\ Len(history) <= MaxRecords
    /\ acknowledged \in Seq(Payloads) /\ acknowledged = SubSeq(history, 1, Len(acknowledged))
    /\ Len(acknowledged) <= Len(history) /\ Len(acknowledged) <= SyncedRecords

ReadyAbsent ==
    /\ LogLive = Vfs!Absent /\ LogDurable = Vfs!Absent /\ LogSynced = Vfs!NoData
    /\ LogPending = "none" /\ ~opened

ReadyFile ==
    /\ LogSynced = Vfs!Entry("data", LogSynced.value, LogSynced.tail, LogSynced.limit)
    /\ LogSynced.value \in Prefixes(Frames(history))
    /\ LogSynced.tail \in BOOLEAN /\ LogSynced.limit \in Nat
    /\ (LogSynced.tail <=> LogSynced.limit # 0)
    /\ LogLive = Vfs!File(LogSynced) /\ LogDurable = LogLive /\ vfsSame[LogPath]
    /\ LogPending = "none"
    /\ (opened => LogSynced = Vfs!Known(Frames(history)))

AppendShape ==
    /\ opened /\ LogPending = "append" /\ history # <<>>
    /\ LogLive = Vfs!File(Vfs!Known(Frames(history)))
    /\ LogSynced = Vfs!Known(LogSynced.value) /\ LogSynced.value \in Prefixes(Frames(history))
    /\ LogDurable = Vfs!File(LogSynced) /\ vfsSame[LogPath]

CreateShape ==
    /\ history = <<>> /\ ~opened /\ LogLive = Vfs!File(Vfs!Known(<<>>))
    /\ LogDurable = Vfs!Absent /\ LogSynced = Vfs!NoData /\ LogPending = "append"

CutShape == ~opened /\ LogLive = Vfs!File(Vfs!Known(Frames(history))) /\ LogPending = "write"
ClearShape == opened /\ LogLive = Vfs!File(Vfs!Known(<<>>)) /\ LogPending = "write"

THEOREM ShapeUnfold ==
    RecordShape <=>
        /\ ShapeHistory
        /\ phase = "ready" => ReadyAbsent \/ ReadyFile
        /\ phase = "append" => AppendShape
        /\ phase = "create" => CreateShape
        /\ phase = "cut" => CutShape
        /\ phase = "clear" => ClearShape
  BY DEF RecordShape, ShapeHistory, ReadyAbsent, ReadyFile, AppendShape, CreateShape, CutShape, ClearShape

THEOREM PhaseValues ==
    ASSUME Fault = "none", Next
    PROVE \/ Open \/ SyncCreate \/ SyncCut \/ (\E payload \in Payloads : AppendRecord(payload)) \/ SyncAppend
          \/ Records \/ Clear \/ SyncClear \/ SyncExisting \/ Crash
  BY DEF Next

THEOREM RecordsShape ==
    ASSUME RecordShape, Records
    PROVE RecordShape'
  BY DEF Records, RecordShape, LogLive, LogDurable, LogSynced, LogPending, SyncedRecords, vfsVars

\* The log state after a root sync makes the live file synced and durable.
THEOREM SyncedReady ==
    ASSUME NEW v, LogDomains, Vfs!SyncFile(LogPath), LogLive = Vfs!File(Vfs!Known(v)),
           LogPending \in {"none", "append", "write"}
    PROVE /\ LogSynced' = Vfs!Known(v) /\ LogLive' = Vfs!File(Vfs!Known(v)) /\ LogDurable' = LogLive'
          /\ vfsSame'[LogPath] /\ LogPending' = "none"
          /\ LogSynced' = Vfs!Entry("data", v, FALSE, 0)
<1>1. vfsLive' = vfsLive /\ vfsSynced'[LogPath] = Vfs!Data(LogLive) /\ vfsDurable'[LogPath] = LogLive /\
      vfsSame'[LogPath] = TRUE /\ vfsPending'[LogPath] = "none"
  BY SyncLog
<1> QED
  BY <1>1, DataOfKnownFile DEF LogLive, LogSynced, LogDurable, LogPending

THEOREM FramesLen ==
    ASSUME NEW S, NEW h \in Seq(S)
    PROVE Len(Frames(h)) = 11 * Len(h) /\ (11 * Len(h)) \div 11 = Len(h) /\ Len(h) \in Nat
  BY FramesPrefixes, LenProperties

THEOREM FramesEmpty == Frames(<<>>) = <<>> /\ <<>> \in Seq(Payloads) /\ Len(<<>>) = 0
<1>1. <<>> \in Seq(Payloads) /\ Len(<<>>) = 0
  BY EmptySeq
<1>2. Frames(<<>>) = FramePrefix(<<>>, 0)
  BY <1>1, FramesPrefixes
<1> QED
  BY <1>1, <1>2 DEF FramePrefix

THEOREM AssembleReady ==
    ASSUME ShapeHistory', phase' = "ready", ReadyAbsent' \/ ReadyFile'
    PROVE RecordShape'
  BY DEF RecordShape, ShapeHistory, ReadyAbsent, ReadyFile, LogLive, LogDurable, LogSynced, LogPending

THEOREM AssembleAppend ==
    ASSUME ShapeHistory', phase' = "append", AppendShape'
    PROVE RecordShape'
  BY DEF RecordShape, ShapeHistory, AppendShape, LogLive, LogDurable, LogSynced, LogPending

THEOREM AssembleCreate ==
    ASSUME ShapeHistory', phase' = "create", CreateShape'
    PROVE RecordShape'
  BY DEF RecordShape, ShapeHistory, CreateShape, LogLive, LogDurable, LogSynced, LogPending

THEOREM AssembleCut ==
    ASSUME ShapeHistory', phase' = "cut", CutShape'
    PROVE RecordShape'
  BY DEF RecordShape, ShapeHistory, CutShape, LogLive, LogPending

THEOREM AssembleClear ==
    ASSUME ShapeHistory', phase' = "clear", ClearShape'
    PROVE RecordShape'
  BY DEF RecordShape, ShapeHistory, ClearShape, LogLive, LogPending

\* The ready shape after a root sync of a known file holding h's frames.
THEOREM ReadyAfterSync ==
    ASSUME NEW h \in Seq(Payloads), Vfs!SyncFile(LogPath), LogDomains,
           LogLive = Vfs!File(Vfs!Known(Frames(h))), LogPending \in {"none", "append", "write"},
           history' = h, opened' \in BOOLEAN
    PROVE ReadyFile' /\ SyncedRecords' = Len(h)
<1>1. /\ LogSynced' = Vfs!Known(Frames(h)) /\ LogLive' = Vfs!File(Vfs!Known(Frames(h)))
      /\ LogDurable' = LogLive' /\ vfsSame'[LogPath] /\ LogPending' = "none"
      /\ LogSynced' = Vfs!Entry("data", Frames(h), FALSE, 0)
  BY SyncedReady
<1>2. Frames(h) \in Prefixes(Frames(h)) /\ Len(Frames(h)) = 11 * Len(h) /\ (11 * Len(h)) \div 11 = Len(h)
  BY PrefixesEnds, FramesLen
<1>3. LogSynced'.value = Frames(h) /\ LogSynced'.tail = FALSE /\ LogSynced'.limit = 0 /\ LogSynced'.kind = "data"
  BY <1>1, EntryFacts
<1>4. LogLive' = Vfs!File(LogSynced')
  BY <1>1
<1> QED
  BY <1>1, <1>2, <1>3, <1>4 DEF ReadyFile, SyncedRecords

THEOREM SyncExistingShape ==
    ASSUME Fault = "none", LogDomains, RecordShape, SyncExisting
    PROVE RecordShape'
<1>1. ShapeHistory /\ ReadyFile /\ opened /\ phase = "ready"
  BY ShapeUnfold DEF SyncExisting, ReadyAbsent
<1>2. LogLive = Vfs!File(Vfs!Known(Frames(history))) /\ LogPending = "none"
  BY <1>1 DEF ReadyFile
<1>3. ReadyFile' /\ SyncedRecords' = Len(history)
  BY <1>1, <1>2, ReadyAfterSync DEF SyncExisting, ShapeHistory
<1>4. ShapeHistory'
  BY <1>1, <1>3 DEF SyncExisting, ShapeHistory
<1> QED
  BY <1>3, <1>4, AssembleReady DEF SyncExisting

THEOREM SyncAppendShape ==
    ASSUME Fault = "none", LogDomains, RecordShape, SyncAppend
    PROVE RecordShape'
<1>1. ShapeHistory /\ AppendShape /\ phase = "append" /\ Vfs!SyncFile(LogPath)
  BY ShapeUnfold DEF SyncAppend
<1>2. ReadyFile' /\ SyncedRecords' = Len(history)
  BY <1>1, ReadyAfterSync DEF SyncAppend, ShapeHistory, AppendShape
<1>3. ShapeHistory'
  <2>1. acknowledged' = history /\ history' = history
    BY DEF SyncAppend
  <2>2. SubSeq(history, 1, Len(history)) = history /\ Len(history) \in Nat
    BY <1>1, SubSeqWhole, LenProperties DEF ShapeHistory
  <2> QED
    BY <1>1, <1>2, <2>1, <2>2 DEF ShapeHistory
<1> QED
  BY <1>2, <1>3, AssembleReady DEF SyncAppend

THEOREM SyncCreateShape ==
    ASSUME Fault = "none", LogDomains, RecordShape, SyncCreate
    PROVE RecordShape'
<1>1. ShapeHistory /\ CreateShape /\ phase = "create"
  BY ShapeUnfold DEF SyncCreate
<1>2. LogLive = Vfs!File(Vfs!Known(Frames(history))) /\ history \in Seq(Payloads)
  BY <1>1, FramesEmpty DEF CreateShape
<1>3. ReadyFile' /\ SyncedRecords' = Len(history)
  BY <1>1, <1>2, ReadyAfterSync DEF SyncCreate, CreateShape
<1>4. ShapeHistory'
  BY <1>1, <1>3, FramesEmpty DEF SyncCreate, ShapeHistory, CreateShape, SyncedRecords
<1> QED
  BY <1>3, <1>4, AssembleReady DEF SyncCreate

THEOREM SyncCutShape ==
    ASSUME Fault = "none", LogDomains, RecordShape, SyncCut
    PROVE RecordShape'
<1>1. ShapeHistory /\ CutShape /\ phase = "cut"
  BY ShapeUnfold DEF SyncCut
<1>2. ReadyFile' /\ SyncedRecords' = Len(history)
  BY <1>1, ReadyAfterSync DEF SyncCut, CutShape, ShapeHistory
<1>3. ShapeHistory'
  BY <1>1, <1>2 DEF SyncCut, ShapeHistory
<1> QED
  BY <1>2, <1>3, AssembleReady DEF SyncCut

THEOREM SyncClearShape ==
    ASSUME Fault = "none", LogDomains, RecordShape, SyncClear
    PROVE RecordShape'
<1>1. ShapeHistory /\ ClearShape /\ phase = "clear" /\ Vfs!SyncFile(LogPath)
  BY ShapeUnfold DEF SyncClear
<1>2. LogLive = Vfs!File(Vfs!Known(Frames(<<>>))) /\ history' = <<>> /\ <<>> \in Seq(Payloads)
  BY <1>1, FramesEmpty DEF ClearShape, SyncClear
<1>3. ReadyFile' /\ SyncedRecords' = Len(<<>>)
  BY <1>1, <1>2, ReadyAfterSync DEF SyncClear, ClearShape
<1>4. ShapeHistory'
  <2>1. acknowledged' = <<>> /\ SubSeq(<<>>, 1, 0) = <<>> /\ Len(<<>>) = 0
    BY SubSeqEmpty, EmptySeq DEF SyncClear
  <2>2. MaxRecords \in Nat
    BY MaxRecordsPositive
  <2> QED
    BY <1>2, <1>3, <2>1, <2>2 DEF ShapeHistory
<1> QED
  BY <1>3, <1>4, AssembleReady DEF SyncClear

THEOREM ClearShapeStep ==
    ASSUME Fault = "none", LogDomains, RecordShape, Clear
    PROVE RecordShape'
<1>1. ShapeHistory /\ ReadyFile /\ opened /\ phase = "ready"
  BY ShapeUnfold DEF Clear, ReadyAbsent
<1>2. LogLive = Vfs!File(Vfs!Known(Frames(history))) /\ LogLive # Vfs!Absent /\ LogLive.kind = "file"
  BY <1>1, EntryFacts DEF ReadyFile
<1>3. Vfs!Truncate(LogPath, 0)
  BY <1>2 DEF Clear, LogLive
<1>4. /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(<<>>)) /\ vfsPending'[LogPath] = "write"
      /\ vfsSynced' = vfsSynced
  <2>1. LogPath \in LogPaths
    BY LogPathFacts
  <2> QED
    BY <1>3, <2>1 DEF Vfs!Truncate, LogDomains
<1>5. ClearShape'
  BY <1>1, <1>4 DEF Clear, ClearShape, LogLive, LogPending
<1>6. ShapeHistory'
  BY <1>1, <1>4 DEF Clear, ShapeHistory, SyncedRecords, LogSynced
<1> QED
  BY <1>5, <1>6, AssembleClear DEF Clear

THEOREM AppendRecordShape ==
    ASSUME Fault = "none", LogDomains, RecordShape, NEW payload \in Payloads, AppendRecord(payload)
    PROVE RecordShape'
<1>1. ShapeHistory /\ ReadyFile /\ opened /\ phase = "ready"
  BY ShapeUnfold DEF AppendRecord, ReadyAbsent
<1> DEFINE h == history
           h2 == Append(history, payload)
<1>2. /\ LogSynced = Vfs!Known(Frames(h)) /\ LogLive = Vfs!File(LogSynced) /\ LogDurable = LogLive
      /\ vfsSame[LogPath] /\ LogPending = "none"
  BY <1>1 DEF ReadyFile
<1>3. LogLive # Vfs!Absent /\ LogLive.tail = FALSE /\ LogLive.value = Frames(h) /\ LogLive.kind = "file"
  BY <1>2, EntryFacts
<1>4. /\ h2 \in Seq(Payloads) /\ Len(h2) = Len(h) + 1 /\ Frames(h2) = Frames(h) \o Frame(payload)
      /\ Frames(h) \in Prefixes(Frames(h2)) /\ h2 # <<>>
  BY <1>1, FramesOfAppend, AppendProperties DEF ShapeHistory
<1>5. /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(Frames(h) \o Frame(payload)))
      /\ vfsSynced' = vfsSynced /\ vfsSame' = vfsSame /\ vfsDurable' = vfsDurable
      /\ vfsPending'[LogPath] = "append"
  <2>1. LogPath \in LogPaths /\ Vfs!AppendFile(LogPath, Frame(payload))
    BY LogPathFacts DEF AppendRecord
  <2> QED
    BY <1>2, <1>3, <2>1 DEF Vfs!AppendFile, LogDomains, LogLive, LogPending
<1>6. AppendShape'
  <2>1. history' = h2 /\ opened' = opened
    BY DEF AppendRecord
  <2> QED
    BY <1>1, <1>2, <1>4, <1>5, <2>1, DataOfKnownFile DEF AppendShape, LogLive, LogSynced, LogDurable, LogPending
<1>7. ShapeHistory'
  <2>1. history' = h2 /\ acknowledged' = acknowledged /\ Len(h) < MaxRecords
    BY DEF AppendRecord
  <2>2. \A j \in 1..Len(h) : h[j] = h2[j]
    BY <1>1, AppendProperties DEF ShapeHistory
  <2>3. Len(acknowledged) \in 0..Len(h) /\ Len(acknowledged) <= Len(h2)
    BY <1>1, <1>4, LenProperties DEF ShapeHistory
  <2>4. SubSeq(h, 1, Len(acknowledged)) = SubSeq(h2, 1, Len(acknowledged))
    BY <1>1, <1>4, <2>2, <2>3, SubSeqAgree DEF ShapeHistory
  <2>5. SyncedRecords' = SyncedRecords
    BY <1>5 DEF SyncedRecords, LogSynced
  <2>6. MaxRecords \in Nat /\ Len(h) \in Nat
    BY <1>1, MaxRecordsPositive, LenProperties DEF ShapeHistory
  <2> QED
    BY <1>1, <1>4, <2>1, <2>3, <2>4, <2>5, <2>6 DEF ShapeHistory
<1> QED
  BY <1>6, <1>7, AssembleAppend DEF AppendRecord

\* Cutting a frame prefix at k keeps the frame prefix of length k.
THEOREM FramePrefixCut ==
    ASSUME NEW S, NEW h \in Seq(S), NEW n \in 0..11 * Len(h), NEW k \in 0..n
    PROVE (IF k = 0 THEN <<>> ELSE SubSeq(FramePrefix(h, n), 1, k)) = FramePrefix(h, k)
<1>1. Len(h) \in Nat /\ n \in Nat /\ k \in 0..11 * Len(h)
  BY LenProperties
<1>2. FramePrefix(h, n) \in Seq(HistoryChars(S)) /\ Len(FramePrefix(h, n)) = n /\
      \A i \in 1..n : FramePrefix(h, n)[i] = FrameByte(h, i)
  BY FramePrefixShape
<1>3. FramePrefix(h, k) \in Seq(HistoryChars(S)) /\ Len(FramePrefix(h, k)) = k /\
      \A i \in 1..k : FramePrefix(h, k)[i] = FrameByte(h, i)
  BY <1>1, FramePrefixShape
<1>4. CASE k = 0
  BY <1>4 DEF FramePrefix
<1>5. CASE k # 0
  <2> DEFINE F == FramePrefix(h, n)
  <2>1. SubSeq(F, 1, k) \in Seq(HistoryChars(S)) /\ Len(SubSeq(F, 1, k)) = k /\
        \A i \in 1..k : SubSeq(F, 1, k)[i] = F[i]
    BY <1>1, <1>2, <1>5, SubSeqProperties
  <2>2. DOMAIN SubSeq(F, 1, k) = 1..k /\ DOMAIN FramePrefix(h, k) = 1..k
    BY <1>3, <2>1, LenProperties
  <2> QED
    BY <1>2, <1>3, <1>5, <2>1, <2>2
<1> QED
  BY <1>4, <1>5

\* A frame prefix followed by the next k bytes of the frames is the longer frame prefix.
THEOREM FramePrefixExtend ==
    ASSUME NEW S, NEW h \in Seq(S), NEW a \in 0..11 * Len(h), NEW k \in 0..(11 * Len(h) - a)
    PROVE FramePrefix(h, a) \o (IF k = 0 THEN <<>> ELSE SubSeq(Frames(h), a + 1, a + k)) =
          FramePrefix(h, a + k)
<1> DEFINE L == 11 * Len(h)
           P == FramePrefix(h, a)
           X == IF k = 0 THEN <<>> ELSE SubSeq(Frames(h), a + 1, a + k)
<1>1. Len(h) \in Nat /\ a \in Nat /\ k \in Nat /\ a + k \in 0..L /\ L \in Nat
  BY LenProperties
<1>2. Frames(h) = FramePrefix(h, L)
  BY <1>1, FramesPrefixes
<1>3. P \in Seq(HistoryChars(S)) /\ Len(P) = a /\ \A i \in 1..a : P[i] = FrameByte(h, i)
  BY FramePrefixShape
<1>4. FramePrefix(h, a + k) \in Seq(HistoryChars(S)) /\ Len(FramePrefix(h, a + k)) = a + k /\
      \A i \in 1..a + k : FramePrefix(h, a + k)[i] = FrameByte(h, i)
  BY <1>1, FramePrefixShape
<1>5. Frames(h) \in Seq(HistoryChars(S)) /\ Len(Frames(h)) = L /\ \A i \in 1..L : Frames(h)[i] = FrameByte(h, i)
  BY <1>1, <1>2, FramePrefixShape
<1>6. X \in Seq(HistoryChars(S)) /\ Len(X) = k /\ \A i \in 1..k : X[i] = FrameByte(h, a + i)
  <2>1. CASE k = 0
    BY <2>1, EmptySeq
  <2>2. CASE k # 0
    <3>1. SubSeq(Frames(h), a + 1, a + k) \in Seq(HistoryChars(S)) /\
          Len(SubSeq(Frames(h), a + 1, a + k)) = k /\
          \A i \in 1..k : SubSeq(Frames(h), a + 1, a + k)[i] = Frames(h)[a + 1 + i - 1]
      BY <1>1, <1>5, <2>2, SubSeqProperties
    <3> QED
      BY <1>1, <1>5, <2>2, <3>1
  <2> QED
    BY <2>1, <2>2
<1>7. P \o X \in Seq(HistoryChars(S)) /\ Len(P \o X) = a + k /\
      \A i \in 1..a + k : (P \o X)[i] = IF i <= a THEN P[i] ELSE X[i - a]
  BY <1>3, <1>6, ConcatProperties
<1>8. \A i \in 1..a + k : (P \o X)[i] = FrameByte(h, i)
  BY <1>1, <1>3, <1>6, <1>7
<1>9. DOMAIN (P \o X) = 1..a + k
  BY <1>7, LenProperties
<1>10. P \o X = [i \in 1..a + k |-> FrameByte(h, i)]
  BY <1>7, <1>8, <1>9
<1> QED
  BY <1>10 DEF FramePrefix

\* What a record crash does to the log file.
THEOREM CrashLog ==
    ASSUME Crash
    PROVE /\ LogLive' \in Vfs!CrashNodes(LogPath) /\ LogDurable' = LogLive'
          /\ LogSynced' = Vfs!Data(LogLive') /\ vfsSame'[LogPath] = (LogLive' # Vfs!Absent)
          /\ LogPending' = "none"
          /\ history' = history /\ acknowledged' = acknowledged /\ phase' = "ready" /\ opened' = FALSE
<1>1. VA!Crash
  BY BridgeCrash DEF Crash
<1>2. \A p \in LogPaths : vfsLive'[p] \in VA!CrashNodes(p)
  BY <1>1, VAAssumptions, VA!CrashMembers
<1>3. LogLive' \in Vfs!CrashNodes(LogPath)
  BY <1>2, LogPathIn, BridgeCrashNodes DEF LogLive
<1>4. /\ LogDurable' = LogLive' /\ LogSynced' = Vfs!Data(LogLive')
      /\ vfsSame'[LogPath] = (LogLive' # Vfs!Absent) /\ LogPending' = "none"
  BY LogPathIn DEF Crash, Vfs!Crash, Vfs!NoPending, LogLive, LogDurable, LogSynced, LogPending
<1> QED
  BY <1>3, <1>4 DEF Crash

\* With nothing pending, a crash keeps the live or the durable file.
THEOREM ReadyCrashNode ==
    ASSUME LogPending = "none", NEW node \in Vfs!CrashNodes(LogPath)
    PROVE node = LogLive \/ node = LogDurable
  BY DEF Vfs!CrashNodes, Vfs!CrashPendingNodes, LogStaging, LogLive, LogDurable, LogPending

\* An interrupted append leaves a frame prefix at least as long as the synced one.
THEOREM AppendCrashNode ==
    ASSUME NEW h \in Seq(Payloads), NEW a \in 0..11 * Len(h),
           LogLive = Vfs!File(Vfs!Known(Frames(h))), LogSynced = Vfs!Known(FramePrefix(h, a)),
           LogDurable = Vfs!File(LogSynced), LogPending = "append",
           NEW node \in Vfs!CrashNodes(LogPath)
    PROVE \E n \in a..11 * Len(h) : \E tl \in BOOLEAN : \E lm \in Nat :
              (tl <=> lm # 0) /\ node = Vfs!Entry("file", FramePrefix(h, n), tl, lm)
<1> DEFINE L == 11 * Len(h)
           F == Frames(h)
           pre == FramePrefix(h, a)
           X(k) == IF k = 0 THEN <<>> ELSE SubSeq(F, a + 1, a + k)
<1>1. Len(h) \in Nat /\ a \in Nat /\ L \in Nat /\ a <= L
  BY LenProperties
<1>2. F = FramePrefix(h, L) /\ Len(F) = L /\ Len(pre) = a
  BY <1>1, FramesPrefixes, FramePrefixShape
<1>3. Vfs!Prefix(pre, F)
  <2>1. CASE a = 0
    BY <1>2, <2>1 DEF Vfs!Prefix
  <2>2. CASE a # 0
    <3>1. SubSeq(F, 1, a) = pre
      BY <1>1, <2>2, FramesPrefixes
    <3> QED
      BY <1>1, <1>2, <3>1 DEF Vfs!Prefix
  <2> QED
    BY <2>1, <2>2
<1>4. /\ LogLive.kind = "file" /\ LogLive.value = F /\ LogLive.tail = FALSE /\ LogLive.limit = 0
      /\ LogSynced.kind = "data" /\ LogSynced.value = pre /\ LogSynced.tail = FALSE /\ LogSynced.limit = 0
      /\ LogDurable = Vfs!Entry("file", pre, FALSE, 0) /\ LogLive = Vfs!Entry("file", F, FALSE, 0)
      /\ Vfs!File(LogSynced) = Vfs!Entry("file", pre, FALSE, 0)
  BY EntryFacts
<1>5. Vfs!CrashPrefix(LogPath) = pre /\ Vfs!CrashSuffix(LogPath) = L - a /\
      Vfs!CrashTailLimit(LogPath) = L - a
  BY <1>2, <1>3, <1>4 DEF Vfs!CrashPrefix, Vfs!CrashSuffix, Vfs!CrashTailLimit, LogLive, LogSynced
<1>6. \A t \in Vfs!CrashTails(LogPath) :
         \/ \E k \in 0..(L - a) : t = Vfs!File(Vfs!Known(pre \o X(k)))
         \/ L - a > 0 /\ t = Vfs!File(Vfs!TornData(pre, L - a))
  BY <1>2, <1>4, <1>5 DEF Vfs!CrashTails, LogLive, LogSynced, LogPending
<1>7. node = LogDurable \/ node = LogLive \/ node = Vfs!File(LogSynced) \/ node \in Vfs!CrashTails(LogPath)
  BY <1>4 DEF Vfs!CrashNodes, Vfs!CrashPendingNodes, LogStaging, LogLive, LogDurable, LogSynced, LogPending
<1>8. \A k \in 0..(L - a) : pre \o X(k) = FramePrefix(h, a + k)
  BY <1>1, FramePrefixExtend
<1>9. CASE node = LogDurable \/ node = Vfs!File(LogSynced)
  <2>1. a \in a..L /\ FALSE \in BOOLEAN /\ 0 \in Nat /\ (FALSE <=> 0 # 0) /\
        node = Vfs!Entry("file", FramePrefix(h, a), FALSE, 0)
    BY <1>1, <1>4, <1>9
  <2> QED
    BY <2>1
<1>10. CASE node = LogLive
  <2>1. L \in a..L /\ FALSE \in BOOLEAN /\ 0 \in Nat /\ (FALSE <=> 0 # 0) /\
        node = Vfs!Entry("file", FramePrefix(h, L), FALSE, 0)
    BY <1>1, <1>2, <1>4, <1>10
  <2> QED
    BY <2>1
<1>11. CASE node \in Vfs!CrashTails(LogPath)
  <2>1. CASE \E k \in 0..(L - a) : node = Vfs!File(Vfs!Known(pre \o X(k)))
    <3>1. PICK k \in 0..(L - a) : node = Vfs!File(Vfs!Known(pre \o X(k)))
      BY <2>1
    <3>2. a + k \in a..L /\ FALSE \in BOOLEAN /\ 0 \in Nat /\ (FALSE <=> 0 # 0) /\
          node = Vfs!Entry("file", FramePrefix(h, a + k), FALSE, 0)
      BY <1>1, <1>8, <3>1, EntryFacts
    <3> QED
      BY <3>2
  <2>2. CASE L - a > 0 /\ node = Vfs!File(Vfs!TornData(pre, L - a))
    <3>1. a \in a..L /\ TRUE \in BOOLEAN /\ L - a \in Nat /\ (TRUE <=> L - a # 0) /\
          node = Vfs!Entry("file", FramePrefix(h, a), TRUE, L - a)
      BY <1>1, <2>2, EntryFacts
    <3> QED
      BY <3>1
  <2> QED
    BY <1>6, <1>11, <2>1, <2>2
<1> QED
  BY <1>7, <1>9, <1>10, <1>11

THEOREM CrashShape ==
    ASSUME LogDomains, RecordShape, Crash
    PROVE RecordShape'
<1>1. ShapeHistory /\ (phase = "ready" \/ phase = "append") /\ history \in Seq(Payloads)
  BY ShapeUnfold DEF Crash, ShapeHistory
<1>2. /\ LogLive' \in Vfs!CrashNodes(LogPath) /\ LogDurable' = LogLive' /\ LogSynced' = Vfs!Data(LogLive')
      /\ vfsSame'[LogPath] = (LogLive' # Vfs!Absent) /\ LogPending' = "none"
      /\ history' = history /\ acknowledged' = acknowledged /\ phase' = "ready" /\ opened' = FALSE
  BY CrashLog
\* Every surviving file is a frame prefix no shorter, in whole records, than the synced one.
<1>3. ASSUME NEW v, NEW tl \in BOOLEAN, NEW lm \in Nat, (tl <=> lm # 0), v \in Prefixes(Frames(history)),
             LogLive' = Vfs!Entry("file", v, tl, lm), Len(v) \in Nat, Len(acknowledged) <= Len(v) \div 11
      PROVE RecordShape'
  <2>1. LogSynced' = Vfs!Entry("data", v, tl, lm) /\ LogLive' = Vfs!File(LogSynced') /\ LogLive' # Vfs!Absent
    BY <1>2, <1>3, EntryFacts DEF Vfs!Data
  <2>2. ReadyFile'
    BY <1>2, <1>3, <2>1, EntryFacts DEF ReadyFile
  <2>3. SyncedRecords' = Len(v) \div 11
    BY <2>1, EntryFacts DEF SyncedRecords
  <2>4. ShapeHistory'
    BY <1>1, <1>2, <1>3, <2>3 DEF ShapeHistory
  <2> QED
    BY <1>2, <2>2, <2>4, AssembleReady
<1>4. CASE phase = "ready" /\ ReadyAbsent
  <2>1. LogLive' = Vfs!Absent
    BY <1>2, <1>4, ReadyCrashNode DEF ReadyAbsent
  <2>2. ReadyAbsent'
    BY <1>2, <2>1, EntryFacts DEF ReadyAbsent, Vfs!Data
  <2>3. SyncedRecords' = SyncedRecords
    BY <1>2, <1>4, <2>1, EntryFacts DEF ReadyAbsent, SyncedRecords, Vfs!Data
  <2>4. ShapeHistory'
    BY <1>1, <1>2, <2>3 DEF ShapeHistory
  <2> QED
    BY <1>2, <2>2, <2>4, AssembleReady
<1>5. CASE phase = "ready" /\ ReadyFile
  <2>1. LogLive' = LogLive
    BY <1>2, <1>5, ReadyCrashNode DEF ReadyFile
  <2>2. PICK n \in 0..11 * Len(history) : LogSynced.value = FramePrefix(history, n)
    BY <1>1, <1>5, PrefixesForm DEF ReadyFile
  <2>3. Len(LogSynced.value) = n /\ n \in Nat
    BY <1>1, <2>2, FramePrefixShape
  <2>4. /\ LogLive = Vfs!Entry("file", LogSynced.value, LogSynced.tail, LogSynced.limit)
        /\ SyncedRecords = Len(LogSynced.value) \div 11
    BY <1>5, EntryFacts DEF ReadyFile, SyncedRecords
  <2>5. Len(acknowledged) <= Len(LogSynced.value) \div 11
    BY <1>1, <2>3, <2>4 DEF ShapeHistory
  <2> QED
    BY <1>3, <1>5, <2>1, <2>3, <2>4, <2>5 DEF ReadyFile
<1>6. CASE phase = "append"
  <2>1. AppendShape
    BY <1>6, ShapeUnfold
  <2>2. PICK a \in 0..11 * Len(history) : LogSynced.value = FramePrefix(history, a)
    BY <1>1, <2>1, PrefixesForm DEF AppendShape
  <2>3. LogSynced = Vfs!Known(FramePrefix(history, a)) /\ SyncedRecords = a \div 11
    <3>1. LogSynced = Vfs!Known(FramePrefix(history, a))
      BY <2>1, <2>2 DEF AppendShape
    <3>2. Len(FramePrefix(history, a)) = a
      BY <1>1, FramePrefixShape
    <3> QED
      BY <3>1, <3>2, EntryFacts DEF SyncedRecords
  <2>4. PICK n \in a..11 * Len(history) : \E tl \in BOOLEAN : \E lm \in Nat :
            (tl <=> lm # 0) /\ LogLive' = Vfs!Entry("file", FramePrefix(history, n), tl, lm)
    BY <1>1, <1>2, <2>1, <2>3, AppendCrashNode DEF AppendShape
  <2>5. PICK tl \in BOOLEAN, lm \in Nat :
            (tl <=> lm # 0) /\ LogLive' = Vfs!Entry("file", FramePrefix(history, n), tl, lm)
    BY <2>4
  <2>6. n \in 0..11 * Len(history) /\ a \in Nat /\ n >= a
    BY <1>1, LenProperties
  <2>7. Len(FramePrefix(history, n)) = n /\ FramePrefix(history, n) \in Prefixes(Frames(history))
    BY <1>1, <2>6, FramePrefixShape, PrefixesForm
  <2>8. Len(acknowledged) <= Len(FramePrefix(history, n)) \div 11 /\ Len(FramePrefix(history, n)) \in Nat
    <3>1. Len(acknowledged) \in Nat /\ Len(acknowledged) <= SyncedRecords
      BY <1>1, LenProperties DEF ShapeHistory
    <3> QED
      BY <2>3, <2>6, <2>7, <3>1
  <2> QED
    BY <1>3, <2>5, <2>7, <2>8
<1> QED
  BY <1>1, <1>4, <1>5, <1>6, ShapeUnfold

\* Opening keeps the history's record prefix that the synced bytes hold.
THEOREM OpenHistory ==
    ASSUME ShapeHistory, NEW m \in 0..Len(history), Len(acknowledged) <= m,
           history' = SubSeq(history, 1, m), acknowledged' = acknowledged, SyncedRecords' = m
    PROVE ShapeHistory'
<1> DEFINE g == SubSeq(history, 1, m)
<1>1. history \in Seq(Payloads) /\ Len(history) \in Nat /\ MaxRecords \in Nat /\ Len(history) <= MaxRecords
  BY MaxRecordsPositive, LenProperties DEF ShapeHistory
<1>2. g \in Seq(Payloads) /\ Len(g) = m /\ \A j \in 1..m : g[j] = history[j]
  BY <1>1, SubSeqProperties
<1>3. Len(acknowledged) \in 0..m
  BY LenProperties DEF ShapeHistory
<1>4. SubSeq(history, 1, Len(acknowledged)) = SubSeq(g, 1, Len(acknowledged))
  BY <1>1, <1>2, <1>3, SubSeqAgree
<1> QED
  BY <1>1, <1>2, <1>3, <1>4 DEF ShapeHistory

THEOREM OpenShape ==
    ASSUME Fault = "none", LogDomains, RecordShape, Open
    PROVE RecordShape'
<1>1. ShapeHistory /\ phase = "ready" /\ (ReadyAbsent \/ ReadyFile)
  BY ShapeUnfold DEF Open
<1>2. Current = ReadData(LogLive, FALSE)
  BY DEF Current, Read, LogLive
<1>3. CASE ReadyAbsent
  <2>1. /\ vfsLive[LogPath] = Vfs!Absent /\ Vfs!AppendFile(LogPath, <<>>) /\ phase' = "create"
        /\ opened' = FALSE /\ history' = <<>> /\ acknowledged' = acknowledged
    BY <1>3 DEF Open, ReadyAbsent, LogLive
  <2>2. /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(<<>>)) /\ vfsDurable' = vfsDurable
        /\ vfsSynced'[LogPath] = Vfs!NoData /\ vfsPending'[LogPath] = "append"
    <3>1. LogPath \in LogPaths
      BY LogPathFacts
    <3>2. Vfs!Absent.tail = FALSE /\ <<>> \o <<>> = <<>>
      BY EntryFacts, EmptySeq, ConcatEmptySeq
    <3> QED
      BY <2>1, <3>1, <3>2 DEF Vfs!AppendFile, LogDomains
  <2>3. CreateShape'
    BY <1>3, <2>1, <2>2 DEF CreateShape, ReadyAbsent, LogLive, LogDurable, LogSynced, LogPending
  <2>4. acknowledged = <<>>
    <3>1. SyncedRecords = 0
      BY <1>3, EntryFacts DEF ReadyAbsent, SyncedRecords
    <3>2. Len(acknowledged) = 0 /\ acknowledged \in Seq(Payloads)
      BY <1>1, <3>1, LenProperties DEF ShapeHistory
    <3> QED
      BY <3>2, EmptySeq
  <2>5. ShapeHistory'
    <3>1. SyncedRecords' = 0
      BY <2>2, EntryFacts DEF SyncedRecords, LogSynced
    <3>2. MaxRecords \in Nat
      BY MaxRecordsPositive
    <3>3. SubSeq(<<>>, 1, 0) = <<>> /\ Len(<<>>) = 0 /\ <<>> \in Seq(Payloads)
      BY SubSeqEmpty, EmptySeq
    <3> QED
      BY <2>1, <2>4, <3>1, <3>2, <3>3 DEF ShapeHistory
  <2> QED
    BY <2>1, <2>3, <2>5, AssembleCreate
<1>4. CASE ReadyFile
  <2> DEFINE Sy == LogSynced
             v == LogSynced.value
             h == history
  <2>1. /\ LogLive = Vfs!File(Sy) /\ LogLive # Vfs!Absent /\ LogLive.kind = "file" /\ LogLive.value = v
        /\ LogLive.tail = Sy.tail /\ LogLive.limit = Sy.limit /\ Sy.kind = "data"
        /\ v \in Prefixes(Frames(h)) /\ Sy.tail \in BOOLEAN /\ Sy.limit \in Nat /\ (Sy.tail <=> Sy.limit # 0)
    BY <1>4, EntryFacts DEF ReadyFile
  <2>2. h \in Seq(Payloads) /\ Len(h) \in Nat
    BY <1>1, LenProperties DEF ShapeHistory
  <2>3. PICK n \in 0..11 * Len(h) : v = FramePrefix(h, n)
    BY <2>1, <2>2, PrefixesForm
  <2> DEFINE m == n \div 11
  <2>4. /\ Len(v) = n /\ n \in Nat /\ m \in 0..Len(h) /\ 11 * m \in 0..n
        /\ (n % 11 = 0 => n = 11 * m)
    BY <2>2, <2>3, FramePrefixShape
  <2>5. SyncedRecords = m /\ Len(acknowledged) <= m
    BY <1>1, <2>1, <2>4 DEF SyncedRecords, ShapeHistory
  <2>6. /\ Current.records = SubSeq(h, 1, m) /\ Current.status \in {"ok", "torn"}
        /\ (Current.status = "ok" <=> n % 11 = 0 /\ ~(Sy.tail /\ Sy.limit # 0))
        /\ Current.cut = 11 * m
    <3>1. /\ ReadData(LogLive, FALSE).records = SubSeq(h, 1, Len(LogLive.value) \div 11)
          /\ ReadData(LogLive, FALSE).status \in {"ok", "torn"}
          /\ (ReadData(LogLive, FALSE).status = "ok" <=>
                Len(LogLive.value) % 11 = 0 /\ ~(LogLive.tail /\ LogLive.limit # 0))
          /\ ReadData(LogLive, FALSE).cut =
                IF Len(LogLive.value) % 11 = 0 THEN Len(LogLive.value)
                ELSE 11 * (Len(LogLive.value) \div 11)
      BY <2>1, <2>2, ReadFramePrefix
    <3> QED
      BY <1>2, <2>1, <2>4, <3>1
  <2>7. CASE Current.status = "torn"
    <3>1. /\ Vfs!Truncate(LogPath, 11 * m) /\ phase' = "cut" /\ opened' = FALSE
          /\ history' = SubSeq(h, 1, m) /\ acknowledged' = acknowledged
      BY <2>1, <2>6, <2>7 DEF Open, LogLive
    <3>2. /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(FramePrefix(h, 11 * m)))
          /\ vfsSynced' = vfsSynced /\ vfsPending'[LogPath] = "write"
      <4>1. LogPath \in LogPaths
        BY LogPathFacts
      <4>2. (IF 11 * m = 0 THEN <<>> ELSE SubSeq(v, 1, 11 * m)) = FramePrefix(h, 11 * m)
        BY <2>2, <2>3, <2>4, FramePrefixCut
      <4> QED
        BY <2>1, <2>4, <3>1, <4>1, <4>2 DEF Vfs!Truncate, LogDomains, LogLive
    <3>3. Frames(SubSeq(h, 1, m)) = FramePrefix(h, 11 * m)
      BY <2>2, <2>4, FramesOfPrefix
    <3>4. CutShape'
      BY <3>1, <3>2, <3>3 DEF CutShape, LogLive, LogPending
    <3>5. ShapeHistory'
      <4>1. SyncedRecords' = m
        BY <2>5, <3>2 DEF SyncedRecords, LogSynced
      <4> QED
        BY <1>1, <2>4, <2>5, <3>1, <4>1, OpenHistory
    <3> QED
      BY <3>1, <3>4, <3>5, AssembleCut
  <2>8. CASE Current.status = "ok"
    <3>1. /\ UNCHANGED vfsVars /\ phase' = "ready" /\ opened' = TRUE
          /\ history' = SubSeq(h, 1, m) /\ acknowledged' = acknowledged
      BY <2>1, <2>6, <2>8 DEF Open, LogLive
    <3>2. n = 11 * m /\ Sy.tail = FALSE /\ Sy.limit = 0
      BY <2>1, <2>4, <2>6, <2>8
    <3>3. Frames(SubSeq(h, 1, m)) = FramePrefix(h, 11 * m) /\ SubSeq(h, 1, m) \in Seq(Payloads)
      BY <2>2, <2>4, FramesOfPrefix
    <3>4. Sy = Vfs!Known(Frames(SubSeq(h, 1, m))) /\ v = Frames(SubSeq(h, 1, m))
      BY <1>4, <2>3, <3>2, <3>3, EntryFacts DEF ReadyFile
    <3>5. Frames(SubSeq(h, 1, m)) \in Prefixes(Frames(SubSeq(h, 1, m)))
      BY <3>3, PrefixesEnds
    <3>6. ReadyFile'
      BY <1>4, <3>1, <3>4, <3>5 DEF ReadyFile, LogLive, LogDurable, LogSynced, LogPending, vfsVars
    <3>7. ShapeHistory'
      <4>1. SyncedRecords' = m
        BY <2>5, <3>1 DEF SyncedRecords, LogSynced, vfsVars
      <4> QED
        BY <1>1, <2>4, <2>5, <3>1, <4>1, OpenHistory
    <3> QED
      BY <3>1, <3>6, <3>7, AssembleReady
  <2> QED
    BY <2>6, <2>7, <2>8
<1> QED
  BY <1>1, <1>3, <1>4

Phases == {"ready", "create", "append", "cut", "clear"}

THEOREM PhaseInit == Init => phase \in Phases
  BY DEF Init, Phases

THEOREM PhaseStep == phase \in Phases /\ [Next]_vars => phase' \in Phases
  BY DEF Next, Open, SyncCreate, SyncCut, AppendRecord, SyncAppend, Records, Clear, SyncClear,
     SyncExisting, Crash, SeedTornLine, SeedInput, vars, Phases

\* A file holding a prefix of h's frames that is torn on its frames reads as torn.
THEOREM ReadTorn ==
    ASSUME NEW h \in Seq(Payloads), NEW node, node.kind = "file", node.value \in Prefixes(Frames(h)),
           node.tail \in BOOLEAN, RawTorn(node)
    PROVE ReadData(node, FALSE).status = "torn"
<1>1. /\ ReadData(node, FALSE).status \in {"ok", "torn"}
      /\ (ReadData(node, FALSE).status = "ok" <=>
            Len(node.value) % 11 = 0 /\ ~(node.tail /\ node.limit # 0))
  BY ReadFramePrefix
<1> SUFFICES ASSUME ReadData(node, FALSE).status = "ok" PROVE FALSE
  BY <1>1
<1>2. PICK n \in 0..11 * Len(h) : node.value = FramePrefix(h, n)
  BY PrefixesForm
<1>3. Len(node.value) = n /\ n \in Nat /\ Len(h) \in Nat
  BY <1>2, FramePrefixShape, LenProperties
<1> DEFINE m == n \div 11
<1>4. n = 11 * m /\ m \in 0..Len(h) /\ ~(node.tail /\ node.limit # 0)
  BY <1>1, <1>3
<1>5. ~(node.tail /\ node.limit > 0)
  BY <1>4
<1>6. \A k \in 0..(Len(node.value) \div 11) : ~TornAfter(node.value, k)
  <2>1. Len(node.value) \div 11 = m /\ node.value = FramePrefix(h, 11 * m)
    BY <1>2, <1>3, <1>4
  <2>2. \A k \in 0..m : ~TornAfter(FramePrefix(h, 11 * m), k)
    BY <1>4, WholeFramesNotTorn
  <2> QED
    BY <2>1, <2>2
<1> QED
  BY <1>5, <1>6 DEF RawTorn

\* Every file the shape allows holds a prefix of the history's frames, so a torn one reads as torn.
THEOREM TornTailFromShape ==
    ASSUME Fault = "none", RecordShape, phase \in Phases
    PROVE TornTailState
<1> SUFFICES ASSUME RawTorn(LogLive) PROVE ReadData(LogLive, FALSE).status = "torn"
  BY DEF TornTailState, Current, Read, LogLive
<1>1. LogLive.kind = "file"
  BY DEF RawTorn
<1>2. /\ LogLive.value \in Prefixes(Frames(history)) /\ LogLive.tail \in BOOLEAN
      /\ history \in Seq(Payloads)
  <2>0. /\ \A v : Vfs!File(Vfs!Known(v)).value = v /\ Vfs!File(Vfs!Known(v)).tail = FALSE
        /\ Vfs!Absent.kind = "absent"
    BY DEF Vfs!File, Vfs!Known, Vfs!Entry, Vfs!Absent
  <2>a. /\ ShapeHistory /\ (phase = "ready" => ReadyAbsent \/ ReadyFile)
        /\ (phase = "append" => AppendShape) /\ (phase = "create" => CreateShape)
        /\ (phase = "cut" => CutShape) /\ (phase = "clear" => ClearShape)
    BY ShapeUnfold
  <2>1. /\ history \in Seq(Payloads) /\ Frames(history) \in Prefixes(Frames(history))
        /\ <<>> \in Prefixes(Frames(history))
    BY <2>a, PrefixesEnds DEF ShapeHistory
  <2>2. CASE phase = "ready"
    <3>1. ReadyFile
      BY <1>1, <2>0, <2>a, <2>2 DEF ReadyAbsent
    <3> QED
      BY <2>1, <3>1, EntryFacts DEF ReadyFile
  <2>3. CASE phase \in {"append", "cut"}
    BY <2>0, <2>1, <2>a, <2>3 DEF AppendShape, CutShape
  <2>4. CASE phase = "create"
    <3>1. history = <<>> /\ LogLive = Vfs!File(Vfs!Known(<<>>))
      BY <2>a, <2>4 DEF CreateShape
    <3> QED
      BY <2>0, <2>1, <3>1
  <2>5. CASE phase = "clear"
    BY <2>0, <2>1, <2>a, <2>5 DEF ClearShape
  <2> QED
    BY <2>2, <2>3, <2>4, <2>5 DEF Phases
<1> QED
  BY <1>1, <1>2, ReadTorn
THEOREM RecordShapeInit == Init => RecordShape
<1> SUFFICES ASSUME Init PROVE RecordShape
  OBVIOUS
<1>1. LogPath \in LogPaths
  BY LogPathFacts
<1>2. ReadyAbsent /\ phase = "ready"
  BY <1>1 DEF Init, Vfs!Init, Vfs!Empty, Vfs!NoStaging, Vfs!NoPending, ReadyAbsent,
     LogLive, LogDurable, LogSynced, LogPending
<1>3. ShapeHistory
  <2>1. SyncedRecords = 0
    BY <1>2, EntryFacts DEF ReadyAbsent, SyncedRecords
  <2>2. history = <<>> /\ acknowledged = <<>>
    BY DEF Init
  <2>3. <<>> \in Seq(Payloads) /\ Len(<<>>) = 0 /\ SubSeq(<<>>, 1, 0) = <<>>
    BY SubSeqEmpty, EmptySeq
  <2>4. MaxRecords \in Nat
    BY MaxRecordsPositive
  <2> QED
    BY <2>1, <2>2, <2>3, <2>4 DEF ShapeHistory
<1> QED
  BY <1>2, <1>3, ShapeUnfold

THEOREM RecordShapeStep ==
    ASSUME Fault = "none", RecordVfsInvariant, RecordShape, [Next]_vars
    PROVE RecordShape'
<1>1. LogDomains
  BY DomainsFromVfs
<1>2. CASE UNCHANGED vars
  BY <1>2 DEF vars, vfsVars, RecordShape, LogLive, LogDurable, LogSynced, LogPending, SyncedRecords
<1>3. CASE Next
  <2>1. CASE Open
    BY <1>1, <2>1, OpenShape
  <2>2. CASE SyncCreate
    BY <1>1, <2>2, SyncCreateShape
  <2>3. CASE SyncCut
    BY <1>1, <2>3, SyncCutShape
  <2>4. CASE \E payload \in Payloads : AppendRecord(payload)
    BY <1>1, <2>4, AppendRecordShape
  <2>5. CASE SyncAppend
    BY <1>1, <2>5, SyncAppendShape
  <2>6. CASE Records
    BY <2>6, RecordsShape
  <2>7. CASE Clear
    BY <1>1, <2>7, ClearShapeStep
  <2>8. CASE SyncClear
    BY <1>1, <2>8, SyncClearShape
  <2>9. CASE SyncExisting
    BY <1>1, <2>9, SyncExistingShape
  <2>10. CASE Crash
    BY <1>1, <2>10, CrashShape
  <2> QED
    BY <1>3, <2>1, <2>2, <2>3, <2>4, <2>5, <2>6, <2>7, <2>8, <2>9, <2>10, PhaseValues
<1> QED
  BY <1>2, <1>3

\* The record log's inductive invariant: the Vfs facts, the phase shapes and the phase's range.
ShapeInvariant == RecordVfsInvariant /\ RecordShape /\ phase \in Phases

THEOREM ShapeAlways ==
    ASSUME Fault = "none"
    PROVE Spec => []ShapeInvariant
<1>1. Init => ShapeInvariant
  BY RecordVfsInit, RecordShapeInit, PhaseInit DEF ShapeInvariant
<1>2. ShapeInvariant /\ [Next]_vars => ShapeInvariant'
  BY RecordVfsStep, RecordShapeStep, PhaseStep DEF ShapeInvariant
<1> QED
  BY <1>1, <1>2, PTL DEF Spec

THEOREM TornTailAlways ==
    ASSUME Fault = "none"
    PROVE Spec => []TornTailState
<1>1. ShapeInvariant => TornTailState
  BY TornTailFromShape DEF ShapeInvariant
<1> QED
  BY <1>1, ShapeAlways, PTL

=============================================================================
