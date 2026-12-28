\* Copyright (c) Michael Grier.
--------------------- MODULE RecordLogApalacheCheck ----------------------
(***************************************************************************)
(* TLC compares the finite framing and parsing projection to the exact     *)
(* recursive record-log model.                                             *)
(***************************************************************************)
EXTENDS RecordLog

P == INSTANCE RecordLogApalache WITH
    MaxRecords <- MaxRecords, PathId <- PathId, Fault <- Fault,
    Payloads <- Payloads, ValueSequences <- ValueSequences, MaxLen <- Vfs!MaxLen,
    vfsLive <- vfsLive, vfsDurable <- vfsDurable, vfsSynced <- vfsSynced,
    vfsPending <- vfsPending, vfsSame <- vfsSame, vfsStaging <- vfsStaging,
    history <- history, acknowledged <- acknowledged, opened <- opened,
    phase <- phase, observed <- observed
F == INSTANCE RecordLogFramingProof WITH step <- 0

\* Audience: internal. Framing, parsing and torn files agree for all configured prefixes and abstract tails.
ProjectionHelpers ==
    /\ P!LogValues = LogValues
    /\ P!ProjectionMaxLen = Vfs!MaxLen
    /\ (F!FramingLemma <=> P!FramingLemma)
    /\ (F!ScaleFramingInvariant <=> P!ScaleFramingInvariant)
    /\ \A h \in P!Histories : P!Frames(h) = Frames(h)
    /\ \A v \in LogValues :
        /\ P!Read(Vfs!File(Vfs!Known(v))) = Read(Vfs!File(Vfs!Known(v)))
        /\ P!RawTorn(Vfs!File(Vfs!Known(v))) = RawTorn(Vfs!File(Vfs!Known(v)))
        /\ \A n \in {0, 1, 2} :
            /\ P!ReadData(Vfs!TornData(v, n), FALSE) = ReadData(Vfs!TornData(v, n), FALSE)
            /\ P!ReadData(Vfs!TornData(v, n), TRUE) = ReadData(Vfs!TornData(v, n), TRUE)

\* Audience: internal. The projection has the same initialization and next-step relation.
ProjectionAgreement == (Init <=> P!Init) /\ [][Next <=> P!Next]_vars
ProjectionStutter == UNCHANGED vars

=============================================================================
