\* Copyright (c) Michael Grier.
----------------------- MODULE MemFsDurability ---------------------------
(***************************************************************************)
(* A finite durability model of MemFs. Paths are abstract identities; Parent *)
(* names their tree relation and Moves names the subtree rebasings a rename  *)
(* may perform. Files carry inode identity, while directory fsync reconciles *)
(* names without syncing child data. Carried snapshots preserve durable      *)
(* directory contents across a rename or while an ancestor still names a    *)
(* file. Removing a directory, empty or not, drops the carried snapshots at  *)
(* or beneath it, marks its path replaced so a directory made there later    *)
(* starts empty, and leaves the durable tree to its parent's next sync. A    *)
(* crash replaces live names and bytes with their durable state by default. *)
(* allocation takes the smallest free inode; a trace can supply a recorded  *)
(* identity. The relation itself has no step counter.                       *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets, Sequences, TLC, MemFsCrashOutcomes

CONSTANTS
    \* @type: Set(Int);
    Paths,
    \* @type: Set(Str);
    Values,
    \* @type: Int;
    MaxInodes,
    \* @type: Int -> Int;
    ParentTable,
    \* @type: Set({from: Int, to: Int, pairs: Set({old: Int, new: Int})});
    Moves,
    \* @type: Str;
    Control

ASSUME Paths \subseteq Nat \ {0}
ASSUME Values # {}
ASSUME MaxInodes \in Nat
ASSUME DOMAIN ParentTable = Paths
ASSUME \A p \in Paths : ParentTable[p] = 0 \/ ParentTable[p] \in Paths
ASSUME Control \in {"none", "file-fsync-skips-data", "dir-fsync-fails-to-name",
                    "rename-loses-carried", "crash-keeps-live",
                    "removal-keeps-carried", "remove-tree-leaves-descendants",
                    "remove-tree-is-durable", "removal-keeps-the-path", "rename-ignores-kind",
                    "append-skips-data", "truncate-skips-zero-growth", "copy-aliases-source",
                    "publish-skips-durable-data", "root-fsync-keeps-descendants",
                    "file-rename-marks-replaced"}

Absent == [kind |-> "absent", inode |-> 0]
Directory == [kind |-> "dir", inode |-> 0]
File(inode) == [kind |-> "file", inode |-> inode]
Inodes == 1..MaxInodes
MaxValueBytes == CHOOSE n \in {Len(value) \div 2 : value \in Values} :
    \A m \in {Len(value) \div 2 : value \in Values} : m <= n
Node == {Absent, Directory} \cup
       {[kind |-> "file", inode |-> inode] : inode \in Inodes}
None == "none"
\* A snapshot records only the paths it names, so its domain is exactly the paths whose node is
\* not Absent; carried records only the paths that carry a non-empty snapshot. Both encodings are
\* canonical, so equal states have equal values, and their size follows the snapshots in flight
\* rather than Paths x Paths.
NoSnapshot == [p \in {} |-> Absent]
NoCarried == [p \in {} |-> NoSnapshot]
SnapshotAt(snapshot, p) == IF p \in DOMAIN snapshot THEN snapshot[p] ELSE Absent
SnapshotEmpty(snapshot) == DOMAIN snapshot = {}
\* The snapshot of F over S, recording the paths where F names something.
Recorded(S, F(_)) == [p \in {q \in S : F(q) # Absent} |-> F(p)]
\* The carried snapshots F over S, keeping the paths whose snapshot is not empty.
Carrying(S, F(_)) == [p \in {q \in S : ~SnapshotEmpty(F(q))} |-> F(p)]

VARIABLES
    \* @type: Int -> {kind: Str, inode: Int};
    live,
    \* @type: Int -> {kind: Str, inode: Int};
    durable,
    \* @type: Int -> Str;
    liveData,
    \* @type: Int -> Str;
    durableData,
    \* @type: Int -> (Int -> {kind: Str, inode: Int});
    carried,
    \* @type: Set(Int);
    replaced,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    abstractLive,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    abstractDurable,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    abstractSynced,
    \* @type: Int -> Str;
    abstractPending,
    \* @type: Int -> Bool;
    abstractSame,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    abstractStaging

contract == <<abstractLive, abstractDurable, abstractSynced, abstractPending, abstractSame, abstractStaging>>
vars == <<live, durable, liveData, durableData, carried, replaced, contract>>

DefaultParent(p) ==
    CASE p = 1 -> 0
      [] p \in {2, 3, 6, 7, 8} -> 1
      [] p = 4 -> 2
      [] p = 5 -> 3
      [] p = 9 -> 8
      [] p = 10 -> 9
      [] p \in {11, 13} -> 6
      [] p = 12 -> 11
      [] p = 14 -> 13
      [] OTHER -> 0

DefaultParentTable == [p \in Paths |-> DefaultParent(p)]
Parent(p) == IF p \in DOMAIN ParentTable THEN ParentTable[p] ELSE 0

DirectChildrenOf == [p \in Paths \cup {0} |-> {q \in Paths : Parent(q) = p}]
DirectChildren(p) == IF p \in DOMAIN DirectChildrenOf THEN DirectChildrenOf[p] ELSE {}

RECURSIVE WalkParents(_, _)
WalkParents(p, seen) ==
    IF p = 0 \/ p \in seen THEN {}
    ELSE LET parent == Parent(p)
         IN IF parent = 0 THEN {} ELSE {parent} \cup WalkParents(parent, seen \cup {p})

AncestorsOf == [p \in Paths |-> WalkParents(p, {})]
Ancestors(p) == IF p \in Paths THEN AncestorsOf[p] ELSE {}
ASSUME \A p \in Paths : p \notin Ancestors(p)

\* Each subtree is built down the children table -- a root and its children's subtrees -- so every
\* subtree together costs the sum of their sizes, not a scan of every path for each root.
BelowRec[root \in Paths] == {root} \cup UNION {BelowRec[c] : c \in DirectChildren(root)}
BelowOf == [root \in Paths |-> BelowRec[root]]
Below(root) == IF root \in Paths THEN BelowOf[root] ELSE {}

DefaultMoves == {
    [from |-> 8, to |-> 6,
     pairs |-> {[old |-> 8, new |-> 6], [old |-> 9, new |-> 11],
                [old |-> 10, new |-> 12]}],
    [from |-> 4, to |-> 5, pairs |-> {[old |-> 4, new |-> 5]}],
    [from |-> 9, to |-> 13,
     pairs |-> {[old |-> 9, new |-> 13], [old |-> 10, new |-> 14]}]
}

ExtendedMoves == DefaultMoves \cup {
    [from |-> 2, to |-> 3, pairs |-> {[old |-> 2, new |-> 3]}],
    [from |-> 3, to |-> 2, pairs |-> {[old |-> 3, new |-> 2]}]
}

PresentSubtree(root, state) == Recorded(Below(root), LAMBDA p : state[p])

Rebase(snapshot, move) == Recorded({pair.old : pair \in move.pairs}, LAMBDA p :
    SnapshotAt(snapshot, (CHOOSE pair \in move.pairs : pair.old = p).new))

CarriedAt(p) == IF p \in DOMAIN carried THEN carried[p] ELSE NoSnapshot

MoveSnapshot(from, move) ==
    LET old == IF ~SnapshotEmpty(CarriedAt(from))
               THEN CarriedAt(from)
               ELSE IF durable[from] = Directory /\ \A a \in Ancestors(from) \cup {from} : a \notin replaced
                    THEN PresentSubtree(from, durable) ELSE NoSnapshot
    IN Recorded({pair.new : pair \in move.pairs}, LAMBDA p :
        SnapshotAt(old, (CHOOSE pair \in move.pairs : pair.new = p).old))

Nodes(state) == UNION {IF state[p].kind = "file" THEN {state[p].inode} ELSE {} : p \in DOMAIN state}
SnapshotInodes(snapshots) == UNION {Nodes(snapshots[p]) : p \in DOMAIN snapshots}
\* The data of the inodes in used; every other inode holds none. Callers pass the inodes a step's
\* successor names, a primed expression, and TLC re-evaluates such an argument at every use, so it
\* is bound once as a function argument rather than tested as itself for every inode.
Keep(data, used) == [u \in {used} |-> [i \in Inodes |-> IF i \in u THEN data[i] ELSE None]][used]
ReadData(data, inode) == IF data[inode] = None THEN "" ELSE data[inode]

\* One token per pair of hex digits, a final odd digit its own token. A function over token
\* positions, not a recursion: TLC spends many stack frames per recursive call, and recorded values
\* run to hundreds of bytes.
\* @type: (Str) => Seq(Str);
Bytes(value) ==
    [i \in 1..((Len(value) + 1) \div 2) |->
        LET token == SubSeq(value, 2 * i - 1, IF 2 * i <= Len(value) THEN 2 * i ELSE 2 * i - 1)
        IN IF token = "00" THEN "0" ELSE token]
ContractValues == {<<>>, <<"0">>} \cup {Bytes(value) : value \in Values}

ProjectedLive == abstractLive
ProjectedDurable == abstractDurable
ProjectedSynced == abstractSynced
ProjectedPending == abstractPending
ProjectedSame == abstractSame
ProjectedStaging == abstractStaging

Vfs == INSTANCE VfsDurability WITH
    Paths <- Paths,
    Values <- ContractValues,
    ParentTable <- ParentTable,
    Moves <- Moves,
    Staging <- {},
    NoStaleData <- TRUE,
    Control <- "none",
    live <- ProjectedLive,
    durable <- ProjectedDurable,
    synced <- ProjectedSynced,
    pending <- ProjectedPending,
    same <- ProjectedSame,
    staging <- ProjectedStaging

CarriedCandidates(p) == {a \in Ancestors(p) : SnapshotAt(CarriedAt(a), p) # Absent}
EffectiveDurable(p) ==
    IF durable[p] # Absent \/ CarriedCandidates(p) = {} THEN durable[p]
    ELSE LET a == CHOOSE a \in CarriedCandidates(p) :
                    \A b \in CarriedCandidates(p) : Cardinality(Ancestors(b)) <= Cardinality(Ancestors(a))
         IN SnapshotAt(CarriedAt(a), p)

NodeKindsMatch(abstract, concrete) == abstract.kind = concrete.kind
NodeDataMatches(abstract, concrete, data) ==
    abstract.kind = "file" /\ concrete.kind = "file" =>
        IF data[concrete.inode] = None THEN abstract.tail
        ELSE IF abstract.tail THEN Vfs!Prefix(abstract.value, Bytes(data[concrete.inode])) /\
                                   Len(Bytes(data[concrete.inode])) - Len(abstract.value) <= abstract.limit
             ELSE abstract.value = Bytes(data[concrete.inode])
NodeMatches(abstract, concrete, data) ==
    NodeKindsMatch(abstract, concrete) /\ NodeDataMatches(abstract, concrete, data)

SyncedMatches(p) ==
    LET data == ProjectedSynced[p]
        node == IF live[p].kind = "file" THEN live[p] ELSE EffectiveDurable(p)
    IN data.kind # "data" \/ data.tail \/ node.kind # "file" \/
       (live[p].kind # "file" /\ ~ProjectedSame[p]) \/
       (durableData[node.inode] # None /\ data.value = Bytes(durableData[node.inode]))

\* Audience: internal. The abstract and concrete live names have the same kind at each path.
LiveNamesMatch == \A p \in Paths : NodeKindsMatch(ProjectedLive[p], live[p])

\* Audience: internal. Known abstract live file data equals the concrete live file's bytes.
LiveDataMatches == \A p \in Paths : NodeDataMatches(ProjectedLive[p], live[p], liveData)

\* Audience: internal. The abstract durable names match concrete names and carried snapshots.
DurableNamesMatch == \A p \in Paths : NodeKindsMatch(ProjectedDurable[p], EffectiveDurable(p))

\* Audience: internal. Known abstract durable data equals the effective concrete file's bytes.
DurableDataMatches == \A p \in Paths : NodeDataMatches(ProjectedDurable[p], EffectiveDurable(p), durableData)

\* Audience: internal. A known synced value agrees with the concrete file's durable bytes.
SyncedDataMatches == \A p \in Paths : SyncedMatches(p)

\* Audience: internal. Paths marked as the same live and durable file share the concrete inode.
SameFileIdentityMatches == \A p \in Paths :
    ProjectedSame[p] /\ live[p].kind = "file" /\ EffectiveDurable(p).kind = "file"
    => live[p].inode = EffectiveDurable(p).inode

\* Audience: internal. MemFs has no publication staging names to project.
StagingMatches == \A p \in Paths : ProjectedStaging[p] = Vfs!NoData

CrashDataMatches == \A p \in Paths : durable[p].kind = "file" =>
    IF durableData[durable[p].inode] = None THEN ProjectedDurable'[p] = Vfs!File(Vfs!Unknown)
    ELSE ProjectedDurable'[p] = Vfs!File(Vfs!Known(Bytes(durableData[durable[p].inode])))

\* Audience: internal. The abstract state names exactly the mechanism's effective tree and
\* preserves known data; unknown whole-file data can resolve to concrete bytes.
ContractMatches ==
    /\ LiveNamesMatch
    /\ LiveDataMatches
    /\ DurableNamesMatch
    /\ DurableDataMatches
    /\ SyncedDataMatches
    /\ SameFileIdentityMatches
    /\ StagingMatches

Init ==
    /\ live = [p \in Paths |-> Absent]
    /\ durable = [p \in Paths |-> Absent]
    /\ liveData = [i \in Inodes |-> None]
    /\ durableData = [i \in Inodes |-> None]
    /\ carried = NoCarried
    /\ replaced = {}
    /\ Vfs!Init

DurableInodes(state, snapshots) == Nodes(state) \cup SnapshotInodes(snapshots)
FreeInodes == Inodes \ (Nodes(live) \cup DurableInodes(durable, carried))
Fresh == CHOOSE i \in FreeInodes : \A j \in FreeInodes : i <= j

ReferencedInodes == Nodes(live) \cup DurableInodes(durable, carried)
ViewPath(p, swapped) == IF ~swapped THEN p ELSE CASE p = 2 -> 3 [] p = 3 -> 2 [] OTHER -> p
SwapMove(move) == [from |-> ViewPath(move.from, TRUE), to |-> ViewPath(move.to, TRUE),
    pairs |-> {[old |-> ViewPath(pair.old, TRUE), new |-> ViewPath(pair.new, TRUE)] : pair \in move.pairs}]
AvailableMoves == {move \in Moves :
    /\ move.from \in Paths
    /\ move.to \in Paths
    /\ \A pair \in move.pairs : pair.old \in Paths /\ pair.new \in Paths}
\* The three-path topology admits swapping its root children and available moves.
SiblingSwap == Paths = {1, 2, 3} /\ Parent(1) = 0 /\ Parent(2) = 1 /\ Parent(3) = 1 /\
    \A move \in AvailableMoves : SwapMove(move) \in AvailableMoves
OccurrenceKeys(i, swapped) ==
    {<<ViewPath(p, swapped), "live", 0>> : p \in {q \in Paths : live[q].kind = "file" /\ live[q].inode = i}}
    \cup {<<ViewPath(p, swapped), "durable", 0>> : p \in {q \in Paths : durable[q].kind = "file" /\ durable[q].inode = i}}
    \cup {<<ViewPath(pair[2], swapped), "carried", ViewPath(pair[1], swapped)>> :
        pair \in {x \in UNION {{a} \X DOMAIN carried[a] : a \in DOMAIN carried} :
            carried[x[1]][x[2]].kind = "file" /\ carried[x[1]][x[2]].inode = i}}
RoleRank(role) == CASE role = "live" -> 0 [] role = "durable" -> 1 [] OTHER -> 2
KeyBefore(a, b) ==
    a[1] < b[1] \/ (a[1] = b[1] /\ (RoleRank(a[2]) < RoleRank(b[2]) \/
        (RoleRank(a[2]) = RoleRank(b[2]) /\ a[3] < b[3])))
FirstOccurrence(i, swapped) == CHOOSE key \in OccurrenceKeys(i, swapped) :
    \A other \in OccurrenceKeys(i, swapped) : key = other \/ KeyBefore(key, other)
CanonicalInodeIn(i, swapped) == 1 + Cardinality({j \in ReferencedInodes :
    KeyBefore(FirstOccurrence(j, swapped), FirstOccurrence(i, swapped))})
CanonicalInode(i) == CanonicalInodeIn(i, FALSE)
CanonicalNode(node, swapped) == IF node.kind = "file" THEN File(CanonicalInodeIn(node.inode, swapped)) ELSE node
CanonicalTree(tree, swapped) == [p \in Paths |-> CanonicalNode(tree[ViewPath(p, swapped)], swapped)]
CanonicalCarried(swapped) == [a \in {ViewPath(b, swapped) : b \in DOMAIN carried} |->
    LET snapshot == carried[ViewPath(a, swapped)]
    IN [p \in {ViewPath(q, swapped) : q \in DOMAIN snapshot} |->
        CanonicalNode(snapshot[ViewPath(p, swapped)], swapped)]]
CanonicalData(data, swapped) == {<<CanonicalInodeIn(i, swapped), data[i]>> : i \in ReferencedInodes}
ViewMap(state, swapped) == [p \in Paths |-> state[ViewPath(p, swapped)]]
\* No live or effective durable name or carried snapshot remains at or below the path.
QuotientPathEmpty(p) ==
    \A q \in Below(p) : live[q] = Absent /\ EffectiveDurable(q) = Absent /\ SnapshotEmpty(CarriedAt(q))
PendingKey(pending) == [p \in Paths |->
    IF pending[p] = "remove" /\ QuotientPathEmpty(p) THEN "none" ELSE pending[p]]
SyncedKey(synced) == [p \in Paths |-> IF QuotientPathEmpty(p) THEN Vfs!NoData ELSE synced[p]]
SameKey(same, pending) == [p \in Paths |->
    IF QuotientPathEmpty(p) /\ pending[p] \notin {"rename", "publish"} THEN FALSE ELSE same[p]]
\* A replacement mark is consulted only for a durable directory fallback; carried snapshots win.
ReplacementPathInert(p) ==
    /\ durable[p] # Directory
    /\ EffectiveDurable(p) # Directory
ReplacedKey(markers) == {p \in markers : ~ReplacementPathInert(p)}
QuotientPending == PendingKey(abstractPending)
QuotientSynced == SyncedKey(abstractSynced)
QuotientSame == SameKey(abstractSame, abstractPending)
QuotientReplaced == ReplacedKey(replaced)
CanonicalContract(swapped) == <<ViewMap(abstractLive, swapped), ViewMap(abstractDurable, swapped),
    ViewMap(QuotientSynced, swapped), ViewMap(QuotientPending, swapped), ViewMap(QuotientSame, swapped), ViewMap(abstractStaging, swapped)>>
QuotientViewIn(swapped) == <<CanonicalTree(live, swapped), CanonicalTree(durable, swapped), CanonicalData(liveData, swapped),
    CanonicalData(durableData, swapped), CanonicalCarried(swapped), {ViewPath(p, swapped) : p \in QuotientReplaced}, CanonicalContract(swapped)>>

\* Audience: internal. Exhaustive states quotient inode renamings and symmetric sibling paths.
QuotientView == IF SiblingSwap THEN {QuotientViewIn(FALSE), QuotientViewIn(TRUE)} ELSE QuotientViewIn(FALSE)

\* Audience: internal. The quotient never merges distinct inode identities or splits one identity.
QuotientPreservesIdentity == \A i, j \in ReferencedInodes :
    /\ ((i = j) <=> (CanonicalInode(i) = CanonicalInode(j)))
    /\ (SiblingSwap => ((i = j) <=> (CanonicalInodeIn(i, TRUE) = CanonicalInodeIn(j, TRUE))))

\* Audience: internal. The three-path exhaustive quotient exercises the symmetric sibling orientation.
QuotientUsesSiblingSwap == SiblingSwap /\ QuotientPreservesIdentity

Materialize(root, snapshot, state) == [p \in Paths |->
    IF p \in Below(root) THEN SnapshotAt(snapshot, p)
    ELSE state[p]]

MarkReplaced(p) ==
    IF Control = "removal-keeps-the-path" THEN replaced ELSE replaced \cup {p}

DropCarriedUnder(p) ==
    IF Control = "removal-keeps-carried" THEN carried
    ELSE [q \in DOMAIN carried \ Below(p) |-> carried[q]]

ParentLive(parent) == IF parent = 0 THEN TRUE ELSE live[parent] = Directory

CreateDir(p) ==
    /\ live[p] = Absent
    /\ ParentLive(Parent(p))
    /\ live' = [live EXCEPT ![p] = Directory]
    /\ UNCHANGED <<durable, liveData, durableData, carried, replaced>>

CreateFileAt(p, value, inode) ==
    /\ value \in Values
    /\ live[p] = Absent
    /\ ParentLive(Parent(p))
    /\ inode \in FreeInodes
    /\ live' = [live EXCEPT ![p] = File(inode)]
    /\ liveData' = [liveData EXCEPT ![inode] = value]
    /\ durableData' = [durableData EXCEPT ![inode] = None]
    /\ UNCHANGED <<durable, carried, replaced>>

CreateFile(p, value) ==
    /\ FreeInodes # {}
    /\ CreateFileAt(p, value, Fresh)

WriteFile(p, value) ==
    /\ value \in Values
    /\ live[p].kind = "file"
    /\ liveData' = [liveData EXCEPT ![live[p].inode] = value]
    /\ UNCHANGED <<live, durable, durableData, carried, replaced>>

AppendFileAt(p, suffix, value, inode) ==
    IF live[p] = Absent THEN CreateFileAt(p, value, inode) /\ value = suffix
    ELSE /\ live[p].kind = "file"
         /\ value \in Values
         /\ value = ReadData(liveData, live[p].inode) \o suffix
         /\ liveData' = IF Control = "append-skips-data" THEN liveData
                        ELSE [liveData EXCEPT ![live[p].inode] = value]
         /\ UNCHANGED <<live, durable, durableData, carried, replaced>>

AppendFile(p, suffix, value) ==
    IF live[p] = Absent
    THEN /\ FreeInodes # {}
         /\ AppendFileAt(p, suffix, value, Fresh)
    ELSE AppendFileAt(p, suffix, value, 0)

\* Halving keeps the recursion depth at log2(n), so a large extension cannot overflow TLC's stack.
RECURSIVE Zeros(_)
Zeros(n) ==
    IF n = 0 THEN ""
    ELSE LET half == Zeros(n \div 2)
         IN half \o half \o (IF n % 2 = 1 THEN "00" ELSE "")

TruncateFile(p, len, value) ==
    /\ live[p].kind = "file"
    /\ len \in Nat
    /\ value \in Values
    /\ LET old == ReadData(liveData, live[p].inode)
       IN value = IF len * 2 <= Len(old)
                  THEN IF len = 0 THEN "" ELSE SubSeq(old, 1, len * 2)
                  ELSE old \o Zeros(len - Len(old) \div 2)
    /\ liveData' = IF Control = "truncate-skips-zero-growth"
                       /\ len * 2 > Len(ReadData(liveData, live[p].inode))
                   THEN liveData ELSE [liveData EXCEPT ![live[p].inode] = value]
    /\ UNCHANGED <<live, durable, durableData, carried, replaced>>

CopyFileAt(from, to, value, inode) ==
    /\ from # to
    /\ live[from].kind = "file"
    /\ live[to].kind = "file" => live[to].inode # live[from].inode
    /\ value = ReadData(liveData, live[from].inode)
    /\ IF live[to] = Absent /\ Control = "copy-aliases-source"
       THEN /\ live' = [live EXCEPT ![to] = live[from]]
            /\ UNCHANGED <<durable, liveData, durableData, carried, replaced>>
       ELSE IF live[to] = Absent THEN CreateFileAt(to, value, inode)
       ELSE IF live[to].kind = "file" THEN WriteFile(to, value)
       ELSE FALSE

CopyFile(from, to, value) ==
    IF live[to] = Absent
    THEN /\ FreeInodes # {}
         /\ CopyFileAt(from, to, value, Fresh)
    ELSE CopyFileAt(from, to, value, 0)

PublishNewAt(p, value, inode) ==
    /\ value \in Values
    /\ live[p] = Absent
    /\ ParentLive(Parent(p))
    /\ inode \in FreeInodes
    /\ live' = [live EXCEPT ![p] = File(inode)]
    /\ liveData' = [liveData EXCEPT ![inode] = value]
    /\ durableData' = IF Control = "publish-skips-durable-data" THEN durableData
                      ELSE [durableData EXCEPT ![inode] = value]
    /\ UNCHANGED <<durable, carried, replaced>>

PublishNew(p, value) ==
    /\ FreeInodes # {}
    /\ PublishNewAt(p, value, Fresh)

Metadata(p, kind) ==
    /\ live[p].kind = kind
    /\ UNCHANGED <<live, durable, liveData, durableData, carried, replaced>>

RemoveFile(p) ==
    /\ live[p].kind = "file"
    /\ live' = [live EXCEPT ![p] = Absent]
    /\ liveData' = Keep(liveData, Nodes(live'))
    /\ durableData' = Keep(durableData, Nodes(live') \cup DurableInodes(durable, carried))
    /\ UNCHANGED <<durable, carried, replaced>>

RemoveEmptyDir(p) ==
    /\ live[p] = Directory
    /\ \A q \in DirectChildren(p) : live[q] = Absent
    /\ live' = [live EXCEPT ![p] = Absent]
    /\ carried' = DropCarriedUnder(p)
    /\ replaced' = MarkReplaced(p)
    /\ durableData' = Keep(durableData, Nodes(live') \cup DurableInodes(durable, carried'))
    /\ UNCHANGED <<durable, liveData>>

RemoveTree(p) ==
    /\ live[p] = Directory
    /\ live' = IF Control = "remove-tree-leaves-descendants"
               THEN [live EXCEPT ![p] = Absent]
               ELSE [q \in Paths |-> IF q \in Below(p) THEN Absent ELSE live[q]]
    /\ durable' = IF Control = "remove-tree-is-durable"
                  THEN [q \in Paths |-> IF q \in Below(p) THEN Absent ELSE durable[q]]
                  ELSE durable
    /\ carried' = DropCarriedUnder(p)
    /\ replaced' = MarkReplaced(p)
    /\ liveData' = Keep(liveData, Nodes(live'))
    /\ durableData' = Keep(durableData, Nodes(live') \cup DurableInodes(durable', carried'))

