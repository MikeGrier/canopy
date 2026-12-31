\* Copyright (c) Michael Grier.
-------------------------- MODULE VfsDurability --------------------------
(***************************************************************************)
(* The public durability contract of Vfs. Paths, not inode identities, own *)
(* names and data. A crash may select each live or durable name; file data *)
(* is selected as a whole, except for an append's synced prefix. The model *)
(* has no OS primitives, process state, step or inode counter.             *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets, Sequences

CONSTANTS
    \* @type: Set(Int);
    Paths,
    \* @type: Set(Seq(Str));
    Values,
    \* @type: Int -> Int;
    ParentTable,
    \* @type: Set({from: Int, to: Int, pairs: Set({old: Int, new: Int})});
    Moves,
    \* @type: Set(Int);
    Staging,
    \* @type: Bool;
    NoStaleData,
    \* @type: Str;
    Control

ASSUME PathsPositive == Paths \subseteq Nat \ {0}
ASSUME PathsFinite == IsFiniteSet(Paths)
ASSUME Values # {} /\ <<>> \in Values /\ <<"0">> \in Values
ASSUME ValuesAreStrings == Values \subseteq Seq(STRING)
ASSUME ParentTableDomain == DOMAIN ParentTable = Paths
ASSUME \A p \in Paths : ParentTable[p] = 0 \/ ParentTable[p] \in Paths
ASSUME Staging \subseteq Paths
\* A move describes a real rename: it places its root, places each path once, never places a
\* path onto one it moves, and moves only paths in the renamed subtree (below).
ASSUME MovesPlaceRoot == \A move \in Moves : \E pair \in move.pairs : pair.old = move.from /\ pair.new = move.to
ASSUME MovesPlaceOnce == \A move \in Moves : \A a, b \in move.pairs : a.new = b.new => a = b
ASSUME MovesKeepSourcesApart == \A move \in Moves : \A a, b \in move.pairs : a.old # b.new
ASSUME NoStaleData
ASSUME Control \in {"none", "file-sync-skips-data", "rename-mixes-destination",
                    "append-loses-prefix", "publish-skips-data", "dir-sync-keeps-staging"}

\* @type: (Str, Seq(Str), Bool, Int) => {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
Entry(kind, value, tail, limit) == [kind |-> kind, value |-> value, tail |-> tail, limit |-> limit]
Absent == Entry("absent", <<>>, FALSE, 0)
Directory == Entry("dir", <<>>, FALSE, 0)
NoData == Entry("none", <<>>, FALSE, 0)
Known(value) == Entry("data", value, FALSE, 0)
TornData(value, limit) == Entry("data", value, TRUE, limit)
\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
File(data) == Entry("file", data.value, data.tail, data.limit)
\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
Data(node) == IF node.kind = "file" THEN Entry("data", node.value, node.tail, node.limit) ELSE NoData

MaxLen == CHOOSE n \in {Len(v) : v \in Values} : \A m \in {Len(v) : v \in Values} : m <= n
ASSUME MaxLenBounds == MaxLen \in Nat /\ \A v \in Values : Len(v) <= MaxLen
\* @type: Seq(Str);
ScaleBytes == <<"A","B","C","B","A","B","A","B","A","B","A","B","A","B","A","B",
    "A","B","A","B","A","B","A","B","A","B","A","B","A","B","A","B","A">>
\* @type: Seq(Str);
ScaleValue == CHOOSE v \in Values : Len(v) = MaxLen
ScaleUnique == Cardinality({v \in Values : Len(v) = MaxLen}) = 1
\* @type: (Int) => Set(Seq(Str));
ScaleValuesAt(n) == {<<>>, <<"0">>, <<"A">>, <<"B">>, <<"A","B">>, <<"B","A">>,
    SubSeq(ScaleBytes, 1, n), SubSeq(ScaleBytes, 1, n - 1), SubSeq(ScaleBytes, 2, n)}
ScaleValues3 == ScaleValuesAt(3)
ScaleValues8 == ScaleValuesAt(8)
ScaleValues16 == ScaleValuesAt(16)
Unknown == TornData(<<>>, MaxLen)

VARIABLES
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    live,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    durable,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    synced,
    \* @type: Int -> Str;
    pending,
    \* @type: Int -> Bool;
    same,
    \* @type: Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
    staging

vars == <<live, durable, synced, pending, same, staging>>
Empty == [p \in Paths |-> Absent]
NoPending == [p \in Paths |-> "none"]
NoSame == [p \in Paths |-> FALSE]
NoStaging == [p \in Paths |-> NoData]

Init ==
    /\ live = Empty /\ durable = Empty
    /\ synced = NoStaging /\ staging = NoStaging
    /\ pending = NoPending /\ same = NoSame

\* @type: (Int) => Int;
Parent(p) == IF p \in DOMAIN ParentTable THEN ParentTable[p] ELSE 0
\* Children, ancestors and the paths below a root are computed per use, not tabulated over every
\* path: TLC caches a tabulated constant only in a module it does not reach through an INSTANCE
\* that substitutes variables, and MemFsDurability reaches this contract through one.
\* @type: (Int) => Set(Int);
Children(p) == {q \in Paths : Parent(q) = p}

\* Recursive functions, not recursive operators, keep this contract importable by TLAPS.
\* @type: (Seq(Int)) => Seq(Int);
ExtendChain(chain) == Append(chain, Parent(chain[Len(chain)]))
\* @type: (Int, Set(Int)) => Set(Int);
Walk(p, seen) ==
    \* Follow only actual parents; a trace can name thousands of paths but only a few ancestors.
    LET walk[q \in Paths] ==
        IF q \in seen \/ Parent(q) = 0 \/ Parent(q) \in seen THEN {}
        ELSE {Parent(q)} \cup walk[Parent(q)]
    IN IF p \in Paths THEN walk[p] ELSE {}
\* @type: (Int) => Set(Int);
Ancestors(p) == Walk(p, {})
ASSUME \A p \in Paths : p \notin Ancestors(p)
\* Whether a path lies in root's subtree, by walking that path's own ancestors. TLC tests membership
\* in a set comprehension by enumerating the set, so a per-path test is stated with Under, not as
\* membership in Below.
\* @type: (Int, Int) => Bool;
Under(q, root) == q = root \/ root \in Ancestors(q)
\* @type: (Int) => Set(Int);
Below(root) == {q \in Paths : Under(q, root)}

DefaultParent(p) ==
    CASE p = 1 -> 0
      [] p \in {2, 3} -> 1
      [] p \in {4, 5} -> IF p = 4 THEN 2 ELSE 3
      [] OTHER -> 0
DefaultParentTable == [p \in Paths |-> DefaultParent(p)]
ScaleParent(p) == IF p <= 5 THEN DefaultParent(p) ELSE 1
ScaleParentTable == [p \in Paths |-> ScaleParent(p)]
RootParentTable == [p \in Paths |-> 0]
ContractValues == {<<>>, <<"A">>, <<"B">>, <<"A","B">>, <<"0">>, <<"A","0">>}
SmallContractValues == {<<>>, <<"A">>, <<"0">>}
MinimalContractValues == {<<>>, <<"0">>}
RenameControlValues == {<<>>, <<"A">>, <<"B">>, <<"B","A">>, <<"0">>}
DefaultMoves == {
    [from |-> 2, to |-> 3, pairs |-> {[old |-> 2, new |-> 3]}],
    [from |-> 3, to |-> 2, pairs |-> {[old |-> 3, new |-> 2]}],
    [from |-> 4, to |-> 5, pairs |-> {[old |-> 4, new |-> 5]}]
}

AvailableMoves == {move \in Moves :
    /\ move.from \in Paths /\ move.to \in Paths
    /\ \A pair \in move.pairs : pair.old \in Paths /\ pair.new \in Paths}

ASSUME MovesTakeSubtree ==
    \A move \in AvailableMoves : \A pair \in move.pairs : Under(pair.old, move.from)

ParentLive(parent) == IF parent = 0 THEN TRUE ELSE live[parent].kind = "dir"
\* @type: (Int, Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Bool;
Named(p, tree) == \A a \in Ancestors(p) : tree[a].kind = "dir"
TreeShape(tree) ==
    \A p \in Paths : tree[p].kind # "absent" => Named(p, tree)

\* @type: (Seq(Str), Seq(Str)) => Bool;
Prefix(prefix, value) ==
    IF prefix = value THEN TRUE
    ELSE IF Len(prefix) = 0 THEN TRUE
    ELSE Len(prefix) <= Len(value) /\ SubSeq(value, 1, Len(prefix)) = prefix

\* @type: (Int) => Seq(Str);
Zeros(n) ==
    \* @type: Int -> Seq(Str);
    LET zeros[k \in 0..n] == IF k = 0 THEN <<>> ELSE zeros[k - 1] \o <<"0">>
    IN zeros[n]

\* @type: (Seq(Str)) => Set(Seq(Str));
Prefixes(value) == {IF n = 0 THEN <<>> ELSE SubSeq(value, 1, n) : n \in 0..Len(value)}
CanName(p) == p \notin Staging

NewName(p, node) ==
    /\ live[p] = Absent
    /\ ParentLive(Parent(p))
    /\ live' = [live EXCEPT ![p] = node]
    /\ synced' = [synced EXCEPT ![p] = NoData]
    /\ same' = [same EXCEPT ![p] = FALSE]
    /\ pending' = [pending EXCEPT ![p] =
        IF ~same[p] /\ pending[p] \in {"rename", "publish"} THEN pending[p] ELSE "none"]
    /\ UNCHANGED <<durable, staging>>

CreateDir(p) == CanName(p) /\ NewName(p, Directory)

CreateDirAll(p) ==
    /\ CanName(p)
    /\ \A a \in Ancestors(p) : live[a].kind # "file"
    /\ \E a \in Ancestors(p) \cup {p} : live[a] = Absent
    /\ live' = [q \in Paths |-> IF q \in Ancestors(p) \cup {p} /\ live[q] = Absent
                                THEN Directory ELSE live[q]]
    /\ synced' = [q \in Paths |-> IF q \in Ancestors(p) \cup {p} /\ live[q] = Absent
                                  THEN NoData ELSE synced[q]]
    /\ same' = [q \in Paths |-> IF q \in Ancestors(p) \cup {p} /\ live[q] = Absent
                                THEN FALSE ELSE same[q]]
    /\ pending' = [q \in Paths |-> IF q \in Ancestors(p) \cup {p} /\ live[q] = Absent
                                   THEN "none" ELSE pending[q]]
    /\ UNCHANGED <<durable, staging>>

