\* Copyright (c) Michael Grier.
---------------------------- MODULE Acquisition ----------------------------
(***************************************************************************)
(* The acquisition layer of the coordination contract, on its own: writer  *)
(* exclusion, the admission gate and the two attachment tiers, taken and   *)
(* released by processes that go on attaching, writing, upgrading and      *)
(* detaching forever. What a process does while it holds something is      *)
(* abstract -- it holds, then releases -- so the model is small, and the   *)
(* results about who is served are established here once, under the        *)
(* assumption that every hold ends (DESIGN-NOTES "The acquisition layer is *)
(* a model of its own"). A model that takes and releases with these steps  *)
(* inherits them, and owes this layer only that assumption.                *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
    Scenario,        \* names the role of each process, from Scenarios
    MaxUpgrades,     \* how many upgrades may start, in all, when CountUpgrades
    ExclusiveFirst,  \* no handle passes the gate shared while an upgrader waits for it
    CountUpgrades,   \* whether upgrade starts are counted and bounded by MaxUpgrades
    Escapes,         \* whether a waiter may give up and a drain be cancelled
    Refusals,        \* whether the check may refuse a handle, and an upgrade holding its
                     \* tiers find the schema moved and give up
    Terminations     \* whether a process may die, or the host crash, releasing every hold

\* A configuration cannot state a sequence, so it names one. An upgrader unsafe for
\* readers takes the reader tier exclusively; a safe one leaves readers attached.
\* @type: () => (Str -> Seq(Str));
Scenarios ==
    [name \in {"Writers2", "Writers3", "UnsafeAndReader", "SafeAndReader",
               "SafeAndWriter", "UnsafeAndTwoReaders", "UnsafeWriterReader",
               "ReaderAndWriter", "UnsafeAndWriter", "TwoSafe", "SafeWriterReader",
               "SafeUnsafeWriter", "TwoSafeWriter", "SafeWriterWriter",
               "TwoSafeAndReader", "SafeUnsafeReader"} |->
        CASE name = "Writers2" -> <<"writer", "writer">>
          [] name = "Writers3" -> <<"writer", "writer", "writer">>
          [] name = "UnsafeAndReader" -> <<"unsafeUpgrader", "reader">>
          [] name = "SafeAndReader" -> <<"safeUpgrader", "reader">>
          [] name = "SafeAndWriter" -> <<"safeUpgrader", "writer">>
          [] name = "UnsafeAndTwoReaders" -> <<"unsafeUpgrader", "reader", "reader">>
          [] name = "UnsafeWriterReader" -> <<"unsafeUpgrader", "writer", "reader">>
          [] name = "ReaderAndWriter" -> <<"reader", "writer">>
          [] name = "UnsafeAndWriter" -> <<"unsafeUpgrader", "writer">>
          [] name = "TwoSafe" -> <<"safeUpgrader", "safeUpgrader">>
          [] name = "SafeWriterReader" -> <<"safeUpgrader", "writer", "reader">>
          [] name = "SafeUnsafeWriter" ->
                <<"safeUpgrader", "unsafeUpgrader", "writer">>
          [] name = "TwoSafeWriter" -> <<"safeUpgrader", "safeUpgrader", "writer">>
          [] name = "SafeWriterWriter" -> <<"safeUpgrader", "writer", "writer">>
          [] name = "TwoSafeAndReader" ->
                <<"safeUpgrader", "safeUpgrader", "reader">>
          [] OTHER -> <<"safeUpgrader", "unsafeUpgrader", "reader">>]

ASSUME Scenario \in DOMAIN Scenarios /\ MaxUpgrades \in Nat /\ ExclusiveFirst \in BOOLEAN
ASSUME {CountUpgrades, Escapes, Refusals, Terminations} \subseteq BOOLEAN

RoleOf == Scenarios[Scenario]
AcquisitionProcs == DOMAIN RoleOf
AcquisitionNone == 0

CanWrite(p) == RoleOf[p] # "reader"
Upgrader(p) == RoleOf[p] \in {"safeUpgrader", "unsafeUpgrader"}
TakesReaderTier(p) == RoleOf[p] = "unsafeUpgrader"

VARIABLES
    att,         \* where each process is in attaching, and what it holds by it
    pc,          \* where each process is in writing
    lockHolder,  \* the holder of writer exclusion, or AcquisitionNone
    upgrades     \* how many upgrades have started

vars == <<att, pc, lockHolder, upgrades>>


AttStates == {"off", "wGate", "hasGate", "gateRd", "rd", "tiers", "attached", "draining",
              "uWGate", "uGate", "uRd", "uTiers", "uBody"}
PcStates == {"new", "attaching", "idle", "waiting", "held", "converting", "exited"}

\* The gate and the tiers each process holds, fixed by where it is.
HoldsGateS(p) == att[p] \in {"hasGate", "gateRd"}
HoldsGateX(p) ==
    \/ att[p] \in {"uGate", "uRd", "uTiers"}
    \/ att[p] = "uBody" /\ TakesReaderTier(p)
HoldsReaderS(p) == att[p] \in {"gateRd", "rd", "tiers", "attached", "draining"}
HoldsWriterS(p) == CanWrite(p) /\ att[p] \in {"tiers", "attached", "draining"}
HoldsReaderX(p) ==
    \/ att[p] = "uRd"
    \/ att[p] \in {"uTiers", "uBody"} /\ TakesReaderTier(p)
HoldsWriterX(p) == att[p] \in {"uTiers", "uBody"}

GateSHeld == \E q \in AcquisitionProcs : HoldsGateS(q)
GateXHeld == \E q \in AcquisitionProcs : HoldsGateX(q)
ReaderSHeld == \E q \in AcquisitionProcs : HoldsReaderS(q)
ReaderXHeld == \E q \in AcquisitionProcs : HoldsReaderX(q)
WriterSHeld == \E q \in AcquisitionProcs : HoldsWriterS(q)
WriterXHeld == \E q \in AcquisitionProcs : HoldsWriterX(q)

\* An upgrader waits for the gate exclusively.
ExclusiveWaiter == \E q \in AcquisitionProcs : att[q] = "uWGate"

Init ==
    /\ att = [p \in AcquisitionProcs |-> "off"]
    /\ pc = [p \in AcquisitionProcs |-> "new"]
    /\ lockHolder = AcquisitionNone
    /\ upgrades = 0

-----------------------------------------------------------------------------
(* Attaching. A handle passes the gate shared, takes the reader tier,      *)
(* drops the gate, takes the writer tier if it may write, and is admitted. *)
(* One that has detached may attach again.                                 *)

BeginAttach(p) ==
    /\ pc[p] \in {"new", "exited"}
    /\ pc' = [pc EXCEPT ![p] = "attaching"]
    /\ att' = [att EXCEPT ![p] = "wGate"]
    /\ UNCHANGED <<lockHolder, upgrades>>

TakeGateS(p) ==
    /\ att[p] = "wGate" /\ ~GateXHeld
    /\ ~(ExclusiveFirst /\ ExclusiveWaiter)
    /\ att' = [att EXCEPT ![p] = "hasGate"]
    /\ UNCHANGED <<pc, lockHolder, upgrades>>

TakeReaderS(p) ==
    /\ att[p] = "hasGate" /\ ~ReaderXHeld
    /\ att' = [att EXCEPT ![p] = "gateRd"]
    /\ UNCHANGED <<pc, lockHolder, upgrades>>

DropGate(p) ==
    /\ att[p] = "gateRd"
    /\ att' = [att EXCEPT ![p] = IF CanWrite(p) THEN "rd" ELSE "tiers"]
    /\ UNCHANGED <<pc, lockHolder, upgrades>>

TakeWriterS(p) ==
    /\ att[p] = "rd" /\ ~WriterXHeld
    /\ att' = [att EXCEPT ![p] = "tiers"]
    /\ UNCHANGED <<pc, lockHolder, upgrades>>

Admit(p) ==
    /\ att[p] = "tiers"
    /\ att' = [att EXCEPT ![p] = "attached"]
    /\ pc' = [pc EXCEPT ![p] = "idle"]
    /\ UNCHANGED <<lockHolder, upgrades>>

Exit(p) ==
    /\ pc[p] = "idle" /\ att[p] = "attached"
    /\ att' = [att EXCEPT ![p] = "off"]
    /\ pc' = [pc EXCEPT ![p] = "exited"]
    /\ UNCHANGED <<lockHolder, upgrades>>

-----------------------------------------------------------------------------
(* Writer exclusion. What the holder does under it is abstract.            *)

Request(p) ==
    /\ CanWrite(p) /\ pc[p] = "idle" /\ att[p] = "attached"
    /\ pc' = [pc EXCEPT ![p] = "waiting"]
    /\ UNCHANGED <<att, lockHolder, upgrades>>

Lock(p) ==
    /\ pc[p] = "waiting" /\ lockHolder = AcquisitionNone
    /\ lockHolder' = p
    /\ pc' = [pc EXCEPT ![p] = "held"]
    /\ UNCHANGED <<att, upgrades>>

Release(p) ==
    /\ pc[p] = "held"
    /\ lockHolder' = AcquisitionNone
    /\ pc' = [pc EXCEPT ![p] = "idle"]
    /\ UNCHANGED <<att, upgrades>>

-----------------------------------------------------------------------------
(* Upgrading. The upgrader drains while it holds its shared tiers, gives   *)
(* them up before it waits for the gate exclusively, takes the gate, then  *)
(* the reader tier if the upgrade is unsafe for readers, then the writer   *)
(* tier; what it does holding them is abstract. A safe upgrade lets the    *)
(* gate reopen once it holds its tiers.                                    *)

StartUpgrade(p) ==
    /\ Upgrader(p) /\ pc[p] = "idle" /\ att[p] = "attached"
    /\ CountUpgrades => upgrades < MaxUpgrades
    /\ upgrades' = IF CountUpgrades THEN upgrades + 1 ELSE upgrades
    /\ pc' = [pc EXCEPT ![p] = "converting"]
    /\ att' = [att EXCEPT ![p] = "draining"]
    /\ UNCHANGED lockHolder

DrainDone(p) ==
    /\ att[p] = "draining"
    /\ att' = [att EXCEPT ![p] = "uWGate"]
    /\ UNCHANGED <<pc, lockHolder, upgrades>>

TakeGateX(p) ==
    /\ att[p] = "uWGate" /\ ~GateSHeld /\ ~GateXHeld
    /\ att' = [att EXCEPT ![p] = "uGate"]
    /\ UNCHANGED <<pc, lockHolder, upgrades>>

TakeFirstTier(p) ==
    /\ att[p] = "uGate"
    /\ IF TakesReaderTier(p)
          THEN /\ ~ReaderSHeld /\ ~ReaderXHeld
               /\ att' = [att EXCEPT ![p] = "uRd"]
          ELSE /\ ~WriterSHeld /\ ~WriterXHeld
               /\ att' = [att EXCEPT ![p] = "uTiers"]
    /\ UNCHANGED <<pc, lockHolder, upgrades>>

TakeSecondTier(p) ==
    /\ att[p] = "uRd" /\ ~WriterSHeld /\ ~WriterXHeld
    /\ att' = [att EXCEPT ![p] = "uTiers"]
    /\ UNCHANGED <<pc, lockHolder, upgrades>>

BeginBody(p) ==
    /\ att[p] = "uTiers"
    /\ att' = [att EXCEPT ![p] = "uBody"]
    /\ UNCHANGED <<pc, lockHolder, upgrades>>

\* The upgrade ends and its handle with it.
EndUpgrade(p) ==
    /\ att[p] = "uBody"
    /\ att' = [att EXCEPT ![p] = "off"]
    /\ pc' = [pc EXCEPT ![p] = "exited"]
    /\ UNCHANGED <<lockHolder, upgrades>>

-----------------------------------------------------------------------------
(* The ways a wait or a hold ends other than by service, each behind its   *)
(* switch. None is fair: each may happen, and none must.                               *)

\* A handle waiting to attach, or an upgrader waiting for the gate or a tier, gives up
\* and lets go of whatever it holds; the handle is gone.
GiveUp(p) ==
    /\ Escapes
    /\ att[p] \in {"wGate", "hasGate", "rd", "uWGate", "uGate", "uRd"}
    /\ att' = [att EXCEPT ![p] = "off"]
    /\ pc' = [pc EXCEPT ![p] = "exited"]
    /\ UNCHANGED <<lockHolder, upgrades>>

\* A writer waiting for exclusion withdraws, or is refused, and stays attached.
Withdraw(p) ==
    /\ Escapes /\ pc[p] = "waiting"
    /\ pc' = [pc EXCEPT ![p] = "idle"]
    /\ UNCHANGED <<att, lockHolder, upgrades>>

\* A drain is cancelled, and the handle stays attached.
CancelDrain(p) ==
    /\ Escapes /\ att[p] = "draining"
    /\ att' = [att EXCEPT ![p] = "attached"]
    /\ pc' = [pc EXCEPT ![p] = "idle"]
    /\ UNCHANGED <<lockHolder, upgrades>>

\* The check, under the tiers it needs, refuses the handle, which lets them go.
RefuseAttach(p) ==
    /\ Refusals /\ att[p] = "tiers"
    /\ att' = [att EXCEPT ![p] = "off"]
    /\ pc' = [pc EXCEPT ![p] = "exited"]
    /\ UNCHANGED <<lockHolder, upgrades>>

\* An upgrade holding its tiers finds the schema moved and gives up, and its handle
\* with it.
UpgradeMoved(p) ==
    /\ Refusals /\ att[p] = "uTiers"
    /\ att' = [att EXCEPT ![p] = "off"]
    /\ pc' = [pc EXCEPT ![p] = "exited"]
    /\ UNCHANGED <<lockHolder, upgrades>>

\* EXTERNAL: a process dies, and the OS releases everything it holds.
Terminate(p) ==
    /\ Terminations /\ pc[p] \notin {"new", "exited"}
    /\ att' = [att EXCEPT ![p] = "off"]
    /\ pc' = [pc EXCEPT ![p] = "exited"]
    /\ lockHolder' = IF lockHolder = p THEN AcquisitionNone ELSE lockHolder
    /\ UNCHANGED upgrades

\* EXTERNAL: the host crashes, and every process that has started dies.
Crash ==
    /\ Terminations
    /\ att' = [p \in AcquisitionProcs |-> "off"]
    /\ pc' = [p \in AcquisitionProcs |-> IF pc[p] = "new" THEN "new" ELSE "exited"]
    /\ lockHolder' = AcquisitionNone
    /\ UNCHANGED upgrades

-----------------------------------------------------------------------------

Next ==
    \/ \E p \in AcquisitionProcs :
        \/ BeginAttach(p) \/ TakeGateS(p) \/ TakeReaderS(p) \/ DropGate(p)
        \/ TakeWriterS(p) \/ Admit(p) \/ Exit(p)
        \/ Request(p) \/ Lock(p) \/ Release(p)
        \/ StartUpgrade(p) \/ DrainDone(p) \/ TakeGateX(p) \/ TakeFirstTier(p)
        \/ TakeSecondTier(p) \/ BeginBody(p) \/ EndUpgrade(p)
        \/ GiveUp(p) \/ Withdraw(p) \/ CancelDrain(p) \/ RefuseAttach(p)
        \/ UpgradeMoved(p) \/ Terminate(p)
    \/ Crash

Spec == Init /\ [][Next]_vars

-----------------------------------------------------------------------------
(* Fairness.                                                               *)

\* A process's take of each resource. Each process waits for at most one thing at a
\* time and leaves a wait only by taking it, so fairness on the disjunction of a
\* process's takes is fairness on each, and one condition per process keeps the
\* formula small enough for TLC.
Resources == {"lock", "gateS", "gateX", "readerTier", "writerTier"}
Takes(p, rs) ==
    \/ "lock" \in rs /\ Lock(p)
    \/ "gateS" \in rs /\ TakeGateS(p)
    \/ "gateX" \in rs /\ TakeGateX(p)
    \/ "readerTier" \in rs /\ (TakeReaderS(p) \/ (TakeFirstTier(p) /\ TakesReaderTier(p)))
    \/ "writerTier" \in rs
       /\ \/ TakeWriterS(p)
          \/ TakeFirstTier(p) /\ ~TakesReaderTier(p)
          \/ TakeSecondTier(p)

\* The steps that are no one's choice once under way, each an I/O the contract
\* assumes completes; each is enabled from its own state alone, so fairness on the
\* disjunction is fairness on each.
Completes(p) == DropGate(p) \/ Admit(p) \/ DrainDone(p) \/ BeginBody(p) \/ EndUpgrade(p)

\* Every hold ends and every handle eventually detaches: the assumption this layer
\* makes of the one above it. Detaching is strongly fair because a request between
\* attachments interrupts it.
HoldsEnd == \A p \in AcquisitionProcs : WF_vars(Release(p)) /\ SF_vars(Exit(p))
FairIO == \A p \in AcquisitionProcs : WF_vars(Completes(p))

\* The contract's fairness: a take whose resource stays grantable to that process is
\* made, since a lock call whose lock stays grantable returns. Waiters are unordered.
GrantedTakes(rs) == \A p \in AcquisitionProcs : WF_vars(Takes(p, rs))

ContractSpec == Spec /\ HoldsEnd /\ FairIO /\ GrantedTakes(Resources)

\* Each condition dropped, as a control.
ContractSpecWithoutRelease ==
    Spec /\ (\A p \in AcquisitionProcs : SF_vars(Exit(p))) /\ FairIO /\ GrantedTakes(Resources)
ContractSpecWithoutIO == Spec /\ HoldsEnd /\ GrantedTakes(Resources)
ContractSpecWithoutLock == Spec /\ HoldsEnd /\ FairIO /\ GrantedTakes(Resources \ {"lock"})
ContractSpecWithoutGateS == Spec /\ HoldsEnd /\ FairIO /\ GrantedTakes(Resources \ {"gateS"})
ContractSpecWithoutGateX == Spec /\ HoldsEnd /\ FairIO /\ GrantedTakes(Resources \ {"gateX"})
ContractSpecWithoutReaderTier ==
    Spec /\ HoldsEnd /\ FairIO /\ GrantedTakes(Resources \ {"readerTier"})
ContractSpecWithoutWriterTier ==
    Spec /\ HoldsEnd /\ FairIO /\ GrantedTakes(Resources \ {"writerTier"})

\* Strong fairness on each acquisition: a take that is grantable again and again is
\* made. It implies the contract's weak fairness on each.
FairSpec ==
    Spec /\ HoldsEnd /\ FairIO /\ \A p \in AcquisitionProcs : SF_vars(Takes(p, Resources))

-----------------------------------------------------------------------------
(* Invariants.                                                             *)

\* Audience: internal.
TypeOK ==
    /\ att \in [AcquisitionProcs -> AttStates]
    /\ pc \in [AcquisitionProcs -> PcStates]
    /\ lockHolder \in AcquisitionProcs \cup {AcquisitionNone}
    /\ upgrades \in 0..MaxUpgrades

\* Audience: client. At most one process writes at a time. Shows through: no two
\* writes overlap.
OneWriterAtATime == \A p \in AcquisitionProcs : (pc[p] = "held") <=> (lockHolder = p)

\* Audience: internal.
\* The gate is held exclusively by at most one process, and then by no one shared.
GateIsExclusive ==
    /\ \A p, q \in AcquisitionProcs : HoldsGateX(p) /\ HoldsGateX(q) => p = q
    /\ GateXHeld => ~GateSHeld

\* Audience: internal.
\* Each tier is held exclusively by at most one process, and then by no one shared.
TiersAreExclusive ==
    /\ \A p, q \in AcquisitionProcs : HoldsReaderX(p) /\ HoldsReaderX(q) => p = q
    /\ \A p, q \in AcquisitionProcs : HoldsWriterX(p) /\ HoldsWriterX(q) => p = q
    /\ ReaderXHeld => ~ReaderSHeld
    /\ WriterXHeld => ~WriterSHeld

-----------------------------------------------------------------------------
(* Progress.                                                               *)

WaitingAtt == {"wGate", "hasGate", "rd", "uWGate", "uGate", "uRd"}
NobodyWaits == \A p \in AcquisitionProcs : pc[p] # "waiting" /\ att[p] \notin WaitingAtt
AnyAcq == \E p \in AcquisitionProcs : Takes(p, Resources)

\* Audience: internal.
\* The store as a whole makes progress: while anyone waits for a resource, some
\* resource is acquired again and again.
StoreMakesProgress == []<>NobodyWaits \/ []<><<AnyAcq>>_vars

\* A waiter that gives up or dies leaves its wait, which nothing obliges it to do.
AnyLeave == \/ \E p \in AcquisitionProcs : GiveUp(p) \/ Withdraw(p) \/ Terminate(p)
            \/ Crash

\* Audience: internal.
\* Where waiters may leave, the store makes progress or they go on leaving: while anyone
\* waits, some resource is acquired or some waiter leaves again and again. A waiter that
\* leaves for ever is not one the store failed to serve.
StoreMakesProgressOrWaitersLeave ==
    []<>NobodyWaits \/ []<><<AnyAcq \/ AnyLeave>>_vars

\* Audience: client. An upgrade that holds its tiers completes. Shows through: the
\* return of upgrade_schema.
AnUpgradeHoldingItsTiersCompletes ==
    \A p \in AcquisitionProcs : (att[p] = "uTiers") ~> (att[p] \notin {"uTiers", "uBody"})

\* Audience: client. A writer that waits for exclusion is eventually served. Shows
\* through: the return of a write.
AWaitingWriterIsServed ==
    \A p \in AcquisitionProcs : (pc[p] = "waiting") ~> (pc[p] # "waiting")

\* Audience: client. An upgrader that waits for the gate or its tiers is eventually
\* served. Shows through: the return of upgrade_schema.
AWaitingUpgraderIsServed ==
    \A p \in AcquisitionProcs :
        (att[p] \in {"uWGate", "uGate", "uRd"}) ~> (att[p] \notin {"uWGate", "uGate", "uRd"})

\* Audience: client. A handle that waits to attach is eventually admitted. Shows
\* through: the return of an attach.
AnAttachingHandleIsServed ==
    \A p \in AcquisitionProcs :
        (att[p] \in {"wGate", "hasGate", "rd"}) ~> (att[p] \notin {"wGate", "hasGate", "rd"})

-----------------------------------------------------------------------------
(* Witnesses: each is violated by a behaviour that shows its state is      *)
(* reachable, or that it goes on forever.                                  *)

\* Grants of writer exclusion eventually stop, which a behaviour with a grant in a
\* cycle violates.
Witness_GrantsGoOnForever == <>[][~(\E p \in AcquisitionProcs : Lock(p))]_vars

\* Admissions eventually stop, which a behaviour with an admission in a cycle violates.
Witness_AdmissionsGoOnForever == <>[][~(\E p \in AcquisitionProcs : Admit(p))]_vars

\* No upgrade ever holds its tiers, which a behaviour with an upgrade body violates.
Witness_AnUpgradeHoldsItsTiers == \A p \in AcquisitionProcs : att[p] # "uBody"

=============================================================================
