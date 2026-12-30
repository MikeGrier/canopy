\* Copyright (c) Michael Grier.
---------------------- MODULE MemFsCrashOutcomes -------------------------
(***************************************************************************)
(* The finite resolutions a MemFs crash may select. Names select old/live; *)
(* data selects the synced value, live value, append prefix, zeros or none. *)
(***************************************************************************)
EXTENDS Naturals, Sequences

NoData == "none"
Choices == {"lose", "keep", "prefix", "zeros", "nothing"}
PathChoices(current) == IF current.kind = "file" THEN Choices ELSE {"lose", "keep"}

Name(choice, current, old) ==
    IF choice = "keep" THEN current
    ELSE IF choice = "lose" THEN old
    ELSE IF current.kind = "file" THEN current ELSE old

StartsWith(prefix, value) ==
    Len(prefix) <= Len(value) /\ (Len(prefix) = 0 \/ SubSeq(value, 1, Len(prefix)) = prefix)

ByteLength(value) == IF Len(value) = 1 THEN 1 ELSE Len(value) \div 2

\* Halving keeps the recursion depth at log2(n), so a large extension cannot overflow TLC's stack.
RECURSIVE OutcomeZeros(_)
OutcomeZeros(n) ==
    IF n = 0 THEN ""
    ELSE LET half == OutcomeZeros(n \div 2)
         IN half \o half \o (IF n % 2 = 1 THEN "00" ELSE "")

Data(choice, current, old, pending, values) ==
    LET live == IF current = NoData THEN "" ELSE current
        synced == IF old = NoData THEN "" ELSE old
        empty == IF "" \in values THEN "" ELSE NoData
        prefixes == {SubSeq(live, 1, n) : n \in {i \in 0..Len(live) :
                         i = 0 \/ i = Len(live) \/ i % 2 = 0}}
        zeros == IF pending = "append" /\ StartsWith(synced, live)
                 THEN {synced \o OutcomeZeros(n) : n \in 0..ByteLength(live) - ByteLength(synced)}
                 ELSE {OutcomeZeros(n) : n \in 0..ByteLength(live)}
    IN (IF current = old /\ current # NoData THEN {current} ELSE CASE choice = "keep" -> {current}
         [] choice = "lose" -> {IF old = NoData THEN empty ELSE old}
         [] choice = "prefix" -> IF pending = "append" /\ StartsWith(synced, live)
                                  THEN {value \in prefixes : StartsWith(synced, value)} \cup
                                       (IF synced = "" THEN {empty} ELSE {})
                                  ELSE {}
         [] choice = "zeros" -> zeros \cup (IF "" \in zeros THEN {empty} ELSE {})
         [] choice = "nothing" -> IF pending = "append" /\ synced # "" THEN {} ELSE {empty})
          \cap (values \cup {NoData})

=============================================================================
