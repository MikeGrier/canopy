\* Copyright (c) Michael Grier.
------------------------ MODULE VfsDurabilityFast ------------------------
(***************************************************************************)
(* Restatements of the contract's directory sync and move that evaluate   *)
(* only the paths the action can change. Each per-path body is the        *)
(* contract's own; the rest of each function is carried over unchanged    *)
(* with @@, which TLC implements natively. Each action here is equivalent *)
(* to the contract action it restates.                                    *)
(***************************************************************************)
EXTENDS VfsDurability, TLC

\* The contract's per-path bodies of SyncDir(p), verbatim.
SyncDirDurableAt(p, q) ==
    IF q = p /\ Parent(p) = 0 THEN Directory
    ELSE IF Parent(q) = p THEN
        IF live[q] = Absent THEN Absent
        ELSE IF live[q].kind = "file"
             THEN File(IF synced[q].kind = "data" THEN synced[q] ELSE Unknown)
        ELSE Directory
    ELSE IF \E child \in Ancestors(q) : SyncHides(p, child) THEN Absent
    ELSE durable[q]
SyncDirSameAt(p, q) ==
    IF q = p /\ Parent(p) = 0 THEN TRUE
    ELSE IF Parent(q) = p THEN live[q] # Absent ELSE same[q]
SyncDirSyncedAt(p, q) == IF Parent(q) = p /\ live[q] = Absent THEN NoData ELSE synced[q]
SyncDirPendingAt(p, q) == IF Parent(q) = p /\ live[q] = Absent THEN "none" ELSE pending[q]
SyncDirStagingAt(p, q) == IF Parent(q) = p \/ (q = p /\ Parent(p) = 0) THEN NoData ELSE staging[q]

\* The paths a sync of p can change: p itself when it is at the root, its children, and the durable
\* paths below a child whose durable subtree the sync discards. Below such a child the contract
\* makes a path absent, which changes nothing where the path is already absent, so only durable
\* paths are walked; and only when such a child exists, the one case in which any path's own
\* ancestors hold one.
SyncDirOwn(p) == IF Parent(p) = 0 THEN {p} ELSE {}
SyncDirHidden(p, children) ==
    IF \E child \in children : SyncHides(p, child)
    THEN {q \in Paths : durable[q] # Absent /\ \E child \in Ancestors(q) : SyncHides(p, child)}
    ELSE {}

SyncDirFast(p) ==
    LET children == Children(p)
        named == SyncDirOwn(p) \cup children
    IN
    /\ live[p] = Directory
    /\ durable' = [q \in named \cup SyncDirHidden(p, children) |-> SyncDirDurableAt(p, q)] @@ durable
    /\ same' = [q \in named |-> SyncDirSameAt(p, q)] @@ same
    /\ synced' = [q \in children |-> SyncDirSyncedAt(p, q)] @@ synced
    /\ pending' = [q \in children |-> SyncDirPendingAt(p, q)] @@ pending
    /\ staging' = IF Control = "dir-sync-keeps-staging" THEN staging
                  ELSE [q \in named |-> SyncDirStagingAt(p, q)] @@ staging
    /\ UNCHANGED live

\* The contract's per-path bodies of Move(move), verbatim.
MoveLiveAt(move, p) ==
    IF Moved(move, p) THEN Absent
    ELSE IF Placed(move, p) THEN
        LET old == SourceOf(move, p).old
        IN IF p = move.to /\ Control = "rename-mixes-destination"
               /\ live[old].kind = "file" /\ live[p].kind = "file"
           THEN File(Mixed(Data(live[p]), Data(live[old])))
           ELSE live[old]
    ELSE live[p]
MoveDurableAt(move, p) ==
    IF Moved(move, p) /\ live[p].kind = "file" /\ durable[p].kind = "file"
    THEN File(Unknown)
    ELSE IF Placed(move, p) /\ p # move.to /\ durable[SourceOf(move, p).old] # Absent
    THEN durable[SourceOf(move, p).old] ELSE durable[p]
MoveSyncedAt(move, p) ==
    IF Moved(move, p) /\ live[p].kind = "file" /\ durable[p].kind = "file"
    THEN NoData
    ELSE IF Placed(move, p) THEN synced[SourceOf(move, p).old] ELSE synced[p]
MoveSameAt(move, p) ==
    IF Placed(move, p)
    THEN p # move.to /\ durable[SourceOf(move, p).old] # Absent /\ same[SourceOf(move, p).old]
    ELSE same[p]
MovePendingAt(move, p) ==
    IF Moved(move, p) THEN "remove"
    ELSE IF Placed(move, p) THEN
        IF pending[SourceOf(move, p).old] \in {"write", "rename-write"}
        THEN "rename-write" ELSE "rename"
    ELSE pending[p]
MoveStagingAt(move, p) ==
    IF Placed(move, p) /\ p # move.to /\ durable[SourceOf(move, p).old] # Absent
    THEN NoData ELSE staging[p]

\* A move changes only the paths it moves or places.
MoveTouched(move) == {pair.old : pair \in move.pairs} \cup {pair.new : pair \in move.pairs}

MoveFast(move) ==
    LET touched == MoveTouched(move)
    IN
    /\ move \in AvailableMoves /\ move.from # move.to
    /\ live[move.from].kind \in {"file", "dir"} /\ ParentLive(Parent(move.to))
    /\ \A pair \in move.pairs : live[pair.old] # Absent <=> Under(pair.old, move.from)
    /\ \A pair \in move.pairs : Parent(pair.new) # Parent(move.to)
       => \E ancestor \in move.pairs : ancestor.new = Parent(pair.new)
    /\ live[move.to] = Absent \/ live[move.to].kind = live[move.from].kind
    /\ live[move.to] = Directory => \A q \in Children(move.to) : live[q] = Absent
    /\ live' = [p \in touched |-> MoveLiveAt(move, p)] @@ live
    /\ durable' = [p \in touched |-> MoveDurableAt(move, p)] @@ durable
    /\ synced' = [p \in touched |-> MoveSyncedAt(move, p)] @@ synced
    /\ same' = [p \in touched |-> MoveSameAt(move, p)] @@ same
    /\ pending' = [p \in touched |-> MovePendingAt(move, p)] @@ pending
    /\ staging' = [p \in touched |-> MoveStagingAt(move, p)] @@ staging
=============================================================================