Write(p, value) ==
    /\ CanName(p) /\ ParentLive(Parent(p))
    /\ live[p].kind \in {"absent", "file"} /\ value \in Values
    /\ live' = [live EXCEPT ![p] = File(Known(value))]
    /\ synced' = IF live[p] = Absent THEN [synced EXCEPT ![p] = NoData] ELSE synced
    /\ same' = IF live[p] = Absent THEN [same EXCEPT ![p] = FALSE] ELSE same
    /\ pending' = [pending EXCEPT ![p] = "write"]
    /\ UNCHANGED <<durable, staging>>

AppendFile(p, suffix) ==
    /\ CanName(p) /\ ParentLive(Parent(p))
    /\ live[p].kind \in {"absent", "file"} /\ suffix \in Values
    /\ LET old == IF live[p] = Absent THEN <<>> ELSE live[p].value
           result == IF live[p].tail THEN TornData(old, MaxLen) ELSE Known(old \o suffix)
       IN /\ result.tail \/ result.value \in Values
          /\ live' = [live EXCEPT ![p] = File(result)]
    /\ synced' = IF live[p] = Absent THEN [synced EXCEPT ![p] = NoData] ELSE synced
    /\ same' = IF live[p] = Absent THEN [same EXCEPT ![p] = FALSE] ELSE same
    /\ pending' = [pending EXCEPT ![p] =
        IF live[p] = Absent \/ pending[p] \in {"none", "append", "publish", "rename"}
        THEN "append" ELSE pending[p]]
    /\ UNCHANGED <<durable, staging>>

