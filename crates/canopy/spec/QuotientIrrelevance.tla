\* Copyright (c) Michael Grier.
----------------------- MODULE QuotientIrrelevance ------------------------
(***************************************************************************)
(* A small per-family diamond for values the quotient identifies without  *)
(* a bijection. The full-model answer and predicate agreement stay in the  *)
(* QuotientSoundness TLC product.                                         *)
(***************************************************************************)
EXTENDS Integers, FiniteSets

CONSTANTS
    \* @type: Str;
    ActionFamily,
    \* @type: Str;
    Distinction,
    \* @type: Str;
    IrrelevanceControl

ASSUME ActionFamily \in {"coordination", "publication", "recovery", "transaction"}
ASSUME Distinction \in
    {"garbageLive", "garbageDur", "stale", "forgotten", "older",
     "shared", "cache", "intent", "ready", "intervened"}
ASSUME IrrelevanceControl \in {"none", "hide-fence", "hide-intent-while-waiting"}

VARIABLES
    \* @type: Int;
    valueA,
    \* @type: Int;
    valueB,
    \* @type: Bool;
    relevantA,
    \* @type: Bool;
    relevantB,
    \* @type: Bool;
    fenceA,
    \* @type: Bool;
    fenceB,
    \* @type: Int;
    outputA,
    \* @type: Int;
    outputB,
    \* @type: Str;
    lastActionA,
    \* @type: Str;
    lastActionB

ivars ==
    <<valueA, valueB, relevantA, relevantB, fenceA, fenceB,
      outputA, outputB, lastActionA, lastActionB>>

\* The full model's perturbation predicates choose only states where these values are outside
\* the action's read window. The request-intent control deliberately puts it inside that window.
InitiallyIrrelevant ==
    IrrelevanceControl # "hide-intent-while-waiting"

IrrelevanceInit ==
    /\ valueA = 0
    /\ valueB = 1
    /\ relevantA = ~InitiallyIrrelevant
    /\ relevantB = ~InitiallyIrrelevant
    /\ fenceA = FALSE
    /\ fenceB = IF IrrelevanceControl = "hide-fence" THEN TRUE ELSE FALSE
    /\ outputA = 0
    /\ outputB = 0
    /\ lastActionA = "none"
    /\ lastActionB = "none"

ObservedA ==
    IF relevantA THEN valueA
    ELSE IF IrrelevanceControl = "hide-fence" /\ fenceA THEN 9
    ELSE 0

ObservedB ==
    IF relevantB THEN valueB
    ELSE IF IrrelevanceControl = "hide-fence" /\ fenceB THEN 9
    ELSE 0

FamilyStep ==
    \/ ActionFamily = "coordination"
       /\ outputA' = ObservedA
       /\ outputB' = ObservedB
    \/ ActionFamily = "publication"
       /\ outputA' = 2 + ObservedA
       /\ outputB' = 2 + ObservedB
    \/ ActionFamily = "recovery"
       /\ outputA' = 4 + ObservedA
       /\ outputB' = 4 + ObservedB
    \/ ActionFamily = "transaction"
       /\ outputA' = 6 + ObservedA
       /\ outputB' = 6 + ObservedB

IrrelevanceNext ==
    /\ FamilyStep
    /\ lastActionA' = ActionFamily
    /\ lastActionB' = ActionFamily
    /\ UNCHANGED <<valueA, valueB, relevantA, relevantB, fenceA, fenceB>>

\* The quotient keeps the value only while an action reads it. Under the request-intent
\* control, that input is deliberately hidden while a waiter needs it.
ViewValueA ==
    IF relevantA /\ IrrelevanceControl # "hide-intent-while-waiting"
    THEN valueA ELSE 0
ViewValueB ==
    IF relevantB /\ IrrelevanceControl # "hide-intent-while-waiting"
    THEN valueB ELSE 0

ViewA ==
    <<ViewValueA, IF IrrelevanceControl = "hide-fence" THEN FALSE ELSE fenceA,
      outputA>>
ViewB ==
    <<ViewValueB, IF IrrelevanceControl = "hide-fence" THEN FALSE ELSE fenceB,
      outputB>>

\* @type: () => <<Bool, Bool, Bool, Bool, Bool, Bool>>;
StateFactsA ==
    <<relevantA, fenceA, outputA = outputA,
      Distinction \in {"garbageLive", "garbageDur", "stale", "forgotten",
                       "older", "shared", "cache", "intent", "ready", "intervened"},
      ActionFamily \in {"coordination", "publication", "recovery", "transaction"},
      IrrelevanceControl \in {"none", "hide-fence", "hide-intent-while-waiting"}>>
\* @type: () => <<Bool, Bool, Bool, Bool, Bool, Bool>>;
StateFactsB ==
    <<relevantB, fenceB, outputB = outputB,
      Distinction \in {"garbageLive", "garbageDur", "stale", "forgotten",
                       "older", "shared", "cache", "intent", "ready", "intervened"},
      ActionFamily \in {"coordination", "publication", "recovery", "transaction"},
      IrrelevanceControl \in {"none", "hide-fence", "hide-intent-while-waiting"}>>

StepFactsA == <<lastActionA, ActionFamily, outputA>>
StepFactsB == <<lastActionB, ActionFamily, outputB>>

\* Audience: internal. A same-family step has a view-equal successor with matching facts.
IrrelevanceObligation ==
    /\ ViewA = ViewB
    /\ StateFactsA = StateFactsB
    /\ StepFactsA = StepFactsB

IrrelevanceSpec ==
    IrrelevanceInit /\ [][IrrelevanceNext]_ivars

=============================================================================
