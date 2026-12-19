# Copyright (c) Michael Grier.
#
# tools/run-apalache.ps1 -- typecheck or bounded-model-check one TLA+ spec with Apalache.
#
# Usage:
#   pwsh tools/run-apalache.ps1 -Spec crates/canopy/spec/SharedPublicationCheck.tla -Command typecheck
#   pwsh tools/run-apalache.ps1 -Spec spec.tla -Command check -Init Init -Next Next -Invariant Inv -Length 10
#   pwsh tools/run-apalache.ps1 -Spec spec.tla -Command check -Init Init -Next Next -Invariant Inv -Length 10 -HeapGB 16
#
# Apalache's full output goes under .scratch/apalache/. The check command exits with Apalache's
# code, so a failed typecheck or a violated invariant fails a gate. Runs use the pinned JDK on PATH.
# -HeapGB bypasses the distribution batch wrapper's fixed 4 GB heap.

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Spec,
    [ValidateSet('typecheck', 'check')]
    [string]$Command = 'typecheck',
    [string]$Config,
    [string]$Init = 'Init',
    [string]$Next = 'Next',
    [string]$Invariant,
    [int]$Length = 10,
    [int]$HeapGB = 0,
    [string]$Apalache = (Join-Path $env:USERPROFILE '.apalache\0.63.0\apalache-0.63.0\bin\apalache-mc.bat')
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Spec)) {
    Write-Error "spec not found: $Spec"
    exit 2
}
if ($Config -and -not (Test-Path -LiteralPath $Config)) {
    Write-Error "config not found: $Config"
    exit 2
}
if ($Command -eq 'check' -and -not $Invariant) {
    Write-Error 'the check command requires -Invariant'
    exit 2
}
if ($Length -lt 0) {
    Write-Error "-Length must be non-negative: $Length"
    exit 2
}
if (-not (Test-Path -LiteralPath $Apalache)) {
    Write-Error "Apalache v0.63.0 not found at $Apalache; see .github/instructions/tla.instructions.md"
    exit 2
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    Write-Error 'java not found on PATH; see .github/instructions/tla.instructions.md'
    exit 2
}

$javaVersion = & java -XshowSettings:properties -version 2>&1 |
    Select-String 'java.version = 25(\.|$)' -Quiet
if (-not $javaVersion) {
    Write-Error 'Apalache requires the pinned JDK 25; java on PATH is a different major version'
    exit 2
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$outRoot = Join-Path $repoRoot '.scratch\apalache'
New-Item -ItemType Directory -Force -Path $outRoot | Out-Null
$specPath = (Resolve-Path -LiteralPath $Spec).Path
$name = [System.IO.Path]::GetFileNameWithoutExtension($specPath)
$outFile = Join-Path $outRoot "$name-$Command.out"
$runRoot = Join-Path $outRoot "$name-$Command-run"
New-Item -ItemType Directory -Force -Path $runRoot | Out-Null

$args = @("--out-dir=$outRoot", "--run-dir=$runRoot", $Command)
if ($Command -eq 'check') {
    $args += @("--init=$Init", "--next=$Next", "--inv=$Invariant", "--length=$Length")
    if ($Config) {
        $args += @("--config=$((Resolve-Path -LiteralPath $Config).Path)")
    }
}
$args += $specPath

if ($HeapGB -gt 0) {
    $apalacheJar = Join-Path (Split-Path -Parent (Split-Path -Parent $Apalache)) 'lib\apalache.jar'
    if (-not (Test-Path -LiteralPath $apalacheJar)) {
        Write-Error "Apalache jar not found at $apalacheJar; cannot apply -HeapGB"
        exit 2
    }
    & java --sun-misc-unsafe-memory-access=allow "-Xmx$($HeapGB)g" -jar $apalacheJar @args 2>&1 |
        Tee-Object -FilePath $outFile
} else {
    & $Apalache @args 2>&1 | Tee-Object -FilePath $outFile
}
$code = $LASTEXITCODE

if ($code -eq 0) {
    Write-Host "Apalache: $Command held ($Spec). Output: $outFile"
} else {
    Write-Host "Apalache: $Command exit code $code ($Spec). Output: $outFile"
}
exit $code