SyncFile(p) ==
    /\ live[p].kind = "file"
    /\ durableData' = IF Control = "file-fsync-skips-data"
                      THEN durableData
                      ELSE LET value == ReadData(liveData, live[p].inode)
                           IN [durableData EXCEPT ![live[p].inode] =
                               IF value = "" /\ value \notin Values THEN None ELSE value]
    /\ UNCHANGED <<live, durable, liveData, carried, replaced>>

SyncRootFile(p) ==
    /\ Parent(p) = 0
    /\ live[p].kind = "file"
    /\ durable' = [q \in Paths |->
        IF q = p THEN live[p]
        ELSE IF q \in Below(p) /\ Control # "root-fsync-keeps-descendants" THEN Absent
        ELSE durable[q]]
    /\ LET synced == IF Control = "file-fsync-skips-data" THEN durableData
                     ELSE LET value == ReadData(liveData, live[p].inode)
                          IN [durableData EXCEPT ![live[p].inode] =
                              IF value = "" /\ value \notin Values THEN None ELSE value]
       IN durableData' = Keep(synced, Nodes(live) \cup DurableInodes(durable', carried))
    /\ UNCHANGED <<live, liveData, carried, replaced>>

RemoveSubtree(state, root) == [p \in Paths |->
    IF p \in Below(root) THEN Absent ELSE state[p]]

