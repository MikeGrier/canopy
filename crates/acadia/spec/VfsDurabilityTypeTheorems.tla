\* Copyright (c) Michael Grier.
--------------------- MODULE VfsDurabilityTypeTheorems ---------------------
(***************************************************************************)
(* The proof typing invariant: every path's state has the shape the        *)
(* durability proofs read, and a staging file is recorded only where no    *)
(* durable entry is. NodeShape follows from it, so it holds always too.   *)
(***************************************************************************)
EXTENDS VfsDurabilityCrashTheorems, SequenceTheorems

\* Audience: internal. A staging file stands only where the durable tree has no entry.
StagingWhereAbsent == \A p \in Paths : staging[p].kind = "data" => durable[p] = Absent

TypeInvariant == ProofTypes /\ StagingWhereAbsent

StateDomains == DOMAIN live = Paths /\ DOMAIN durable = Paths /\ DOMAIN synced = Paths /\
    DOMAIN pending = Paths /\ DOMAIN same = Paths /\ DOMAIN staging = Paths

PendingKinds == {"none", "write", "append", "rename", "rename-write", "remove", "publish"}

TypesAt(q) ==
    /\ NodeTyped(live[q]) /\ NodeTyped(durable[q])
    /\ DataTyped(synced[q]) /\ DataTyped(staging[q])
    /\ pending[q] \in PendingKinds /\ same[q] \in BOOLEAN
    /\ (staging[q].kind = "data" => durable[q] = Absent)

TypedState == StateDomains /\ \A q \in Paths : TypesAt(q)

THEOREM TypeInvariantUnfold == TypeInvariant <=> TypedState
  BY DEF TypeInvariant, ProofTypes, StagingWhereAbsent, TypedState, StateDomains, TypesAt, PendingKinds

THEOREM EntryTyped ==
    ASSUME NEW value \in Seq(STRING), Len(value) <= MaxLen, NEW tail \in BOOLEAN, NEW limit \in 0..MaxLen
    PROVE NodeTyped(Entry("file", value, tail, limit)) /\ DataTyped(Entry("data", value, tail, limit))
  BY DEF NodeTyped, DataTyped, TypedFields, Entry

THEOREM BasicTyped == NodeTyped(Absent) /\ NodeTyped(Directory) /\ DataTyped(NoData)
  BY DEF NodeTyped, DataTyped

THEOREM NodeFields ==
    ASSUME NEW n, NodeTyped(n)
    PROVE n.value \in Seq(STRING) /\ Len(n.value) <= MaxLen /\ n.tail \in BOOLEAN /\ n.limit \in 0..MaxLen /\
        n.kind \in {"absent", "dir", "file"}
  BY EmptySeq, MaxLenBounds DEF NodeTyped, TypedFields, Absent, Directory, Entry

THEOREM DataFields ==
    ASSUME NEW d, DataTyped(d)
    PROVE d.value \in Seq(STRING) /\ Len(d.value) <= MaxLen /\ d.tail \in BOOLEAN /\ d.limit \in 0..MaxLen /\
        d.kind \in {"none", "data"}
  BY EmptySeq, MaxLenBounds DEF DataTyped, TypedFields, NoData, Entry

THEOREM DataOfNode ==
    ASSUME NEW n, NodeTyped(n)
    PROVE DataTyped(Data(n))
<1>1. n.value \in Seq(STRING) /\ Len(n.value) <= MaxLen /\ n.tail \in BOOLEAN /\ n.limit \in 0..MaxLen
  BY NodeFields
<1>2. DataTyped(Entry("data", n.value, n.tail, n.limit))
  BY <1>1, EntryTyped
<1> QED
  BY <1>2, BasicTyped DEF Data

THEOREM FileOfData ==
    ASSUME NEW d, DataTyped(d)
    PROVE NodeTyped(File(d))
<1>1. d.value \in Seq(STRING) /\ Len(d.value) <= MaxLen /\ d.tail \in BOOLEAN /\ d.limit \in 0..MaxLen
  BY DataFields
<1> QED
  BY <1>1, EntryTyped DEF File

THEOREM KnownTyped ==
    ASSUME NEW v \in Seq(STRING), Len(v) <= MaxLen
    PROVE DataTyped(Known(v)) /\ NodeTyped(File(Known(v)))
<1>1. DataTyped(Known(v))
  BY EntryTyped, MaxLenBounds DEF Known
<1> QED
  BY <1>1, FileOfData

THEOREM TornTyped ==
    ASSUME NEW v \in Seq(STRING), Len(v) <= MaxLen, NEW n \in 0..MaxLen
    PROVE DataTyped(TornData(v, n)) /\ NodeTyped(File(TornData(v, n)))
<1>1. DataTyped(TornData(v, n))
  BY EntryTyped DEF TornData
<1> QED
  BY <1>1, FileOfData

THEOREM UnknownTyped == DataTyped(Unknown) /\ NodeTyped(File(Unknown))
<1>1. <<>> \in Seq(STRING) /\ Len(<<>>) <= MaxLen /\ MaxLen \in 0..MaxLen
  BY EmptySeq, MaxLenBounds
<1> QED
  BY <1>1, TornTyped DEF Unknown

THEOREM ValueTyped ==
    ASSUME NEW v \in Values
    PROVE v \in Seq(STRING) /\ Len(v) <= MaxLen /\ DataTyped(Known(v)) /\ NodeTyped(File(Known(v)))
  BY ValuesAreStrings, MaxLenBounds, KnownTyped

THEOREM NodeSelfShape ==
    ASSUME NEW n, NodeTyped(n), n.kind = "file"
    PROVE n = File(Data(n))
  BY DEF NodeTyped, File, Data, Entry, Absent, Directory

THEOREM DataSelfShape ==
    ASSUME NEW d, DataTyped(d), d.kind = "data"
    PROVE Data(File(d)) = d
  BY DEF DataTyped, File, Data, Entry, NoData

THEOREM ShapeFromTypes == TypeInvariant => NodeShape
<1> SUFFICES ASSUME TypeInvariant, NEW p \in Paths PROVE NodeShapeAt(p)
  BY DEF NodeShape
<1>1. TypesAt(p)
  BY TypeInvariantUnfold DEF TypedState
<1> QED
  BY <1>1, NodeSelfShape, DataSelfShape DEF TypesAt, NodeShapeAt

THEOREM PrefixLen ==
    ASSUME NEW a \in Seq(STRING), NEW b \in Seq(STRING), Prefix(a, b)
    PROVE Len(a) <= Len(b)
<1>1. Len(a) \in Nat /\ Len(b) \in Nat
  BY LenProperties
<1> QED
  BY <1>1 DEF Prefix

THEOREM CrashSuffixBound ==
    ASSUME NEW q \in Paths, TypesAt(q), synced[q].kind = "data", live[q].kind = "file"
    PROVE /\ CrashPrefix(q) = synced[q].value
          /\ CrashSuffix(q) \in Nat /\ CrashSuffix(q) <= Len(live[q].value)
          /\ (Prefix(synced[q].value, live[q].value) =>
                CrashSuffix(q) = Len(live[q].value) - Len(synced[q].value))
          /\ (CrashSuffix(q) > 0 => Len(synced[q].value) + CrashSuffix(q) <= Len(live[q].value))
<1> DEFINE pre == synced[q].value
           v == live[q].value
<1>1. pre \in Seq(STRING) /\ v \in Seq(STRING)
  BY NodeFields, DataFields DEF TypesAt
<1>2. CrashPrefix(q) = pre
  BY DEF CrashPrefix
<1>3. Len(pre) \in Nat /\ Len(v) \in Nat
  BY <1>1, LenProperties
<1>4. CASE Prefix(pre, v)
  <2>1. Len(pre) <= Len(v)
    BY <1>1, <1>4, PrefixLen
  <2> QED
    BY <1>2, <1>3, <1>4, <2>1 DEF CrashSuffix
<1>5. CASE ~Prefix(pre, v)
  BY <1>2, <1>3, <1>5 DEF CrashSuffix
<1> QED
  BY <1>4, <1>5

THEOREM CrashExtraTyped ==
    ASSUME NEW q \in Paths, TypesAt(q), synced[q].kind = "data", live[q].kind = "file",
           NEW k \in 0..CrashSuffix(q)
    PROVE LET extra == IF k = 0 THEN <<>>
                       ELSE SubSeq(live[q].value, Len(synced[q].value) + 1, Len(synced[q].value) + k)
          IN extra \in Seq(STRING) /\ Len(synced[q].value) + Len(extra) <= MaxLen
<1> DEFINE pre == synced[q].value
           v == live[q].value
<1>1. pre \in Seq(STRING) /\ v \in Seq(STRING) /\ Len(pre) <= MaxLen /\ Len(v) <= MaxLen
  BY NodeFields, DataFields DEF TypesAt
<1>2. Len(pre) \in Nat /\ Len(v) \in Nat /\ MaxLen \in Nat
  BY <1>1, LenProperties, MaxLenBounds
<1>3. CrashSuffix(q) \in Nat /\ (CrashSuffix(q) > 0 => Len(pre) + CrashSuffix(q) <= Len(v))
  BY CrashSuffixBound
<1>4. CASE k = 0
  BY <1>1, <1>2, <1>4, EmptySeq
<1>5. CASE k # 0
  <2>1. \A i \in Len(pre) + 1 .. Len(pre) + k : v[i] \in STRING
    <3> SUFFICES ASSUME NEW i \in Len(pre) + 1 .. Len(pre) + k PROVE v[i] \in STRING
      OBVIOUS
    <3>1. i \in 1..Len(v)
      BY <1>2, <1>3, <1>5
    <3> QED
      BY <1>1, <3>1, ElementOfSeq
  <2>2. SubSeq(v, Len(pre) + 1, Len(pre) + k) \in Seq(STRING) /\
        Len(SubSeq(v, Len(pre) + 1, Len(pre) + k)) = k
    BY <1>2, <1>3, <1>5, <2>1, SubSeqProperties
  <2> QED
    BY <1>1, <1>2, <1>3, <1>5, <2>2
<1> QED
  BY <1>4, <1>5

THEOREM CrashTailsTyped ==
    ASSUME NEW q \in Paths, TypesAt(q)
    PROVE \A n \in CrashTails(q) : NodeTyped(n)
<1> SUFFICES ASSUME synced[q].kind = "data", live[q].kind = "file", pending[q] = "append"
             PROVE \A n \in CrashTails(q) : NodeTyped(n)
  BY DEF CrashTails
<1> DEFINE pre == synced[q].value
           v == live[q].value
<1>1. pre \in Seq(STRING) /\ v \in Seq(STRING) /\ Len(pre) <= MaxLen /\ live[q].limit \in 0..MaxLen /\
      Len(v) <= MaxLen
  BY NodeFields, DataFields DEF TypesAt
<1>2. CrashPrefix(q) = pre /\ CrashSuffix(q) \in Nat /\ CrashSuffix(q) <= Len(v)
  BY CrashSuffixBound
<1>3. Len(pre) \in Nat /\ Len(v) \in Nat /\ MaxLen \in Nat
  BY <1>1, LenProperties, MaxLenBounds DEF TypesAt
<1>4. \A k \in 0..CrashSuffix(q) :
        LET extra == IF k = 0 THEN <<>> ELSE SubSeq(v, Len(pre) + 1, Len(pre) + k)
        IN extra \in Seq(STRING) /\ Len(pre) + Len(extra) <= MaxLen
  BY CrashExtraTyped
<1>5. CrashTailLimit(q) \in 0..MaxLen
  BY <1>1, <1>2, <1>3 DEF CrashTailLimit
<1>6. \A extra \in Seq(STRING) : Len(pre) + Len(extra) <= MaxLen => NodeTyped(File(Known(pre \o extra)))
  BY <1>1, ConcatProperties, KnownTyped
<1>7. NodeTyped(File(TornData(pre, CrashTailLimit(q))))
  BY <1>1, <1>5, TornTyped
<1> QED
  BY <1>2, <1>4, <1>6, <1>7 DEF CrashTails

THEOREM CrashNodesTyped ==
    ASSUME NEW q \in Paths, TypesAt(q)
    PROVE \A n \in CrashNodes(q) : NodeTyped(n)
<1>1. NodeTyped(live[q]) /\ NodeTyped(durable[q]) /\ DataTyped(synced[q]) /\ DataTyped(staging[q])
  BY DEF TypesAt
<1>2. NodeTyped(File(synced[q])) /\ NodeTyped(File(staging[q]))
  BY <1>1, FileOfData
<1>3. NodeTyped(File(Known(<<>>)))
  BY EmptySeq, MaxLenBounds, KnownTyped
<1>4. \A n \in CrashTails(q) : NodeTyped(n)
  BY CrashTailsTyped
<1>5. \A n \in CrashPendingNodes(q) : NodeTyped(n)
  BY <1>2, <1>3, <1>4, UnknownTyped DEF CrashPendingNodes
<1> QED
  BY <1>1, <1>2, <1>5 DEF CrashNodes

THEOREM SourceInPaths ==
    ASSUME NEW move \in AvailableMoves, NEW q, Placed(move, q)
    PROVE SourceOf(move, q) \in move.pairs /\ SourceOf(move, q).old \in Paths
  BY DEF Placed, SourceOf, AvailableMoves

THEOREM CrashTypes == TypedState /\ Crash => TypedState'
<1> SUFFICES ASSUME TypedState, Crash PROVE TypedState'
  OBVIOUS
<1>1. DOMAIN live' = Paths /\ \A q \in Paths : live'[q] \in CrashNodes(q)
  BY CrashMembers
<1>2. durable' = live' /\ synced' = [q \in Paths |-> Data(live'[q])] /\
      same' = [q \in Paths |-> live'[q] # Absent] /\ pending' = NoPending /\ staging' = NoStaging
  BY DEF Crash
