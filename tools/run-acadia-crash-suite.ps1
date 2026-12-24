# Copyright (c) Michael Grier.
# Run OsFs crash points in WSL as root, then replay their traces with Windows TLC.
# Usage: pwsh tools/run-acadia-crash-suite.ps1 [-Prefixes] [-Filesystem both|ext4|xfs] [-Scenario name] [-Seed 1] [-Sample 0] [-Keep]

[CmdletBinding()]
param(
    [string]$Distribution = 'Ubuntu',
    [ValidateSet('both', 'ext4', 'xfs')][string]$Filesystem = 'both',
    [string]$Scenario,
    [string]$Seed = '1',
    [ValidateRange(0, 2147483647)][int]$Sample = 0,
    [ValidateRange(1, 32)][int]$Parallel = 4,
    [switch]$Prefixes,
    [switch]$Keep
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
if (-not $IsWindows) { throw 'the crash handoff and TLC replay run from Windows' }
if (-not (Get-Command wsl -ErrorAction SilentlyContinue)) { throw 'WSL is required for the crash suite' }
if ($Prefixes -and $Sample -ne 0) { throw 'the prefix suite replays every prefix; omit -Sample or select -Scenario' }

function Get-WslPath([string]$path) {
    $forward = $path.Replace('\', '/')
    $translated = @(& wsl -d $Distribution -- wslpath -a $forward 2>$null)
    if ($LASTEXITCODE -ne 0 -or $translated.Count -eq 0 -or -not $translated[-1].StartsWith('/')) {
        throw "distribution $Distribution did not translate $path"
    }
    return $translated[-1]
}

$repoWsl = Get-WslPath $repo
$cargoHome = Join-Path $env:USERPROFILE '.cargo'
if (-not (Test-Path -LiteralPath $cargoHome)) { throw "cargo home is missing: $cargoHome" }
$null = Get-WslPath $cargoHome
$root = Join-Path $repo $(if ($Prefixes) { '.scratch/acadia-prefix' } else { '.scratch/acadia-crash' })
New-Item -ItemType Directory -Force -Path $root | Out-Null
$record = Join-Path $root ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $record | Out-Null
$recordWsl = Get-WslPath $record

$build = 'set -e; export CARGO_HOME="$ACADIA_CRASH_CARGO_HOME"; export CARGO_TARGET_DIR=/tmp/canopy-linux; cargo test -p acadia --features model-trace --test crash_suite --no-run --locked --offline --message-format=json'
$oldWslEnv = $env:WSLENV
$oldCargo = $env:ACADIA_CRASH_CARGO_HOME
$oldRecord = $env:ACADIA_CRASH_DIR
$oldReplay = $env:ACADIA_CRASH_REPLAY_DIR
$oldRequired = $env:ACADIA_REQUIRE_TLC
$oldParallel = $env:ACADIA_CRASH_PARALLEL
$oldPrefix = $env:ACADIA_PREFIX_DIR
$oldPrefixReplay = $env:ACADIA_PREFIX_REPLAY_DIR
try {
    $entries = @($env:WSLENV -split ':' | Where-Object { $_ -and $_ -notmatch '^ACADIA_CRASH_CARGO_HOME(/.*)?$' })
    $env:WSLENV = (($entries + @('ACADIA_CRASH_CARGO_HOME/p')) -join ':')
    $env:ACADIA_CRASH_CARGO_HOME = $cargoHome
    Write-Host "Building the WSL crash producer; evidence: $record"
    $output = @(& wsl -d $Distribution --cd $repoWsl -- bash -lc $build 2>&1)
    if ($LASTEXITCODE -ne 0) {
        foreach ($line in $output) {
            $value = [string]$line
            if ($value -match '^\s*\{') {
                $event = $value | ConvertFrom-Json
                if ($event.reason -eq 'compiler-message' -and $event.message.level -eq 'error') { Write-Host $event.message.rendered }
            } else { Write-Host $value }
        }
        throw "WSL crash producer build failed; evidence remains at $record"
    }
    $executable = $null
    foreach ($line in $output) {
        $value = [string]$line
        if ($value -match '^\s*\{') {
            $event = $value | ConvertFrom-Json
            if ($event.reason -eq 'compiler-artifact' -and $event.target.name -eq 'crash_suite' -and $event.executable) {
                $executable = $event.executable
            }
        } else { Write-Host $value }
    }
    if (-not $executable) { throw "cargo did not report the WSL crash-suite executable; evidence remains at $record" }

    if ($Prefixes) {
        $targets = @(& wsl -d $Distribution -u root -- dmsetup targets 2>$null)
        if ($LASTEXITCODE -ne 0 -or -not ($targets -match '^log-writes\s')) {
            $builder = Get-WslPath (Join-Path $repo 'tools/build-dm-log-writes.sh')
            & wsl -d $Distribution -u root -- bash $builder --load
            if ($LASTEXITCODE -ne 0) { throw "could not build dm-log-writes; evidence remains at $record" }
        }
        $producerParallel = [Math]::Min($Parallel, 4)
        $producerArgs = @('env', "ACADIA_PREFIX_DIR=$recordWsl", "ACADIA_PREFIX_FS=$Filesystem", "ACADIA_PREFIX_PARALLEL=$producerParallel")
        if ($Scenario) { $producerArgs += "ACADIA_PREFIX_SCENARIO=$Scenario" }
        $producerArgs += @($executable, '--exact', 'prefix_suite', '--nocapture')
    } else {
        $producerArgs = @('env', "ACADIA_CRASH_DIR=$recordWsl", "ACADIA_CRASH_FS=$Filesystem", "ACADIA_CRASH_SEED=$Seed", "ACADIA_CRASH_SAMPLE=$Sample")
        if ($Scenario) { $producerArgs += "ACADIA_CRASH_SCENARIO=$Scenario" }
        $producerArgs += @($executable, '--exact', 'crash_suite', '--nocapture')
    }
    Write-Host "Running WSL crash boundaries as root ($Distribution): $Filesystem"
    & wsl -d $Distribution -u root -- @producerArgs
    if ($LASTEXITCODE -ne 0) { throw "WSL crash producer failed; evidence remains at $record" }
    $manifest = Get-Content -LiteralPath (Join-Path $record 'manifest.json') -Raw | ConvertFrom-Json
    if ($manifest.traces.Count -eq 0) { throw "WSL recorded no crash traces; evidence remains at $record" }
    if ($Prefixes) { Write-Host "WSL write prefixes: $($manifest.traces.Count) traces; $($manifest.elapsed_ms) ms" }
    else { Write-Host "WSL crash recording: $($manifest.traces.Count) / $($manifest.total) boundaries; seed $($manifest.seed); $($manifest.elapsed_ms) ms" }

    if ($Prefixes) { $env:ACADIA_PREFIX_REPLAY_DIR = $record } else { $env:ACADIA_CRASH_REPLAY_DIR = $record }
    $env:ACADIA_REQUIRE_TLC = '1'
    $env:ACADIA_CRASH_PARALLEL = [string]$Parallel
    Push-Location $repo
    try {
        $replay = if ($Prefixes) { 'replay_prefix_suite' } else { 'replay_crash_suite' }
        & cargo test -p acadia --features model-trace --test crash_suite --locked -- $replay --exact --nocapture
        if ($LASTEXITCODE -ne 0) { throw "Windows TLC crash replay failed; evidence remains at $record" }
    } finally { Pop-Location }
} finally {
    $env:WSLENV = $oldWslEnv
    $env:ACADIA_CRASH_CARGO_HOME = $oldCargo
    $env:ACADIA_CRASH_DIR = $oldRecord
    $env:ACADIA_CRASH_REPLAY_DIR = $oldReplay
    $env:ACADIA_REQUIRE_TLC = $oldRequired
    $env:ACADIA_CRASH_PARALLEL = $oldParallel
    $env:ACADIA_PREFIX_DIR = $oldPrefix
    $env:ACADIA_PREFIX_REPLAY_DIR = $oldPrefixReplay
}

if ($Keep) { Write-Host "Kept crash recordings: $record" }
else { Remove-Item -LiteralPath $record -Recurse -Force }