PlaceSnapshot(root, snapshot, state) == [p \in Paths |->
    IF p \in Below(root) /\ SnapshotAt(snapshot, p) # Absent THEN SnapshotAt(snapshot, p) ELSE
    IF p \in Below(root) THEN Absent ELSE state[p]]

\* What a directory sync takes for child p: its carried snapshot, else its durable subtree when p is
\* durable and not replaced, else nothing. The two operators read that snapshot without building
\* it; a sync consults it for every path below p, and building a subtree per path made one sync
\* cost the square of the subtree. A durable subtree is never empty, since it names p itself.
BaseNonEmpty(p) ==
    IF Control = "rename-loses-carried" THEN FALSE
    ELSE IF ~SnapshotEmpty(CarriedAt(p)) THEN TRUE
    ELSE durable[p] = Directory /\ p \notin replaced

BaseEntry(p, q) ==
    IF Control = "rename-loses-carried" THEN Absent
    ELSE IF ~SnapshotEmpty(CarriedAt(p)) THEN SnapshotAt(CarriedAt(p), q)
    ELSE IF durable[p] = Directory /\ p \notin replaced /\ q \in Below(p) THEN durable[q]
    ELSE Absent

\* The child of p whose subtree holds q, or 0 when q is not below p. It is one of q's own few
\* ancestors, so a sync finds it per path by walking up from q rather than testing every child of p.
ChildToward(p, q) ==
    LET up == {a \in Ancestors(q) \cup {q} : Parent(a) = p}
    IN IF up = {} THEN 0 ELSE CHOOSE a \in up : TRUE

