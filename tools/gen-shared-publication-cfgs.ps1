# Copyright (c) Michael Grier.
#
# tools/gen-shared-publication-cfgs.ps1 -- write every crates/canopy/spec/SharedPublication*.cfg
# from tables.
#
# Usage:
#   pwsh tools/gen-shared-publication-cfgs.ps1
#   pwsh tools/gen-shared-publication-cfgs.ps1 -RecoveryUnits
#
# Each configuration states in its header what TLC must report, which tools/run-tlc-all.ps1 reads.
# It replaces only the selected family's configurations; scans and copies must not overlap a run.
# Change a configuration by changing its table, never the generated file;
# regenerating changes no file when the tables have not changed. Output is LF and 7-bit ASCII.

param(
    [switch]$RecoveryUnits,
    [switch]$RawUnits,
    [string]$SpecDirectory = (Join-Path (Split-Path -Parent $PSScriptRoot) 'crates/canopy/spec')
)

$ErrorActionPreference = 'Stop'
$spec = $SpecDirectory
if ($RecoveryUnits -and $RawUnits) { throw 'Select the checked or raw unit family, not both.' }
$unitModel = $true
$RawUnits = -not $RecoveryUnits
$family = if ($RecoveryUnits) { 'SharedPublicationCheck' } else { 'SharedPublication' }
$utf8 = New-Object System.Text.UTF8Encoding($false)
Get-ChildItem $spec -File | Where-Object { $_.Name -eq "$family.cfg" -or $_.Name.StartsWith("$family-") -and $_.Extension -eq '.cfg' } | Remove-Item
Get-ChildItem $spec -File -Filter 'SharedPublicationUnits*.cfg' | Where-Object {
    $_.BaseName -eq 'SharedPublicationUnits' -or $_.BaseName.StartsWith('SharedPublicationUnits-') -or
    $_.BaseName -eq 'SharedPublicationUnitsCheck' -or $_.BaseName.StartsWith('SharedPublicationUnitsCheck-')
} | Remove-Item

# Short milestone closures still run on the hosted sweep; larger publication closures are
# evidence, run explicitly on a machine sized for them rather than on every push.
$milestoneTier = @('SharedPublication-DirectoryDebt', 'SharedPublication-NamespaceTransactions',
    'SharedPublication-Repair', 'SharedPublication-Scrub',
    'SharedPublication-FaultFree-ReaderBesideWriter',
    'SharedPublication-FaultFree-TwoWriters-WithReader',
    'SharedPublication-OneTermination-ReaderBesideWriter',
    'SharedPublication-OneTermination-TwoWriters-WithReader',
    'SharedPublication-TwoTerminations-ReaderBesideWriter',
    'SharedPublication-TwoTerminations-TwoWriters-WithReader',
    'SharedPublication-DoubleFault-TwoWriters-OneDoc',
    'SharedPublication-Witness-FaultFreeEachWriterPublishes')
$evidenceTier = @('SharedPublication', 'SharedPublication-ThreeDocs',
    'SharedPublication-ThreeRequests', 'SharedPublication-ThreeWriters',
    'SharedPublication-HealthyTransactions', 'SharedPublication-SharedTransactions',
    'SharedPublication-UnitMultiWriterTransaction', 'SharedPublication-ReportedRepair',
    'SharedPublication-ReportedRepairOverflow',
    'SharedPublication-Witness-ARecoveryAppliesTheSecondTransactionSwap',
    'SharedPublication-FaultFree-TwoWriters-Transactions',
    'SharedPublication-FaultFree-TwoWriters-SingleDocIngest',
    'SharedPublication-FaultFree-ThreeWriters-Transactions',
    'SharedPublication-OneTermination-TwoWriters-Transactions',
    'SharedPublication-OneTermination-TwoWriters-SingleDocIngest',
    'SharedPublication-TwoTerminations-TwoWriters-Transactions',
    'SharedPublication-TwoTerminations-TwoWriters-SingleDocIngest',
    'SharedPublication-SingleFault-TwoWriters-Transactions',
    'SharedPublication-SingleFault-TwoWriters-SingleDocIngest',
    'SharedPublication-SingleCrash-TwoWriters-Transactions',
    'SharedPublication-SingleCrash-TwoWriters-SingleDocIngest',
    'SharedPublication-DoubleFault-TwoWriters-Transactions',
    'SharedPublication-DoubleFault-TwoWriters-SingleDocIngest')

# Positive configurations whose unreduced closure is superseded by the quotient proof.
# The pair gate still checks bounded outcomes and confirms reduced counterexamples.
$proofCovered = @('SharedPublication-HealthyTransactions',
    'SharedPublication-SharedTransactions',
    'SharedPublication-UnitMultiWriterTransaction',
    'SharedPublication',
    'SharedPublication-ThreeRequests', 'SharedPublication-ThreeWriters', 'SharedPublication-ThreeDocs')

