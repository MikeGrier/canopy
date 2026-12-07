\* Copyright (c) Michael Grier.
------------------------ MODULE QuotientRenaming -------------------------
(***************************************************************************)
(* Small action-family diamonds for the quotient's two renamings. The    *)
(* complete model remains the TLC oracle in QuotientSoundness; this       *)
(* module checks every action family without inlining the 90-variable     *)
(* publication state.                                                       *)
(***************************************************************************)
EXTENDS Integers, FiniteSets

CONSTANTS
    \* @type: Str;
    ActionFamily,
    \* @type: Str;
    RenamingKind,
    \* @type: Bool;
    LiteralControl

ASSUME ActionFamily \in {"coordination", "publication", "recovery", "transaction"}
ASSUME RenamingKind \in {"version", "count", "cells"}
ASSUME LiteralControl \in BOOLEAN

NoVal == -1

VARIABLES
    \* @type: Int;
    genA,
    \* @type: Int;
    rememberedA,
    \* @type: Int;
    storedA,
    \* @type: Int;
    countA,
    \* @type: Int;
    savedA,
    \* @type: Int;
    sampleA,
    \* @type: Int;
    aA,
    \* @type: Int;
    bA,
    \* @type: Int;
    stageA,
    \* @type: Int;
    ptgtA,
    \* @type: Int;
    genB,
    \* @type: Int;
    rememberedB,
    \* @type: Int;
    storedB,
    \* @type: Int;
    countB,
    \* @type: Int;
    savedB,
    \* @type: Int;
    sampleB,
    \* @type: Int;
    aB,
    \* @type: Int;
    bB,
    \* @type: Int;
    stageB,
    \* @type: Int;
    ptgtB,
    \* @type: Str;
    lastActionA,
    \* @type: Str;
    lastActionB

\* @type: () => <<Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Int, Str, Str>>;
rvars ==
    <<genA, rememberedA, storedA, countA, savedA, sampleA,
      aA, bA, stageA, ptgtA,
      genB, rememberedB, storedB, countB, savedB, sampleB,
      aB, bB, stageB, ptgtB, lastActionA, lastActionB>>

VersionShift(value) == IF value = NoVal THEN NoVal ELSE value + 3
CountShift(value) == IF value = NoVal THEN NoVal ELSE value + 2

RenamedGen == IF RenamingKind = "version" THEN VersionShift(genA) ELSE genA
RenamedRemembered ==
    IF RenamingKind = "version" THEN VersionShift(rememberedA) ELSE rememberedA
RenamedStored ==
    IF RenamingKind = "version" THEN VersionShift(storedA) ELSE storedA
RenamedCount == IF RenamingKind = "count" THEN CountShift(countA) ELSE countA
RenamedSaved == IF RenamingKind = "count" THEN CountShift(savedA) ELSE savedA
RenamedSample == IF RenamingKind = "count" THEN CountShift(sampleA) ELSE sampleA
RenamedA == IF RenamingKind = "cells" THEN aA + 1 ELSE aA
RenamedBA == IF RenamingKind = "cells" THEN bA + 1 ELSE bA
RenamedStage == IF RenamingKind = "cells" /\ stageA # 0 THEN stageA + 1 ELSE stageA
RenamedPtgt == IF RenamingKind = "cells" /\ ptgtA # 0 THEN ptgtA + 1 ELSE ptgtA

RenamingInit ==
    /\ genA = 0 /\ rememberedA = 0 /\ storedA = 0
    /\ countA = 2 /\ savedA = 0 /\ sampleA = 2
    /\ aA = 4 /\ bA = 4 /\ stageA = 4 /\ ptgtA = 4
    /\ genB = RenamedGen
    /\ rememberedB = RenamedRemembered
    /\ storedB = RenamedStored
    /\ countB = RenamedCount
    /\ savedB = RenamedSaved
    /\ sampleB = RenamedSample
    /\ aB = RenamedA
    /\ bB = RenamedBA
    /\ stageB = RenamedStage
    /\ ptgtB = RenamedPtgt
    /\ lastActionA = "none"
    /\ lastActionB = "none"

CoordinationAction ==
    ActionFamily = "coordination"
    /\ genA' = genA + 1
    /\ rememberedA' = genA'
    /\ genB' = genB + 1
    /\ rememberedB' = genB'
    /\ lastActionA' = "coordination"
    /\ lastActionB' = "coordination"
    /\ UNCHANGED <<storedA, countA, savedA, sampleA, aA, bA, stageA, ptgtA,
                   storedB, countB, savedB, sampleB, aB, bB, stageB, ptgtB>>

PublicationAction ==
    /\ ActionFamily = "publication"
    /\ storedA' = IF (LiteralControl /\ genA = 0) THEN 1 ELSE genA
    /\ storedB' = IF (LiteralControl /\ genB = 0) THEN 1 ELSE genB
    /\ lastActionA' = "publication"
    /\ lastActionB' = "publication"
    /\ UNCHANGED <<genA, rememberedA, countA, savedA, sampleA, aA, bA, stageA, ptgtA,
                   genB, rememberedB, countB, savedB, sampleB, aB, bB, stageB, ptgtB>>

RecoveryAction ==
    /\ ActionFamily = "recovery"
    /\ countA' = countA + 2
    /\ savedA' = IF LiteralControl /\ countA = 2 THEN 2 ELSE countA'
    /\ sampleA' = countA'
    /\ countB' = countB + 2
    /\ savedB' = IF LiteralControl /\ countB = 2 THEN 2 ELSE countB'
    /\ sampleB' = countB'
    /\ lastActionA' = "recovery"
    /\ lastActionB' = "recovery"
    /\ UNCHANGED <<genA, rememberedA, storedA, aA, bA, stageA, ptgtA,
                   genB, rememberedB, storedB, aB, bB, stageB, ptgtB>>

TransactionAction ==
    ActionFamily = "transaction"
    /\ aA' = aA + 1 /\ bA' = bA + 1
    /\ stageA' = stageA + 1 /\ ptgtA' = ptgtA + 1
    /\ aB' = aB + 1 /\ bB' = bB + 1
    /\ stageB' = stageB + 1 /\ ptgtB' = ptgtB + 1
    /\ lastActionA' = "transaction"
    /\ lastActionB' = "transaction"
    /\ UNCHANGED <<genA, rememberedA, storedA, countA, savedA, sampleA,
                   genB, rememberedB, storedB, countB, savedB, sampleB>>

RenamingNext ==
    CoordinationAction \/ PublicationAction \/ RecoveryAction \/ TransactionAction

RenamedState ==
    /\ genB = RenamedGen
    /\ rememberedB = RenamedRemembered
    /\ storedB = RenamedStored
    /\ countB = RenamedCount
    /\ savedB = RenamedSaved
    /\ sampleB = RenamedSample
    /\ aB = RenamedA
    /\ bB = RenamedBA
    /\ stageB = RenamedStage
    /\ ptgtB = RenamedPtgt

\* @type: () => <<Bool, Bool, Bool, Bool, Bool, Bool>>;
StateFactsA ==
    <<rememberedA = genA, storedA <= genA, savedA <= countA,
      sampleA = countA, aA = bA, stageA = ptgtA>>
\* @type: () => <<Bool, Bool, Bool, Bool, Bool, Bool>>;
StateFactsB ==
    <<rememberedB = genB, storedB <= genB, savedB <= countB,
      sampleB = countB, aB = bB, stageB = ptgtB>>

\* @type: () => <<Int, Int, Int, Int, Int, Int, Int, Int>>;
ViewA ==
    <<rememberedA - genA, storedA - genA, countA % 2,
      savedA - countA, sampleA - countA, aA - bA, stageA - aA, ptgtA - aA>>
\* @type: () => <<Int, Int, Int, Int, Int, Int, Int, Int>>;
ViewB ==
    <<rememberedB - genB, storedB - genB, countB % 2,
      savedB - countB, sampleB - countB, aB - bB, stageB - aB, ptgtB - aB>>

\* @type: () => <<Str, Str, Bool>>;
StepFactsA ==
    <<lastActionA, ActionFamily,
      lastActionA # "none" /\ lastActionA = ActionFamily>>
\* @type: () => <<Str, Str, Bool>>;
StepFactsB ==
    <<lastActionB, ActionFamily,
      lastActionB # "none" /\ lastActionB = ActionFamily>>

\* Audience: internal. The explicit same-action step preserves the checked renaming, view and facts.
RenamingEquivariance ==
    RenamedState /\ StateFactsA = StateFactsB
    /\ ViewA = ViewB /\ StepFactsA = StepFactsB

RenamingSpec ==
    RenamingInit /\ [][RenamingNext]_rvars

=============================================================================
