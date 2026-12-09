# Copyright (c) Michael Grier
#
# tools/run-tlc.ps1 -- model-check one TLA+ spec with TLC and fail on any violation.
#
# Usage:
#   pwsh tools/run-tlc.ps1 -Spec crates/canopy/spec/PointerPublication.tla
#   pwsh tools/run-tlc.ps1 -Spec <spec.tla> -Config <other.cfg> -Workers 4 -HeapGB 8
#   pwsh tools/run-tlc.ps1 -Spec <spec.tla> -Config <other.cfg> -Depth 20
#   pwsh tools/run-tlc.ps1 -Spec <SharedPublicationCheck.tla> -Profile -ProfileEvery 10000
#
# The config defaults to the spec's sibling `.cfg`. TLC's full output goes to
# .scratch/tlc/<config-name>.out and its state files under .scratch/tlc/states/<config-name>,
# so nothing is written beside the spec. Each configuration has its own state root because
# TLC's -cleanup deletes the whole root when a run starts: a shared root would delete the files
# of any other run still going, a multi-day closure's disk queue among them.
# -HeapGB caps the JVM's heap; without it Java takes its
# default, a quarter of physical memory. -Depth N stops the breadth-first search at TLC's depth N --
# behaviours of at most N states, the initial state counting as depth 1 -- so the distinct count is
# that of every state within N, for fixed-depth comparisons. TLC checks invariants and action
# properties on every successor it generates, as it does past any constraint, so a violation one
# step past N is reported too. It is a bounded run, not a closure, and a configuration that checks
# a liveness property is refused, since a truncated graph decides nothing about one.
# -Profile writes a stamp (model fingerprint, TLC, JDK, settings) under
# .scratch/tlc/profile/<config-name>/ when the run starts, and summarizes the log when TLC exits;
# for a run stopped before that, run tools/tlc-profile-summary.ps1 on the log.
#
# Exit code is TLC's own: 0 when every invariant and property holds, non-zero
# for a violation, a deadlock, or a parse or semantic error -- so a spec check
# can gate a milestone the way `cargo test` does.
#
# Requires a JDK (11+) on PATH and tla2tools.jar; see the "TLA+ / TLC" section
# of .github/instructions/tla.instructions.md for the pinned versions.

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Spec,
    [string]$Config,
    [string]$Workers = 'auto',
    [int]$HeapGB = 0,
    [int]$Depth = 0,
    [switch]$Profile,
    [ValidateSet('all', 'coverage', 'sampling')]
    [string]$ProfileInstruments = 'all',
    [int]$ProfileEvery = 10000,
    [int]$CoverageMinutes = 1,
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar')
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Spec)) {
    Write-Error "spec not found: $Spec"
    exit 2
}
if (-not $Config) {
    $Config = [System.IO.Path]::ChangeExtension($Spec, '.cfg')
}
if (-not (Test-Path -LiteralPath $Config)) {
    Write-Error "config not found: $Config"
    exit 2
}
if (-not (Test-Path -LiteralPath $Jar)) {
    Write-Error "tla2tools.jar not found at $Jar; see .github/instructions/tla.instructions.md"
    exit 2
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    Write-Error 'java not found on PATH; see .github/instructions/tla.instructions.md'
    exit 2
}
if ($Depth -lt 0) {
    Write-Error "-Depth must be non-negative: $Depth" -ErrorAction Continue
    exit 2
}
if ($ProfileEvery -lt 1) {
    Write-Error "-ProfileEvery must be positive: $ProfileEvery" -ErrorAction Continue
    exit 2
}
if ($CoverageMinutes -lt 1) {
    Write-Error "-CoverageMinutes must be positive: $CoverageMinutes" -ErrorAction Continue
    exit 2
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $repoRoot '.scratch\tlc'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$name = [System.IO.Path]::GetFileNameWithoutExtension($Config)
$outFile = Join-Path $outDir "$name.out"

$specPath = (Resolve-Path -LiteralPath $Spec).Path
$configPath = (Resolve-Path -LiteralPath $Config).Path
if ($Profile) {
    $profileRoot = Join-Path $outDir "profile\$name"
    New-Item -ItemType Directory -Force -Path $profileRoot | Out-Null
    $generator = @(
        '-Config', $configPath,
        '-OutputDirectory', $profileRoot
    )
    if ($ProfileInstruments -in @('all', 'sampling')) {
        $generator += @('-Profile', '-ProfileEvery', $ProfileEvery)
    }
    & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'gen-split-next.ps1') @generator
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $specPath = if ($ProfileInstruments -in @('all', 'sampling')) {
        Join-Path $profileRoot 'SharedPublicationProfile.tla'
    } else {
        Join-Path $profileRoot 'SharedPublicationCheckSplit.tla'
    }
    $configPath = Join-Path $profileRoot ([IO.Path]::GetFileName($configPath))

    # The stamp tlc-profile-summary.ps1 copies into the summary: what model and toolchain the run
    # checked, taken when it starts, so an edit made while a multi-day run is going cannot change it.
    . (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
    $originalSpec = (Resolve-Path -LiteralPath $Spec).Path
    $javaVersion = (& java -version 2>&1 | Select-Object -First 1).ToString()
    $stamp = [ordered]@{
        config = [IO.Path]::GetRelativePath($repoRoot, (Resolve-Path -LiteralPath $Config).Path).Replace('\', '/')
        spec = [IO.Path]::GetRelativePath($repoRoot, $originalSpec).Replace('\', '/')
        modelFingerprint = Get-ModelFingerprint $repoRoot (Split-Path -Parent $originalSpec) @(
            $PSCommandPath
            (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
            (Join-Path $PSScriptRoot 'gen-split-next.ps1')
            (Join-Path $PSScriptRoot 'tlc-profile-summary.ps1')
        )
        tlcSha256 = (Get-FileHash -LiteralPath $Jar -Algorithm SHA256).Hash
        jdkMajor = if ($javaVersion -match 'version\s+"(?<major>\d+)') { [int]$Matches.major } else { $null }
        jdkVersion = $javaVersion
        workers = $Workers
        heapGB = $HeapGB
        depth = $Depth
        instruments = $ProfileInstruments
        profileEvery = $ProfileEvery
        coverageMinutes = $CoverageMinutes
        startedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
    }
    $stampJson = ($stamp | ConvertTo-Json) -replace "`r`n", "`n"
    [IO.File]::WriteAllText((Join-Path $profileRoot 'stamp.json'), "$stampJson`n", (New-Object Text.UTF8Encoding($false)))
}

# TLC's own -depth bounds only simulation; a breadth-first run ignores it. The bound is therefore a
# state constraint on TLC's level, conjoined with the configuration's own, in a generated module
# that extends the specification. A constraint keeps TLC from exploring a state past the bound
# without making the states at the bound deadlocks.
$tlcLibrary = $null
if ($Depth -gt 0) {
    $boundModule = 'TlcDepthBound'
    $specModule = [IO.Path]::GetFileNameWithoutExtension($specPath)
    $specDir = Split-Path -Parent $specPath
    if ($specModule -eq $boundModule -or (Test-Path -LiteralPath (Join-Path $specDir "$boundModule.tla"))) {
        Write-Error "a module named $boundModule beside the spec would replace the depth bound: $specPath" -ErrorAction Continue
        exit 2
    }
    $depthRoot = Join-Path $outDir "depth\$name"
    New-Item -ItemType Directory -Force -Path $depthRoot | Out-Null
    $utf8 = New-Object Text.UTF8Encoding($false)
    $boundLines = @(
        '\* Copyright (c) Michael Grier.',
        "---- MODULE $boundModule ----",
        '\* Generated by tools/run-tlc.ps1 -Depth.',
        "EXTENDS $specModule, TLC",
        "WithinDepthBound == TLCGet(`"level`") <= $Depth",
        '===='
    )
    [IO.File]::WriteAllText((Join-Path $depthRoot "$boundModule.tla"), (($boundLines -join "`n") + "`n"), $utf8)
    $boundConfig = Join-Path $depthRoot ([IO.Path]::GetFileName($configPath))
    $configText = [IO.File]::ReadAllText($configPath).TrimEnd() + "`nCONSTRAINT WithinDepthBound`n"
    [IO.File]::WriteAllText($boundConfig, $configText, $utf8)
    $tlcLibrary = $specDir
    $specPath = Join-Path $depthRoot "$boundModule.tla"
    $configPath = $boundConfig
}

# TLC resolves EXTENDS against the spec's directory, so run from there; a depth-bounded run's
# generated module finds the specification through TLA-Library.
Push-Location (Split-Path -Parent $specPath)
try {
    $jvm = @('-XX:+UseParallelGC')
    if ($HeapGB -gt 0) { $jvm += "-Xmx$($HeapGB)g" }
    if ($tlcLibrary) { $jvm += "-DTLA-Library=$tlcLibrary" }
    $tlc = @()
    if ($Profile -and $ProfileInstruments -in @('all', 'coverage')) {
        $tlc += @('-coverage', $CoverageMinutes)
    }
    & java @jvm -cp $Jar tlc2.TLC @tlc `
        -config $configPath `
        -workers $Workers `
        -metadir (Join-Path $outDir "states\$name") `
        -cleanup `
        -noGenerateSpecTE `
        $specPath 2>&1 | Tee-Object -FilePath $outFile
    $code = $LASTEXITCODE
}
finally {
    Pop-Location
}

if ($Depth -gt 0 -and (Select-String -LiteralPath $outFile -Pattern '^Implied-temporal checking' -Quiet)) {
    Write-Error "-Depth cannot check a liveness property: the states at the bound have no successors, so the verdict on $Config means nothing. Use a configuration without one." -ErrorAction Continue
    $code = 2
}

if ($Profile) {
    & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'tlc-profile-summary.ps1') `
        -InputPath $outFile -ProfileEvery $ProfileEvery
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if ($code -eq 0 -and $Depth -gt 0) {
    Write-Host "TLC: no violations within depth $Depth, a bounded run and not a closure ($Config). Output: $outFile"
} elseif ($code -eq 0) {
    Write-Host "TLC: no violations ($Config). Output: $outFile"
} else {
    Write-Host "TLC: exit code $code ($Config). Output: $outFile"
}
exit $code