Truncate(p, len) ==
    /\ CanName(p) /\ live[p].kind = "file" /\ len \in 0..MaxLen
    /\ LET old == live[p].value
           \* A cut inside the known prefix removes an indeterminate tail.
           result == IF len = 0 THEN Known(<<>>)
                     ELSE IF len <= Len(old) THEN Known(SubSeq(old, 1, len))
                     ELSE IF live[p].tail THEN TornData(old, MaxLen)
                     ELSE Known(old \o Zeros(len - Len(old)))
       IN /\ result.tail \/ result.value \in Values
          /\ live' = [live EXCEPT ![p] = File(result)]
    /\ pending' = [pending EXCEPT ![p] = "write"]
    /\ UNCHANGED <<durable, synced, same, staging>>

Copy(from, to) ==
    /\ CanName(from) /\ CanName(to) /\ from # to
    /\ live[from].kind = "file" /\ live[to].kind \in {"absent", "file"}
    /\ ParentLive(Parent(to))
    /\ live' = [live EXCEPT ![to] = live[from]]
    /\ synced' = IF live[to] = Absent THEN [synced EXCEPT ![to] = NoData] ELSE synced
    /\ same' = IF live[to] = Absent THEN [same EXCEPT ![to] = FALSE] ELSE same
    /\ pending' = [pending EXCEPT ![to] = "write"]
    /\ UNCHANGED <<durable, staging>>