\* What a sync of p makes durable at q. Below a child that is not a live directory nothing
\* survives; a replaced directory is a new one, and what lay beneath its predecessor is gone unless
\* it carries a snapshot of its own; otherwise the child's base supplies q.
SyncedEntry(p, q) ==
    IF q = p THEN Directory
    ELSE IF Parent(q) = p THEN
        IF Control = "dir-fsync-fails-to-name" THEN durable[q]
        ELSE IF live[q] = Absent THEN Absent
        ELSE IF live[q] = Directory THEN
            IF BaseNonEmpty(q) THEN BaseEntry(q, q) ELSE Directory
        ELSE live[q]
    ELSE LET c == ChildToward(p, q)
         IN IF c = 0 THEN durable[q]
            ELSE IF live[c] # Directory THEN Absent
            ELSE IF c \in replaced /\ SnapshotEmpty(CarriedAt(c)) THEN Absent
            ELSE IF BaseNonEmpty(c) THEN BaseEntry(c, q)
            ELSE durable[q]

OwnNeedsCarried(p) ==
    Parent(p) # 0 /\ durable[p] # Directory

\* Every path the refreshed snapshot can name lies below p or in p's own carried snapshot.
RefreshedSnapshot(p) == Recorded(Below(p) \cup DOMAIN CarriedAt(p), LAMBDA q :
    IF q = p THEN Directory
    ELSE IF Parent(q) = p THEN live[q]
    ELSE LET c == ChildToward(p, q)
         IN IF c # 0 /\ live[c] = Directory /\ BaseNonEmpty(c) THEN BaseEntry(c, q)
            ELSE SnapshotAt(CarriedAt(p), q))

