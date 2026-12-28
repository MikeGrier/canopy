\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilityRenameTheorems ------------------
(***************************************************************************)
(* Universal rename marker and crash facts.                              *)
(***************************************************************************)
EXTENDS VfsDurabilityRenameProof, VfsDurabilityTypeTheorems, TLAPS

THEOREM RenameInitiation == Init => RenameInvariant
  BY DEF Init, RenameInvariant, Empty, NoPending

THEOREM RenameMovePreserves ==
    ASSUME TypedState, RenameInvariant, Control = "none", NEW move \in AvailableMoves, Move(move)
    PROVE RenameInvariant'
<1> SUFFICES ASSUME NEW q \in Paths
             PROVE /\ (pending'[q] = "rename" => live'[q].kind \in {"file", "dir"})
                   /\ (pending'[q] \in {"write", "rename-write"} => live'[q].kind = "file")
  BY DEF RenameInvariant
<1>1. CASE Moved(move, q)
  BY <1>1 DEF Move
<1>2. CASE Placed(move, q)
  <2> DEFINE old == SourceOf(move, q).old
  <2>1. old \in Paths /\ live[old].kind \in {"file", "dir"} /\ live'[q] = live[old] /\
        pending'[q] = IF pending[old] \in {"write", "rename-write"} THEN "rename-write" ELSE "rename"
    BY <1>2, MoveSource
  <2>2. pending[old] \in {"write", "rename-write"} => live[old].kind = "file"
    BY <2>1 DEF RenameInvariant
  <2> QED
    BY <2>1, <2>2
<1>3. CASE ~Moved(move, q) /\ ~Placed(move, q)
  BY <1>3 DEF Move, RenameInvariant
<1> QED
  BY <1>1, <1>2, <1>3

THEOREM RenameInduction == Control = "none" /\ TypedState /\ RenameInvariant /\ Next => RenameInvariant'
<1> SUFFICES ASSUME Control = "none", TypedState, RenameInvariant, Next
             PROVE RenameInvariant'
  OBVIOUS
<1>0. DOMAIN live = Paths /\ DOMAIN durable = Paths /\ DOMAIN synced = Paths /\
      DOMAIN pending = Paths /\ DOMAIN same = Paths /\ DOMAIN staging = Paths
  BY DEF TypedState, StateDomains
<1>1. (\E p \in Paths : CreateDir(p) \/ CreateDirAll(p) \/ RemoveDir(p) \/ RemoveTree(p)) =>
       RenameInvariant'
  BY <1>0 DEF RenameInvariant, CreateDir, CreateDirAll, NewName, RemoveDir, RemoveTree, Directory, Absent, Entry
<1>2. (\E p \in Paths, value \in Values : Write(p, value) \/ PublishNew(p, value)) => RenameInvariant'
  BY <1>0 DEF RenameInvariant, Write, PublishNew, File, Known, Entry
<1>3. (\E p \in Paths, suffix \in Values : AppendFile(p, suffix)) => RenameInvariant'
  BY <1>0 DEF RenameInvariant, AppendFile, File, Entry
<1>4. (\E p \in Paths, len \in 0..MaxLen : Truncate(p, len)) => RenameInvariant'
  BY <1>0 DEF RenameInvariant, Truncate, File, Entry
<1>5. (\E from, to \in Paths : Copy(from, to)) => RenameInvariant'
  BY <1>0 DEF RenameInvariant, Copy
<1>6. (\E p \in Paths : RemoveFile(p) \/ SyncDir(p) \/ SyncFile(p)) => RenameInvariant'
  BY <1>0 DEF RenameInvariant, RemoveFile, SyncDir, SyncFile, Absent, Directory, Entry
<1>7. (\E move \in AvailableMoves : Move(move)) => RenameInvariant'
  BY RenameMovePreserves
<1>8. Crash => RenameInvariant'
  BY DEF RenameInvariant, Crash, NoPending
