\* Copyright (c) Michael Grier.
------------------------- MODULE RecordLogCrashProof ------------------------
(***************************************************************************)
(* Crash-prefix induction: acknowledged history, durable records and       *)
(* framing. The exact Vfs append and crash relations remain the oracle.    *)
(***************************************************************************)
EXTENDS RecordLog

VARIABLES step, beforeDurable, crashed

ProofHistories == {<<>>} \cup {<<p>> : p \in Payloads}
    \cup (IF MaxRecords >= 2 THEN {<<p, q>> : p, q \in Payloads} ELSE {})
    \cup (IF MaxRecords >= 3 THEN {<<p, q, r>> : p, q, r \in Payloads} ELSE {})
ProofPrefixes(h) == {IF n = 0 THEN <<>> ELSE SubSeq(h, 1, n) : n \in 0..Len(h)}
ProofValues == (UNION {Prefixes(Frames(h)) : h \in ProofHistories})
    \cup {Frames(h) \o <<"0">> : h \in {k \in ProofHistories : Len(k) < MaxRecords}}
ProofTails == {1, 5, 11}
ProofNodes == {Vfs!Absent} \cup {Vfs!File(Vfs!Known(Frames(h))) : h \in ProofHistories}
    \cup {Vfs!File(Vfs!Known(Frames(h) \o SubSeq(Frame(p), 1, 5))) :
            h \in {k \in ProofHistories : Len(k) < MaxRecords}, p \in Payloads}
    \cup {Vfs!File(Vfs!TornData(Frames(h), n)) :
            h \in {k \in ProofHistories : Len(k) < MaxRecords}, n \in ProofTails}
ProofDurable == {Vfs!Absent} \cup {Vfs!File(Vfs!Known(Frames(h))) : h \in ProofHistories}
    \cup {Vfs!File(Vfs!TornData(Frames(h), n)) :
            h \in {k \in ProofHistories : Len(k) < MaxRecords}, n \in ProofTails}
ProofData == {Vfs!NoData} \cup {Vfs!Known(Frames(h)) : h \in ProofHistories}
    \cup {Vfs!TornData(Frames(h), n) :
            h \in {k \in ProofHistories : Len(k) < MaxRecords}, n \in ProofTails}
ProofDurableFor(data) == IF data.kind = "data" THEN {Vfs!File(data)}
    ELSE {Vfs!Absent, Vfs!File(Vfs!Known(<<>>))}
ProofAcknowledged(h, data) == {ack \in ProofPrefixes(h) : Prefix(ack, ReadData(data, FALSE).records)}
At(node) == [p \in LogPaths |-> node]

\* Audience: internal. Acknowledged and durable records are prefixes of all attempted history.
CrashHistoryFacts ==
    /\ Prefix(acknowledged, history)
    /\ Prefix(DurableRecords, history)
    /\ Prefix(Current.records, history)
    /\ (vfsDurable[LogPath].kind = "file" => Prefix(Read(vfsDurable[LogPath]).records, history))
    /\ (phase = "ready" => Prefix(DurableRecords, Current.records))
    /\ (opened => vfsLive[LogPath].kind = "file")
    /\ (opened /\ phase = "ready" => Current.records = history)
    /\ (phase = "create" => history = <<>>)
    /\ (phase = "cut" => Current.records = history)
    /\ (phase = "clear" => opened /\ vfsLive[LogPath] = Vfs!File(Vfs!Known(<<>>)))

\* Audience: internal. Acknowledged records are already present in the synced data.
CrashAcknowledged == Prefix(acknowledged, DurableRecords)

\* Audience: internal. The durable name and file sync agree when they name the same file.
CrashDurableData ==
    (vfsSynced[LogPath].kind = "data") =>
        vfsSame[LogPath] /\ vfsDurable[LogPath] = Vfs!File(vfsSynced[LogPath])
\* Audience: internal. A same-name root implies a durable file.
CrashSame == vfsSame[LogPath] => vfsDurable[LogPath].kind = "file"

\* Audience: internal. An append's live complete frame is its attempted history.
CrashAppendFacts ==
    (phase = "append") =>
        /\ opened /\ vfsPending[LogPath] = "append" /\ Current.status = "ok"
        /\ Current.records = history /\ history # <<>>
        /\ Len(acknowledged) < Len(history)
