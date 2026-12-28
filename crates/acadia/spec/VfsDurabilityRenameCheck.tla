\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilityRenameCheck --------------------
(***************************************************************************)
(* TLC compares exact and Apalache root and descendant rename proofs.      *)
(***************************************************************************)
EXTENDS VfsDurabilityRenameProof

ExactMaxLen == MaxLen
ExactAncestors == [p \in Paths |-> Ancestors(p)]
ExactZeroes == Zeros(MaxLen)

P == INSTANCE VfsDurabilityRenameApalache WITH
    Paths <- Paths, Values <- Values, ParentTable <- ParentTable,
    Moves <- Moves, Staging <- Staging, NoStaleData <- NoStaleData, Control <- Control,
    MaxLen <- ExactMaxLen, AncestorTable <- ExactAncestors, Zeroes <- ExactZeroes,
    live <- live, durable <- durable, synced <- synced, pending <- pending,
    same <- same, staging <- staging, step <- step, source <- source,
    target <- target, beforeNode <- beforeNode

\* Audience: internal. The rename state facts and selected-pair consequent agree.
ProjectionHelpers == (RenameInvariant <=> P!RenameInvariant) /\
    (RenamePostInvariant <=> P!RenamePostInvariant)

\* Audience: internal. The ordinary root pair and its post-state agree.
ProjectionRootAgreement == (RenameMixInit <=> P!RenameMixInit) /\
    [][RenameRootNext <=> P!RenameRootNext]_proofVars

\* Audience: internal. The directory root and descendant pairs agree.
ProjectionTreeAgreement == (RenameTreeInit <=> P!RenameTreeInit) /\
    [][(RenameRootNext <=> P!RenameRootNext) /\ (RenameDescendantNext <=> P!RenameDescendantNext)]_proofVars

\* Audience: internal. The maximum-length source node and selected root pair agree at scale.
ProjectionScaleAgreement == ScaleUnique /\ (RenameScaleInit <=> P!RenameScaleInit) /\
    [][RenameRootNext <=> P!RenameRootNext]_proofVars

=============================================================================