RemoveFile(p) ==
    /\ live[p].kind = "file"
    /\ live' = [live EXCEPT ![p] = Absent]
    /\ pending' = [pending EXCEPT ![p] = "remove"]
    /\ UNCHANGED <<durable, synced, same, staging>>

UnreachableBelow(p, q) ==
    q # p /\ Under(q, p) /\ \E a \in Ancestors(q) : Under(a, p) /\ durable[a] = Absent

RemoveDir(p) ==
    /\ CanName(p) /\ live[p] = Directory
    /\ \A q \in Children(p) : live[q] = Absent
    /\ live' = [live EXCEPT ![p] = Absent]
    /\ pending' = [pending EXCEPT ![p] = "remove"]
    /\ durable' = [q \in Paths |-> IF UnreachableBelow(p, q) THEN Absent ELSE durable[q]]
    /\ UNCHANGED <<synced, same, staging>>

RemoveTree(p) ==
    /\ CanName(p) /\ live[p] = Directory
    /\ live' = [q \in Paths |-> IF Under(q, p) THEN Absent ELSE live[q]]
    /\ pending' = [q \in Paths |-> IF Under(q, p) THEN "remove" ELSE pending[q]]
    /\ durable' = [q \in Paths |-> IF UnreachableBelow(p, q) THEN Absent ELSE durable[q]]
    /\ UNCHANGED <<synced, same, staging>>

SyncFile(p) ==
    /\ live[p].kind = "file"
    /\ LET data == Data(live[p])
       IN /\ synced' = IF Control = "file-sync-skips-data" THEN synced
                       ELSE [synced EXCEPT ![p] = data]
          /\ durable' = IF Parent(p) = 0
                        THEN [q \in Paths |-> IF q = p THEN live[p]
                                              ELSE IF Under(q, p) THEN Absent ELSE durable[q]]
                        ELSE IF same[p] /\ durable[p].kind = "file" /\ Control # "file-sync-skips-data"
                             THEN [durable EXCEPT ![p] = File(data)]
                             ELSE durable
    /\ same' = IF Parent(p) = 0 THEN [same EXCEPT ![p] = TRUE] ELSE same
    /\ pending' = [pending EXCEPT ![p] =
        IF ~same[p] /\ pending[p] = "rename-write" THEN "rename"
        ELSE IF ~same[p] /\ pending[p] \in {"rename", "publish"} THEN pending[p] ELSE "none"]
    \* A root-level sync commits the name, so an earlier staging file there cannot return.
    /\ staging' = IF Parent(p) = 0 THEN [staging EXCEPT ![p] = NoData] ELSE staging
    /\ UNCHANGED live

MovedSnapshot(p) == pending[p] = "rename" /\ \E q \in Below(p) :
    q # p /\ same[q] /\ durable[q] # Absent

\* A synced directory's entry whose durable descendants the sync discards.
SyncHides(p, child) ==
    /\ Parent(child) = p
    /\ \/ live[child] = Absent
       \/ (live[child] = Directory /\ ~same[child] /\ ~MovedSnapshot(child)
           /\ durable[child] = Directory)

