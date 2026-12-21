# Copyright (c) Michael Grier.
#
# tools/gen-pointer-publication-cfgs.ps1 -- write every PointerPublication*.cfg from tables.

$ErrorActionPreference = 'Stop'
$spec = Join-Path (Split-Path -Parent $PSScriptRoot) 'crates/canopy/spec'
$utf8 = New-Object System.Text.UTF8Encoding($false)
Get-ChildItem $spec -Filter 'PointerPublication*.cfg' | Remove-Item

function Write-Config([string]$name, [string[]]$header, [bool]$syncBeforeCollect,
                      [string[]]$invariants, [string[]]$properties = @(),
                      [bool]$maintenance = $false) {
    $lines = @('\* Copyright (c) Michael Grier.')
    foreach ($h in $header) { $lines += '\* ' + $h }
    $lines += 'CONSTANTS'
    $lines += '    NPtr = 3'
    $lines += '    NBlob = 2'
    $lines += '    Versions = {"A", "B", "C"}'
    $lines += '    Initial = "A"'
    $lines += '    MaxWrites = 2'
    $lines += '    MaxCrashes = 1'
    $lines += "    SyncBeforeCollect = $(if ($syncBeforeCollect) { 'TRUE' } else { 'FALSE' })"
    $lines += "    Maintenance = $(if ($maintenance) { 'TRUE' } else { 'FALSE' })"
    $lines += '    Control = "none"'
    $lines += 'SPECIFICATION Spec'
    $lines += 'INVARIANTS'
    $lines += ($invariants | ForEach-Object { "    $_" })
    if ($properties.Count -gt 0) {
        $lines += 'PROPERTIES'
        $lines += ($properties | ForEach-Object { "    $_" })
    }
    $lines += 'CHECK_DEADLOCK FALSE'
    $text = ($lines -join "`n") + "`n"
    [System.IO.File]::WriteAllText((Join-Path $spec "$name.cfg"), $text, $utf8)
}

$all = @('TypeOK', 'DurablePointerHasBlob', 'LivePointerHasBlob', 'IdleImpliesSettled')
$maintenanceInvariants = $all + @('IdleImpliesSettledUnlessAReplicaIsLost')
$maintenanceProperties = @('RepairOnlyFillsAMissingReplicaWithTheVote')

Write-Config 'PointerPublication' @(
    'A transactional write, its collection and recovery, with checks, repair and scrub:',
    'every invariant and property holds.') $true $maintenanceInvariants $maintenanceProperties $true
Write-Config 'PointerPublication-Settled' @(
    'A completed transaction leaves a pointer majority: every invariant and property holds.') `
    $true $all
Write-Config 'PointerPublication-Witness-APreparedTransactionIsRolledForward' @(
    'TLC must report Witness_APreparedTransactionIsRolledForward violated.') `
    $true @('Witness_APreparedTransactionIsRolledForward')
Write-Config 'PointerPublication-Witness-APointerReplicaIsLost' @(
    'TLC must report Witness_APointerReplicaIsLost violated.') `
    $true @('Witness_APointerReplicaIsLost') @() $true
Write-Config 'PointerPublication-Witness-ARepairFillsAMissingReplica' @(
    'TLC must report Witness_ARepairFillsAMissingReplica violated.') `
    $true @('Witness_ARepairFillsAMissingReplica') @() $true

'wrote {0} configurations' -f (Get-ChildItem $spec -Filter 'PointerPublication*.cfg').Count
