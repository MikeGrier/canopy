\* Copyright (c) Michael Grier.
---------------------- MODULE RecordLogClientTheorems ----------------------
(***************************************************************************)
(* The record log's client properties hold for every behavior of Spec     *)
(* without a seeded fault. Each property's step follows from the phase    *)
(* shape, which holds always.                                             *)
(***************************************************************************)
EXTENDS RecordLogShapeTheorems

THEOREM SubSeqPrefix ==
    ASSUME NEW S, NEW h \in Seq(S), NEW k \in 0..Len(h), NEW j \in 0..k
    PROVE Prefix(SubSeq(h, 1, j), SubSeq(h, 1, k))
<1> DEFINE g == SubSeq(h, 1, k)
<1>1. Len(h) \in Nat /\ j \in Nat /\ k \in Nat
  BY LenProperties
<1>2. g \in Seq(S) /\ Len(g) = k /\ \A i \in 1..k : g[i] = h[i]
  BY <1>1, SubSeqProperties
<1>3. SubSeq(h, 1, j) \in Seq(S) /\ Len(SubSeq(h, 1, j)) = j
  BY <1>1, SubSeqProperties
<1>4. SubSeq(g, 1, j) = SubSeq(h, 1, j)
  BY <1>1, <1>2, SubSeqAgree
<1> QED
  BY <1>1, <1>2, <1>3, <1>4 DEF Prefix, Vfs!Prefix

\* A crash leaves no file when none was synced, or a frame prefix no shorter than the synced one.
THEOREM CrashSurvivor ==
    ASSUME LogDomains, RecordShape, Crash
    PROVE \/ LogLive' = Vfs!Absent /\ LogSynced = Vfs!NoData
          \/ \E a \in 0..11 * Len(history) : \E n \in a..11 * Len(history) :
             \E tl \in BOOLEAN : \E lm \in Nat :
                /\ LogSynced.kind = "data" /\ LogSynced.value = FramePrefix(history, a)
                /\ LogSynced.tail \in BOOLEAN
                /\ LogLive' = Vfs!Entry("file", FramePrefix(history, n), tl, lm)
<1>1. ShapeHistory /\ (phase = "ready" \/ phase = "append") /\ history \in Seq(Payloads)
  BY ShapeUnfold DEF Crash, ShapeHistory
<1>2. LogLive' \in Vfs!CrashNodes(LogPath)
  BY CrashLog
<1>3. CASE phase = "ready" /\ ReadyAbsent
  BY <1>2, <1>3, ReadyCrashNode DEF ReadyAbsent
<1>4. CASE phase = "ready" /\ ReadyFile
  <2>1. LogLive' = LogLive
    BY <1>2, <1>4, ReadyCrashNode DEF ReadyFile
  <2>2. PICK n \in 0..11 * Len(history) : LogSynced.value = FramePrefix(history, n)
    BY <1>1, <1>4, PrefixesForm DEF ReadyFile
  <2>3. /\ LogLive = Vfs!Entry("file", FramePrefix(history, n), LogSynced.tail, LogSynced.limit)
        /\ LogSynced.kind = "data" /\ LogSynced.tail \in BOOLEAN /\ LogSynced.limit \in Nat
    BY <1>4, <2>2, EntryFacts DEF ReadyFile
  <2>4. n \in n..11 * Len(history)
    OBVIOUS
  <2> QED
    BY <2>1, <2>2, <2>3, <2>4
<1>5. CASE phase = "append"
  <2>1. AppendShape
    BY <1>5, ShapeUnfold
  <2>2. PICK a \in 0..11 * Len(history) : LogSynced.value = FramePrefix(history, a)
    BY <1>1, <2>1, PrefixesForm DEF AppendShape
  <2>3. /\ LogSynced = Vfs!Known(FramePrefix(history, a))
        /\ LogSynced.kind = "data" /\ LogSynced.tail \in BOOLEAN
    BY <2>1, <2>2, EntryFacts DEF AppendShape
  <2>4. \E n \in a..11 * Len(history) : \E tl \in BOOLEAN : \E lm \in Nat :
            (tl <=> lm # 0) /\ LogLive' = Vfs!Entry("file", FramePrefix(history, n), tl, lm)
    BY <1>1, <1>2, <2>1, <2>3, AppendCrashNode DEF AppendShape
  <2> QED
    BY <2>2, <2>3, <2>4
<1> QED
  BY <1>1, <1>3, <1>4, <1>5, ShapeUnfold

THEOREM CrashPrefixFromShape ==
    ASSUME Fault = "none", LogDomains, RecordShape, Crash
    PROVE CrashPrefixStep
<1> DEFINE h == history
<1>1. ShapeHistory /\ h \in Seq(Payloads) /\ Len(h) \in Nat
  BY ShapeUnfold, LenProperties DEF ShapeHistory
<1>2. Read(vfsLive'[LogPath]) = ReadData(LogLive', FALSE) /\ DurableRecords = ReadData(LogSynced, FALSE).records
  BY DEF Read, DurableRecords, LogLive, LogSynced
<1>3. /\ acknowledged \in Seq(Payloads) /\ Len(acknowledged) \in Nat
      /\ acknowledged = SubSeq(h, 1, Len(acknowledged)) /\ Len(acknowledged) <= SyncedRecords
  BY <1>1, LenProperties DEF ShapeHistory
<1>4. CASE LogLive' = Vfs!Absent /\ LogSynced = Vfs!NoData
  <2>1. ReadData(LogLive', FALSE) = EmptyRead /\ ReadData(LogSynced, FALSE) = EmptyRead
    BY <1>4, EntryFacts DEF ReadData
  <2>2. EmptyRead.records = <<>> /\ EmptyRead.status = "ok"
    BY DEF EmptyRead, Result
  <2>3. SyncedRecords = 0
    BY <1>4, EntryFacts DEF SyncedRecords
  <2>4. acknowledged = <<>> /\ Len(<<>>) = 0
    BY <1>3, <2>3, EmptySeq
  <2>5. ~RawTorn(LogLive')
    BY <1>4, EntryFacts DEF RawTorn
  <2>6. Prefix(<<>>, <<>>) /\ Prefix(<<>>, h)
    BY <2>4 DEF Prefix, Vfs!Prefix
  <2> QED
    BY <1>2, <2>1, <2>2, <2>4, <2>5, <2>6 DEF CrashPrefixStep, LogLive
<1>5. CASE \E a \in 0..11 * Len(h) : \E n \in a..11 * Len(h) : \E tl \in BOOLEAN : \E lm \in Nat :
              /\ LogSynced.kind = "data" /\ LogSynced.value = FramePrefix(h, a)
              /\ LogSynced.tail \in BOOLEAN
              /\ LogLive' = Vfs!Entry("file", FramePrefix(h, n), tl, lm)
  <2>1. PICK a \in 0..11 * Len(h) : \E n \in a..11 * Len(h) : \E tl \in BOOLEAN : \E lm \in Nat :
              /\ LogSynced.kind = "data" /\ LogSynced.value = FramePrefix(h, a)
              /\ LogSynced.tail \in BOOLEAN
              /\ LogLive' = Vfs!Entry("file", FramePrefix(h, n), tl, lm)
    BY <1>5
  <2>2. PICK n \in a..11 * Len(h) : \E tl \in BOOLEAN : \E lm \in Nat :
              /\ LogSynced.kind = "data" /\ LogSynced.value = FramePrefix(h, a)
              /\ LogSynced.tail \in BOOLEAN
              /\ LogLive' = Vfs!Entry("file", FramePrefix(h, n), tl, lm)
    BY <2>1
  <2>3. PICK tl \in BOOLEAN, lm \in Nat :
              /\ LogSynced.kind = "data" /\ LogSynced.value = FramePrefix(h, a)
              /\ LogSynced.tail \in BOOLEAN
              /\ LogLive' = Vfs!Entry("file", FramePrefix(h, n), tl, lm)
    BY <2>2
  <2> DEFINE j == a \div 11
             k == n \div 11
  <2>4. a \in Nat /\ n \in 0..11 * Len(h) /\ j \in 0..k /\ k \in 0..Len(h)
    BY <1>1
  <2>5. /\ Len(FramePrefix(h, a)) = a /\ FramePrefix(h, a) \in Prefixes(Frames(h))
        /\ Len(FramePrefix(h, n)) = n /\ FramePrefix(h, n) \in Prefixes(Frames(h))
    BY <1>1, <2>4, FramePrefixShape, PrefixesForm
  <2>6. /\ LogLive'.kind = "file" /\ LogLive'.value = FramePrefix(h, n)
        /\ LogLive'.tail = tl /\ LogLive'.limit = lm
    BY <2>3, EntryFacts
  <2>7. /\ ReadData(LogLive', FALSE).records = SubSeq(h, 1, k)
        /\ ReadData(LogLive', FALSE).status \in {"ok", "torn"}
        /\ (ReadData(LogLive', FALSE).status = "ok" <=> n % 11 = 0 /\ ~(tl /\ lm # 0))
    BY <1>1, <2>5, <2>6, ReadFramePrefix
  <2>8. ReadData(LogSynced, FALSE).records = SubSeq(h, 1, j)
    BY <1>1, <2>3, <2>5, ReadFramePrefix
  <2>9. SyncedRecords = j /\ Len(acknowledged) \in 0..k
    BY <1>3, <2>3, <2>4, <2>5 DEF SyncedRecords
  <2>10. /\ Prefix(SubSeq(h, 1, j), SubSeq(h, 1, k))
         /\ Prefix(SubSeq(h, 1, Len(acknowledged)), SubSeq(h, 1, k))
         /\ Prefix(SubSeq(h, 1, k), SubSeq(h, 1, Len(h)))
    BY <1>1, <2>4, <2>9, SubSeqPrefix
  <2>11. SubSeq(h, 1, Len(h)) = h
    BY <1>1, SubSeqWhole
  <2>12. RawTorn(LogLive') => ReadData(LogLive', FALSE).status = "torn"
    BY <1>1, <2>3, <2>5, <2>6, ReadTorn
  <2> QED
    BY <1>2, <1>3, <2>7, <2>8, <2>10, <2>11, <2>12 DEF CrashPrefixStep, LogLive
<1> QED
  BY <1>4, <1>5, CrashSurvivor

THEOREM OpenCutFromShape ==
    ASSUME Fault = "none", LogDomains, RecordShape
    PROVE OpenCutStep
<1> SUFFICES ASSUME Open, observed'.status = "torn"
             PROVE vfsLive'[LogPath] = Vfs!File(Vfs!Known(
                       IF observed'.cut = 0 THEN <<>> ELSE SubSeq(vfsLive[LogPath].value, 1, observed'.cut)))
  BY DEF OpenCutStep
<1>1. ShapeHistory /\ phase = "ready" /\ (ReadyAbsent \/ ReadyFile) /\ history \in Seq(Payloads)
  BY ShapeUnfold DEF Open, ShapeHistory
<1>2. observed' = Current /\ Current = ReadData(LogLive, FALSE)
  BY DEF Open, Current, Read, LogLive
<1>3. ReadyFile
  <2>1. ReadyAbsent => Current.status = "ok"
    <3>1. Vfs!Absent.kind = "absent" /\ EmptyRead.status = "ok"
      BY DEF Vfs!Absent, Vfs!Entry, EmptyRead, Result
    <3> QED
      BY <1>2, <3>1 DEF ReadyAbsent, ReadData, LogLive
  <2> QED
    BY <1>1, <1>2, <2>1
<1>4. /\ LogLive # Vfs!Absent /\ LogLive.kind = "file"
      /\ LogLive.value \in Prefixes(Frames(history)) /\ LogLive.tail \in BOOLEAN
  BY <1>3, EntryFacts DEF ReadyFile
<1>5. PICK n \in 0..11 * Len(history) : LogLive.value = FramePrefix(history, n)
  BY <1>1, <1>4, PrefixesForm
<1>6. Len(LogLive.value) = n /\ n \in Nat /\ Current.cut \in 0..n
  <2>1. Len(FramePrefix(history, n)) = n /\ Len(history) \in Nat
    BY <1>1, FramePrefixShape, LenProperties
  <2>2. ReadData(LogLive, FALSE).cut =
            IF Len(LogLive.value) % 11 = 0 THEN Len(LogLive.value) ELSE 11 * (Len(LogLive.value) \div 11)
    BY <1>1, <1>4, ReadFramePrefix
  <2> QED
    BY <1>2, <1>5, <2>1, <2>2
<1>7. Vfs!Truncate(LogPath, Current.cut)
  BY <1>2, <1>4 DEF Open, LogLive
<1>8. LogPath \in LogPaths
  BY LogPathFacts
<1> QED
  BY <1>2, <1>6, <1>7, <1>8 DEF Vfs!Truncate, LogDomains, LogLive

THEOREM SyncCutFromShape ==
    ASSUME LogDomains, RecordShape
    PROVE SyncCutStep
<1> SUFFICES ASSUME SyncCut PROVE vfsSynced'[LogPath] = Vfs!Known(vfsLive'[LogPath].value)
  BY DEF SyncCutStep
<1>1. CutShape
  BY ShapeUnfold DEF SyncCut
<1>2. vfsLive' = vfsLive /\ vfsSynced'[LogPath] = Vfs!Data(LogLive)
  BY SyncLog DEF SyncCut
<1>3. /\ Vfs!File(Vfs!Known(Frames(history))).value = Frames(history)
      /\ Vfs!Data(Vfs!File(Vfs!Known(Frames(history)))) = Vfs!Known(Frames(history))
  BY DataOfKnownFile DEF Vfs!File, Vfs!Known, Vfs!Entry
<1> QED
  BY <1>1, <1>2, <1>3 DEF CutShape, LogLive

THEOREM SyncCreateFromShape ==
    ASSUME LogDomains, RecordShape
    PROVE SyncCreateStep
<1> SUFFICES ASSUME SyncCreate
             PROVE /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(<<>>))
                   /\ vfsDurable'[LogPath] = vfsLive'[LogPath]
                   /\ vfsSame'[LogPath]
  BY DEF SyncCreateStep
<1>1. CreateShape
  BY ShapeUnfold DEF SyncCreate
<1>2. vfsLive' = vfsLive /\ vfsDurable'[LogPath] = LogLive /\ vfsSame'[LogPath] = TRUE
  BY SyncLog DEF SyncCreate
<1> QED
  BY <1>1, <1>2 DEF CreateShape, LogLive

THEOREM SyncClearFromShape ==
    ASSUME LogDomains, RecordShape
    PROVE SyncClearStep
<1> SUFFICES ASSUME SyncClear
             PROVE /\ vfsLive'[LogPath] = Vfs!File(Vfs!Known(<<>>))
                   /\ vfsSynced'[LogPath] = Vfs!Known(<<>>)
                   /\ vfsDurable'[LogPath] = vfsLive'[LogPath]
                   /\ acknowledged' = <<>>
  BY DEF SyncClearStep
<1>1. ClearShape
  BY ShapeUnfold DEF SyncClear
<1>2. vfsLive' = vfsLive /\ vfsSynced'[LogPath] = Vfs!Data(LogLive) /\ vfsDurable'[LogPath] = LogLive
  BY SyncLog DEF SyncClear
<1> QED
  BY <1>1, <1>2, DataOfKnownFile DEF ClearShape, LogLive, SyncClear

THEOREM CrashPrefixHolds ==
    ASSUME Fault = "none"
    PROVE Spec => CrashPrefix
<1>1. ShapeInvariant => (Crash => CrashPrefixStep)
  BY CrashPrefixFromShape, DomainsFromVfs DEF ShapeInvariant
<1> QED
  BY <1>1, ShapeAlways, PTL DEF CrashPrefix

THEOREM TornTailRecognizedHolds ==
    ASSUME Fault = "none"
    PROVE Spec => TornTailRecognized
  BY TornTailAlways DEF TornTailRecognized, TornTailState

THEOREM OpenCutsTornHolds ==
    ASSUME Fault = "none"
    PROVE Spec => OpenCutsTorn
<1>1. ShapeInvariant => OpenCutStep /\ SyncCutStep
  BY OpenCutFromShape, SyncCutFromShape, DomainsFromVfs DEF ShapeInvariant
<1> QED
  BY <1>1, ShapeAlways, PTL DEF OpenCutsTorn

THEOREM OpenNamesFileHolds ==
    ASSUME Fault = "none"
    PROVE Spec => OpenNamesFile
<1>1. ShapeInvariant => SyncCreateStep
  BY SyncCreateFromShape, DomainsFromVfs DEF ShapeInvariant
<1> QED
  BY <1>1, ShapeAlways, PTL DEF OpenNamesFile, SyncCreateStep

THEOREM ClearDurableHolds ==
    ASSUME Fault = "none"
    PROVE Spec => ClearDurable
<1>1. ShapeInvariant => SyncClearStep
  BY SyncClearFromShape, DomainsFromVfs DEF ShapeInvariant
<1> QED
  BY <1>1, ShapeAlways, PTL DEF ClearDurable, SyncClearStep

=============================================================================