\* carried with p's snapshot replaced; an empty snapshot leaves p carrying nothing.
WithCarried(p, snapshot) ==
    LET rest == [q \in DOMAIN carried \ {p} |-> carried[q]]
    IN IF SnapshotEmpty(snapshot) THEN rest ELSE (p :> snapshot) @@ rest

SyncIntoCarried(p) ==
    /\ OwnNeedsCarried(p)
    /\ carried' = WithCarried(p, RefreshedSnapshot(p))
    /\ durableData' = Keep(durableData, Nodes(live) \cup DurableInodes(durable, carried'))
    /\ UNCHANGED <<live, durable, liveData, replaced>>

SyncIntoDurable(p) ==
    /\ ~OwnNeedsCarried(p)
    /\ durable' = [q \in Paths |-> SyncedEntry(p, q)]
    /\ carried' = [q \in DOMAIN carried \ DirectChildren(p) |-> carried[q]]
    /\ replaced' = replaced \ ({p} \cup DirectChildren(p))
    /\ durableData' = Keep(durableData, Nodes(live) \cup DurableInodes(durable', carried'))
    /\ UNCHANGED <<live, liveData>>

SyncDir(p) ==
    /\ live[p] = Directory
    /\ SyncIntoCarried(p) \/ SyncIntoDurable(p)

