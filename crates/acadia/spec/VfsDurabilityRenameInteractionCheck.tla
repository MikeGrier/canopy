\* Copyright (c) Michael Grier.
--------------- MODULE VfsDurabilityRenameInteractionCheck ---------------
(***************************************************************************)
(* TLC compares the exact and Apalache rename-write interaction harnesses. *)
(***************************************************************************)
EXTENDS VfsDurabilityRenameInteraction

ExactMaxLen == MaxLen
ExactAncestors == [p \in Paths |-> Ancestors(p)]
ExactZeroes == Zeros(MaxLen)
proofVars == <<vars, phase>>

P == INSTANCE VfsDurabilityRenameInteractionApalache WITH
    Paths <- Paths, Values <- Values, ParentTable <- ParentTable,
    Moves <- Moves, Staging <- Staging, NoStaleData <- NoStaleData, Control <- Control,
    MaxLen <- ExactMaxLen, AncestorTable <- ExactAncestors, Zeroes <- ExactZeroes,
    live <- live, durable <- durable, synced <- synced, pending <- pending,
    same <- same, staging <- staging, phase <- phase

\* Audience: internal. The marker, data and durable-name phases agree.
ProjectionHelpers == InteractionInvariant <=> P!InteractionInvariant

\* Audience: internal. Every interaction transition agrees with the exact model.
ProjectionAgreement == (InteractionInit <=> P!InteractionInit) /\
    [][InteractionNext <=> P!InteractionNext]_proofVars

=============================================================================
