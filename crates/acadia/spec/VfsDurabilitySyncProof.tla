\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilitySyncProof ----------------------
(***************************************************************************)
(* Inductive facts for synced file data and durable parent names.          *)
(* The exact model remains the action and crash oracle.                    *)
(***************************************************************************)
EXTENDS VfsDurability

VARIABLE step

SyncValues == {<<>>, <<"A">>, <<"B">>, <<"0">>}
SyncNodes == {Absent} \cup {File(Known(v)) : v \in Values} \cup {File(Unknown)}
SyncData == {NoData} \cup {Known(v) : v \in Values} \cup {Unknown}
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
SyncScaleNext == step = 0 /\ (\E p \in Paths : SyncFile(p)) /\ step' = 1
SyncExactNext == Next /\ step' = step
SyncParentNext == step = 0 /\ SyncInvariant /\ step' = 1 /\
    (\E p \in Paths : Parent(p) # 0 /\ SyncDir(Parent(p)))

\* Audience: internal. The named sync and crash consequents are checked together.
SyncObligations == SyncedFileStep /\ (Crash => SyncedFileCrash)

\* Audience: internal. A root file reaches the settled durable-data state.
Witness_SyncedRoot == ~(step = 1 /\ \E p \in Paths : Parent(p) = 0 /\ SyncEligible(p)
    /\ live[p] = durable[p] /\ durable[p] = File(synced[p]))

\* Audience: internal. A nested file reaches the settled state with durable parent names.
Witness_SyncedNested == ~(step = 1 /\ \E p \in Paths : Parent(p) # 0 /\ Named(p, durable)
    /\ SyncEligible(p) /\ live[p] = durable[p])

\* Audience: internal. Syncing a parent names the child and installs its recorded data.
Witness_ParentSync == ~(step = 1 /\ \E p \in Paths : Parent(p) # 0 /\
    durable[Parent(p)] = Directory /\ live[p].kind = "file" /\ synced[p].kind = "data" /\
    durable[p] = File(synced[p]) /\ same[p])

\* Audience: internal. A durable child can be settled while its parent name is not durable.
Witness_UnsyncedParent == ~(step = 0 /\ \E p \in Paths : Parent(p) # 0 /\ ~Named(p, durable)
    /\ SyncEligible(p) /\ live[p] = durable[p])

=============================================================================
