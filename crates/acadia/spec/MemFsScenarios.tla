\* Copyright (c) Michael Grier.
------------------------- MODULE MemFsScenarios --------------------------
(***************************************************************************)
(* Deterministic reachability scenarios for MemFsDurability. Each one is  *)
(* also a Rust bridge scenario; a witness proves that the reference model   *)
(* reaches the bug shape the bridge must reproduce against MemFs.          *)
(***************************************************************************)
EXTENDS MemFsDurability

CONSTANT Scenario
CONSTANT MaxSteps
ASSUME Scenario \in {"double-name", "replace-file", "carried-move", "unnamed-child",
                     "remove-tree-unsynced", "remove-tree-synced", "remove-tree-recreate",
                     "remove-tree-recreate-in-place",
                     "remove-empty-recreate", "moved-descendant-sync",
                     "moved-unnamed-child", "file-over-unnamed-dir",
                     "rename-over-stale-mark", "rename-keeps-old-dst", "rename-over-file",
                     "rename-recreate-source", "append-crash", "truncate-crash", "copy-rename",
                     "publication-crash", "root-sync"}
ASSUME MaxSteps \in Nat

VARIABLE steps
ScenarioVars == <<vars, steps>>
Step(action) == steps < MaxSteps /\ action /\ steps' = steps + 1 /\ UNCHANGED contract

MoveFromTo(from, to) == Move(CHOOSE move \in AvailableMoves :
    move.from = from /\ move.to = to)

DoubleNameNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(2))
      [] steps = 3 -> Step(CreateDir(3))
      [] steps = 4 -> Step(SyncDir(1))
      [] steps = 5 -> Step(CreateFile(4, "A"))
      [] steps = 6 -> Step(SyncFile(4))
      [] steps = 7 -> Step(SyncDir(2))
      [] steps = 8 -> Step(MoveFromTo(4, 5))
      [] steps = 9 -> Step(SyncDir(3))
      [] steps = 10 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

ReplaceFileNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateFile(6, "A"))
      [] steps = 3 -> Step(SyncFile(6))
      [] steps = 4 -> Step(SyncDir(1))
      [] steps = 5 -> Step(RemoveFile(6))
      [] steps = 6 -> Step(CreateDir(6))
      [] steps = 7 -> Step(CreateFile(11, "B"))
      [] steps = 8 -> Step(SyncFile(11))
      [] steps = 9 -> Step(SyncDir(6))
      [] steps = 10 -> Step(SyncDir(1))
      [] steps = 11 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

RenameOverFileNext ==
    IF steps < 8 THEN DoubleNameNext
    ELSE CASE steps = 8 -> Step(CreateDir(5))
           [] steps = 9 -> Step(RemoveEmptyDir(5))
           [] steps = 10 -> Step(CreateFile(5, "B"))
           [] steps = 11 -> Step(SyncFile(5))
           [] steps = 12 -> Step(SyncDir(3))
           [] steps = 13 -> Step(MoveFromTo(4, 5))
           [] steps = 14 -> Step(SyncDir(3))
           [] steps = 15 -> Step(SyncDir(2))
           [] steps = 16 -> Step(Crash)
           [] OTHER -> UNCHANGED ScenarioVars

CarriedMoveNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(8))
      [] steps = 3 -> Step(CreateDir(9))
      [] steps = 4 -> Step(CreateFile(10, "A"))
      [] steps = 5 -> Step(SyncFile(10))
      [] steps = 6 -> Step(SyncDir(9))
      [] steps = 7 -> Step(SyncDir(8))
      [] steps = 8 -> Step(SyncDir(1))
      [] steps = 9 -> Step(MoveFromTo(8, 6))
      [] steps = 10 -> Step(SyncDir(6))
      [] steps = 11 -> Step(SyncDir(1))
      [] steps = 12 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

UnnamedChildNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(6))
      [] steps = 3 -> Step(CreateDir(13))
      [] steps = 4 -> Step(CreateFile(14, "A"))
      [] steps = 5 -> Step(SyncFile(14))
      [] steps = 6 -> Step(SyncDir(13))
      [] steps = 7 -> Step(SyncDir(1))
      [] steps = 8 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

