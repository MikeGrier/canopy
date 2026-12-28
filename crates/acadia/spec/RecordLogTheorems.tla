\* Copyright (c) Michael Grier.
------------------------- MODULE RecordLogTheorems ------------------------
(***************************************************************************)
(* Universal record framing and crash-prefix proof obligations.          *)
(***************************************************************************)
EXTENDS RecordLog, SequenceTheorems, TLAPS

THEOREM ChecksumLength == \A p : Len(Checksum(p)) = 8
<1> SUFFICES ASSUME NEW p PROVE Len(Checksum(p)) = 8
  OBVIOUS
<1>a. CASE p = "A"
  BY <1>a DEF Checksum
<1>b. CASE p = "B"
  BY <1>b DEF Checksum
<1>c. CASE p = "C"
  BY <1>c DEF Checksum
<1>d. CASE p \notin {"A", "B", "C"}
  BY <1>d DEF Checksum
<1> QED
  BY <1>a, <1>b, <1>c, <1>d

THEOREM AbstractTail ==
    ASSUME NEW node, node.kind = "file", node.tail, node.limit > 0,
           Lines(node.value, 1, <<>>, FALSE).status = "ok"
    PROVE ReadData(node, FALSE).status = "torn"
  BY DEF ReadData, Result

\* Without the checksum fault, a read rejects lines that fail their checksum.
THEOREM ReadWithoutChecksumFault ==
    Fault # "checksum-accepts-torn" => \A node : Read(node) = ReadData(node, FALSE)
  BY DEF Read

=============================================================================