SyncDir(p) ==
    /\ live[p] = Directory
    /\ durable' = [q \in Paths |->
        IF q = p /\ Parent(p) = 0 THEN Directory
        ELSE IF Parent(q) = p THEN
            IF live[q] = Absent THEN Absent
            ELSE IF live[q].kind = "file"
                 THEN File(IF synced[q].kind = "data" THEN synced[q] ELSE Unknown)
            ELSE Directory
        \* Testing the path's own ancestors keeps the cost per path independent of the tree.
        ELSE IF \E child \in Ancestors(q) : SyncHides(p, child) THEN Absent
        ELSE durable[q]]
    /\ same' = [q \in Paths |-> IF q = p /\ Parent(p) = 0 THEN TRUE
                                  ELSE IF Parent(q) = p THEN live[q] # Absent ELSE same[q]]
    /\ synced' = [q \in Paths |-> IF Parent(q) = p /\ live[q] = Absent
                                  THEN NoData ELSE synced[q]]
    /\ pending' = [q \in Paths |-> IF Parent(q) = p /\ live[q] = Absent
                                   THEN "none" ELSE pending[q]]
    \* Syncing a directory commits its entries, so an earlier staging file under one cannot return.
    /\ staging' = IF Control = "dir-sync-keeps-staging" THEN staging
                  ELSE [q \in Paths |-> IF Parent(q) = p \/ (q = p /\ Parent(p) = 0)
                                       THEN NoData ELSE staging[q]]
    /\ UNCHANGED live

\* @type: ({from: Int, to: Int, pairs: Set({old: Int, new: Int})}, Int) => Bool;
Moved(move, p) == \E pair \in move.pairs : pair.old = p
\* @type: ({from: Int, to: Int, pairs: Set({old: Int, new: Int})}, Int) => Bool;
Placed(move, p) == \E pair \in move.pairs : pair.new = p
\* @type: ({from: Int, to: Int, pairs: Set({old: Int, new: Int})}, Int) => {old: Int, new: Int};
SourceOf(move, p) == CHOOSE pair \in move.pairs : pair.new = p
\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}, {kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => {kind: Str, value: Seq(Str), tail: Bool, limit: Int};
Mixed(old, new) ==
    IF old.tail \/ new.tail \/ old.value \o new.value \notin Values THEN Unknown
    ELSE Known(old.value \o new.value)

Move(move) ==
    /\ move \in AvailableMoves /\ move.from # move.to
    /\ live[move.from].kind \in {"file", "dir"} /\ ParentLive(Parent(move.to))
    /\ \A pair \in move.pairs : live[pair.old] # Absent <=> Under(pair.old, move.from)
    /\ \A pair \in move.pairs : Parent(pair.new) # Parent(move.to)
       => \E ancestor \in move.pairs : ancestor.new = Parent(pair.new)
    /\ live[move.to] = Absent \/ live[move.to].kind = live[move.from].kind
    /\ live[move.to] = Directory => \A q \in Children(move.to) : live[q] = Absent
    /\ live' = [p \in Paths |->
         IF Moved(move, p) THEN Absent
         ELSE IF Placed(move, p) THEN
             LET old == SourceOf(move, p).old
             IN IF p = move.to /\ Control = "rename-mixes-destination"
                    /\ live[old].kind = "file" /\ live[p].kind = "file"
                THEN File(Mixed(Data(live[p]), Data(live[old])))
                ELSE live[old]
         ELSE live[p]]
    /\ durable' = [p \in Paths |-> IF Moved(move, p) /\ live[p].kind = "file" /\ durable[p].kind = "file"
                                   THEN File(Unknown)
                                   ELSE IF Placed(move, p) /\ p # move.to /\ durable[SourceOf(move, p).old] # Absent
                                   THEN durable[SourceOf(move, p).old] ELSE durable[p]]
    /\ synced' = [p \in Paths |-> IF Moved(move, p) /\ live[p].kind = "file" /\ durable[p].kind = "file"
                                  THEN NoData
                                  ELSE IF Placed(move, p) THEN synced[SourceOf(move, p).old] ELSE synced[p]]
    \* A carried durable entry is the live node only if it was at the source.
    /\ same' = [p \in Paths |-> IF Placed(move, p)
                                THEN p # move.to /\ durable[SourceOf(move, p).old] # Absent
                                     /\ same[SourceOf(move, p).old]
                                ELSE same[p]]
    /\ pending' = [p \in Paths |->
         IF Moved(move, p) THEN "remove"
         ELSE IF Placed(move, p) THEN
             IF pending[SourceOf(move, p).old] \in {"write", "rename-write"}
             THEN "rename-write" ELSE "rename"
         ELSE pending[p]]
    \* A descendant takes its source's durable entry, which replaces a staging file recorded there.
    /\ staging' = [p \in Paths |-> IF Placed(move, p) /\ p # move.to /\ durable[SourceOf(move, p).old] # Absent
                                   THEN NoData ELSE staging[p]]

