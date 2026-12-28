\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilityAppendTheorems ------------------
(***************************************************************************)
(* Universal append prefix and crash-tail obligations. A crash after an    *)
(* unsynced append recovers the durable entry, the live file, the synced  *)
(* data or one of CrashTails, and each keeps the synced bytes as a prefix. *)
(***************************************************************************)
EXTENDS VfsDurabilityAppendProof, VfsDurabilityTypeTheorems, TLAPS

AppendAt(q) == AppendLiveData(q) /\ AppendPendingPrefix(q) /\ AppendRenamePrefix(q) /\ AppendRemovedAbsent(q)

\* The synced bytes are a prefix of the live file and bound its torn tail.
SyncedPrefixAt(q) ==
    synced[q].kind = "data" =>
        Prefix(synced[q].value, live[q].value) /\
        (synced[q].tail => live[q].tail /\ synced[q].limit <= live[q].limit)

THEOREM AppendUnfold == AppendInvariant <=> \A q \in Paths : AppendAt(q)
  BY DEF AppendInvariant, AppendFacts, AppendAt

THEOREM AppendPrefixReflexive ==
    ASSUME NEW value
    PROVE Prefix(value, value)
  BY DEF Prefix

THEOREM PrefixExtend ==
    ASSUME NEW a \in Seq(STRING), NEW b \in Seq(STRING), NEW c \in Seq(STRING), Prefix(a, b)
    PROVE Prefix(a, b \o c)
<1>1. Len(a) \in Nat /\ Len(b) \in Nat /\ Len(c) \in Nat /\ DOMAIN a = 1..Len(a) /\ DOMAIN b = 1..Len(b)
  BY LenProperties
<1>2. b \o c \in Seq(STRING) /\ Len(b \o c) = Len(b) + Len(c) /\
      \A i \in 1..Len(b) + Len(c) : (b \o c)[i] = IF i <= Len(b) THEN b[i] ELSE c[i - Len(b)]
  BY ConcatProperties
<1>3. \A n \in 0..Len(b) : SubSeq(b \o c, 1, n) = SubSeq(b, 1, n)
  BY <1>1, <1>2
<1>4. CASE a = b
  <2>1. SubSeq(b, 1, Len(b)) = b
    BY <1>1, LenProperties
  <2> QED
    BY <1>1, <1>2, <1>3, <1>4, <2>1 DEF Prefix
<1>5. CASE a # b /\ Len(a) = 0
  BY <1>5 DEF Prefix
<1>6. CASE a # b /\ Len(a) # 0
  <2>1. Len(a) <= Len(b) /\ SubSeq(b, 1, Len(a)) = a
    BY <1>6 DEF Prefix
  <2> QED
    BY <1>1, <1>2, <1>3, <2>1 DEF Prefix
<1> QED
  BY <1>4, <1>5, <1>6

THEOREM PrefixConcat ==
    ASSUME NEW a \in Seq(STRING), NEW c \in Seq(STRING)
    PROVE Prefix(a, a \o c)
  BY AppendPrefixReflexive, PrefixExtend

THEOREM SyncedPrefixFromFacts ==
    ASSUME NEW q \in Paths, AppendAt(q), TypesAt(q), live[q].kind = "file",
           pending[q] \in {"none", "append", "publish", "rename"}
    PROVE SyncedPrefixAt(q)
<1>1. CASE pending[q] \in {"none", "publish"}
  <2>1. synced[q].kind = "data" => live[q] = File(synced[q])
    BY <1>1 DEF AppendAt, AppendLiveData
  <2>2. live[q] = File(synced[q]) => live[q].value = synced[q].value /\ live[q].tail = synced[q].tail /\
        live[q].limit = synced[q].limit
    BY DEF File, Entry
  <2>3. synced[q].limit \in 0..MaxLen
    BY DataFields DEF TypesAt
  <2> QED
    BY <2>1, <2>2, <2>3, AppendPrefixReflexive DEF SyncedPrefixAt
<1>2. CASE pending[q] = "append"
  BY <1>2 DEF AppendAt, AppendPendingPrefix, SyncedPrefixAt
<1>3. CASE pending[q] = "rename"
  BY <1>3 DEF AppendAt, AppendRenamePrefix, SyncedPrefixAt
<1> QED
  BY <1>1, <1>2, <1>3

THEOREM AppendInitiation == Init => AppendInvariant
  BY DEF Init, AppendInvariant, AppendFacts, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix,
     AppendRemovedAbsent, Empty, NoPending, Absent, Entry

