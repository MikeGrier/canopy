\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilityAppendCheck --------------------
(***************************************************************************)
(* TLC compares the exact and Apalache append proof harnesses.             *)
(***************************************************************************)
EXTENDS VfsDurabilityAppendProof

ExactMaxLen == MaxLen
ExactAncestors == [p \in Paths |-> Ancestors(p)]
ExactZeroes == Zeros(MaxLen)

P == INSTANCE VfsDurabilityAppendApalache WITH
    Paths <- Paths, Values <- Values, ParentTable <- ParentTable,
    Moves <- Moves, Staging <- Staging, NoStaleData <- NoStaleData, Control <- Control,
    MaxLen <- ExactMaxLen, AncestorTable <- ExactAncestors, Zeroes <- ExactZeroes,
    live <- live, durable <- durable, synced <- synced, pending <- pending,
    same <- same, staging <- staging, step <- step, target <- target,
    beforeLive <- beforeLive, beforeSynced <- beforeSynced

\* Audience: internal. The append facts and recorded crash consequent agree.
ProjectionHelpers == (AppendInvariant <=> P!AppendInvariant) /\
    (AppendPostInvariant <=> P!AppendPostInvariant)

\* Audience: internal. The finite arbitrary domain and targeted append action agree.
ProjectionAgreement == (AppendArbitraryInit <=> P!AppendArbitraryInit) /\
    [][AppendFileStep <=> P!AppendFileStep]_proofVars

\* Audience: internal. The explicit known-prefix crash and its consequent agree.
ProjectionCrashAgreement == (AppendKnownInit <=> P!AppendKnownInit) /\
    [][AppendCrashNext <=> P!AppendCrashNext]_proofVars

\* Audience: internal. Appending to the maximum-length value and recording its prefix agree at scale.
ProjectionScaleAgreement == ScaleUnique /\ (AppendScaleInit <=> P!AppendScaleInit) /\
    [][AppendScaleNext <=> P!AppendScaleNext]_proofVars

=============================================================================
