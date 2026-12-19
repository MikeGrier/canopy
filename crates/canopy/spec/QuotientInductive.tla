\* Copyright (c) Michael Grier.
------------------------- MODULE QuotientInductive --------------------------
(***************************************************************************)
(* A small induction skeleton for the facts SharedPublicationCheck's      *)
(* quotient obligations assume. The full model predicates and every       *)
(* configuration are checked by TLC; this module isolates the Apalache    *)
(* arithmetic and holder dependencies at the largest model dimensions.   *)
(***************************************************************************)
EXTENDS Integers, FiniteSets

CONSTANTS
    \* @type: Bool;
    InductiveControl

ASSUME InductiveControl \in BOOLEAN

Procs == 1..3
Docs == 1..3
Replicas == 1..3
None == 0
NoVal == -1

VARIABLES
    \* @type: Int;
    gen,
    \* @type: Int;
    count,
    \* @type: Int;
    holder,
    \* @type: Int -> Int;
    remembered,
    \* @type: Int -> Int;
    savedCount,
    \* @type: Int -> Bool;
    recovery,
    \* @type: Bool;
    documentWork,
    \* @type: Int -> (Int -> Int);
    stored,
    \* @type: Int;
    requests,
    \* @type: Int;
    ordinaryRequests,
    \* @type: Int;
    writes

ivars ==
    <<gen, count, holder, remembered, savedCount, recovery, documentWork,
      stored, requests, ordinaryRequests, writes>>

InductiveInit ==
    /\ gen = 0
    /\ count = 0
    /\ holder = None
    /\ remembered = [p \in Procs |-> NoVal]
    /\ savedCount = [p \in Procs |-> NoVal]
    /\ recovery = [p \in Procs |-> FALSE]
    /\ documentWork = FALSE
    /\ stored = [d \in Docs |-> [r \in Replicas |-> 0]]
    /\ requests = 0
    /\ ordinaryRequests = 0
    /\ writes = 0

Acquire(p) ==
    /\ holder = None
    /\ p \in Procs
    /\ holder' = p
    /\ gen' = gen + 1
    /\ remembered' = [remembered EXCEPT ![p] = gen + 1]
    /\ UNCHANGED <<count, savedCount, recovery, documentWork, stored,
                   requests, ordinaryRequests, writes>>

Release ==
    /\ holder # None
    /\ holder' = None
    /\ documentWork' = FALSE
    /\ UNCHANGED <<gen, count, remembered, savedCount, recovery, stored,
                   requests, ordinaryRequests, writes>>

SaveCount(p) ==
    /\ p \in Procs
    /\ savedCount' = [savedCount EXCEPT ![p] = count]
    /\ recovery' = [recovery EXCEPT ![p] = TRUE]
    /\ UNCHANGED <<gen, count, holder, remembered, documentWork, stored,
                   requests, ordinaryRequests, writes>>

Request ==
    /\ requests < 18
    /\ requests' = requests + 1
    /\ ordinaryRequests' = ordinaryRequests + 1
    /\ UNCHANGED <<gen, count, holder, remembered, savedCount, recovery,
                   documentWork, stored, writes>>

StartDocumentWork ==
    /\ holder # None
    /\ remembered[holder] = gen
    /\ documentWork' = TRUE
    /\ UNCHANGED <<gen, count, holder, remembered, savedCount, recovery,
                   stored, requests, ordinaryRequests, writes>>

StoreVersion(d, r) ==
    /\ d \in Docs
    /\ r \in Replicas
    /\ documentWork
    /\ stored' = [stored EXCEPT ![d][r] =
          IF InductiveControl THEN gen + 1 ELSE gen]
    /\ UNCHANGED <<gen, count, holder, remembered, savedCount, recovery,
                   documentWork, requests, ordinaryRequests, writes>>

InductiveNext ==
    \/ \E p \in Procs : Acquire(p) \/ SaveCount(p)
    \/ Release \/ Request \/ StartDocumentWork
    \/ \E d \in Docs, r \in Replicas : StoreVersion(d, r)

InductiveTypeOK ==
    /\ gen \in Nat
    /\ count \in Nat
    /\ holder \in Procs \cup {None}
    /\ \A p \in Procs :
        remembered[p] >= NoVal
        /\ savedCount[p] >= NoVal
        /\ recovery[p] \in BOOLEAN
    /\ \A d \in Docs, r \in Replicas : stored[d][r] \in Int

DocumentWorkUsesCurrent ==
    documentWork => holder # None /\ remembered[holder] = gen

SavedCountsDoNotLead ==
    \A p \in Procs : recovery[p] => savedCount[p] <= count

StoredVersionsDoNotLead ==
    \A d \in Docs, r \in Replicas : stored[d][r] <= gen

OnlyOrdinaryRequests ==
    requests = ordinaryRequests

WritesRemainBounded == writes <= 2

\* Audience: internal. The disjoint arithmetic and holder facts needed by quotient obligations.
QuotientInductiveSkeleton ==
    /\ InductiveTypeOK
    /\ DocumentWorkUsesCurrent
    /\ SavedCountsDoNotLead
    /\ StoredVersionsDoNotLead
    /\ OnlyOrdinaryRequests
    /\ WritesRemainBounded

InductiveSpec ==
    InductiveInit /\ [][InductiveNext]_ivars

InductiveInitStutter == UNCHANGED ivars

=============================================================================
