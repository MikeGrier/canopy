\* Copyright (c) Michael Grier.
-------------------------- MODULE BoundedLockProof -------------------------
(***************************************************************************)
(* Inductive lock safety facts. The exact finite contract is also the     *)
(* Apalache model; the harness adds only proof state and negative controls. *)
(***************************************************************************)
EXTENDS BoundedLock

VARIABLES
    \* @type: Int;
    step,
    \* @type: Int;
    target,
    \* @type: Bool;
    strayChanged,
    \* @type: Bool;
    pendingBefore,
    \* @type: Bool;
    timeoutSelected

proofVars == <<vars, step, target, strayChanged, pendingBefore, timeoutSelected>>

\* Audience: internal. Acquisition markers belong to bounded requests and follow their call states.
AcquisitionInvariant ==
    \A p \in Procs :
        /\ (p \notin Bounded => acquisition[p] = "none")
        /\ (acquisition[p] # "none" => pc[p] # "idle")
        /\ (pc[p] = "waiting" /\ p \in Bounded => acquisition[p] # "none")
        /\ (pc[p] \in {"held", "finished"} /\ p \in Bounded => acquisition[p] = "spent")
        /\ (pc[p] = "timedout" => p \in Bounded /\ acquisition[p] # "none")
        /\ (pc[p] = "refused" => acquisition[p] = "none")

\* Audience: internal. A stray hold retains a spent owner with the same requested mode.
StrayOwner ==
    stray # None => \E p \in Bounded : acquisition[p] = "spent" /\ modes[p] = stray

\* Audience: internal. A timed-out call has no hold and retains its bounded acquisition evidence.
TimeoutState ==
    \A p \in Procs : pc[p] = "timedout" =>
        p \in Bounded /\ acquisition[p] # "none" /\ ~Held(p)

\* Audience: internal. The selected timeout action leaves its caller timed out and holding nothing.
TimeoutPostInvariant ==
    (step = 1 /\ timeoutSelected) =>
        target \in Bounded /\ pc[target] = "timedout" /\ ~Held(target)

\* Audience: internal. A new stray hold must have a pending acquisition in the same mode.
StrayTransition ==
    (stray = None /\ stray' # None) =>
        \E p \in Bounded : acquisition[p] = "pending" /\ modes[p] = stray'

\* Audience: internal. Recorded stray transitions retain their pre-state pending evidence.
StrayPostInvariant == strayChanged => pendingBefore

\* Audience: internal. The finite lock safety facts are closed by the exact next relation.
ProofInvariant ==
    /\ TypeOK /\ AcquisitionInvariant /\ StrayOwner /\ TimeoutState
    /\ CompatibleHolders /\ TimedOutHoldsNothing /\ StrayHasARequest
    /\ TimeoutPostInvariant /\ StrayPostInvariant

ProofArbitraryInit ==
    /\ pc \in [Procs -> States] /\ modes \in [Procs -> Modes]
    /\ stray \in {None} \cup Modes /\ acquisition \in [Procs -> {"none", "pending", "spent"}]
    /\ step = 0 /\ target = 0 /\ strayChanged = FALSE /\ pendingBefore = TRUE /\ timeoutSelected = FALSE
    /\ ProofInvariant

ProofModelInit == Init /\ step = 0 /\ target = 0 /\ strayChanged = FALSE /\ pendingBefore = TRUE /\ timeoutSelected = FALSE
ProofStutter == UNCHANGED proofVars

FixedState(p, state, mode, marker) ==
    /\ pc = [q \in Procs |-> IF q = p THEN state ELSE "idle"]
    /\ modes = [q \in Procs |-> IF q = p THEN mode ELSE "shared"]
    /\ acquisition = [q \in Procs |-> IF q = p THEN marker ELSE "none"]
    /\ stray = None /\ step = 0 /\ target = 0 /\ strayChanged = FALSE /\ pendingBefore = TRUE /\ timeoutSelected = FALSE

TimeoutInit == \E p \in Bounded : FixedState(p, "waiting", "exclusive", "pending") /\ ProofInvariant
StrayRequestInit == \E p \in Bounded : FixedState(p, "idle", "exclusive", "none") /\ ProofInvariant
StrayPendingInit == \E p \in Bounded : FixedState(p, "timedout", "exclusive", "spent") /\ ProofInvariant
CompatibilityInit ==
    /\ \E p, q \in Procs : p # q /\ pc = [r \in Procs |-> IF r = p THEN "held" ELSE IF r = q THEN "waiting" ELSE "idle"]
        /\ modes = [r \in Procs |-> IF r = q THEN "exclusive" ELSE "shared"]
        /\ acquisition = [r \in Procs |-> IF r \in Bounded /\ r = p THEN "spent"
            ELSE IF r \in Bounded /\ r = q THEN "pending" ELSE "none"]
    /\ stray = None /\ step = 0 /\ target = 0 /\ strayChanged = FALSE /\ pendingBefore = TRUE /\ timeoutSelected = FALSE
    /\ ProofInvariant

TransitionFlags ==
    /\ strayChanged' = (stray = None /\ stray' # None)
    /\ pendingBefore' = (IF stray = None /\ stray' # None
        THEN \E p \in Bounded : acquisition[p] = "pending" /\ modes[p] = stray'
        ELSE TRUE)

ProofNext == step = 0 /\ ProofInvariant /\ Next /\ step' = 1 /\
    UNCHANGED target /\ timeoutSelected' = FALSE /\ TransitionFlags
ProofExactNext == Next /\ UNCHANGED <<step, target, timeoutSelected>> /\ TransitionFlags

TimeoutStep == step = 0 /\ (\E p \in Bounded : Expire(p) /\ target' = p) /\ step' = 1 /\
    strayChanged' = FALSE /\ pendingBefore' = TRUE /\ timeoutSelected' = TRUE
TimeoutMutant == step = 0 /\ \E p \in Bounded :
    /\ pc[p] = "waiting" /\ pc' = Set(pc, p, "held") /\ target' = p /\ step' = 1
    /\ UNCHANGED <<modes, stray, acquisition>>
    /\ strayChanged' = FALSE /\ pendingBefore' = TRUE /\ timeoutSelected' = TRUE

CompatibleMutant == step = 0 /\ \E p, q \in Procs :
    /\ p # q /\ pc[p] = "held" /\ modes[p] = "shared"
    /\ pc[q] = "waiting" /\ modes[q] = "exclusive"
    /\ pc' = Set(pc, q, "held") /\ step' = 1
    /\ acquisition' = IF q \in Bounded THEN Set(acquisition, q, "spent") ELSE acquisition
    /\ UNCHANGED <<modes, stray, target>>
    /\ strayChanged' = FALSE /\ pendingBefore' = TRUE /\ timeoutSelected' = FALSE

StrayRequestMutant == step = 0 /\ stray = None /\ \E p \in Bounded :
    /\ pc[p] = "idle" /\ acquisition[p] = "none" /\ modes[p] = "exclusive"
    /\ \A q \in Bounded : acquisition[q] = "none"
    /\ stray' = "exclusive" /\ step' = 1 /\ UNCHANGED <<pc, modes, acquisition, target>>
    /\ strayChanged' = TRUE /\ pendingBefore' = FALSE /\ timeoutSelected' = FALSE

StrayPendingMutant == step = 0 /\ stray = None /\ \E p \in Bounded :
    /\ pc[p] = "timedout" /\ acquisition[p] = "spent" /\ modes[p] = "exclusive"
    /\ \A q \in Bounded : acquisition[q] # "pending"
    /\ stray' = "exclusive" /\ step' = 1 /\ UNCHANGED <<pc, modes, acquisition, target>>
    /\ strayChanged' = TRUE /\ pendingBefore' = FALSE /\ timeoutSelected' = FALSE

\* Audience: internal. The exact action and recorded transition evidence agree.
ProofObligations == [][StrayTransition /\ (strayChanged => pendingBefore)]_vars

\* Audience: internal. An arbitrary state can have a timed-out owner of a spent acquisition.
Witness_TimedOutSpent == ~(step = 0 /\ \E p \in Bounded :
    pc[p] = "timedout" /\ acquisition[p] = "spent")

\* Audience: internal. An arbitrary state can have a stray hold owned by a dead request.
Witness_DeadStrayOwner == ~(step = 0 /\ stray # None /\ \E p \in Bounded :
    pc[p] = "dead" /\ acquisition[p] = "spent" /\ modes[p] = stray)

\* Audience: internal. Two shared holders coexist with a shared stray hold.
Witness_SharedStray == ~(step = 0 /\ stray = "shared" /\ \E p, q \in Procs :
    p # q /\ Held(p) /\ Held(q) /\ modes[p] = "shared" /\ modes[q] = "shared")

=============================================================================
