\* Copyright (c) Michael Grier.
----------------- MODULE VfsDurabilityRenameInteractionApalache --------
(***************************************************************************)
(* Finite rename-write marker, empty append and sync interaction.        *)
(* The exact model remains the TLC oracle.                                 *)
(***************************************************************************)
EXTENDS VfsDurabilityApalache

VARIABLE
    \* @type: Int;
    phase

\* @type: Set(Seq(Str));
InteractionValues == {<<>>, <<"A">>, <<"B">>, <<"B", "A">>, <<"0">>}
\* @type: Seq(Str);
InteractionZeroes == <<"0", "0">>
\* @type: Set({from: Int, to: Int, pairs: Set({old: Int, new: Int})});
InteractionMoves == {[from |-> 2, to |-> 3, pairs |-> {[old |-> 2, new |-> 3]}]}
At(p, node) == [q \in Paths |-> IF q = p THEN node ELSE Absent]
\* @type: (Int -> a, Int, a) => (Int -> a);
SetAt(tree, p, node) == [tree EXCEPT ![p] = node]

InteractionInit ==
    /\ live = SetAt(SetAt(SetAt(Empty, 1, Directory), 2, Absent), 3, File(Known(<<"B">>)))
    /\ durable = SetAt(SetAt(Empty, 1, Directory), 2, File(Unknown))
    /\ synced = SetAt(NoStaging, 3, Known(<<"A">>)) /\ same = SetAt(SetAt(NoSame, 1, TRUE), 2, TRUE)
    /\ pending = SetAt(NoPending, 3, "rename-write") /\ staging = NoStaging /\ phase = 0

\* Audience: internal. The rename-write marker is preserved until file sync settles it.
InteractionInvariant == phase \in 0..4 /\
    (IF phase \in {0, 1} THEN
        live[3] = File(Known(<<"B">>)) /\ synced[3] = Known(<<"A">>) /\
        pending[3] = "rename-write" /\ ~same[3]
     ELSE IF phase = 2 THEN
        live[3] = File(Known(<<"B">>)) /\ synced[3] = Known(<<"B">>) /\
        pending[3] = "rename" /\ ~same[3]
     ELSE IF phase = 3 THEN
        live[3] = File(Known(<<"B">>)) /\ synced[3] = Known(<<"B">>) /\
        durable[3] = File(Known(<<"B">>)) /\ pending[3] = "rename" /\ same[3]
     ELSE
        live[3] = File(Known(<<"B">>)) /\ durable[3] = File(Known(<<"B">>)) /\
        synced[3] = Known(<<"B">>) /\ pending[3] = "none" /\ same[3])

InteractionAppend == phase = 0 /\ AppendFile(3, <<>>) /\ phase' = 1
InteractionSyncFile == phase = 1 /\ SyncFile(3) /\ phase' = 2
InteractionSyncDir == phase = 2 /\ SyncDir(1) /\ phase' = 3
InteractionCrash == phase = 3 /\ Crash /\ phase' = 4
InteractionStutter == phase = 4 /\ UNCHANGED <<vars, phase>>
InteractionNext == InteractionAppend \/ InteractionSyncFile \/ InteractionSyncDir \/ InteractionCrash \/ InteractionStutter

\* The mutation clears the marker even though the empty append changes no bytes.
InteractionMutant == phase = 0 /\ live[3].kind = "file" /\ phase' = 1 /\
    pending' = [pending EXCEPT ![3] = "append"] /\ UNCHANGED <<live, durable, synced, same, staging>>

\* Audience: internal. The interaction reaches file sync, parent sync and crash in order.
Witness_Interaction == ~(phase = 4 /\ live[3] = File(Known(<<"B">>)) /\ same[3])

=============================================================================
