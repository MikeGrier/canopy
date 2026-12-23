\* Copyright (c) Michael Grier.
-------------------- MODULE MemFsDurabilityQuotient --------------------
(***************************************************************************)
(* Paired transition check for inert history and replacement marks in the view. *)
(***************************************************************************)
EXTENDS MemFsDurability, TLC

VARIABLES
    \* @type: Int -> Str;
    pairedPending,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    pairedSynced,
    \* @type: Int -> Bool;
    pairedSame,
    \* @type: Set(Int);
    pairedReplaced

VfsPair == INSTANCE VfsDurability WITH
    Paths <- Paths,
    Values <- ContractValues,
    ParentTable <- ParentTable,
    Moves <- Moves,
    Staging <- {},
    NoStaleData <- TRUE,
    Control <- "none",
    live <- abstractLive,
    durable <- abstractDurable,
    synced <- pairedSynced,
    pending <- pairedPending,
    same <- pairedSame,
    staging <- abstractStaging

MemPair == INSTANCE MemFsDurability WITH
    Paths <- Paths,
    Values <- Values,
    MaxInodes <- MaxInodes,
    ParentTable <- ParentTable,
    Moves <- Moves,
    Control <- Control,
    replaced <- pairedReplaced

PairVars == <<vars, pairedPending, pairedSynced, pairedSame, pairedReplaced>>

PairInit ==
    /\ Init
    /\ pairedPending = abstractPending
    /\ pairedSynced = abstractSynced
    /\ pairedSame = abstractSame
    /\ pairedReplaced = replaced

NormalizePair ==
    /\ \/ pairedPending # PendingKey(pairedPending)
       \/ pairedSynced # SyncedKey(pairedSynced)
       \/ pairedSame # SameKey(pairedSame, pairedPending)
       \/ pairedReplaced # ReplacedKey(pairedReplaced)
    /\ pairedPending' = PendingKey(pairedPending)
    /\ pairedSynced' = SyncedKey(pairedSynced)
    /\ pairedSame' = SameKey(pairedSame, pairedPending)
    /\ pairedReplaced' = ReplacedKey(pairedReplaced)
    /\ UNCHANGED vars

PairExtendedNext ==
    \/ \E p \in Paths :
        (CreateDir(p) /\ MemPair!CreateDir(p) /\ Vfs!CreateDir(p) /\ VfsPair!CreateDir(p)) \/
        (RemoveEmptyDir(p) /\ MemPair!RemoveEmptyDir(p) /\ Vfs!RemoveDir(p) /\ VfsPair!RemoveDir(p)) \/
        (RemoveTree(p) /\ MemPair!RemoveTree(p) /\ Vfs!RemoveTree(p) /\ VfsPair!RemoveTree(p))
    \/ \E p \in Paths, value \in Values :
        (CreateFile(p, value) /\ MemPair!CreateFile(p, value) /\ Vfs!Write(p, Bytes(value)) /\ VfsPair!Write(p, Bytes(value))) \/
        (WriteFile(p, value) /\ MemPair!WriteFile(p, value) /\ Vfs!Write(p, Bytes(value)) /\ VfsPair!Write(p, Bytes(value)))
    \/ \E p \in Paths, suffix, value \in Values :
        AppendFile(p, suffix, value) /\ MemPair!AppendFile(p, suffix, value) /\ Vfs!AppendFile(p, Bytes(suffix)) /\ VfsPair!AppendFile(p, Bytes(suffix))
    \/ \E p \in Paths, len \in 0..MaxValueBytes, value \in Values :
        TruncateFile(p, len, value) /\ MemPair!TruncateFile(p, len, value) /\ Vfs!Truncate(p, len) /\ VfsPair!Truncate(p, len)
    \/ \E from, to \in Paths, value \in Values :
        CopyFile(from, to, value) /\ MemPair!CopyFile(from, to, value) /\ Vfs!Copy(from, to) /\ VfsPair!Copy(from, to)
    \/ \E p \in Paths, value \in Values :
        PublishNew(p, value) /\ MemPair!PublishNew(p, value) /\ Vfs!PublishNew(p, Bytes(value)) /\ VfsPair!PublishNew(p, Bytes(value))
    \/ \E p \in Paths :
        (RemoveFile(p) /\ MemPair!RemoveFile(p) /\ Vfs!RemoveFile(p) /\ VfsPair!RemoveFile(p)) \/
        (SyncDir(p) /\ MemPair!SyncDir(p) /\ Vfs!SyncDir(p) /\ VfsPair!SyncDir(p))
    \/ \E p \in Paths :
        ((IF Parent(p) = 0 THEN SyncRootFile(p) ELSE SyncFile(p)) /\
         (IF Parent(p) = 0 THEN MemPair!SyncRootFile(p) ELSE MemPair!SyncFile(p)) /\ Vfs!SyncFile(p) /\ VfsPair!SyncFile(p))
    \/ \E move \in AvailableMoves :
        Move(move) /\ MemPair!Move(move) /\ Vfs!Move(move) /\ VfsPair!Move(move)
    \/ Crash /\ MemPair!Crash /\ Vfs!Crash /\ VfsPair!Crash /\ ContractMatches' /\ CrashDataMatches