DurableTreeSteps ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(6))
      [] steps = 3 -> Step(CreateDir(11))
      [] steps = 4 -> Step(CreateFile(12, "A"))
      [] steps = 5 -> Step(SyncFile(12))
      [] steps = 6 -> Step(SyncDir(11))
      [] steps = 7 -> Step(SyncDir(6))
      [] steps = 8 -> Step(SyncDir(1))
      [] steps = 9 -> Step(RemoveTree(6))
      [] OTHER -> UNCHANGED ScenarioVars

RemoveTreeUnsyncedNext ==
    IF steps < 10 THEN DurableTreeSteps
    ELSE CASE steps = 10 -> Step(Crash)
           [] OTHER -> UNCHANGED ScenarioVars

RemoveTreeSyncedNext ==
    IF steps < 10 THEN DurableTreeSteps
    ELSE CASE steps = 10 -> Step(SyncDir(1))
           [] steps = 11 -> Step(Crash)
           [] OTHER -> UNCHANGED ScenarioVars

MovedTreeSteps ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(8))
      [] steps = 3 -> Step(CreateDir(9))
      [] steps = 4 -> Step(CreateFile(10, "A"))
      [] steps = 5 -> Step(SyncFile(10))
      [] steps = 6 -> Step(SyncDir(9))
      [] steps = 7 -> Step(SyncDir(8))
      [] steps = 8 -> Step(SyncDir(1))
      [] steps = 9 -> Step(MoveFromTo(8, 6))
      [] OTHER -> UNCHANGED ScenarioVars

RemoveTreeRecreateNext ==
    IF steps < 10 THEN MovedTreeSteps
    ELSE CASE steps = 10 -> Step(RemoveTree(6))
           [] steps = 11 -> Step(CreateDir(6))
           [] steps = 12 -> Step(SyncDir(1))
           [] steps = 13 -> Step(Crash)
           [] OTHER -> UNCHANGED ScenarioVars

RemoveTreeRecreateInPlaceNext ==
    IF steps < 10 THEN DurableTreeSteps
    ELSE CASE steps = 10 -> Step(CreateDir(6))
           [] steps = 11 -> Step(SyncDir(1))
           [] steps = 12 -> Step(Crash)
           [] OTHER -> UNCHANGED ScenarioVars

RenameRecreateSourceNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(8))
      [] steps = 3 -> Step(CreateDir(9))
      [] steps = 4 -> Step(CreateFile(10, "A"))
      [] steps = 5 -> Step(SyncFile(10))
      [] steps = 6 -> Step(SyncDir(9))
      [] steps = 7 -> Step(SyncDir(8))
      [] steps = 8 -> Step(MoveFromTo(8, 6))
      [] steps = 9 -> Step(CreateDir(8))
      [] steps = 10 -> Step(SyncDir(6))
      [] steps = 11 -> Step(SyncDir(1))
      [] steps = 12 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

MovedDescendantSyncNext ==
    IF steps < 10 THEN MovedTreeSteps
    ELSE CASE steps = 10 -> Step(SyncDir(11))
           [] steps = 11 -> Step(SyncDir(1))
           [] steps = 12 -> Step(Crash)
           [] OTHER -> UNCHANGED ScenarioVars

MovedUnnamedChildNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(8))
      [] steps = 3 -> Step(SyncDir(8))
      [] steps = 4 -> Step(SyncDir(1))
      [] steps = 5 -> Step(CreateDir(9))
      [] steps = 6 -> Step(CreateFile(10, "A"))
      [] steps = 7 -> Step(SyncFile(10))
      [] steps = 8 -> Step(SyncDir(9))
      [] steps = 9 -> Step(MoveFromTo(8, 6))
      [] steps = 10 -> Step(SyncDir(1))
      [] steps = 11 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

FileOverUnnamedDirNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(6))
      [] steps = 3 -> Step(SyncDir(6))
      [] steps = 4 -> Step(RemoveEmptyDir(6))
      [] steps = 5 -> Step(CreateFile(6, "A"))
      [] steps = 6 -> Step(SyncFile(6))
      [] steps = 7 -> Step(SyncDir(1))
      [] steps = 8 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

RenameOverStaleMarkNext ==
    IF steps < 9 THEN MovedTreeSteps
    ELSE CASE steps = 9 -> Step(CreateDir(6))
           [] steps = 10 -> Step(CreateDir(11))
           [] steps = 11 -> Step(SyncDir(11))
           [] steps = 12 -> Step(RemoveEmptyDir(11))
           [] steps = 13 -> Step(MoveFromTo(8, 6))
           [] steps = 14 -> Step(SyncDir(1))
           [] steps = 15 -> Step(Crash)
           [] OTHER -> UNCHANGED ScenarioVars

RenameKeepsOldDstNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(6))
      [] steps = 3 -> Step(CreateDir(11))
      [] steps = 4 -> Step(SyncDir(6))
      [] steps = 5 -> Step(SyncDir(1))
      [] steps = 6 -> Step(RemoveEmptyDir(11))
      [] steps = 7 -> Step(CreateDir(8))
      [] steps = 8 -> Step(SyncDir(1))
      [] steps = 9 -> Step(CreateDir(9))
      [] steps = 10 -> Step(CreateFile(10, "A"))
      [] steps = 11 -> Step(SyncFile(10))
      [] steps = 12 -> Step(SyncDir(9))
      [] steps = 13 -> Step(MoveFromTo(8, 6))
      [] steps = 14 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

RemoveEmptyRecreateNext ==
    IF steps < 10 THEN MovedTreeSteps
    ELSE CASE steps = 10 -> Step(RemoveFile(12))
           [] steps = 11 -> Step(RemoveEmptyDir(11))
           [] steps = 12 -> Step(RemoveEmptyDir(6))
           [] steps = 13 -> Step(CreateDir(6))
           [] steps = 14 -> Step(SyncDir(1))
           [] steps = 15 -> Step(Crash)
           [] OTHER -> UNCHANGED ScenarioVars

AppendCrashNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(AppendFile(2, "41", "41"))
      [] steps = 3 -> Step(SyncDir(1))
      [] steps = 4 -> Step(SyncFile(2))
      [] steps = 5 -> Step(AppendFile(2, "42", "4142"))
      [] steps = 6 -> Step(Crash)
      [] steps = 7 -> Step(AppendFile(2, "42", "4142"))
      [] steps = 8 -> Step(SyncFile(2))
      [] steps = 9 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

TruncateCrashNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateFile(2, "4142"))
      [] steps = 3 -> Step(SyncFile(2))
      [] steps = 4 -> Step(SyncDir(1))
      [] steps = 5 -> Step(TruncateFile(2, 1, "41"))
      [] steps = 6 -> Step(Crash)
      [] steps = 7 -> Step(TruncateFile(2, 1, "41"))
      [] steps = 8 -> Step(SyncFile(2))
      [] steps = 9 -> Step(TruncateFile(2, 2, "4100"))
      [] steps = 10 -> Step(Crash)
      [] steps = 11 -> Step(TruncateFile(2, 0, ""))
      [] steps = 12 -> Step(SyncFile(2))
      [] steps = 13 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

CopyRenameNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(CreateDir(2))
      [] steps = 3 -> Step(CreateDir(3))
      [] steps = 4 -> Step(SyncDir(1))
      [] steps = 5 -> Step(CreateFile(4, "41"))
      [] steps = 6 -> Step(SyncFile(4))
      [] steps = 7 -> Step(SyncDir(2))
      [] steps = 8 -> Step(CopyFile(4, 5, "41"))
      [] steps = 9 -> Step(SyncDir(3))
      [] steps = 10 -> Step(Crash)
      [] steps = 11 -> Step(CopyFile(4, 5, "41"))
      [] steps = 12 -> Step(SyncFile(5))
      [] steps = 13 -> Step(MoveFromTo(4, 5))
      [] steps = 14 -> Step(SyncDir(2))
      [] steps = 15 -> Step(SyncDir(3))
      [] steps = 16 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

PublicationCrashNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(PublishNew(2, "41"))
      [] steps = 3 -> Step(Crash)
      [] steps = 4 -> Step(PublishNew(2, "42"))
      [] steps = 5 -> Step(SyncDir(1))
      [] steps = 6 -> Step(Crash)
      [] steps = 7 -> Step(RemoveFile(2))
      [] steps = 8 -> Step(SyncDir(1))
      [] steps = 9 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

RootSyncNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(CreateDir(2))
      [] steps = 2 -> Step(SyncDir(1))
      [] steps = 3 -> Step(RemoveTree(1))
      [] steps = 4 -> Step(CreateFile(1, "41"))
      [] steps = 5 -> Step(SyncRootFile(1))
      [] steps = 6 -> Step(Crash)
      [] steps = 7 -> Step(WriteFile(1, "42"))
      [] steps = 8 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