Rename(from, to) ==
    IF from = to THEN live[from] # Absent /\ UNCHANGED vars
    ELSE \E move \in AvailableMoves : move.from = from /\ move.to = to /\ Move(move)

StagingCandidates(p) == {q \in Staging : q # p /\ Parent(q) = Parent(p)
    /\ live[q] = Absent /\ durable[q] = Absent}

PublishNew(p, value) ==
    /\ CanName(p) /\ live[p] = Absent /\ ParentLive(Parent(p)) /\ value \in Values
    /\ live' = [live EXCEPT ![p] = File(Known(value))]
    /\ synced' = [synced EXCEPT ![p] = IF Control = "publish-skips-data" THEN NoData ELSE Known(value)]
    /\ same' = [same EXCEPT ![p] = FALSE]
    /\ pending' = [pending EXCEPT ![p] = "publish"]
    /\ staging' = [q \in Paths |-> IF q \in StagingCandidates(p) THEN Known(value) ELSE staging[q]]
    /\ UNCHANGED durable

CrashPrefix(p) == IF synced[p].kind = "data" THEN synced[p].value ELSE <<>>
CrashSuffix(p) == IF live[p].kind = "file" /\ Prefix(CrashPrefix(p), live[p].value)
    THEN Len(live[p].value) - Len(CrashPrefix(p)) ELSE 0
CrashTailLimit(p) == IF live[p].kind = "file" /\ live[p].tail THEN live[p].limit ELSE CrashSuffix(p)
CrashTails(p) ==
    IF synced[p].kind = "data" /\ live[p].kind = "file" /\ pending[p] = "append"
    THEN {File(Known(CrashPrefix(p) \o extra)) : extra \in
            {IF n = 0 THEN <<>> ELSE SubSeq(live[p].value, Len(CrashPrefix(p)) + 1, Len(CrashPrefix(p)) + n)
             : n \in 0..CrashSuffix(p)}}
         \cup (IF CrashTailLimit(p) > 0 THEN {File(TornData(CrashPrefix(p), CrashTailLimit(p)))} ELSE {})
    ELSE {}

CrashPendingNodes(p) ==
    IF live[p].kind # "file" \/ pending[p] = "none" THEN {}
    ELSE IF pending[p] = "append" /\ synced[p].kind = "data" THEN
        IF Control = "append-loses-prefix" THEN {File(Unknown)} \cup CrashTails(p)
        ELSE {File(synced[p])} \cup CrashTails(p)
    ELSE IF pending[p] = "publish" /\ synced[p].kind = "data" THEN {File(synced[p])}
    ELSE IF pending[p] \in {"rename", "rename-write"} /\ synced[p].kind = "data" THEN {File(synced[p])}
    ELSE {File(Unknown), File(Known(<<>>))}

\* Audience: internal.
NodeShapeAt(p) ==
    /\ live[p].kind = "file" => live[p] = File(Data(live[p]))
    /\ durable[p].kind = "file" => durable[p] = File(Data(durable[p]))
    /\ synced[p].kind = "data" => Data(File(synced[p])) = synced[p]
    /\ staging[p].kind = "data" => durable[p] = Absent /\
        Data(File(staging[p])) = staging[p]

\* Audience: internal.
NodeShape == \A p \in Paths : NodeShapeAt(p)

CrashNodes(p) ==
    LET current == live[p]
        old == durable[p]
    IN {old, current}
       \cup CrashPendingNodes(p)
       \cup (IF current.kind = "file" /\ old.kind = "file" /\ same[p] /\ pending[p] # "none"
             THEN {old} ELSE {})
       \cup (IF p \in Staging /\ staging[p].kind = "data" THEN {File(staging[p])} ELSE {})

\* One step of the crash-state recursion: the states for S extend those for S minus one path.
\* @type: (Set(Int) -> Set(Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int}), Set(Int), Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Set(Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int});
CrashStatesStep(states, S, partial) ==
    IF S = {} THEN {partial}
    ELSE LET p == CHOOSE p \in S : TRUE
             \* @type: Set(Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int});
             rest == states[S \ {p}]
         IN UNION {{[state EXCEPT ![p] = node] : state \in rest} : node \in CrashNodes(p)}

