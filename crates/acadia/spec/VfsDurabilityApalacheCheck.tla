\* Copyright (c) Michael Grier.
-------------------- MODULE VfsDurabilityApalacheCheck --------------------
(***************************************************************************)
(* TLC compares the finite projection to the exact recursive Vfs contract.  *)
(***************************************************************************)
EXTENDS VfsDurability, FiniteSets

ExactMaxLen == MaxLen
ExactAncestors == [p \in Paths |-> Ancestors(p)]
ExactZeroes == Zeros(MaxLen)
ExactNodeDomain == {Absent, Directory} \cup
    {File(Known(v)) : v \in Values} \cup
    {File(TornData(prefix, n)) : prefix \in UNION {Prefixes(v) : v \in Values}, n \in 0..MaxLen}
ProjectionValues == {<<>>, <<"0">>, <<"0", "0">>, <<"A">>, <<"A", "B">>}

P == INSTANCE VfsDurabilityApalache WITH
    Paths <- Paths, Values <- Values, ParentTable <- ParentTable,
    Moves <- Moves, Staging <- Staging, NoStaleData <- NoStaleData, Control <- Control,
    MaxLen <- ExactMaxLen, AncestorTable <- ExactAncestors, Zeroes <- ExactZeroes,
    live <- live, durable <- durable, synced <- synced, pending <- pending,
    same <- same, staging <- staging

\* Audience: internal. The finite helpers agree with the exact recursive definitions.
ProjectionHelpers ==
    /\ \A p \in Paths : P!Ancestors(p) = Ancestors(p) /\ P!CrashNodes(p) = CrashNodes(p)
    /\ \A n \in 0..MaxLen : P!Zeros(n) = Zeros(n)
    /\ \A v \in Values : P!Prefixes(v) = Prefixes(v)
    /\ P!NodeDomain = ExactNodeDomain
    /\ (Cardinality(Paths) <= 2 => P!CrashStates = CrashStates(Paths, Empty))

ExactNonCrash ==
    \/ \E p \in Paths : CreateDir(p) \/ CreateDirAll(p) \/ RemoveDir(p) \/ RemoveTree(p)
    \/ \E p \in Paths, value \in Values : Write(p, value) \/ PublishNew(p, value)
    \/ \E p \in Paths, suffix \in Values : AppendFile(p, suffix)
    \/ \E p \in Paths, len \in 0..MaxLen : Truncate(p, len)
    \/ \E from, to \in Paths : Copy(from, to)
    \/ \E p \in Paths : RemoveFile(p) \/ SyncDir(p) \/ SyncFile(p)
    \/ \E move \in AvailableMoves : Move(move)

\* Audience: internal. The projection has the same initialization and next-step relation.
ProjectionAgreement == (Init <=> P!Init) /\ [][
    IF Cardinality(Paths) <= 2 THEN Next <=> P!Next ELSE ExactNonCrash <=> P!NonCrashNext
]_vars

=============================================================================
