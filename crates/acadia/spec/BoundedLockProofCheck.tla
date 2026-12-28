\* Copyright (c) Michael Grier.
------------------------- MODULE BoundedLockProofCheck ----------------------
(***************************************************************************)
(* TLC compares the proof harness to the exact bounded-lock next relation. *)
(***************************************************************************)
EXTENDS BoundedLockProof

\* Audience: internal. The harness starts from the exact model and retains its type facts.
ProjectionHelpers == (ProofModelInit => Init) /\ (ProofInvariant => TypeOK)

\* Audience: internal. The proof step is the exact next relation plus bookkeeping only.
ProjectionAgreement == [][
    (step = 0 /\ ProofInvariant) =>
        (ProofNext <=> (Next /\ step' = 1 /\ target' = target /\ timeoutSelected' = FALSE /\ TransitionFlags))
]_proofVars

=============================================================================