\* @type: (Set(Int), Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Set(Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int});
CrashStates(left, partial) ==
    \* @type: Set(Int) -> Set(Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int});
    LET states[S \in SUBSET left] == CrashStatesStep(states, S, partial)
    IN states[left]

Crash ==
    /\ \E after \in CrashStates(Paths, Empty) :
        /\ TreeShape(after)
        /\ live' = after /\ durable' = after
        /\ synced' = [p \in Paths |-> Data(after[p])]
        /\ same' = [p \in Paths |-> after[p] # Absent]
    /\ pending' = NoPending /\ staging' = NoStaging

Next ==
    \/ \E p \in Paths : CreateDir(p) \/ CreateDirAll(p) \/ RemoveDir(p) \/ RemoveTree(p)
    \/ \E p \in Paths, value \in Values : Write(p, value) \/ PublishNew(p, value)
    \/ \E p \in Paths, suffix \in Values : AppendFile(p, suffix)
    \/ \E p \in Paths, len \in 0..MaxLen : Truncate(p, len)
    \/ \E from, to \in Paths : Copy(from, to)
    \/ \E p \in Paths : RemoveFile(p) \/ SyncDir(p) \/ SyncFile(p)
    \/ \E move \in AvailableMoves : Move(move)
    \/ Crash

Spec == Init /\ [][Next]_vars

\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Bool;
TypedFields(e) ==
    e.value \in Seq(STRING) /\ Len(e.value) <= MaxLen /\ e.tail \in BOOLEAN /\ e.limit \in 0..MaxLen
\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Bool;
NodeTyped(n) ==
    n = Absent \/ n = Directory \/ (n = Entry("file", n.value, n.tail, n.limit) /\ TypedFields(n))
