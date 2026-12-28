\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilityRenameApalache -----------------
(***************************************************************************)
(* Finite rename atomicity for root and descendant pairs.                 *)
(* The exact model remains the TLC oracle.                                 *)
(***************************************************************************)
EXTENDS VfsDurabilityApalache

VARIABLES
    \* @type: Int;
    step,
    \* @type: Int;
    source,
    \* @type: Int;
    target,
    \* @type: {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    beforeNode

\* @type: Set(Seq(Str));
RenameValues == {<<>>, <<"A">>, <<"B">>, <<"B", "A">>, <<"0">>}
\* @type: Seq(Str);
RenameZeroes == <<"0", "0">>
\* @type: Set({from: Int, to: Int, pairs: Set({old: Int, new: Int})});
FileMoves == {[from |-> 2, to |-> 3, pairs |-> {[old |-> 2, new |-> 3]}]}
\* @type: Set({from: Int, to: Int, pairs: Set({old: Int, new: Int})});
TreeMoves == {[from |-> 2, to |-> 3, pairs |-> {[old |-> 2, new |-> 3], [old |-> 4, new |-> 5]}]}
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
FileNodes == {File(Known(<<"A">>)), File(Known(<<"B">>))}
OptionalFiles == {Absent} \cup FileNodes
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
RenameData == {NoData, Known(<<"A">>), Known(<<"B">>)}
RenameStatuses == {"none", "write", "rename-write"}

At(p, node) == [q \in Paths |-> IF q = p THEN node ELSE Absent]
\* @type: (Int -> a, Int, a) => (Int -> a);
SetAt(tree, p, node) == [tree EXCEPT ![p] = node]
ProofInit == step = 0 /\ source = 0 /\ target = 0 /\ beforeNode = Absent
proofVars == <<vars, step, source, target, beforeNode>>

\* Audience: internal. Rename and write markers only occur on live names of the right kind.
RenameInvariant == \A p \in Paths :
    /\ (pending[p] = "rename" => live[p].kind \in {"file", "dir"})
    /\ (pending[p] \in {"write", "rename-write"} => live[p].kind = "file")

RenameFileState(src, dst, srcData, dstData, srcPending, srcSame, oldSrc, oldDst) ==
    /\ live = SetAt(SetAt(SetAt(Empty, 1, Directory), 2, src), 3, dst)
    /\ durable = SetAt(SetAt(SetAt(Empty, 1, Directory), 2, oldSrc), 3, oldDst)
    /\ synced = SetAt(SetAt(NoStaging, 2, srcData), 3, dstData)
    /\ same = SetAt(NoSame, 2, srcSame) /\ pending = SetAt(NoPending, 2, srcPending)
    /\ staging = NoStaging

RenameFileInit == \E src \in FileNodes, dst \in OptionalFiles, srcData, dstData \in RenameData,
    srcPending \in RenameStatuses, srcSame \in BOOLEAN, oldSrc, oldDst \in OptionalFiles :
        RenameFileState(src, dst, srcData, dstData, srcPending, srcSame, oldSrc, oldDst) /\
        RenameInvariant /\ ProofInit

RenameTreeState(dst, child, childData, childPending, childSame, oldChild) ==
    /\ live = SetAt(SetAt(SetAt(SetAt(Empty, 1, Directory), 2, Directory), 3, dst), 4, child)
    /\ durable = SetAt(SetAt(SetAt(Empty, 1, Directory), 2, Directory), 4, oldChild)
    /\ synced = SetAt(NoStaging, 4, childData) /\ same = SetAt(NoSame, 4, childSame)
    /\ pending = SetAt(NoPending, 4, childPending) /\ staging = NoStaging

RenameTreeInit == \E dst \in {Absent, Directory}, child \in FileNodes, childData \in RenameData,
    childPending \in RenameStatuses, childSame \in BOOLEAN, oldChild \in OptionalFiles :
        RenameTreeState(dst, child, childData, childPending, childSame, oldChild) /\
        RenameInvariant /\ ProofInit

RenameMixInit == RenameFileState(File(Known(<<"A">>)), File(Known(<<"B">>)), Known(<<"A">>),
    Known(<<"B">>), "none", FALSE, Absent, File(Known(<<"B">>))) /\ RenameInvariant /\ ProofInit
RenameModelInit == Init /\ ProofInit
RenameScaleInit == RenameFileState(File(Known(ScaleValue)), Absent, Known(ScaleValue), NoData,
    "none", FALSE, Absent, Absent) /\ RenameInvariant /\ ProofInit
RenameStutter == UNCHANGED <<vars, step, source, target, beforeNode>>

\* @type: ({from: Int, to: Int, pairs: Set({old: Int, new: Int})}, {old: Int, new: Int}) => Bool;
RenamePairAction(move, pair) ==
    /\ Move(move) /\ step' = 1 /\ source' = pair.old /\ target' = pair.new
    /\ beforeNode' = live[pair.old]

RenameRootNext == step = 0 /\ RenameInvariant /\
    (\E move \in AvailableMoves : \E pair \in move.pairs : pair.new = move.to /\ RenamePairAction(move, pair))
RenameDescendantNext == step = 0 /\ RenameInvariant /\
    (\E move \in AvailableMoves : \E pair \in move.pairs : pair.new # move.to /\ RenamePairAction(move, pair))
RenameProofNext == step = 0 /\ RenameInvariant /\ Next /\ step' = 1 /\
    UNCHANGED <<source, target, beforeNode>>
RenameExactNext == Next /\ UNCHANGED <<step, source, target, beforeNode>>

\* Audience: client. A selected root or descendant pair copies its whole source node.
\* Shows through: a move places exactly the source node and removes the source name.
RenamePostInvariant == IF step = 0 \/ target = 0 THEN TRUE ELSE
    /\ source \in Paths /\ target \in Paths /\ live[target] = beforeNode /\ live[source] = Absent

\* Audience: internal. The rename markers and selected pair consequent are checked together.
RenameProofInvariant == RenameInvariant /\ RenamePostInvariant

\* Audience: internal. Every configured pair, including descendants, copies its source node.
RenamePairFact == \A move \in AvailableMoves : Move(move) =>
    \A pair \in move.pairs : live'[pair.new] = live[pair.old]

\* Audience: internal. Every configured root and descendant pair preserves its source node.
RenamePairProperty == [][RenamePairFact]_vars

\* Audience: internal. A descendant pair is exercised independently of the root pair.
Witness_DescendantPair == ~(step = 1 /\ source # 0 /\ target # 0 /\ source # 2 /\ target # 3 /\
    live[target] = beforeNode /\ live[source] = Absent)

=============================================================================
