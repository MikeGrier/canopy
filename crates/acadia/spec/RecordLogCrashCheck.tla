\* Copyright (c) Michael Grier.
------------------------- MODULE RecordLogCrashCheck ------------------------
(***************************************************************************)
(* TLC compares the exact crash proof and its finite Apalache projection.  *)
(***************************************************************************)
EXTENDS RecordLogCrashProof

P == INSTANCE RecordLogCrashApalache WITH
    MaxRecords <- MaxRecords, PathId <- PathId, Fault <- Fault,
    Payloads <- Payloads, ValueSequences <- ValueSequences, MaxLen <- Vfs!MaxLen,
    vfsLive <- vfsLive, vfsDurable <- vfsDurable, vfsSynced <- vfsSynced,
    vfsPending <- vfsPending, vfsSame <- vfsSame, vfsStaging <- vfsStaging,
    history <- history, acknowledged <- acknowledged, opened <- opened,
    phase <- phase, observed <- observed, step <- step,
    beforeDurable <- beforeDurable, crashed <- crashed

\* Audience: internal. The finite history, durable data and framing facts agree.
ProjectionHelpers ==
    /\ P!ProofHistories = ProofHistories /\ P!ProofValues = ProofValues
    /\ P!ProofNodes = ProofNodes /\ P!ProofDurable = ProofDurable /\ P!ProofData = ProofData
    /\ (P!ProofInvariant <=> ProofInvariant)
    /\ (P!CrashInvariant <=> CrashInvariant)
    /\ (ProofLaterState => P!ProofCrashChoices = Vfs!CrashNodes(LogPath))
    /\ (P!BoundedArbitraryInit => ProofArbitraryInit)

\* Audience: internal. The finite arbitrary domains and sync actions agree.
ProjectionSyncAgreement == (ProofArbitraryInit <=> P!ProofArbitraryInit) /\
    [][ProofSyncStep <=> P!ProofSyncStep]_<<vars, step, beforeDurable, crashed>>

\* Audience: internal. The single-root targeted crash and its consequent agree with the exact Vfs crash.
ProjectionCrashAgreement == (ProofLaterInit <=> P!ProofLaterInit) /\
    [][(ProofCrashStep <=> P!ProofCrashStep) /\ (CrashFacts <=> P!CrashFacts) /\
        (CrashDerivation <=> P!CrashDerivation)]_<<vars, step, beforeDurable, crashed>>

=============================================================================
