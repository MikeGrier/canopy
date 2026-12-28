\* Copyright (c) Michael Grier.
------------------------- MODULE RecordLogTrace --------------------------
(***************************************************************************)
(* Replays record operations and their Vfs boundaries. Payloads are opaque *)
(* UTF-8 strings; the trace supplies their checksums and wire bytes so the  *)
(* finite Vfs alphabet stays proportional to the recorded execution.       *)
(***************************************************************************)
EXTENDS RecordLog, Json, TLC, Sequences

CONSTANTS TraceFile, ChecksumData, EncodedStrings
VARIABLE l

Trace == ndJsonDeserialize(TraceFile)
Event == IF l \in 1..Len(Trace) THEN Trace[l] ELSE [event |-> "end"]
ToSet(values) == {values[i] : i \in 1..Len(values)}
TraceTornSequences == {Frames([i \in 1..Len(event.records) |-> Token(event.records[i].index)])
                        \o <<"0">> : event \in {e \in ToSet(Trace) : e.event = "TornTail"}}

RECURSIVE Chars(_)
Chars(value) == IF Len(value) = 0 THEN <<>> ELSE IF Len(value) = 1 THEN <<value>>
    ELSE <<SubSeq(value, 1, 1)>> \o Chars(SubSeq(value, 2, Len(value)))
RECURSIVE TraceDecodeAt(_, _, _, _)
TraceDecodeAt(value, pos, current, records) ==
    IF pos > Len(value) THEN IF current = 0 THEN records ELSE Append(records, Token(current))
    ELSE LET c == Head(SubSeq(value, pos, pos))
         IN IF c = "~" THEN
                IF current = 0 THEN TraceDecodeAt(value, pos + 1, 0, records)
                ELSE TraceDecodeAt(value, pos + 1, 0, Append(records, Token(current)))
            ELSE TraceDecodeAt(value, pos + 1, current * 10 + Digit(c), records)
TraceDecode(value) == TraceDecodeAt(value, 1, 0, <<>>)
TraceEncodedValues == {Frames(TraceDecode(Chars(value))) : value \in EncodedStrings}

RECURSIVE TraceNumber(_)
TraceNumber(value) == IF Len(value) = 0 THEN 0 ELSE IF Len(value) = 1 THEN Digit(value)
    ELSE TraceNumber(SubSeq(value, 1, Len(value) - 1)) * 10 + Digit(SubSeq(value, Len(value), Len(value)))

TraceDigitString(n) ==
    CASE n = 0 -> "0" [] n = 1 -> "1" [] n = 2 -> "2" [] n = 3 -> "3" [] n = 4 -> "4"
      [] n = 5 -> "5" [] n = 6 -> "6" [] n = 7 -> "7" [] n = 8 -> "8" [] n = 9 -> "9"
RECURSIVE TraceNumberString(_)
TraceNumberString(n) == IF n < 10 THEN TraceDigitString(n)
    ELSE TraceNumberString(n \div 10) \o TraceDigitString(n % 10)
TraceToken(index) == "P" \o TraceNumberString(index)

TraceChecksum(index) ==
    LET found == {SubSeq(entry, Len(entry) - 7, Len(entry)) : entry \in
        {e \in ChecksumData : TraceNumber(SubSeq(e, 1, Len(e) - 9)) = index}}
    IN IF found = {} THEN <<>> ELSE Chars(CHOOSE value \in found : TRUE)

AsciiHex(c) ==
    CASE c = "0" -> "30" [] c = "1" -> "31" [] c = "2" -> "32" [] c = "3" -> "33"
      [] c = "4" -> "34" [] c = "5" -> "35" [] c = "6" -> "36" [] c = "7" -> "37"
      [] c = "8" -> "38" [] c = "9" -> "39" [] c = "a" -> "61" [] c = "b" -> "62"
      [] c = "c" -> "63" [] c = "d" -> "64" [] c = "e" -> "65" [] c = "f" -> "66"

RECURSIVE HexAscii(_)
HexAscii(value) == IF Len(value) = 0 THEN "" ELSE IF Len(value) = 1 THEN AsciiHex(value)
    ELSE AsciiHex(SubSeq(value, 1, 1)) \o HexAscii(SubSeq(value, 2, Len(value)))
