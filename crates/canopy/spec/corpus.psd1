# Copyright (c) Michael Grier.
#
# The behaviours of the specs in this directory that tools/export-trace-corpus.ps1 writes into the
# trace corpus, crates/canopy/tests/traces/, beside every timeline's replay
# (DESIGN-NOTES.md "The trace corpus").
#
#   Simulations      random behaviours of a configuration of the protocol as built, for breadth:
#                    Spec, Config, Depth (the most actions each takes), Seeds (how many
#                    behaviours, one for each seed from 1), Walks (optional, how many random
#                    walks TLC takes for a seed; 50 if not given) and Select (optional, which of
#                    them is kept: 'longest', the default, or 'distinct', the walk that takes the
#                    most kinds of action and the longest of those, for a configuration whose
#                    longest walks repeat one loop).
#                    KindState optionally names control-state fields whose transitions distinguish
#                    actions when TLC reports one enclosing action for every step.
#   Counterexamples  the error trace of a configuration whose check fails, for the defects named
#                    in DESIGN-NOTES.md: Spec, Config, Name (the defect), and Departs (optional, the
#                    step at which the code as built leaves the behaviour, as #<n> for its n-th
#                    action).
#   Derived          per spec, values a bridge needs that a configuration names only through the
#                    spec's own definitions, as name = TLA+ expression; each trace carries them
#                    evaluated in its configuration.
@{
    Simulations = @(
        @{ Spec = 'PointerPublication'; Config = 'PointerPublication'; Depth = 40; Seeds = 12 }
        @{ Spec = 'Creation'; Config = 'Creation'; Depth = 40; Seeds = 6 }
        @{ Spec = 'Creation'; Config = 'Creation-TwoCreators'; Depth = 40; Seeds = 3 }
        @{ Spec = 'Creation'; Config = 'Creation-TwoImplementations'; Depth = 40; Seeds = 3 }
        @{ Spec = 'Creation'; Config = 'Creation-DifferentInputs'; Depth = 40; Seeds = 3 }
        @{ Spec = 'Creation'; Config = 'Creation-ThreeDifferent'; Depth = 40; Seeds = 3 }
        @{ Spec = 'Creation'; Config = 'Creation-Four'; Depth = 40; Seeds = 3 }
        @{ Spec = 'Creation'; Config = 'Creation-CreatorAndOpeners'; Depth = 40; Seeds = 4 }
        @{ Spec = 'Creation'; Config = 'Creation-TwoCreatorsAndOpener'; Depth = 40; Seeds = 4 }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication'; Depth = 160; Seeds = 4; Walks = 2000; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-RecordTxn'; Depth = 160; Seeds = 4; Walks = 2000; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Mixed'; Depth = 160; Seeds = 4; Walks = 2000; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-HealthyPublication'; Depth = 160; Seeds = 4; Walks = 2000; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-HealthyTransactions'; Depth = 160; Seeds = 4; Walks = 2000; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-SharedPublication'; Depth = 160; Seeds = 4; Walks = 2000; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-SharedTransactions'; Depth = 160; Seeds = 4; Walks = 2000; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-NamespaceTransactions'; Depth = 200; Seeds = 2; Walks = 1000; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Repair'; Depth = 160; Seeds = 4; Walks = 1000; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Scrub'; Depth = 200; Seeds = 2; Walks = 500; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'log', 'runPhase') }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-ReportedRepair'; Depth = 180; Seeds = 2; Walks = 500; Select = 'distinct'; KindState = @('pc', 'att', 'wph', 'rphase', 'log') }
        @{ Spec = 'Coordination'; Config = 'Coordination'; Depth = 60; Seeds = 4 }
        @{ Spec = 'Coordination'; Config = 'Coordination-ThreeProcs'; Depth = 60; Seeds = 2 }
        @{ Spec = 'Coordination'; Config = 'Coordination-Txn'; Depth = 60; Seeds = 2 }
        @{ Spec = 'Coordination'; Config = 'Coordination-Recovery'; Depth = 60; Seeds = 2 }
        @{ Spec = 'Coordination'; Config = 'Coordination-Registry'; Depth = 60; Seeds = 2 }
        @{ Spec = 'Coordination'; Config = 'Coordination-UpgradeBody'; Depth = 60; Seeds = 2 }
        @{ Spec = 'Coordination'; Config = 'Coordination-Notify'; Depth = 60; Seeds = 2 }
        @{ Spec = 'Coordination'; Config = 'Coordination-Writers'; Depth = 60; Seeds = 6; Walks = 2000; Select = 'distinct' }
        @{ Spec = 'Coordination'; Config = 'Coordination-WritersTxn'; Depth = 60; Seeds = 6; Walks = 2000; Select = 'distinct' }
        @{ Spec = 'Coordination'; Config = 'Coordination-WritersShared'; Depth = 60; Seeds = 6; Walks = 2000; Select = 'distinct' }
    )
    Derived = @{
        Creation = @{ scenario = 'Scenarios[Scenario]' }
    }
    Witnesses = @(
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ATransactionPreparesTwoDocuments'; Name = 'transaction-two-documents' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ATransactionAcceptsDigestPreconditions'; Name = 'transaction-digest-conditions' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ATransactionRejectsDigestMismatch'; Name = 'transaction-digest-rejected' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ATransactionRejectsExpectedAbsent'; Name = 'transaction-absent-rejected' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ACrashLeavesTwoTransactionSwapsPrepared'; Name = 'transaction-two-swaps-crash' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-AWriteCollects'; Name = 'write-collects' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ALiveRollbackCollects'; Name = 'rollback-collects' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ARecoveryCollectsACommittedTransaction'; Name = 'recovery-collects-committed' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ARecoveryCollectsARolledBackTransaction'; Name = 'recovery-collects-rollback' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-DirectoryDebtUnitRuns'; Name = 'directory-unit' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-DirectoryClearSurvivesOnlyLive'; Name = 'directory-clear-crash' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-AWriteRemoveCollisionIsRejected'; Name = 'write-remove-collision' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-AWriteBeneathRemovedNodeIsRejected'; Name = 'write-below-removed-node' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ARemovalAtExistingDocumentIsRejected'; Name = 'remove-at-document' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ARemovalBeneathExistingDocumentIsRejected'; Name = 'remove-below-document' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ANodeRemovalAtAnAbsentDocumentKeepsOtherDocumentsLive'; Name = 'remove-at-absent-document' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ATransactionRemovesANode'; Name = 'transaction-removes-node' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ATransactionEndsWithoutRecovery'; Name = 'transaction-ends-without-recovery' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ARecoveryRemovesANode'; Name = 'recovery-removes-node' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ADirectoryIntentTears'; Name = 'directory-intent-torn' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ADirectoryIntentIsRepaired'; Name = 'directory-intent-repaired' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ADirectoryIsCreatedAndRenamed'; Name = 'directory-created-renamed' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ARetriedDirectoryIntentIsNotRecordedAgain'; Name = 'directory-intent-not-recorded-again' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-AStoppedCreationResyncsItsParent'; Name = 'stopped-creation-resyncs-parent' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ARecoveryCreatesADirectory'; Name = 'recovery-creates-directory' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ARecoveryRunEndsAfterAnotherCompletes'; Name = 'recovery-run-ends-after-another-completes' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-StaleRecoveryRestarts'; Name = 'stale-recovery-restarts' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-APointerReplicaIsLost'; Name = 'pointer-replica-lost' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-APointerRepairSyncs'; Name = 'pointer-repair-syncs' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ABlobReplicaIsLost'; Name = 'blob-replica-lost' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ABlobRepairSyncs'; Name = 'blob-repair-syncs' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-AScrubRepairsAPointer'; Name = 'scrub-repairs-pointer' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-AScrubRepairsABlob'; Name = 'scrub-repairs-blob' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ABlobIsReported'; Name = 'blob-reported' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-AReportedBlobIsDrained'; Name = 'reported-blob-drained' }
        @{ Spec = 'SharedPublication'; Config = 'SharedPublication-Witness-ABacklogOverflows'; Name = 'backlog-overflows' }
    )
    Counterexamples = @(
        @{ Spec = 'PointerPublication'; Config = 'PointerPublication-NoCollectSync'; Name = 'DANGLING-DURABLE'; Departs = '#11' }
        @{ Spec = 'PointerPublication'; Config = 'PointerPublication-Control-Unguarded'; Name = 'STRANDED-VOTE'; Departs = '#10' }
    )
}
