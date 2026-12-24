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

ASSUME Paths \subseteq Nat \ {0}
ASSUME Values # {} /\ <<>> \in Values /\ <<"0">> \in Values
ASSUME DOMAIN ParentTable = Paths
ASSUME \A p \in Paths : ParentTable[p] = 0 \/ ParentTable[p] \in Paths
ASSUME Staging \subseteq Paths
ASSUME NoStaleData
ASSUME Control \in {"none", "file-sync-skips-data", "rename-mixes-destination",
                    "append-loses-prefix", "publish-skips-data"}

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
\* @type: (Int) => Set(Int);
Children(p) == {q \in Paths : Parent(q) = p}

RECURSIVE Walk(_, _)
\* @type: (Int, Set(Int)) => Set(Int);
Walk(p, seen) ==
    IF p = 0 \/ p \in seen THEN {}
    ELSE LET parent == Parent(p)
         IN IF parent = 0 THEN {} ELSE {parent} \cup Walk(parent, seen \cup {p})
\* @type: (Int) => Set(Int);
Ancestors(p) == Walk(p, {})
ASSUME \A p \in Paths : p \notin Ancestors(p)
Below(root) == {q \in Paths : q = root \/ root \in Ancestors(q)}

DefaultParent(p) ==
    CASE p = 1 -> 0
      [] p \in {2, 3} -> 1
      [] p \in {4, 5} -> IF p = 4 THEN 2 ELSE 3
      [] OTHER -> 0
DefaultParentTable == [p \in Paths |-> DefaultParent(p)]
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

ParentLive(parent) == IF parent = 0 THEN TRUE ELSE live[parent].kind = "dir"
\* @type: (Int, Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Bool;
Named(p, tree) == \A a \in Ancestors(p) : tree[a].kind = "dir"
TreeShape(tree) ==
    \A p \in Paths : tree[p].kind # "absent" => Named(p, tree)

\* @type: (Seq(Str), Seq(Str)) => Bool;
Prefix(prefix, value) ==
    IF Len(prefix) = 0 THEN TRUE
    ELSE Len(prefix) <= Len(value) /\ SubSeq(value, 1, Len(prefix)) = prefix

RECURSIVE Zeros(_)
\* @type: (Int) => Seq(Str);
Zeros(n) == IF n = 0 THEN <<>> ELSE <<"0">> \o Zeros(n - 1)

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
    q # p /\ q \in Below(p) /\ \E a \in Ancestors(q) : a \in Below(p) /\ durable[a] = Absent

RemoveDir(p) ==
    /\ CanName(p) /\ live[p] = Directory
    /\ \A q \in Children(p) : live[q] = Absent
    /\ live' = [live EXCEPT ![p] = Absent]
    /\ pending' = [pending EXCEPT ![p] = "remove"]
    /\ durable' = [q \in Paths |-> IF UnreachableBelow(p, q) THEN Absent ELSE durable[q]]
    /\ UNCHANGED <<synced, same, staging>>

RemoveTree(p) ==
    /\ CanName(p) /\ live[p] = Directory
    /\ live' = [q \in Paths |-> IF q \in Below(p) THEN Absent ELSE live[q]]
    /\ pending' = [q \in Paths |-> IF q \in Below(p) THEN "remove" ELSE pending[q]]
    /\ durable' = [q \in Paths |-> IF UnreachableBelow(p, q) THEN Absent ELSE durable[q]]
    /\ UNCHANGED <<synced, same, staging>>

SyncFile(p) ==
    /\ live[p].kind = "file"
    /\ LET data == Data(live[p])
       IN /\ synced' = IF Control = "file-sync-skips-data" THEN synced
                       ELSE [synced EXCEPT ![p] = data]
          /\ durable' = IF Parent(p) = 0
                        THEN [q \in Paths |-> IF q = p THEN live[p]
                                              ELSE IF q \in Below(p) THEN Absent ELSE durable[q]]
                        ELSE IF same[p] /\ durable[p].kind = "file" /\ Control # "file-sync-skips-data"
                             THEN [durable EXCEPT ![p] = File(data)]
                             ELSE durable
    /\ same' = IF Parent(p) = 0 THEN [same EXCEPT ![p] = TRUE] ELSE same
    /\ pending' = [pending EXCEPT ![p] =
        IF ~same[p] /\ pending[p] = "rename-write" THEN "rename"
        ELSE IF ~same[p] /\ pending[p] \in {"rename", "publish"} THEN pending[p] ELSE "none"]
    /\ UNCHANGED <<live, staging>>

