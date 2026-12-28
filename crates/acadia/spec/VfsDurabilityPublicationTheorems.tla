\* Copyright (c) Michael Grier.
------------------- MODULE VfsDurabilityPublicationTheorems ----------------
(***************************************************************************)
(* Universal publication crash facts and invariant obligations.           *)
(***************************************************************************)
EXTENDS VfsDurabilityPublicationProof, VfsDurabilityTypeTheorems, TLAPS

THEOREM PublicationInitiation == Init => PublicationInvariant
<1>1. Init => \A p \in Paths : pending[p] = "none" /\ staging[p] = NoData
  BY DEF Init, NoPending, NoStaging
<1>2. \A p \in Paths : pending[p] = "none" /\ staging[p] = NoData =>
    PublicationData(p) /\ PublicationStaging(p)
  BY DEF PublicationData, PublicationStaging, NoData, Entry
<1> QED
  BY <1>1, <1>2 DEF PublicationInvariant

THEOREM PublicationPublishPreserves ==
    ASSUME Control = "none", PublicationInvariant, DOMAIN live = Paths, DOMAIN synced = Paths,
           DOMAIN pending = Paths, DOMAIN staging = Paths,
           NEW p \in Paths, NEW value \in Values, PublishNew(p, value)
    PROVE PublicationInvariant'
<1> SUFFICES ASSUME NEW q \in Paths PROVE PublicationData(q)' /\ PublicationStaging(q)'
  BY DEF PublicationInvariant
<1>1. live' = [live EXCEPT ![p] = File(Known(value))] /\ synced' = [synced EXCEPT ![p] = Known(value)] /\
      pending' = [pending EXCEPT ![p] = "publish"] /\ p \notin Staging /\
      staging' = [r \in Paths |-> IF r \in StagingCandidates(p) THEN Known(value) ELSE staging[r]]
  BY DEF PublishNew, CanName
<1>2. CASE q = p
  <2>1. live'[p] = File(Known(value)) /\ synced'[p] = Known(value) /\ pending'[p] = "publish"
    BY <1>1
  <2>2. staging'[p] = staging[p]
    BY <1>1 DEF StagingCandidates
  <2>3. staging[p].kind = "data" => p \in Staging
    BY DEF PublicationInvariant, PublicationStaging
  <2> QED
    BY <1>1, <1>2, <2>1, <2>2, <2>3 DEF PublicationData, PublicationStaging, Data, File, Known, Entry
<1>3. CASE q # p
  <2>1. live'[q] = live[q] /\ synced'[q] = synced[q] /\ pending'[q] = pending[q]
    BY <1>1, <1>3
  <2>2. staging'[q].kind = "data" => q \in Staging
    BY <1>1 DEF StagingCandidates, PublicationInvariant, PublicationStaging, Known, Entry
  <2> QED
    BY <2>1, <2>2 DEF PublicationInvariant, PublicationData, PublicationStaging
<1> QED
  BY <1>2, <1>3

THEOREM PublicationInduction == Control = "none" /\ PublicationInvariant /\
    DOMAIN live = Paths /\ DOMAIN durable = Paths /\ DOMAIN synced = Paths /\ DOMAIN pending = Paths /\
    DOMAIN same = Paths /\ DOMAIN staging = Paths /\ Next => PublicationInvariant'
<1> SUFFICES ASSUME Control = "none", PublicationInvariant, DOMAIN live = Paths, DOMAIN durable = Paths,
                    DOMAIN synced = Paths, DOMAIN pending = Paths, DOMAIN same = Paths,
                    DOMAIN staging = Paths, Next
             PROVE PublicationInvariant'
  OBVIOUS
<1>1. (\E p \in Paths : CreateDir(p) \/ CreateDirAll(p) \/ RemoveDir(p) \/ RemoveTree(p)) =>
       PublicationInvariant'
  <2>1. (\E p \in Paths : CreateDir(p)) => PublicationInvariant'
    BY DEF PublicationInvariant, PublicationData, PublicationStaging, CreateDir, NewName,
           Absent, Directory, NoData, Entry
  <2>2. (\E p \in Paths : CreateDirAll(p)) => PublicationInvariant'
    BY DEF PublicationInvariant, PublicationData, PublicationStaging, CreateDirAll,
           Absent, Directory, NoData, Entry
  <2>3. (\E p \in Paths : RemoveDir(p)) => PublicationInvariant'
    BY DEF PublicationInvariant, PublicationData, PublicationStaging, RemoveDir
  <2>4. (\E p \in Paths : RemoveTree(p)) => PublicationInvariant'
    BY DEF PublicationInvariant, PublicationData, PublicationStaging, RemoveTree
  <2> QED
    BY <2>1, <2>2, <2>3, <2>4
<1>2. (\E p \in Paths, value \in Values : Write(p, value) \/ PublishNew(p, value)) =>
       PublicationInvariant'
  <2>1. (\E p \in Paths, value \in Values : Write(p, value)) => PublicationInvariant'
    BY DEF PublicationInvariant, PublicationData, PublicationStaging, Write
  <2>2. (\E p \in Paths, value \in Values : PublishNew(p, value)) => PublicationInvariant'
    BY PublicationPublishPreserves
  <2> QED
    BY <2>1, <2>2
<1>3. (\E p \in Paths, suffix \in Values : AppendFile(p, suffix)) => PublicationInvariant'
  BY DEF PublicationInvariant, PublicationData, PublicationStaging, AppendFile
