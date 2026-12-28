\* Copyright (c) Michael Grier.
-------------------- MODULE VfsDurabilityCrashTheorems --------------------
(***************************************************************************)
(* Every state the crash recursion builds is total on Paths and picks each *)
(* path's node from CrashNodes. The recursion descends through finite      *)
(* subsets, which strict inclusion orders well. The recursion facts are    *)
(* proved for any node-set operator, at constant level, because TLAPS      *)
(* applies WFInductiveDef only to a constant-level recursion body.         *)
(***************************************************************************)
EXTENDS VfsDurability, FiniteSetTheorems, TLAPS

\* The node a crash may leave at a path, per pending change, as the crash consequents read it.
CrashPublicationChoice(p, node) ==
    (pending[p] = "publish" /\ live[p].kind = "file" /\ p \notin Staging) =>
        node = durable[p] \/ node = live[p] \/
        (IF synced[p].kind = "data" THEN node = File(synced[p])
         ELSE node = File(Unknown) \/ node = File(Known(<<>>)))

CrashSyncChoice(p, node) ==
    (pending[p] = "none" /\ durable[p].kind = "file" /\ staging[p].kind # "data") =>
        node = durable[p] \/ node = live[p]

CrashRenameChoice(p, node) ==
    pending[p] \in {"rename", "rename-write"} =>
        node = durable[p] \/ node = live[p] \/
        (p \in Staging /\ staging[p].kind = "data" /\ node = File(staging[p])) \/
        (live[p].kind = "file" /\ node.kind = "file" /\
            (IF synced[p].kind = "data" THEN node = File(synced[p])
             ELSE node = File(Unknown) \/ node = File(Known(<<>>))))

GenStep(g, S, N(_), partial) ==
    IF S = {} THEN {partial}
    ELSE LET p == CHOOSE p \in S : TRUE
             rest == g[S \ {p}]
         IN UNION {{[state EXCEPT ![p] = node] : state \in rest} : node \in N(p)}

THEOREM GenStatesMembers ==
    ASSUME NEW X, IsFiniteSet(X), NEW N(_), NEW partial, DOMAIN partial = X
    PROVE \A st \in (CHOOSE g : g = [S \in SUBSET X |-> GenStep(g, S, N, partial)])[X] :
              DOMAIN st = X /\ \A q \in X : st[q] \in N(q)
<1> DEFINE Def(g, S) == GenStep(g, S, N, partial)
           G == CHOOSE g : g = [S \in SUBSET X |-> Def(g, S)]
           R == StrictSubsetOrdering(X)
<1>0. IsFiniteSet(X) /\ DOMAIN partial = X
  OBVIOUS
<1>1. IsWellFoundedOn(R, SUBSET X)
  <2>1. FiniteSubsetsOf(X) = SUBSET X
    BY <1>0, FS_FiniteSubsetsOfFinite
  <2> QED
    BY <2>1, FS_StrictSubsetOrderingWellFounded
<1>2. WFDefOn(R, SUBSET X, Def)
  <2> SUFFICES ASSUME NEW g, NEW h, NEW S \in SUBSET X,
                      \A y \in SetLessThan(S, R, SUBSET X) : g[y] = h[y]
               PROVE Def(g, S) = Def(h, S)
    BY DEF WFDefOn
  <2>1. CASE S = {}
    BY <2>1 DEF GenStep
  <2>2. CASE S # {}
    <3> DEFINE p == CHOOSE p \in S : TRUE
    <3>1. p \in S
      BY <2>2
    <3>2. S \ {p} \in SetLessThan(S, R, SUBSET X)
      BY <3>1 DEF SetLessThan, StrictSubsetOrdering
    <3>3. g[S \ {p}] = h[S \ {p}]
      BY <3>2
    <3> QED
      BY <2>2, <3>3 DEF GenStep
  <2> QED
    BY <2>1, <2>2
<1>3. OpDefinesFcn(G, SUBSET X, Def)
  BY DEF OpDefinesFcn
<1>4. WFInductiveDefines(G, SUBSET X, Def)
  <2> HIDE DEF Def, G, R
  <2> QED
    BY ONLY <1>1, <1>2, <1>3, WFInductiveDef, IsaM("blast")
<1>5. \A S \in SUBSET X : G[S] = GenStep(G, S, N, partial)
  BY <1>4 DEF WFInductiveDefines
<1> DEFINE Shape(S) == \A st \in G[S] : DOMAIN st = X /\ \A q \in S : st[q] \in N(q)
<1>6. \A T \in SUBSET X : (\A U \in (SUBSET T) \ {T} : Shape(U)) => Shape(T)
  <2> SUFFICES ASSUME NEW T \in SUBSET X, \A U \in (SUBSET T) \ {T} : Shape(U)
               PROVE Shape(T)
    OBVIOUS
  <2>1. G[T] = GenStep(G, T, N, partial)
    BY <1>5
  <2>2. CASE T = {}
    <3>1. G[T] = {partial}
      BY <2>1, <2>2 DEF GenStep
    <3> QED
      BY <1>0, <2>2, <3>1
  <2>3. CASE T # {}
    <3> DEFINE p == CHOOSE p \in T : TRUE
    <3>1. p \in T /\ p \in X
      BY <2>3
    <3>2. G[T] = UNION {{[state EXCEPT ![p] = node] : state \in G[T \ {p}]} : node \in N(p)}
      BY <2>1, <2>3 DEF GenStep
    <3>3. Shape(T \ {p})
      BY <3>1
    <3> SUFFICES ASSUME NEW node \in N(p), NEW state \in G[T \ {p}]
                 PROVE DOMAIN [state EXCEPT ![p] = node] = X /\
                       \A q \in T : [state EXCEPT ![p] = node][q] \in N(q)
      BY <3>2
    <3>4. DOMAIN state = X /\ \A q \in T \ {p} : state[q] \in N(q)
      BY <3>3
    <3>5. DOMAIN [state EXCEPT ![p] = node] = X
      BY <3>4
    <3>6. [state EXCEPT ![p] = node][p] = node
      BY <3>1, <3>4
    <3>7. \A q \in T \ {p} : [state EXCEPT ![p] = node][q] = state[q]
      BY <3>4
    <3> QED
      BY <3>4, <3>5, <3>6, <3>7
  <2> QED
    BY <2>2, <2>3
<1>7. Shape(X)
  <2> HIDE DEF Shape, G, Def
  <2> QED
    BY ONLY <1>0, <1>6, FS_WFInduction, IsaM("blast")
<1> QED
  BY <1>7 DEF Shape, G, Def

CrashStatesFcn == CHOOSE g : g = [S \in SUBSET Paths |-> GenStep(g, S, CrashNodes, Empty)]

THEOREM CrashStatesUnfold == CrashStates(Paths, Empty) = CrashStatesFcn[Paths]
  BY DEF CrashStates, CrashStatesStep, CrashStatesFcn, GenStep

THEOREM CrashStatesMembers ==
    \A after \in CrashStates(Paths, Empty) :
        DOMAIN after = Paths /\ \A p \in Paths : after[p] \in CrashNodes(p)
<1>1. IsFiniteSet(Paths) /\ DOMAIN Empty = Paths
  BY PathsFinite DEF Empty
<1>2. \A st \in CrashStatesFcn[Paths] : DOMAIN st = Paths /\ \A q \in Paths : st[q] \in CrashNodes(q)
  <2> DEFINE NN(p) == CrashNodes(p)
             F == CHOOSE g : g = [S \in SUBSET Paths |-> GenStep(g, S, NN, Empty)]
  <2>1. \A st \in F[Paths] : DOMAIN st = Paths /\ \A q \in Paths : st[q] \in NN(q)
    <3> HIDE DEF NN, F
    <3> QED
      BY ONLY <1>1, GenStatesMembers DEF F
  <2>2. F = CrashStatesFcn
    BY DEF F, NN, CrashStatesFcn
  <2> QED
    BY <2>1, <2>2 DEF NN
<1> QED
  BY <1>2, CrashStatesUnfold

THEOREM CrashMembers ==
    Crash => DOMAIN live' = Paths /\ \A p \in Paths : live'[p] \in CrashNodes(p)
  BY CrashStatesMembers DEF Crash

THEOREM SyncChoice ==
    ASSUME NEW p \in Paths, NEW node \in CrashNodes(p)
    PROVE CrashSyncChoice(p, node)
<1> SUFFICES ASSUME pending[p] = "none", durable[p].kind = "file", staging[p].kind # "data"
             PROVE node = durable[p] \/ node = live[p]
  BY DEF CrashSyncChoice
<1>1. CrashPendingNodes(p) = {}
  BY DEF CrashPendingNodes
<1> QED
  BY <1>1 DEF CrashNodes

THEOREM PublicationChoice ==
    ASSUME NEW p \in Paths, NEW node \in CrashNodes(p)
    PROVE CrashPublicationChoice(p, node)
<1> SUFFICES ASSUME pending[p] = "publish", live[p].kind = "file", p \notin Staging
             PROVE node = durable[p] \/ node = live[p] \/
                 (IF synced[p].kind = "data" THEN node = File(synced[p])
                  ELSE node = File(Unknown) \/ node = File(Known(<<>>)))
  BY DEF CrashPublicationChoice
<1>1. CrashPendingNodes(p) =
        IF synced[p].kind = "data" THEN {File(synced[p])} ELSE {File(Unknown), File(Known(<<>>))}
  BY DEF CrashPendingNodes
<1>2. node \in {durable[p], live[p]} \cup CrashPendingNodes(p)
  BY DEF CrashNodes
<1> QED
  BY <1>1, <1>2

THEOREM RenameChoice ==
    ASSUME NEW p \in Paths, NEW node \in CrashNodes(p)
    PROVE CrashRenameChoice(p, node)
<1> SUFFICES ASSUME pending[p] \in {"rename", "rename-write"}
             PROVE node = durable[p] \/ node = live[p] \/
                 (p \in Staging /\ staging[p].kind = "data" /\ node = File(staging[p])) \/
                 (live[p].kind = "file" /\ node.kind = "file" /\
                     (IF synced[p].kind = "data" THEN node = File(synced[p])
                      ELSE node = File(Unknown) \/ node = File(Known(<<>>))))
  BY DEF CrashRenameChoice
<1>1. CrashPendingNodes(p) =
        IF live[p].kind # "file" THEN {}
        ELSE IF synced[p].kind = "data" THEN {File(synced[p])} ELSE {File(Unknown), File(Known(<<>>))}
  BY DEF CrashPendingNodes
<1>2. node \in {durable[p], live[p]} \cup CrashPendingNodes(p) \cup
        (IF p \in Staging /\ staging[p].kind = "data" THEN {File(staging[p])} ELSE {})
  BY DEF CrashNodes
<1>3. \A x : File(x).kind = "file"
  BY DEF File, Entry
<1> QED
  BY <1>1, <1>2, <1>3

THEOREM FileShape ==
    ASSUME NEW x
    PROVE File(x).kind = "file" /\ File(Data(File(x))) = File(x)
  BY DEF File, Data, Entry

THEOREM DataShape ==
    ASSUME NEW n
    PROVE Data(n).kind = "data" => Data(File(Data(n))) = Data(n)
  BY DEF File, Data, Entry, NoData

THEOREM CrashNodeForms ==
    ASSUME NEW p \in Paths, NEW node \in CrashNodes(p)
    PROVE node = durable[p] \/ node = live[p] \/ \E x : node = File(x)
<1>1. \A n \in CrashTails(p) : \E x : n = File(x)
  BY DEF CrashTails
<1>2. \A n \in CrashPendingNodes(p) : \E x : n = File(x)
  BY <1>1 DEF CrashPendingNodes
<1> QED
  BY <1>2 DEF CrashNodes

THEOREM CrashNodeShape == NodeShape /\ Crash => NodeShape'
<1> SUFFICES ASSUME NodeShape, Crash, NEW p \in Paths PROVE NodeShapeAt(p)'
  BY DEF NodeShape
<1>1. live'[p] \in CrashNodes(p)
  BY CrashMembers
<1>2. durable' = live' /\ synced'[p] = Data(live'[p]) /\ staging'[p] = NoData
  BY DEF Crash, NoStaging
<1>3. NodeShapeAt(p)
  BY DEF NodeShape
<1>4. live'[p].kind = "file" => live'[p] = File(Data(live'[p]))
  <2>1. live'[p] = durable[p] \/ live'[p] = live[p] \/ \E x : live'[p] = File(x)
    BY <1>1, CrashNodeForms
  <2> QED
    BY <2>1, <1>3, FileShape DEF NodeShapeAt
<1>5. synced'[p].kind = "data" => Data(File(synced'[p])) = synced'[p]
  BY <1>2, DataShape
<1>6. staging'[p].kind # "data"
  BY <1>2 DEF NoData, Entry
<1> QED
  BY <1>2, <1>4, <1>5, <1>6 DEF NodeShapeAt

=============================================================================
