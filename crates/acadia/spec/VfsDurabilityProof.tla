\* Copyright (c) Michael Grier.
----------------------- MODULE VfsDurabilityProof -----------------------
(***************************************************************************)
(* The finite arbitrary-state harness and action obligations for           *)
(* durability proofs. The exact model remains the oracle; this module adds *)
(* no behavior.                                                            *)
(***************************************************************************)
EXTENDS VfsDurability

VARIABLE step

\* Audience: internal. The finite baseline domain is closed by the exact next relation.
HarnessInvariant == staging = NoStaging /\ TypeOK

HarnessArbitraryState ==
    \E p \in Paths : Parent(p) = 0 /\ live[p] = File(Known(<<"0">>))
        /\ durable[p] = Absent /\ synced[p] = NoData
        /\ pending[p] = "none" /\ ~same[p]

HarnessInit == HarnessInvariant /\ step = 0
HarnessModelInit == Init /\ step = 0
HarnessStutter == UNCHANGED <<vars, step>>
HarnessNext == step = 0 /\ HarnessInvariant /\ Next /\ step' = 1
ExactNext == Next /\ step' = step

HarnessMutant ==
    step = 0 /\ HarnessArbitraryState /\ step' = 1
    /\ \E p \in Paths :
        live[p] = File(Known(<<"0">>)) /\ durable[p] = Absent
        /\ synced[p] = NoData /\ pending[p] = "none" /\ ~same[p]
        /\ live' = [live EXCEPT ![p] = Entry("bad", <<>>, FALSE, 0)]
        /\ UNCHANGED <<durable, synced, pending, same, staging>>

\* The exact action consequents, exposed separately for later induction items.
VfsActionObligations ==
    /\ SyncedFileStep /\ (Crash => SyncedFileCrash)
    /\ RenameMoveStep /\ (Crash => RenameCrash)
    /\ (Crash => SyncedRenameCrash)
    /\ (Crash => AppendCrash)
    /\ TruncateStep
    /\ (Crash => PublicationCrash)

\* Audience: internal. The exact model satisfies all action consequents together.
VfsObligations == [][VfsActionObligations]_vars

=============================================================================