<1>4. (\E p \in Paths, len \in 0..MaxLen : Truncate(p, len)) => PublicationInvariant'
  BY DEF PublicationInvariant, PublicationData, PublicationStaging, Truncate
<1>5. (\E from, to \in Paths : Copy(from, to)) => PublicationInvariant'
  BY DEF PublicationInvariant, PublicationData, PublicationStaging, Copy
<1>6. (\E p \in Paths : RemoveFile(p) \/ SyncDir(p) \/ SyncFile(p)) => PublicationInvariant'
  <2>1. (\E p \in Paths : RemoveFile(p)) => PublicationInvariant'
    BY DEF PublicationInvariant, PublicationData, PublicationStaging, RemoveFile
  <2>2. (\E p \in Paths : SyncDir(p)) => PublicationInvariant'
    BY DEF PublicationInvariant, PublicationData, PublicationStaging, SyncDir, NoData, Entry
  <2>3. (\E p \in Paths : SyncFile(p)) => PublicationInvariant'
    BY DEF PublicationInvariant, PublicationData, PublicationStaging, SyncFile,
           Data, File, NoData, Entry
  <2> QED
    BY <2>1, <2>2, <2>3
<1>7. (\E move \in AvailableMoves : Move(move)) => PublicationInvariant'
  BY DEF PublicationInvariant, PublicationData, PublicationStaging, Move, NoData, Entry
<1>8. Crash => PublicationInvariant'
  BY DEF PublicationInvariant, PublicationData, PublicationStaging, Crash, NoPending, NoStaging, NoData, Entry
<1> QED
  BY <1>1, <1>2, <1>3, <1>4, <1>5, <1>6, <1>7, <1>8 DEF Next

THEOREM PublicationPendingChoices ==
    ASSUME NEW p \in Paths, live[p].kind = "file", pending[p] = "publish", synced[p].kind = "data"
    PROVE CrashPendingNodes(p) = {File(synced[p])}
  BY DEF CrashPendingNodes

THEOREM PublicationCrashNode ==
    ASSUME NEW p \in Paths, NEW node, Control = "none", pending[p] = "publish",
           live[p].kind = "file", ~live[p].tail, synced[p] = Data(live[p]), synced[p].kind = "data",
           Data(File(synced[p])) = synced[p],
           p \notin Staging, CrashPublicationChoice(p, node), node.kind = "file", node # durable[p]
    PROVE Data(node) = Data(live[p])
<1>1. node = durable[p] \/ node = live[p] \/ node = File(synced[p])
  BY DEF CrashPublicationChoice
<1>2. node = live[p] => Data(node) = Data(live[p])
  OBVIOUS
<1>3. node = File(synced[p]) => Data(node) = Data(live[p])
  OBVIOUS
<1> QED
  BY <1>1, <1>2, <1>3

THEOREM PublicationCrashConsequent ==
    Control = "none" /\ PublicationInvariant /\ Crash => PublicationCrash
<1> SUFFICES ASSUME Control = "none", PublicationInvariant, Crash, NEW p \in Paths,
                    pending[p] = "publish", live'[p].kind = "file", live'[p] # durable[p]
             PROVE Data(live'[p]) = Data(live[p])
  BY DEF PublicationCrash
<1>1. live[p].kind = "file" /\ ~live[p].tail /\ synced[p] = Data(live[p]) /\
      synced[p].kind = "data" /\ p \notin Staging
  BY DEF PublicationInvariant, PublicationData, PublicationStaging
<1>3. Data(File(synced[p])) = synced[p]
  BY <1>1 DEF PublicationInvariant, PublicationData
<1>4. CrashPublicationChoice(p, live'[p])
  BY CrashMembers, PublicationChoice
<1> QED
  BY <1>1, <1>3, <1>4, PublicationCrashNode

THEOREM PublicationActionFromInvariant ==
    Control = "none" /\ PublicationInvariant => (Crash => PublicationCrash)
  BY PublicationCrashConsequent

THEOREM PublicationTheorem ==
    ASSUME Control = "none" PROVE []PublicationInvariant => PublicationBytesDurable
<1>1. PublicationInvariant => (Crash => PublicationCrash)
  BY PublicationActionFromInvariant
<1> QED
  BY PTL, <1>1 DEF PublicationBytesDurable

THEOREM PublicationStep ==
    ASSUME Control = "none"
    PROVE TypeInvariant /\ PublicationInvariant /\ [Next]_vars => PublicationInvariant'
<1> SUFFICES ASSUME TypeInvariant, PublicationInvariant, [Next]_vars PROVE PublicationInvariant'
  OBVIOUS
<1>1. StateDomains
  BY TypeInvariantUnfold DEF TypedState
<1>2. CASE Next
  BY <1>1, <1>2, PublicationInduction DEF StateDomains
<1>3. CASE UNCHANGED vars
  BY <1>3 DEF vars, PublicationInvariant, PublicationData, PublicationStaging
<1> QED
  BY <1>2, <1>3

THEOREM PublicationAlways ==
    ASSUME Control = "none"
    PROVE Spec => [](TypeInvariant /\ PublicationInvariant)
  BY PTL, TypesInit, TypesStep, PublicationInitiation, PublicationStep DEF Spec

THEOREM PublicationFromSpec ==
    ASSUME Control = "none"
    PROVE Spec => PublicationBytesDurable
<1>1. []PublicationInvariant => PublicationBytesDurable
  BY PublicationTheorem
<1> QED
  BY PTL, PublicationAlways, <1>1

=============================================================================
