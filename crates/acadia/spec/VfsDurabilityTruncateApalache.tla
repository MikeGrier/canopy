\* Copyright (c) Michael Grier.
------------------- MODULE VfsDurabilityTruncateApalache ----------------
(***************************************************************************)
(* Finite Apalache harness for truncating a known prefix of a torn file.  *)
(* The exact model remains the TLC oracle.                                 *)
(***************************************************************************)
EXTENDS VfsDurabilityApalache

VARIABLES
    \* @type: Int;
    step,
    \* @type: Int;
    target,
    \* @type: Int;
    cut,
    \* @type: Seq(Str);
    knownPrefix,
    \* @type: Bool;
    wasTorn

\* @type: Set(Seq(Str));
TruncateValues == {<<>>, <<"0">>, <<"A">>, <<"A", "B">>, <<"A", "B", "0">>,
    <<"A", "0">>, <<"A", "0", "0">>, <<"0", "0">>, <<"0", "0", "0">>}
RootParents == [p \in Paths |-> 0]
RootAncestors == [p \in Paths |-> {q \in Paths : FALSE}]
\* @type: Seq(Str);
TruncateZeroes == <<"0", "0", "0">>
PrefixDomain == UNION {Prefixes(v) : v \in Values}
TornPrefixes == {v \in PrefixDomain : v # <<>>}

At(p, node) == [q \in Paths |-> IF q = p THEN node ELSE Absent]
PendingAt(p, status) == [q \in Paths |-> IF q = p THEN status ELSE "none"]
ProofInit == step = 0 /\ target = 0 /\ cut = 0 /\ knownPrefix = <<>> /\ wasTorn = FALSE
proofVars == <<vars, step, target, cut, knownPrefix, wasTorn>>

\* Audience: internal. The local arbitrary domain has at most one file and no unrelated state.
TruncateInvariant ==
    /\ \A p \in Paths : live[p] = Absent \/ (live[p].kind = "file" /\
        (IF live[p].tail THEN live[p].value \in PrefixDomain /\ live[p].limit \in Lengths
         ELSE live[p].value \in Values))
    /\ \A p, q \in Paths : p # q => live[p] = Absent \/ live[q] = Absent
    /\ durable = Empty /\ synced = NoStaging /\ same = NoSame /\ staging = NoStaging
    /\ \A p \in Paths : pending[p] \in {"none", "append", "write"}
    /\ step \in {0, 1} /\ target \in {0} \cup Paths /\ cut \in Lengths
    /\ knownPrefix \in PrefixDomain /\ wasTorn \in BOOLEAN
    /\ IF step = 0 THEN target = 0 /\ cut = 0 /\ knownPrefix = <<>> /\ wasTorn = FALSE
       ELSE target \in Paths /\ live[target].kind = "file"

TruncateBaseInit(p, node, status) ==
    /\ live = At(p, node) /\ durable = Empty /\ synced = NoStaging
    /\ same = NoSame /\ staging = NoStaging /\ pending = PendingAt(p, status)
    /\ ProofInit

TruncateTornInit == \E p \in Paths, value \in TornPrefixes, limit \in Lengths,
    status \in {"none", "append", "write"} :
        TruncateBaseInit(p, File(TornData(value, limit)), status)
TruncateKnownInit == \E p \in Paths, value \in Values, status \in {"none", "append", "write"} :
    TruncateBaseInit(p, File(Known(value)), status)
TruncateArbitraryInit == (TruncateTornInit \/ TruncateKnownInit) /\ TruncateInvariant
TruncateScaleInit == \E p \in Paths :
    TruncateBaseInit(p, File(TornData(ScaleValue, MaxLen)), "append")
TruncateModelInit == Init /\ ProofInit
TruncateStutter == UNCHANGED <<vars, step, target, cut, knownPrefix, wasTorn>>

TruncateProofAction(p, len) ==
    /\ Truncate(p, len)
    /\ step' = 1 /\ target' = p /\ cut' = len
    /\ knownPrefix' = live[p].value /\ wasTorn' = live[p].tail

TruncateProofNext == step = 0 /\ TruncateInvariant /\
    (\E p \in Paths, len \in Lengths : TruncateProofAction(p, len))
TruncateScaleNext == step = 0 /\ TruncateInvariant /\
    (\E p \in Paths : TruncateProofAction(p, Len(ScaleValue) - 1))

Inside(p, len) == live[p].kind = "file" /\ live[p].tail /\ len > 0 /\ len < Len(live[p].value)
TruncateInsideNext == step = 0 /\ TruncateInvariant /\
    (\E p \in Paths, len \in Lengths : Inside(p, len) /\ TruncateProofAction(p, len))

TruncateMutantNext == step = 0 /\ TruncateInvariant /\
    (\E p \in Paths, len \in Lengths :
        /\ Inside(p, len) /\ CanName(p)
        /\ live' = [live EXCEPT ![p] = File(TornData(SubSeq(live[p].value, 1, len), live[p].limit))]
        /\ pending' = [pending EXCEPT ![p] = "write"]
        /\ UNCHANGED <<durable, synced, same, staging>>
        /\ step' = 1 /\ target' = p /\ cut' = len
        /\ knownPrefix' = live[p].value /\ wasTorn' = TRUE)

\* Audience: client. A cut inside a known prefix removes the indeterminate tail.
\* Shows through: a completed cut reports exactly the requested known bytes, never a torn tail.
TruncatePostInvariant == IF step = 0 THEN TRUE ELSE
    /\ target \in Paths /\ live[target].kind = "file" /\ pending[target] = "write"
    /\ live[target] = File(
        IF cut = 0 THEN Known(<<>>)
        ELSE IF cut <= Len(knownPrefix) THEN Known(SubSeq(knownPrefix, 1, cut))
        ELSE IF wasTorn THEN TornData(knownPrefix, MaxLen)
        ELSE Known(knownPrefix \o Zeros(cut - Len(knownPrefix))))

\* Audience: internal. The local domain and the action theorem are checked together.
TruncateProofInvariant == TruncateInvariant /\ TruncatePostInvariant

\* Audience: internal. An arbitrary torn state reaches a strict interior cut.
Witness_InsideCut == ~(step = 1 /\ wasTorn /\ cut > 0 /\ cut < Len(knownPrefix)
    /\ target \in Paths /\ live[target].kind = "file" /\ ~live[target].tail)

TruncateExactNext == Next /\ UNCHANGED <<step, target, cut, knownPrefix, wasTorn>>

=============================================================================
