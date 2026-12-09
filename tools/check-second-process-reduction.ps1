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

function Write-ReducedConfig([string]$source, [string]$destination) {
    $text = [IO.File]::ReadAllText($source)
    $text = [regex]::Replace($text, '(?m)^SPECIFICATION\s+QuotientSpec\s*$',
        'SPECIFICATION SpReducedQuotientSpec')
    $text = [regex]::Replace($text, '(?m)^SPECIFICATION\s+SpSpec\s*$',
        'SPECIFICATION SpReducedSpec')
    if ($text -notmatch '(?m)^SPECIFICATION (SpReducedQuotientSpec|SpReducedSpec)$') {
        throw "Unsupported specification in $source"
    }
    [IO.File]::WriteAllText($destination, $text, $utf8)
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

if (-not $MeasurementOnly) {
    $failures = 0
    foreach ($config in $configs) {
        $expected = Get-Expectation $config.FullName
        if (-not $expected) { continue }
        $reduced = Join-Path $outDir ("Reduced-" + $config.Name)
        Write-ReducedConfig $config.FullName $reduced
        & pwsh -NoProfile -File $runTlc -Spec $spec -Config $reduced -Workers $Workers *> $null
        $output = Join-Path $repoRoot ".scratch\tlc\$([IO.Path]::GetFileNameWithoutExtension($reduced)).out"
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

if ($MeasurementDepth -lt 0) { throw "-MeasurementDepth must be non-negative: $MeasurementDepth" }
# The reduction applies only once no termination, crash or damage budget remains
# (ObservableExternalWorkRemains), so it is measured on two writers with none. A reordering moves
# states deeper as well as removing them, so a shallow bound overstates it; -MeasurementDepth 0
# compares the closures, which is the reduction's real size.
$measurement = Join-Path $specDir 'SharedPublicationCheck-HealthyPublication.cfg'
$reduced = Join-Path $outDir 'Reduced-SharedPublicationCheck-HealthyPublication.cfg'
Write-ReducedConfig $measurement $reduced
$baseName = [IO.Path]::GetFileNameWithoutExtension($measurement)
$reducedName = [IO.Path]::GetFileNameWithoutExtension($reduced)

& pwsh -NoProfile -File $runTlc -Spec $spec -Config $measurement `
    -Workers $Workers -Depth $MeasurementDepth *> $null
& pwsh -NoProfile -File $runTlc -Spec $spec -Config $reduced `
    -Workers $Workers -Depth $MeasurementDepth *> $null
$originalOutput = Join-Path $repoRoot ".scratch\tlc\$baseName.out"
$reducedOutput = Join-Path $repoRoot ".scratch\tlc\$reducedName.out"
$scope = if ($MeasurementDepth -gt 0) { "depth $MeasurementDepth" } else { 'closure' }
$originalOutcome = Get-Outcome $originalOutput
$reducedOutcome = Get-Outcome $reducedOutput
if ($originalOutcome -ne $reducedOutcome) {
    throw "The measurement's outcomes differ ($scope): original $originalOutcome, reduced $reducedOutcome"
}
$originalStates = Get-DistinctStates $originalOutput
$reducedStates = Get-DistinctStates $reducedOutput
if (-not $originalStates -or -not $reducedStates) {
    throw 'The measurement did not report distinct-state counts'
}
if ($reducedStates -ge $originalStates) {
    throw "The reduction did not lower the states ($scope): original $originalStates, reduced $reducedStates"
}
"measurement: $scope, $originalOutcome, original $originalStates, reduced $reducedStates, reduction $([math]::Round(($originalStates - $reducedStates) * 100.0 / $originalStates, 1)) percent"