CompatibleDestination(source, destination) ==
    IF Control = "rename-ignores-kind" THEN destination \in {Absent, Directory}
    ELSE destination = Absent \/ destination.kind = source.kind

\* A placed path takes the snapshot its source carried; every other path in the source or
\* destination subtree loses its own.
MovedCarried(move, captured) ==
    Carrying({pair.new : pair \in move.pairs} \cup (DOMAIN carried \ (Below(move.from) \cup Below(move.to))),
        LAMBDA q :
            IF \E pair \in move.pairs : pair.new = q
            THEN LET pair == CHOOSE pair \in move.pairs : pair.new = q
                 IN IF pair.old = move.from THEN captured
                    ELSE IF ~SnapshotEmpty(CarriedAt(pair.old)) THEN MoveSnapshot(pair.old, move)
                    ELSE NoSnapshot
            ELSE carried[q])

\* For each move, the paths it vacates and the source of each path it places. Moves is a constant,
\* so the tables are built once rather than searched per path and pair on every move.
MoveOlds == [m \in Moves |-> {pair.old : pair \in m.pairs}]
MoveSource == [m \in Moves |->
    [q \in {pair.new : pair \in m.pairs} |-> (CHOOSE pair \in m.pairs : pair.new = q).old]]

MovedLive(olds, source) == [p \in Paths |->
    IF p \in olds THEN Absent
    ELSE IF p \in DOMAIN source THEN live[source[p]]
    ELSE live[p]]

