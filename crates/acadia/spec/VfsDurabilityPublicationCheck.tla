\* Copyright (c) Michael Grier.
----------------- MODULE VfsDurabilityPublicationCheck ------------------
(***************************************************************************)
(* TLC compares the exact and Apalache publication proof harnesses.         *)
(***************************************************************************)
EXTENDS VfsDurabilityPublicationProof

ExactMaxLen == MaxLen
ExactAncestors == [p \in Paths |-> Ancestors(p)]
ExactZeroes == Zeros(MaxLen)

P == INSTANCE VfsDurabilityPublicationApalache WITH
    Paths <- Paths, Values <- Values, ParentTable <- ParentTable,
    Moves <- Moves, Staging <- Staging, NoStaleData <- NoStaleData, Control <- Control,
    MaxLen <- ExactMaxLen, AncestorTable <- ExactAncestors, Zeroes <- ExactZeroes,
    live <- live, durable <- durable, synced <- synced, pending <- pending,
    same <- same, staging <- staging, step <- step, target <- target,
    beforeLive <- beforeLive, beforeDurable <- beforeDurable

\* Audience: internal. The publication facts and recorded crash consequent agree.
ProjectionHelpers == (PublicationInvariant <=> P!PublicationInvariant) /\
    (PublicationPostInvariant <=> P!PublicationPostInvariant)

\* Audience: internal. The finite arbitrary domain and full next relation agree.
ProjectionAgreement == (PublicationArbitraryInit <=> P!PublicationArbitraryInit) /\
    [][PublicationProofNext <=> P!PublicationProofNext]_proofVars

\* Audience: internal. The explicit staging crash and its recorded consequent agree.
ProjectionCrashAgreement == (PublicationStagingInit <=> P!PublicationStagingInit) /\
    [][PublicationCrashNext <=> P!PublicationCrashNext]_proofVars

\* Audience: internal. Publishing the maximum-length value and recording its target agree at scale.
ProjectionScaleAgreement == ScaleUnique /\ (PublicationScaleInit <=> P!PublicationScaleInit) /\
    [][PublicationScaleNext <=> P!PublicationScaleNext]_proofVars

=============================================================================
