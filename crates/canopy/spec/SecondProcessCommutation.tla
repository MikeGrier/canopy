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
    \* @type: Bool;
    EndpointControl,
    \* @type: Str;
    WorkShape

ASSUME CommutationControl \in BOOLEAN
ASSUME EndpointControl \in BOOLEAN
ASSUME WorkShape \in {"publication", "transaction", "staging"}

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

LocalBReady == bLocal = 0
HolderAReady == aHolder = 0

LocalB ==
    /\ LocalBReady
    /\ bLocal' = 1
    /\ UNCHANGED bHolder

HolderA ==
    /\ HolderAReady
    /\ IF CommutationControl
       THEN /\ aHolder' = CASE WorkShape = "publication" -> 1
                            [] WorkShape = "transaction" -> 2
                            [] OTHER -> 3
            /\ aLocal' = -1
       ELSE /\ aHolder' = (CASE WorkShape = "publication" -> 1
                            [] WorkShape = "transaction" -> 2
                            [] OTHER -> 3) + IF EndpointControl THEN 1 ELSE 0
            /\ UNCHANGED aLocal

HolderB ==
    /\ bHolder = 0
    /\ IF CommutationControl
       THEN /\ bHolder' = CASE WorkShape = "publication" -> 1
                            [] WorkShape = "transaction" -> 2
                            [] OTHER -> 3
            /\ bLocal' = -1
       ELSE /\ bHolder' = CASE WorkShape = "publication" -> 1
                            [] WorkShape = "transaction" -> 2
                            [] OTHER -> 3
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
    /\ proofPhase' = "done"

CommutationNext == Challenge \/ Respond

\* Audience: internal. Every local/holder challenge has a matching opposite ordering.
CommutationObligation ==
    /\ (proofPhase = "respond" => (aLocal = 1 /\ HolderAReady /\ LocalBReady))
    /\ (proofPhase = "done" => (aLocal = bLocal /\ aHolder = bHolder))

CommutationSpec ==
    CommutationInit /\ [][CommutationNext]_vars

=============================================================================