ScenarioNext ==
    CASE Scenario = "double-name" -> DoubleNameNext
      [] Scenario = "replace-file" -> ReplaceFileNext
    [] Scenario = "rename-over-file" -> RenameOverFileNext
      [] Scenario = "carried-move" -> CarriedMoveNext
      [] Scenario = "unnamed-child" -> UnnamedChildNext
      [] Scenario = "remove-tree-unsynced" -> RemoveTreeUnsyncedNext
      [] Scenario = "remove-tree-synced" -> RemoveTreeSyncedNext
      [] Scenario = "remove-tree-recreate" -> RemoveTreeRecreateNext
      [] Scenario = "remove-tree-recreate-in-place" -> RemoveTreeRecreateInPlaceNext
      [] Scenario = "remove-empty-recreate" -> RemoveEmptyRecreateNext
      [] Scenario = "moved-descendant-sync" -> MovedDescendantSyncNext
      [] Scenario = "rename-recreate-source" -> RenameRecreateSourceNext
      [] Scenario = "moved-unnamed-child" -> MovedUnnamedChildNext
      [] Scenario = "file-over-unnamed-dir" -> FileOverUnnamedDirNext
      [] Scenario = "rename-over-stale-mark" -> RenameOverStaleMarkNext
      [] Scenario = "rename-keeps-old-dst" -> RenameKeepsOldDstNext
      [] Scenario = "append-crash" -> AppendCrashNext
      [] Scenario = "truncate-crash" -> TruncateCrashNext
      [] Scenario = "copy-rename" -> CopyRenameNext
      [] Scenario = "publication-crash" -> PublicationCrashNext
      [] Scenario = "root-sync" -> RootSyncNext
      [] OTHER -> UNCHANGED ScenarioVars

ScenarioInit == Init /\ steps = 0
ScenarioSpec == ScenarioInit /\ [][ScenarioNext]_ScenarioVars

SourceInodeSurvives == live[4] = Absent /\ live[5] = File(1) /\ liveData[1] = "A"
At(p, value) == live[p].kind = "file" /\ ReadData(liveData, live[p].inode) = value

\* Audience: internal.
ScenarioWitness_AppendCrash == ~(Scenario = "append-crash" /\ steps = 10 /\ At(2, "4142"))

\* Audience: internal.
ScenarioWitness_TruncateCrash == ~(Scenario = "truncate-crash" /\ steps = 14 /\ At(2, ""))

\* Audience: internal.
ScenarioWitness_CopyRename == ~(
    Scenario = "copy-rename" /\ steps = 17 /\ live[4] = Absent /\ At(5, "41"))

\* Audience: internal.
ScenarioWitness_PublicationCrash == ~(
    Scenario = "publication-crash" /\ steps = 10 /\ live[2] = Absent)

\* Audience: internal.
ScenarioWitness_RootSync == ~(
    Scenario = "root-sync" /\ steps = 9 /\ At(1, "41") /\ live[2] = Absent)

\* Audience: internal.
ScenarioWitness_RenameOverFile == ~(Scenario = "rename-over-file" /\ steps = 17 /\ SourceInodeSurvives)

\* Audience: internal.
ScenarioWitness_DoubleNameAfterCrash == ~(
    /\ Scenario = "double-name"
    /\ steps = 11
    /\ live[4] = live[5]
    /\ live[4].kind = "file"
)

\* Audience: internal.
ScenarioWitness_FileReplacedByDirectory == ~(
    /\ Scenario = "replace-file"
    /\ steps = 12
    /\ live[6] = Directory
    /\ live[11].kind = "file"
    /\ liveData[live[11].inode] = "B"
)

\* Audience: internal.
ScenarioWitness_CarriedMoveSurvives == ~(
    /\ Scenario = "carried-move"
    /\ steps = 13
    /\ live[6] = Directory
    /\ live[11] = Directory
    /\ live[12].kind = "file"
    /\ liveData[live[12].inode] = "A"
    /\ live[8] = Absent
)

\* Audience: internal.
ScenarioWitness_UnnamedChildLost == ~(
    /\ Scenario = "unnamed-child"
    /\ steps = 9
    /\ live[6] = Directory
    /\ live[13] = Absent
    /\ live[14] = Absent
)

\* Audience: internal.
ScenarioWitness_UnsyncedRemovalUndone == ~(
    /\ Scenario = "remove-tree-unsynced"
    /\ steps = 11
    /\ live[6] = Directory
    /\ live[11] = Directory
    /\ live[12].kind = "file"
    /\ liveData[live[12].inode] = "A"
)

