\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilitySyncApalache -------------------
(***************************************************************************)
(* Finite Apalache facts for synced file data and durable parent names.   *)
(* The exact model remains the TLC oracle.                                 *)
(***************************************************************************)
EXTENDS VfsDurabilityApalache

VARIABLE
    \* @type: Int;
    step

\* @type: Set(Seq(Str));
SyncValues == {<<>>, <<"A">>, <<"B">>, <<"0">>}
\* @type: Seq(Str);
SyncZeroes == <<"0">>
RootAncestors == [p \in Paths |-> IF p = 1 THEN {q \in Paths : FALSE}
    ELSE IF p \in {2, 3} THEN {1} ELSE {1, 2}]
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
SyncNodes == {Absent} \cup {File(Known(v)) : v \in Values} \cup {File(Unknown)}
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
SyncData == {NoData} \cup {Known(v) : v \in Values} \cup {Unknown}
\* @type: (Int) => Set(Set(Int));
ParentSets(p) == {{}, Ancestors(p)} \cup {{a} : a \in Ancestors(p)}
LiveAt(p, node) == [q \in Paths |-> IF q = p THEN node
    ELSE IF q \in Ancestors(p) THEN Directory ELSE Absent]
DurableAt(p, node, parents) == [q \in Paths |-> IF q = p THEN node
    ELSE IF q \in parents THEN Directory ELSE Absent]
SyncedAt(p, data) == [q \in Paths |-> IF q = p THEN data ELSE NoData]
SameAt(p, flag) == [q \in Paths |-> IF q = p THEN flag ELSE FALSE]
PendingAt(p, status) == [q \in Paths |-> IF q = p THEN status ELSE "none"]

SyncEligible(p) == same[p] /\ durable[p].kind = "file" /\ pending[p] = "none"
    /\ synced[p].kind = "data"

\* Audience: internal. A settled synced file has the data recorded by its file sync.
SyncLiveData(p) == (live[p].kind = "file" /\ pending[p] = "none" /\ synced[p].kind = "data")
    => live[p] = File(synced[p])

\* Audience: internal. A settled durable file has the data recorded by its file sync.
SyncDurableData(p) == SyncEligible(p) => live[p].kind = "file" /\ durable[p] = File(synced[p])

\* Audience: internal. Durable parent names make the settled live and durable file agree.
SyncParentNames(p) == (Named(p, durable) /\ SyncEligible(p)) => live[p] = durable[p]

SyncFacts == \A p \in Paths : SyncLiveData(p) /\ SyncDurableData(p) /\ SyncParentNames(p)

\* Audience: internal. The finite arbitrary domain is closed by the exact next relation.
SyncInvariant == SyncFacts

SyncArbitraryInit ==
    /\ \E p \in Paths : \E liveNode \in SyncNodes, durableNode \in SyncNodes,
          data \in SyncData, flag \in BOOLEAN, status \in {"none", "write", "append"},
          parents \in ParentSets(p) :
        /\ live = LiveAt(p, liveNode) /\ durable = DurableAt(p, durableNode, parents)
        /\ synced = SyncedAt(p, data) /\ same = SameAt(p, flag)
        /\ pending = PendingAt(p, status) /\ staging = NoStaging
    /\ SyncInvariant /\ step = 0
SyncModelInit == Init /\ step = 0
SyncScaleInit == \E p \in Paths : Parent(p) # 0 /\
    live = LiveAt(p, File(Known(ScaleValue))) /\ durable = DurableAt(p, File(Known(<<"A">>)), Ancestors(p)) /\
    synced = SyncedAt(p, Known(<<"A">>)) /\ same = SameAt(p, TRUE) /\ pending = PendingAt(p, "write") /\
    staging = NoStaging /\ step = 0
proofVars == <<vars, step>>
SyncStutter == UNCHANGED <<vars, step>>
SyncProofNext == step = 0 /\ SyncInvariant /\ Next /\ step' = 1
SyncExactNext == Next /\ step' = step
SyncFileStep == step = 0 /\ (\E p \in Paths : SyncFile(p)) /\ step' = 1
SyncScaleNext == SyncFileStep
SyncDirStep == step = 0 /\ (\E p \in Paths : SyncDir(p)) /\ step' = 1
SyncApalacheNext == SyncFileStep \/ SyncDirStep
SyncCrashNext == step = 0 /\ Crash /\ step' = 1

SyncCrashInit == \E p \in Paths : Parent(p) # 0 /\
    live = LiveAt(p, File(Known(<<"A">>))) /\ durable = DurableAt(p, File(Known(<<"A">>)), Ancestors(p)) /\
    synced = SyncedAt(p, Known(<<"A">>)) /\ same = SameAt(p, TRUE) /\ pending = PendingAt(p, "none") /\
    staging = NoStaging /\ step = 0

SyncControlInit == \E p \in Paths : Parent(p) # 0 /\
    live = LiveAt(p, File(Known(<<"B">>))) /\ durable = DurableAt(p, File(Known(<<"A">>)), Ancestors(p)) /\
    synced = SyncedAt(p, Known(<<"A">>)) /\ same = SameAt(p, TRUE) /\ pending = PendingAt(p, "write") /\
    staging = NoStaging /\ step = 0

\* Audience: internal. The named sync and crash consequents are checked together.
SyncObligations == SyncedFileStep /\ (Crash => SyncedFileCrash)

\* Audience: internal. A root file reaches the settled durable-data state.
Witness_SyncedRoot == ~(step = 1 /\ \E p \in Paths : Parent(p) = 0 /\ SyncEligible(p)
    /\ live[p] = durable[p] /\ durable[p] = File(synced[p]))

\* Audience: internal. A nested file reaches the settled state with durable parent names.
Witness_SyncedNested == ~(step = 1 /\ \E p \in Paths : Parent(p) # 0 /\ Named(p, durable)
    /\ SyncEligible(p) /\ live[p] = durable[p])

\* Audience: internal. A durable child can be settled while its parent name is not durable.
Witness_UnsyncedParent == ~(step = 0 /\ \E p \in Paths : Parent(p) # 0 /\ ~Named(p, durable)
    /\ SyncEligible(p) /\ live[p] = durable[p])

=============================================================================