\* Audience: internal. A pending append retains raw synced bytes and never grows a synced torn tail.
CrashAppendTail ==
    ((vfsPending[LogPath] = "append" \/ phase = "ready") /\ vfsSynced[LogPath].kind = "data") =>
        /\ vfsLive[LogPath].kind = "file" /\ Vfs!Prefix(vfsSynced[LogPath].value, vfsLive[LogPath].value)
        /\ (vfsSynced[LogPath].tail => vfsLive[LogPath].tail /\
            vfsSynced[LogPath].limit <= vfsLive[LogPath].limit)

\* Audience: internal. The finite history, durable data and framing facts are inductive.
CrashInvariant ==
    /\ CrashHistoryFacts /\ CrashAcknowledged /\ CrashDurableData /\ CrashSame /\ CrashAppendFacts /\ CrashAppendTail
    /\ TornTailState

LogLive == vfsLive[LogPath]
LogDurable == vfsDurable[LogPath]
LogSynced == vfsSynced[LogPath]
LogPending == vfsPending[LogPath]
\* Whole records in the synced bytes.
SyncedRecords == IF LogSynced.kind = "data" THEN Len(LogSynced.value) \div 11 ELSE 0

\* Audience: internal. Each phase fixes the log file's live, synced and durable state: every file
\* holds a prefix of the attempted history's frames, and acknowledged records are synced.
RecordShape ==
    /\ history \in Seq(Payloads) /\ Len(history) <= MaxRecords
    /\ acknowledged \in Seq(Payloads) /\ acknowledged = SubSeq(history, 1, Len(acknowledged))
    /\ Len(acknowledged) <= Len(history) /\ Len(acknowledged) <= SyncedRecords
    /\ phase = "ready" =>
        \/ /\ LogLive = Vfs!Absent /\ LogDurable = Vfs!Absent /\ LogSynced = Vfs!NoData
           /\ LogPending = "none" /\ ~opened
        \/ /\ LogSynced = Vfs!Entry("data", LogSynced.value, LogSynced.tail, LogSynced.limit)
           /\ LogSynced.value \in Prefixes(Frames(history))
           /\ LogSynced.tail \in BOOLEAN /\ LogSynced.limit \in Nat
           /\ (LogSynced.tail <=> LogSynced.limit # 0)
           /\ LogLive = Vfs!File(LogSynced) /\ LogDurable = LogLive /\ vfsSame[LogPath]
           /\ LogPending = "none"
           /\ (opened => LogSynced = Vfs!Known(Frames(history)))
    /\ phase = "append" =>
        /\ opened /\ LogPending = "append" /\ history # <<>>
        /\ LogLive = Vfs!File(Vfs!Known(Frames(history)))
        /\ LogSynced = Vfs!Known(LogSynced.value) /\ LogSynced.value \in Prefixes(Frames(history))
        /\ LogDurable = Vfs!File(LogSynced) /\ vfsSame[LogPath]
    /\ phase = "create" =>
        /\ history = <<>> /\ ~opened /\ LogLive = Vfs!File(Vfs!Known(<<>>))
        /\ LogDurable = Vfs!Absent /\ LogSynced = Vfs!NoData /\ LogPending = "append"
    /\ phase = "cut" => ~opened /\ LogLive = Vfs!File(Vfs!Known(Frames(history))) /\ LogPending = "write"
    /\ phase = "clear" => opened /\ LogLive = Vfs!File(Vfs!Known(<<>>)) /\ LogPending = "write"

ProofArbitraryInit ==
    /\ \E h \in ProofHistories : \E data \in ProofData :
          \E ack \in ProofAcknowledged(h, data), liveNode \in ProofNodes,
          durableNode \in ProofDurableFor(data), status \in {"none", "append", "write"} :
        /\ history = h /\ acknowledged = ack /\ vfsLive = At(liveNode)
        /\ vfsDurable = At(durableNode) /\ vfsSynced = At(data) /\ vfsSame = At(durableNode.kind = "file")
        /\ vfsPending = At(status) /\ vfsStaging = Vfs!NoStaging
        /\ (status = "none" /\ phase = "ready" /\ opened \in BOOLEAN)
           \/ (status = "append" /\ phase = "append" /\ opened = TRUE
                /\ liveNode = Vfs!File(Vfs!Known(Frames(h))))
           \/ (status = "append" /\ phase = "create" /\ opened = FALSE /\ liveNode = Vfs!File(Vfs!Known(<<>>)))
           \/ (status = "write" /\ phase \in {"cut", "clear"} /\ opened \in BOOLEAN)
    /\ observed = EmptyRead /\ step = 0 /\ crashed = FALSE
    /\ beforeDurable = DurableRecords /\ CrashInvariant

ProofModelInit == Init /\ step = 0 /\ beforeDurable = <<>> /\ crashed = FALSE
ProofStutter == UNCHANGED <<vars, step, beforeDurable, crashed>>
ProofNext == step = 0 /\ CrashInvariant /\ Next /\ step' = 1 /\ crashed' = FALSE
    /\ UNCHANGED beforeDurable
ProofExactNext == Next /\ UNCHANGED <<step, beforeDurable, crashed>>
ProofAppendInit ==
    /\ vfsLive = At(Vfs!File(Vfs!Known(Frame("A"))))
    /\ vfsDurable = At(Vfs!File(Vfs!Known(<<>>)))
    /\ vfsSynced = At(Vfs!Known(<<>>)) /\ vfsSame = At(TRUE)
    /\ vfsPending = At("append") /\ vfsStaging = Vfs!NoStaging
    /\ history = <<"A">> /\ acknowledged = <<>> /\ opened = TRUE /\ phase = "append"
    /\ observed = EmptyRead /\ step = 0 /\ crashed = FALSE /\ beforeDurable = <<>>
ProofSyncStep == step = 0 /\ SyncAppend /\ step' = 1 /\ crashed' = FALSE
    /\ UNCHANGED beforeDurable
ProofLaterState ==
    /\ vfsLive = At(Vfs!File(Vfs!Known(Frames(<<"A", "B">>))))
    /\ vfsDurable = At(Vfs!File(Vfs!Known(Frame("A"))))
    /\ vfsSynced = At(Vfs!Known(Frame("A"))) /\ vfsSame = At(TRUE)
    /\ vfsPending = At("append") /\ vfsStaging = Vfs!NoStaging
    /\ history = <<"A", "B">> /\ acknowledged = <<"A">> /\ opened = TRUE /\ phase = "append"
ProofLaterInit ==
    /\ ProofLaterState
    /\ observed = EmptyRead /\ step = 0 /\ crashed = FALSE /\ beforeDurable = <<"A">>
ProofCrashStep == step = 0 /\ ProofLaterState /\ Crash /\ step' = 1 /\ crashed' = TRUE
    /\ UNCHANGED beforeDurable

\* Audience: internal. The Vfs append prefix and the post-crash framing imply the client crash consequent.
CrashDerivation ==
    (Crash /\ Vfs!AppendCrash /\ (RawTorn(vfsLive'[LogPath]) => Read(vfsLive'[LogPath]).status = "torn"))
    => CrashPrefixStep

\* Audience: internal. The Vfs append fact and framing are checked on the crash transition.
CrashFacts == Crash => Vfs!AppendCrash /\
    (RawTorn(vfsLive'[LogPath]) => Read(vfsLive'[LogPath]).status = "torn")

\* Audience: internal. A targeted crash preserves pre-crash durable and acknowledged records.
ProofCrashPost ==
    (step = 1 /\ crashed) =>
        /\ Prefix(beforeDurable, Current.records) /\ Prefix(acknowledged, Current.records)
        /\ Prefix(Current.records, history) /\ Current.status \in {"ok", "torn"} /\ TornTailState

\* Audience: internal. The state facts and targeted crash consequent are checked together.
ProofInvariant == CrashInvariant /\ ProofCrashPost
\* Audience: internal. The Vfs and framing facts establish the crash consequent.
CrashProof == [][CrashFacts /\ CrashDerivation]_vars

\* Audience: internal. An acknowledged record survives a crash after a later unacknowledged append.
Witness_Acknowledged ==
    ~(step = 1 /\ history = <<"A", "B">> /\ acknowledged = <<"A">>
      /\ vfsLive[LogPath] = Vfs!File(Vfs!Known(Frame("A"))))

\* Audience: internal. A crash can retain the complete later append without acknowledging it.
Witness_Attempted ==
    ~(step = 1 /\ history = <<"A", "B">> /\ acknowledged = <<"A">>
      /\ vfsLive[LogPath] = Vfs!File(Vfs!Known(Frames(<<"A", "B">>))))

\* Audience: internal. A crash can retain an indeterminate suffix after acknowledged records.
Witness_Torn ==
    ~(step = 1 /\ history = <<"A", "B">> /\ acknowledged = <<"A">>
      /\ vfsLive[LogPath] = Vfs!File(Vfs!TornData(Frame("A"), 11)))

=============================================================================