\* @type: ({kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Bool;
DataTyped(d) == d = NoData \/ (d = Entry("data", d.value, d.tail, d.limit) /\ TypedFields(d))

\* Audience: internal. Every path's state has the shape the proofs read, for any configured Values,
\* with every length and tail limit within MaxLen.
ProofTypes ==
    /\ DOMAIN live = Paths /\ DOMAIN durable = Paths /\ DOMAIN synced = Paths
    /\ DOMAIN pending = Paths /\ DOMAIN same = Paths /\ DOMAIN staging = Paths
    /\ \A p \in Paths :
        /\ NodeTyped(live[p]) /\ NodeTyped(durable[p])
        /\ DataTyped(synced[p]) /\ DataTyped(staging[p])
        /\ pending[p] \in {"none", "write", "append", "rename", "rename-write", "remove", "publish"}
        /\ same[p] \in BOOLEAN

\* A live file with no recorded sync, and no write pending, has no indeterminate tail.
UnsyncedLiveKnown(p) ==
    (pending[p] \notin {"write", "rename-write"} /\ live[p].kind = "file" /\ synced[p].kind # "data")
        => ~live[p].tail
\* A durable entry that is the live file, with no recorded sync, holds unknown bytes.
UnsyncedDurableTorn(p) == (same[p] /\ durable[p].kind = "file" /\ synced[p].kind # "data") => durable[p].tail
\* A durable entry that is the live file holds exactly the recorded sync.
SyncedDurableData(p) ==
    (same[p] /\ durable[p].kind = "file" /\ synced[p].kind = "data") => durable[p] = File(synced[p])

\* Audience: internal. Durable and live data agree with the recorded sync.
RecordedSyncFacts == \A p \in Paths : UnsyncedLiveKnown(p) /\ UnsyncedDurableTorn(p) /\ SyncedDurableData(p)

\* Audience: internal.
TypeOK ==
    /\ live \in [Paths -> {Absent, Directory} \cup
        {File(Known(v)) : v \in Values} \cup {File(TornData(prefix, n)) :
            prefix \in UNION {Prefixes(v) : v \in Values}, n \in 0..MaxLen}]
    /\ durable \in [Paths -> {Absent, Directory} \cup
        {File(Known(v)) : v \in Values} \cup {File(TornData(prefix, n)) :
            prefix \in UNION {Prefixes(v) : v \in Values}, n \in 0..MaxLen}]
    /\ synced \in [Paths -> {NoData} \cup {Known(v) : v \in Values} \cup
        {TornData(prefix, n) : prefix \in UNION {Prefixes(v) : v \in Values}, n \in 0..MaxLen}]
    /\ pending \in [Paths -> {"none", "write", "append", "rename", "rename-write", "remove", "publish"}]
    /\ same \in [Paths -> BOOLEAN]
    /\ DOMAIN staging = Paths
    /\ NodeShape
    /\ TreeShape(live)

\* Action consequents are separate so induction can check them without treating [] as state.
\* Named temporal bodies stay explicit so TLC reports the client property on violations.
SyncedFileStep ==
    \A p \in Paths : SyncFile(p) => synced'[p] = Data(live[p])
SyncedFileCrash ==
    \A p \in Paths :
        (Named(p, durable) /\ durable[p].kind = "file" /\ same[p]
         /\ pending[p] = "none" /\ synced[p].kind = "data")
        => live'[p] = durable[p]

\* Audience: client. A file and all its names synced before a crash survive with their synced bytes.
\* Shows through: a crash preserves a file that was fsynced under fsynced parent names.
SyncedFileSurvives == [][SyncedFileStep /\ (Crash => SyncedFileCrash)]_vars

RenameMoveStep ==
    \A move \in AvailableMoves : Move(move) => live'[move.to] = live[move.from]
RenameCrash ==
    \A p \in Paths : pending[p] \in {"rename", "rename-write"}
        => live'[p] = durable[p] \/ live'[p] = live[p]
           \/ (p \in Staging /\ staging[p].kind = "data" /\ live'[p] = File(staging[p]))
           \/ (live[p].kind = "file" /\ live'[p].kind = "file" /\
               (IF synced[p].kind = "data" THEN live'[p] = File(synced[p])
                ELSE live'[p] = File(Known(<<>>)) \/ live'[p] = File(Unknown)))

\* Audience: client. A rename leaves the old or new destination, never a mixture.
\* Shows through: a crash after rename may recover either whole destination, never blended bytes.
RenameAtomic == [][RenameMoveStep /\ (Crash => RenameCrash)]_vars

SyncedRenameCrash ==
    \A p \in Paths :
        (pending[p] = "rename" /\ same[p] /\ Named(p, durable) /\ durable[p] = live[p])
        => live'[p] = live[p]

\* Audience: client. A rename made durable by syncing the destination's directory survives a crash.
\* Shows through: after a rename and a sync of its directory, a crash keeps the renamed node.
SyncedRenameSurvives == [][Crash => SyncedRenameCrash]_vars

AppendCrash ==
    \A p \in Paths :
        (pending[p] = "append" /\ same[p] /\ durable[p].kind = "file"
         /\ Named(p, durable) /\ synced[p].kind = "data")
        => live'[p].kind = "file" /\ Prefix(synced[p].value, live'[p].value)
           /\ (live'[p].tail => live'[p].limit <=
               IF live[p].tail THEN live[p].limit
               ELSE Len(live[p].value) - Len(synced[p].value))

\* Audience: client. An unsynced append cannot destroy synced bytes.
\* Shows through: if the name survives, a crash leaves the synced prefix before any appended tail.
AppendKeepsSyncedPrefix == [][Crash => AppendCrash]_vars

TruncateStep ==
    \A p \in Paths, len \in 0..MaxLen :
        (Truncate(p, len) /\ live[p].tail /\ len <= Len(live[p].value)) =>
            live'[p] = File(Known(IF len = 0 THEN <<>> ELSE SubSeq(live[p].value, 1, len)))

\* Audience: client. Truncating to a known prefix removes an indeterminate append tail.
\* Shows through: a cut at or before the known bytes leaves exactly those bytes, not an unknown tail.
TruncateKnownPrefix ==
    [][\A p \in Paths, len \in 0..MaxLen :
        (Truncate(p, len) /\ live[p].tail /\ len <= Len(live[p].value)) =>
            live'[p] = File(Known(IF len = 0 THEN <<>> ELSE SubSeq(live[p].value, 1, len)))
    ]_vars

PublicationCrash ==
    \A p \in Paths :
        pending[p] = "publish" /\ live'[p].kind = "file" /\ live'[p] # durable[p]
        => Data(live'[p]) = Data(live[p])

\* Audience: client. A publication's bytes are durable when it returns, even if its name is lost.
\* Shows through: a crash that retains a publication's name retains its complete bytes.
PublicationBytesDurable == [][Crash => PublicationCrash]_vars

=============================================================================