<1>3. \A q \in Paths : NodeTyped(live'[q])
  BY <1>1, CrashNodesTyped DEF TypedState
<1>4. \A q \in Paths : DataTyped(Data(live'[q]))
  BY <1>3, DataOfNode
<1>5. NoData.kind # "data"
  BY DEF NoData, Entry
<1> QED
  BY <1>1, <1>2, <1>3, <1>4, <1>5, BasicTyped DEF TypedState, StateDomains, TypesAt, NoPending,
     NoStaging, PendingKinds

THEOREM NewNameTypes ==
    ASSUME TypedState, NEW p \in Paths, NEW node, NodeTyped(node), NewName(p, node)
    PROVE TypedState'
  BY BasicTyped DEF TypedState, StateDomains, TypesAt, NewName, PendingKinds

THEOREM CreateDirAllTypes ==
    ASSUME TypedState, NEW p \in Paths, CreateDirAll(p)
    PROVE TypedState'
  BY BasicTyped DEF TypedState, StateDomains, TypesAt, CreateDirAll, PendingKinds

THEOREM WriteTypes ==
    ASSUME TypedState, NEW p \in Paths, NEW value \in Values, Write(p, value)
    PROVE TypedState'
<1>1. NodeTyped(File(Known(value)))
  BY ValueTyped
<1> QED
  BY <1>1, BasicTyped DEF TypedState, StateDomains, TypesAt, Write, PendingKinds

THEOREM PublishTypes ==
    ASSUME TypedState, Control = "none", NEW p \in Paths, NEW value \in Values, PublishNew(p, value)
    PROVE TypedState'
<1>1. NodeTyped(File(Known(value))) /\ DataTyped(Known(value))
  BY ValueTyped
<1>2. \A q \in StagingCandidates(p) : durable[q] = Absent
  BY DEF StagingCandidates
<1> QED
  BY <1>1, <1>2, BasicTyped DEF TypedState, StateDomains, TypesAt, PublishNew, PendingKinds

\* A new file body is typed when it is either a known value from Values or a torn typed prefix.
THEOREM ResultTyped ==
    ASSUME NEW result, NEW old \in Seq(STRING), Len(old) <= MaxLen,
           result = TornData(old, MaxLen) \/ result = Known(result.value),
           result.tail \/ result.value \in Values
    PROVE NodeTyped(File(result))
<1>1. CASE result = TornData(old, MaxLen)
  <2>1. MaxLen \in 0..MaxLen
    BY MaxLenBounds
  <2> QED
    BY <1>1, <2>1, TornTyped
<1>2. CASE result # TornData(old, MaxLen)
  <2>1. result = Known(result.value) /\ ~result.tail
    BY <1>2 DEF Known, Entry
  <2>2. result.value \in Values
    BY <2>1
  <2> QED
    BY <2>1, <2>2, ValueTyped
<1> QED
  BY <1>1, <1>2

THEOREM AppendTypes ==
    ASSUME TypedState, NEW p \in Paths, NEW suffix \in Values, AppendFile(p, suffix)
    PROVE TypedState'
<1> DEFINE old == IF live[p] = Absent THEN <<>> ELSE live[p].value
           result == IF live[p].tail THEN TornData(old, MaxLen) ELSE Known(old \o suffix)
<1>1. old \in Seq(STRING) /\ Len(old) <= MaxLen
  BY EmptySeq, MaxLenBounds, NodeFields DEF TypedState, TypesAt
<1>2. result.tail \/ result.value \in Values
  BY DEF AppendFile
<1>3. result = TornData(old, MaxLen) \/ result = Known(result.value)
  BY DEF Known, TornData, Entry
<1>4. NodeTyped(File(result))
  BY <1>1, <1>2, <1>3, ResultTyped
<1>5. live' = [live EXCEPT ![p] = File(result)]
  BY DEF AppendFile
<1> QED
  BY <1>4, <1>5, BasicTyped DEF TypedState, StateDomains, TypesAt, AppendFile, PendingKinds

THEOREM TruncateTypes ==
    ASSUME TypedState, NEW p \in Paths, NEW len \in 0..MaxLen, Truncate(p, len)
    PROVE TypedState'
<1> DEFINE old == live[p].value
           result == IF len = 0 THEN Known(<<>>)
                     ELSE IF len <= Len(old) THEN Known(SubSeq(old, 1, len))
                     ELSE IF live[p].tail THEN TornData(old, MaxLen)
                     ELSE Known(old \o Zeros(len - Len(old)))
<1>1. old \in Seq(STRING) /\ Len(old) <= MaxLen
  BY NodeFields DEF TypedState, TypesAt
<1>2. result.tail \/ result.value \in Values
  BY DEF Truncate
<1>3. result = TornData(old, MaxLen) \/ result = Known(result.value)
  BY DEF Known, TornData, Entry
<1>4. NodeTyped(File(result))
  BY <1>1, <1>2, <1>3, ResultTyped
<1>5. live' = [live EXCEPT ![p] = File(result)]
  BY DEF Truncate
<1> QED
  BY <1>4, <1>5 DEF TypedState, StateDomains, TypesAt, Truncate, PendingKinds

THEOREM CopyTypes ==
    ASSUME TypedState, NEW from \in Paths, NEW to \in Paths, Copy(from, to)
    PROVE TypedState'
  BY BasicTyped DEF TypedState, StateDomains, TypesAt, Copy, PendingKinds

THEOREM RemoveTypes ==
    ASSUME TypedState, NEW p \in Paths, RemoveFile(p) \/ RemoveDir(p) \/ RemoveTree(p)
    PROVE TypedState'
  BY BasicTyped DEF TypedState, StateDomains, TypesAt, RemoveFile, RemoveDir, RemoveTree, PendingKinds

THEOREM SyncFileTypes ==
    ASSUME TypedState, Control = "none", NEW p \in Paths, SyncFile(p)
    PROVE TypedState'
<1>1. DataTyped(Data(live[p])) /\ NodeTyped(File(Data(live[p])))
  BY DataOfNode, FileOfData DEF TypedState, TypesAt
<1>2. durable[p].kind = "file" => staging[p].kind # "data"
  BY DEF TypedState, TypesAt, Absent, Entry
<1>3. NoData.kind # "data"
  BY DEF NoData, Entry
<1> QED
  BY <1>1, <1>2, <1>3, BasicTyped DEF TypedState, StateDomains, TypesAt, SyncFile, PendingKinds

THEOREM SyncDirTypes ==
    ASSUME TypedState, Control = "none", NEW p \in Paths, SyncDir(p)
    PROVE TypedState'
<1>1. \A q \in Paths : NodeTyped(File(IF synced[q].kind = "data" THEN synced[q] ELSE Unknown))
  BY FileOfData, UnknownTyped DEF TypedState, TypesAt
<1>2. NoData.kind # "data"
  BY DEF NoData, Entry
<1> QED
  BY <1>1, <1>2, BasicTyped DEF TypedState, StateDomains, TypesAt, SyncDir, PendingKinds

THEOREM MoveTypes ==
    ASSUME TypedState, Control = "none", NEW move \in AvailableMoves, Move(move)
    PROVE TypedState'
<1>1. \A q \in Paths : Placed(move, q) => SourceOf(move, q).old \in Paths
  BY SourceInPaths
<1>2. NoData.kind # "data" /\ File(Unknown).kind = "file" /\ Absent.kind = "absent"
  BY DEF NoData, File, Absent, Entry
<1>3. NodeTyped(File(Unknown))
  BY UnknownTyped
<1>4. StateDomains'
  BY DEF TypedState, StateDomains, Move
<1> SUFFICES ASSUME NEW q \in Paths PROVE TypesAt(q)'
  BY <1>4 DEF TypedState
<1>5. CASE Placed(move, q)
  <2> DEFINE old == SourceOf(move, q).old
  <2>1. old \in Paths
    BY <1>1, <1>5
  <2>2. TypesAt(old) /\ TypesAt(q)
    BY <2>1 DEF TypedState
  <2> QED
    BY <1>2, <1>3, <1>5, <2>1, <2>2, BasicTyped DEF TypesAt, Move, PendingKinds
<1>6. CASE ~Placed(move, q)
  <2>1. TypesAt(q)
    BY DEF TypedState
  <2> QED
    BY <1>2, <1>3, <1>6, <2>1, BasicTyped DEF TypesAt, Move, PendingKinds
<1> QED
  BY <1>5, <1>6

THEOREM LiveNotAbsent ==
    ASSUME NEW n, NodeTyped(n), n # Absent
    PROVE n.kind \in {"file", "dir"}
  BY DEF NodeTyped, Absent, Directory, Entry

THEOREM MoveSource ==
    ASSUME TypedState, Control = "none", NEW move \in AvailableMoves, Move(move), NEW q \in Paths,
           Placed(move, q)
    PROVE LET old == SourceOf(move, q).old
          IN /\ old \in Paths /\ live[old].kind \in {"file", "dir"}
             /\ ~Moved(move, q) /\ live'[q] = live[old] /\ synced'[q] = synced[old]
             /\ pending'[q] = IF pending[old] \in {"write", "rename-write"} THEN "rename-write" ELSE "rename"
             /\ same'[q] = (q # move.to /\ durable[old] # Absent /\ same[old])
             /\ (same'[q] => durable'[q] = durable[old])
<1> DEFINE old == SourceOf(move, q).old
<1>1. SourceOf(move, q) \in move.pairs /\ old \in Paths
  BY SourceInPaths
<1>2. old \in Below(move.from)
  BY <1>1, MovesTakeSubtree
<1>3. live[old] # Absent
  BY <1>1, <1>2 DEF Move
<1>4. live[old].kind \in {"file", "dir"}
  BY <1>1, <1>3, LiveNotAbsent DEF TypedState, TypesAt
<1>5. ~Moved(move, q)
  <2>1. move \in Moves
    BY DEF AvailableMoves
  <2> QED
    BY <2>1, MovesKeepSourcesApart DEF Moved, Placed
<1> QED
  BY <1>1, <1>4, <1>5 DEF Move

SyncFactsAt(q) == UnsyncedLiveKnown(q) /\ UnsyncedDurableTorn(q) /\ SyncedDurableData(q)

THEOREM SyncFactsUnfold == RecordedSyncFacts <=> \A q \in Paths : SyncFactsAt(q)
  BY DEF RecordedSyncFacts, SyncFactsAt

THEOREM UnknownTorn == File(Unknown).tail /\ File(Unknown).kind = "file"
  BY DEF File, Unknown, TornData, Entry

THEOREM SyncFactsCrash ==
    ASSUME TypedState, Crash, NEW q \in Paths
    PROVE SyncFactsAt(q)'
<1>1. live'[q] \in CrashNodes(q) /\ durable' = live' /\ pending' = NoPending
  BY CrashMembers DEF Crash
<1>2. NodeTyped(live'[q])
  BY <1>1, CrashNodesTyped DEF TypedState
<1>3. synced'[q] = Data(live'[q])
  BY DEF Crash
<1>4. live'[q].kind = "file" => live'[q] = File(Data(live'[q])) /\ Data(live'[q]).kind = "data"
  BY <1>2, NodeSelfShape DEF Data, Entry
<1> QED
  BY <1>1, <1>3, <1>4 DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData

THEOREM SyncFactsSyncFile ==
    ASSUME TypedState, Control = "none", RecordedSyncFacts, NEW p \in Paths, SyncFile(p), NEW q \in Paths
    PROVE SyncFactsAt(q)'
<1>1. CASE q = p
  <2>1. live[p].kind = "file" /\ live' = live
    BY DEF SyncFile
  <2>2. live[p] = File(Data(live[p])) /\ Data(live[p]).kind = "data"
    BY <2>1, NodeSelfShape DEF TypedState, TypesAt, Data, Entry
  <2>3. synced'[p] = Data(live[p])
    BY DEF SyncFile, TypedState, StateDomains
  <2>4. same'[p] /\ durable'[p].kind = "file" => durable'[p] = File(Data(live[p]))
    BY <2>2 DEF SyncFile, TypedState, StateDomains
  <2> QED
    BY <1>1, <2>1, <2>2, <2>3, <2>4 DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData
<1>2. CASE q # p
  <2>1. live'[q] = live[q] /\ synced'[q] = synced[q] /\ pending'[q] = pending[q] /\ same'[q] = same[q] /\
        (durable'[q] = durable[q] \/ durable'[q] = Absent)
    BY <1>2 DEF SyncFile, TypedState, StateDomains
  <2>2. SyncFactsAt(q)
    BY SyncFactsUnfold
  <2> QED
    BY <2>1, <2>2 DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData, Absent, Entry
<1> QED
  BY <1>1, <1>2

THEOREM SyncFactsSyncDir ==
    ASSUME TypedState, RecordedSyncFacts, NEW p \in Paths, SyncDir(p), NEW q \in Paths
    PROVE SyncFactsAt(q)'
<1>0. SyncFactsAt(q)
  BY SyncFactsUnfold
<1>1. live'[q] = live[q]
  BY DEF SyncDir
<1>2. CASE q = p /\ Parent(p) = 0
  BY <1>1, <1>2 DEF SyncDir, SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData,
     Directory, Entry
<1>3. CASE ~(q = p /\ Parent(p) = 0) /\ Parent(q) = p
  <2>1. CASE live[q] = Absent
    BY <1>1, <1>3, <2>1 DEF SyncDir, SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData,
       Absent, Entry
  <2>2. CASE live[q].kind = "file"
    <3>1. durable'[q] = File(IF synced[q].kind = "data" THEN synced[q] ELSE Unknown) /\
          synced'[q] = synced[q] /\ pending'[q] = pending[q]
      BY <1>3, <2>2 DEF SyncDir, Absent, Entry
    <3> QED
      BY <1>0, <1>1, <2>2, <3>1, UnknownTorn DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn,
         SyncedDurableData
  <2>3. CASE live[q] # Absent /\ live[q].kind # "file"
    BY <1>1, <1>3, <2>3 DEF SyncDir, SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData,
       Directory, Entry
  <2> QED
    BY <2>1, <2>2, <2>3
<1>4. CASE ~(q = p /\ Parent(p) = 0) /\ Parent(q) # p
  <2>1. synced'[q] = synced[q] /\ pending'[q] = pending[q] /\ same'[q] = same[q] /\
        (durable'[q] = durable[q] \/ durable'[q] = Absent)
    BY <1>4 DEF SyncDir
  <2> QED
    BY <1>0, <1>1, <2>1 DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData,
       Absent, Entry
<1> QED
  BY <1>2, <1>3, <1>4

THEOREM SyncFactsMove ==
    ASSUME TypedState, Control = "none", RecordedSyncFacts, NEW move \in AvailableMoves, Move(move),
           NEW q \in Paths
    PROVE SyncFactsAt(q)'
<1>0. SyncFactsAt(q)
  BY SyncFactsUnfold
<1>1. CASE Moved(move, q)
  <2>1. live'[q] = Absent /\ same'[q] = same[q] /\
        (IF live[q].kind = "file" /\ durable[q].kind = "file"
         THEN durable'[q] = File(Unknown) /\ synced'[q] = NoData
         ELSE durable'[q] = durable[q] /\ synced'[q] = synced[q])
    <3>1. ~Placed(move, q)
      <4>1. move \in Moves
        BY DEF AvailableMoves
      <4> QED
        BY <1>1, <4>1, MovesKeepSourcesApart DEF Moved, Placed
    <3> QED
      BY <1>1, <3>1 DEF Move
  <2> QED
    BY <1>0, <2>1, UnknownTorn DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData,
       Absent, NoData, Entry
<1>2. CASE Placed(move, q)
  <2> DEFINE old == SourceOf(move, q).old
  <2>1. old \in Paths /\ live'[q] = live[old] /\ synced'[q] = synced[old] /\
        pending'[q] = (IF pending[old] \in {"write", "rename-write"} THEN "rename-write" ELSE "rename") /\
        same'[q] = (q # move.to /\ durable[old] # Absent /\ same[old]) /\
        (same'[q] => durable'[q] = durable[old])
    BY <1>2, MoveSource
  <2>2. SyncFactsAt(old)
    BY <2>1, SyncFactsUnfold
  <2> QED
    BY <2>1, <2>2 DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData
<1>3. CASE ~Moved(move, q) /\ ~Placed(move, q)
  BY <1>0, <1>3 DEF Move, SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData
<1> QED
  BY <1>1, <1>2, <1>3

THEOREM SyncFactsAppend ==
    ASSUME TypedState, RecordedSyncFacts, NEW p \in Paths, NEW suffix \in Values, AppendFile(p, suffix),
           NEW q \in Paths
    PROVE SyncFactsAt(q)'
<1>0. SyncFactsAt(q)
  BY SyncFactsUnfold
<1>1. CASE q = p
  <2> DEFINE old == IF live[p] = Absent THEN <<>> ELSE live[p].value
             result == IF live[p].tail THEN TornData(old, MaxLen) ELSE Known(old \o suffix)
  <2>1. live'[p] = File(result) /\ durable'[p] = durable[p]
    BY DEF AppendFile, TypedState, StateDomains
  <2>2. pending'[p] \notin {"write", "rename-write"} => live[p] = Absent \/ pending[p] \notin {"write", "rename-write"}
    BY DEF AppendFile, TypedState, StateDomains
  <2>3. live[p] = Absent => ~live[p].tail /\ synced'[p] = NoData /\ ~same'[p]
    BY DEF AppendFile, TypedState, StateDomains, Absent, Entry
  <2>4. live[p] # Absent => live[p].kind = "file" /\ synced'[p] = synced[p] /\ same'[p] = same[p]
    BY LiveNotAbsent DEF AppendFile, TypedState, TypesAt
  <2>5. ~live[p].tail => ~live'[p].tail
    BY <2>1 DEF File, Known, Entry
  <2> QED
    BY <1>0, <1>1, <2>1, <2>2, <2>3, <2>4, <2>5 DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn,
       SyncedDurableData, NoData, Entry
<1>2. CASE q # p
  BY <1>0, <1>2 DEF AppendFile, TypedState, StateDomains, SyncFactsAt, UnsyncedLiveKnown,
     UnsyncedDurableTorn, SyncedDurableData
<1> QED
  BY <1>1, <1>2

THEOREM SyncFactsOther ==
    ASSUME TypedState, Control = "none", RecordedSyncFacts, NEW q \in Paths,
           \/ \E p \in Paths : CreateDir(p) \/ CreateDirAll(p) \/ RemoveDir(p) \/ RemoveTree(p)
           \/ \E p \in Paths, value \in Values : Write(p, value) \/ PublishNew(p, value)
           \/ \E p \in Paths, len \in 0..MaxLen : Truncate(p, len)
           \/ \E from, to \in Paths : Copy(from, to)
           \/ \E p \in Paths : RemoveFile(p)
    PROVE SyncFactsAt(q)'
<1>0. SyncFactsAt(q) /\ StateDomains
  BY SyncFactsUnfold DEF TypedState
<1>1. Absent.kind = "absent" /\ Directory.kind = "dir" /\ NoData.kind = "none" /\
      \A v : ~File(Known(v)).tail /\ Known(v).kind = "data"
  BY DEF Absent, Directory, NoData, File, Known, Entry
<1> QED
  BY <1>0, <1>1 DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData, StateDomains,
     CreateDir, NewName, CreateDirAll, RemoveDir, RemoveTree, Write, PublishNew, Truncate, Copy, RemoveFile

THEOREM SyncFactsInduction ==
    ASSUME Control = "none", TypedState, RecordedSyncFacts, [Next]_vars
    PROVE RecordedSyncFacts'
<1> SUFFICES ASSUME NEW q \in Paths PROVE SyncFactsAt(q)'
  BY DEF RecordedSyncFacts, SyncFactsAt
<1>1. CASE UNCHANGED vars
  BY <1>1, SyncFactsUnfold DEF vars, SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData
<1>2. CASE Next
  BY <1>2, SyncFactsCrash, SyncFactsSyncFile, SyncFactsSyncDir, SyncFactsMove, SyncFactsAppend, SyncFactsOther
     DEF Next
<1> QED
  BY <1>1, <1>2

THEOREM SyncFactsInit == Init => RecordedSyncFacts
  BY DEF Init, RecordedSyncFacts, UnsyncedLiveKnown, UnsyncedDurableTorn, SyncedDurableData, Empty, NoPending,
     NoSame, Absent, Entry

THEOREM TypesInit == Init => TypeInvariant
<1>1. Init => TypedState
  BY BasicTyped DEF Init, TypedState, StateDomains, TypesAt, Empty, NoPending, NoSame, NoStaging,
     PendingKinds, NoData, Entry
<1> QED
  BY <1>1, TypeInvariantUnfold

THEOREM TypesStep ==
    ASSUME Control = "none"
    PROVE TypeInvariant /\ [Next]_vars => TypeInvariant'
<1> SUFFICES ASSUME TypedState, [Next]_vars PROVE TypedState'
  BY TypeInvariantUnfold DEF TypeInvariant, ProofTypes, StagingWhereAbsent, TypedState, StateDomains,
     TypesAt, PendingKinds
<1>1. CASE UNCHANGED vars
  BY <1>1 DEF vars, TypedState, StateDomains, TypesAt
<1>2. CASE Next
  <2>1. (\E p \in Paths : CreateDir(p)) => TypedState'
    BY BasicTyped, NewNameTypes DEF CreateDir
  <2>2. (\E p \in Paths : CreateDirAll(p) \/ RemoveDir(p) \/ RemoveTree(p)) => TypedState'
    BY CreateDirAllTypes, RemoveTypes
  <2>3. (\E p \in Paths, value \in Values : Write(p, value) \/ PublishNew(p, value)) => TypedState'
    BY WriteTypes, PublishTypes
  <2>4. (\E p \in Paths, suffix \in Values : AppendFile(p, suffix)) => TypedState'
    BY AppendTypes
  <2>5. (\E p \in Paths, len \in 0..MaxLen : Truncate(p, len)) => TypedState'
    BY TruncateTypes
  <2>6. (\E from, to \in Paths : Copy(from, to)) => TypedState'
    BY CopyTypes
  <2>7. (\E p \in Paths : RemoveFile(p) \/ SyncDir(p) \/ SyncFile(p)) => TypedState'
    BY RemoveTypes, SyncDirTypes, SyncFileTypes
  <2>8. (\E move \in AvailableMoves : Move(move)) => TypedState'
    BY MoveTypes
  <2>9. Crash => TypedState'
    BY CrashTypes
  <2> QED
    BY <1>2, <2>1, <2>2, <2>3, <2>4, <2>5, <2>6, <2>7, <2>8, <2>9 DEF Next
<1> QED
  BY <1>1, <1>2

THEOREM TypesAlways ==
    ASSUME Control = "none"
    PROVE Spec => []TypeInvariant
  BY PTL, TypesInit, TypesStep DEF Spec

THEOREM ShapeAlways ==
    ASSUME Control = "none"
    PROVE Spec => [](TypeInvariant /\ NodeShape)
  BY PTL, TypesAlways, ShapeFromTypes

=============================================================================
