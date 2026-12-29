\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilitySyncTheorems --------------------
(***************************************************************************)
(* Universal synced-file invariant and theorem obligations.               *)
(***************************************************************************)
EXTENDS VfsDurabilitySyncProof, VfsDurabilityTypeTheorems, TLAPS

THEOREM SyncAction ==
    ASSUME NEW p \in Paths, p \in DOMAIN synced, Control = "none", SyncFile(p)
    PROVE synced'[p] = Data(live[p])
<1>1. synced' = [synced EXCEPT ![p] = Data(live[p])]
  BY DEF SyncFile
<1> QED
  BY <1>1

THEOREM SyncFileUnchanged ==
    ASSUME NEW p \in Paths, SyncFile(p)
    PROVE live' = live
  BY DEF SyncFile

THEOREM UpdateOther ==
    ASSUME NEW f, NEW p \in DOMAIN f, NEW q \in DOMAIN f, p # q, NEW value
    PROVE [f EXCEPT ![p] = value][q] = f[q]
  OBVIOUS

THEOREM SyncFileTarget ==
    ASSUME NEW p \in Paths, Control = "none", p \in DOMAIN synced, p \in DOMAIN durable,
           p \in DOMAIN same, SyncFile(p)
    PROVE live'[p] = live[p] /\ synced'[p] = Data(live[p]) /\
        same'[p] = (IF Parent(p) = 0 THEN TRUE ELSE same[p]) /\
        (IF Parent(p) = 0 THEN durable'[p] = live[p] /\ same'[p] = TRUE
         ELSE IF same[p] /\ durable[p].kind = "file" THEN durable'[p] = File(Data(live[p]))
              ELSE durable'[p] = durable[p])
  BY DEF SyncFile

THEOREM SyncFileOther ==
    ASSUME NEW p \in Paths, NEW q \in Paths, q # p, Control = "none",
           q \in DOMAIN synced, q \in DOMAIN pending, q \in DOMAIN same, q \in DOMAIN durable, SyncFile(p)
    PROVE live'[q] = live[q] /\ synced'[q] = synced[q] /\ pending'[q] = pending[q] /\
        same'[q] = same[q] /\ (durable'[q] = durable[q] \/ durable'[q] = Absent)
  BY UpdateOther DEF SyncFile, Below, Under

THEOREM NodeShapeInstance ==
    ASSUME NEW p \in Paths, NodeShape
    PROVE NodeShapeAt(p)
  BY DEF NodeShape

THEOREM SyncInitiation == Init => SyncInvariant
<1>1. Init => \A p \in Paths :
    live[p] = Absent /\ durable[p] = Absent /\ synced[p] = NoData /\
    pending[p] = "none" /\ ~same[p]
  BY DEF Init, Empty, NoPending, NoSame, NoStaging
<1>2. \A p \in Paths :
    live[p] = Absent /\ durable[p] = Absent /\ synced[p] = NoData /\ ~same[p] =>
        SyncLiveData(p) /\ SyncDurableData(p) /\ SyncParentNames(p)
  BY DEF SyncLiveData, SyncDurableData, SyncParentNames, SyncEligible, Absent, NoData, Entry
<1> QED
  BY <1>1, <1>2 DEF SyncInvariant, SyncFacts

THEOREM SyncFileLivePreserves ==
    ASSUME Control = "none", NodeShape, SyncInvariant, NEW p \in Paths,
           DOMAIN live = Paths, DOMAIN synced = Paths, DOMAIN pending = Paths, SyncFile(p)
    PROVE \A q \in Paths : SyncLiveData(q)'
<1> SUFFICES ASSUME NEW q \in Paths, q \in DOMAIN live, q \in DOMAIN synced, q \in DOMAIN pending
             PROVE SyncLiveData(q)'
  OBVIOUS
