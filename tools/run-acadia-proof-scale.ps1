# Copyright (c) Michael Grier.
#
# Run Acadia's proof projections at increasing scales, optionally retaining exact TLC comparisons.
# Each level fixes both path/byte size and record count; output and generated configs stay in .scratch.

[CmdletBinding()]
param(
    [ValidateSet('scale', 'tlcscale', 'tlc', 'all')]
    [string]$Mode = 'all',
    [string[]]$Levels = @('1', '2', '3'),
    [string[]]$Filter = @('*'),
    [switch]$TlcScale,
    [switch]$List,
    [switch]$FailFast,
    [int]$ApalacheTimeoutSeconds = 300,
    [int]$TlcTimeoutSeconds = 120,
    [int]$HeapGB = 4,
    [string]$Report
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$specDir = Join-Path $repo 'crates\acadia\spec'
$scratch = Join-Path $repo '.scratch\acadia-proof-scale'
$configDir = Join-Path $scratch 'configs'
$logDir = Join-Path $scratch 'logs'
New-Item -ItemType Directory -Force -Path $configDir, $logDir | Out-Null
if (-not $Report) { $Report = Join-Path $scratch 'report.json' }
if ($ApalacheTimeoutSeconds -le 0 -or $TlcTimeoutSeconds -le 0 -or $HeapGB -le 0) {
    throw 'timeouts and heap must be positive'
}
$levelValues = @($Levels -split ',' | ForEach-Object { [int]$_.Trim() })

$cases = @(
    @{ id='truncate'; spec='VfsDurabilityTruncateApalache'; exact='VfsDurabilityTruncateCheck';
       init='TruncateScaleInit'; next='TruncateScaleNext'; inv='TruncateProofInvariant'; length=1;
       topology='root'; moves='{}'; proof='VfsDurabilityTruncateProof'; control='*Control*'; comparison='ProjectionScaleAgreement' },
    @{ id='sync'; spec='VfsDurabilitySyncApalache'; exact='VfsDurabilitySyncCheck';
       init='SyncScaleInit'; next='SyncScaleNext'; inv='SyncInvariant'; length=1;
       topology='nested'; moves='{}'; proof='VfsDurabilitySyncProof'; control='*Control*'; comparison='ProjectionScaleAgreement' },
    @{ id='publication'; spec='VfsDurabilityPublicationApalache'; exact='VfsDurabilityPublicationCheck';
       init='PublicationScaleInit'; next='PublicationScaleNext'; inv='PublicationProofInvariant'; length=1;
       topology='nested'; moves='{}'; staging=$true; proof='VfsDurabilityPublicationProof'; control='*Control*'; comparison='ProjectionScaleAgreement' },
    @{ id='append'; spec='VfsDurabilityAppendApalache'; exact='VfsDurabilityAppendCheck';
       init='AppendScaleInit'; next='AppendScaleNext'; inv='AppendProofInvariant'; length=1;
       topology='nested'; moves='{}'; proof='VfsDurabilityAppendProof'; control='*Control*'; comparison='ProjectionScaleAgreement' },
    @{ id='rename'; spec='VfsDurabilityRenameApalache'; exact='VfsDurabilityRenameCheck';
       init='RenameScaleInit'; next='RenameRootNext'; inv='RenameProofInvariant'; length=1;
       topology='nested'; moves='FileMoves'; proof='VfsDurabilityRenameProof'; control='*Control*'; comparison='ProjectionScaleAgreement' },
    @{ id='rename-tree'; spec='VfsDurabilityRenameApalache'; exact='VfsDurabilityRenameCheck';
       init='RenameTreeInit'; next='RenameDescendantNext'; inv='RenameProofInvariant'; length=1;
       topology='nested'; moves='TreeMoves'; proof='VfsDurabilityRenameProof'; control='*Control*'; comparison='ProjectionTreeAgreement';
       minLevel=2; baseline=$false },
    @{ id='interaction'; spec='VfsDurabilityRenameInteractionApalache'; exact='VfsDurabilityRenameInteractionCheck';
       init='InteractionInit'; next='InteractionNext'; inv='InteractionInvariant'; length=4;
       topology='nested'; moves='InteractionMoves'; proof='VfsDurabilityRenameInteraction'; control='*Control*'; comparison='ProjectionAgreement' },
    @{ id='framing'; spec='RecordLogApalache'; exact='RecordLogApalacheCheck';
       init='Init'; next='ApalacheStep'; inv='ScaleFramingInvariant'; length=0;
       record=$true; proof='RecordLogFramingProof'; control='*Control*'; comparison='ProjectionHelpers' },
    @{ id='crash'; spec='RecordLogCrashApalache'; exact='RecordLogCrashCheck';
       init='BoundedArbitraryInit'; next='ProofSyncStep'; inv='BoundedSyncInvariant'; length=1;
       record=$true; proof='RecordLogCrashProof'; control='*Control*'; comparison='ProjectionSyncAgreement';
       exactInit='ProofArbitraryInit' }
)

function Select-Case($id) {
    foreach ($pattern in ($Filter -split ',')) {
        if ($id -like $pattern.Trim()) { return $true }
    }
    return $false
}

function Write-Result($text) { Write-Host $text }

function Get-Config($case, [int]$level, [bool]$exact) {
    $paths = switch ($level) { 1 { 3 } 2 { 5 } 3 { 8 } }
    $bytes = switch ($level) { 1 { 3 } 2 { 8 } 3 { 16 } }
    $records = $level
    $lines = @('\* Copyright (c) Michael Grier.', '\* TLC must report every invariant and property holds.', 'CONSTANTS')
    if ($case.record) {
        $lines += "    MaxRecords = $records"
        if (-not $exact) { $lines += "    MaxLen = $($records * 11)" }
        $lines += '    PathId = 1', '    Fault = "none"'
        $lines += if ($case.id -eq 'crash') { '    Payloads = {"A"}' } else { '    Payloads <- DefaultPayloads' }
        if ($exact) {
            $lines += if ($case.id -eq 'crash') { '    ValueSequences <- ProofValues' } else { '    ValueSequences <- DefaultValueSequences' }
            $lines += '    EncodedValues = {}', '    Token <- UnusedToken'
        } else {
            $lines += '    ValueSequences <- HarnessValues'
        }
    } else {
        $lines += "    Paths = {$((1..$paths) -join ', ')}"
        $lines += "    Values <- ScaleValues$bytes"
        $lines += if ($case.topology -eq 'root') { '    ParentTable <- RootParentTable' } else { '    ParentTable <- ScaleParentTable' }
        $lines += if ($case.moves -eq '{}') {
            if ($exact) { '    Moves = {}' } else { '    Moves <- NoMoves' }
        } else { "    Moves <- $($case.moves)" }
        $lines += if ($case.staging) {
            if ($level -eq 3) { '    Staging = {3, 6}' } else { '    Staging = {3}' }
        } elseif ($exact) { '    Staging = {}' } else { '    Staging <- NoStagingPaths' }
        $lines += '    NoStaleData = TRUE', '    Control = "none"'
        if (-not $exact) {
            $lines += "    MaxLen = $bytes"
            $lines += if ($case.topology -eq 'root') { '    AncestorTable <- ScaleRootAncestors' } else { '    AncestorTable <- ScaleAncestors' }
            $lines += "    Zeroes <- ScaleZeroes$bytes"
        }
    }
    $init = if ($exact -and $case.exactInit) { $case.exactInit } else { $case.init }
    $lines += "INIT $init", "NEXT $($case.next)"
    if ($exact) {
        $lines += 'INVARIANT ProjectionHelpers', "PROPERTY $($case.comparison)"
        if ($case.id -eq 'framing') {
            $lines = $lines | Where-Object { $_ -notlike 'NEXT *' -and $_ -notlike 'PROPERTY *' }
            $lines += 'NEXT ProjectionStutter'
        }
    } else {
        $lines += "INVARIANT $($case.inv)"
    }
    $lines += 'CHECK_DEADLOCK FALSE'
    $suffix = if ($exact) { 'exact' } else { 'apalache' }
    $path = Join-Path $configDir "$($case.id)-$level-$suffix.cfg"
    [System.IO.File]::WriteAllText($path, ($lines -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
    return $path
}

function Invoke-Runner($id, [string[]]$arguments, [int]$timeout) {
    $output = Join-Path $logDir "$id-$PID.out"
    $errorPath = Join-Path $logDir "$id-$PID.err"
    $start = Get-Date
    $process = Start-Process -FilePath 'pwsh' -ArgumentList (@('-NoProfile', '-File') + $arguments) `
        -WorkingDirectory $repo -NoNewWindow -PassThru -RedirectStandardOutput $output -RedirectStandardError $errorPath
    $finished = $process.WaitForExit($timeout * 1000)
    $timedOut = -not $finished
    if ($timedOut) { $process.Kill($true); $process.WaitForExit() }
    $code = if ($timedOut) { 124 } else { $process.ExitCode }
    $text = @()
    if (Test-Path $output) { $text += [System.IO.File]::ReadAllLines($output) }
    if (Test-Path $errorPath) { $text += [System.IO.File]::ReadAllLines($errorPath) }
    $tail = ($text | Select-Object -Last 3) -join ' | '
    $result = [ordered]@{ id=$id; code=$code; timedOut=$timedOut; seconds=[math]::Round(((Get-Date) - $start).TotalSeconds, 1); output=$output; tail=$tail }
    Write-Result ("{0,-38} {1,-8} {2,6}s {3}" -f $id, $(if ($code -eq 0) { 'PASS' } elseif ($timedOut) { 'TIMEOUT' } else { 'FAIL' }), $result.seconds, $tail)
    return $result
}

$selected = @($cases | Where-Object { Select-Case $_.id })
if ($selected.Count -eq 0) { throw "no scale cases match: $Filter" }
if ($List) {
    foreach ($case in $selected) {
        $minimum = if ($case.minLevel) { $case.minLevel } else { 1 }
        Write-Result ("{0}: {1} / {2} (levels {3}..3)" -f $case.id, $case.spec, $case.exact, $minimum)
    }
    exit 0
}

$results = @()
$stop = $false
foreach ($case in $selected) {
    $blocked = $false
    if ($Mode -ne 'tlc') {
        foreach ($level in $levelValues) {
            if ($level -notin 1..3) { throw "invalid scale level: $level" }
            if ($case.minLevel -and $level -lt $case.minLevel) { continue }
            if ($blocked) {
                $results += [ordered]@{ id="$($case.id)-$level"; code=0; skipped=$true; seconds=0; tail='higher level skipped after a timeout' }
                Write-Result ("{0,-38} SKIP     higher level skipped after a timeout" -f "$($case.id)-$level")
                continue
            }
            if ($Mode -ne 'tlcscale') {
                $cfg = Get-Config $case $level $false
                $args = @((Join-Path $repo 'tools\run-apalache.ps1'), '-Spec', (Join-Path $specDir "$($case.spec).tla"),
                    '-Command', 'check', '-Config', $cfg, '-Init', $case.init, '-Next', $case.next, '-Invariant', $case.inv,
                    '-Length', $case.length, '-HeapGB', $HeapGB)
                $results += Invoke-Runner "$($case.id)-$level-apalache" $args $ApalacheTimeoutSeconds
                if ($FailFast -and $results[-1].code -ne 0) { $stop = $true; break }
                if ($results[-1].timedOut) { $blocked = $true }
            }
            if ($TlcScale -or $Mode -eq 'tlcscale') {
                $exact = Get-Config $case $level $true
                $args = @((Join-Path $repo 'tools\run-tlc.ps1'), '-Spec', (Join-Path $specDir "$($case.exact).tla"), '-Config', $exact)
                $results += Invoke-Runner "$($case.id)-$level-tlc" $args $TlcTimeoutSeconds
                if ($FailFast -and $results[-1].code -ne 0) { $stop = $true; break }
                if ($results[-1].timedOut) { $blocked = $true }
            }
        }
        if ($stop) { break }
    }
    if (($Mode -eq 'tlc' -or $Mode -eq 'all') -and $case.baseline -ne $false) {
        $args = @((Join-Path $repo 'tools\run-tlc-all.ps1'), '-Spec', (Join-Path $specDir "$($case.proof).tla"),
            '-Filter', $case.control, '-FailFast')
        $results += Invoke-Runner "$($case.id)-control" $args $TlcTimeoutSeconds
        if ($FailFast -and $results[-1].code -ne 0) { break }
        $args = @((Join-Path $repo 'tools\run-tlc-all.ps1'), '-Spec', (Join-Path $specDir "$($case.exact).tla"), '-FailFast')
        $results += Invoke-Runner "$($case.id)-comparison" $args $TlcTimeoutSeconds
        if ($FailFast -and $results[-1].code -ne 0) { break }
    }
}

$parent = Split-Path -Parent $Report
New-Item -ItemType Directory -Force -Path $parent | Out-Null
[System.IO.File]::WriteAllText($Report, ($results | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))
if (@($results | Where-Object { $_.code -ne 0 }).Count -gt 0) { exit 1 }
