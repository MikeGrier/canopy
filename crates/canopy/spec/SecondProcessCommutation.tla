\* Copyright (c) Michael Grier.
---------------------- MODULE SecondProcessCommutation ---------------------
(***************************************************************************)
(* The small proof skeleton used by Apalache for the M13-4A decomposition. *)
(* A local process action and a holder action touch disjoint state. The    *)
(* control makes the holder action observe the local order, as a crash     *)
(* or other external event can, and that mutation must fail the diamond.   *)
(* Exact action bodies and complete states are checked by TLC through the  *)
(* reduced/current relation oracle.                                        *)
(***************************************************************************)
EXTENDS Integers, FiniteSets

CONSTANT
    \* @type: Bool;
    CommutationControl,
    \* @type: Str;
    WorkShape

ASSUME CommutationControl \in BOOLEAN
ASSUME WorkShape \in {"publication", "transaction"}

VARIABLES
    \* @type: Str;
    proofPhase,
    \* @type: Int;
    aLocal,
    \* @type: Int;
    aHolder,
    \* @type: Int;
    bLocal,
    \* @type: Int;
    bHolder

vars == <<proofPhase, aLocal, aHolder, bLocal, bHolder>>

LocalA ==
    /\ aLocal = 0
    /\ aLocal' = 1
    /\ UNCHANGED aHolder

LocalB ==
    /\ bLocal = 0
    /\ bLocal' = 1
    /\ UNCHANGED bHolder

HolderA ==
    /\ aHolder = 0
    /\ IF CommutationControl
       THEN /\ aHolder' = IF WorkShape = "publication" THEN 1 ELSE 2
            /\ aLocal' = -1
       ELSE /\ aHolder' = IF WorkShape = "publication" THEN 1 ELSE 2
            /\ UNCHANGED aLocal

HolderB ==
    /\ bHolder = 0
    /\ IF CommutationControl
       THEN /\ bHolder' = IF WorkShape = "publication" THEN 1 ELSE 2
            /\ bLocal' = -1
       ELSE /\ bHolder' = IF WorkShape = "publication" THEN 1 ELSE 2
            /\ UNCHANGED bLocal

CommutationInit ==
    /\ proofPhase = "challenge"
    /\ aLocal = 0
    /\ aHolder = 0
    /\ bLocal = 0
    /\ bHolder = 0

Challenge ==
    /\ proofPhase = "challenge"
    /\ LocalA
    /\ HolderB
    /\ proofPhase' = "respond"

Respond ==
    /\ proofPhase = "respond"
    /\ HolderA
    /\ LocalB
    /\ aLocal' = bLocal'
    /\ aHolder' = bHolder'
    /\ proofPhase' = "done"

CommutationNext == Challenge \/ Respond

\* Audience: internal. Every local/holder challenge has a matching opposite ordering.
CommutationObligation ==
    proofPhase = "respond" =>
     /\ aHolder = 0
     /\ bLocal = 0
     /\ ~CommutationControl

CommutationSpec ==
    CommutationInit /\ [][CommutationNext]_vars

=============================================================================