<1> QED
  BY <1>1, <1>2, <1>3, <1>4, <1>5, <1>6, <1>7, <1>8 DEF Next

THEOREM RenamePendingChoices ==
    ASSUME NEW p \in Paths, live[p].kind = "file", pending[p] \in {"rename", "rename-write"}
    PROVE CrashPendingNodes(p) =
        IF synced[p].kind = "data" THEN {File(synced[p])} ELSE {File(Unknown), File(Known(<<>>))}
  BY DEF CrashPendingNodes

THEOREM RenameCrashNode ==
    ASSUME NEW p \in Paths, NEW node,
           pending[p] \in {"rename", "rename-write"},
           CrashRenameChoice(p, node)
    PROVE node = durable[p] \/ node = live[p] \/
        (p \in Staging /\ staging[p].kind = "data" /\ node = File(staging[p])) \/
        (live[p].kind = "file" /\ node.kind = "file" /\
            (IF synced[p].kind = "data" THEN node = File(synced[p])
             ELSE node = File(Known(<<>>)) \/ node = File(Unknown)))
<1>1. node = durable[p] \/ node = live[p] \/
      (p \in Staging /\ staging[p].kind = "data" /\ node = File(staging[p])) \/
      (live[p].kind = "file" /\ node.kind = "file" /\
          (IF synced[p].kind = "data" THEN node = File(synced[p])
           ELSE node = File(Unknown) \/ node = File(Known(<<>>))))
  BY DEF CrashRenameChoice
<1> QED
  BY <1>1

THEOREM RenameCrashConsequent == Crash => RenameCrash
<1> SUFFICES ASSUME Crash, NEW p \in Paths, pending[p] \in {"rename", "rename-write"}
             PROVE live'[p] = durable[p] \/ live'[p] = live[p] \/
                (p \in Staging /\ staging[p].kind = "data" /\ live'[p] = File(staging[p])) \/
                (live[p].kind = "file" /\ live'[p].kind = "file" /\
                    (IF synced[p].kind = "data" THEN live'[p] = File(synced[p])
                     ELSE live'[p] = File(Known(<<>>)) \/ live'[p] = File(Unknown)))
  BY DEF RenameCrash
<1>1. CrashRenameChoice(p, live'[p])
  BY CrashMembers, RenameChoice
<1> QED
  BY <1>1, RenameCrashNode

THEOREM RenameMoveConsequent == Control = "none" => RenameMoveStep
<1> SUFFICES ASSUME Control = "none", NEW move \in AvailableMoves, Move(move)
             PROVE live'[move.to] = live[move.from]
  BY DEF RenameMoveStep
<1>1. move \in Moves /\ move.to \in Paths /\ move.from \in Paths
  BY DEF AvailableMoves
<1>2. PICK root \in move.pairs : root.old = move.from /\ root.new = move.to
  BY <1>1, MovesPlaceRoot
<1>3. ~Moved(move, move.to)
  BY <1>1, <1>2, MovesKeepSourcesApart DEF Moved
<1>4. Placed(move, move.to)
  BY <1>2 DEF Placed
<1>5. SourceOf(move, move.to).old = move.from
  <2>1. SourceOf(move, move.to) \in move.pairs /\ SourceOf(move, move.to).new = move.to
    BY <1>2 DEF SourceOf
  <2>2. SourceOf(move, move.to) = root
    BY <1>1, <1>2, <2>1, MovesPlaceOnce
  <2> QED
    BY <1>2, <2>2
<1>6. live' = [p \in Paths |->
         IF Moved(move, p) THEN Absent
         ELSE IF Placed(move, p) THEN
             LET old == SourceOf(move, p).old
             IN IF p = move.to /\ Control = "rename-mixes-destination"
                    /\ live[old].kind = "file" /\ live[p].kind = "file"
                THEN File(Mixed(Data(live[p]), Data(live[old])))
                ELSE live[old]
         ELSE live[p]]
  BY DEF Move
