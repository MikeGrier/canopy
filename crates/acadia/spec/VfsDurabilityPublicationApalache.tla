\* Copyright (c) Michael Grier.
------------------ MODULE VfsDurabilityPublicationApalache ---------------
(***************************************************************************)
(* Finite publication data, surviving names and staging leftovers.       *)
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
    beforeDurable

\* @type: Set(Seq(Str));
PublicationValues == {<<>>, <<"A">>, <<"B">>, <<"0">>}
\* @type: Seq(Str);
PublicationZeroes == <<"0">>
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
PublicationNodes == {Absent} \cup {File(Known(v)) : v \in Values}
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
PublicationDataChoices == {NoData} \cup {Known(v) : v \in Values}
\* @type: (Int) => Set(Set(Int));
ParentSets(p) == {{}, Ancestors(p)} \cup {{a} : a \in Ancestors(p)}
LiveAt(p, node) == [q \in Paths |-> IF q = p THEN node
    ELSE IF q \in Ancestors(p) THEN Directory ELSE Absent]
DurableAt(p, node, parents) == [q \in Paths |-> IF q = p THEN node
    ELSE IF q \in parents THEN Directory ELSE Absent]
SyncedAt(p, data) == [q \in Paths |-> IF q = p THEN data ELSE NoData]
SameAt(p, flag) == [q \in Paths |-> IF q = p THEN flag ELSE FALSE]
PendingAt(p, status) == [q \in Paths |-> IF q = p THEN status ELSE "none"]
StagingAt(p, data) == [q \in Paths |-> IF q \in Staging /\ q # p /\ Parent(q) = Parent(p)
    THEN data ELSE NoData]

ProofInit == step = 0 /\ target = 0 /\ beforeLive = Absent /\ beforeDurable = Absent
proofVars == <<vars, step, target, beforeLive, beforeDurable>>

\* Audience: internal. A pending publication has known live data recorded for crash selection.
PublicationData(p) == pending[p] = "publish" =>
    live[p].kind = "file" /\ ~live[p].tail /\ synced[p] = Data(live[p]) /\ synced[p].kind = "data" /\
    Data(File(synced[p])) = synced[p]

\* Audience: internal. Staging leftovers are not publication targets.
PublicationStaging(p) == (staging[p].kind = "data" => p \in Staging) /\
    (p \in Staging => pending[p] # "publish")

\* Audience: internal. Publication data and staging ownership are closed by the exact next relation.
PublicationInvariant == \A p \in Paths : PublicationData(p) /\ PublicationStaging(p)

PublicationArbitraryInit ==
    /\ \E p \in Paths \ Staging : \E liveNode \in PublicationNodes, durableNode \in PublicationNodes,
          data \in PublicationDataChoices, flag \in BOOLEAN, status \in {"none", "publish", "write"},
          parents \in ParentSets(p), staged \in PublicationDataChoices :
        /\ live = LiveAt(p, liveNode) /\ durable = DurableAt(p, durableNode, parents)
        /\ synced = SyncedAt(p, data) /\ same = SameAt(p, flag)
        /\ pending = PendingAt(p, status) /\ staging = StagingAt(p, staged)
    /\ PublicationInvariant /\ ProofInit
PublicationModelInit == Init /\ ProofInit
PublicationScaleInit == \E p \in Paths \ Staging : Parent(p) # 0 /\
    live = LiveAt(p, Absent) /\ durable = DurableAt(p, Absent, Ancestors(p)) /\
    synced = NoStaging /\ same = NoSame /\ pending = NoPending /\ staging = NoStaging /\ ProofInit
PublicationReadyInit == \E p \in Paths \ Staging : Parent(p) # 0 /\
    live = LiveAt(p, Absent) /\ durable = DurableAt(p, Absent, Ancestors(p)) /\
    synced = NoStaging /\ same = NoSame /\ pending = NoPending /\ staging = NoStaging /\ ProofInit
PublicationStutter == UNCHANGED <<vars, step, target, beforeLive, beforeDurable>>

PublicationState(p, old, staged) ==
    /\ p \notin Staging /\ live = LiveAt(p, File(Known(<<"A">>)))
    /\ durable = DurableAt(p, old, Ancestors(p)) /\ synced = SyncedAt(p, Known(<<"A">>))
    /\ same = SameAt(p, FALSE) /\ pending = PendingAt(p, "publish")
    /\ staging = StagingAt(p, IF staged THEN Known(<<"A">>) ELSE NoData)
    /\ step = 0 /\ target = p /\ beforeLive = File(Known(<<"A">>)) /\ beforeDurable = old

PublicationNameInit == \E p \in Paths : Parent(p) # 0 /\ PublicationState(p, Absent, FALSE)
PublicationOldInit == \E p \in Paths : Parent(p) # 0 /\ PublicationState(p, File(Known(<<"B">>)), FALSE)
PublicationStagingInit == \E p \in Paths : Parent(p) # 0 /\ PublicationState(p, Absent, TRUE) /\
    (\E q \in Staging : q # p /\ Parent(q) = Parent(p))

PublicationProofNext == step = 0 /\ PublicationInvariant /\ Next /\ step' = 1 /\
    UNCHANGED <<target, beforeLive, beforeDurable>>
PublicationExactNext == Next /\ UNCHANGED <<step, target, beforeLive, beforeDurable>>
PublicationCrashNext == step = 0 /\ PublicationInvariant /\ Crash /\ step' = 1 /\
    UNCHANGED <<target, beforeLive, beforeDurable>>
PublicationPublishNext == step = 0 /\ PublicationInvariant /\
    (\E p \in Paths, value \in Values : PublishNew(p, value)) /\ step' = 1 /\
    UNCHANGED <<target, beforeLive, beforeDurable>>
PublicationScaleNext == step = 0 /\ PublicationInvariant /\
    (\E p \in Paths \ Staging : PublishNew(p, ScaleValue) /\
        target' = p /\ beforeLive' = File(Known(ScaleValue)) /\ beforeDurable' = durable[p]) /\ step' = 1

\* Audience: client. A surviving publication name retains its complete bytes, not an old durable value.
\* Shows through: a crash may retain the old durable name, but any different surviving file has the published bytes.
PublicationPostInvariant == IF step = 0 \/ target = 0 THEN TRUE ELSE
    (live[target].kind = "file" /\ live[target] # beforeDurable) => Data(live[target]) = Data(beforeLive)

\* Audience: internal. The state facts and recorded crash consequent are checked together.
PublicationProofInvariant == PublicationInvariant /\ PublicationPostInvariant

\* Audience: internal. Publication records data at a staging sibling, not as another publication target.
Witness_PublishStaging == ~(step = 1 /\ \E q \in Staging : staging[q].kind = "data" /\ pending[q] # "publish")

\* Audience: internal. A new publication name survives with its complete bytes.
Witness_PublicationName == ~(step = 1 /\ target \in Paths /\ target \notin Staging /\
    live[target] = File(Known(<<"A">>)) /\ live[target] # beforeDurable)

\* Audience: internal. A staging sibling may survive independently while the publication name is absent.
Witness_StagingLeftover == ~(step = 1 /\ target \in Paths /\ live[target] = Absent /\
    (\E q \in Staging : q # target /\ Parent(q) = Parent(target) /\
        live[q] = File(Known(<<"A">>)) /\ pending[q] = "none"))

\* Audience: internal. A crash may retain the old durable name instead of the publication.
Witness_OldName == ~(step = 1 /\ target \in Paths /\ beforeDurable = File(Known(<<"B">>)) /\
    live[target] = beforeDurable)

=============================================================================
