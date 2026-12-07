\* Copyright (c) Michael Grier.
------------------- MODULE QuotientOverApproximation ----------------------
(***************************************************************************)
(* Every unreduced action maps to a quotient action after recovery-request *)
(* use of the bounded request counter is erased.                            *)
(***************************************************************************)
EXTENDS Integers, FiniteSets

CONSTANTS
    \* @type: Str;
    ActionFamily,
    \* @type: Bool;
    ErasureControl

ASSUME ActionFamily \in {"coordination", "publication", "recovery", "transaction"}
ASSUME ErasureControl \in BOOLEAN

VARIABLES
    \* @type: Int;
    requestsRaw,
    \* @type: Int;
    ordinaryRaw,
    \* @type: Int;
    requestsQuotient,
    \* @type: Int;
    ordinaryQuotient,
    \* @type: Int;
    writesRaw,
    \* @type: Int;
    writesQuotient,
    \* @type: Str;
    recoveryIntentRaw,
    \* @type: Str;
    recoveryIntentQuotient,
    \* @type: Str;
    lastActionRaw,
    \* @type: Str;
    lastActionQuotient

ovars ==
    <<requestsRaw, ordinaryRaw, requestsQuotient, ordinaryQuotient,
      writesRaw, writesQuotient, recoveryIntentRaw, recoveryIntentQuotient,
      lastActionRaw, lastActionQuotient>>

OverApproximationInit ==
    /\ requestsRaw = 0
    /\ ordinaryRaw = 0
    /\ requestsQuotient = 0
    /\ ordinaryQuotient = 0
    /\ writesRaw = 0
    /\ writesQuotient = 0
    /\ recoveryIntentRaw = "none"
    /\ recoveryIntentQuotient = "none"
    /\ lastActionRaw = "none"
    /\ lastActionQuotient = "none"

RawRequest ==
    /\ ActionFamily = "recovery"
    /\ requestsRaw' = IF ErasureControl THEN requestsRaw + 1 ELSE requestsRaw
    /\ ordinaryRaw' = ordinaryRaw
    /\ recoveryIntentRaw' = "recovery"
    /\ lastActionRaw' = "recovery"
    /\ UNCHANGED writesRaw

QuotientRequest ==
    /\ ActionFamily = "recovery"
    /\ requestsQuotient' = requestsQuotient
    /\ ordinaryQuotient' = ordinaryQuotient
    /\ recoveryIntentQuotient' = "recovery"
    /\ lastActionQuotient' = "recovery"
    /\ UNCHANGED writesQuotient

OrdinaryAction ==
    /\ ActionFamily # "recovery"
    /\ requestsRaw' = requestsRaw + 1
    /\ ordinaryRaw' = ordinaryRaw + 1
    /\ requestsQuotient' = requestsQuotient + 1
    /\ ordinaryQuotient' = ordinaryQuotient + 1
    /\ recoveryIntentRaw' = "ordinary"
    /\ recoveryIntentQuotient' = "ordinary"
    /\ lastActionRaw' = ActionFamily
    /\ lastActionQuotient' = ActionFamily
    /\ UNCHANGED <<writesRaw, writesQuotient>>

WriteAction ==
    /\ ActionFamily \in {"publication", "transaction"}
    /\ writesRaw' = writesRaw + 1
    /\ writesQuotient' = writesQuotient + 1
    /\ lastActionRaw' = ActionFamily
    /\ lastActionQuotient' = ActionFamily
    /\ UNCHANGED <<requestsRaw, ordinaryRaw, requestsQuotient, ordinaryQuotient,
                   recoveryIntentRaw, recoveryIntentQuotient>>

OverApproximationNext ==
    \/ RawRequest /\ QuotientRequest
    \/ OrdinaryAction
    \/ WriteAction

\* @type: () => <<Bool, Bool, Bool>>;
OverApproximationView ==
    <<ordinaryRaw = ordinaryQuotient, writesRaw = writesQuotient,
      recoveryIntentRaw = recoveryIntentQuotient>>

\* Audience: internal. The erased raw transition is represented by one quotient transition.
RecoveryBudgetOverApproximation ==
    /\ ordinaryRaw = ordinaryQuotient
    /\ writesRaw = writesQuotient
    /\ recoveryIntentRaw = recoveryIntentQuotient
    /\ requestsRaw = requestsQuotient
    /\ lastActionRaw = lastActionQuotient

OverApproximationSpec ==
    OverApproximationInit /\ [][OverApproximationNext]_ovars

=============================================================================