function Write-Config([string]$name, [string[]]$header, [string]$fix, [bool]$txn,
                      [string[]]$invariants, [string[]]$properties = @(), [string]$control = 'none',
                      [int]$procs = 2, [int]$docs = 2, [int]$requests = 2, [int]$terminations = 1,
                      [int]$crashes = 1, [string]$coordControl = 'none', [bool]$mixed = $false,
                      [bool]$reference = $false,
                      [int]$directoryDebt = 0, [bool]$shared = $false,
                      [string]$preconditionMode = 'unconditional', [bool]$initialNodeRemoved = $false,
                      [int]$maxDamages = 0, [int]$blobReplicas = 1,
                      [int]$maxReads = 0, [int]$maxBacklog = 0,
                      [int]$maxStorageFaults = 0, [bool]$budgetStorageFaults = $false,
                      [string]$constraint = 'WritesBounded',
                      [bool]$multipliedRequests = $true, [bool]$publicationsFail = $true,
                      [string]$scenario = '', [bool]$reduced = $false, [bool]$symmetric = $false,
                      [bool]$escapes = $false, [string]$specOverride = '', [int]$maxRequestsOverride = 0) {
    $baseName = $name
    $name = $name -replace '^SharedPublication', $family
    $lines = @('\* Copyright (c) Michael Grier.')
    foreach ($h in $header) { $lines += '\* ' + $h }
    if ($RawUnits -and $proofCovered -contains $baseName) { $lines += '\* Pair closure: proof-covered.' }
    if ($RawUnits -or $evidenceTier -contains $baseName) { $lines += '\* Tier: evidence.' }
    elseif ($milestoneTier -contains $baseName) { $lines += '\* Tier: milestone.' }
    $flag = { param($b) if ($b) { 'TRUE' } else { 'FALSE' } }
    $lines += 'CONSTANTS'
    $lines += "    Procs = {$((1..$procs) -join ', ')}"
    $lines += "    MaxRequests = $(if ($maxRequestsOverride -gt 0) { $maxRequestsOverride } elseif ($unitModel -and $multipliedRequests) { 9 * $requests } else { $requests })"
    if ($unitModel) {
        $lines += "    MaxWrites = $requests"
        $lines += "    InitialDirectoryDebt = $directoryDebt"
        $lines += "    InitialNodeRemoved = $(& $flag $initialNodeRemoved)"
        $lines += "    TransactionPreconditions = `"$preconditionMode`""
    }
    $lines += "    MaxDamages = $maxDamages"
    $lines += "    MaxBacklog = $maxBacklog"
    $lines += "    MaxStorageFaults = $maxStorageFaults"
    $lines += "    StorageFaultsBudgeted = $(& $flag $budgetStorageFaults)"
    $lines += "    MaxTerminations = $terminations"
    $lines += "    MaxCrashes = $crashes"
    $lines += "    MaxReads = $maxReads"
    $lines += '    MaxLeases = 0'
    $lines += '    NSlots = 0'
    $lines += '    MaxListings = 0'
    $lines += '    MaxDiscoveries = 0'
    $lines += '    MaxUpgrades = 0'
    $lines += "    Escapes = $(& $flag $escapes)"
    $lines += "    PublicationsFail = $(& $flag ($publicationsFail -and -not $shared))"
    $lines += "    CrashFences = $(& $flag $shared)"
    $lines += '    UpSteps = 0'
    $lines += '    Callbacks = FALSE'
    $lines += '    Notifications = FALSE'
    $scenarioName = if ($scenario) { $scenario } else { "Plain$procs" }
    $lines += "    Scenario = `"$scenarioName`""
    $lines += "    Control = `"$coordControl`""
    $lines += "    Docs = {$((1..$docs) -join ', ')}"
    $lines += '    NPtr = 3'
    $lines += "    NBlob = $blobReplicas"
    $lines += "    PubControl = `"$control`""
    $lines += $(if ($specOverride -and $RawUnits) { "SPECIFICATION $specOverride" } elseif ($RecoveryUnits -and -not $reference -and $reduced) { 'SPECIFICATION SpReducedQuotientSpec' } elseif ($RecoveryUnits -and -not $reference) { 'SPECIFICATION QuotientSpec' } elseif ($RawUnits -and $shared) { 'SPECIFICATION SpSharedSpec' } elseif ($RawUnits) { 'SPECIFICATION SpFileSpec' } else { 'SPECIFICATION SpSpec' })
    if ($unitModel -and ($specOverride -eq '' -or $specOverride -in @('SpSpec', 'SpSharedSpec'))) {
        $lines += "CONSTRAINT $constraint"
        if ($RecoveryUnits -and -not $reference) {
            $lines += $(if ($symmetric) { 'VIEW SymmetricQuotientView' } else { 'VIEW QuotientView' })
        }
    }
    $lines += 'INVARIANTS'
    $lines += ($invariants | ForEach-Object {
        if ($RecoveryUnits -and -not $reference -and $_ -eq 'SpTypeOK') { '    QuotientTypeOK' }
        else { "    $_" }
    })
    if ($RecoveryUnits -and -not $reference) { $lines += '    OnlyOrdinaryRequestsConsumeTheBudget' }
    if ($properties.Count -gt 0) { $lines += 'PROPERTIES'; $lines += ($properties | ForEach-Object { "    $_" }) }
    $lines += 'CHECK_DEADLOCK FALSE'
    $text = ($lines -join "`n") + "`n"
    [System.IO.File]::WriteAllText((Join-Path $spec "$name.cfg"), $text, $utf8)
}

$all = @('SpTypeOK', 'DurablePointerHasBlob', 'LivePointerHasBlob',
         'LivePointersHaveTheirNode', 'DurablePointersHaveTheirNode', 'EveryDocumentHasAMajority',
         'OutcomeIsFixedOnceRecovered', 'AHealthyHolderFindsEveryDocumentSettled')
$props = @('OnlyAHolderChangesADocument', 'ARecoveryWithNothingToDoDoesNotStartAUnit',
           'NoActionAfterDoubleFault', 'SpNoTransactionalAfterDoubleFault', 'DoubleFaultsMarkStoreUnhealthy',
           'StorageFaultUsesItsBudget')

if ($unitModel) {
    if ($RecoveryUnits) { $all += @('DocumentWorkUsesCurrentGeneration', 'StoredVersionsNeverLeadTheGeneration') }
    $repairInvariants = $all + @('RepairHoldsExclusionWithAnOddCount', 'RepairRefusesRecoveryRequired')
    $repairProperties = $props + @('PointerRepairOnlyFillsTheMissingReplicaWithTheRead',
        'BlobRepairCopiesOnlyANamedVersionWithAVerifiedSource')
    Write-Config -name 'SharedPublication-Repair' -header @(
        'One lost pointer or blob replica is repaired from the current verified content:',
        'every invariant and property holds.') -fix 'record' -txn $false -invariants $repairInvariants -properties $repairProperties -procs 1 -docs 1 -requests 1 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Witness-APointerReplicaIsLost' -header @(
        'TLC must report Witness_APointerReplicaIsLost violated.') -fix 'record' -txn $false -invariants @('Witness_APointerReplicaIsLost') -procs 1 -docs 1 -requests 1 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Witness-APointerRepairSyncs' -header @(
        'TLC must report Witness_APointerRepairSyncs violated.') -fix 'record' -txn $false -invariants @('Witness_APointerRepairSyncs') -procs 1 -docs 1 -requests 1 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Witness-ABlobReplicaIsLost' -header @(
        'TLC must report Witness_ABlobReplicaIsLost violated.') -fix 'record' -txn $false -invariants @('Witness_ABlobReplicaIsLost') -procs 1 -docs 1 -requests 1 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Witness-ABlobRepairSyncs' -header @(
        'TLC must report Witness_ABlobRepairSyncs violated.') -fix 'record' -txn $false -invariants @('Witness_ABlobRepairSyncs') -procs 1 -docs 1 -requests 1 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Control-RepairWithoutExclusion' -header @(
        'Negative control: a repair runs without writer exclusion.',
        'TLC must report RepairHoldsExclusionWithAnOddCount violated.') -fix 'record' -txn $false -invariants @('RepairHoldsExclusionWithAnOddCount') -control 'repair-without-exclusion' -procs 1 -docs 1 -requests 1 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Control-RepairUnderRecovery' -header @(
        'Negative control: a repair runs while recovery is required.',
        'TLC must report RepairRefusesRecoveryRequired violated.') -fix 'record' -txn $false -invariants @('RepairRefusesRecoveryRequired') -control 'repair-under-recovery' -procs 1 -docs 1 -requests 1 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Control-RepairStalePointer' -header @(
        'Negative control: a stale pointer report repairs a missing replica.',
        'TLC must report PointerRepairOnlyFillsTheMissingReplicaWithTheRead violated.') -fix 'record' -txn $false -invariants @('SpTypeOK') -properties @('PointerRepairOnlyFillsTheMissingReplicaWithTheRead') -control 'repair-stale-pointer' -procs 1 -docs 1 -requests 2 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Control-RepairUnverifiedBlob' -header @(
        'Negative control: a blob is repaired without a verified source.',
        'TLC must report BlobRepairCopiesOnlyANamedVersionWithAVerifiedSource violated.') -fix 'record' -txn $false -invariants @('SpTypeOK') -properties @('BlobRepairCopiesOnlyANamedVersionWithAVerifiedSource') -control 'repair-unverified-blob' -procs 1 -docs 1 -requests 1 -maxDamages 1 -blobReplicas 2

    $scrubInvariants = $all + @('RepairHoldsExclusionWithAnOddCount',
        'ScrubHoldsExclusionWithAnOddCount', 'ScrubDoesNotReportRemovedDocuments')
    $scrubProperties = $props + @('ScrubVisitOnlyRepairsListedDamage')
    Write-Config -name 'SharedPublication-Scrub' -header @(
        'A scrub snapshots the listed documents and repairs one visited document per hold:',
        'every invariant and property holds.') -fix 'record' -txn $false -invariants $scrubInvariants -properties $scrubProperties -procs 1 -docs 1 -requests 2 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Witness-AScrubSkippedARemovedDocument' -header @(
        'TLC must report Witness_AScrubSkippedARemovedDocument violated.') -fix 'record' -txn $true -invariants @('SpTypeOK') -properties @('Witness_AScrubSkippedARemovedDocument') -procs 1 -docs 1 -requests 3 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Witness-AScrubRepairsAPointer' -header @(
        'TLC must report Witness_AScrubRepairsAPointer violated.') -fix 'record' -txn $false -invariants @('SpTypeOK') -properties @('Witness_AScrubRepairsAPointer') -procs 1 -docs 1 -requests 3 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Witness-AScrubRepairsABlob' -header @(
        'TLC must report Witness_AScrubRepairsABlob violated.') -fix 'record' -txn $false -invariants @('SpTypeOK') -properties @('Witness_AScrubRepairsABlob') -procs 1 -docs 1 -requests 3 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Witness-AScrubFailedWithWorkRemaining' -header @(
        'TLC must report Witness_AScrubFailedWithWorkRemaining violated.') -fix 'record' -txn $false -invariants @('Witness_AScrubFailedWithWorkRemaining') -procs 1 -docs 1 -requests 3 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Witness-AScrubCompleted' -header @(
        'TLC must report Witness_AScrubCompleted violated.') -fix 'record' -txn $false -invariants @('Witness_AScrubCompleted') -procs 1 -docs 1 -requests 3 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2
    Write-Config -name 'SharedPublication-Control-ScrubReportsRemoved' -header @(
        'Negative control: a removed document is reported as damage.',
        'TLC must report ScrubDoesNotReportRemovedDocuments violated.') -fix 'record' -txn $true -invariants @('ScrubDoesNotReportRemovedDocuments') -control 'scrub-reports-removed' -procs 1 -docs 1 -requests 3 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2

    $reportInvariants = $all + @('RepairBacklogIsBoundedAndDistinct')
    $reportProperties = $props + @('BacklogEvictionChangesNoReplicas',
        'ReportedDrainCopiesOnlyAVerifiedNamedBlob')
    Write-Config -name 'SharedPublication-ReportedRepair' -header @(
        'A read reports damaged blob identity and a writer re-verifies and repairs it:',
        'every invariant and property holds.') -fix 'record' -txn $false -invariants $reportInvariants -properties $reportProperties -procs 1 -docs 1 -requests 2 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2 -maxReads 1 -maxBacklog 2
    Write-Config -name 'SharedPublication-ReportedRepairOverflow' -header @(
        'A bounded backlog evicts the oldest distinct findings: every invariant and property holds.') -fix 'record' -txn $false -invariants $reportInvariants -properties $reportProperties -procs 1 -docs 2 -requests 1 -terminations 0 -crashes 0 -maxDamages 2 -blobReplicas 2 -maxReads 4 -maxBacklog 1
    Write-Config -name 'SharedPublication-Witness-ABlobIsReported' -header @(
        'TLC must report Witness_ABlobIsReported violated.') -fix 'record' -txn $false -invariants @('Witness_ABlobIsReported') -procs 1 -docs 1 -requests 1 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2 -maxReads 1 -maxBacklog 2
    Write-Config -name 'SharedPublication-Witness-ABacklogOverflows' -header @(
        'TLC must report Witness_ABacklogOverflows violated.') -fix 'record' -txn $false -invariants @('Witness_ABacklogOverflows') -procs 1 -docs 2 -requests 1 -terminations 0 -crashes 0 -maxDamages 2 -blobReplicas 2 -maxReads 4 -maxBacklog 1
    Write-Config -name 'SharedPublication-Witness-AReportedBlobIsDrained' -header @(
        'TLC must report Witness_AReportedBlobIsDrained violated.') -fix 'record' -txn $false -invariants @('SpTypeOK') -properties @('Witness_AReportedBlobIsDrained') -procs 1 -docs 1 -requests 2 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2 -maxReads 1 -maxBacklog 2
    Write-Config -name 'SharedPublication-Witness-AReportIsRequeued' -header @(
        'TLC must report Witness_AReportIsRequeued violated.') -fix 'record' -txn $false -invariants @('SpTypeOK') -properties @('Witness_AReportIsRequeued') -procs 1 -docs 1 -requests 2 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2 -maxReads 1 -maxBacklog 2
    Write-Config -name 'SharedPublication-Witness-ABacklogIsLost' -header @(
        'TLC must report Witness_ABacklogIsLost violated.') -fix 'record' -txn $false -invariants @('SpTypeOK') -properties @('Witness_ABacklogIsLost') -procs 1 -docs 1 -requests 1 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2 -maxReads 1 -maxBacklog 2
    Write-Config -name 'SharedPublication-Witness-AHaltLosesTheBacklog' -header @(
        'TLC must report Witness_AHaltLosesTheBacklog violated.') -fix 'record' -txn $true -invariants @('SpTypeOK') -properties @('Witness_AHaltLosesTheBacklog') -procs 1 -docs 1 -requests 1 -terminations 0 -crashes 0 -maxDamages 1 -blobReplicas 2 -maxReads 1 -maxBacklog 2 -maxStorageFaults 1 -budgetStorageFaults $true

    Write-Config 'SharedPublication-HealthyTransactions' @('Two writers transact without host or process loss: every invariant and property holds.') 'record' $true $all $props 'none' 2 2 2 0 0
    Write-Config 'SharedPublication-Witness-UnbudgetedStorageFaultOrdering' @('TLC must report Witness_UnbudgetedStorageFaultOrdering violated.') 'record' $true @('SpTypeOK') @('Witness_UnbudgetedStorageFaultOrdering') 'none' 2 1 1 0 0 -constraint UnbudgetedStorageFaultOrderingFocus -reduced $true
    Write-Config 'SharedPublication-SharedTransactions' @('Shared coordination with transactions: every invariant and property holds.') 'record' $true $all $props 'none' 2 2 2 1 1 -shared $true
    Write-Config 'SharedPublication-UnitMultiWriterTransaction' @('Two transaction writers and two documents with recovery units: every invariant and property holds.') 'record' $true $all $props 'none' 2 2 1 1 1
    Write-Config 'SharedPublication-DirectoryDebt' @('Directory-debt units precede transaction recovery: every invariant and property holds.') 'record' $true $all $props 'none' 2 1 1 0 2 -directoryDebt 1
    Write-Config 'SharedPublication-Witness-DirectoryDebtUnitRuns' @('TLC must report Witness_ADirectoryDebtUnitRuns violated.') 'record' $false @('Witness_ADirectoryDebtUnitRuns') @() 'none' 2 1 1 0 1 -directoryDebt 1
    Write-Config 'SharedPublication-Witness-DirectoryDebtUnitClearsTheRecord' @('TLC must report Witness_ADirectoryDebtUnitClearsTheRecord violated.') 'record' $false @('SpTypeOK') @('Witness_ADirectoryDebtUnitClearsTheRecord') 'none' 2 1 1 0 2 -directoryDebt 1
    Write-Config 'SharedPublication-ReferenceTransaction' @('The bounded unreduced transaction reference: every invariant and property holds.') 'record' $true $all $props 'none' 1 1 1 0 0 -reference $true
    Write-Config 'SharedPublication-TransactionUnits' @('Transaction recovery in separate exclusion units: every invariant and property holds.') 'record' $true $all $props 'none' 1 1 1 0 0
    Write-Config 'SharedPublication-NamespaceTransactions' @('One namespace tree supports remove, recreate and recovery: every invariant and property holds.') 'record' $true $all $props 'none' 1 1 2 1 1
    Write-Config 'SharedPublication-Witness-RecoveryCompletesAllUnits' @('TLC must report Witness_ARecoveryCompletesAllUnits violated.') 'record' $true @('Witness_ARecoveryCompletesAllUnits') @() 'none' 1 1 1 0 0
    Write-Config 'SharedPublication-Witness-AWriteCollects' @('TLC must report Witness_AWriteCollects violated.') 'record' $false @('SpTypeOK') @('Witness_AWriteCollects') 'none' 1 1 1 0 0
    Write-Config 'SharedPublication-Witness-WriterRefusedBetweenUnits' @('TLC must report Witness_AWriterIsRefusedBetweenRecoveryUnits violated.') 'record' $false @('Witness_AWriterIsRefusedBetweenRecoveryUnits') @() 'none' 2 1 2 0 0
    foreach ($witness in @('ALiveRollbackCollects', 'ARecoveryCollectsACommittedTransaction',
                          'ARollbackCollectionFailureRequiresRecovery')) {
        Write-Config "SharedPublication-Witness-$witness" @("TLC must report Witness_$witness violated.") 'record' $true @('SpTypeOK') @("Witness_$witness") 'none' 1 1 1 0 0
    }
    Write-Config 'SharedPublication-Witness-ATransactionPreparesTwoDocuments' @('TLC must report Witness_ATransactionPreparesTwoDocuments violated.') 'record' $true @('SpTypeOK', 'Witness_ATransactionPreparesTwoDocuments') @() 'none' 1 2 1 0 0
    Write-Config 'SharedPublication-Witness-ATransactionPlansDigestPreconditions' @('TLC must report Witness_ATransactionPlansDigestPreconditions violated.') 'record' $true @('SpTypeOK', 'Witness_ATransactionPlansDigestPreconditions') @() 'none' 1 2 1 0 0 -preconditionMode all
    Write-Config 'SharedPublication-Witness-ATransactionAcceptsDigestPreconditions' @('TLC must report Witness_ATransactionAcceptsDigestPreconditions violated.') 'record' $true @('SpTypeOK', 'Witness_ATransactionAcceptsDigestPreconditions') @() 'none' 1 2 1 0 0 -preconditionMode all
    Write-Config 'SharedPublication-Witness-ATransactionRejectsDigestMismatch' @('TLC must report Witness_ATransactionRejectsDigestMismatch violated.') 'record' $true @('SpTypeOK') @('Witness_ATransactionRejectsDigestMismatch') 'none' 1 2 1 0 0 -preconditionMode all
    Write-Config 'SharedPublication-Witness-AnAbsentDocumentRejectsDigestRemoval' @('TLC must report Witness_AnAbsentDocumentRejectsDigestRemoval violated.') 'record' $true @('SpTypeOK', 'DigestPreconditionsNameVersions') @('Witness_AnAbsentDocumentRejectsDigestRemoval') 'none' 1 2 1 0 0 -preconditionMode all -initialNodeRemoved $true -publicationsFail $false -constraint AbsentDigestRemovalFocus -specOverride 'SpSpec'
    foreach ($suffix in @('', 'Symmetric')) {
        Write-Config "SharedPublication-Witness-TwoNonRootRemovals$suffix" @('TLC must report Witness_TwoNonRootRemovalsComplete violated.') 'record' $true @('SpTypeOK', 'Witness_TwoNonRootRemovalsComplete') @() 'none' 1 2 1 0 0 -maxRequestsOverride 18 -initialNodeRemoved $true -publicationsFail $false -constraint TwoNonRootRemovalsFocus -specOverride 'SpSpec' -symmetric ($suffix -eq 'Symmetric')
    }
    if ($RawUnits) {
        Write-Config 'SharedPublication-Witness-ARecoveryCompletionFails' @('TLC must report Witness_ARecoveryCompletionFails violated.') 'record' $true @('SpTypeOK') @('Witness_ARecoveryCompletionFails') 'none' 1 1 1 0 0
        Write-Config 'SharedPublication-SharedRecoveryCompletion' @('Shared coordination cannot fail its atomic completion unit: every invariant and property holds.') 'record' $true @('SpTypeOK') @('Witness_ARecoveryCompletionFails') 'none' 1 1 1 0 0 -specOverride 'SpSharedSpec'
    }
    Write-Config 'SharedPublication-Witness-ATransactionRejectsExpectedAbsent' @('TLC must report Witness_ATransactionRejectsExpectedAbsent violated.') 'record' $true @('SpTypeOK') @('Witness_ATransactionRejectsExpectedAbsent') 'none' 1 2 1 0 0 -preconditionMode all
    Write-Config 'SharedPublication-Witness-ACrashLeavesTwoTransactionSwapsPrepared' @('TLC must report Witness_ACrashLeavesTwoTransactionSwapsPrepared violated.') 'record' $true @('SpTypeOK', 'Witness_ACrashLeavesTwoTransactionSwapsPrepared') @() 'none' 1 2 1 0 1
    Write-Config 'SharedPublication-Witness-ARecoveryAppliesTheSecondTransactionSwap' @('TLC must report Witness_ARecoveryAppliesTheSecondTransactionSwap violated.') 'record' $true @('SpTypeOK', 'Witness_ARecoveryAppliesTheSecondTransactionSwap') @() 'none' 2 2 2 0 1 -shared $true
    Write-Config 'SharedPublication-Witness-AWriteRemoveCollisionIsRejected' @('TLC must report Witness_AWriteRemoveCollisionIsRejected violated.') 'record' $true @('SpTypeOK') @('Witness_AWriteRemoveCollisionIsRejected') 'none' 1 1 1 0 0
    $ingestInvariants = $all + @('NamedContentHasAHealthyReplica')
    $ingestProperties = $props + @('PreparedIngestHasDurableQuorum')
    Write-Config 'SharedPublication-ContentIngest' @('Content is staged beside exclusion, then a transaction tops its replicas up to a durable', 'quorum before begin: every invariant and property holds.') 'record' $true $ingestInvariants $ingestProperties 'content-ingest' 1 1 1 0 0 'none' $false $false 0 $false 'unconditional' $false 0 3
    Write-Config 'SharedPublication-Control-IngestWithoutDurableQuorum' @('Negative control: a transaction names live staged content with no durable replica.', 'TLC must report DurablePointerHasBlob violated.') 'record' $true @('DurablePointerHasBlob') @() 'ingest-quorum-skipped' 1 1 1 0 0 'none' $false $false 0 $false 'unconditional' $false 0 3
    Write-Config 'SharedPublication-Witness-AClientStagesBesideExclusion' @('TLC must report Witness_AClientStagesBesideExclusion violated.') 'record' $true @('Witness_AClientStagesBesideExclusion') @() 'content-ingest' 2 1 1 0 0 'none' $false $false 0 $false 'unconditional' $false 0 3
    Write-Config 'SharedPublication-Witness-ATransactionTopsUpStagedContent' @('TLC must report Witness_ATransactionTopsUpStagedContent violated.') 'record' $true @('SpTypeOK') @('Witness_ATransactionTopsUpStagedContent') 'content-ingest' 1 1 1 0 0 'none' $false $false 0 $false 'unconditional' $false 0 3
    Write-Config 'SharedPublication-Witness-ANamingOfSweptStagedContentIsRefused' @('TLC must report Witness_ANamingOfSweptStagedContentIsRefused violated.') 'record' $true @('SpTypeOK') @('Witness_ANamingOfSweptStagedContentIsRefused') 'content-ingest' 1 1 1 0 0 'none' $false $false 0 $false 'unconditional' $false 0 3
    Write-Config 'SharedPublication-Witness-ADamagedIngestIsNamed' @('TLC must report Witness_ADamagedIngestIsNamed violated.') 'record' $true @('Witness_ADamagedIngestIsNamed') @() 'content-ingest' 1 1 1 0 0 'none' $false $false 0 $false 'unconditional' $false 1 3
    Write-Config 'SharedPublication-Witness-ADamagedIngestIsRepaired' @('TLC must report Witness_ADamagedIngestIsRepaired violated.') 'record' $true @('SpTypeOK') @('Witness_ADamagedIngestIsRepaired') 'ingest-damage-fixture' 1 1 1 0 0 'none' $false $false 0 $false 'unconditional' $false 1 3
    Write-Config 'SharedPublication-Witness-ADamagedIngestIsScrubbed' @('TLC must report Witness_ADamagedIngestIsScrubbed violated.') 'record' $true @('SpTypeOK') @('Witness_ADamagedIngestIsScrubbed') 'ingest-damage-fixture' 1 1 2 0 0 'none' $false $false 0 $false 'unconditional' $false 1 3

    Write-Config 'SharedPublication-Witness-AWriteBeneathRemovedNodeIsRejected' @('TLC must report Witness_AWriteBeneathRemovedNodeIsRejected violated.') 'record' $true @('SpTypeOK') @('Witness_AWriteBeneathRemovedNodeIsRejected') 'none' 1 1 1 0 0
    Write-Config 'SharedPublication-Witness-ARemovalAtExistingDocumentIsRejected' @('TLC must report Witness_ARemovalAtExistingDocumentIsRejected violated.') 'record' $true @('SpTypeOK') @('Witness_ARemovalAtExistingDocumentIsRejected') 'none' 1 1 1 0 0
    Write-Config 'SharedPublication-Witness-ARemovalBeneathExistingDocumentIsRejected' @('TLC must report Witness_ARemovalBeneathExistingDocumentIsRejected violated.') 'record' $true @('SpTypeOK') @('Witness_ARemovalBeneathExistingDocumentIsRejected') 'none' 1 1 1 0 0
    Write-Config 'SharedPublication-Witness-ANodeRemovalAtAnAbsentDocumentKeepsOtherDocumentsLive' @('TLC must report Witness_ANodeRemovalAtAnAbsentDocumentKeepsOtherDocumentsLive violated.') 'record' $true @('SpTypeOK', 'Witness_ANodeRemovalAtAnAbsentDocumentKeepsOtherDocumentsLive') @() 'none' 1 2 2 0 0 -constraint NodeRemovalAtAbsentDocumentFocus
    Write-Config 'SharedPublication-Witness-ATransactionRemovesANode' @('TLC must report Witness_ATransactionRemovesANode violated.') 'record' $true @('SpTypeOK', 'Witness_ATransactionRemovesANode') @() 'none' 1 1 1 0 0
    Write-Config 'SharedPublication-Witness-ATransactionEndsWithoutRecovery' @('TLC must report Witness_ATransactionEndsWithoutRecovery violated.') 'record' $true @('SpTypeOK', 'Witness_ATransactionEndsWithoutRecovery') @() 'none' 1 1 1 0 0
    Write-Config 'SharedPublication-Witness-PrepareFailsWithoutARecord' @('TLC must report Witness_PrepareFailsWithoutARecord violated.') 'record' $true @('SpTypeOK') @('Witness_PrepareFailsWithoutARecord') 'none' 1 1 1 0 0 'double-faults'
    Write-Config 'SharedPublication-Witness-ARollbackFailsBeforeIngest' @('TLC must report Witness_ARollbackFailsBeforeIngest violated.') 'record' $true @('SpTypeOK') @('Witness_ARollbackFailsBeforeIngest') 'none' 1 1 1 0 0 'double-faults'
    Write-Config 'SharedPublication-Witness-DoubleFaultRecoveryFromBegun' @('TLC must report Witness_ADoubleFaultRecoveryFromBegun violated.') 'record' $true @('SpTypeOK') @('Witness_ADoubleFaultRecoveryFromBegun') 'none' 2 1 2 0 0 'double-faults'
    Write-Config 'SharedPublication-Witness-DoubleFaultRecoveryCompletes' @('TLC must report Witness_ADoubleFaultRecoveryCompletes violated.') 'record' $true @('SpTypeOK') @('Witness_ADoubleFaultRecoveryCompletes') 'none' 2 1 2 0 0 'double-faults'
    Write-Config 'SharedPublication-Witness-PrepareRollbackJournalFailureRecovers' @('TLC must report Witness_PrepareRollbackFailureRecovers violated.') 'record' $true @('SpTypeOK') @('Witness_PrepareRollbackFailureRecovers') 'none' 2 1 4 0 0 'double-fault-journal' -multipliedRequests $false -maxStorageFaults 1 -budgetStorageFaults $true -constraint 'PrepareRollbackWitnessConstraint'
    Write-Config 'SharedPublication-Witness-PrepareRollbackSweepFailureRecovers' @('TLC must report Witness_PrepareRollbackFailureRecovers violated.') 'record' $true @('SpTypeOK') @('Witness_PrepareRollbackFailureRecovers') 'none' 2 1 4 0 0 'double-fault-sweep' -multipliedRequests $false -maxStorageFaults 1 -budgetStorageFaults $true -constraint 'PrepareRollbackWitnessConstraint'
    Write-Config 'SharedPublication-Witness-NewInstanceReopensAfterDoubleFault' @('TLC must report Witness_ANewInstanceReopensAfterDoubleFault violated.') 'record' $true @('SpTypeOK') @('Witness_ANewInstanceReopensAfterDoubleFault') 'none' 1 1 2 0 0 'double-faults'
    Write-Config 'SharedPublication-Witness-WriteSucceedsAfterDoubleFaultRecovery' @('TLC must report Witness_AWriteSucceedsAfterDoubleFaultRecovery violated.') 'record' $true @('SpTypeOK', 'Witness_AWriteSucceedsAfterDoubleFaultRecovery') @() 'none' 2 1 2 0 0 'double-faults' -multipliedRequests $true
    Write-Config 'SharedPublication-Control-DoubleFaultTransactional' @('Negative control: a transaction starts while the marker is absent.', 'TLC must report SpNoTransactionalAfterDoubleFault violated.') 'record' $true @('SpTypeOK') @('SpNoTransactionalAfterDoubleFault') 'none' 2 1 2 0 0 'double-fault-transactional'
    Write-Config 'SharedPublication-Witness-RepairAfterDoubleFault' @('TLC must report Witness_RepairAfterDoubleFault violated.') 'record' $true @('SpTypeOK', 'Witness_RepairAfterDoubleFault') @() 'none' 2 1 2 0 0 'double-faults' -maxDamages 1 -blobReplicas 2
    Write-Config 'SharedPublication-Witness-ScrubAfterDoubleFault' @('TLC must report Witness_ScrubAfterDoubleFault violated.') 'record' $true @('SpTypeOK', 'Witness_ScrubAfterDoubleFault') @() 'none' 2 1 2 0 0 'double-faults' -maxDamages 1 -blobReplicas 2
    Write-Config 'SharedPublication-Witness-RecoveryRetriesAfterUnitFailure' @('TLC must report Witness_ARecoveryRetriesAfterUnitFailure violated.') 'record' $true @('SpTypeOK', 'Witness_ARecoveryRetriesAfterUnitFailure') @() 'none' 2 1 2 0 0 -maxStorageFaults 2 -budgetStorageFaults $true -multipliedRequests $false
    Write-Config 'SharedPublication-Witness-AStorageFaultIsTaken' @('TLC must report Witness_AStorageFaultIsTaken violated.') 'record' $true @('SpTypeOK') @('Witness_AStorageFaultIsTaken') 'none' 1 1 1 0 0 -maxStorageFaults 1 -budgetStorageFaults $true
    Write-Config 'SharedPublication-StorageFaultBudgetZero' @('No storage fault is taken at budget zero: every invariant and property holds.') 'record' $true @('SpTypeOK') @('Witness_AStorageFaultIsTaken') 'none' 1 1 1 0 0 -maxStorageFaults 0 -budgetStorageFaults $true

    $vacuousNote = 'Fault-only checks vacuous here: OutcomeIsFixedOnceRecovered, ARecoveryWithNothingToDoDoesNotStartAUnit, NoActionAfterDoubleFault, DoubleFaultsMarkStoreUnhealthy.'
    Write-Config 'SharedPublication-FaultFree-OneClient-Transactions' @('One client runs transactions with zero faults: every invariant and property holds.', $vacuousNote) 'record' $true $all $props 'none' 1 2 1 0 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false
    Write-Config 'SharedPublication-FaultFree-OneClient-SingleDocIngest' @('One client stages content and names it in a one-swap transaction with zero faults: every invariant and property holds.', $vacuousNote) 'record' $true $ingestInvariants $ingestProperties 'content-ingest' 1 1 1 0 0 -blobReplicas 3 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false
    Write-Config 'SharedPublication-FaultFree-TwoWriters-Transactions' @('Two writers run three transactions with zero faults: every invariant and property holds.', $vacuousNote) 'record' $true $all $props 'none' 2 2 3 0 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true
    Write-Config 'SharedPublication-FaultFree-ThreeWriters-Transactions' @('Three writers run three transactions with zero faults: every invariant and property holds.', $vacuousNote) 'record' $true $all $props 'none' 3 2 3 0 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true
    Write-Config 'SharedPublication-FaultFree-TwoWriters-SingleDocIngest' @('Two writers make two single-document writes via ingest and one-swap transactions with zero faults: every invariant and property holds.', $vacuousNote) 'record' $true $ingestInvariants $ingestProperties 'content-ingest' 2 1 2 0 0 -blobReplicas 3 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true
    Write-Config 'SharedPublication-FaultFree-ReaderBesideWriter' @('A reader observes beside a writer running two transactions with zero faults: every invariant and property holds.', $vacuousNote) 'record' $true $all $props 'none' 2 1 2 0 0 -maxReads 1 -maxBacklog 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -scenario ReaderAndWriter -reduced $true
    Write-Config 'SharedPublication-FaultFree-TwoWriters-WithReader' @('Two writers run two transactions with a concurrent read and zero faults: every invariant and property holds.', $vacuousNote) 'record' $true $all $props 'none' 2 1 2 0 0 -maxReads 1 -maxBacklog 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true

    Write-Config 'SharedPublication-Witness-FaultFreeWriterWaits' @('TLC must report Witness_AWriterWaits violated.') 'record' $true @('SpTypeOK', 'Witness_AWriterWaits') @() 'none' 2 1 2 0 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true
    Write-Config 'SharedPublication-Witness-FaultFreeEachWriterPublishes' @('TLC must report Witness_EachWriterPublishes violated.') 'record' $true @('SpTypeOK', 'Witness_EachWriterPublishes') @() 'none' 2 2 2 0 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reference $true
    Write-Config 'SharedPublication-Witness-FaultFreeReaderObservesWrite' @('TLC must report Witness_AReaderObservesAnotherClientsWrite violated.') 'record' $true @('SpTypeOK') @('Witness_AReaderObservesAnotherClientsWrite') 'none' 2 1 1 0 0 -maxReads 1 -maxBacklog 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -scenario ReaderAndWriter -reduced $true
    Write-Config 'SharedPublication-Witness-FaultFreeLiveRollback' @('TLC must report Witness_ALiveRollbackCollects violated.') 'record' $true @('SpTypeOK') @('Witness_ALiveRollbackCollects') 'none' 1 1 1 0 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false
    Write-Config 'SharedPublication-Witness-FaultFreeIngestBesideExclusion' @('TLC must report Witness_AClientStagesBesideExclusion violated.') 'record' $true @('SpTypeOK', 'Witness_AClientStagesBesideExclusion') @() 'content-ingest' 2 1 2 0 0 -blobReplicas 3 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true

    $termVacuousNote = 'Double-fault checks vacuous here (MaxStorageFaults = 0): NoActionAfterDoubleFault, DoubleFaultsMarkStoreUnhealthy.'
    Write-Config 'SharedPublication-OneTermination-TwoWriters-Transactions' @('Two writers run two transactions with one client termination and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $all $props 'none' 2 2 2 1 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-OneTermination-TwoWriters-SingleDocIngest' @('Two writers make two single-document staged-ingest writes with one client termination and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $ingestInvariants $ingestProperties 'content-ingest' 2 1 2 1 0 -blobReplicas 3 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-OneTermination-ReaderBesideWriter' @('A reader observes beside a writer running two transactions with one client termination and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $all $props 'none' 2 1 2 1 0 -maxReads 1 -maxBacklog 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -scenario ReaderAndWriter
    Write-Config 'SharedPublication-OneTermination-TwoWriters-WithReader' @('Two writers run two transactions with a concurrent read, one client termination, and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $all $props 'none' 2 1 2 1 0 -maxReads 1 -maxBacklog 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true

    Write-Config 'SharedPublication-Witness-OneTerminationWaiting' @('TLC must report Witness_AClientTerminatesWhileWaiting violated.') 'record' $true @('SpTypeOK') @('Witness_AClientTerminatesWhileWaiting') 'none' 2 1 2 1 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-Witness-OneTerminationBeforeBegin' @('TLC must report Witness_AHolderTerminatesBeforeBegin violated.') 'record' $true @('SpTypeOK') @('Witness_AHolderTerminatesBeforeBegin') 'none' 2 1 2 1 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-Witness-OneTerminationBeforePrepare' @('TLC must report Witness_AHolderTerminatesBeforePrepare violated.') 'record' $true @('SpTypeOK') @('Witness_AHolderTerminatesBeforePrepare') 'none' 2 1 2 1 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-Witness-OneTerminationDuringSwaps' @('TLC must report Witness_AHolderTerminatesDuringSwaps violated.') 'record' $true @('SpTypeOK') @('Witness_AHolderTerminatesDuringSwaps') 'none' 2 1 2 1 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-Witness-OneTerminationDuringCollection' @('TLC must report Witness_AHolderTerminatesDuringCollection violated.') 'record' $true @('SpTypeOK') @('Witness_AHolderTerminatesDuringCollection') 'none' 2 1 2 1 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-Witness-OneTerminationMidIngestBesideExclusion' @('TLC must report Witness_AClientTerminatesMidIngestBesideExclusion violated.') 'record' $true @('SpTypeOK') @('Witness_AClientTerminatesMidIngestBesideExclusion') 'content-ingest' 2 1 2 1 0 -blobReplicas 3 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true

    Write-Config 'SharedPublication-TwoTerminations-TwoWriters-Transactions' @('Two writers run two transactions with two client terminations and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $all $props 'none' 2 2 2 2 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-TwoTerminations-TwoWriters-SingleDocIngest' @('Two writers make two single-document staged-ingest writes with two client terminations and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $ingestInvariants $ingestProperties 'content-ingest' 2 1 2 2 0 -blobReplicas 3 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-TwoTerminations-ReaderBesideWriter' @('A reader observes beside a writer running two transactions with two client terminations and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $all $props 'none' 2 1 2 2 0 -maxReads 1 -maxBacklog 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -scenario ReaderAndWriter
    Write-Config 'SharedPublication-TwoTerminations-TwoWriters-WithReader' @('Two writers run two transactions with a concurrent read, two client terminations, and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $all $props 'none' 2 1 2 2 0 -maxReads 1 -maxBacklog 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    Write-Config 'SharedPublication-Witness-TwoTerminationsDuringRecovery' @('TLC must report Witness_ARecovererTerminatesDuringRecoveryStep violated.') 'record' $true @('SpTypeOK') @('Witness_ARecovererTerminatesDuringRecoveryStep') 'none' 2 1 2 2 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -symmetric $true
    if (-not $RecoveryUnits) {
        Write-Config 'SharedPublication-StalledClient-WritersAndRead' @('Under fairness for every client except a stalled writer (process 1), every waiting request ends (granted or withdrawn) and every read completes (accepted or rejected): every invariant and property holds.') 'record' $true @('SpTypeOK') @('AWaitersRequestEndsDespiteStall', 'AReadCompletesDespiteStall') 'none' 2 1 2 0 0 -maxReads 1 -maxBacklog 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -escapes $true -specOverride 'SpStallFairSpec'
        Write-Config 'SharedPublication-StalledClient-Ingest' @('Under fairness for every client except a stalled writer (process 1), every waiting request ends and every in-progress staged ingest completes: every invariant and property holds.') 'record' $true @('SpTypeOK') @('AWaitersRequestEndsDespiteStall', 'AnIngestCompletesDespiteStall') 'content-ingest' 2 1 2 0 0 -blobReplicas 2 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -escapes $true -specOverride 'SpStallFairSpec'
        Write-Config 'SharedPublication-Control-StalledClientWaiterCannotGiveUp' @('Negative control: a waiter cannot withdraw (Escapes = FALSE) while process 1 stalls holding exclusion.', 'TLC must report AWaitersRequestEndsDespiteStall violated.') 'record' $true @('SpTypeOK') @('AWaitersRequestEndsDespiteStall') 'none' 2 1 2 0 0 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -escapes $false -specOverride 'SpStallFairSpec'
    }

    Write-Config 'SharedPublication-SingleFault-OneClient-Transactions' @('One client runs a transaction with one budgeted storage fault and zero crashes: every invariant and property holds.') 'record' $true $all $props 'none' 1 2 1 0 0 -maxStorageFaults 1 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false
    Write-Config 'SharedPublication-SingleFault-OneClient-SingleDocIngest' @('One client stages content and names it in a one-swap transaction with one budgeted storage fault and zero crashes: every invariant and property holds.') 'record' $true $ingestInvariants $ingestProperties 'content-ingest' 1 1 1 0 0 -blobReplicas 3 -maxStorageFaults 1 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false
    Write-Config 'SharedPublication-SingleFault-TwoWriters-Transactions' @('Two writers run two transactions with one budgeted storage fault and zero crashes: every invariant and property holds.') 'record' $true $all $props 'none' 2 2 2 0 0 -maxStorageFaults 1 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true
    Write-Config 'SharedPublication-SingleFault-TwoWriters-SingleDocIngest' @('Two writers make two single-document staged-ingest writes with one budgeted storage fault and zero crashes: every invariant and property holds.') 'record' $true $ingestInvariants $ingestProperties 'content-ingest' 2 1 2 0 0 -blobReplicas 3 -maxStorageFaults 1 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true

    Write-Config 'SharedPublication-SingleCrash-OneClient-Transactions' @('One client runs a transaction with one host crash and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $all $props 'none' 1 2 1 0 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false
    Write-Config 'SharedPublication-SingleCrash-OneClient-SingleDocIngest' @('One client stages content and names it in a one-swap transaction with one host crash and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $ingestInvariants $ingestProperties 'content-ingest' 1 1 1 0 1 -blobReplicas 3 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false
    Write-Config 'SharedPublication-SingleCrash-TwoWriters-Transactions' @('Two writers run two transactions with one host crash and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $all $props 'none' 2 2 2 0 1 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true
    Write-Config 'SharedPublication-SingleCrash-TwoWriters-SingleDocIngest' @('Two writers make two single-document staged-ingest writes with one host crash and zero storage faults: every invariant and property holds.', $termVacuousNote) 'record' $true $ingestInvariants $ingestProperties 'content-ingest' 2 1 2 0 1 -blobReplicas 3 -maxStorageFaults 0 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true

    $doubleFaultState = @('AttachmentMatchesTheProcess', 'HaltedInstanceCanReopen', 'DoubleFaultRecoveryEnabled', 'DoubleFaultRepairEnabled', 'DoubleFaultScrubEnabled')
    $doubleFaultSteps = @('DoubleFaultMarkerTracksRecovery', 'RecoveryUnitFailureEndsOnlyItsInstance')
    $doubleFaultAll = $all + $doubleFaultState
    $doubleFaultIngest = $ingestInvariants + $doubleFaultState + @('HaltedInstancesDoNotStage')
    $doubleFaultProps = $props + $doubleFaultSteps
    $doubleFaultIngestProps = $ingestProperties + $doubleFaultSteps
    Write-Config 'SharedPublication-DoubleFault-OneClient-Transactions' @('One client runs a transaction with two budgeted storage faults and zero crashes: every invariant and property holds.') 'record' $true $doubleFaultAll $doubleFaultProps 'none' 1 2 1 0 0 -maxStorageFaults 2 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false
    Write-Config 'SharedPublication-DoubleFault-OneClient-SingleDocIngest' @('One client stages content and names it in a one-swap transaction with two budgeted storage faults and zero crashes: every invariant and property holds.') 'record' $true $doubleFaultIngest $doubleFaultIngestProps 'content-ingest' 1 1 1 0 0 -blobReplicas 3 -maxStorageFaults 2 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false
    Write-Config 'SharedPublication-DoubleFault-TwoWriters-OneDoc' @('Two writers run two transactions on one document with two budgeted storage faults and zero crashes: every invariant and property holds.') 'record' $true $doubleFaultAll $doubleFaultProps 'none' 2 1 2 0 0 -maxStorageFaults 2 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true
    Write-Config 'SharedPublication-DoubleFault-TwoWriters-Transactions' @('Two writers run two transactions with two budgeted storage faults and zero crashes: every invariant and property holds.') 'record' $true $doubleFaultAll $doubleFaultProps 'none' 2 2 2 0 0 -maxStorageFaults 2 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true
    Write-Config 'SharedPublication-DoubleFault-TwoWriters-SingleDocIngest' @('Two writers make two single-document staged-ingest writes with two budgeted storage faults and zero crashes: every invariant and property holds.') 'record' $true $doubleFaultIngest $doubleFaultIngestProps 'content-ingest' 2 1 2 0 0 -blobReplicas 3 -maxStorageFaults 2 -budgetStorageFaults $true -multipliedRequests $false -publicationsFail $false -reduced $true -symmetric $true
    Write-Config 'SharedPublication-Witness-ARecoveryRunEndsAfterAnotherCompletes' @('TLC must report Witness_ARecoveryRunEndsAfterAnotherCompletes violated.') 'record' $true @('SpTypeOK', 'Witness_ARecoveryRunEndsAfterAnotherCompletes') @() 'none' 2 1 2 1 1
    Write-Config 'SharedPublication-Witness-ARecoveryUnitFails' @('TLC must report Witness_ARecoveryUnitFails violated.') 'record' $true @('SpTypeOK') @('Witness_ARecoveryUnitFails') 'none' 1 1 1 0 0
    Write-Config 'SharedPublication-Witness-ARecoveryRemovesANode' @('TLC must report Witness_ARecoveryRemovesANode violated.') 'record' $true @('SpTypeOK', 'Witness_ARecoveryRemovesANode') @() 'none' 2 1 1 1 1
    Write-Config 'SharedPublication-Witness-ADirectoryIntentTears' @('TLC must report Witness_ADirectoryIntentTears violated.') 'record' $true @('SpTypeOK') @('Witness_ADirectoryIntentTears') 'none' 1 1 1 0 0 -initialNodeRemoved $true
    Write-Config 'SharedPublication-Witness-ADirectoryIntentIsRepaired' @('TLC must report Witness_ADirectoryIntentIsRepaired violated.') 'record' $true @('SpTypeOK') @('Witness_ADirectoryIntentIsRepaired') 'none' 1 1 1 0 0 -initialNodeRemoved $true
    Write-Config 'SharedPublication-Witness-ADirectoryIsCreatedAndRenamed' @('TLC must report Witness_ADirectoryIsCreatedAndRenamed violated.') 'record' $true @('SpTypeOK', 'Witness_ADirectoryIsCreatedAndRenamed') @() 'none' 1 1 1 0 0 -initialNodeRemoved $true
    Write-Config 'SharedPublication-Witness-ARecoveryCreatesADirectory' @('TLC must report Witness_ARecoveryCreatesADirectory violated.') 'record' $true @('SpTypeOK', 'Witness_ARecoveryCreatesADirectory') @() 'none' 2 1 1 1 1 -initialNodeRemoved $true
}

Write-Config 'SharedPublication' @('Transactions by two writers, one of which may die and the host may', 'crash: every invariant and property holds.') 'record' $true $all $props
Write-Config 'SharedPublication-ThreeRequests' @('Transactions by two writers making three requests, one of which may die and', 'the host may crash: every invariant and property holds.') 'record' $true $all $props 'none' 2 2 3
Write-Config 'SharedPublication-ThreeWriters' @('Transactions by three writers, one of which may die and the host may crash:', 'every invariant and property holds.') 'record' $true $all $props 'none' 3
Write-Config 'SharedPublication-ThreeDocs' @('Transactions over three documents by two writers, one of which may die and the', 'host may crash: every invariant and property holds.') 'record' $true $all $props 'none' 2 3

# Negative controls: name, guard, logged, control, target, kind, description, and optionally the
# coordination control, the requests, and bounds: @{ Procs; Docs; Terminations; Crashes; Why }.
# A control needs one behaviour that fails its target, so its bounds are the smallest that reach
# it, and Why says what they keep.
$controls = @(
    @('PreparedTransactionRolledBack', 'record', $true, 'none', 'Witness_ARecoveryRollsBackAPreparedTransaction', 'prop', 'Recovery rolls a prepared transaction back instead of forward from its prepare record.', 'recovery-rolls-back-a-prepared-transaction', 1,
        @{ Procs = 1; Docs = 1; Terminations = 0; Crashes = 0; Why = 'one writer, one document, one transaction; a failure after its first swap reaches recovery.' }),
    @('RecoveryContinuesAfterEmpty', 'record', $true, 'recovery-continues-after-empty', 'ARecoveryWithNothingToDoDoesNotStartAUnit', 'prop', 'A recoverer that acquires after another has finished starts work from an empty root.', 'none', 2,
        @{ Procs = 2; Docs = 1; Terminations = 0; Crashes = 0; Why = 'two writers, one document; one completed transaction leaves the other recovery to observe the empty root.' })
)
foreach ($c in $controls) {
    $inv = @('SpTypeOK'); $prop = @()
    if ($c[5] -eq 'inv') { $inv += $c[4] } else { $prop = @($c[4]) }
    $coord = if ($c.Count -gt 7) { $c[7] } else { 'none' }
    $requests = if ($c.Count -gt 8) { $c[8] } else { 2 }
    $bounds = if ($c.Count -gt 9) { $c[9] } else { @{ Procs = 2; Docs = 2; Terminations = 1; Crashes = 1 } }
    $header = @("Negative control: $($c[6])")
    if ($bounds.Why) { $header += "Bounds: $($bounds.Why)" }
    $header += "TLC must report $($c[4]) violated."
    Write-Config ('SharedPublication-Control-' + $c[0]) $header $c[1] $c[2] $inv $prop $c[3] $bounds.Procs $bounds.Docs $requests $bounds.Terminations $bounds.Crashes $coord
}

# Witnesses: name, guard, logged, description.
$witnesses = @(
    ,@('ARecoveryRollsATransactionForward', 'record', $true, 'Recovery rolls a prepared transaction forward on its document.')
)
foreach ($w in $witnesses) {
    Write-Config ('SharedPublication-Witness-' + $w[0]) @("Witness: $($w[3])", "TLC must report Witness_$($w[0]) violated, which shows it is reachable.") $w[1] $w[2] @("Witness_$($w[0])")
}

'wrote {0} configurations' -f @(Get-ChildItem $spec -File | Where-Object { $_.Name -eq "$family.cfg" -or $_.Name.StartsWith("$family-") -and $_.Extension -eq '.cfg' }).Count
