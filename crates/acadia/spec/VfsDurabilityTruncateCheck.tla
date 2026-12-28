\* Copyright (c) Michael Grier.
-------------------- MODULE VfsDurabilityTruncateCheck --------------------
(***************************************************************************)
(* TLC compares the exact and Apalache truncate proof harnesses.           *)
(***************************************************************************)
EXTENDS VfsDurabilityTruncateProof

ExactMaxLen == MaxLen
ExactAncestors == [p \in Paths |-> Ancestors(p)]
ExactZeroes == Zeros(MaxLen)

P == INSTANCE VfsDurabilityTruncateApalache WITH
    Paths <- Paths, Values <- Values, ParentTable <- ParentTable,
    Moves <- Moves, Staging <- Staging, NoStaleData <- NoStaleData, Control <- Control,
    MaxLen <- ExactMaxLen, AncestorTable <- ExactAncestors, Zeroes <- ExactZeroes,
    live <- live, durable <- durable, synced <- synced, pending <- pending,
    same <- same, staging <- staging, step <- step, target <- target, cut <- cut,
    knownPrefix <- knownPrefix, wasTorn <- wasTorn

TruncateCrossNext == TruncateProofNext \/ TruncateMutantNext

\* Audience: internal. The finite proof domain and theorem agree with the exact harness.
ProjectionHelpers ==
    /\ (TruncateInvariant <=> P!TruncateInvariant)
    /\ (TruncatePostInvariant <=> P!TruncatePostInvariant)

\* Audience: internal. The targeted action, interior cut and mutant agree with the exact harness.
ProjectionAgreement == (TruncateArbitraryInit <=> P!TruncateArbitraryInit) /\ [][
    /\ (TruncateProofNext <=> P!TruncateProofNext)
    /\ (TruncateInsideNext <=> P!TruncateInsideNext)
    /\ (TruncateMutantNext <=> P!TruncateMutantNext)
]_proofVars

\* Audience: internal. The selected maximum-length interior cut agrees at scale.
ProjectionScaleAgreement == ScaleUnique /\ (TruncateScaleInit <=> P!TruncateScaleInit) /\
    [][TruncateScaleNext <=> P!TruncateScaleNext]_proofVars

=============================================================================