THEOREM AppendFactsCrash ==
    ASSUME TypedState, Crash, NEW q \in Paths
    PROVE AppendAt(q)'
<1>1. live'[q] \in CrashNodes(q) /\ pending' = NoPending
  BY CrashMembers DEF Crash
<1>2. NodeTyped(live'[q])
  BY <1>1, CrashNodesTyped DEF TypedState
<1>3. synced'[q] = Data(live'[q])
  BY DEF Crash
<1>4. live'[q].kind = "file" => live'[q] = File(Data(live'[q]))
  BY <1>2, NodeSelfShape
<1> QED
  BY <1>1, <1>3, <1>4 DEF AppendAt, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix,
     AppendRemovedAbsent, NoPending

THEOREM AppendFactsSyncFile ==
    ASSUME TypedState, Control = "none", AppendInvariant, NEW p \in Paths, SyncFile(p), NEW q \in Paths
    PROVE AppendAt(q)'
<1>0. AppendAt(q)
  BY AppendUnfold
<1>1. CASE q = p
  <2>1. live'[p] = live[p] /\ live[p].kind = "file" /\ synced'[p] = Data(live[p]) /\
        pending'[p] \in {"none", "rename", "publish"}
    BY DEF SyncFile, TypedState, StateDomains
  <2>2. live[p] = File(Data(live[p])) /\ Data(live[p]).value = live[p].value /\
        Data(live[p]).tail = live[p].tail /\ Data(live[p]).limit = live[p].limit /\ Data(live[p]).kind = "data"
    BY <2>1, NodeSelfShape DEF TypedState, TypesAt, Data, Entry
  <2>3. live[p].limit \in 0..MaxLen
    BY NodeFields DEF TypedState, TypesAt
  <2> QED
    BY <1>1, <2>1, <2>2, <2>3, AppendPrefixReflexive DEF AppendAt, AppendLiveData, AppendPendingPrefix,
       AppendRenamePrefix, AppendRemovedAbsent
<1>2. CASE q # p
  <2>1. live'[q] = live[q] /\ synced'[q] = synced[q] /\ pending'[q] = pending[q]
    BY <1>2 DEF SyncFile, TypedState, StateDomains
  <2> QED
    BY <1>0, <2>1 DEF AppendAt, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix, AppendRemovedAbsent
<1> QED
  BY <1>1, <1>2

THEOREM AppendFactsAppend ==
    ASSUME TypedState, AppendInvariant, NEW p \in Paths, NEW suffix \in Values, AppendFile(p, suffix),
           NEW q \in Paths
    PROVE AppendAt(q)'
<1>0. AppendAt(q)
  BY AppendUnfold
<1>1. CASE q = p
  <2> DEFINE old == IF live[p] = Absent THEN <<>> ELSE live[p].value
             result == IF live[p].tail THEN TornData(old, MaxLen) ELSE Known(old \o suffix)
  <2>1. live'[p] = File(result) /\ p \notin Staging
    BY DEF AppendFile, CanName, TypedState, StateDomains
  <2>2. pending'[p] = IF live[p] = Absent \/ pending[p] \in {"none", "append", "publish", "rename"}
                      THEN "append" ELSE pending[p]
    BY DEF AppendFile, TypedState, StateDomains
  <2>3. pending[p] = "remove" => live[p] = Absent
    BY <1>0, <1>1 DEF AppendAt, AppendRemovedAbsent
  <2>4. pending[p] \in PendingKinds /\ live[p].kind \in {"absent", "file"}
    BY DEF TypedState, TypesAt, AppendFile
  <2>5. pending'[p] \in {"append", "write", "rename-write"}
    BY <2>2, <2>3, <2>4 DEF PendingKinds
  <2>a. live'[p].kind = "file" /\ live'[p].value = result.value /\ live'[p].tail = result.tail /\
        live'[p].limit = result.limit
    BY <2>1 DEF File, Entry
  <2>6. CASE live[p] = Absent
    <3>1. synced'[p] = NoData /\ NoData.kind = "none"
      BY <2>6 DEF AppendFile, TypedState, StateDomains, NoData, Entry
    <3> QED
      BY <1>1, <2>1, <2>5, <2>a, <3>1 DEF AppendAt, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix,
         AppendRemovedAbsent
  <2>7. CASE live[p] # Absent
    <3>0. live[p].kind \in {"file", "dir"}
      BY <2>7, LiveNotAbsent DEF TypedState, TypesAt
    <3>1. live[p].kind = "file" /\ synced'[p] = synced[p] /\ old = live[p].value
      BY <2>4, <2>7, <3>0 DEF AppendFile, TypedState, StateDomains
    <3>2. live[p].value \in Seq(STRING) /\ synced[p].limit \in 0..MaxLen /\ suffix \in Seq(STRING) /\
          (synced[p].kind = "data" => synced[p].value \in Seq(STRING))
      BY ValueTyped, NodeFields, DataFields DEF TypedState, TypesAt
    <3>3. pending'[p] = "append" => SyncedPrefixAt(p)
      BY <1>0, <1>1, <2>2, <2>4, <2>7, <3>1, SyncedPrefixFromFacts DEF TypedState
    <3>4. pending'[p] = "append" /\ synced[p].kind = "data" =>
            Prefix(synced[p].value, result.value) /\
            (synced[p].tail => result.tail /\ synced[p].limit <= result.limit)
      <4> SUFFICES ASSUME pending'[p] = "append", synced[p].kind = "data"
                   PROVE Prefix(synced[p].value, result.value) /\
                         (synced[p].tail => result.tail /\ synced[p].limit <= result.limit)
        OBVIOUS
      <4>1. Prefix(synced[p].value, live[p].value) /\
            (synced[p].tail => live[p].tail /\ synced[p].limit <= live[p].limit)
        BY <3>3 DEF SyncedPrefixAt
      <4>2. CASE live[p].tail
        BY <3>1, <3>2, <4>1, <4>2 DEF TornData, Entry
      <4>3. CASE ~live[p].tail
        <5>1. Prefix(synced[p].value, live[p].value \o suffix)
          BY <3>2, <4>1, PrefixExtend
        <5> QED
          BY <3>1, <4>1, <4>3, <5>1 DEF Known, Entry
      <4> QED
        BY <4>2, <4>3
    <3> QED
      BY <1>1, <2>1, <2>5, <2>a, <3>1, <3>4 DEF AppendAt, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix,
         AppendRemovedAbsent
  <2> QED
    BY <2>6, <2>7
<1>2. CASE q # p
  BY <1>0, <1>2 DEF AppendFile, TypedState, StateDomains, AppendAt, AppendLiveData, AppendPendingPrefix,
     AppendRenamePrefix, AppendRemovedAbsent
<1> QED
  BY <1>1, <1>2

THEOREM AppendFactsMove ==
    ASSUME TypedState, Control = "none", AppendInvariant, NEW move \in AvailableMoves, Move(move),
           NEW q \in Paths
    PROVE AppendAt(q)'
<1>0. AppendAt(q)
  BY AppendUnfold
<1>1. CASE Moved(move, q)
  BY <1>1 DEF Move, AppendAt, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix, AppendRemovedAbsent,
     Absent, Entry
<1>2. CASE Placed(move, q)
  <2> DEFINE old == SourceOf(move, q).old
  <2>1. old \in Paths /\ live[old].kind \in {"file", "dir"} /\ live'[q] = live[old] /\ synced'[q] = synced[old] /\
        pending'[q] = (IF pending[old] \in {"write", "rename-write"} THEN "rename-write" ELSE "rename")
    BY <1>2, MoveSource
  <2>2. AppendAt(old) /\ TypesAt(old)
    BY <2>1, AppendUnfold DEF TypedState
  <2>3. live[old] # Absent
    BY <2>1 DEF Absent, Entry
  <2>4. pending[old] # "remove"
    BY <2>2, <2>3 DEF AppendAt, AppendRemovedAbsent
  <2>5. pending'[q] = "rename" /\ live[old].kind = "file" => SyncedPrefixAt(old)
    BY <2>1, <2>2, <2>4, SyncedPrefixFromFacts DEF TypesAt, PendingKinds
  <2> QED
    BY <2>1, <2>5 DEF AppendAt, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix, AppendRemovedAbsent,
       SyncedPrefixAt
<1>3. CASE ~Moved(move, q) /\ ~Placed(move, q)
  BY <1>0, <1>3 DEF Move, AppendAt, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix, AppendRemovedAbsent
<1> QED
  BY <1>1, <1>2, <1>3

THEOREM AppendFactsOther ==
    ASSUME TypedState, Control = "none", AppendInvariant, NEW q \in Paths,
           \/ \E p \in Paths : CreateDir(p) \/ CreateDirAll(p) \/ RemoveDir(p) \/ RemoveTree(p)
           \/ \E p \in Paths, value \in Values : Write(p, value) \/ PublishNew(p, value)
           \/ \E p \in Paths, len \in 0..MaxLen : Truncate(p, len)
           \/ \E from, to \in Paths : Copy(from, to)
           \/ \E p \in Paths : RemoveFile(p) \/ SyncDir(p)
    PROVE AppendAt(q)'
<1>0. AppendAt(q) /\ StateDomains
  BY AppendUnfold DEF TypedState
<1>1. Absent.kind = "absent" /\ Directory.kind = "dir" /\ NoData.kind = "none" /\
      \A v : File(Known(v)) = File(Known(v)) /\ File(Known(v)).kind = "file"
  BY DEF Absent, Directory, NoData, File, Known, Entry
<1> QED
  BY <1>0, <1>1 DEF AppendAt, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix, AppendRemovedAbsent,
     StateDomains, CreateDir, NewName, CreateDirAll, RemoveDir, RemoveTree, Write, PublishNew, Truncate,
     Copy, RemoveFile, SyncDir

THEOREM AppendInduction ==
    ASSUME Control = "none", TypedState, AppendInvariant, [Next]_vars
    PROVE AppendInvariant'
<1> SUFFICES ASSUME NEW q \in Paths PROVE AppendAt(q)'
  BY DEF AppendInvariant, AppendFacts, AppendAt
<1>1. CASE UNCHANGED vars
  BY <1>1, AppendUnfold DEF vars, AppendAt, AppendLiveData, AppendPendingPrefix, AppendRenamePrefix,
     AppendRemovedAbsent
<1>2. CASE Next
  BY <1>2, AppendFactsCrash, AppendFactsSyncFile, AppendFactsAppend, AppendFactsMove, AppendFactsOther
     DEF Next
<1> QED
  BY <1>1, <1>2

THEOREM AppendPendingChoices ==
    ASSUME NEW p \in Paths, Control = "none", live[p].kind = "file",
           pending[p] = "append", synced[p].kind = "data"
    PROVE CrashPendingNodes(p) = {File(synced[p])} \cup CrashTails(p)
  BY DEF CrashPendingNodes

\* The bound a crash puts on the torn tail it may leave after an unsynced append.
TailBound(p) == IF live[p].tail THEN live[p].limit ELSE Len(live[p].value) - Len(synced[p].value)

TailChoice(p, node) ==
    node.kind = "file" /\ Prefix(synced[p].value, node.value) /\ (node.tail => node.limit <= TailBound(p))

THEOREM AppendTailsChoice ==
    ASSUME TypedState, NEW p \in Paths, live[p].kind = "file", pending[p] = "append",
           synced[p].kind = "data", Prefix(synced[p].value, live[p].value)
    PROVE \A node \in CrashTails(p) : TailChoice(p, node)
<1> DEFINE pre == synced[p].value
           v == live[p].value
<1>1. TypesAt(p)
  BY DEF TypedState
<1>2. CrashPrefix(p) = pre /\ CrashSuffix(p) = Len(v) - Len(pre)
  BY <1>1, CrashSuffixBound
<1>3. pre \in Seq(STRING) /\ v \in Seq(STRING)
  BY <1>1, NodeFields, DataFields DEF TypesAt
<1>4. \A k \in 0..CrashSuffix(p) :
        LET extra == IF k = 0 THEN <<>> ELSE SubSeq(v, Len(pre) + 1, Len(pre) + k)
        IN extra \in Seq(STRING)
  BY <1>1, CrashExtraTyped
<1>5. \A extra \in Seq(STRING) : TailChoice(p, File(Known(pre \o extra)))
  BY <1>3, PrefixConcat DEF TailChoice, File, Known, Entry
<1>6. CrashTailLimit(p) = TailBound(p)
  BY <1>2 DEF CrashTailLimit, TailBound
<1>6b. TailBound(p) \in Int
  <2>1. live[p].limit \in 0..MaxLen /\ Len(v) \in Nat /\ Len(pre) \in Nat
    BY <1>1, <1>3, NodeFields, LenProperties DEF TypesAt
  <2> QED
    BY <2>1 DEF TailBound
<1>7. TailChoice(p, File(TornData(pre, CrashTailLimit(p))))
  BY <1>6, <1>6b, AppendPrefixReflexive DEF TailChoice, File, TornData, Entry
<1> SUFFICES ASSUME NEW node \in CrashTails(p) PROVE TailChoice(p, node)
  OBVIOUS
<1> DEFINE E == {IF n = 0 THEN <<>> ELSE SubSeq(live[p].value, Len(CrashPrefix(p)) + 1, Len(CrashPrefix(p)) + n)
                 : n \in 0..CrashSuffix(p)}
<1>8a. CrashTails(p) = {File(Known(CrashPrefix(p) \o extra)) : extra \in E} \cup
        (IF CrashTailLimit(p) > 0 THEN {File(TornData(CrashPrefix(p), CrashTailLimit(p)))} ELSE {})
  BY DEF CrashTails
<1>8. \/ node \in {File(Known(CrashPrefix(p) \o extra)) : extra \in E}
      \/ node = File(TornData(CrashPrefix(p), CrashTailLimit(p)))
  <2> HIDE DEF E
  <2> QED
    BY <1>8a
<1>9. CASE node \in {File(Known(CrashPrefix(p) \o extra)) : extra \in E}
  <2> PICK extra \in E : node = File(Known(CrashPrefix(p) \o extra))
    BY <1>9
  <2> PICK k \in 0..CrashSuffix(p) :
          extra = IF k = 0 THEN <<>> ELSE SubSeq(v, Len(pre) + 1, Len(pre) + k)
    BY <1>2
  <2>1. extra \in Seq(STRING)
    BY <1>4
  <2> QED
    BY <1>2, <1>5, <2>1
<1>10. CASE node = File(TornData(CrashPrefix(p), CrashTailLimit(p)))
  BY <1>2, <1>7, <1>10
<1> QED
  BY <1>8, <1>9, <1>10

THEOREM AppendCrashConsequent ==
    ASSUME Control = "none", TypedState, RecordedSyncFacts, AppendInvariant, Crash
    PROVE AppendCrash
<1> SUFFICES ASSUME NEW p \in Paths, pending[p] = "append", same[p], durable[p].kind = "file",
                    Named(p, durable), synced[p].kind = "data"
             PROVE TailChoice(p, live'[p])
  BY DEF AppendCrash, TailChoice, TailBound
<1>1. AppendAt(p) /\ TypesAt(p) /\ SyncFactsAt(p)
  BY AppendUnfold, SyncFactsUnfold DEF TypedState
<1>2. live[p].kind = "file" /\ Prefix(synced[p].value, live[p].value) /\
      (synced[p].tail => live[p].tail /\ synced[p].limit <= live[p].limit)
  BY <1>1 DEF AppendAt, AppendPendingPrefix
<1>3. durable[p] = File(synced[p])
  BY <1>1 DEF SyncFactsAt, SyncedDurableData
<1>4. staging[p].kind # "data"
  BY <1>1, <1>3 DEF TypesAt, File, Absent, Entry
<1>5. live[p].limit \in 0..MaxLen
  BY NodeFields, <1>1 DEF TypesAt
<1>6. TailChoice(p, File(synced[p]))
  BY <1>2, <1>5, AppendPrefixReflexive DEF TailChoice, TailBound, File, Entry
<1>7. TailChoice(p, live[p])
  BY <1>2, <1>5 DEF TailChoice, TailBound
<1>8. \A node \in CrashTails(p) : TailChoice(p, node)
  BY <1>2, AppendTailsChoice
<1>9. live'[p] \in CrashNodes(p)
  BY CrashMembers
<1>10. CrashPendingNodes(p) = {File(synced[p])} \cup CrashTails(p)
  BY <1>2, AppendPendingChoices
<1> QED
  BY <1>3, <1>4, <1>6, <1>7, <1>8, <1>9, <1>10 DEF CrashNodes

THEOREM AppendStep ==
    ASSUME Control = "none"
    PROVE TypeInvariant /\ RecordedSyncFacts /\ AppendInvariant /\ [Next]_vars =>
        RecordedSyncFacts' /\ AppendInvariant'
<1> SUFFICES ASSUME TypeInvariant, RecordedSyncFacts, AppendInvariant, [Next]_vars
             PROVE RecordedSyncFacts' /\ AppendInvariant'
  OBVIOUS
<1>1. TypedState
  BY TypeInvariantUnfold
<1> QED
  BY <1>1, SyncFactsInduction, AppendInduction

THEOREM AppendAlways ==
    ASSUME Control = "none"
    PROVE Spec => [](TypeInvariant /\ RecordedSyncFacts /\ AppendInvariant)
  BY PTL, TypesInit, TypesStep, SyncFactsInit, AppendInitiation, AppendStep DEF Spec

THEOREM AppendFromSpec ==
    ASSUME Control = "none"
    PROVE Spec => AppendKeepsSyncedPrefix
<1>1. TypeInvariant /\ RecordedSyncFacts /\ AppendInvariant => (Crash => AppendCrash)
  BY TypeInvariantUnfold, AppendCrashConsequent
<1> QED
  BY PTL, AppendAlways, <1>1 DEF AppendKeepsSyncedPrefix

=============================================================================
