# Copyright (c) Michael Grier.
# Probes of transactions and the commit log.
# tools/run-probes.ps1 describes the fields and how a mutant stays current.
@{
    Mutants = @(
        @{
            Name      = 'prepare-swap-set-empty'
            Base      = 'Coordination-Txn'
            Kind      = 'INVARIANTS'
            Property  = 'PreparedRecordCarriesItsSwapSet'
            Overrides = @{ MaxRequests = '1' }
            Def       = 'Prepare'
            Old = @'
    /\ ptgt' = IF stage # 0 THEN stage ELSE Nx(a)
'@
            New = @'
    /\ ptgt' = 0
'@
        }

        @{
            Name      = 'end-keeps-the-swap-set'
            Base      = 'Coordination-Txn'
            Kind      = 'INVARIANTS'
            Property  = 'PreparedRecordCarriesItsSwapSet'
            Overrides = @{ MaxRequests = '1' }
            Def       = 'End'
            Old = @'
    /\ log' = "ended"
    /\ ptgt' = 0
'@
            New = @'
    /\ log' = "ended"
    /\ ptgt' = ptgt
'@
        }

        @{
            Name      = 'abort-keeps-staging'
            Base      = 'Coordination-Txn'
            Kind      = 'INVARIANTS'
            Property  = 'StagingIsAlwaysAnnouncedByTheLog'
            Overrides = @{ MaxRequests = '1' }
            Def       = 'Abort'
            Old = @'
    /\ stage' = 0
    /\ log' = "empty"
'@
            New = @'
    /\ stage' = stage
    /\ log' = "empty"
'@
        }

        @{
            Name      = 'abort-keeps-the-log'
            Base      = 'Coordination-Txn'
            Kind      = 'PROPERTIES'
            Property  = 'AFailureBeforePrepareLeavesNothingBehind'
            Overrides = @{ MaxRequests = '1' }
            Def       = 'Abort'
            Old = @'
    /\ log' = "empty"
    /\ ptgt' = 0
    /\ pc' = Set(pc, p, "wrote")
'@
            New = @'
    /\ log' = log
    /\ ptgt' = 0
    /\ pc' = Set(pc, p, "wrote")
'@
        }

        @{
            Name      = 'prepare-double-fault-keeps-store-healthy'
            Base      = 'Coordination-Witness-PrepareFailsWithoutARecord'
            Kind      = 'PROPERTIES'
            Property  = 'FailedRollbackMarksStoreUnhealthy'
            Def       = 'PrepareFails'
            Old = @'
          /\ pc' = [q \in Procs |->
                IF Control = "double-fault-continues" THEN
                    IF q = p THEN "told" ELSE pc[q]
                ELSE IF q = p THEN "halted" ELSE pc[q]]
'@
            New = @'
          /\ pc' = Set(pc, p, "told")
'@
        }

        @{
            Name      = 'rollback-double-fault-keeps-store-healthy'
            Base      = 'Coordination-Witness-ARollbackFailsBeforeIngest'
            Kind      = 'PROPERTIES'
            Property  = 'FailedRollbackMarksStoreUnhealthy'
            Def       = 'RollbackFails'
            Old = @'
    /\ pc' = [q \in Procs |->
          IF Control = "double-fault-continues" THEN
              IF q = p THEN "told" ELSE pc[q]
          ELSE IF q = p THEN "halted" ELSE pc[q]]
'@
            New = @'
    /\ pc' = Set(pc, p, "told")
'@
        }

        @{
            Name      = 'double-fault-transactional-gate-disabled'
            Base      = 'Coordination-Witness-ADoubleFaultRecoveryCompletes'
            Kind      = 'PROPERTIES'
            Property  = 'NoActionAfterDoubleFault'
            Overrides = @{ MaxRequests = '4' }
            Edits = @(
                @{ Def = 'BeginOpen'; Old = '    /\ (pc[p] = "held" \/ (Control = "double-fault-transactional" /\ ~healthy /\ pc[p] = "idle"))'; New = '    /\ (pc[p] = "held" \/ (~healthy /\ pc[p] = "idle"))' }
                @{ Def = 'Next'; Old = '    /\ (healthy \/ Control = "double-fault-transactional" \/ ~TransactionalStep)'; New = '    /\ (healthy \/ Control = "double-fault-transactional" \/ TRUE)' }
            )
        }

        @{
            Name      = 'double-fault-marker-not-deleted'
            Base      = 'Coordination-Witness-ADoubleFaultRecoveryCompletes'
            Kind      = 'PROPERTIES'
            Property  = 'DoubleFaultMarkerTracksRecovery'
            Def       = 'MarkerFrame'
            Old = @'
    THEN healthyMarker' = FALSE
'@
            New = @'
    THEN healthyMarker' = TRUE
'@
        }

        @{
            Name      = 'double-fault-recovery-does-not-recreate-marker'
            Base      = 'Coordination-Witness-ADoubleFaultRecoveryCompletes'
            Kind      = 'PROPERTIES'
            Property  = 'DoubleFaultMarkerTracksRecovery'
            Def       = 'MarkerFrame'
            Old = @'
         THEN healthyMarker' = TRUE
'@
            New = @'
         THEN healthyMarker' = FALSE
'@
        }

        @{
            Name      = 'double-fault-halted-instance-cannot-reopen'
            Base      = 'Coordination-Witness-ANewInstanceReopensAfterDoubleFault'
            Kind      = 'INVARIANTS'
            Property  = 'HaltedInstanceCanReopen'
            Def       = 'BeginAttach'
            Old = @'
    /\ pc[p] \in {"new", "detached", "halted"}
'@
            New = @'
    /\ pc[p] \in {"new", "detached"}
'@
        }

        @{
            Name      = 'double-fault-rollback-keeps-ownership'
            Base      = 'Coordination-Witness-ARollbackFailsBeforeIngest'
            Kind      = 'PROPERTIES'
            Property  = 'FailedRollbackMarksStoreUnhealthy'
            Def       = 'RollbackFails'
            Old = @'
    /\ lockHolder' = None /\ owner' = None
'@
            New = @'
    /\ lockHolder' = None /\ owner' = owner
'@
        }

        @{
            Name      = 'double-fault-rollback-detaches-other-instances'
            Base      = 'Coordination-Witness-ADoubleFaultRecoveryFromBegun'
            Kind      = 'PROPERTIES'
            Property  = 'FailedRollbackMarksStoreUnhealthy'
            Def       = 'RollbackFails'
            Old = @'
    /\ att' = Set(att, p, "off")
'@
            New = @'
    /\ att' = [q \in Procs |-> "off"]
'@
        }

        @{
            Name      = 'request-resets-the-log'
            Base      = 'Coordination-Txn'
            Kind      = 'PROPERTIES'
            Property  = 'TheLogChangesOnlyUnderExclusion'
            Overrides = @{ MaxRequests = '2' }
            Def       = 'Request'
            Old = @'
    /\ requests' = Tick(requests)
    /\ UNCHANGED <<adm, coord, store, handle, reader, terminatedIn, terminations,
                   crashes, reads>>
'@
            New = @'
    /\ requests' = Tick(requests)
    /\ log' = "empty"
    /\ UNCHANGED <<adm, coord, a, b, shared, stage, ptgt, handle, reader,
                   terminatedIn, terminations, crashes, reads>>
'@
        }

        @{
            Name      = 'abort-writes-the-namespace'
            Base      = 'Coordination-Txn'
            Kind      = 'PROPERTIES'
            Property  = 'AFailureBeforePrepareLeavesNothingBehind'
            Overrides = @{ MaxRequests = '1' }
            Def       = 'Abort'
            Old = @'
    /\ UNCHANGED <<adm, req, coord, a, b, mygen, reader, terminatedIn, counts>>
'@
            New = @'
    /\ a' = IF stage # 0 THEN stage ELSE a
    /\ UNCHANGED <<adm, req, coord, b, mygen, reader, terminatedIn, counts>>
'@
        }

        @{
            Name      = 'failure-leaves-no-fence'
            Base      = 'Coordination-Txn'
            Kind      = 'PROPERTIES'
            Property  = 'FailedOperationsLeaveTheCountOddAndFence'
            Overrides = @{ MaxRequests = '1' }
            Def       = 'FailUnresolved'
            Old = @'
    /\ pc[p] \in FailStates
    /\ pc' = Set(pc, p, "told")
    /\ fence' = TRUE
'@
            New = @'
    /\ pc[p] \in FailStates
    /\ pc' = Set(pc, p, "told")
    /\ fence' = fence
'@
        }

        @{
            Name      = 'iso-apply-before-prepare-state'
            Base      = 'Coordination-Control-ApplyBeforePrepare'
            Kind      = 'INVARIANTS'
            Property  = 'TransactionStateMatchesTheLog'
        }

        @{
            Name      = 'iso-prepare-before-ingest-state'
            Base      = 'Coordination-Control-PrepareBeforeIngest'
            Kind      = 'INVARIANTS'
            Property  = 'TransactionStateMatchesTheLog'
        }

        @{
            Name      = 'iso-failure-rolled-back-count'
            Base      = 'Coordination-Control-FailureAfterPrepareIsRolledBack'
            Kind      = 'INVARIANTS'
            Property  = 'CountIsOddWhileAnOperationIsUnresolved'
        }

        @{
            Name      = 'iso-ignore-restart-buries-work'
            Base      = 'Coordination-Control-IgnoreRestart'
            Kind      = 'PROPERTIES'
            Property  = 'ANewTransactionStartsFromASettledStore'
            Overrides = @{ MaxRequests = '2' }
        }

        @{
            Name      = 'iso-reset-while-recovery-required-staging'
            Base      = 'Coordination-Control-ResetWhileRecoveryRequired'
            Kind      = 'INVARIANTS'
            Property  = 'StagingIsAlwaysAnnouncedByTheLog'
        }
    )
}