<1> QED
  BY <1>1, <1>3, <1>4, <1>5, <1>6

THEOREM RenameActionFromInvariant ==
    Control = "none" /\ RenameInvariant => RenameMoveStep /\ (Crash => RenameCrash)
  BY RenameMoveConsequent, RenameCrashConsequent

THEOREM RenameTheorem ==
    ASSUME Control = "none" PROVE []RenameInvariant => RenameAtomic
<1>1. RenameInvariant => RenameMoveStep /\ (Crash => RenameCrash)
  BY RenameActionFromInvariant
<1> QED
  BY PTL, <1>1 DEF RenameAtomic

THEOREM RenameStep ==
    ASSUME Control = "none"
    PROVE TypeInvariant /\ RenameInvariant /\ RecordedSyncFacts /\ [Next]_vars =>
        RenameInvariant' /\ RecordedSyncFacts'
<1> SUFFICES ASSUME TypeInvariant, RenameInvariant, RecordedSyncFacts, [Next]_vars
             PROVE RenameInvariant' /\ RecordedSyncFacts'
  OBVIOUS
<1>1. TypedState
  BY TypeInvariantUnfold
<1>2. RecordedSyncFacts'
  BY <1>1, SyncFactsInduction
<1>3. CASE Next
  BY <1>1, <1>2, <1>3, RenameInduction
<1>4. CASE UNCHANGED vars
  BY <1>2, <1>4 DEF vars, RenameInvariant
<1> QED
  BY <1>2, <1>3, <1>4

THEOREM RenameAlways ==
    ASSUME Control = "none"
    PROVE Spec => [](TypeInvariant /\ RenameInvariant /\ RecordedSyncFacts)
  BY PTL, TypesInit, TypesStep, RenameInitiation, SyncFactsInit, RenameStep DEF Spec

THEOREM RenameAtomicFromSpec ==
    ASSUME Control = "none"
    PROVE Spec => RenameAtomic
<1>1. []RenameInvariant => RenameAtomic
  BY RenameTheorem
<1> QED
  BY PTL, RenameAlways, <1>1

THEOREM SyncedRenameConsequent ==
    ASSUME TypedState, RenameInvariant, RecordedSyncFacts, Crash
    PROVE SyncedRenameCrash
<1> SUFFICES ASSUME NEW p \in Paths, pending[p] = "rename", same[p], Named(p, durable),
                    durable[p] = live[p]
             PROVE live'[p] = live[p]
  BY DEF SyncedRenameCrash
<1>1. CrashRenameChoice(p, live'[p])
  BY CrashMembers, RenameChoice
<1>2. live[p].kind \in {"file", "dir"}
  BY DEF RenameInvariant
<1>3. staging[p].kind = "data" => durable[p] = Absent
  BY DEF TypedState, TypesAt
<1>4. SyncFactsAt(p)
  BY SyncFactsUnfold
<1>5. live[p].kind = "file" /\ synced[p].kind = "data" => File(synced[p]) = live[p]
  BY <1>4 DEF SyncFactsAt, SyncedDurableData
<1>6. live[p].kind = "file" => synced[p].kind = "data"
  BY <1>4 DEF SyncFactsAt, UnsyncedLiveKnown, UnsyncedDurableTorn
<1> QED
  BY <1>1, <1>2, <1>3, <1>5, <1>6 DEF CrashRenameChoice, Absent, Entry

THEOREM SyncedRenameFromSpec ==
    ASSUME Control = "none"
    PROVE Spec => SyncedRenameSurvives
<1>1. TypeInvariant /\ RenameInvariant /\ RecordedSyncFacts => (Crash => SyncedRenameCrash)
  BY TypeInvariantUnfold, SyncedRenameConsequent
<1> QED
  BY PTL, RenameAlways, <1>1 DEF SyncedRenameSurvives

=============================================================================
