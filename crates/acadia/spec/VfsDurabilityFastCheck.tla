\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilityFastCheck ----------------------
(***************************************************************************)
(* TLC checks that each fast restatement takes the same step as the       *)
(* contract action it restates, from every state of a small domain: one   *)
(* step is taken by either form, and both must hold of it.                *)
(***************************************************************************)
EXTENDS VfsDurabilityFast

VARIABLE step

checkVars == <<vars, step>>

CheckNodes == {Absent, Directory, File(Known(<<>>))}
CheckData == {NoData, Known(<<>>)}
\* A directory move that carries a descendant, beside the contract's single-path moves.
CheckMoves == DefaultMoves \cup
    {[from |-> 2, to |-> 3, pairs |-> {[old |-> 2, new |-> 3], [old |-> 4, new |-> 5]}]}

\* Every assignment of the small domain to every path, but a uniform staging function: a sync
\* rewrites staging only at the synced directory and its children, so a uniform one that holds
\* data still shows a path rewritten that should not be, or not rewritten that should.
SyncCheckInit ==
    /\ live \in [Paths -> CheckNodes]
    /\ durable \in [Paths -> CheckNodes]
    /\ synced \in [Paths -> CheckData]
    /\ same \in [Paths -> BOOLEAN]
    /\ pending \in [Paths -> {"none", "rename"}]
    /\ staging \in {[p \in Paths |-> d] : d \in CheckData}
    /\ step = 0

\* Every assignment of names to every path, with the other variables uniform: a move's other
\* bodies read them only at the paths it moves.
MoveCheckInit ==
    /\ live \in [Paths -> CheckNodes]
    /\ durable \in [Paths -> CheckNodes]
    /\ synced \in {[p \in Paths |-> d] : d \in CheckData}
    /\ same \in {[p \in Paths |-> b] : b \in BOOLEAN}
    /\ pending \in {[p \in Paths |-> s] : s \in {"none", "write"}}
    /\ staging \in {[p \in Paths |-> d] : d \in CheckData}
    /\ step = 0

\* The step is 2 after a sync that discards a durable path below a child of the synced directory,
\* and after a move that carries a descendant; the witness shows both are among the steps checked.
SyncCheckNext == step = 0 /\ \E p \in Paths :
    /\ SyncDir(p) \/ SyncDirFast(p)
    /\ step' = IF \E q \in Paths : q # p /\ Parent(q) # p /\ durable[q] # Absent /\ durable'[q] = Absent
               THEN 2 ELSE 1
MoveCheckNext == step = 0 /\ \E move \in AvailableMoves :
    /\ Move(move) \/ MoveFast(move)
    /\ step' = IF \E pair \in move.pairs : pair.old # move.from THEN 2 ELSE 1

\* Audience: internal. A directory sync's fast restatement takes exactly the contract's step.
SyncDirAgrees == [][\A p \in Paths : SyncDir(p) <=> SyncDirFast(p)]_checkVars

\* Audience: internal. A move's fast restatement takes exactly the contract's step.
MoveAgrees == [][\A move \in AvailableMoves : Move(move) <=> MoveFast(move)]_checkVars

Witness_Covered == step # 2
=============================================================================
