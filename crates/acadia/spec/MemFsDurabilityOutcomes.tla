\* Copyright (c) Michael Grier.
-------------------- MODULE MemFsDurabilityOutcomes ----------------------
(***************************************************************************)
(* Selects each path's crash resolution separately from the default model. *)
(* The Vfs contract still chooses the abstract crash state; the concrete   *)
(* resolution must agree with it. The baseline Crash stays unchanged.      *)
(***************************************************************************)
EXTENDS MemFsDurability

VARIABLES
    outcome,
    changed

outcomeVars == <<vars, outcome, changed>>

OutcomeChanged(p, choice) ==
    IF live[p].kind # "file" THEN choice[p] = "keep" /\ live[p] # durable[p]
    ELSE LET inode == live[p].inode
         IN CASE choice[p] = "keep" ->
                 durable[p] # live[p] \/ durableData[inode] # liveData[inode]
              [] choice[p] = "prefix" ->
                 abstractPending[p] = "append" /\ liveData[inode] # durableData[inode] /\
                 live'[p].kind = "file" /\ liveData'[live'[p].inode] # liveData[inode] /\
                 liveData'[live'[p].inode] # durableData[inode]
              [] choice[p] = "zeros" ->
                 liveData[inode] # durableData[inode] /\ live'[p].kind = "file" /\
                 liveData'[live'[p].inode] # liveData[inode] /\ liveData'[live'[p].inode] # durableData[inode]
              [] choice[p] = "nothing" ->
                 live'[p].kind = "file" /\ liveData'[live'[p].inode] = "" /\
                 liveData[inode] # None /\ liveData[inode] # ""
              [] OTHER -> FALSE

OutcomeNext ==
    \/ ExtendedOperations /\ UNCHANGED <<outcome, changed>>
    \/ \E choice \in OutcomeChoices :
        /\ OutcomeCrash(choice)
        /\ outcome' = choice
        /\ changed' = [p \in Paths |-> OutcomeChanged(p, choice)]

OutcomeInit == Init /\ outcome = [p \in Paths |-> "lose"] /\ changed = [p \in Paths |-> FALSE]
OutcomeSpec == OutcomeInit /\ [][OutcomeNext]_outcomeVars

\* Audience: internal.
OutcomeTypeOK ==
    /\ TypeOK
    /\ outcome \in [Paths -> Choices]
    /\ changed \in [Paths -> BOOLEAN]

\* Audience: client. Every selected crash outcome refines the Vfs durability contract.
\* Shows through: a crash's names and bytes stay within the contract's permitted resolutions.
OutcomesRefineVfs == [][ContractMatches /\ ContractMatches' /\ FileMoveReplacementUnchanged]_outcomeVars

\* Audience: internal.
Witness_Keep == ~\E p \in Paths : changed[p] /\ outcome[p] = "keep"

\* Audience: internal.
Witness_KeepData == ~\E p \in Paths :
    live[p].kind = "file" /\ live[p] = durable[p] /\
    liveData[live[p].inode] # durableData[live[p].inode] /\
    outcome[p] = "keep" /\ changed[p]

\* Audience: internal.
Witness_Prefix == ~\E p \in Paths : changed[p] /\ outcome[p] = "prefix"

\* Audience: internal.
Witness_Zeros == ~\E p \in Paths : changed[p] /\ outcome[p] = "zeros"

\* Audience: internal.
Witness_Nothing == ~\E p \in Paths : changed[p] /\ outcome[p] = "nothing"

=============================================================================