Wire(checksum, payload) == HexAscii(checksum) \o "20" \o payload \o "0a"

IsEvent(name) == l \in 1..Len(Trace) /\ Event.event = name /\ Event.seq = l /\ l' = l + 1
ObservedRecords(records) ==
    /\ records = [i \in 1..Len(Event.records) |-> Token(Event.records[i].index)]
    /\ \A record \in ToSet(Event.records) : Chars(record.checksum) = TraceChecksum(record.index)
Observed(status, records) ==
    /\ Event.status = status
    /\ ObservedRecords(records)

TraceAppend ==
    /\ Token(Event.index) \in Payloads /\ Chars(Event.checksum) = TraceChecksum(Event.index)
    /\ Event.frame = Wire(Event.checksum, Event.payloadHex)
    /\ IF Event.ok THEN AppendRecord(Token(Event.index))
       ELSE /\ phase = "ready" /\ opened /\ Current.status = "ok"
            /\ Len(history) < MaxRecords
            /\ \E n \in 0..Len(Frame(Token(Event.index))) :
                IF n = 0 THEN UNCHANGED vfsVars
                ELSE Vfs!AppendFile(LogPath, SubSeq(Frame(Token(Event.index)), 1, n))
            /\ history' = Append(history, Token(Event.index)) /\ phase' = "ready"
            /\ UNCHANGED <<acknowledged, opened, observed>>

SyncFailure(phaseName) ==
    /\ phase = phaseName
    /\ UNCHANGED vars

TraceNext ==
    /\ \/ IsEvent("Open") /\ (Event.created <=> vfsLive[LogPath] = Vfs!Absent)
            /\ Observed(Current.status, Current.records) /\ Open
       \/ IsEvent("Cut") /\ Current.status = "torn" /\ ObservedRecords(Current.records) /\ Open
       \/ IsEvent("TornTail") /\ Current.status = "ok" /\ ObservedRecords(Current.records) /\
            Vfs!AppendFile(LogPath, <<"0">>) /\ Current'.status = "torn" /\
            UNCHANGED <<history, acknowledged, opened, phase, observed>>
       \/ IsEvent("SyncCreate") /\ IF Event.ok THEN SyncCreate ELSE SyncFailure("create")
       \/ IsEvent("SyncCut") /\ IF Event.ok THEN SyncCut ELSE SyncFailure("cut")
       \/ IsEvent("Append") /\ TraceAppend
       \/ IsEvent("SyncAppend") /\ IF Event.ok THEN SyncAppend
            ELSE /\ phase = "append" /\ phase' = "ready"
                 /\ (UNCHANGED vfsVars \/ Vfs!SyncFile(LogPath))
                 /\ UNCHANGED <<history, acknowledged, opened, observed>>
       \/ IsEvent("Records") /\ Observed(Current.status, Current.records) /\ Records
       \/ IsEvent("Clear") /\ IF Event.ok THEN Clear ELSE UNCHANGED vars
       \/ IsEvent("SyncClear") /\ IF Event.ok THEN SyncClear ELSE SyncFailure("clear")
       \/ IsEvent("Sync") /\ IF Event.ok THEN SyncExisting
            ELSE UNCHANGED vars
       \/ IsEvent("Crash") /\ Crash
       \/ IsEvent("Error") /\ UNCHANGED vars

TraceInit == l = 1 /\ Init
TraceSpec == TraceInit /\ [][TraceNext]_<<vars, l>>

\* The DFS goal; its violation means a behaviour consumed every event.
Witness_TraceComplete == l <= Len(Trace)

\* Audience: internal. The trace index and recorded sequence advance together.
TraceBound == l \in 1..Len(Trace) + 1

\* Audience: internal. The postcondition accepts only a behaviour that consumed every event.
TraceAccepted ==
    LET d == TLCGet("stats").diameter
    IN IF d - 1 = Len(Trace) THEN TRUE
       ELSE Print(<<"trace rejected after event", d - 1, "of", Len(Trace)>>, FALSE)

=============================================================================
