\* Copyright (c) Michael Grier.
------------------------ MODULE RecordLogVfsTheorems -----------------------
(***************************************************************************)
(* The record log's file obeys the Vfs theorems. Every record step is a   *)
(* Vfs step of the log's instance or leaves the Vfs state unchanged, so   *)
(* the Vfs invariants hold always and an interrupted append keeps the     *)
(* synced bytes. The Vfs theorems are instantiated here as VA, with the    *)
(* log's substitutions; the record model names the same instance Vfs, so  *)
(* each Vfs action the log uses is first shown to be VA's.                *)
(***************************************************************************)
EXTENDS RecordLogInstanceTheorems

VA == INSTANCE VfsDurabilityAppendTheorems WITH
    Paths <- LogPaths, Values <- LogValues, ParentTable <- LogParents,
    Moves <- LogMoves, Staging <- LogStaging, NoStaleData <- TRUE, Control <- "none",
    live <- vfsLive, durable <- vfsDurable, synced <- vfsSynced,
    pending <- vfsPending, same <- vfsSame, staging <- vfsStaging,
    step <- 0, target <- 0, beforeLive <- Vfs!Absent, beforeSynced <- Vfs!NoData

THEOREM BridgeValues ==
    /\ Vfs!Absent = VA!Absent /\ Vfs!NoData = VA!NoData /\ Vfs!MaxLen = VA!MaxLen
    /\ \A x : Vfs!File(x) = VA!File(x) /\ Vfs!Known(x) = VA!Known(x) /\ Vfs!Data(x) = VA!Data(x)
    /\ \A x, n : Vfs!TornData(x, n) = VA!TornData(x, n)
  BY DEF Vfs!Absent, VA!Absent, Vfs!NoData, VA!NoData, Vfs!MaxLen, VA!MaxLen, Vfs!File, VA!File,
     Vfs!Known, VA!Known, Vfs!Data, VA!Data, Vfs!TornData, VA!TornData, Vfs!Entry, VA!Entry

THEOREM BridgeAppend == \A p, sfx : Vfs!AppendFile(p, sfx) => VA!AppendFile(p, sfx)
  BY BridgeValues DEF Vfs!AppendFile, VA!AppendFile, Vfs!CanName, VA!CanName, Vfs!ParentLive, VA!ParentLive,
     Vfs!Parent, VA!Parent

THEOREM BridgeWrite == \A p, v : Vfs!Write(p, v) => VA!Write(p, v)
  BY BridgeValues DEF Vfs!Write, VA!Write, Vfs!CanName, VA!CanName, Vfs!ParentLive, VA!ParentLive,
     Vfs!Parent, VA!Parent

THEOREM BridgeTruncate == \A p, n : Vfs!Truncate(p, n) => VA!Truncate(p, n)
  BY BridgeValues DEF Vfs!Truncate, VA!Truncate, Vfs!CanName, VA!CanName, Vfs!Zeros, VA!Zeros

THEOREM BridgeSyncFile == \A p : Vfs!SyncFile(p) => VA!SyncFile(p)
  BY BridgeValues DEF Vfs!SyncFile, VA!SyncFile, Vfs!Parent, VA!Parent, Vfs!Below, VA!Below,
     Vfs!BelowOf, VA!BelowOf, Vfs!Ancestors, VA!Ancestors, Vfs!AncestorsOf, VA!AncestorsOf, Vfs!Walk, VA!Walk,
     Vfs!ExtendChain, VA!ExtendChain, Vfs!Cardinality, VA!Cardinality

THEOREM BridgeTree ==
    /\ \A p : Vfs!Ancestors(p) = VA!Ancestors(p)
    /\ \A p, tree : Vfs!Named(p, tree) = VA!Named(p, tree)
    /\ \A tree : Vfs!TreeShape(tree) = VA!TreeShape(tree)
  BY DEF Vfs!Ancestors, VA!Ancestors, Vfs!AncestorsOf, VA!AncestorsOf, Vfs!Walk, VA!Walk,
     Vfs!ExtendChain, VA!ExtendChain, Vfs!Parent, VA!Parent, Vfs!Cardinality, VA!Cardinality,
     Vfs!Named, VA!Named, Vfs!TreeShape, VA!TreeShape

THEOREM BridgeCrashNodes == \A p : Vfs!CrashNodes(p) = VA!CrashNodes(p)
  BY BridgeValues DEF Vfs!CrashNodes, VA!CrashNodes, Vfs!CrashPendingNodes, VA!CrashPendingNodes,
     Vfs!CrashTails, VA!CrashTails, Vfs!CrashPrefix, VA!CrashPrefix, Vfs!CrashSuffix, VA!CrashSuffix,
     Vfs!CrashTailLimit, VA!CrashTailLimit, Vfs!Prefix, VA!Prefix, Vfs!Unknown, VA!Unknown

THEOREM BridgeCrashStates == Vfs!CrashStates(LogPaths, Vfs!Empty) = VA!CrashStates(LogPaths, VA!Empty)
<1>1. Vfs!Empty = VA!Empty
  BY BridgeValues DEF Vfs!Empty, VA!Empty
<1>2. \A states, S, partial : Vfs!CrashStatesStep(states, S, partial) = VA!CrashStatesStep(states, S, partial)
  BY BridgeCrashNodes DEF Vfs!CrashStatesStep, VA!CrashStatesStep
<1> QED
  BY <1>1, <1>2, Zenon DEF Vfs!CrashStates, VA!CrashStates

THEOREM BridgeCrash == Vfs!Crash => VA!Crash
<1>1. Vfs!NoPending = VA!NoPending /\ Vfs!NoStaging = VA!NoStaging /\ Vfs!Empty = VA!Empty
  BY BridgeValues DEF Vfs!NoPending, VA!NoPending, Vfs!NoStaging, VA!NoStaging, Vfs!Empty, VA!Empty
<1> QED
  BY <1>1, BridgeValues, BridgeTree, BridgeCrashStates DEF Vfs!Crash, VA!Crash

THEOREM BridgeInit == Vfs!Init => VA!Init
  BY BridgeValues DEF Vfs!Init, VA!Init, Vfs!Empty, VA!Empty, Vfs!NoPending, VA!NoPending,
     Vfs!NoSame, VA!NoSame, Vfs!NoStaging, VA!NoStaging

THEOREM BridgeVars == VA!vars = vfsVars
  BY DEF VA!vars, vfsVars

\* The arguments each Vfs action takes are those its own guard admits.
THEOREM VfsArguments ==
    /\ \A p, s : VA!AppendFile(p, s) => s \in LogValues
    /\ \A p, v : VA!Write(p, v) => v \in LogValues
    /\ \A p, n : VA!Truncate(p, n) => n \in 0..VA!MaxLen
  BY DEF VA!AppendFile, VA!Write, VA!Truncate

THEOREM LogPathIn == LogPath \in LogPaths
  BY DEF LogPath, LogPaths

THEOREM RecordStepVfs ==
    ASSUME Fault = "none", Next
    PROVE VA!Next \/ UNCHANGED vfsVars
<1> USE LogPathIn
<1>1. ASSUME NEW s, Vfs!AppendFile(LogPath, s) PROVE VA!Next
  BY <1>1, BridgeAppend, VfsArguments DEF VA!Next
<1>2. ASSUME NEW v, Vfs!Write(LogPath, v) PROVE VA!Next
  BY <1>2, BridgeWrite, VfsArguments DEF VA!Next
<1>3. ASSUME NEW n, Vfs!Truncate(LogPath, n) PROVE VA!Next
  BY <1>3, BridgeTruncate, VfsArguments DEF VA!Next
<1>4. Vfs!SyncFile(LogPath) => VA!Next
  BY BridgeSyncFile DEF VA!Next
<1>5. Vfs!Crash => VA!Next
  BY BridgeCrash DEF VA!Next
<1>6. Open \/ SyncCreate \/ SyncCut \/ (\E payload \in Payloads : AppendRecord(payload)) \/ SyncAppend
      \/ Records \/ Clear \/ SyncClear \/ SyncExisting \/ Crash
  BY DEF Next
<1>7. CASE Open
  BY <1>1, <1>3, <1>7 DEF Open
<1>8. CASE SyncCreate \/ SyncCut \/ SyncAppend \/ SyncClear \/ SyncExisting
  BY <1>4, <1>8 DEF SyncCreate, SyncCut, SyncAppend, SyncClear, SyncExisting
<1>9. CASE \E payload \in Payloads : AppendRecord(payload)
  BY <1>1, <1>9 DEF AppendRecord
<1>10. CASE Records
  BY <1>10 DEF Records
<1>11. CASE Clear
  BY <1>2, <1>3, <1>11 DEF Clear
<1>12. CASE Crash
  BY <1>5, <1>12 DEF Crash
<1> QED
  BY <1>6, <1>7, <1>8, <1>9, <1>10, <1>11, <1>12

\* The log's Vfs instance meets the Vfs assumptions, stated as VA names them.
THEOREM VAAssumptions ==
    /\ LogPaths \subseteq Nat \ {0}
    /\ VA!IsFiniteSet(LogPaths)
    /\ LogValues # {} /\ <<>> \in LogValues /\ <<"0">> \in LogValues
    /\ LogValues \subseteq Seq(STRING)
    /\ DOMAIN LogParents = LogPaths
    /\ \A p \in LogPaths : LogParents[p] = 0 \/ LogParents[p] \in LogPaths
    /\ LogStaging \subseteq LogPaths
    /\ \A move \in LogMoves : \E pair \in move.pairs : pair.old = move.from /\ pair.new = move.to
    /\ \A move \in LogMoves : \A a, b \in move.pairs : a.new = b.new => a = b
    /\ \A move \in LogMoves : \A a, b \in move.pairs : a.old # b.new
    /\ "none" \in {"none", "file-sync-skips-data", "rename-mixes-destination",
                   "append-loses-prefix", "publish-skips-data", "dir-sync-keeps-staging"}
    /\ VA!MaxLen \in Nat /\ \A v \in LogValues : Len(v) <= VA!MaxLen
    /\ \A p \in LogPaths : p \notin VA!Ancestors(p)
    /\ \A move \in VA!AvailableMoves : \A pair \in move.pairs : pair.old \in VA!Below(move.from)
<1>1. VA!IsFiniteSet(LogPaths)
  <2>1. IsFiniteSet(LogPaths)
    BY VfsInstanceAssumptions
  <2> QED
    BY <2>1, Zenon DEF VA!IsFiniteSet, IsFiniteSet
<1>2. VA!AvailableMoves = {}
  BY VfsInstanceAssumptions DEF VA!AvailableMoves
<1>3. \A p \in LogPaths : p \notin VA!Ancestors(p)
  BY VfsInstanceAssumptions, BridgeTree
<1>4. VA!MaxLen \in Nat /\ \A v \in LogValues : Len(v) <= VA!MaxLen
  BY VfsInstanceAssumptions, BridgeValues
<1> QED
  BY <1>1, <1>2, <1>3, <1>4, VfsInstanceAssumptions

\* The Vfs invariants the record log's file keeps.
RecordVfsInvariant == VA!TypeInvariant /\ VA!RecordedSyncFacts /\ VA!AppendInvariant

THEOREM RecordVfsInit == Init => RecordVfsInvariant
<1> SUFFICES ASSUME Init PROVE RecordVfsInvariant
  OBVIOUS
<1>1. VA!Init
  BY BridgeInit DEF Init
<1> QED
  BY <1>1, VAAssumptions, VA!TypesInit, VA!SyncFactsInit, VA!AppendInitiation DEF RecordVfsInvariant

THEOREM RecordVfsStep ==
    ASSUME Fault = "none"
    PROVE RecordVfsInvariant /\ [Next]_vars => RecordVfsInvariant'
<1> SUFFICES ASSUME RecordVfsInvariant, [Next]_vars PROVE RecordVfsInvariant'
  OBVIOUS
<1>1. [VA!Next]_VA!vars
  <2>1. CASE Next
    BY <2>1, RecordStepVfs DEF VA!vars, vfsVars
  <2>2. CASE UNCHANGED vars
    BY <2>2 DEF vars, VA!vars, vfsVars
  <2> QED
    BY <2>1, <2>2
<1>2. VA!TypedState
  BY VAAssumptions, VA!TypeInvariantUnfold DEF RecordVfsInvariant
<1>3. VA!TypeInvariant'
  BY <1>1, VAAssumptions, VA!TypesStep DEF RecordVfsInvariant
<1>4. VA!RecordedSyncFacts'
  BY <1>1, <1>2, VAAssumptions, VA!SyncFactsInduction DEF RecordVfsInvariant
<1>5. VA!AppendInvariant'
  BY <1>1, <1>2, VAAssumptions, VA!AppendInduction DEF RecordVfsInvariant
<1> QED
  BY <1>3, <1>4, <1>5 DEF RecordVfsInvariant

THEOREM RecordVfsAlways ==
    ASSUME Fault = "none"
    PROVE Spec => []RecordVfsInvariant
  BY PTL, RecordVfsInit, RecordVfsStep DEF Spec

\* An interrupted append keeps the log's synced bytes through a record crash.
RecordAppendCrash == Crash => VA!AppendCrash

THEOREM RecordAppendCrashStep == RecordVfsInvariant => RecordAppendCrash
<1> SUFFICES ASSUME RecordVfsInvariant, Crash PROVE VA!AppendCrash
  BY DEF RecordAppendCrash
<1>1. VA!Crash
  BY BridgeCrash DEF Crash
<1>2. VA!TypedState
  BY VAAssumptions, VA!TypeInvariantUnfold DEF RecordVfsInvariant
<1> QED
  BY <1>1, <1>2, VAAssumptions, VA!AppendCrashConsequent DEF RecordVfsInvariant

THEOREM RecordAppendCrashAlways ==
    ASSUME Fault = "none"
    PROVE Spec => [][RecordAppendCrash]_vars
  BY PTL, RecordVfsAlways, RecordAppendCrashStep

=============================================================================
