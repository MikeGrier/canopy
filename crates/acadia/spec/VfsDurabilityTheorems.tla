\* Copyright (c) Michael Grier.
---------------------- MODULE VfsDurabilityTheorems -----------------------
(***************************************************************************)
(* Universal durability action facts and inductive obligations.          *)
(***************************************************************************)
EXTENDS VfsDurabilityCrashTheorems, TLAPS

VfsDomains == DOMAIN live = Paths /\ DOMAIN durable = Paths /\ DOMAIN synced = Paths /\
    DOMAIN pending = Paths /\ DOMAIN same = Paths /\ DOMAIN staging = Paths

THEOREM UpdateAt ==
    ASSUME NEW f, NEW p \in DOMAIN f, NEW value
    PROVE [f EXCEPT ![p] = value][p] = value
  OBVIOUS

THEOREM UpdateDomain ==
    ASSUME NEW f, NEW p \in DOMAIN f, NEW value
    PROVE DOMAIN [f EXCEPT ![p] = value] = DOMAIN f
  OBVIOUS

THEOREM DomainsInit == Init => VfsDomains
  BY DEF Init, VfsDomains, Empty, NoPending, NoSame, NoStaging

THEOREM DomainsStep == VfsDomains /\ Next => VfsDomains'
<1>1. VfsDomains /\ Crash => VfsDomains'
  BY CrashMembers DEF VfsDomains, Crash, NoPending, NoStaging
<1>2. VfsDomains /\ (Next /\ ~Crash) => VfsDomains'
  BY UpdateDomain DEF VfsDomains, Next, CreateDir, CreateDirAll, Write, AppendFile, Truncate,
         Copy, RemoveFile, RemoveDir, RemoveTree, SyncFile, SyncDir, Move, PublishNew,
         NewName, Empty, NoPending, NoStaging
<1> QED
  BY <1>1, <1>2

THEOREM DomainsAlways == Spec => []VfsDomains
<1>1. VfsDomains /\ UNCHANGED vars => VfsDomains'
  BY DEF VfsDomains, vars
<1> QED
  BY PTL, DomainsInit, DomainsStep, <1>1 DEF Spec

THEOREM CrashChoices == Crash => \A p \in Paths : live'[p] \in CrashNodes(p)
  BY CrashMembers

THEOREM TruncateAction ==
    ASSUME NEW p \in Paths, NEW len \in 0..MaxLen,
           p \in DOMAIN live, Truncate(p, len), live[p].tail, len <= Len(live[p].value)
    PROVE live'[p] = File(Known(IF len = 0 THEN <<>> ELSE SubSeq(live[p].value, 1, len)))
  BY DEF Truncate, File, Known

THEOREM SyncAction ==
    ASSUME NEW p \in Paths, p \in DOMAIN synced, Control = "none", SyncFile(p)
    PROVE synced'[p] = Data(live[p])
<1>1. synced' = [synced EXCEPT ![p] = Data(live[p])]
  BY DEF SyncFile
<1> QED
  BY <1>1, UpdateAt

THEOREM PublicationAction ==
    ASSUME NEW p \in Paths, NEW value \in Values, p \in DOMAIN live, p \in DOMAIN synced,
           Control = "none", PublishNew(p, value)
    PROVE live'[p] = File(Known(value)) /\ synced'[p] = Known(value)
<1>1. live' = [live EXCEPT ![p] = File(Known(value))]
  BY DEF PublishNew
<1>2. synced' = [synced EXCEPT ![p] = Known(value)]
  BY DEF PublishNew
<1>3. live'[p] = File(Known(value))
  BY <1>1, UpdateAt
<1>4. synced'[p] = Known(value)
  BY <1>2, UpdateAt
<1> QED
  BY <1>3, <1>4

THEOREM TruncateStepFromDomains == VfsDomains => TruncateStep
<1> SUFFICES ASSUME VfsDomains, NEW p \in Paths, NEW len \in 0..MaxLen,
                    Truncate(p, len), live[p].tail, len <= Len(live[p].value)
             PROVE live'[p] = File(Known(IF len = 0 THEN <<>> ELSE SubSeq(live[p].value, 1, len)))
  BY DEF TruncateStep
<1>1. p \in DOMAIN live
  BY DEF VfsDomains
<1> QED
  BY <1>1, TruncateAction

THEOREM TruncateTheorem == Spec => TruncateKnownPrefix
<1>1. VfsDomains /\ UNCHANGED vars => TruncateStep
  BY TruncateStepFromDomains
<1> QED
  BY PTL, DomainsAlways, TruncateStepFromDomains, <1>1 DEF Spec, TruncateKnownPrefix, TruncateStep

=============================================================================