<1>a. CASE q = p
  <2>1. live'[p] = live[p] /\ live[p].kind = "file"
    BY SyncFileUnchanged DEF SyncFile
  <2>2. synced'[p] = Data(live[p])
    BY SyncAction
  <2>2a. NodeShape
    OBVIOUS
  <2>3. live[p] = File(Data(live[p]))
    BY <2>1, <2>2a, NodeShapeInstance DEF NodeShapeAt
  <2>4. pending'[p] = "none" => live'[p] = File(synced'[p])
    BY <2>1, <2>2, <2>3
  <2> QED
    BY <1>a, <2>4 DEF SyncLiveData
<1>b. CASE q # p
  <2>1. live'[q] = live[q] /\ synced'[q] = synced[q] /\ pending'[q] = pending[q]
    BY <1>b, UpdateOther DEF SyncFile
  <2> QED
    BY <1>b, <2>1 DEF SyncInvariant, SyncFacts, SyncLiveData
<1> QED
  BY <1>a, <1>b

THEOREM SyncParentsFromFacts ==
    (\A p \in Paths : SyncLiveData(p) /\ SyncDurableData(p)) => \A p \in Paths : SyncParentNames(p)
<1> SUFFICES ASSUME \A p \in Paths : SyncLiveData(p) /\ SyncDurableData(p),
                    NEW p \in Paths, Named(p, durable), SyncEligible(p)
             PROVE live[p] = durable[p]
  BY DEF SyncParentNames
<1>1. live[p].kind = "file" /\ durable[p] = File(synced[p])
  BY DEF SyncDurableData, SyncEligible
<1>2. live[p] = File(synced[p])
  BY <1>1 DEF SyncLiveData, SyncEligible
<1> QED
  BY <1>1, <1>2

THEOREM SyncFileDurablePreserves ==
    ASSUME Control = "none", NodeShape, SyncInvariant, NEW p \in Paths,
           DOMAIN synced = Paths, DOMAIN pending = Paths, DOMAIN same = Paths, DOMAIN durable = Paths, SyncFile(p)
    PROVE \A q \in Paths : SyncDurableData(q)'
<1> SUFFICES ASSUME NEW q \in Paths, SyncEligible(q)'
             PROVE live'[q].kind = "file" /\ durable'[q] = File(synced'[q])
  BY DEF SyncDurableData
<1>a. CASE q = p
  <2>0. same'[p] /\ durable'[p].kind = "file"
    BY <1>a DEF SyncEligible
  <2>1. live'[p] = live[p] /\ synced'[p] = Data(live[p]) /\
        same'[p] = (IF Parent(p) = 0 THEN TRUE ELSE same[p]) /\
        (IF Parent(p) = 0 THEN durable'[p] = live[p] /\ same'[p] = TRUE
         ELSE IF same[p] /\ durable[p].kind = "file" THEN durable'[p] = File(Data(live[p]))
              ELSE durable'[p] = durable[p])
    BY SyncFileTarget
  <2>2. live[p].kind = "file"
    BY DEF SyncFile
  <2>3. NodeShapeAt(p)
    BY NodeShapeInstance
  <2>4. live[p] = File(Data(live[p]))
    BY <2>2, <2>3 DEF NodeShapeAt
  <2>5. durable'[p] = File(Data(live[p]))
    BY <2>0, <2>1, <2>4 DEF File, Entry
  <2> QED
    BY <1>a, <2>1, <2>2, <2>5
<1>b. CASE q # p
  <2>1. live'[q] = live[q] /\ synced'[q] = synced[q] /\ pending'[q] = pending[q] /\
        same'[q] = same[q] /\ (durable'[q] = durable[q] \/ durable'[q] = Absent)
    BY <1>b, SyncFileOther
  <2>2. durable'[q] = durable[q]
    BY <2>1 DEF SyncEligible, Absent, Entry
  <2>3. SyncEligible(q)
    BY <2>1, <2>2 DEF SyncEligible
  <2>4. live[q].kind = "file" /\ durable[q] = File(synced[q])
    BY <2>3 DEF SyncInvariant, SyncFacts, SyncDurableData
  <2> QED
    BY <2>1, <2>2, <2>4
<1> QED
  BY <1>a, <1>b

THEOREM SyncFilePreserves ==
    Control = "none" /\ NodeShape /\ SyncInvariant /\ DOMAIN live = Paths /\
        DOMAIN synced = Paths /\ DOMAIN pending = Paths /\ DOMAIN same = Paths /\ DOMAIN durable = Paths /\
        (\E p \in Paths : SyncFile(p)) => SyncInvariant'
<1> SUFFICES ASSUME Control = "none", NodeShape, SyncInvariant, DOMAIN live = Paths,
                    DOMAIN synced = Paths, DOMAIN pending = Paths, DOMAIN same = Paths, DOMAIN durable = Paths,
                    NEW p \in Paths, SyncFile(p)
             PROVE SyncInvariant'
  OBVIOUS
<1>1. DOMAIN live = Paths /\ DOMAIN synced = Paths /\ DOMAIN pending = Paths
  OBVIOUS
<1>2. \A q \in Paths : SyncLiveData(q)'
  BY <1>1, SyncFileLivePreserves
<1>3. \A q \in Paths : SyncDurableData(q)'
  BY SyncFileDurablePreserves
<1>4. \A q \in Paths : SyncParentNames(q)'
  BY <1>2, <1>3 DEF SyncParentNames, SyncEligible, SyncLiveData, SyncDurableData
<1> QED
  BY <1>2, <1>3, <1>4 DEF SyncInvariant, SyncFacts

THEOREM SyncDirLiveFact ==
    ASSUME NEW p \in Paths, NEW q \in Paths, SyncDir(p), live[q].kind = "file"
    PROVE live'[q] = live[q] /\ synced'[q] = synced[q] /\ pending'[q] = pending[q]
  BY DEF SyncDir, Absent, Entry

THEOREM SyncDirLivePreserves ==
    ASSUME SyncInvariant, NEW p \in Paths, SyncDir(p)
    PROVE \A q \in Paths : SyncLiveData(q)'
<1> SUFFICES ASSUME NEW q \in Paths, live'[q].kind = "file", pending'[q] = "none", synced'[q].kind = "data"
             PROVE live'[q] = File(synced'[q])
  BY DEF SyncLiveData
<1>1. live'[q] = live[q]
  BY DEF SyncDir
<1>2. live'[q] = live[q] /\ synced'[q] = synced[q] /\ pending'[q] = pending[q]
  BY <1>1, SyncDirLiveFact
<1> QED
  BY <1>2 DEF SyncInvariant, SyncFacts, SyncLiveData

THEOREM SyncDirDurableFact ==
    ASSUME NEW p \in Paths, NEW q \in Paths, SyncDir(p)
    PROVE live'[q] = live[q] /\
        (IF Parent(q) = p /\ live[q].kind = "file" /\ synced[q].kind = "data"
         THEN durable'[q] = File(synced[q]) /\ synced'[q] = synced[q] /\
              pending'[q] = pending[q] /\ same'[q] = TRUE
         ELSE durable'[q] = durable[q] \/ durable'[q] = Absent \/ durable'[q] = Directory \/
              (durable'[q] = File(Unknown) /\ synced'[q] = synced[q] /\ synced[q].kind # "data"))
  BY DEF SyncDir, Absent, Directory, Entry

THEOREM SyncDirDurablePreserves ==
    ASSUME SyncInvariant, NEW p \in Paths, SyncDir(p)
    PROVE \A q \in Paths : SyncDurableData(q)'
<1> SUFFICES ASSUME NEW q \in Paths, SyncEligible(q)'
             PROVE live'[q].kind = "file" /\ durable'[q] = File(synced'[q])
  BY DEF SyncDurableData
<1>1. live'[q] = live[q] /\
      (IF Parent(q) = p /\ live[q].kind = "file" /\ synced[q].kind = "data"
       THEN durable'[q] = File(synced[q]) /\ synced'[q] = synced[q] /\
            pending'[q] = pending[q] /\ same'[q] = TRUE
       ELSE durable'[q] = durable[q] \/ durable'[q] = Absent \/ durable'[q] = Directory \/
            (durable'[q] = File(Unknown) /\ synced'[q] = synced[q] /\ synced[q].kind # "data"))
  BY SyncDirDurableFact
<1>2. CASE Parent(q) = p /\ live[q].kind = "file" /\ synced[q].kind = "data"
  <2> QED
    BY <1>1, <1>2
<1>3. CASE ~(Parent(q) = p /\ live[q].kind = "file" /\ synced[q].kind = "data")
  <2>1. durable'[q] = durable[q]
    BY <1>1, <1>3 DEF SyncEligible, Absent, Directory, Entry
  <2>2. synced'[q] = synced[q] /\ pending'[q] = pending[q] /\ same'[q] = same[q]
    BY <1>3, <2>1 DEF SyncDir, SyncEligible, Absent, Directory, Entry
  <2>3. SyncEligible(q)
    BY <2>1, <2>2 DEF SyncEligible
  <2>4. live[q].kind = "file" /\ durable[q] = File(synced[q])
    BY <2>3 DEF SyncInvariant, SyncFacts, SyncDurableData
  <2> QED
    BY <1>1, <2>1, <2>2, <2>4
<1> QED
  BY <1>2, <1>3

THEOREM SyncDirPreserves ==
    Control = "none" /\ SyncInvariant /\ (\E p \in Paths : SyncDir(p)) => SyncInvariant'
<1> SUFFICES ASSUME Control = "none", SyncInvariant, NEW p \in Paths, SyncDir(p)
             PROVE SyncInvariant'
  OBVIOUS
<1>1. \A q \in Paths : SyncLiveData(q)'
  BY SyncDirLivePreserves
<1>2. \A q \in Paths : SyncDurableData(q)'
  BY SyncDirDurablePreserves
<1>3. \A q \in Paths : SyncParentNames(q)'
  BY <1>1, <1>2 DEF SyncParentNames, SyncEligible, SyncLiveData, SyncDurableData
<1> QED
  BY <1>1, <1>2, <1>3 DEF SyncInvariant, SyncFacts

THEOREM SyncSettled ==
    ASSUME NEW p \in Paths, SyncInvariant, SyncEligible(p)
    PROVE live[p] = durable[p]
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncEligible

THEOREM SyncCrashConsequent ==
    Control = "none" /\ NodeShape /\ SyncInvariant /\ Crash => SyncedFileCrash
<1> SUFFICES ASSUME Control = "none", NodeShape, SyncInvariant, Crash, NEW p \in Paths,
                    Named(p, durable), SyncEligible(p)
             PROVE live'[p] = durable[p]
  BY DEF SyncedFileCrash, SyncEligible
<1>1. live[p] = durable[p]
  BY SyncSettled
<1>1a. NodeShape
  OBVIOUS
<1>1b. NodeShapeAt(p)
  BY <1>1a, NodeShapeInstance
<1>2. staging[p].kind # "data"
  BY <1>1b DEF NodeShapeAt, SyncEligible, Absent, Entry
<1>3. CrashSyncChoice(p, live'[p])
  BY CrashMembers, SyncChoice
<1> QED
  BY <1>1, <1>2, <1>3 DEF CrashSyncChoice, SyncEligible

THEOREM SyncActionFromInvariant ==
    Control = "none" /\ NodeShape /\ SyncInvariant /\ DOMAIN synced = Paths =>
        SyncedFileStep /\ (Crash => SyncedFileCrash)
  BY SyncAction, SyncCrashConsequent DEF SyncedFileStep

THEOREM SyncedFileTheorem ==
    ASSUME Control = "none"
    PROVE [] (SyncInvariant /\ NodeShape /\ DOMAIN synced = Paths) => SyncedFileSurvives
<1>1. SyncInvariant /\ NodeShape /\ DOMAIN synced = Paths => SyncedFileStep /\ (Crash => SyncedFileCrash)
  BY SyncActionFromInvariant
<1> QED
  BY PTL, <1>1 DEF SyncedFileSurvives

THEOREM SyncInduction == Control = "none" /\ NodeShape /\ SyncInvariant /\
    DOMAIN live = Paths /\ DOMAIN synced = Paths /\ DOMAIN pending = Paths /\
    DOMAIN same = Paths /\ DOMAIN durable = Paths /\ Next => SyncInvariant'
<1> SUFFICES ASSUME Control = "none", NodeShape, SyncInvariant,
                    DOMAIN live = Paths, DOMAIN synced = Paths, DOMAIN pending = Paths,
                    DOMAIN same = Paths, DOMAIN durable = Paths, Next
             PROVE SyncInvariant'
  OBVIOUS
<1>1. (\E p \in Paths : CreateDir(p)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, CreateDir, NewName, NoData, Directory, Entry
<1>1a. (\E p \in Paths : CreateDirAll(p)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, CreateDirAll, NoData, Directory, Entry
<1>2. (\E p \in Paths, value \in Values : Write(p, value) \/ PublishNew(p, value)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, Write, PublishNew
<1>3. (\E p \in Paths, suffix \in Values : AppendFile(p, suffix)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, AppendFile
<1>4. (\E p \in Paths, len \in 0..MaxLen : Truncate(p, len)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, Truncate
<1>5. (\E from, to \in Paths : Copy(from, to)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, Copy
<1>6. (\E p \in Paths : RemoveFile(p)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, RemoveFile
<1>6a. (\E p \in Paths : RemoveDir(p)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, RemoveDir, Absent, Entry
<1>6b. (\E p \in Paths : RemoveTree(p)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, RemoveTree, Absent, Entry
<1>7. (\E p \in Paths : SyncFile(p)) => SyncInvariant'
  BY SyncFilePreserves
<1>8. (\E p \in Paths : SyncDir(p)) => SyncInvariant'
  BY SyncDirPreserves
<1>9. (\E move \in AvailableMoves : Move(move)) => SyncInvariant'
  BY DEF SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
         SyncEligible, Move
<1>10. Crash => SyncInvariant'
  <2> SUFFICES ASSUME Crash PROVE SyncInvariant'
    OBVIOUS
  <2>1. NodeShape'
    BY CrashNodeShape
  <2>2. pending' = NoPending /\ durable' = live' /\ synced' = [q \in Paths |-> Data(live'[q])]
    BY DEF Crash
  <2> SUFFICES ASSUME NEW q \in Paths PROVE SyncLiveData(q)' /\ SyncDurableData(q)' /\ SyncParentNames(q)'
    BY DEF SyncInvariant, SyncFacts
  <2>3. NodeShapeAt(q)'
    BY <2>1 DEF NodeShape
  <2> QED
    BY <2>2, <2>3 DEF SyncLiveData, SyncDurableData, SyncParentNames, SyncEligible, NodeShapeAt,
       NoPending
<1> QED
  BY <1>1, <1>1a, <1>2, <1>3, <1>4, <1>5, <1>6, <1>6a, <1>6b,
     <1>7, <1>8, <1>9, <1>10 DEF Next

THEOREM SyncStep ==
    ASSUME Control = "none"
    PROVE TypeInvariant /\ SyncInvariant /\ [Next]_vars => SyncInvariant'
<1> SUFFICES ASSUME TypeInvariant, SyncInvariant, [Next]_vars PROVE SyncInvariant'
  OBVIOUS
<1>1. NodeShape /\ StateDomains
  BY ShapeFromTypes, TypeInvariantUnfold DEF TypedState
<1>2. CASE Next
  BY <1>1, <1>2, SyncInduction DEF StateDomains
<1>3. CASE UNCHANGED vars
  BY <1>3 DEF vars, SyncInvariant, SyncFacts, SyncLiveData, SyncDurableData, SyncParentNames,
     SyncEligible, Named
<1> QED
  BY <1>2, <1>3

THEOREM SyncAlways ==
    ASSUME Control = "none"
    PROVE Spec => [](TypeInvariant /\ SyncInvariant)
  BY PTL, TypesInit, TypesStep, SyncInitiation, SyncStep DEF Spec

THEOREM SyncedFileFromSpec ==
    ASSUME Control = "none"
    PROVE Spec => SyncedFileSurvives
<1>1. TypeInvariant /\ SyncInvariant => SyncInvariant /\ NodeShape /\ DOMAIN synced = Paths
  BY ShapeFromTypes, TypeInvariantUnfold DEF TypedState, StateDomains
<1>2. [](SyncInvariant /\ NodeShape /\ DOMAIN synced = Paths) => SyncedFileSurvives
  BY SyncedFileTheorem
<1> QED
  BY PTL, SyncAlways, <1>1, <1>2

=============================================================================
