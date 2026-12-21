# Copyright (c) Michael Grier.
# Probes of recovery's work on the documents in the composition.
# tools/run-probes.ps1 describes the fields and how a mutant stays current.
@{
    Mutants = @(
        @{
            Name     = 'node-removal-clears-every-document'
            Base     = 'SharedPublication-Witness-ANodeRemovalAtAnAbsentDocumentKeepsOtherDocumentsLive'
            Kind     = 'INVARIANTS'
            Property = 'LivePointersHaveTheirNode'
            Def      = 'TxnTargets'
            Old = @'
                                  IF r = wix /\ removeNodes[txnDoc] = NamespaceRoot
                                  THEN FALSE
                                  ELSE nodeLive[d][r]
'@
            New = @'
                                  IF r = wix THEN FALSE ELSE nodeLive[d][r]
'@
        }
        @{
            Name     = 'rollback-collection-double-fault-keeps-store-healthy'
            Base     = 'SharedPublication-Witness-ARollbackCollectionFailureRequiresRecovery'
            Kind     = 'PROPERTIES'
            Property = 'DoubleFaultsMarkStoreUnhealthy'
            Def      = 'RbCollFails'
            Old = @'
    /\ pc' = [p \in Procs |->
          IF Control = "double-fault-continues" THEN
              IF p = holder THEN "told" ELSE pc[p]
          ELSE IF p = holder THEN "halted" ELSE pc[p]]
'@
            New = @'
    /\ pc' = Set(pc, holder, "told")
'@
        }
        @{
            Name     = 'double-fault-keeps-staging-in-flight'
            Base     = 'SharedPublication-DoubleFault-OneClient-SingleDocIngest'
            Kind     = 'INVARIANTS'
            Property = 'HaltedInstancesDoNotStage'
            Def      = 'SpDoubleFault'
            Old = @'
             THEN StagingHandleEnds(p)
'@
            New = @'
             THEN UNCHANGED <<stagePhase, stageReplica, stageCopyDamaged, stageOwner>>
'@
        }
        @{
            Name     = 'recovery-unit-double-fault-keeps-store-healthy'
            Base     = 'SharedPublication-Witness-ARecoveryUnitFails'
            Kind     = 'PROPERTIES'
            Property = 'DoubleFaultsMarkStoreUnhealthy'
            Def      = 'RecoveryUnitFails'
            Old = @'
    /\ pc' = [p \in Procs |->
          IF Control = "double-fault-continues" THEN
              IF p = holder THEN "detached" ELSE pc[p]
          ELSE IF p = holder THEN "halted" ELSE pc[p]]
'@
            New = @'
    /\ pc' = Set(pc, holder, "detached")
'@
        }
        @{
            Name     = 'rollback-collection-double-fault-keeps-attachment'
            Base     = 'SharedPublication-DoubleFault-OneClient-SingleDocIngest'
            Kind     = 'INVARIANTS'
            Property = 'AttachmentMatchesTheProcess'
            Def      = 'RbCollFails'
            Old = '    /\ att'' = Set(att, holder, "off")'
            New = '    /\ att'' = att'
        }
        @{
            Name     = 'rollback-collection-double-fault-keeps-staging-enabled'
            Base     = 'SharedPublication-DoubleFault-OneClient-SingleDocIngest'
            Kind     = 'INVARIANTS'
            Property = 'HaltedInstancesDoNotStage'
            Def      = 'RbCollFails'
            Old = '    /\ att'' = Set(att, holder, "off")'
            New = '    /\ att'' = att'
        }
        @{
            Name     = 'double-fault-publication-transactional-gate-disabled'
            Base     = 'SharedPublication-Witness-DoubleFaultRecoveryCompletes'
            Kind     = 'PROPERTIES'
            Property = 'SpNoTransactionalAfterDoubleFault'
            Edits = @(
                @{ Def = 'SpExistingNextCore'; Old = '          \/ Quiet(Request(p))'; New = '          \/ Quiet(Request(p) \/ (pc[p] = "idle" /\ ~healthy /\ pc'' = Set(pc, p, "held") /\ UNCHANGED <<adm, req, coord, store, handle, reader, terminatedIn, counts>>))' }
                @{ Def = 'SpNext'; Old = '    /\ (healthy \/ Control \in {"double-fault-continues", "double-fault-transactional"} \/ ~SpTransactionalStep)'; New = '    /\ (healthy \/ Control \in {"double-fault-continues", "double-fault-transactional"} \/ TRUE)' }
            )
        }
        @{
            Name     = 'double-fault-recovery-start-disabled'
            Base     = 'SharedPublication-Witness-DoubleFaultRecoveryFromBegun'
            Kind     = 'INVARIANTS'
            Property = 'DoubleFaultRecoveryEnabled'
            Def      = 'SRunStart'
            Old = @'
    /\ requestRecovery[holder]
'@
            New = @'
    /\ FALSE
'@
        }
        @{
            Name     = 'double-fault-recovery-retry-disabled'
            Base     = 'SharedPublication-Witness-RecoveryRetriesAfterUnitFailure'
            Kind     = 'INVARIANTS'
            Property = 'DoubleFaultRecoveryEnabled'
            Def      = 'SRunStart'
            Old = @'
    /\ requestRecovery[holder]
'@
            New = @'
    /\ FALSE
'@
        }
        @{
            Name     = 'double-fault-repair-disabled'
            Base     = 'SharedPublication-Witness-RepairAfterDoubleFault'
            Kind     = 'INVARIANTS'
            Property = 'DoubleFaultRepairEnabled'
            Def      = 'MaintenanceReady'
            Old = @'
        \/ (PubControl = "repair-under-recovery" \/ ~healthy)
'@
            New = @'
        \/ (PubControl = "repair-under-recovery" \/ FALSE)
'@
        }
        @{
            Name     = 'double-fault-scrub-disabled'
            Base     = 'SharedPublication-Witness-ScrubAfterDoubleFault'
            Kind     = 'INVARIANTS'
            Property = 'DoubleFaultScrubEnabled'
            Def      = 'MaintenanceReady'
            Old = @'
        \/ (PubControl = "repair-under-recovery" \/ ~healthy)
'@
            New = @'
        \/ (PubControl = "repair-under-recovery" \/ FALSE)
'@
        }
        @{
            Name     = 'double-fault-recovery-unit-keeps-ownership'
            Base     = 'SharedPublication-Witness-RecoveryRetriesAfterUnitFailure'
            Kind     = 'PROPERTIES'
            Property = 'RecoveryUnitFailureEndsOnlyItsInstance'
            Def      = 'RecoveryUnitFails'
            Old = @'
    /\ lockHolder' = None /\ owner' = None
'@
            New = @'
    /\ lockHolder' = None /\ owner' = owner
'@
        }
        @{
            Name     = 'double-fault-recovery-unit-halts-other-instances'
            Base     = 'SharedPublication-Witness-RecoveryRetriesAfterUnitFailure'
            Kind     = 'PROPERTIES'
            Property = 'RecoveryUnitFailureEndsOnlyItsInstance'
            Def      = 'RecoveryUnitFails'
            Old = @'
          ELSE IF p = holder THEN "halted" ELSE pc[p]]
'@
            New = @'
          ELSE IF p = holder THEN "halted" ELSE "halted"]
'@
        }
        @{
            Name     = 'storage-fault-is-not-counted'
            Base     = 'SharedPublication-Witness-AStorageFaultIsTaken'
            Kind     = 'PROPERTIES'
            Property = 'StorageFaultUsesItsBudget'
            Def      = 'StorageFaultBudget'
            Old = @'
       ELSE /\ storageFaults' = storageFaults + IF StorageFaultStep THEN 1 ELSE 0
            /\ storageFaults' <= MaxStorageFaults
'@
            New = @'
       ELSE /\ storageFaults' = storageFaults
            /\ storageFaults' <= MaxStorageFaults
'@
        }
    )
}
