# Copyright (c) Michael Grier.
#
# Check the reduced waiting-process relation beside the original SharedPublicationCheck relation.

[CmdletBinding()]
param(
    [string[]]$Filter = '*',
    [ValidateSet('all', 'item', 'milestone', 'evidence')]
    [string]$Tier = 'item',
    [string]$Workers = 'auto',
    [int]$MeasurementDepth = 20,
    [switch]$MeasurementOnly,
    [switch]$SelfTest,
    [switch]$List
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
. (Join-Path $PSScriptRoot 'lib/Impact.ps1')

$repoRoot = Split-Path -Parent $PSScriptRoot
$spec = Join-Path $repoRoot 'crates\canopy\spec\SharedPublicationCheck.tla'
$specDir = Split-Path -Parent $spec
$outDir = Join-Path $repoRoot '.scratch\tlc\second-process-reduction'
$runTlc = Join-Path $PSScriptRoot 'run-tlc.ps1'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$patterns = @($Filter | ForEach-Object { $_ -split ',' } | Where-Object { $_ })

function Get-Header([string]$path) {
    return (Get-Content -LiteralPath $path |
        Where-Object { $_.StartsWith('\*') } |
        ForEach-Object { $_.Substring(2).Trim() }) -join ' '
}

function Get-Tier([string]$path) {
    $header = Get-Header $path
    if ($header -match '\bTier: milestone\b') { return 'milestone' }
    if ($header -match '\bTier: evidence\b') { return 'evidence' }
    return 'item'
}

function Get-Expectation([string]$path) {
    $header = Get-Header $path
    if ($header -match 'must report a deadlock') { return 'DEADLOCK' }
    if ($header -match 'must report (\S+) violated') { return $Matches[1] }
    if ($header -match 'every invariant and property holds') { return 'PASS' }
    return $null
}

function Assert-MeasurementPassed([string]$originalOutcome, [string]$reducedOutcome, [int]$originalExit, [int]$reducedExit, [string]$scope) {
    if ($originalExit -ne 0 -or $reducedExit -ne 0 -or $originalOutcome -ne 'PASS' -or $reducedOutcome -ne 'PASS') {
        throw "The measurement must pass ($scope): original $originalOutcome (exit $originalExit), reduced $reducedOutcome (exit $reducedExit)"
    }
}

function Write-RelationConfig([string]$source, [string]$destination, [bool]$reduced) {
    $text = [IO.File]::ReadAllText($source)
    $specification = [regex]::Matches($text, '(?m)^SPECIFICATION\s+(\w+)\s*$')
    if ($specification.Count -ne 1) { throw "Expected one specification in $source" }
    $relation = switch ($specification[0].Groups[1].Value) {
        { $_ -in @('QuotientSpec', 'SpReducedQuotientSpec') } {
            if ($reduced) { 'SpReducedQuotientSpec' } else { 'QuotientSpec' }
        }
        { $_ -in @('SpSpec', 'SpReducedSpec') } {
            if ($reduced) { 'SpReducedSpec' } else { 'SpSpec' }
        }
        default { throw "Unsupported specification in $source" }
    }
    $text = $text.Substring(0, $specification[0].Index) + "SPECIFICATION $relation" +
        $text.Substring($specification[0].Index + $specification[0].Length)
    [IO.File]::WriteAllText($destination, $text, $utf8)
}

function Write-ReducedConfig([string]$source, [string]$destination) {
    Write-RelationConfig $source $destination $true
}

function Assert-MeasurementScenario([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing reduction measurement scenario: $path" }
    $text = [IO.File]::ReadAllText($path)
    if ($text -notmatch '(?m)^\s*Procs\s*=\s*\{\s*1\s*,\s*2\s*\}') {
        throw "The reduction measurement must use two writers: $path"
    }
    foreach ($budget in @('MaxTerminations', 'MaxCrashes', 'MaxDamages', 'MaxStorageFaults')) {
        if ($text -notmatch "(?m)^\s*$budget\s*=\s*0\s*$") {
            throw "The reduction measurement must spend no $budget budget: $path"
        }
    }
    foreach ($setting in @('StorageFaultsBudgeted')) {
        if ($text -notmatch "(?m)^\s*$setting\s*=\s*TRUE\s*$") {
            throw "The reduction measurement must enable ${setting}: $path"
        }
    }
    if ($text -notmatch '(?m)^\s*PublicationsFail\s*=\s*FALSE\s*$' -or
        $text -notmatch '(?m)^\s*Control\s*=\s*"none"\s*$') {
        throw "The reduction measurement must disable publication failures and double-fault controls: $path"
    }
}

if ($SelfTest) {
    Assert-MeasurementPassed 'PASS' 'PASS' 0 0 'self-test'
    foreach ($case in @(@('Broken', 'Broken', 12, 12), @('PASS', 'PASS', 1, 0), @('PASS', 'PASS', 0, 1))) {
        $refused = $false
        try { Assert-MeasurementPassed $case[0] $case[1] $case[2] $case[3] 'self-test' } catch { $refused = $true }
        if (-not $refused) { throw "Measurement incorrectly accepted $($case -join ',')" }
    }
    $faultFree = Join-Path $specDir 'SharedPublicationCheck-FaultFree-TwoWriters-Transactions.cfg'
    Assert-MeasurementScenario $faultFree
    $unbudgeted = Join-Path $specDir 'SharedPublicationCheck-HealthyTransactions.cfg'
    $refused = $false
    try { Assert-MeasurementScenario $unbudgeted } catch { $refused = $true }
    if (-not $refused) { throw 'Measurement incorrectly accepted the unbudgeted HealthyTransactions scenario' }
    Write-Output 'measurement gate rejects equal violations, unsuccessful exits and unbudgeted scenarios'
    exit 0
}

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$configs = @(Get-ChildItem -LiteralPath $specDir -File |
    Where-Object { $_.Name -like 'SharedPublicationCheck.cfg' -or
                   $_.Name -like 'SharedPublicationCheck-*.cfg' } |
    Where-Object {
        $name = $_.BaseName
        @($patterns | Where-Object { $name -like $_ }).Count -gt 0
    } |
    Where-Object { $Tier -eq 'all' -or (Get-Tier $_.FullName) -eq $Tier } |
    Sort-Object Name)
if ($configs.Count -eq 0) { throw "No SharedPublicationCheck configuration matched" }

if ($List) {
    foreach ($config in $configs) {
        '{0,-9} {1}' -f (Get-Tier $config.FullName), $config.Name
    }
    "listed: $($configs.Count)"
    exit 0
}

if ($MeasurementDepth -lt 0) { throw "-MeasurementDepth must be non-negative: $MeasurementDepth" }
# Validate and generate both measurement inputs before starting the sweep. The current two-writer
# scenario may itself name either relation; the generated files explicitly name each side.
$measurementSource = Join-Path $specDir 'SharedPublicationCheck-FaultFree-TwoWriters-Transactions.cfg'
Assert-MeasurementScenario $measurementSource
$measurement = Join-Path $outDir 'Original-SharedPublicationCheck-FaultFree-TwoWriters-Transactions.cfg'
$reduced = Join-Path $outDir 'Reduced-SharedPublicationCheck-FaultFree-TwoWriters-Transactions.cfg'
Write-RelationConfig $measurementSource $measurement $false
Write-ReducedConfig $measurementSource $reduced
Assert-MeasurementScenario $measurement
Assert-MeasurementScenario $reduced
if (([IO.File]::ReadAllText($measurement)) -notmatch '(?m)^SPECIFICATION (QuotientSpec|SpSpec)$' -or
    ([IO.File]::ReadAllText($reduced)) -notmatch '(?m)^SPECIFICATION (SpReducedQuotientSpec|SpReducedSpec)$') {
    throw 'The generated measurement inputs do not name the original and reduced relations'
}

if (-not $MeasurementOnly) {
    $failures = 0
    foreach ($config in $configs) {
        $expected = Get-Expectation $config.FullName
        if (-not $expected) { continue }
        $sweepReduced = Join-Path $outDir ("Reduced-" + $config.Name)
        Write-ReducedConfig $config.FullName $sweepReduced
        & pwsh -NoProfile -File $runTlc -Spec $spec -Config $sweepReduced -Workers $Workers *> $null
        $output = Join-Path $repoRoot ".scratch\tlc\$([IO.Path]::GetFileNameWithoutExtension($sweepReduced)).out"
        $actual = Get-Outcome $output
        if ($actual -eq $expected) {
            Write-Output "ok       $($config.Name) expected $expected, got $actual"
        } else {
            Write-Output "MISMATCH $($config.Name) expected $expected, got $actual"
            $failures++
        }
    }
    if ($failures -ne 0) { exit 1 }
}

# The reduction applies only once no termination, crash or damage budget remains
# (ObservableExternalWorkRemains), so it is measured on two writers with none. A reordering moves
# states deeper as well as removing them, so a shallow bound overstates it; -MeasurementDepth 0
# compares the closures, which is the reduction's real size.
$baseName = [IO.Path]::GetFileNameWithoutExtension($measurement)
$reducedName = [IO.Path]::GetFileNameWithoutExtension($reduced)

& pwsh -NoProfile -File $runTlc -Spec $spec -Config $measurement `
    -Workers $Workers -Depth $MeasurementDepth *> $null
$originalExit = $LASTEXITCODE
& pwsh -NoProfile -File $runTlc -Spec $spec -Config $reduced `
    -Workers $Workers -Depth $MeasurementDepth *> $null
$reducedExit = $LASTEXITCODE
$originalOutput = Join-Path $repoRoot ".scratch\tlc\$baseName.out"
$reducedOutput = Join-Path $repoRoot ".scratch\tlc\$reducedName.out"
$scope = if ($MeasurementDepth -gt 0) { "depth $MeasurementDepth" } else { 'closure' }
$originalOutcome = Get-Outcome $originalOutput
$reducedOutcome = Get-Outcome $reducedOutput
Assert-MeasurementPassed $originalOutcome $reducedOutcome $originalExit $reducedExit $scope
$originalStates = Get-DistinctStates $originalOutput
$reducedStates = Get-DistinctStates $reducedOutput
if (-not $originalStates -or -not $reducedStates) {
    throw 'The measurement did not report distinct-state counts'
}
if ($reducedStates -ge $originalStates) {
    throw "The reduction did not lower the states ($scope): original $originalStates, reduced $reducedStates"
}
"measurement: $scope, $originalOutcome, original $originalStates, reduced $reducedStates, reduction $([math]::Round(($originalStates - $reducedStates) * 100.0 / $originalStates, 1)) percent"
