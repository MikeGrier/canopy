# Copyright (c) Michael Grier.
#
# Record BoundedLock and OsFs durability witnesses under WSL, then replay with Rust on Windows.
# Usage: pwsh tools/check-acadia-model-traces-wsl.ps1 [-Distribution Ubuntu] [-Keep]

[CmdletBinding()]
param(
    [string]$Distribution = 'Ubuntu',
    [switch]$Keep
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

function Skip-Wsl([string]$reason) {
    if ($env:ACADIA_REQUIRE_WSL -eq '1') {
        Write-Error "WSL trace handoff required: $reason" -ErrorAction Continue
        exit 2
    }
    Write-Host "SKIPPED: WSL trace handoff unavailable: $reason"
    exit 0
}

if (-not $IsWindows) { Skip-Wsl 'the replay host must be Windows' }
if (-not (Get-Command wsl -ErrorAction SilentlyContinue)) { Skip-Wsl 'wsl is not installed' }

function Get-WslPath([string]$path, [switch]$Optional) {
    $forward = $path.Replace('\', '/')
    $translated = @(& wsl -d $Distribution -- wslpath -a $forward 2>$null)
    if ($LASTEXITCODE -ne 0 -or $translated.Count -eq 0 -or -not $translated[-1].StartsWith('/')) {
        if ($Optional) { return $null }
        Skip-Wsl "distribution $Distribution did not translate $path"
    }
    return $translated[-1]
}

$repoWsl = Get-WslPath $repo
$cargoHome = Join-Path $env:USERPROFILE '.cargo'
$cargoWsl = if (Test-Path -LiteralPath $cargoHome) { Get-WslPath $cargoHome -Optional } else { $null }
$cargoWsl = if ($cargoWsl) { $cargoWsl } else { 'none' }
$offline = if ($cargoWsl -ne 'none') { 'offline' } else { 'online' }
$root = Join-Path $repo '.scratch/acadia-model-traces/wsl'
New-Item -ItemType Directory -Force -Path $root | Out-Null
$record = Join-Path $root ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $record | Out-Null

Write-Host "Recording under WSL ($Distribution): $record"
$offlineArg = if ($offline -eq 'offline') { ' --offline' } else { '' }
$producer = 'set -e; if [ -n "$ACADIA_TLC_CARGO_HOME" ]; then export CARGO_HOME="$ACADIA_TLC_CARGO_HOME"; fi; export CARGO_TARGET_DIR=/tmp/canopy-linux; export ACADIA_REQUIRE_TLC=0; cargo test -p acadia --features model-trace --test model_trace --locked' + $offlineArg + ' -- wsl_trace_handoff linux_os_lock_trace linux_waiter_queue_trace vfs_durability::osfs_wsl_handoff; cargo test -p acadia --features model-trace --lib --locked' + $offlineArg + ' -- tests::locks::two_guards_in_one_process_are_two_holders --exact'
$oldWslEnv = $env:WSLENV
$oldRecord = $env:ACADIA_TLC_RECORD_DIR
$oldCargo = $env:ACADIA_TLC_CARGO_HOME
try {
    $entries = @($env:WSLENV -split ':' | Where-Object { $_ -and $_ -notmatch '^ACADIA_TLC_(RECORD_DIR|CARGO_HOME)(/.*)?$' })
    $env:WSLENV = (($entries + @('ACADIA_TLC_RECORD_DIR/p', 'ACADIA_TLC_CARGO_HOME/p')) -join ':')
    $env:ACADIA_TLC_RECORD_DIR = $record
    $env:ACADIA_TLC_CARGO_HOME = if ($cargoWsl -eq 'none') { '' } else { $cargoHome }
    & wsl -d $Distribution --cd $repoWsl -- bash -lc $producer
    if ($LASTEXITCODE -ne 0) { throw "WSL recording failed; evidence remains at $record" }
    $traces = @(Get-ChildItem -LiteralPath $record -Filter '*.ndjson')
    if ($traces.Count -lt 8) { throw "WSL did not record the handoff, automatic unit trace, three native traces and three queue traces; evidence remains at $record" }
    $durability = Join-Path $record 'durability'
    foreach ($name in @('os-durability-operations.ndjson', 'os-durability-initial.ndjson', 'controls/os-durability-control.ndjson')) {
        if (-not (Test-Path -LiteralPath (Join-Path $durability $name) -PathType Leaf)) {
            throw "WSL did not record durability evidence $name; evidence remains at $record"
        }
    }
} finally {
    $env:WSLENV = $oldWslEnv
    $env:ACADIA_TLC_RECORD_DIR = $oldRecord
    $env:ACADIA_TLC_CARGO_HOME = $oldCargo
}

$oldReplay = $env:ACADIA_TLC_REPLAY_DIR
$oldRequired = $env:ACADIA_REQUIRE_TLC
try {
    $env:ACADIA_TLC_REPLAY_DIR = $record
    $env:ACADIA_REQUIRE_TLC = '1'
    Push-Location $repo
    try {
        & cargo test -p acadia --features model-trace --test model_trace --locked -- wsl_trace_handoff vfs_durability::osfs
        if ($LASTEXITCODE -ne 0) { throw "Windows replay failed; evidence remains at $record" }
    } finally { Pop-Location }
} finally {
    $env:ACADIA_TLC_REPLAY_DIR = $oldReplay
    $env:ACADIA_REQUIRE_TLC = $oldRequired
}

if ($Keep) { Write-Host "Kept WSL recordings: $record" }
else { Remove-Item -LiteralPath $record -Recurse -Force }