PairSpec == PairInit /\ [][NormalizePair \/ PairExtendedNext]_PairVars

WithinEight == TLCGet("level") <= 8

\* Audience: internal. The paired histories and replacement marks differ only by inert empty-subtree facts.
PairMatches ==
    /\ PendingKey(abstractPending) = PendingKey(pairedPending)
    /\ SyncedKey(abstractSynced) = SyncedKey(pairedSynced)
    /\ SameKey(abstractSame, abstractPending) = SameKey(pairedSame, pairedPending)
    /\ ReplacedKey(replaced) = ReplacedKey(pairedReplaced)

\* Audience: internal. The quotient retains every other pending tag and a removal at a retained name.
QuotientPreservesPendingKinds == \A p \in Paths :
    /\ (abstractPending[p] # "remove" => QuotientPending[p] = abstractPending[p])
    /\ (abstractPending[p] = "remove" /\ ~QuotientPathEmpty(p) => QuotientPending[p] = "remove")

\* Audience: internal. History and replacement marks remain exact outside their empty-subtree guard.
QuotientPreservesHistory == \A p \in Paths :
    /\ (~QuotientPathEmpty(p) => QuotientSynced[p] = abstractSynced[p])
    /\ ((~QuotientPathEmpty(p) \/ abstractPending[p] \in {"rename", "publish"}) => QuotientSame[p] = abstractSame[p])
    /\ ((p \in replaced /\ ~ReplacementPathInert(p)) => p \in QuotientReplaced)

\* Audience: internal. Each raw contract action has a paired action with the same shared outputs.
PairActionsEquivalent ==
    /\ \A p \in Paths :
        /\ (ENABLED Vfs!CreateDir(p)) <=> (ENABLED (Vfs!CreateDir(p) /\ VfsPair!CreateDir(p)))
        /\ (ENABLED Vfs!RemoveDir(p)) <=> (ENABLED (Vfs!RemoveDir(p) /\ VfsPair!RemoveDir(p)))
        /\ (ENABLED Vfs!RemoveTree(p)) <=> (ENABLED (Vfs!RemoveTree(p) /\ VfsPair!RemoveTree(p)))
        /\ (ENABLED Vfs!RemoveFile(p)) <=> (ENABLED (Vfs!RemoveFile(p) /\ VfsPair!RemoveFile(p)))
        /\ (ENABLED Vfs!SyncDir(p)) <=> (ENABLED (Vfs!SyncDir(p) /\ VfsPair!SyncDir(p)))
        /\ (ENABLED Vfs!SyncFile(p)) <=> (ENABLED (Vfs!SyncFile(p) /\ VfsPair!SyncFile(p)))
    /\ \A p \in Paths, value \in Values :
        /\ (ENABLED Vfs!Write(p, Bytes(value))) <=> (ENABLED (Vfs!Write(p, Bytes(value)) /\ VfsPair!Write(p, Bytes(value))))
        /\ (ENABLED Vfs!AppendFile(p, Bytes(value))) <=> (ENABLED (Vfs!AppendFile(p, Bytes(value)) /\ VfsPair!AppendFile(p, Bytes(value))))
        /\ (ENABLED Vfs!PublishNew(p, Bytes(value))) <=> (ENABLED (Vfs!PublishNew(p, Bytes(value)) /\ VfsPair!PublishNew(p, Bytes(value))))
    /\ \A p \in Paths, len \in 0..MaxValueBytes :
        (ENABLED Vfs!Truncate(p, len)) <=> (ENABLED (Vfs!Truncate(p, len) /\ VfsPair!Truncate(p, len)))
    /\ \A from, to \in Paths :
        (ENABLED Vfs!Copy(from, to)) <=> (ENABLED (Vfs!Copy(from, to) /\ VfsPair!Copy(from, to)))
    /\ \A move \in AvailableMoves :
        (ENABLED Vfs!Move(move)) <=> (ENABLED (Vfs!Move(move) /\ VfsPair!Move(move)))
    /\ (ENABLED Vfs!Crash) <=> (ENABLED (Vfs!Crash /\ VfsPair!Crash))

\* Audience: internal. Concrete actions that use replacement marks have matching paired outputs.
PairConcreteActionsEquivalent ==
    /\ \A p \in Paths :
        /\ (ENABLED RemoveEmptyDir(p)) <=> (ENABLED (RemoveEmptyDir(p) /\ MemPair!RemoveEmptyDir(p)))
        /\ (ENABLED RemoveTree(p)) <=> (ENABLED (RemoveTree(p) /\ MemPair!RemoveTree(p)))
        /\ (ENABLED SyncDir(p)) <=> (ENABLED (SyncDir(p) /\ MemPair!SyncDir(p)))
    /\ \A move \in AvailableMoves :
        (ENABLED Move(move)) <=> (ENABLED (Move(move) /\ MemPair!Move(move)))
    /\ (ENABLED Crash) <=> (ENABLED (Crash /\ MemPair!Crash))

\* Audience: internal. Every concrete transition remains enabled and agrees with the paired contract action.
\* The checker-only normalization can coincide with a concrete self-loop; compare changing states.
PairTransitionEquivalent == [][(vars # vars' /\ ExtendedNext) => PairExtendedNext]_PairVars

Witness_PendingRemovalPaired == ~\E p \in Paths :
    /\ p # 1
    /\ live[1] = Directory
    /\ p \notin replaced
    /\ QuotientPathEmpty(p)
    /\ abstractPending[p] = "remove"
    /\ pairedPending[p] = "none"

Witness_DurableRemovalRetained == ~\E p \in Paths :
    /\ p # 1
    /\ live[p] = Absent
    /\ EffectiveDurable(p).kind = "file"
    /\ abstractPending[p] = "remove"
    /\ QuotientPending[p] = "remove"

Witness_SyncedHistoryPaired == ~\E p \in Paths :
    /\ p # 1
    /\ live[1] = Directory
    /\ QuotientPathEmpty(p)
    /\ abstractSynced[p].kind = "data"
    /\ pairedSynced[p] = Vfs!NoData

Witness_SameHistoryPaired == ~\E p \in Paths :
    /\ p # 1
    /\ QuotientPathEmpty(p)
    /\ abstractPending[p] \notin {"rename", "publish"}
    /\ abstractSame[p]
    /\ ~pairedSame[p]

Witness_ReplacedMarkPaired == ~\E p \in Paths :
    /\ p # 1
    /\ live[1] = Directory
    /\ QuotientPathEmpty(p)
    /\ p \in replaced
    /\ p \notin pairedReplaced

====
