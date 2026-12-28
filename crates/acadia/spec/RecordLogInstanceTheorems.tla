\* Copyright (c) Michael Grier.
--------------------- MODULE RecordLogInstanceTheorems ---------------------
(***************************************************************************)
(* The record log's Vfs instance meets the Vfs model's assumptions, so the *)
(* Vfs theorems apply to the log's file. Every value the log can hold is a *)
(* token sequence no longer than its frames allow, so a longest one exists.*)
(***************************************************************************)
EXTENDS RecordLogParserTheorems, FiniteSetTheorems

\* The longest value the log's instance can hold: its frames, or a fault seed.
LogBound == 11 * MaxRecords + 22

BoundedTokens(b) == {v \in Seq(STRING) : Len(v) <= b}

THEOREM StringTokens == NL \in STRING /\ Hex \subseteq STRING /\ " " \in STRING
<1>1. NL \in STRING
  BY UnreadableLiteralsAreStrings, Zenon DEF NL
<1>2. Hex \subseteq STRING /\ " " \in STRING
  BY DEF Hex
<1> QED
  BY <1>1, <1>2

THEOREM FrameTokens ==
    ASSUME NEW p \in STRING
    PROVE Frame(p) \in Seq(STRING) /\ Len(Frame(p)) = 11
<1>1. Frame(p) \in Seq(FrameChars(p)) /\ Len(Frame(p)) = 11
  BY FrameShape
<1>2. FrameChars(p) \subseteq STRING
  BY StringTokens DEF FrameChars
<1> QED
  BY <1>1, <1>2, SeqMonotonic

THEOREM Tuple6 ==
    ASSUME NEW S, NEW a1 \in S, NEW a2 \in S, NEW a3 \in S, NEW a4 \in S, NEW a5 \in S, NEW a6 \in S
    PROVE <<a1, a2, a3, a4, a5, a6>> \in Seq(S) /\ Len(<<a1, a2, a3, a4, a5, a6>>) = 6
<1>1. <<a1, a2, a3, a4, a5, a6>> \in [1..6 -> S] /\ DOMAIN <<a1, a2, a3, a4, a5, a6>> = 1..6
  OBVIOUS
<1> QED
  BY <1>1, SeqDef, LenProperties

THEOREM Tuple10 ==
    ASSUME NEW S, NEW a1 \in S, NEW a2 \in S, NEW a3 \in S, NEW a4 \in S, NEW a5 \in S, NEW a6 \in S,
           NEW a7 \in S, NEW a8 \in S, NEW a9 \in S, NEW a10 \in S
    PROVE /\ <<a1, a2, a3, a4, a5, a6, a7, a8, a9, a10>> \in Seq(S)
          /\ Len(<<a1, a2, a3, a4, a5, a6, a7, a8, a9, a10>>) = 10
<1>1. /\ <<a1, a2, a3, a4, a5, a6, a7, a8, a9, a10>> \in [1..10 -> S]
      /\ DOMAIN <<a1, a2, a3, a4, a5, a6, a7, a8, a9, a10>> = 1..10
  OBVIOUS
<1> QED
  BY <1>1, SeqDef, LenProperties

THEOREM SeedTokens ==
    /\ ZeroFrame \in BoundedTokens(11) /\ LegacyFrame \in BoundedTokens(6)
    /\ ZeroFrame \o Frame("B") \in BoundedTokens(22)
<1>1. ZeroLine \in Seq(STRING) /\ Len(ZeroLine) = 10
  <2>1. {"0", " ", "A"} \subseteq STRING
    OBVIOUS
  <2> QED
    BY <2>1, Tuple10 DEF ZeroLine
<1>2. ZeroFrame = ZeroLine \o <<NL>> /\ LegacyFrame = <<"{", "o", "l", "d", "}", NL>>
  BY Zenon DEF ZeroFrame, LegacyFrame, NL
<1>3. <<NL>> \in Seq(STRING) /\ Len(<<NL>>) = 1
  BY StringTokens, Tuple1
<1>4. ZeroFrame \in Seq(STRING) /\ Len(ZeroFrame) = 11
  BY <1>1, <1>2, <1>3, ConcatProperties
<1>5. LegacyFrame \in Seq(STRING) /\ Len(LegacyFrame) = 6
  <2>1. {"{", "o", "l", "d", "}"} \subseteq STRING
    <3>1. "{" \in STRING /\ "}" \in STRING
      BY UnreadableLiteralsAreStrings, Zenon
    <3>2. {"o", "l", "d"} \subseteq STRING
      OBVIOUS
    <3> QED
      BY <3>1, <3>2, Zenon
  <2> QED
    BY <1>2, <2>1, StringTokens, Tuple6
<1>6. Frame("B") \in Seq(STRING) /\ Len(Frame("B")) = 11
  BY FrameTokens
<1>7. ZeroFrame \o Frame("B") \in Seq(STRING) /\ Len(ZeroFrame \o Frame("B")) = 22
  BY <1>4, <1>6, ConcatProperties
<1> QED
  BY <1>4, <1>5, <1>7 DEF BoundedTokens

THEOREM PrefixesTokens ==
    ASSUME NEW b \in Seq(STRING)
    PROVE \A v \in Prefixes(b) : v \in Seq(STRING) /\ Len(v) <= Len(b)
<1> SUFFICES ASSUME NEW n \in 0..Len(b)
             PROVE LET v == IF n = 0 THEN <<>> ELSE SubSeq(b, 1, n) IN v \in Seq(STRING) /\ Len(v) <= Len(b)
  BY DEF Prefixes
<1>1. Len(b) \in Nat
  BY LenProperties
<1>2. CASE n = 0
  BY <1>1, <1>2, EmptySeq
<1>3. CASE n # 0
  <2>1. \A i \in 1..n : b[i] \in STRING
    BY <1>1, ElementOfSeq
  <2>2. SubSeq(b, 1, n) \in Seq(STRING) /\ Len(SubSeq(b, 1, n)) = n
    BY <1>1, <1>3, <2>1, SubSeqProperties
  <2> QED
    BY <1>3, <2>2
<1> QED
  BY <1>2, <1>3

THEOREM FramedTokens ==
    ASSUME NEW n \in Nat, n > 0
    PROVE \A v \in Framed(n, <<>>) : v \in Seq(STRING) /\ Len(v) <= 11 * n
<1> DEFINE Def(x, k) == x \cup UNION {{v \o Frame(p) : v \in x} : p \in Payloads}
           F == CHOOSE framed : framed = [k \in 0..n |-> IF k = 0 THEN {<<>>} ELSE Def(framed[k - 1], k)]
<1>0. ~(n <= 0)
  OBVIOUS
<1>1. Framed(n, <<>>) = F[n]
  BY <1>0, Zenon DEF Framed
<1>2. F = [i \in 0..n |-> IF i = 0 THEN {<<>>} ELSE Def(F[i - 1], i)]
  <2> HIDE DEF F, Def
  <2> QED
    BY ONLY GenNatDef DEF F
<1> HIDE DEF F
<1>3. \A p \in Payloads : Frame(p) \in Seq(STRING) /\ Len(Frame(p)) = 11
  BY PayloadsAreTokens, FrameTokens
<1> DEFINE P(k) == k \in 0..n => \A v \in F[k] : v \in Seq(STRING) /\ Len(v) <= 11 * k
<1>4. P(0)
  <2>1. <<>> \in Seq(STRING) /\ Len(<<>>) = 0
    BY EmptySeq
  <2>0. 0 \in 0..n
    OBVIOUS
  <2>2. F[0] = {<<>>}
    BY <1>2, <2>0
  <2> QED
    BY <2>1, <2>2
<1>5. \A k \in Nat : P(k) => P(k + 1)
  <2> SUFFICES ASSUME NEW k \in Nat, P(k), k + 1 \in 0..n, NEW v \in F[k + 1]
               PROVE v \in Seq(STRING) /\ Len(v) <= 11 * (k + 1)
    OBVIOUS
  <2>1. F[k + 1] = F[k] \cup UNION {{w \o Frame(p) : w \in F[k]} : p \in Payloads}
    <3>1. k + 1 \in 0..n /\ k + 1 # 0 /\ (k + 1) - 1 = k
      OBVIOUS
    <3> QED
      BY <1>2, <3>1
  <2>2. \A w \in F[k] : w \in Seq(STRING) /\ Len(w) <= 11 * k
    OBVIOUS
  <2>3. CASE v \in F[k]
    BY <2>2, <2>3, LenProperties
  <2>4. CASE v \notin F[k]
    <3>1. PICK w \in F[k], p \in Payloads : v = w \o Frame(p)
      BY <2>1, <2>4
    <3>2. w \o Frame(p) \in Seq(STRING) /\ Len(w \o Frame(p)) = Len(w) + Len(Frame(p))
      BY <1>3, <2>2, ConcatProperties
    <3> QED
      BY <1>3, <2>2, <3>1, <3>2, LenProperties
  <2> QED
    BY <2>3, <2>4
<1>6. \A k \in Nat : P(k)
  <2> HIDE DEF P
  <2> QED
    BY <1>4, <1>5, NatInduction
<1> QED
  BY <1>1, <1>6

THEOREM BoundedTokensGrow ==
    ASSUME NEW a \in Nat, NEW b \in Nat, a <= b, NEW v \in BoundedTokens(a)
    PROVE v \in BoundedTokens(b)
  BY LenProperties DEF BoundedTokens

THEOREM LogValuesTokens == \A v \in LogValues : v \in BoundedTokens(LogBound)
<1> SUFFICES ASSUME NEW v \in LogValues PROVE v \in BoundedTokens(LogBound)
  OBVIOUS
<1>0. MaxRecords \in Nat /\ LogBound \in Nat /\ 11 * MaxRecords <= LogBound /\ 22 <= LogBound
  BY MaxRecordsPositive DEF LogBound
<1>1. \/ v \in {<<>>, <<"0">>}
      \/ v \in {ZeroFrame} \/ v \in {LegacyFrame} \/ v \in {ZeroFrame \o Frame("B")}
      \/ v \in ValueSequences
      \/ v \in DefaultValueSequences
      \/ \E b \in EncodedValues : v \in Prefixes(b)
  BY DEF LogValues
<1>2. \A b \in ValueSequences \cup EncodedValues : b \in Seq(STRING) /\ Len(b) <= 11 * MaxRecords
  BY ConfiguredValuesFitTheLog
<1>3. CASE v \in {<<>>, <<"0">>}
  <2>1. <<>> \in Seq(STRING) /\ Len(<<>>) = 0 /\ <<"0">> \in Seq(STRING) /\ Len(<<"0">>) = 1
    <3>1. "0" \in STRING
      OBVIOUS
    <3> QED
      BY <3>1, EmptySeq, Tuple1
  <2> QED
    BY <1>0, <1>3, <2>1 DEF BoundedTokens
<1>4. CASE v \in {ZeroFrame} \/ v \in {LegacyFrame} \/ v \in {ZeroFrame \o Frame("B")}
  <2>1. v \in BoundedTokens(22)
    BY <1>4, SeedTokens, BoundedTokensGrow
  <2> QED
    BY <1>0, <2>1, BoundedTokensGrow
<1>5. CASE v \in ValueSequences
  BY <1>0, <1>2, <1>5 DEF BoundedTokens
<1>6. CASE v \in DefaultValueSequences
  <2>1. PICK b \in Framed(MaxRecords, <<>>) : v \in Prefixes(b)
    BY <1>6 DEF DefaultValueSequences
  <2>2. b \in Seq(STRING) /\ Len(b) <= 11 * MaxRecords
    BY MaxRecordsPositive, FramedTokens
  <2>3. v \in Seq(STRING) /\ Len(v) <= Len(b)
    BY <2>1, <2>2, PrefixesTokens
  <2> QED
    BY <1>0, <2>2, <2>3, LenProperties DEF BoundedTokens
<1>7. CASE \E b \in EncodedValues : v \in Prefixes(b)
  <2>1. PICK b \in EncodedValues : v \in Prefixes(b)
    BY <1>7
  <2>2. b \in Seq(STRING) /\ Len(b) <= 11 * MaxRecords
    BY <1>2
  <2>3. v \in Seq(STRING) /\ Len(v) <= Len(b)
    BY <2>1, <2>2, PrefixesTokens
  <2> QED
    BY <1>0, <2>2, <2>3, LenProperties DEF BoundedTokens
<1> QED
  BY <1>1, <1>3, <1>4, <1>5, <1>6, <1>7

\* A nonempty set of naturals bounded above has a largest element.
THEOREM BoundedMax ==
    ASSUME NEW S \in SUBSET Nat, S # {}, NEW b \in Nat, \A s \in S : s <= b
    PROVE \E m \in S : \A s \in S : s <= m
<1> DEFINE Bound(k) == \A s \in S : s <= k
<1>1. \E m \in Nat : Bound(m) /\ \A k \in 0 .. m - 1 : ~Bound(k)
  <2>1. b \in Nat /\ Bound(b)
    OBVIOUS
  <2> HIDE DEF Bound
  <2> QED
    BY ONLY <2>1, SmallestNatural, IsaM("blast")
<1>2. PICK m \in Nat : Bound(m) /\ \A k \in 0 .. m - 1 : ~Bound(k)
  BY <1>1
<1>3. m \in S
  <2>1. CASE m = 0
    <3>1. PICK s \in S : TRUE
      OBVIOUS
    <3> QED
      BY <1>2, <2>1
  <2>2. CASE m # 0
    <3> SUFFICES ASSUME m \notin S PROVE FALSE
      OBVIOUS
    <3>1. Bound(m - 1)
      BY <1>2, <2>2
    <3> QED
      BY <1>2, <2>2, <3>1
  <2> QED
    BY <2>1, <2>2
<1> QED
  BY <1>2, <1>3

THEOREM LogMaxLen == Vfs!MaxLen \in Nat /\ \A v \in LogValues : Len(v) <= Vfs!MaxLen
<1> DEFINE L == {Len(v) : v \in LogValues}
<1>1. L \in SUBSET Nat /\ L # {} /\ LogBound \in Nat /\ \A s \in L : s <= LogBound
  <2>1. <<>> \in LogValues
    BY DEF LogValues
  <2>2. \A v \in LogValues : Len(v) \in Nat /\ Len(v) <= LogBound
    BY LogValuesTokens, LenProperties DEF BoundedTokens
  <2> QED
    BY <2>1, <2>2, MaxRecordsPositive DEF LogBound
<1>2. \E m \in L : \A s \in L : s <= m
  <2> HIDE DEF L
  <2> QED
    BY <1>1, BoundedMax
<1>3. Vfs!MaxLen = CHOOSE n \in L : \A m \in L : m <= n
  BY DEF Vfs!MaxLen
<1>4. Vfs!MaxLen \in L /\ \A s \in L : s <= Vfs!MaxLen
  <2> HIDE DEF L
  <2> QED
    BY <1>2, <1>3
<1> QED
  BY <1>1, <1>4

THEOREM LogAncestors == \A p \in LogPaths : Vfs!Ancestors(p) = {}
<1> SUFFICES ASSUME NEW p \in LogPaths PROVE Vfs!Ancestors(p) = {}
  OBVIOUS
<1> DEFINE C == Vfs!Cardinality(LogPaths)
           Def(v, k) == Vfs!ExtendChain(v)
           W == CHOOSE walk : walk = [k \in 0..C |-> IF k = 0 THEN <<p>> ELSE Def(walk[k - 1], k)]
<1>0. C = Cardinality(LogPaths)
  BY Zenon DEF Vfs!Cardinality, Cardinality
<1>1. p = PathId /\ PathId \in Nat \ {0} /\ C = 1
  BY <1>0, PathIdPositive, FS_Singleton DEF LogPaths
<1>2. W = [k \in 0..C |-> IF k = 0 THEN <<p>> ELSE Def(W[k - 1], k)]
  <2>1. C \in Nat
    BY <1>1
  <2> HIDE DEF W, Def, C
  <2> QED
    BY ONLY <2>1, GenNatDef DEF W
<1>3. Vfs!Ancestors(p) =
        {q \in LogPaths : \E n \in 1..C :
            q = W[C][n + 1] /\ \A k \in 0..n - 1 : W[C][k + 1] # 0 /\ W[C][k + 1] \notin {}}
  BY Zenon DEF Vfs!Ancestors, Vfs!AncestorsOf, Vfs!Walk
<1>4. W[C] = Append(<<p>>, 0)
  <2>1. W[1] = Vfs!ExtendChain(W[0]) /\ W[0] = <<p>>
    <3>1. 1 \in 0..C /\ 0 \in 0..C /\ 1 # 0 /\ 1 - 1 = 0
      BY <1>1
    <3> HIDE DEF C
    <3> QED
      BY <1>2, <3>1
  <2>2. Vfs!ExtendChain(<<p>>) = Append(<<p>>, Vfs!Parent(<<p>>[Len(<<p>>)]))
    BY DEF Vfs!ExtendChain
  <2>3. <<p>>[Len(<<p>>)] = p /\ Vfs!Parent(p) = 0
    BY <1>1 DEF Vfs!Parent, LogParents, LogPaths
  <2> QED
    BY <1>1, <2>1, <2>2, <2>3
<1>5. Append(<<p>>, 0)[2] = 0
  <2>1. <<p>> \in Seq(Nat) /\ Len(<<p>>) = 1 /\ 0 \in Nat
    BY <1>1, Tuple1
  <2> QED
    BY <2>1, AppendProperties
<1> HIDE DEF W
<1> QED
  BY <1>1, <1>3, <1>4, <1>5 DEF LogPaths

\* The record log's Vfs instance meets every assumption the Vfs model makes.
THEOREM VfsInstanceAssumptions ==
    /\ LogPaths \subseteq Nat \ {0} /\ IsFiniteSet(LogPaths)
    /\ LogValues # {} /\ <<>> \in LogValues /\ <<"0">> \in LogValues
    /\ LogValues \subseteq Seq(STRING)
    /\ DOMAIN LogParents = LogPaths /\ \A p \in LogPaths : LogParents[p] = 0 \/ LogParents[p] \in LogPaths
    /\ LogStaging \subseteq LogPaths
    /\ LogMoves = {} /\ Vfs!AvailableMoves = {}
    /\ Vfs!MaxLen \in Nat /\ \A v \in LogValues : Len(v) <= Vfs!MaxLen
    /\ \A p \in LogPaths : p \notin Vfs!Ancestors(p)
<1>1. LogPaths \subseteq Nat \ {0} /\ IsFiniteSet(LogPaths)
  BY PathIdPositive, FS_Singleton DEF LogPaths
<1>2. LogValues # {} /\ <<>> \in LogValues /\ <<"0">> \in LogValues
  BY DEF LogValues
<1>3. LogValues \subseteq Seq(STRING)
  BY LogValuesTokens DEF BoundedTokens
<1>4. DOMAIN LogParents = LogPaths /\ \A p \in LogPaths : LogParents[p] = 0 \/ LogParents[p] \in LogPaths
  BY DEF LogParents
<1>5. LogStaging \subseteq LogPaths /\ LogMoves = {}
  BY DEF LogStaging, LogMoves
<1>6. Vfs!AvailableMoves = {}
  BY <1>5 DEF Vfs!AvailableMoves
<1> QED
  BY <1>1, <1>2, <1>3, <1>4, <1>5, <1>6, LogMaxLen, LogAncestors

=============================================================================
