\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilityWitness -----------------------
(***************************************************************************)
(* Fixed scenarios expose each permission of the durability contract.      *)
(***************************************************************************)
EXTENDS VfsDurability

CONSTANTS
    \* @type: Str;
    Scenario,
    \* @type: Int;
    MaxSteps
ASSUME Scenario \in {"unsynced", "append", "rename", "publish", "rename-write-append"}
ASSUME MaxSteps \in Nat

VARIABLE
    \* @type: Int;
    steps
ScenarioVars == <<vars, steps>>
ScenarioInit == Init /\ steps = 0
Step(action) == steps < MaxSteps /\ action /\ steps' = steps + 1

WitnessValues == {<<>>, <<"A">>, <<"B">>, <<"C">>, <<"A","B">>,
                  <<"A","B","C">>, <<"B","C">>, <<"0">>}

UnsyncedNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(Write(2, <<"A">>))
      [] steps = 3 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

AppendNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(Write(2, <<"A">>))
      [] steps = 3 -> Step(SyncFile(2))
      [] steps = 4 -> Step(SyncDir(1))
      [] steps = 5 -> Step(AppendFile(2, <<"B","C">>))
      [] steps = 6 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

RenameNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(Write(2, <<"A">>))
      [] steps = 3 -> Step(SyncFile(2))
      [] steps = 4 -> Step(Write(3, <<"B">>))
      [] steps = 5 -> Step(SyncFile(3))
      [] steps = 6 -> Step(SyncDir(1))
      [] steps = 7 -> Step(Rename(2, 3))
      [] steps = 8 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

PublishNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(PublishNew(2, <<"A">>))
      [] steps = 3 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

RenameWriteAppendNext ==
    CASE steps = 0 -> Step(CreateDir(1))
      [] steps = 1 -> Step(SyncDir(1))
      [] steps = 2 -> Step(Write(2, <<"A">>))
      [] steps = 3 -> Step(SyncFile(2))
      [] steps = 4 -> Step(SyncDir(1))
      [] steps = 5 -> Step(Write(2, <<"B">>))
      [] steps = 6 -> Step(Rename(2, 3))
      [] steps = 7 -> Step(AppendFile(3, <<>>))
      [] steps = 8 -> Step(SyncDir(1))
      [] steps = 9 -> Step(Crash)
      [] OTHER -> UNCHANGED ScenarioVars

ScenarioNext ==
    CASE Scenario = "unsynced" -> UnsyncedNext
      [] Scenario = "append" -> AppendNext
      [] Scenario = "rename" -> RenameNext
      [] Scenario = "publish" -> PublishNext
      [] Scenario = "rename-write-append" -> RenameWriteAppendNext
      [] OTHER -> UNCHANGED ScenarioVars
ScenarioSpec == ScenarioInit /\ [][ScenarioNext]_ScenarioVars

At(p, value) == live[p] = File(Known(value))

\* Audience: internal.
Witness_UnsyncedLost == ~(Scenario = "unsynced" /\ steps = 4 /\ live[2] = Absent)

\* Audience: internal.
Witness_UnsyncedKept == ~(Scenario = "unsynced" /\ steps = 4 /\ At(2, <<"A">>))

\* Audience: internal.
Witness_AppendTail == ~(Scenario = "append" /\ steps = 7 /\ At(2, <<"A","B">>))

\* Audience: internal.
Witness_RenameOld == ~(Scenario = "rename" /\ steps = 9 /\ At(3, <<"B">>))

\* Audience: internal.
Witness_RenameNew == ~(Scenario = "rename" /\ steps = 9 /\ At(3, <<"A">>))

\* Audience: internal.
Witness_Staging == ~(Scenario = "publish" /\ steps = 4 /\ At(3, <<"A">>))

\* Audience: internal.
Witness_Publication == ~(Scenario = "publish" /\ steps = 4 /\ At(2, <<"A">>))

\* Audience: internal.
Witness_RenameWriteAppend == ~(Scenario = "rename-write-append" /\ steps = 10 /\ At(3, <<"B">>))

=============================================================================
