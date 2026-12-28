\* Copyright (c) Michael Grier.
---------------------- MODULE RecordLogParserTheorems ----------------------
(***************************************************************************)
(* The record parser on frame histories. A history's frames are eleven     *)
(* tokens each, so a byte position names one frame and one token in it;   *)
(* parsing a prefix of the frames yields the records it holds completely. *)
(***************************************************************************)
EXTENDS RecordLogTheorems, RecordLogRecursionTheorems

FrameChars(p) == Hex \cup {" ", NL, p}

\* The frame byte at position i of a history's frames.
FrameByte(h, i) == Frame(h[((i - 1) \div 11) + 1])[((i - 1) % 11) + 1]

THEOREM Tuple1 ==
    ASSUME NEW S, NEW a \in S
    PROVE <<a>> \in Seq(S) /\ Len(<<a>>) = 1
<1>1. <<a>> \in [1..1 -> S] /\ DOMAIN <<a>> = 1..1
  OBVIOUS
<1> QED
  BY <1>1, SeqDef, LenProperties

THEOREM Tuple2 ==
    ASSUME NEW S, NEW a \in S, NEW b \in S
    PROVE <<a, b>> \in Seq(S) /\ Len(<<a, b>>) = 2
<1>1. <<a, b>> \in [1..2 -> S] /\ DOMAIN <<a, b>> = 1..2
  OBVIOUS
<1> QED
  BY <1>1, SeqDef, LenProperties

THEOREM Tuple8 ==
    ASSUME NEW S, NEW a1 \in S, NEW a2 \in S, NEW a3 \in S, NEW a4 \in S, NEW a5 \in S, NEW a6 \in S,
           NEW a7 \in S, NEW a8 \in S
    PROVE <<a1, a2, a3, a4, a5, a6, a7, a8>> \in Seq(S) /\ Len(<<a1, a2, a3, a4, a5, a6, a7, a8>>) = 8
<1>1. <<a1, a2, a3, a4, a5, a6, a7, a8>> \in [1..8 -> S] /\ DOMAIN <<a1, a2, a3, a4, a5, a6, a7, a8>> = 1..8
  OBVIOUS
<1> QED
  BY <1>1, SeqDef, LenProperties

THEOREM NLFacts == NL \notin Hex /\ NL # " "
  BY Zenon DEF NL, Hex

THEOREM FrameNL == \A p : Frame(p) = Line(p) \o <<NL>>
  BY Zenon DEF Frame, NL

THEOREM FrameShapeGen ==
    ASSUME NEW S, NEW p, NEW c \in Seq(S), NEW sp \in Seq(S), NEW nl \in Seq(S),
           Len(c) = 8, Len(sp) = 2, Len(nl) = 1, sp[1] = " ", sp[2] = p, nl[1] = NL,
           NEW l, l = c \o sp, NEW f, f = l \o nl
    PROVE /\ l \in Seq(S) /\ Len(l) = 10 /\ f \in Seq(S) /\ Len(f) = 11
          /\ \A i \in 1..8 : l[i] = c[i] /\ f[i] = c[i]
          /\ l[9] = " " /\ l[10] = p /\ f[9] = " " /\ f[10] = p /\ f[11] = NL
          /\ \A i \in 1..10 : l[i] = f[i]
<1>1. l \in Seq(S) /\ Len(l) = 10 /\ \A i \in 1..10 : l[i] = IF i <= 8 THEN c[i] ELSE sp[i - 8]
  BY ConcatProperties
<1>2. f \in Seq(S) /\ Len(f) = 11 /\ \A i \in 1..11 : f[i] = IF i <= 10 THEN l[i] ELSE nl[i - 10]
  BY <1>1, ConcatProperties
<1> QED
  BY <1>1, <1>2

THEOREM ChecksumShape ==
    ASSUME NEW p
    PROVE Checksum(p) \in Seq(Hex) /\ Len(Checksum(p)) = 8
<1>0. {"0", "1", "2", "3", "5", "6", "9", "a", "b", "c", "d", "e", "f"} \subseteq Hex
  BY DEF Hex
<1>1. CASE p = "A"
  BY <1>0, <1>1, Tuple8 DEF Checksum
<1>2. CASE p = "B"
  BY <1>0, <1>2, Tuple8 DEF Checksum
<1>3. CASE p = "C"
  BY <1>0, <1>3, Tuple8 DEF Checksum
<1>4. CASE p \notin {"A", "B", "C"}
  BY <1>0, <1>4, Tuple8 DEF Checksum
<1> QED
  BY <1>1, <1>2, <1>3, <1>4

THEOREM FrameShape ==
    ASSUME NEW p
    PROVE /\ Frame(p) \in Seq(FrameChars(p)) /\ Len(Frame(p)) = 11
          /\ \A i \in 1..8 : Frame(p)[i] = Checksum(p)[i] /\ Frame(p)[i] \in Hex
          /\ Frame(p)[9] = " " /\ Frame(p)[10] = p /\ Frame(p)[11] = NL
          /\ Line(p) \in Seq(FrameChars(p)) /\ Len(Line(p)) = 10
          /\ \A i \in 1..10 : Line(p)[i] = Frame(p)[i]
<1>1. Checksum(p) \in Seq(FrameChars(p)) /\ Len(Checksum(p)) = 8 /\ \A i \in 1..8 : Checksum(p)[i] \in Hex
  <2>1. Checksum(p) \in Seq(Hex) /\ Len(Checksum(p)) = 8
    BY ChecksumShape
  <2>2. Hex \subseteq FrameChars(p)
    BY DEF FrameChars
  <2>3. \A i \in 1..8 : Checksum(p)[i] \in Hex
    BY <2>1, ElementOfSeq
  <2> QED
    BY <2>1, <2>2, <2>3, SeqMonotonic
<1>2. <<" ", p>> \in Seq(FrameChars(p)) /\ Len(<<" ", p>>) = 2 /\ <<NL>> \in Seq(FrameChars(p)) /\
      Len(<<NL>>) = 1 /\ <<" ", p>>[1] = " " /\ <<" ", p>>[2] = p /\ <<NL>>[1] = NL
  <2>1. " " \in FrameChars(p) /\ p \in FrameChars(p) /\ NL \in FrameChars(p)
    BY DEF FrameChars
  <2> QED
    BY <2>1, Tuple1, Tuple2
<1>3. Line(p) = Checksum(p) \o <<" ", p>> /\ Frame(p) = Line(p) \o <<NL>>
  BY FrameNL DEF Line
<1>4. /\ Line(p) \in Seq(FrameChars(p)) /\ Len(Line(p)) = 10 /\ Frame(p) \in Seq(FrameChars(p))
      /\ Len(Frame(p)) = 11
      /\ \A i \in 1..8 : Line(p)[i] = Checksum(p)[i] /\ Frame(p)[i] = Checksum(p)[i]
      /\ Frame(p)[9] = " " /\ Frame(p)[10] = p /\ Frame(p)[11] = NL
      /\ \A i \in 1..10 : Line(p)[i] = Frame(p)[i]
  <2> HIDE DEF Line, Frame, FrameChars
  <2> QED
    BY <1>1, <1>2, <1>3, FrameShapeGen
<1> QED
  BY <1>1, <1>4

\* Every token of a history's frames.
HistoryChars(S) == Hex \cup {" ", NL} \cup S

\* The first k frames of h, as a function of the byte position.
FramesTo(h, k) == [i \in 1..11 * k |-> FrameByte(h, i)]

THEOREM FrameBytes ==
    ASSUME NEW S, NEW h \in Seq(S), NEW i \in 1..11 * Len(h)
    PROVE /\ ((i - 1) \div 11) + 1 \in 1..Len(h) /\ ((i - 1) % 11) + 1 \in 1..11
          /\ FrameByte(h, i) \in HistoryChars(S)
<1>1. Len(h) \in Nat
  BY LenProperties
<1>2. ((i - 1) \div 11) + 1 \in 1..Len(h) /\ ((i - 1) % 11) + 1 \in 1..11
  BY <1>1
<1>3. h[((i - 1) \div 11) + 1] \in S
  BY <1>2, ElementOfSeq
<1>4. Frame(h[((i - 1) \div 11) + 1]) \in Seq(FrameChars(h[((i - 1) \div 11) + 1])) /\
      Len(Frame(h[((i - 1) \div 11) + 1])) = 11
  BY FrameShape
<1>5. FrameChars(h[((i - 1) \div 11) + 1]) \subseteq HistoryChars(S)
  BY <1>3 DEF FrameChars, HistoryChars
<1> QED
  BY <1>2, <1>4, <1>5, ElementOfSeq DEF FrameByte

THEOREM FramesToShape ==
    ASSUME NEW S, NEW h \in Seq(S), NEW k \in 0..Len(h)
    PROVE FramesTo(h, k) \in Seq(HistoryChars(S)) /\ Len(FramesTo(h, k)) = 11 * k
<1>1. Len(h) \in Nat /\ 11 * k \in Nat
  BY LenProperties
<1>2. \A i \in 1..11 * k : FrameByte(h, i) \in HistoryChars(S)
  BY <1>1, FrameBytes
<1>3. FramesTo(h, k) \in [1..11 * k -> HistoryChars(S)] /\ DOMAIN FramesTo(h, k) = 1..11 * k
  BY <1>2 DEF FramesTo
<1> QED
  BY <1>1, <1>3, SeqDef, LenProperties

THEOREM FramesStep ==
    ASSUME NEW S, NEW h \in Seq(S), NEW k \in 0..Len(h) - 1
    PROVE FramesTo(h, k + 1) = FramesTo(h, k) \o Frame(h[k + 1])
<1>1. Len(h) \in Nat /\ k + 1 \in 1..Len(h)
  BY LenProperties
<1>2. h[k + 1] \in S
  BY <1>1, ElementOfSeq
<1>3. FramesTo(h, k) \in Seq(HistoryChars(S)) /\ Len(FramesTo(h, k)) = 11 * k
  BY FramesToShape
<1>4. Frame(h[k + 1]) \in Seq(HistoryChars(S)) /\ Len(Frame(h[k + 1])) = 11
  <2>1. Frame(h[k + 1]) \in Seq(FrameChars(h[k + 1])) /\ Len(Frame(h[k + 1])) = 11
    BY FrameShape
  <2>2. FrameChars(h[k + 1]) \subseteq HistoryChars(S)
    BY <1>2 DEF FrameChars, HistoryChars
  <2> QED
    BY <2>1, <2>2, SeqMonotonic
<1>5. /\ FramesTo(h, k) \o Frame(h[k + 1]) \in Seq(HistoryChars(S))
      /\ Len(FramesTo(h, k) \o Frame(h[k + 1])) = 11 * k + 11
      /\ \A i \in 1 .. 11 * k + 11 : (FramesTo(h, k) \o Frame(h[k + 1]))[i] =
            IF i <= 11 * k THEN FramesTo(h, k)[i] ELSE Frame(h[k + 1])[i - 11 * k]
  BY <1>3, <1>4, ConcatProperties
<1>6. DOMAIN (FramesTo(h, k) \o Frame(h[k + 1])) = 1 .. 11 * (k + 1)
  BY <1>1, <1>5, LenProperties
<1>7. \A i \in 1 .. 11 * (k + 1) : FrameByte(h, i) = (FramesTo(h, k) \o Frame(h[k + 1]))[i]
  <2> SUFFICES ASSUME NEW i \in 1 .. 11 * (k + 1)
               PROVE FrameByte(h, i) = (FramesTo(h, k) \o Frame(h[k + 1]))[i]
    OBVIOUS
  <2>1. CASE i <= 11 * k
    BY <1>1, <1>5, <2>1 DEF FramesTo
  <2>2. CASE i > 11 * k
    <3>1. ((i - 1) \div 11) + 1 = k + 1 /\ ((i - 1) % 11) + 1 = i - 11 * k
      BY <1>1, <2>2
    <3> QED
      BY <1>1, <1>5, <2>2, <3>1 DEF FrameByte
  <2> QED
    BY <2>1, <2>2
<1>8. FramesTo(h, k) \o Frame(h[k + 1]) =
        [i \in 1 .. 11 * (k + 1) |-> (FramesTo(h, k) \o Frame(h[k + 1]))[i]]
  <2>1. FramesTo(h, k) \o Frame(h[k + 1]) \in [1 .. 11 * (k + 1) -> HistoryChars(S)]
    BY <1>1, <1>5, LenProperties
  <2> QED
    BY <2>1
<1> QED
  BY <1>7, <1>8 DEF FramesTo

THEOREM FramesForm ==
    ASSUME NEW S, NEW h \in Seq(S)
    PROVE Frames(h) = FramesTo(h, Len(h))
<1> DEFINE n == Len(h)
           Def(v, i) == v \o Frame(h[i])
           F == CHOOSE g : g = [i \in 0..n |-> IF i = 0 THEN <<>> ELSE Def(g[i - 1], i)]
<1>1. n \in Nat
  BY LenProperties
<1>2. Frames(h) = F[n]
  BY DEF Frames
<1>3. F = [i \in 0..n |-> IF i = 0 THEN <<>> ELSE Def(F[i - 1], i)]
  <2> HIDE DEF F, Def, n
  <2> QED
    BY ONLY <1>1, GenFramesDef DEF F
<1> HIDE DEF F
<1> DEFINE P(k) == k \in 0..n => F[k] = FramesTo(h, k)
<1>4. P(0)
  <2>1. FramesTo(h, 0) = <<>>
    BY DEF FramesTo
  <2> QED
    BY <1>3, <2>1
<1>5. \A k \in Nat : P(k) => P(k + 1)
  <2> SUFFICES ASSUME NEW k \in Nat, P(k), k + 1 \in 0..n PROVE F[k + 1] = FramesTo(h, k + 1)
    OBVIOUS
  <2>1. F[k + 1] = F[k] \o Frame(h[k + 1])
    <3>1. k + 1 \in 0..n /\ k + 1 # 0 /\ (k + 1) - 1 = k
      OBVIOUS
    <3> QED
      BY <1>3, <3>1
  <2>2. F[k] = FramesTo(h, k)
    <3>1. k \in 0..n
      BY <1>1
    <3> QED
      BY <3>1
  <2>3. FramesTo(h, k + 1) = FramesTo(h, k) \o Frame(h[k + 1])
    <3>1. k \in 0..Len(h) - 1
      BY <1>1
    <3> QED
      BY <3>1, FramesStep
  <2> QED
    BY <2>1, <2>2, <2>3
<1>6. \A k \in Nat : P(k)
  <2> HIDE DEF P
  <2> QED
    BY <1>4, <1>5, NatInduction
<1> QED
  <2>1. n \in 0..n
    BY <1>1
  <2> QED
    BY <1>2, <1>6, <2>1

\* The first n bytes of h's frames.
FramePrefix(h, n) == [i \in 1..n |-> FrameByte(h, i)]

\* What the parser reports for the first n bytes of h's frames.
ParsedPrefix(h, n) ==
    Result(SubSeq(h, 1, n \div 11), IF n % 11 = 0 THEN "ok" ELSE "torn",
           IF n % 11 = 0 THEN n ELSE 11 * (n \div 11))

THEOREM FramePrefixShape ==
    ASSUME NEW S, NEW h \in Seq(S), NEW n \in 0..11 * Len(h)
    PROVE /\ FramePrefix(h, n) \in Seq(HistoryChars(S)) /\ Len(FramePrefix(h, n)) = n
          /\ \A i \in 1..n : FramePrefix(h, n)[i] = FrameByte(h, i)
<1>1. Len(h) \in Nat /\ n \in Nat
  BY LenProperties
<1>2. \A i \in 1..n : FrameByte(h, i) \in HistoryChars(S)
  BY <1>1, FrameBytes
<1>3. FramePrefix(h, n) \in [1..n -> HistoryChars(S)] /\ DOMAIN FramePrefix(h, n) = 1..n
  BY <1>2 DEF FramePrefix
<1> QED
  BY <1>1, <1>3, SeqDef, LenProperties DEF FramePrefix

THEOREM FrameNLAt ==
    ASSUME NEW p, p # NL, NEW r \in 1..11
    PROVE Frame(p)[r] = NL <=> r = 11
<1>1. NL \notin Hex /\ NL # " "
  BY NLFacts
<1> QED
  BY <1>1, FrameShape

THEOREM ByteAt ==
    ASSUME NEW S, NEW h \in Seq(S), NEW j \in 1..Len(h), NEW r \in 1..11, NEW i, i = 11 * (j - 1) + r
    PROVE FrameByte(h, i) = Frame(h[j])[r]
<1>1. Len(h) \in Nat
  BY LenProperties
<1>2. 11 * (j - 1) <= i - 1 /\ i - 1 < 11 * j /\ i - 1 - 11 * (j - 1) = r - 1
  BY <1>1
<1>3. ((i - 1) \div 11) + 1 = (j - 1) + 1 /\ ((i - 1) % 11) + 1 = i - 11 * (j - 1)
  <2>1. j - 1 \in Nat /\ i > 11 * (j - 1) /\ i <= 11 * (j - 1) + 11 /\ i \in Int
    BY <1>1
  <2> QED
    BY <2>1
<1>4. (j - 1) + 1 = j /\ i - 11 * (j - 1) = r
  BY <1>1
<1>5. ((i - 1) \div 11) + 1 = j /\ ((i - 1) % 11) + 1 = r
  BY <1>3, <1>4
<1> QED
  BY <1>5 DEF FrameByte

THEOREM LineAt ==
    ASSUME NEW S, NEW h \in Seq(S), NEW n \in 0..11 * Len(h), NEW j \in 1..Len(h), 11 * j <= n
    PROVE SubSeq(FramePrefix(h, n), 11 * (j - 1) + 1, 11 * (j - 1) + 10) = Line(h[j])
<1> DEFINE B == FramePrefix(h, n)
           k == 11 * (j - 1) + 1
<1>1. Len(h) \in Nat /\ n \in Nat /\ B \in Seq(HistoryChars(S)) /\ Len(B) = n /\
      \A i \in 1..n : B[i] = FrameByte(h, i)
  BY FramePrefixShape, LenProperties
<1>2. \A r \in 1..11 : B[k + r - 1] = Frame(h[j])[r]
  <2> SUFFICES ASSUME NEW r \in 1..11 PROVE B[k + r - 1] = Frame(h[j])[r]
    OBVIOUS
  <2>1. k + r - 1 \in 1..n /\ k + r - 1 = 11 * (j - 1) + r
    BY <1>1
  <2>2. FrameByte(h, k + r - 1) = Frame(h[j])[r]
    BY <2>1, ByteAt
  <2> QED
    BY <1>1, <2>1, <2>2
<1>3. \A i \in k .. k + 9 : B[i] \in HistoryChars(S)
  BY <1>1, ElementOfSeq
<1>4. SubSeq(B, k, k + 9) \in Seq(HistoryChars(S)) /\ Len(SubSeq(B, k, k + 9)) = 10 /\
      \A i \in 1..10 : SubSeq(B, k, k + 9)[i] = B[k + i - 1]
  BY <1>1, <1>3, SubSeqProperties
<1>5. Line(h[j]) \in Seq(FrameChars(h[j])) /\ Len(Line(h[j])) = 10 /\
      \A i \in 1..10 : Line(h[j])[i] = Frame(h[j])[i]
  BY FrameShape
<1>6. DOMAIN SubSeq(B, k, k + 9) = 1..10 /\ DOMAIN Line(h[j]) = 1..10
  BY <1>4, <1>5, LenProperties
<1> QED
  BY <1>2, <1>4, <1>5, <1>6

THEOREM PBodyTorn ==
    ASSUME NEW g, NEW bytes, NEW k, NEW acceptTorn, ~(k > Len(bytes)),
           {i \in k..Len(bytes) : bytes[i] = NL} = {},
           ~(k = 1 /\ ~ChecksumStart(SubSeq(bytes, k, Len(bytes))))
    PROVE PBody(g, bytes, k, acceptTorn) = Result(<<>>, "torn", k - 1)
  BY Zenon DEF PBody

THEOREM PBodyRecord ==
    ASSUME NEW g, NEW bytes, NEW k, NEW acceptTorn, NEW e, NEW line, ~(k > Len(bytes)),
           {i \in k..Len(bytes) : bytes[i] = NL} # {},
           (CHOOSE i \in {i \in k..Len(bytes) : bytes[i] = NL} :
                \A j \in {i \in k..Len(bytes) : bytes[i] = NL} : i <= j) = e,
           SubSeq(bytes, k, e - 1) = line,
           ~(k = 1 /\ ~ChecksumStart(line)), ChecksumOK(line, acceptTorn)
    PROVE PBody(g, bytes, k, acceptTorn) =
        Result(<<PayloadOf(line)>> \o g[e + 1].records, g[e + 1].status, g[e + 1].cut)
  BY Zenon DEF PBody

\* The parser's position just before the j-th frame.
FrameStart(j) == 11 * (j - 1) + 1

THEOREM ParsePrefix ==
    ASSUME NEW h \in Seq(Payloads), NL \notin Payloads, NEW n \in 0..11 * Len(h), NEW acceptTorn
    PROVE Lines(FramePrefix(h, n), 1, <<>>, acceptTorn) = ParsedPrefix(h, n)
<1> DEFINE B == FramePrefix(h, n)
           m == n \div 11
           st == IF n % 11 = 0 THEN "ok" ELSE "torn"
           ct == IF n % 11 = 0 THEN n ELSE 11 * m
           P == ParseFcn(B, 1, acceptTorn)
<1>1. Len(h) \in Nat /\ n \in Nat /\ m \in Nat /\ m <= Len(h) /\ 11 * m <= n /\ n < 11 * m + 11
  BY LenProperties
<1>2. B \in Seq(HistoryChars(Payloads)) /\ Len(B) = n /\ \A i \in 1..n : B[i] = FrameByte(h, i)
  BY FramePrefixShape
<1>3. \A k \in 1..n + 1 : P[k] = PBody(P, B, k, acceptTorn)
  BY <1>1, <1>2, ParseRec
<1>4. \A j \in 1..Len(h) : h[j] \in Payloads /\ h[j] # NL
  BY ElementOfSeq
<1>4a. (n % 11 = 0 <=> n = 11 * m) /\ st = (IF n = 11 * m THEN "ok" ELSE "torn") /\
       ct = (IF n = 11 * m THEN n ELSE 11 * m)
  BY <1>1
<1> HIDE DEF B, m, P, st, ct
<1> DEFINE Claim(j) == P[11 * j + 1] = Result(SubSeq(h, j + 1, m), st, ct)
<1>5. Claim(m)
  <2>1. CASE n = 11 * m
    <3>1. 11 * m + 1 = n + 1 /\ 11 * m + 1 > Len(B) /\ 11 * m + 1 \in 1..n + 1
      BY <1>1, <1>2, <2>1
    <3>2. P[11 * m + 1] = Result(<<>>, "ok", Len(B))
      BY <1>3, <3>1 DEF PBody
    <3>3. SubSeq(h, m + 1, m) = <<>>
      BY <1>1, SubSeqEmpty
    <3> QED
      BY <1>2, <1>4a, <2>1, <3>2, <3>3
  <2>2. CASE n # 11 * m
    <3> DEFINE k == 11 * m + 1
    <3>1. k \in 1..n /\ m + 1 \in 1..Len(h)
      BY <1>1, <2>2
    <3>2. \A i \in k..n : B[i] # NL
      <4> SUFFICES ASSUME NEW i \in k..n PROVE B[i] # NL
        OBVIOUS
      <4>1. i - 11 * m \in 1..10 /\ i \in 1..n
        BY <1>1, <2>2, <3>1
      <4>2. B[i] = Frame(h[m + 1])[i - 11 * m]
        <5>1. i = 11 * ((m + 1) - 1) + (i - 11 * m)
          BY <1>1
        <5>2. FrameByte(h, i) = Frame(h[m + 1])[i - 11 * m]
          BY <3>1, <4>1, <5>1, ByteAt
        <5> QED
          BY <1>2, <4>1, <5>2
      <4>3. h[m + 1] # NL
        BY <1>4, <3>1
      <4> QED
        BY <4>1, <4>2, <4>3, FrameNLAt
    <3>3. {i \in k..Len(B) : B[i] = NL} = {}
      BY <1>2, <3>2
    <3>4. k = 1 => SubSeq(B, k, Len(B)) # <<>> /\ SubSeq(B, k, Len(B))[1] \in Hex
      <4> SUFFICES ASSUME k = 1 PROVE SubSeq(B, k, Len(B)) # <<>> /\ SubSeq(B, k, Len(B))[1] \in Hex
        OBVIOUS
      <4>1. \A i \in k..n : B[i] \in HistoryChars(Payloads)
        BY <1>2, <3>1, ElementOfSeq
      <4>2. Len(SubSeq(B, k, n)) = n - k + 1 /\ SubSeq(B, k, n)[1] = B[k]
        <5>1. k \in Int /\ n \in Int /\ k <= n /\ 1 \in 1 .. n - k + 1 /\ k + 1 - 1 = k
          BY <1>1, <3>1
        <5> QED
          BY <4>1, <5>1, SubSeqProperties
      <4>3. B[1] = Frame(h[1])[1]
        <5>1. 1 \in 1..Len(h) /\ 1 = 11 * (1 - 1) + 1 /\ 1 \in 1..n
          BY <1>1, <3>1
        <5>2. FrameByte(h, 1) = Frame(h[1])[1]
          BY <5>1, ByteAt
        <5> QED
          BY <1>2, <5>1, <5>2
      <4>4. Frame(h[1])[1] \in Hex
        BY FrameShape
      <4>5. SubSeq(B, k, n) # <<>>
        BY <3>1, <4>2
      <4> QED
        BY <1>2, <4>2, <4>3, <4>4, <4>5
    <3>5. P[k] = Result(<<>>, "torn", k - 1)
      <4>1. k <= Len(B) /\ k \in 1..n + 1
        BY <1>2, <3>1
      <4>2. P[k] = PBody(P, B, k, acceptTorn)
        BY <1>3, <4>1
      <4>3. PBody(P, B, k, acceptTorn) = Result(<<>>, "torn", k - 1)
        <5>1. ~(k > Len(B))
          BY <1>1, <1>2, <4>1
        <5>2. ~(k = 1 /\ ~ChecksumStart(SubSeq(B, k, Len(B))))
          BY <3>4, Zenon DEF ChecksumStart
        <5> QED
          BY <3>3, <5>1, <5>2, PBodyTorn, Zenon
      <4> QED
        BY <4>2, <4>3
    <3>6. SubSeq(h, m + 1, m) = <<>>
      BY <1>1, SubSeqEmpty
    <3>7. st = "torn" /\ ct = 11 * m /\ k - 1 = 11 * m
      BY <1>1, <1>4a, <2>2
    <3> QED
      BY <3>5, <3>6, <3>7
  <2> QED
    BY <2>1, <2>2
<1>6. \A j \in 1..m : Claim(j) => Claim(j - 1)
  <2> SUFFICES ASSUME NEW j \in 1..m, Claim(j) PROVE Claim(j - 1)
    OBVIOUS
  <2> DEFINE k == 11 * (j - 1) + 1
             ends == {i \in k..Len(B) : B[i] = NL}
  <2>1. j \in 1..Len(h) /\ 11 * j <= n /\ k + 10 = 11 * j /\ k \in 1..n
    BY <1>1
  <2>2. \A r \in 1..11 : B[k + r - 1] = Frame(h[j])[r]
    <3> SUFFICES ASSUME NEW r \in 1..11 PROVE B[k + r - 1] = Frame(h[j])[r]
      OBVIOUS
    <3>1. k + r - 1 \in 1..n
      BY <2>1
    <3> QED
      BY <1>2, <2>1, <3>1, ByteAt
  <2>3. h[j] \in Payloads /\ h[j] # NL
    BY <1>4, <2>1
  <2>4. k + 10 \in ends /\ \A i \in ends : k + 10 <= i
    <3>1. B[k + 10] = NL
      BY <2>2, <2>3, FrameNLAt
    <3>2. \A i \in k..k + 9 : B[i] # NL
      <4> SUFFICES ASSUME NEW i \in k..k + 9 PROVE B[i] # NL
        OBVIOUS
      <4>1. i - k + 1 \in 1..10 /\ i = k + (i - k + 1) - 1
        OBVIOUS
      <4> QED
        BY <2>2, <2>3, <4>1, FrameNLAt
    <3> QED
      BY <1>2, <2>1, <3>1, <3>2
  <2>5. (CHOOSE i \in ends : \A jj \in ends : i <= jj) = k + 10
    <3>1. \E i \in ends : \A jj \in ends : i <= jj
      BY <2>4
    <3>2. \A i \in ends : (\A jj \in ends : i <= jj) => i = k + 10
      BY <2>4
    <3> HIDE DEF ends
    <3> QED
      BY <3>1, <3>2
  <2>6. SubSeq(B, k, k + 10 - 1) = Line(h[j])
    <3>1. k + 10 - 1 = 11 * (j - 1) + 10
      OBVIOUS
    <3>2. SubSeq(FramePrefix(h, n), 11 * (j - 1) + 1, 11 * (j - 1) + 10) = Line(h[j])
      BY <2>1, LineAt
    <3> QED
      BY <3>1, <3>2 DEF B
  <2>7. Line(h[j]) # <<>> /\ Line(h[j])[1] \in Hex /\ Line(h[j])[10] = h[j]
    <3>1. Len(Line(h[j])) = 10 /\ Line(h[j])[1] = Frame(h[j])[1] /\ Frame(h[j])[1] \in Hex /\
          Line(h[j])[10] = Frame(h[j])[10] /\ Frame(h[j])[10] = h[j]
      BY FrameShape
    <3> QED
      BY <3>1
  <2>8. ChecksumOK(Line(h[j]), acceptTorn)
    BY <2>3 DEF ChecksumOK
  <2>9. P[k] = Result(<<h[j]>> \o P[k + 11].records, P[k + 11].status, P[k + 11].cut)
    <3>1. k <= Len(B) /\ ends # {} /\ k \in 1..n + 1
      BY <1>2, <2>1, <2>4
    <3>2. P[k] = PBody(P, B, k, acceptTorn)
      BY <1>3, <3>1
    <3>3. k + 10 + 1 = k + 11 /\ k + 10 - 1 = k + 9
      OBVIOUS
    <3>4. SubSeq(B, k, k + 9) = Line(h[j])
      BY <2>6, <3>3
    <3>5. PBody(P, B, k, acceptTorn) =
            Result(<<PayloadOf(Line(h[j]))>> \o P[k + 11].records, P[k + 11].status, P[k + 11].cut)
      <4>1. ~(k > Len(B)) /\ ~(k = 1 /\ ~ChecksumStart(Line(h[j]))) /\ SubSeq(B, k, (k + 10) - 1) = Line(h[j])
        BY <1>1, <1>2, <2>7, <3>1, <3>3, <3>4 DEF ChecksumStart
      <4>2. (CHOOSE i \in {i \in k..Len(B) : B[i] = NL} : \A jj \in {i \in k..Len(B) : B[i] = NL} : i <= jj)
              = k + 10
        BY <2>5
      <4>3. P[(k + 10) + 1] = P[k + 11]
        OBVIOUS
      <4>4. PBody(P, B, k, acceptTorn) =
              Result(<<PayloadOf(Line(h[j]))>> \o P[(k + 10) + 1].records, P[(k + 10) + 1].status,
                     P[(k + 10) + 1].cut)
        BY <2>8, <3>1, <4>1, <4>2, PBodyRecord, Zenon
      <4> QED
        BY <4>3, <4>4
    <3>6. PayloadOf(Line(h[j])) = h[j]
      BY <2>7 DEF PayloadOf
    <3> QED
      BY <3>2, <3>5, <3>6
  <2>10. k + 11 = 11 * j + 1 /\ k = 11 * (j - 1) + 1
    OBVIOUS
  <2>11. <<h[j]>> \o SubSeq(h, j + 1, m) = SubSeq(h, j, m)
    <3>1. j \in 1..Len(h) /\ m \in j..Len(h)
      BY <1>1, <2>1
    <3> QED
      BY <3>1, SubSeqRecursive
  <2> QED
    BY <2>9, <2>10, <2>11 DEF Result
<1>7. Claim(0)
  <2> HIDE DEF Claim
  <2> QED
    BY ONLY <1>1, <1>5, <1>6, DownwardNatInduction, IsaM("blast")
<1>8. CASE n = 0
  <2>1. Len(B) = 0 /\ 1 > Len(B)
    BY <1>2, <1>8
  <2>2. SubSeq(h, 1, 0) = <<>>
    BY SubSeqEmpty
  <2>3. Lines(B, 1, <<>>, acceptTorn) = Result(<<>>, "ok", 0)
    BY <1>8, <2>1, LinesUnfold
  <2> QED
    BY <1>8, <2>2, <2>3 DEF ParsedPrefix, B
<1>9. CASE n # 0
  <2>1. ~(1 > Len(B))
    BY <1>1, <1>2, <1>9
  <2>2. P[1] = Result(SubSeq(h, 1, m), st, ct)
    BY <1>7
  <2>3. SubSeq(h, 1, m) \in Seq(Payloads)
    <3>1. \A i \in 1..m : h[i] \in Payloads
      BY <1>1, ElementOfSeq
    <3> QED
      BY <1>1, <3>1, SubSeqProperties
  <2>4. <<>> \o SubSeq(h, 1, m) = SubSeq(h, 1, m)
    BY <2>3, ConcatEmptySeq
  <2>5. Lines(B, 1, <<>>, acceptTorn) = Result(<<>> \o P[1].records, P[1].status, P[1].cut)
    BY <2>1, LinesUnfold DEF P
  <2> QED
    BY <1>4a, <2>2, <2>4, <2>5 DEF ParsedPrefix, B, m, st, ct, Result
<1> QED
  BY <1>8, <1>9

THEOREM FramesPrefixes ==
    ASSUME NEW S, NEW h \in Seq(S), NEW n \in 0..11 * Len(h)
    PROVE /\ Frames(h) = FramePrefix(h, 11 * Len(h))
          /\ Len(Frames(h)) = 11 * Len(h)
          /\ (IF n = 0 THEN <<>> ELSE SubSeq(Frames(h), 1, n)) = FramePrefix(h, n)
<1>1. Len(h) \in Nat /\ n \in Nat
  BY LenProperties
<1>2. Frames(h) = FramePrefix(h, 11 * Len(h))
  BY FramesForm DEF FramesTo, FramePrefix
<1>3. FramePrefix(h, 11 * Len(h)) \in Seq(HistoryChars(S)) /\ Len(FramePrefix(h, 11 * Len(h))) = 11 * Len(h) /\
      \A i \in 1..11 * Len(h) : FramePrefix(h, 11 * Len(h))[i] = FrameByte(h, i)
  BY <1>1, FramePrefixShape
<1>4. FramePrefix(h, n) \in Seq(HistoryChars(S)) /\ Len(FramePrefix(h, n)) = n /\
      \A i \in 1..n : FramePrefix(h, n)[i] = FrameByte(h, i)
  BY FramePrefixShape
<1>5. CASE n = 0
  <2>1. FramePrefix(h, n) = <<>>
    BY <1>5 DEF FramePrefix
  <2> QED
    BY <1>2, <1>3, <1>5, <2>1
<1>6. CASE n # 0
  <2> DEFINE F == FramePrefix(h, 11 * Len(h))
  <2>1. \A i \in 1..n : F[i] \in HistoryChars(S)
    BY <1>1, <1>3, ElementOfSeq
  <2>2. SubSeq(F, 1, n) \in Seq(HistoryChars(S)) /\ Len(SubSeq(F, 1, n)) = n /\
        \A i \in 1..n : SubSeq(F, 1, n)[i] = F[i]
    BY <1>1, <1>6, <2>1, SubSeqProperties
  <2>3. DOMAIN SubSeq(F, 1, n) = 1..n /\ DOMAIN FramePrefix(h, n) = 1..n
    BY <1>4, <2>2, LenProperties
  <2>4. SubSeq(F, 1, n) = FramePrefix(h, n)
    BY <1>1, <1>3, <1>4, <2>2, <2>3
  <2> QED
    BY <1>2, <1>3, <1>6, <2>4
<1> QED
  BY <1>5, <1>6

\* What reading a file over the first n bytes of h's frames reports.
ReadPrefix(h, n, data) ==
    Result(SubSeq(h, 1, n \div 11),
           IF n % 11 = 0 /\ ~(data.tail /\ data.limit # 0) THEN "ok" ELSE "torn",
           IF n % 11 = 0 THEN n ELSE 11 * (n \div 11))

THEOREM ReadDataPrefix ==
    ASSUME NEW h \in Seq(Payloads), NL \notin Payloads, NEW n \in 0..11 * Len(h), NEW data,
           data.kind \notin {"absent", "none"}, data.value = FramePrefix(h, n), data.tail \in BOOLEAN
    PROVE ReadData(data, FALSE) = ReadPrefix(h, n, data)
<1>0. n \in Nat
  BY LenProperties
<1>1. Lines(data.value, 1, <<>>, FALSE) = ParsedPrefix(h, n)
  BY ParsePrefix
<1>2. /\ ParsedPrefix(h, n).status = (IF n % 11 = 0 THEN "ok" ELSE "torn")
      /\ ParsedPrefix(h, n).records = SubSeq(h, 1, n \div 11)
      /\ ParsedPrefix(h, n).cut = (IF n % 11 = 0 THEN n ELSE 11 * (n \div 11))
  BY <1>0 DEF ParsedPrefix, Result
<1>3. ReadData(data, FALSE) =
        IF ParsedPrefix(h, n).status # "ok" \/ ~data.tail \/ data.limit = 0 THEN ParsedPrefix(h, n)
        ELSE Result(ParsedPrefix(h, n).records, "torn", ParsedPrefix(h, n).cut)
  BY <1>1 DEF ReadData
<1>4. CASE n % 11 # 0
  BY <1>0, <1>2, <1>3, <1>4 DEF ReadPrefix, ParsedPrefix
<1>5. CASE n % 11 = 0 /\ (~data.tail \/ data.limit = 0)
  BY <1>0, <1>2, <1>3, <1>5 DEF ReadPrefix, ParsedPrefix
<1>6. CASE n % 11 = 0 /\ data.tail /\ data.limit # 0
  BY <1>0, <1>2, <1>3, <1>6 DEF ReadPrefix
<1> QED
  BY <1>4, <1>5, <1>6


\* Each whole frame of a frame prefix is the frame of its record.
THEOREM FrameAt ==
    ASSUME NEW S, NEW h \in Seq(S), NEW n \in 0..11 * Len(h), NEW j \in 1..Len(h), 11 * j <= n
    PROVE SubSeq(FramePrefix(h, n), 11 * (j - 1) + 1, 11 * j) = Frame(h[j])
<1> DEFINE B == FramePrefix(h, n)
           k == 11 * (j - 1) + 1
<1>1. Len(h) \in Nat /\ n \in Nat /\ B \in Seq(HistoryChars(S)) /\ Len(B) = n /\
      \A i \in 1..n : B[i] = FrameByte(h, i)
  BY FramePrefixShape, LenProperties
<1>2. \A r \in 1..11 : B[k + r - 1] = Frame(h[j])[r]
  <2> SUFFICES ASSUME NEW r \in 1..11 PROVE B[k + r - 1] = Frame(h[j])[r]
    OBVIOUS
  <2>1. k + r - 1 \in 1..n /\ k + r - 1 = 11 * (j - 1) + r
    BY <1>1
  <2>2. FrameByte(h, k + r - 1) = Frame(h[j])[r]
    BY <2>1, ByteAt
  <2> QED
    BY <1>1, <2>1, <2>2
<1>3. \A i \in k .. k + 10 : B[i] \in HistoryChars(S)
  BY <1>1, ElementOfSeq
<1>4. SubSeq(B, k, k + 10) \in Seq(HistoryChars(S)) /\ Len(SubSeq(B, k, k + 10)) = 11 /\
      \A i \in 1..11 : SubSeq(B, k, k + 10)[i] = B[k + i - 1]
  BY <1>1, <1>3, SubSeqProperties
<1>5. Frame(h[j]) \in Seq(FrameChars(h[j])) /\ Len(Frame(h[j])) = 11
  BY FrameShape
<1>6. DOMAIN SubSeq(B, k, k + 10) = 1..11 /\ DOMAIN Frame(h[j]) = 1..11 /\ k + 10 = 11 * j
  BY <1>1, <1>4, <1>5, LenProperties
<1> QED
  BY <1>2, <1>4, <1>5, <1>6

\* A frame prefix holds a line terminator at the end of each whole frame.
THEOREM NLAtFrameEnd ==
    ASSUME NEW S, NEW h \in Seq(S), NEW n \in 0..11 * Len(h), NEW j \in 1..Len(h), 11 * j <= n
    PROVE FramePrefix(h, n)[11 * j] = NL
<1>1. Len(h) \in Nat /\ \A i \in 1..n : FramePrefix(h, n)[i] = FrameByte(h, i)
  BY FramePrefixShape, LenProperties
<1>2. 11 * j \in 1..n /\ 11 * j = 11 * (j - 1) + 11
  BY <1>1
<1>3. FrameByte(h, 11 * j) = Frame(h[j])[11]
  BY <1>2, ByteAt
<1>4. Frame(h[j])[11] = NL
  BY FrameShape
<1> QED
  BY <1>1, <1>2, <1>3, <1>4

\* Whole frames have no torn final line: past any k frames either a frame's terminator comes
\* before the end, or what remains is exactly the next frame.
THEOREM WholeFramesNotTorn ==
    ASSUME NEW h \in Seq(Payloads), NEW m \in 0..Len(h), NEW k \in 0..m
    PROVE ~TornAfter(FramePrefix(h, 11 * m), k)
<1> DEFINE v == FramePrefix(h, 11 * m)
<1>1. Len(h) \in Nat /\ m \in Nat /\ k \in Nat /\ 11 * m \in 0..11 * Len(h) /\ Len(v) = 11 * m
  <2>1. Len(h) \in Nat /\ m \in Nat /\ k \in Nat /\ 11 * m \in 0..11 * Len(h)
    BY LenProperties
  <2> QED
    BY <2>1, FramePrefixShape
<1> SUFFICES ASSUME TornAfter(v, k) PROVE FALSE
  OBVIOUS
<1>2. /\ 11 * k < Len(v)
      /\ \A i \in (11 * k + 1)..(Len(v) - 1) : v[i] # NL
      /\ \A p \in Payloads : SubSeq(v, 11 * k + 1, Len(v)) # Frame(p)
  <2>1. /\ 11 * k < Len(v)
        /\ \A i \in (11 * k + 1)..(Len(v) - 1) : v[i] # "\n"
        /\ \A p \in Payloads : SubSeq(v, 11 * k + 1, Len(v)) # Frame(p)
    BY Zenon DEF TornAfter
  <2> QED
    BY <2>1, Zenon DEF NL
<1>3. k < m
  BY <1>1, <1>2
<1>4. CASE m - k >= 2
  <2>1. k + 1 \in 1..Len(h) /\ 11 * (k + 1) <= 11 * m
    BY <1>1, <1>3
  <2>2. v[11 * (k + 1)] = NL
    BY <1>1, <2>1, NLAtFrameEnd
  <2>3. 11 * (k + 1) \in (11 * k + 1)..(Len(v) - 1)
    BY <1>1, <1>4
  <2> QED
    BY <1>2, <2>2, <2>3
<1>5. CASE m - k = 1
  <2>1. /\ k + 1 \in 1..Len(h) /\ 11 * (k + 1) <= 11 * m
        /\ 11 * ((k + 1) - 1) + 1 = 11 * k + 1 /\ 11 * (k + 1) = Len(v)
    BY <1>1, <1>3, <1>5
  <2>2. SubSeq(v, 11 * ((k + 1) - 1) + 1, 11 * (k + 1)) = Frame(h[k + 1])
    BY <1>1, <2>1, FrameAt
  <2>3. h[k + 1] \in Payloads
    BY <1>1, <2>1, ElementOfSeq
  <2> QED
    BY <1>2, <2>1, <2>2, <2>3
<1> QED
  BY <1>1, <1>3, <1>4, <1>5

=============================================================================