Move(move) ==
    /\ move \in Moves
    /\ live[move.from].kind \in {"file", "dir"}
    /\ \A pair \in move.pairs : live[pair.old] # Absent <=> pair.old \in Below(move.from)
    /\ ParentLive(Parent(move.to))
    /\ \A pair \in move.pairs : Parent(pair.new) # Parent(move.to)
        => \E ancestor \in move.pairs : ancestor.new = Parent(pair.new)
    /\ CompatibleDestination(live[move.from], live[move.to])
    /\ live[move.to] = Directory => \A q \in DirectChildren(move.to) : live[q] = Absent
    /\ LET captured == MoveSnapshot(move.from, move)
       IN /\ live' = MovedLive(MoveOlds[move], MoveSource[move])
          /\ carried' = IF live[move.from] = Directory
                       THEN MovedCarried(move, captured)
                       ELSE carried
          /\ replaced' = IF live[move.from] = Directory \/ Control = "file-rename-marks-replaced"
                          THEN replaced \cup {move.from, move.to} ELSE replaced
          /\ liveData' = Keep(liveData, Nodes(live'))
          /\ durableData' = Keep(durableData, Nodes(live') \cup DurableInodes(durable, carried'))
    /\ UNCHANGED durable

\* The bytes a crash leaves at each inode a durable name keeps, `kept`; a kept file never synced
\* reads as empty.
RecoveredData(kept) == [i \in Inodes |->
    IF i \notin kept THEN None
    ELSE IF durableData[i] = None /\ "" \in Values THEN ""
    ELSE durableData[i]]

Crash ==
    /\ live' = IF Control = "crash-keeps-live" THEN live ELSE durable
    /\ carried' = NoCarried
    /\ replaced' = {}
    /\ liveData' = IF Control = "crash-keeps-live" THEN Keep(liveData, Nodes(live'))
                   ELSE RecoveredData(Nodes(durable))
    /\ durableData' = Keep(durableData, Nodes(live') \cup DurableInodes(durable, carried'))
    /\ UNCHANGED durable

\* A separate relation for selectable crash resolutions; the default Crash above stays unchanged.
\* The choice and data conditions are predicates as well as sets: TLC tests membership in a set
\* comprehension by enumerating it, which a recorded outcome over dozens of paths cannot afford.
OutcomeChoiceAllowed(choice) == \A p \in Paths : choice[p] \in PathChoices(live[p])
OutcomeChoices == {choice \in [Paths -> Choices] : OutcomeChoiceAllowed(choice)}
OutcomeNames(choice) == [p \in Paths |-> Name(choice[p], live[p], durable[p])]

\* Every file the outcome keeps holds bytes that each of its kept names allows, and an inode no kept
\* name holds keeps none. Aggregates over the namespace are passed as operator arguments, which TLC
\* evaluates once, rather than recomputed for each inode or path.
OutcomeDataAllowedIn(choice, selected, data, kept) ==
    /\ \A i \in Inodes : IF i \in kept THEN data[i] \in Values \cup {None} ELSE data[i] = None
    /\ \A p \in Paths : selected[p].kind = "file" =>
           LET i == selected[p].inode
           IN data[i] \in Data(choice[p], liveData[i], durableData[i], abstractPending[p], Values)

OutcomeDataAllowed(choice, selected, data) == OutcomeDataAllowedIn(choice, selected, data, Nodes(selected))

OutcomeData(choice, selected) ==
    {data \in [Inodes -> Values \cup {None}] : OutcomeDataAllowed(choice, selected, data)}

CrashOutcomeAs(choice, data, selected) ==
    /\ live' = selected
    /\ durable' = selected
    /\ OutcomeDataAllowed(choice, selected, data)
    /\ liveData' = data
    /\ durableData' = data

\* The crash resolution `choice` that leaves `data` as every surviving file's bytes.
CrashOutcomeWith(choice, data) ==
    /\ OutcomeChoiceAllowed(choice)
    /\ CrashOutcomeAs(choice, data, OutcomeNames(choice))
    /\ carried' = NoCarried
    /\ replaced' = {}

CrashOutcome(choice) ==
    /\ choice \in OutcomeChoices
    /\ \E data \in OutcomeData(choice, OutcomeNames(choice)) : CrashOutcomeWith(choice, data)

Next ==
    /\ \/ \E p \in Paths : (CreateDir(p) /\ Vfs!CreateDir(p))
                         \/ (RemoveEmptyDir(p) /\ Vfs!RemoveDir(p))
                         \/ (RemoveTree(p) /\ Vfs!RemoveTree(p))
       \/ \E p \in Paths, value \in Values :
            (CreateFile(p, value) /\ Vfs!Write(p, Bytes(value))) \/
            (WriteFile(p, value) /\ Vfs!Write(p, Bytes(value)))
       \/ \E p \in Paths : (RemoveFile(p) /\ Vfs!RemoveFile(p))
                         \/ ((IF Parent(p) = 0 THEN SyncRootFile(p) ELSE SyncFile(p)) /\ Vfs!SyncFile(p))
                         \/ (SyncDir(p) /\ Vfs!SyncDir(p))
       \/ \E move \in AvailableMoves : Move(move) /\ Vfs!Move(move)
       \/ Crash /\ Vfs!Crash /\ ContractMatches' /\ CrashDataMatches

ExtendedOperations ==
    /\ \/ \E p \in Paths : (CreateDir(p) /\ Vfs!CreateDir(p))
                         \/ (RemoveEmptyDir(p) /\ Vfs!RemoveDir(p))
                         \/ (RemoveTree(p) /\ Vfs!RemoveTree(p))
       \/ \E p \in Paths, value \in Values :
            (CreateFile(p, value) /\ Vfs!Write(p, Bytes(value))) \/
            (WriteFile(p, value) /\ Vfs!Write(p, Bytes(value)))
       \/ \E p \in Paths, suffix, value \in Values :
            AppendFile(p, suffix, value) /\ Vfs!AppendFile(p, Bytes(suffix))
       \/ \E p \in Paths, len \in 0..MaxValueBytes, value \in Values :
            TruncateFile(p, len, value) /\ Vfs!Truncate(p, len)
       \/ \E from, to \in Paths, value \in Values : CopyFile(from, to, value) /\ Vfs!Copy(from, to)
       \/ \E p \in Paths, value \in Values : PublishNew(p, value) /\ Vfs!PublishNew(p, Bytes(value))
       \/ \E p \in Paths : (RemoveFile(p) /\ Vfs!RemoveFile(p))
                         \/ (SyncDir(p) /\ Vfs!SyncDir(p))
       \/ \E p \in Paths : ((IF Parent(p) = 0 THEN SyncRootFile(p) ELSE SyncFile(p)) /\ Vfs!SyncFile(p))
       \/ \E move \in AvailableMoves : Move(move) /\ Vfs!Move(move)

ExtendedNext == ExtendedOperations \/ (Crash /\ Vfs!Crash /\ ContractMatches' /\ CrashDataMatches)

OutcomeCrash(choice) ==
    /\ CrashOutcome(choice)
    /\ Vfs!Crash
    /\ ContractMatches'

OutcomeCrashWith(choice, data) ==
    /\ CrashOutcomeWith(choice, data)
    /\ Vfs!Crash
    /\ ContractMatches'

Spec == Init /\ [][Next]_vars
ExtendedSpec == Init /\ [][ExtendedNext]_vars

FileMoveReplacementUnchanged == \A move \in AvailableMoves :
    (Move(move) /\ live[move.from].kind = "file") => replaced' = replaced

\* Audience: internal. A file rename leaves directory replacement bookkeeping unchanged.
FileMovePreservesReplacement == [][FileMoveReplacementUnchanged]_vars

\* Audience: internal. Every concrete action has its public contract action and its projected
\* names and data agree with the mechanism's effective durable state.
VfsDurabilityRefined == [][ContractMatches /\ ContractMatches' /\ FileMoveReplacementUnchanged]_vars

\* Audience: internal.
LiveAndDurableTyped ==
    /\ live \in [Paths -> Node]
    /\ durable \in [Paths -> Node]

\* Audience: internal.
DataTyped ==
    /\ liveData \in [Inodes -> Values \cup {None}]
    /\ durableData \in [Inodes -> Values \cup {None}]

\* Audience: internal.
InodesTyped ==
    /\ \A p \in Paths : live[p].kind = "file" => live[p].inode \in Inodes
    /\ \A p \in Paths : durable[p].kind = "file" => durable[p].inode \in Inodes
    /\ \A a \in DOMAIN carried : \A q \in DOMAIN carried[a] :
        carried[a][q].kind = "file" => carried[a][q].inode \in Inodes

\* Audience: internal. A carried snapshot names only paths with a node, and carried names only
\* paths with a non-empty snapshot, so each state has one encoding.
CarriedSparse ==
    /\ DOMAIN carried \subseteq Paths
    /\ \A a \in DOMAIN carried :
        /\ ~SnapshotEmpty(carried[a])
        /\ DOMAIN carried[a] \subseteq Paths
        /\ \A q \in DOMAIN carried[a] : carried[a][q] # Absent

\* Audience: internal.
DurableDataOwned ==
    \A i \in Inodes :
        durableData[i] = None \/ i \in Nodes(live) \cup DurableInodes(durable, carried)

\* Audience: internal. A removed last live name drops its live bytes.
NoOrphanLiveData == \A i \in Inodes : liveData[i] # None => i \in Nodes(live)

TypeOK == LiveAndDurableTyped /\ DataTyped /\ InodesTyped /\ DurableDataOwned /\ CarriedSparse

\* Checker-only bound for the larger topology; the relation itself is finite without it.
WithinSix == TLCGet("level") <= 6

\* Audience: internal. Every surviving live file has bytes, and a durable file keeps durable bytes.
FileDataOwned ==
    /\ \A p \in Paths : live[p].kind = "file" => liveData[live[p].inode] \in Values
    /\ \A p \in Paths : durable[p].kind = "file" => durableData[durable[p].inode] \in Values

\* Audience: internal. Parent links in both trees are directories.
TreeShape ==
    /\ \A p \in Paths : Parent(p) # 0 /\ live[p] # Absent => live[Parent(p)] = Directory
    /\ \A p \in Paths : Parent(p) # 0 /\ durable[p] # Absent => durable[Parent(p)] = Directory

Witness_DoubleNameAfterCrash ==
    ~\E a, b \in Paths :
        /\ a # b
        /\ durable[a] = durable[b]
        /\ durable[a].kind = "file"

Witness_FileReplacedByDirectory ==
    ~\E p \in Paths : live[p] = Directory /\ durable[p].kind = "file"

Witness_CarriedMove == DOMAIN carried = {}

Witness_UnknownNameSurvivesCrash == ~\A p \in Paths : live[p] = durable[p]

=============================================================================
