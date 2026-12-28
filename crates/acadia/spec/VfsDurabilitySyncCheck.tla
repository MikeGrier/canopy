\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilitySyncCheck ----------------------
(***************************************************************************)
(* TLC compares the exact and Apalache synced-file proof harnesses.        *)
(***************************************************************************)
EXTENDS VfsDurabilitySyncProof

ExactMaxLen == MaxLen
ExactAncestors == [p \in Paths |-> Ancestors(p)]
ExactZeroes == Zeros(MaxLen)

P == INSTANCE VfsDurabilitySyncApalache WITH
    Paths <- Paths, Values <- Values, ParentTable <- ParentTable,
    Moves <- Moves, Staging <- Staging, NoStaleData <- NoStaleData, Control <- Control,
    MaxLen <- ExactMaxLen, AncestorTable <- ExactAncestors, Zeroes <- ExactZeroes,
    live <- live, durable <- durable, synced <- synced, pending <- pending,
    same <- same, staging <- staging, step <- step

\* Audience: internal. The synced-file facts and local invariant agree.
ProjectionHelpers == (SyncFacts <=> P!SyncFacts) /\ (SyncInvariant <=> P!SyncInvariant)

\* Audience: internal. The finite arbitrary domain and full next relation agree.
ProjectionAgreement == (SyncArbitraryInit <=> P!SyncArbitraryInit) /\
    [][SyncProofNext <=> P!SyncProofNext]_proofVars

\* Audience: internal. The maximum-length nested file sync agrees at scale.
ProjectionScaleAgreement == ScaleUnique /\ (SyncScaleInit <=> P!SyncScaleInit) /\
    [][SyncScaleNext <=> P!SyncScaleNext]_proofVars

=============================================================================
