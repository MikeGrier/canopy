\* Copyright (c) Michael Grier.
-------------------------- MODULE RecordLogProof --------------------------
(***************************************************************************)
(* A finite arbitrary-state harness and the exact record action            *)
(* consequents. The baseline disables frame append; later items add frame  *)
(* values.                                                                 *)
(***************************************************************************)
EXTENDS RecordLog

VARIABLE step

HarnessValues == {<<>>}
At(node) == [p \in LogPaths |-> node]
PendingWrite == [p \in LogPaths |-> "write"]
PendingAppend == [p \in LogPaths |-> "append"]
Same == [p \in LogPaths |-> TRUE]

HarnessAbsent ==
    /\ vfsLive = Vfs!Empty /\ vfsDurable = Vfs!Empty
    /\ vfsSynced = Vfs!NoStaging /\ vfsSame = Vfs!NoSame
    /\ vfsPending = Vfs!NoPending /\ opened = FALSE /\ phase = "ready"
    /\ history = <<>> /\ acknowledged = <<>>

HarnessCreating ==
    /\ vfsLive = At(Vfs!File(Vfs!Known(<<>>))) /\ vfsDurable = Vfs!Empty
    /\ vfsSynced = Vfs!NoStaging /\ vfsSame = Vfs!NoSame
    /\ vfsPending = PendingAppend /\ opened = FALSE /\ phase = "create"
    /\ history = <<>> /\ acknowledged = <<>>

HarnessNamed ==
    /\ vfsLive = At(Vfs!File(Vfs!Known(<<>>)))
    /\ vfsDurable = At(Vfs!File(Vfs!Known(<<>>)))
    /\ vfsSynced = At(Vfs!Known(<<>>)) /\ vfsSame = Same
    /\ vfsPending \in {Vfs!NoPending, PendingWrite}
    /\ (phase = "ready" /\ vfsPending = Vfs!NoPending)
       \/ (phase = "clear" /\ vfsPending = PendingWrite)
    /\ opened \in BOOLEAN
    /\ history \in {<<>>} \cup {<<p>> : p \in Payloads}
    /\ acknowledged \in {<<>>} \cup {<<p>> : p \in Payloads}

\* Audience: internal. The finite baseline domain is closed by the exact next relation.
HarnessInvariant ==
    /\ (HarnessAbsent \/ HarnessCreating \/ HarnessNamed)
    /\ vfsStaging = Vfs!NoStaging /\ observed = EmptyRead /\ TypeOK

HarnessArbitraryState ==
    HarnessNamed /\ opened = FALSE /\ phase = "ready" /\ history # <<>> /\ acknowledged = <<>>

HarnessInit == HarnessInvariant /\ step = 0
HarnessModelInit == Init /\ step = 0
HarnessStutter == UNCHANGED <<vars, step>>
HarnessNext == step = 0 /\ HarnessInvariant /\ Next /\ step' = 1
ExactNext == Next /\ step' = step

HarnessMutant ==
    step = 0 /\ HarnessArbitraryState /\ step' = 1 /\ history' = <<"bad">>
    /\ UNCHANGED <<vfsVars, acknowledged, opened, phase, observed>>

RecordActionObligations ==
    /\ (Crash => CrashPrefixStep)
    /\ TornTailState
    /\ OpenCutStep /\ SyncCutStep /\ SyncCreateStep /\ SyncClearStep

\* Audience: internal. The exact model satisfies all record action consequents together.
RecordObligations == [][RecordActionObligations]_vars

=============================================================================
