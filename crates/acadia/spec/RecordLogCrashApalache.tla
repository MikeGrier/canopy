\* Copyright (c) Michael Grier.
---------------------- MODULE RecordLogCrashApalache -----------------------
(***************************************************************************)
(* Finite crash-prefix proof. Its targeted crash chooses a single root    *)
(* node; TLC compares it to the exact Vfs crash and record-log relation.   *)
(***************************************************************************)
EXTENDS RecordLogApalache

VARIABLES
    \* @type: Int;
    step,
    \* @type: Seq(Str);
    beforeDurable,
    \* @type: Bool;
    crashed

\* @type: Set(Seq(Str));
ProofHistories == {<<>>} \cup {<<p>> : p \in Payloads}
    \cup (IF MaxRecords >= 2 THEN {<<p, q>> : p, q \in Payloads} ELSE {})
    \cup (IF MaxRecords >= 3 THEN {<<p, q, r>> : p, q, r \in Payloads} ELSE {})
\* @type: (Seq(Str)) => Set(Seq(Str));
ProofPrefixes(h) == {IF n = 0 THEN <<>> ELSE SubSeq(h, 1, n) : n \in {i \in 0..3 : i <= Len(h)}}
\* @type: Set(Seq(Str));
ProofValues == (UNION {Prefixes(Frames(h)) : h \in ProofHistories})
    \cup {Frames(h) \o <<"0">> : h \in {k \in ProofHistories : Len(k) < MaxRecords}}
\* @type: Set(Int);
ProofTails == {1, 5, 11}
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
ProofNodes == {Vfs!Absent} \cup {Vfs!File(Vfs!Known(Frames(h))) : h \in ProofHistories}
    \cup {Vfs!File(Vfs!Known(Frames(h) \o SubSeq(Frame(p), 1, 5))) :
            h \in {k \in ProofHistories : Len(k) < MaxRecords}, p \in Payloads}
    \cup {Vfs!File(Vfs!TornData(Frames(h), n)) :
            h \in {k \in ProofHistories : Len(k) < MaxRecords}, n \in ProofTails}
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
ProofDurable == {Vfs!Absent} \cup {Vfs!File(Vfs!Known(Frames(h))) : h \in ProofHistories}
    \cup {Vfs!File(Vfs!TornData(Frames(h), n)) :
            h \in {k \in ProofHistories : Len(k) < MaxRecords}, n \in ProofTails}
\* @type: Set({kind: Str, value: Seq(Str), tail: Bool, limit: Int});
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

BoundedArbitraryInit ==
    /\ \E h \in ProofHistories : \E ack \in ProofPrefixes(h) :
        /\ h # <<>> /\ Len(ack) < Len(h)
        /\ history = h /\ acknowledged = ack
        /\ vfsLive = At(Vfs!File(Vfs!Known(Frames(h))))
        /\ vfsDurable = At(Vfs!File(Vfs!Known(Frames(ack))))
        /\ vfsSynced = At(Vfs!Known(Frames(ack))) /\ vfsSame = At(TRUE)
        /\ vfsPending = At("append") /\ vfsStaging = Vfs!NoStaging
        /\ opened = TRUE /\ phase = "append" /\ observed = EmptyRead
        /\ step = 0 /\ crashed = FALSE /\ beforeDurable = ack

\* Audience: internal. Every bounded history and acknowledged prefix syncs to the attempted history.
BoundedSyncInvariant ==
    /\ Prefix(acknowledged, history)
    /\ vfsLive = At(Vfs!File(Vfs!Known(Frames(history))))
    /\ vfsSynced = At(Vfs!Known(Frames(acknowledged)))
    /\ vfsDurable = At(Vfs!File(vfsSynced[LogPath])) /\ vfsSame = At(TRUE)
    /\ (phase = "append" => Len(acknowledged) < Len(history))
    /\ (step = 1 => phase = "ready" /\ acknowledged = history)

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

ProofCrashChoices == {Vfs!File(Vfs!Known(Frame("A"))), Vfs!File(Vfs!TornData(Frame("A"), 11))}
    \cup {Vfs!File(Vfs!Known(Frame("A") \o SubSeq(Frame("B"), 1, n))) : n \in 1..11}
ProofCrashStep ==
    /\ step = 0 /\ ProofLaterState
    /\ \E node \in ProofCrashChoices :
        /\ vfsLive' = At(node) /\ vfsDurable' = At(node)
        /\ vfsSynced' = At(Vfs!Data(node)) /\ vfsSame' = At(node # Vfs!Absent)
    /\ vfsPending' = Vfs!NoPending /\ vfsStaging' = Vfs!NoStaging
    /\ opened' = FALSE /\ phase' = "ready" /\ step' = 1 /\ crashed' = TRUE
    /\ UNCHANGED beforeDurable
    /\ UNCHANGED <<history, acknowledged, observed>>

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
