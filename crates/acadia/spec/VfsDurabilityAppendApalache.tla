\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilityAppendApalache -----------------
(***************************************************************************)
(* Finite Apalache facts for an append's synced prefix and tail bound.    *)
(* The exact model remains the TLC oracle.                                 *)
(***************************************************************************)
EXTENDS VfsDurabilityApalache

VARIABLES
    \* @type: Int;
    step,
    \* @type: Int;
    target,
    \* @type: {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    beforeLive,
    \* @type: {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    beforeSynced

\* @type: Set(Seq(Str));
AppendValues == {<<>>, <<"A">>, <<"A", "B">>, <<"A", "B", "C">>, <<"0">>}
\* @type: Seq(Str);
AppendZeroes == <<"0", "0", "0">>
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
AppendNodes == {Absent} \cup {File(Known(v)) : v \in Values} \cup
    {File(TornData(<<"A">>, 1)), File(TornData(<<"A", "B">>, 2)), File(TornData(<<"A", "B">>, 3))}
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
AppendData == {NoData, Known(<<"A">>), Known(<<"A", "B">>),
    TornData(<<"A">>, 1), TornData(<<"A", "B">>, 2)}
\* @type: (Int) => Set(Set(Int));
ParentSets(p) == {{}, Ancestors(p)} \cup {{a} : a \in Ancestors(p)}
LiveAt(p, node) == [q \in Paths |-> IF q = p THEN node
    ELSE IF q \in Ancestors(p) THEN Directory ELSE Absent]
DurableAt(p, node, parents) == [q \in Paths |-> IF q = p THEN node
    ELSE IF q \in parents THEN Directory ELSE Absent]
SyncedAt(p, data) == [q \in Paths |-> IF q = p THEN data ELSE NoData]
SameAt(p, flag) == [q \in Paths |-> IF q = p THEN flag ELSE FALSE]
PendingAt(p, status) == [q \in Paths |-> IF q = p THEN status ELSE "none"]

ProofInit == step = 0 /\ target = 0 /\ beforeLive = Absent /\ beforeSynced = NoData
proofVars == <<vars, step, target, beforeLive, beforeSynced>>

\* Audience: internal. Settled or publication data cannot disagree with a recorded sync.
AppendLiveData(p) == (pending[p] \in {"none", "publish"} /\ synced[p].kind = "data"
    /\ live[p].kind = "file") => live[p] = File(synced[p])

\* Audience: internal. A renamed file keeps its recorded sync as a prefix, as an append does.
AppendRenamePrefix(p) == (pending[p] = "rename" /\ synced[p].kind = "data" /\ live[p].kind = "file") =>
    Prefix(synced[p].value, live[p].value) /\
    (synced[p].tail => live[p].tail /\ synced[p].limit <= live[p].limit)

\* Audience: internal. A pending append always has a live file and retains its synced prefix.
AppendPendingPrefix(p) == pending[p] = "append" => live[p].kind = "file" /\
    (synced[p].kind = "data" => Prefix(synced[p].value, live[p].value) /\
        (synced[p].tail => live[p].tail /\ synced[p].limit <= live[p].limit)) /\
    p \notin Staging

\* Audience: internal. A removed name has no live node.
AppendRemovedAbsent(p) == pending[p] = "remove" => live[p] = Absent

AppendFacts == \A p \in Paths :
    AppendLiveData(p) /\ AppendPendingPrefix(p) /\ AppendRenamePrefix(p) /\ AppendRemovedAbsent(p)

\* Audience: internal. The finite append facts are closed by the exact next relation.
AppendInvariant == AppendFacts

AppendArbitraryInit ==
    /\ \E p \in Paths : \E liveNode \in AppendNodes, durableNode \in AppendNodes,
          data \in AppendData, flag \in BOOLEAN, status \in {"none", "append", "write"},
          parents \in ParentSets(p) :
        /\ live = LiveAt(p, liveNode) /\ durable = DurableAt(p, durableNode, parents)
        /\ synced = SyncedAt(p, data) /\ same = SameAt(p, flag)
        /\ pending = PendingAt(p, status) /\ staging = NoStaging
    /\ AppendInvariant /\ RecordedSyncFacts /\ ProofInit
AppendModelInit == Init /\ ProofInit
AppendScaleInit == \E p \in Paths : Parent(p) # 0 /\
    live = LiveAt(p, File(Known(<<"A">>))) /\ durable = DurableAt(p, File(Known(<<"A">>)), Ancestors(p)) /\
    synced = SyncedAt(p, Known(<<"A">>)) /\ same = SameAt(p, TRUE) /\ pending = PendingAt(p, "none") /\
    staging = NoStaging /\ ProofInit
AppendStutter == UNCHANGED <<vars, step, target, beforeLive, beforeSynced>>

AppendState(p, liveNode, data, durableNode) ==
    /\ live = LiveAt(p, liveNode) /\ durable = DurableAt(p, durableNode, Ancestors(p))
    /\ synced = SyncedAt(p, data) /\ same = SameAt(p, TRUE) /\ pending = PendingAt(p, "append")
    /\ staging = NoStaging /\ step = 0 /\ target = p /\ beforeLive = liveNode /\ beforeSynced = data

AppendKnownInit == \E p \in Paths : Parent(p) # 0 /\
    AppendState(p, File(Known(<<"A", "B", "C">>)), Known(<<"A">>), File(Known(<<"A">>)))
AppendTornInit == \E p \in Paths : Parent(p) # 0 /\
    AppendState(p, File(TornData(<<"A", "B">>, 2)), Known(<<"A">>), File(Known(<<"A">>)))
AppendSyncedTornInit == \E p \in Paths : Parent(p) # 0 /\
    AppendState(p, File(TornData(<<"A", "B">>, 2)), TornData(<<"A">>, 1), File(TornData(<<"A">>, 1)))

AppendProofNext == step = 0 /\ AppendInvariant /\ Next /\ step' = 1 /\
    UNCHANGED <<target, beforeLive, beforeSynced>>
AppendExactNext == Next /\ UNCHANGED <<step, target, beforeLive, beforeSynced>>
AppendFileStep == step = 0 /\ AppendInvariant /\
    (\E p \in Paths, suffix \in Values : AppendFile(p, suffix)) /\ step' = 1 /\
    UNCHANGED <<target, beforeLive, beforeSynced>>
AppendScaleNext == step = 0 /\ AppendInvariant /\
    (\E p \in Paths : AppendFile(p, SubSeq(ScaleValue, 2, Len(ScaleValue))) /\
        target' = p /\ beforeLive' = live[p] /\ beforeSynced' = synced[p]) /\ step' = 1
AppendCrashNext == step = 0 /\ AppendInvariant /\ Crash /\ step' = 1 /\
    UNCHANGED <<target, beforeLive, beforeSynced>>

\* Audience: client. A crash retains the synced prefix and bounds any indeterminate append tail.
\* Shows through: a surviving file starts with synced bytes and its torn limit cannot exceed the append bound.
AppendPostInvariant == IF step = 0 \/ target = 0 THEN TRUE ELSE
    /\ live[target].kind = "file"
    /\ Prefix(beforeSynced.value, live[target].value)
    /\ (live[target].tail => live[target].limit <=
        IF beforeLive.tail THEN beforeLive.limit ELSE Len(beforeLive.value) - Len(beforeSynced.value))

\* Audience: internal. The state facts and recorded crash consequent are checked together.
AppendProofInvariant == AppendInvariant /\ AppendPostInvariant

\* Audience: internal. A crash may retain exactly the synced prefix.
Witness_AppendSynced == ~(step = 1 /\ target \in Paths /\ live[target] = File(Known(<<"A">>)))

\* Audience: internal. A crash may retain a known partial append after the synced prefix.
Witness_AppendPartial == ~(step = 1 /\ target \in Paths /\ live[target] = File(Known(<<"A", "B">>)))

\* Audience: internal. A crash may retain the complete known append.
Witness_AppendFull == ~(step = 1 /\ target \in Paths /\ live[target] = File(Known(<<"A", "B", "C">>)))

\* Audience: internal. A crash may retain a bounded indeterminate tail after the synced prefix.
Witness_AppendTorn == ~(step = 1 /\ target \in Paths /\ live[target].kind = "file" /\ live[target].tail
    /\ live[target].value = <<"A">> /\ live[target].limit = 2)

=============================================================================
