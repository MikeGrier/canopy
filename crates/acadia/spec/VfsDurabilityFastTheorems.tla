\* Copyright (c) Michael Grier.
--------------------- MODULE VfsDurabilityFastTheorems ---------------------
(***************************************************************************)
(* The fast restatements are the contract's actions: on a state whose      *)
(* variables are functions on Paths, SyncDirFast(p) holds of exactly the   *)
(* steps SyncDir(p) holds of, and MoveFast(move) of exactly those          *)
(* Move(move) holds of. DomainsAlways shows every behaviour of the         *)
(* contract keeps that hypothesis.                                         *)
(***************************************************************************)
EXTENDS VfsDurabilityFast, VfsDurabilityTheorems, TLAPS

\* A path whose parent is a path is one of that path's children; Parent gives 0 to anything not a
\* path, and 0 is not one.
THEOREM ParentIsPath ==
    ASSUME NEW p \in Paths, NEW c, Parent(c) = p
    PROVE c \in Children(p)
  BY PathsPositive, ParentTableDomain DEF Parent, Children

THEOREM SyncDirFastIsSyncDir ==
    ASSUME VfsDomains, NEW p \in Paths
    PROVE SyncDirFast(p) <=> SyncDir(p)
<1> DEFINE children == Children(p)
           named == SyncDirOwn(p) \cup children
           hidden == SyncDirHidden(p, children)
<1>1. children \subseteq Paths
  BY DEF Children
<1>2. named \subseteq Paths /\ hidden \subseteq Paths
  BY <1>1 DEF SyncDirOwn, SyncDirHidden
<1>3. ASSUME NEW x \in Paths \ named
      PROVE ~(x = p /\ Parent(p) = 0) /\ Parent(x) # p
  BY DEF SyncDirOwn, Children
<1>4. \A x \in Paths \ (named \cup hidden) : SyncDirDurableAt(p, x) = durable[x]
  <2> SUFFICES ASSUME NEW x \in Paths \ (named \cup hidden)
               PROVE SyncDirDurableAt(p, x) = durable[x]
    OBVIOUS
  <2>1. ~(x = p /\ Parent(p) = 0) /\ Parent(x) # p
    BY <1>3
  <2>2. CASE \E child \in Ancestors(x) : SyncHides(p, child)
    <3>1. PICK child \in Ancestors(x) : SyncHides(p, child)
      BY <2>2
    <3>2. child \in children
      BY <3>1, ParentIsPath DEF SyncHides
    <3>3. hidden = {q \in Paths : durable[q] # Absent /\ \E c \in Ancestors(q) : SyncHides(p, c)}
      BY <3>1, <3>2 DEF SyncDirHidden
    <3>4. x \notin hidden
      OBVIOUS
    <3>5. durable[x] = Absent
      BY <3>1, <3>3, <3>4
    <3> QED
      BY <2>1, <2>2, <3>5 DEF SyncDirDurableAt
  <2>3. CASE ~\E child \in Ancestors(x) : SyncHides(p, child)
    BY <2>1, <2>3 DEF SyncDirDurableAt
  <2> QED
    BY <2>2, <2>3
<1>5. \A x \in Paths \ named : SyncDirSameAt(p, x) = same[x] /\ SyncDirStagingAt(p, x) = staging[x]
  BY <1>3 DEF SyncDirSameAt, SyncDirStagingAt
<1>6. \A x \in Paths \ children : SyncDirSyncedAt(p, x) = synced[x] /\ SyncDirPendingAt(p, x) = pending[x]
  BY DEF SyncDirSyncedAt, SyncDirPendingAt, Children
<1>7. /\ [q \in named \cup hidden |-> SyncDirDurableAt(p, q)] @@ durable
           = [q \in Paths |-> SyncDirDurableAt(p, q)]
      /\ [q \in named |-> SyncDirSameAt(p, q)] @@ same = [q \in Paths |-> SyncDirSameAt(p, q)]
      /\ [q \in children |-> SyncDirSyncedAt(p, q)] @@ synced = [q \in Paths |-> SyncDirSyncedAt(p, q)]
      /\ [q \in children |-> SyncDirPendingAt(p, q)] @@ pending = [q \in Paths |-> SyncDirPendingAt(p, q)]
      /\ [q \in named |-> SyncDirStagingAt(p, q)] @@ staging = [q \in Paths |-> SyncDirStagingAt(p, q)]
  BY <1>1, <1>2, <1>4, <1>5, <1>6 DEF VfsDomains
<1> QED
  BY <1>7 DEF SyncDirFast, SyncDir, SyncDirDurableAt, SyncDirSameAt, SyncDirSyncedAt,
            SyncDirPendingAt, SyncDirStagingAt

THEOREM MoveFastIsMove ==
    ASSUME VfsDomains, NEW move
    PROVE MoveFast(move) <=> Move(move)
<1>1. CASE move \notin AvailableMoves
  BY <1>1 DEF MoveFast, Move
<1>2. CASE move \in AvailableMoves
  <2> DEFINE touched == MoveTouched(move)
  <2>1. touched \subseteq Paths
    BY <1>2 DEF MoveTouched, AvailableMoves
  <2>2. ASSUME NEW x \in Paths \ touched
        PROVE ~Moved(move, x) /\ ~Placed(move, x)
    BY DEF MoveTouched, Moved, Placed
  <2>3. \A x \in Paths \ touched :
            /\ MoveLiveAt(move, x) = live[x]
            /\ MoveDurableAt(move, x) = durable[x]
            /\ MoveSyncedAt(move, x) = synced[x]
            /\ MoveSameAt(move, x) = same[x]
            /\ MovePendingAt(move, x) = pending[x]
            /\ MoveStagingAt(move, x) = staging[x]
    BY <2>2 DEF MoveLiveAt, MoveDurableAt, MoveSyncedAt, MoveSameAt, MovePendingAt, MoveStagingAt
  <2>4. /\ [p \in touched |-> MoveLiveAt(move, p)] @@ live = [p \in Paths |-> MoveLiveAt(move, p)]
        /\ [p \in touched |-> MoveDurableAt(move, p)] @@ durable = [p \in Paths |-> MoveDurableAt(move, p)]
        /\ [p \in touched |-> MoveSyncedAt(move, p)] @@ synced = [p \in Paths |-> MoveSyncedAt(move, p)]
        /\ [p \in touched |-> MoveSameAt(move, p)] @@ same = [p \in Paths |-> MoveSameAt(move, p)]
        /\ [p \in touched |-> MovePendingAt(move, p)] @@ pending = [p \in Paths |-> MovePendingAt(move, p)]
        /\ [p \in touched |-> MoveStagingAt(move, p)] @@ staging = [p \in Paths |-> MoveStagingAt(move, p)]
    BY <2>1, <2>3 DEF VfsDomains
  <2> QED
    BY <2>4 DEF MoveFast, Move, MoveLiveAt, MoveDurableAt, MoveSyncedAt, MoveSameAt,
              MovePendingAt, MoveStagingAt
<1> QED
  BY <1>1, <1>2
=============================================================================