MovedSnapshot(p) == pending[p] = "rename" /\ \E q \in Below(p) :
    q # p /\ same[q] /\ durable[q] # Absent

SyncDir(p) ==
    /\ live[p] = Directory
    /\ durable' = [q \in Paths |->
        IF q = p /\ Parent(p) = 0 THEN Directory
        ELSE IF Parent(q) = p THEN
            IF live[q] = Absent THEN Absent
            ELSE IF live[q].kind = "file"
                 THEN File(IF synced[q].kind = "data" THEN synced[q] ELSE Unknown)
            ELSE Directory
        ELSE IF (\E child \in Children(p) :
                    /\ q \in Below(child) /\ q # child
                    /\ (live[child] = Absent
                        \/ (live[child] = Directory /\ ~same[child] /\ ~MovedSnapshot(child)
                            /\ durable[child] = Directory)))
             THEN Absent
        ELSE durable[q]]
    /\ same' = [q \in Paths |-> IF q = p /\ Parent(p) = 0 THEN TRUE
                                  ELSE IF Parent(q) = p THEN live[q] # Absent ELSE same[q]]
    /\ synced' = [q \in Paths |-> IF Parent(q) = p /\ live[q] = Absent
                                  THEN NoData ELSE synced[q]]
    /\ pending' = [q \in Paths |-> IF Parent(q) = p /\ live[q] = Absent
                                   THEN "none" ELSE pending[q]]
    /\ UNCHANGED <<live, staging>>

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
    /\ \A pair \in move.pairs : live[pair.old] # Absent <=> pair.old \in Below(move.from)
    /\ \A pair \in move.pairs : Parent(pair.new) = Parent(move.to)
       \/ \E ancestor \in move.pairs : ancestor.new = Parent(pair.new)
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
    /\ same' = [p \in Paths |-> IF Placed(move, p)
                                THEN p # move.to /\ durable[SourceOf(move, p).old] # Absent
                                ELSE same[p]]
    /\ pending' = [p \in Paths |->
         IF Moved(move, p) THEN "remove"
         ELSE IF Placed(move, p) THEN
             IF pending[SourceOf(move, p).old] \in {"write", "rename-write"}
             THEN "rename-write" ELSE "rename"
         ELSE pending[p]]
    /\ UNCHANGED staging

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

CrashNodes(p) ==
    LET current == live[p]
        old == durable[p]
        data == synced[p]
        prefix == IF data.kind = "data" THEN data.value ELSE <<>>
        suffix == IF current.kind = "file" /\ Prefix(prefix, current.value)
                  THEN Len(current.value) - Len(prefix) ELSE 0
        tailLimit == IF current.kind = "file" /\ current.tail THEN current.limit ELSE suffix
        tails == IF data.kind = "data" /\ current.kind = "file" /\ pending[p] = "append"
                 THEN {File(Known(prefix \o extra)) : extra \in
                        {IF n = 0 THEN <<>> ELSE SubSeq(current.value, Len(prefix) + 1, Len(prefix) + n)
                         : n \in 0..suffix}}
                      \cup (IF tailLimit > 0 THEN {File(TornData(prefix, tailLimit))} ELSE {})
                 ELSE {}
    IN {old, current}
       \cup (IF current.kind = "file" /\ pending[p] # "none"
             THEN IF pending[p] = "append" /\ data.kind = "data"
                  THEN IF Control = "append-loses-prefix" THEN {File(Unknown)} \cup tails
                       ELSE {File(data)} \cup tails
                  ELSE IF pending[p] = "publish" /\ data.kind = "data" THEN {File(data)}
                  ELSE IF pending[p] \in {"rename", "rename-write"} /\ data.kind = "data" THEN {File(data)}
                  ELSE {File(Unknown), File(Known(<<>>))}
             ELSE {})
       \cup (IF current.kind = "file" /\ old.kind = "file" /\ same[p] /\ pending[p] # "none"
             THEN {old} ELSE {})
       \cup (IF p \in Staging /\ staging[p].kind = "data" THEN {File(staging[p])} ELSE {})