\* Audience: internal.
ScenarioWitness_SyncedRemovalSurvives == ~(
    /\ Scenario = "remove-tree-synced"
    /\ steps = 12
    /\ live[1] = Directory
    /\ live[6] = Absent
    /\ live[11] = Absent
    /\ live[12] = Absent
)

\* Audience: internal.
ScenarioWitness_RecreatedAfterRemovalEmpty == ~(
    /\ Scenario = "remove-tree-recreate"
    /\ steps = 14
    /\ live[6] = Directory
    /\ live[11] = Absent
    /\ live[12] = Absent
    /\ live[8] = Absent
)

\* Audience: internal.
ScenarioWitness_RecreatedInPlaceEmpty == ~(
    /\ Scenario = "remove-tree-recreate-in-place"
    /\ steps = 13
    /\ live[6] = Directory
    /\ live[11] = Absent
    /\ live[12] = Absent
)

\* Audience: internal.
ScenarioWitness_RecreatedAfterEmptyRemovalEmpty == ~(
    /\ Scenario = "remove-empty-recreate"
    /\ steps = 16
    /\ live[6] = Directory
    /\ live[11] = Absent
    /\ live[12] = Absent
    /\ live[8] = Absent
)

\* Audience: internal.
ScenarioWitness_MovedDescendantSyncKeepsContents == ~(
    /\ Scenario = "moved-descendant-sync"
    /\ steps = 13
    /\ live[6] = Directory
    /\ live[11] = Directory
    /\ live[12].kind = "file"
    /\ liveData[live[12].inode] = "A"
    /\ live[8] = Absent
)

\* Audience: internal.
ScenarioWitness_MovedUnnamedChildLost == ~(
    /\ Scenario = "moved-unnamed-child"
    /\ steps = 12
    /\ live[6] = Directory
    /\ live[11] = Absent
    /\ live[12] = Absent
    /\ live[8] = Absent
)

\* Audience: internal.
ScenarioWitness_FileOverUnnamedDirSurvives == ~(
    /\ Scenario = "file-over-unnamed-dir"
    /\ steps = 9
    /\ live[6].kind = "file"
    /\ liveData[live[6].inode] = "A"
)

\* Audience: internal.
ScenarioWitness_RenameOverStaleMarkKeepsSubtree == ~(
    /\ Scenario = "rename-over-stale-mark"
    /\ steps = 16
    /\ live[6] = Directory
    /\ live[11] = Directory
    /\ live[12].kind = "file"
    /\ liveData[live[12].inode] = "A"
    /\ live[8] = Absent
)

\* Audience: internal.
ScenarioWitness_RenameRecreateSourceEmpty == ~(
    /\ Scenario = "rename-recreate-source"
    /\ steps = 13
    /\ live[6] = Directory /\ live[11] = Directory /\ live[12].kind = "file"
    /\ liveData[live[12].inode] = "A"
    /\ live[8] = Directory /\ live[9] = Absent /\ live[10] = Absent
)

\* Audience: internal.
ScenarioWitness_RenameKeepsOldDstChild == ~(
    /\ Scenario = "rename-keeps-old-dst"
    /\ steps = 15
    /\ live[6] = Directory
    /\ live[11] = Directory
    /\ live[12] = Absent
    /\ live[8] = Directory
    /\ live[9] = Absent
)

