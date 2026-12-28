\* Copyright (c) Michael Grier.
------------------------ MODULE RecordLogFramingProof ------------------------
(***************************************************************************)
(* Finite framing and checksum facts for the exact recursive record parser. *)
(***************************************************************************)
EXTENDS RecordLog

VARIABLE step

FramingPayloads == {"A", "B"}
FramingInputs == (UNION {Prefixes(Frame(p)) : p \in FramingPayloads}) \cup
    {ZeroFrame, LegacyFrame, Frame("A") \o ZeroFrame, Frame("A") \o SubSeq(Frame("B"), 1, 5),
     ZeroFrame \o Frame("B")}
FramingNodes == {Vfs!File(Vfs!Known(bytes)) : bytes \in FramingInputs} \cup
    {Vfs!File(Vfs!TornData(<<>>, 1)), Vfs!File(Vfs!TornData(Frame("A"), 1))}
At(node) == [p \in LogPaths |-> node]

\* Audience: internal. Complete, partial, final-invalid and middle-invalid framing are distinct.
FramingLemma ==
    /\ step \in {0, 1}
    /\ \A p \in FramingPayloads :
        /\ ChecksumOK(Line(p), FALSE)
        /\ Lines(Frame(p), 1, <<>>, FALSE) = Result(<<p>>, "ok", Len(Frame(p)))
        /\ \A n \in 1..Len(Frame(p)) - 1 :
            Lines(SubSeq(Frame(p), 1, n), 1, <<>>, FALSE) = Result(<<>>, "torn", 0)
    /\ ~ChecksumOK(ZeroLine, FALSE) /\ ChecksumOK(ZeroLine, TRUE)
    /\ Lines(ZeroFrame, 1, <<>>, FALSE) = Result(<<>>, "torn", 0)
    /\ Lines(Frame("A") \o ZeroFrame, 1, <<>>, FALSE) = Result(<<"A">>, "torn", Len(Frame("A")))
    /\ Lines(Frame("A") \o SubSeq(Frame("B"), 1, 5), 1, <<>>, FALSE) =
        Result(<<"A">>, "torn", Len(Frame("A")))
    /\ Lines(ZeroFrame \o Frame("B"), 1, <<>>, FALSE) = Result(<<>>, "corrupt", 0)
    /\ Lines(LegacyFrame, 1, <<>>, FALSE) = Result(<<>>, "legacy", 0)
    /\ ReadData(Vfs!File(Vfs!Known(ZeroFrame)), Fault = "checksum-accepts-torn").status = "torn"
    /\ ReadData(Vfs!File(Vfs!TornData(Frame("A"), 1)), FALSE) =
        Result(<<"A">>, "torn", Len(Frame("A")))

\* Audience: internal. Complete and final-invalid frames agree at the configured record depth.
ScaleFramingInvariant ==
    IF MaxRecords = 1 THEN
        /\ Lines(Frame("A"), 1, <<>>, FALSE) = Result(<<"A">>, "ok", 11)
        /\ Lines(ZeroFrame, 1, <<>>, FALSE) = Result(<<>>, "torn", 0)
    ELSE IF MaxRecords = 2 THEN
        /\ Lines(Frame("A") \o Frame("B"), 1, <<>>, FALSE) = Result(<<"A", "B">>, "ok", 22)
        /\ Lines(Frame("A") \o ZeroFrame, 1, <<>>, FALSE) = Result(<<"A">>, "torn", 11)
    ELSE
        /\ Lines(Frame("A") \o Frame("B") \o Frame("A"), 1, <<>>, FALSE) =
            Result(<<"A", "B", "A">>, "ok", 33)
        /\ Lines(Frame("A") \o Frame("B") \o ZeroFrame, 1, <<>>, FALSE) =
            Result(<<"A", "B">>, "torn", 22)

\* Audience: internal. The finite parser facts and client state consequent hold together.
FramingInvariant == FramingLemma /\ TornTailState

FramingArbitraryInit ==
    /\ \E node \in FramingNodes : vfsLive = At(node)
    /\ vfsDurable = Vfs!Empty /\ vfsSynced = Vfs!NoStaging /\ vfsSame = Vfs!NoSame
    /\ vfsPending = Vfs!NoPending /\ vfsStaging = Vfs!NoStaging
    /\ history = <<>> /\ acknowledged = <<>> /\ opened = FALSE /\ phase = "ready"
    /\ observed = EmptyRead /\ step = 0
FramingModelInit == Init /\ step = 0
FramingStutter == UNCHANGED <<vars, step>>
FramingNext == step = 0 /\ Next /\ step' = 1
FramingExactNext == Next /\ step' = step

\* Audience: internal. An incomplete final frame is observed as torn, not complete.
Witness_PartialFrame == ~(step = 0 /\ vfsLive[LogPath] = Vfs!File(Vfs!Known(SubSeq(Frame("B"), 1, 5)))
    /\ Current.status = "torn")

\* Audience: internal. A failing final checksum is observed as torn at its line start.
Witness_FinalChecksum == ~(step = 0 /\ vfsLive[LogPath] = Vfs!File(Vfs!Known(Frame("A") \o ZeroFrame))
    /\ Current.status = "torn" /\ Current.cut = Len(Frame("A")))

=============================================================================