RECURSIVE CrashStates(_, _)
\* @type: (Set(Int), Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int}) => Set(Int -> {kind: Str, value: Seq(Str), tail: Bool, limit: Int});
CrashStates(left, partial) ==
    IF left = {} THEN {partial}
    ELSE LET p == CHOOSE p \in left : TRUE
         IN UNION {CrashStates(left \ {p}, [partial EXCEPT ![p] = node]) : node \in CrashNodes(p)}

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
    /\ TreeShape(live)

\* Audience: client. A file and all its names synced before a crash survive with their synced bytes.
\* Shows through: a crash preserves a file that was fsynced under fsynced parent names.
SyncedFileSurvives ==
    [][ /\ \A p \in Paths : SyncFile(p) =>
            synced'[p] = Data(live[p])
        /\ Crash => \A p \in Paths :
            (Named(p, durable) /\ durable[p].kind = "file" /\ same[p]
             /\ pending[p] = "none" /\ synced[p].kind = "data")
            => live'[p] = durable[p]
    ]_vars

\* Audience: client. A rename leaves the old or new destination, never a mixture.
\* Shows through: a crash after rename may recover either whole destination, never blended bytes.
RenameAtomic ==
    [][ /\ \A move \in AvailableMoves : Move(move) =>
            live'[move.to] = live[move.from]
        /\ Crash => \A p \in Paths :
            pending[p] \in {"rename", "rename-write"}
            => live'[p] = durable[p] \/ live'[p] = live[p]
               \/ (live[p].kind = "file" /\ live'[p].kind = "file" /\
                   (IF synced[p] = NoData
                    THEN live'[p] = File(Known(<<>>)) \/ live'[p] = File(Unknown)
                    ELSE live'[p] = File(synced[p])))
    ]_vars

\* Audience: client. An unsynced append cannot destroy synced bytes.
\* Shows through: if the name survives, a crash leaves the synced prefix before any appended tail.
AppendKeepsSyncedPrefix ==
    [][Crash => \A p \in Paths :
        (pending[p] = "append" /\ same[p] /\ durable[p].kind = "file"
         /\ Named(p, durable) /\ synced[p].kind = "data")
        => live'[p].kind = "file" /\ Prefix(synced[p].value, live'[p].value)
           /\ (live'[p].tail => live'[p].limit <=
               IF live[p].tail THEN live[p].limit
               ELSE Len(live[p].value) - Len(synced[p].value))
    ]_vars

\* Audience: client. Truncating to a known prefix removes an indeterminate append tail.
\* Shows through: a cut at or before the known bytes leaves exactly those bytes, not an unknown tail.
TruncateKnownPrefix ==
    [][\A p \in Paths, len \in 0..MaxLen :
        (Truncate(p, len) /\ live[p].tail /\ len <= Len(live[p].value)) =>
            live'[p] = File(Known(IF len = 0 THEN <<>> ELSE SubSeq(live[p].value, 1, len)))
    ]_vars

\* Audience: client. A publication's bytes are durable when it returns, even if its name is lost.
\* Shows through: a crash that retains a publication's name retains its complete bytes.
PublicationBytesDurable ==
    [][Crash => \A p \in Paths :
        pending[p] = "publish" /\ live'[p].kind = "file" /\ live'[p] # durable[p]
        => Data(live'[p]) = Data(live[p])
    ]_vars

=============================================================================