\* Audience: internal.
ScenarioExpected ==
    /\ CASE Scenario = "append-crash" ->
            /\ (steps = 6) => At(2, "4142")
            /\ (steps = 7) => At(2, "41")
            /\ (steps = 10) => At(2, "4142")
         [] Scenario = "truncate-crash" ->
            /\ (steps = 6) => At(2, "41")
            /\ (steps = 7) => At(2, "4142")
            /\ (steps = 10) => At(2, "4100")
            /\ (steps = 11) => At(2, "41")
            /\ (steps = 14) => At(2, "")
         [] Scenario = "copy-rename" ->
            /\ (steps = 9) => At(4, "41") /\ At(5, "41") /\ live[4].inode # live[5].inode
            /\ (steps = 11) => At(4, "41") /\ At(5, "")
            /\ (steps = 13) => At(5, "41")
            /\ (steps = 17) => live[4] = Absent /\ At(5, "41") /\ live[5] = File(1)
         [] Scenario = "publication-crash" ->
            /\ (steps = 4) => live[2] = Absent
            /\ (steps = 7) => At(2, "42")
            /\ (steps = 10) => live[2] = Absent
         [] Scenario = "root-sync" ->
            /\ (steps = 6) => At(1, "41") /\ live[2] = Absent
            /\ (steps = 9) => At(1, "41") /\ live[2] = Absent
         [] OTHER -> TRUE
    /\ (Scenario = "rename-over-file" /\ steps = 9) => ~ENABLED MoveFromTo(4, 5)
    /\ (Scenario = "rename-over-file" /\ steps = 17) => SourceInodeSurvives
    /\ (Scenario = "double-name" /\ steps = 11) =>
        /\ live[4] = live[5]
        /\ live[4].kind = "file"
    /\ (Scenario = "replace-file" /\ steps = 12) =>
        /\ live[6] = Directory
        /\ live[11].kind = "file"
        /\ liveData[live[11].inode] = "B"
    /\ (Scenario = "carried-move" /\ steps = 13) =>
        /\ live[6] = Directory
        /\ live[11] = Directory
        /\ live[12].kind = "file"
        /\ liveData[live[12].inode] = "A"
        /\ live[8] = Absent
    /\ (Scenario = "unnamed-child" /\ steps = 9) =>
        /\ live[6] = Directory
        /\ live[13] = Absent
        /\ live[14] = Absent
    /\ (Scenario = "remove-tree-unsynced" /\ steps = 11) =>
        /\ live[6] = Directory
        /\ live[11] = Directory
        /\ live[12].kind = "file"
        /\ liveData[live[12].inode] = "A"
    /\ (Scenario = "remove-tree-synced" /\ steps = 12) =>
        /\ live[1] = Directory
        /\ live[6] = Absent
        /\ live[11] = Absent
        /\ live[12] = Absent
    /\ (Scenario = "remove-tree-recreate" /\ steps = 14) =>
        /\ live[6] = Directory
        /\ live[11] = Absent
        /\ live[12] = Absent
        /\ live[8] = Absent
    /\ (Scenario = "remove-tree-recreate-in-place" /\ steps = 13) =>
        /\ live[6] = Directory
        /\ live[11] = Absent
        /\ live[12] = Absent
    /\ (Scenario = "remove-empty-recreate" /\ steps = 16) =>
        /\ live[6] = Directory
        /\ live[11] = Absent
        /\ live[12] = Absent
        /\ live[8] = Absent
    /\ (Scenario = "moved-descendant-sync" /\ steps = 13) =>
        /\ live[6] = Directory
        /\ live[11] = Directory
        /\ live[12].kind = "file"
        /\ liveData[live[12].inode] = "A"
        /\ live[8] = Absent
    /\ (Scenario = "moved-unnamed-child" /\ steps = 12) =>
        /\ live[6] = Directory
        /\ live[11] = Absent
        /\ live[12] = Absent
        /\ live[8] = Absent
    /\ (Scenario = "file-over-unnamed-dir" /\ steps = 9) =>
        /\ live[6].kind = "file"
        /\ liveData[live[6].inode] = "A"
    /\ (Scenario = "rename-over-stale-mark" /\ steps = 16) =>
        /\ live[6] = Directory
        /\ live[11] = Directory
        /\ live[12].kind = "file"
        /\ liveData[live[12].inode] = "A"
        /\ live[8] = Absent
    /\ (Scenario = "rename-recreate-source" /\ steps = 9) =>
        /\ CarriedAt(8) = NoSnapshot /\ CarriedAt(9) = NoSnapshot
        /\ SnapshotAt(CarriedAt(11), 11) = Directory /\ SnapshotAt(CarriedAt(11), 12).kind = "file"
    /\ (Scenario = "rename-recreate-source" /\ steps = 13) =>
        /\ live[6] = Directory /\ live[11] = Directory /\ live[12].kind = "file"
        /\ liveData[live[12].inode] = "A"
        /\ live[8] = Directory /\ live[9] = Absent /\ live[10] = Absent
    /\ (Scenario = "rename-keeps-old-dst" /\ steps = 15) =>
        /\ live[6] = Directory
        /\ live[11] = Directory
        /\ live[12] = Absent
        /\ live[8] = Directory
        /\ live[9] = Absent

=============================================================================
