# Copyright (c) Michael Grier.
#
# Run the pinned TLAPS proof manager under WSL. Strict mode fails on any unproved obligation.

[CmdletBinding()]
param(
    [string[]]$Spec,
    [string]$Distro = 'Ubuntu',
    [int]$Threads = 4,
    [string]$Solver,
    [switch]$Install,
    [switch]$List
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$pin = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'lib\tlaps-toolchain.json') -Raw | ConvertFrom-Json
if ($Threads -le 0) { throw 'Threads must be positive' }

function Invoke-Wsl([string]$command) {
    & wsl -d $Distro -- bash -lc $command | Out-Host
    return $LASTEXITCODE
}

function Get-WslPath([string]$path) {
    $full = (Resolve-Path -LiteralPath $path).Path
    $drive = $full.Substring(0, 1).ToLowerInvariant()
    return "/mnt/$drive" + $full.Substring(2).Replace('\', '/')
}

function Write-Result([string]$text) { Write-Host $text }

if ($Install) {
    $archive = "/tmp/$($pin.asset)"
    $installCommand = 'set -e; mkdir -p "$HOME/.local/lib/tlaps/' + $pin.version + '"; ' +
        "curl -fL '$($pin.url)' -o '$archive'; " +
        "echo '$($pin.sha256)  $archive' | sha256sum -c -; " +
        "tar -xzf '$archive' -C " + '"$HOME/.local/lib/tlaps/' + $pin.version + '"'
    $code = Invoke-Wsl $installCommand
    if ($code -ne 0) { exit $code }
}

$version = & wsl -d $Distro -- bash -lc "$($pin.wslPath) --version"
if ($LASTEXITCODE -ne 0 -or $version.Trim() -ne $pin.commit) {
    throw "TLAPS mismatch: expected $($pin.version) ($($pin.commit)); run with -Install to restore the pinned binary"
}

$specs = if ($Spec) { @($Spec -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) } else { @($pin.specs) }
if ($List) {
    foreach ($entry in $specs) { Write-Result $entry }
    exit 0
}

$scratch = Join-Path $repo '.scratch\tlaps'
New-Item -ItemType Directory -Force -Path $scratch | Out-Null
$failed = $false
foreach ($entry in $specs) {
    $path = if ([System.IO.Path]::IsPathRooted($entry)) { $entry } else { Join-Path $repo $entry }
    if (-not (Test-Path -LiteralPath $path)) { throw "proof spec not found: $path" }
    $wslSpec = Get-WslPath $path
    $wslDir = $wslSpec.Substring(0, $wslSpec.LastIndexOf('/'))
    $wslCache = Get-WslPath $scratch
    $name = [System.IO.Path]::GetFileNameWithoutExtension($path)
    $output = Join-Path $scratch "$name.out"
    $command = "cd '$wslDir' && $($pin.wslPath) --strict --threads $Threads --cache-dir '$wslCache/cache' -I '$wslDir' '$wslSpec'"
    if ($Solver) { $command = $command.Replace('--strict', "--strict --solver $Solver") }
    & wsl -d $Distro -- bash -lc $command 2>&1 | Tee-Object -FilePath $output
    $code = $LASTEXITCODE
    Write-Result ("{0}: {1} ({2})" -f $name, $(if ($code -eq 0) { 'PASS' } else { 'FAIL' }), $output)
    if ($code -ne 0) { $failed = $true }
}
if ($failed) { exit 1 }
