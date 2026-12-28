\* Copyright (c) Michael Grier.
-------------------- MODULE RecordLogRecursionTheorems ---------------------
(***************************************************************************)
(* The record log's recursive functions satisfy their definitions. These  *)
(* are proved apart from SequenceTheorems: with both it and the induction *)
(* modules in scope, TLAPS cannot apply FiniteNatInductiveDef.            *)
(***************************************************************************)
EXTENDS RecordLog, WellFoundedInduction, TLAPS

\* The newline token. Obligations name it through this opaque definition: the SMT backend
\* mistranslates the escaped literal, so only Zenon sees "\n" itself.
NL == "\n"

\* The parser's recursion body, as written in Lines with g for the recursive function.
PBody(g, bytes, k, acceptTorn) ==
    IF k > Len(bytes) THEN Result(<<>>, "ok", Len(bytes))
    ELSE LET ends == {i \in k..Len(bytes) : bytes[i] = NL}
         IN IF ends = {} THEN
                LET line == SubSeq(bytes, k, Len(bytes))
                IN IF k = 1 /\ ~ChecksumStart(line) THEN Result(<<>>, "legacy", 0)
                   ELSE Result(<<>>, "torn", k - 1)
            ELSE LET end == CHOOSE i \in ends : \A j \in ends : i <= j
                     line == SubSeq(bytes, k, end - 1)
                 IN IF k = 1 /\ ~ChecksumStart(line) THEN Result(<<>>, "legacy", 0)
                    ELSE IF ChecksumOK(line, acceptTorn) THEN
                        Result(<<PayloadOf(line)>> \o g[end + 1].records,
                               g[end + 1].status, g[end + 1].cut)
                    ELSE IF end = Len(bytes) THEN Result(<<>>, "torn", k - 1)
                    ELSE Result(<<>>, "corrupt", k - 1)

ParseFcn(bytes, pos, acceptTorn) ==
    CHOOSE g : g = [k \in pos..Len(bytes) + 1 |-> PBody(g, bytes, k, acceptTorn)]

THEOREM LinesUnfold ==
    ASSUME NEW bytes, NEW pos, NEW records, NEW acceptTorn
    PROVE Lines(bytes, pos, records, acceptTorn) =
        IF pos > Len(bytes) THEN Result(records, "ok", pos - 1)
        ELSE Result(records \o ParseFcn(bytes, pos, acceptTorn)[pos].records,
                    ParseFcn(bytes, pos, acceptTorn)[pos].status, ParseFcn(bytes, pos, acceptTorn)[pos].cut)
  BY Zenon DEF Lines, ParseFcn, PBody, NL

\* The least element of a nonempty set of naturals.
THEOREM LeastNat ==
    ASSUME NEW E \in SUBSET Nat, E # {}
    PROVE \E i \in E : \A j \in E : i <= j
<1> PICK n \in E : TRUE
  OBVIOUS
<1> DEFINE P(i) == i \in E
<1>1. \E m \in Nat : P(m) /\ \A k \in 0 .. m - 1 : ~P(k)
  <2>1. n \in Nat /\ P(n)
    OBVIOUS
  <2> HIDE DEF P
  <2> QED
    BY ONLY <2>1, SmallestNatural, IsaM("blast")
<1> QED
  BY <1>1

THEOREM ParseRec ==
    ASSUME NEW bytes, NEW pos \in Nat, NEW acceptTorn, Len(bytes) \in Nat
    PROVE \A k \in pos..Len(bytes) + 1 :
        ParseFcn(bytes, pos, acceptTorn)[k] = PBody(ParseFcn(bytes, pos, acceptTorn), bytes, k, acceptTorn)
<1> DEFINE S == pos..Len(bytes) + 1
           f(k) == Len(bytes) + 1 - k
           R == PreImage(f, S, OpToRel(<, Nat))
           Def(g, k) == PBody(g, bytes, k, acceptTorn)
           G == ParseFcn(bytes, pos, acceptTorn)
<1>1. IsWellFoundedOn(R, S)
  <2>1. \A s \in S : f(s) \in Nat
    OBVIOUS
  <2> HIDE DEF f, S
  <2> QED
    BY ONLY <2>1, NatLessThanWellFounded, PreImageWellFounded, IsaM("blast") DEF R
<1>2. WFDefOn(R, S, Def)
  <2> SUFFICES ASSUME NEW g, NEW h, NEW x \in S,
                      \A y \in SetLessThan(x, R, S) : g[y] = h[y]
               PROVE Def(g, x) = Def(h, x)
    BY DEF WFDefOn
  <2>1. \A y \in S : y > x => g[y] = h[y]
    BY DEF SetLessThan, PreImage, OpToRel
  <2>2. CASE x > Len(bytes)
    BY <2>2 DEF PBody
  <2>3. CASE x <= Len(bytes)
    <3> DEFINE ends == {i \in x..Len(bytes) : bytes[i] = NL}
               end == CHOOSE i \in ends : \A j \in ends : i <= j
    <3>1. CASE ends = {}
      BY <2>3, <3>1 DEF PBody
    <3>2. CASE ends # {}
      <4>1. \E i \in ends : \A j \in ends : i <= j
        <5>1. ends \in SUBSET Nat
          OBVIOUS
        <5> HIDE DEF ends
        <5> QED
          BY <3>2, <5>1, LeastNat
      <4>2. end \in ends
        BY <4>1
      <4>2a. end \in x..Len(bytes)
        BY <4>2
      <4>2b. x \in pos..Len(bytes) + 1
        OBVIOUS
      <4> HIDE DEF ends, end
      <4>3. end + 1 \in S /\ end + 1 > x
        BY <4>2a, <4>2b
      <4>4. g[end + 1] = h[end + 1]
        BY <2>1, <4>3
      <4> QED
        BY <2>3, <3>2, <4>4 DEF PBody, ends, end
    <3> QED
      BY <3>1, <3>2
  <2> QED
    BY <2>2, <2>3
<1>3. OpDefinesFcn(G, S, Def)
  BY DEF OpDefinesFcn, ParseFcn
<1>4. WFInductiveDefines(G, S, Def)
  <2> HIDE DEF Def, G, R, S
  <2> QED
    BY ONLY <1>1, <1>2, <1>3, WFInductiveDef, IsaM("blast")
<1> QED
  BY <1>4 DEF WFInductiveDefines

THEOREM GenNatDef ==
    ASSUME NEW Def(_,_), NEW c, NEW n \in Nat
    PROVE LET F == CHOOSE g : g = [i \in 0..n |-> IF i = 0 THEN c ELSE Def(g[i - 1], i)]
          IN F = [i \in 0..n |-> IF i = 0 THEN c ELSE Def(F[i - 1], i)]
<1> DEFINE F == CHOOSE g : g = [i \in 0..n |-> IF i = 0 THEN c ELSE Def(g[i - 1], i)]
<1>1. FiniteNatInductiveDefHypothesis(F, c, Def, 0, n)
  BY DEF FiniteNatInductiveDefHypothesis
<1> HIDE DEF F
<1>2. FiniteNatInductiveDefConclusion(F, c, Def, 0, n)
  BY <1>1, FiniteNatInductiveDef
<1> QED
  BY <1>2 DEF FiniteNatInductiveDefConclusion

THEOREM GenFramesDef ==
    ASSUME NEW Def(_,_), NEW n \in Nat
    PROVE LET F == CHOOSE g : g = [i \in 0..n |-> IF i = 0 THEN <<>> ELSE Def(g[i - 1], i)]
          IN F = [i \in 0..n |-> IF i = 0 THEN <<>> ELSE Def(F[i - 1], i)]
<1> DEFINE F == CHOOSE g : g = [i \in 0..n |-> IF i = 0 THEN <<>> ELSE Def(g[i - 1], i)]
<1>1. FiniteNatInductiveDefHypothesis(F, <<>>, Def, 0, n)
  BY DEF FiniteNatInductiveDefHypothesis
<1> HIDE DEF F
<1>2. FiniteNatInductiveDefConclusion(F, <<>>, Def, 0, n)
  BY <1>1, FiniteNatInductiveDef
<1> QED
  BY <1>2 DEF FiniteNatInductiveDefConclusion

=============================================================================
