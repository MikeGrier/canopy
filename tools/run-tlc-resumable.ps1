# Copyright (c) Michael Grier.
#
# tools/run-tlc-resumable.ps1 -- model-check one TLA+ configuration with TLC so that the run can be
# stopped and resumed from its last checkpoint, with its workers and memory chosen for each start.
#
# Usage:
#   pwsh tools/run-tlc-resumable.ps1 -Spec <spec.tla> -Config <cfg> -Workers 16 -HeapGB 8 -FingerprintGB 16
#   pwsh tools/run-tlc-resumable.ps1 -Spec <spec.tla> -Config <cfg> -Resume -Workers 16 -HeapGB 8 -FingerprintGB 16
#
# A run writes TLC's output to .scratch/tlc/<config-name>.out and its state files, including a
# checkpoint every -CheckpointMinutes, under .scratch/tlc/states/<run>. -Resume continues the
# configuration's last run from its last completed checkpoint: the run's directory is read from the
# existing .out, TLC's output is appended to it, and the seed, the fingerprint function and the
# number of workers are the checkpoint's own, from its settings.chkpt. TLC keeps one checkpoint file
# per worker and computed the checkpoint's fingerprints with that function, so neither can change
# on a resume; the memory can. A run is stopped by ending its java process, and loses only what it
# explored after its last completed checkpoint.
#
# -FingerprintGB keeps the set of states already seen off the heap, in TLC's OffHeapDiskFPSet, with
# that many gigabytes; without it TLC chooses, and with a small heap that is a store on disk.
# -HeapGB caps the heap, which holds the states being explored. tools/run-tlc.ps1 is unchanged and
# remains what tools/run-tlc-all.ps1 uses.
#
# This is an interim checkpoint runner. It is intentionally not wired into run-tlc.ps1 or
# run-tlc-all.ps1 until M13-14 adds recovery-manifest validation and profile integration.
# Exit code is TLC's own: 0 when every invariant and property holds, non-zero otherwise.

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Spec,
    [string]$Config,
    [switch]$Resume,
    [string]$Workers = 'auto',
    [int]$HeapGB = 0,
    [int]$FingerprintGB = 0,
    [int]$CheckpointMinutes = 30,
    [int]$Fp = -1,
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

$repoRoot = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $repoRoot '.scratch\tlc'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$name = [System.IO.Path]::GetFileNameWithoutExtension($Config)
$outFile = Join-Path $outDir "$name.out"

$specPath = (Resolve-Path -LiteralPath $Spec).Path
$configPath = (Resolve-Path -LiteralPath $Config).Path

$tlcArgs = @('-config', $configPath, '-workers', $Workers, '-checkpoint', $CheckpointMinutes,
    '-cleanup', '-noGenerateSpecTE')

if ($Resume) {
    if (-not (Test-Path -LiteralPath $outFile)) {
        Write-Error "no earlier run to resume: $outFile does not exist"
        exit 2
    }
    $lines = Get-Content -LiteralPath $outFile
    $begun = @($lines | Select-String -Pattern '^Checkpointing of run (.+)$')
    $completed = @($lines | Select-String -Pattern '^Checkpointing completed at ')
    if ($begun.Count -eq 0 -or $completed.Count -eq 0) {
        Write-Error "$outFile records no completed checkpoint"
        exit 2
    }
    # A checkpoint begun after the last completed one may have been cut short by the stop.
    if ($begun[-1].LineNumber -gt $completed[-1].LineNumber) {
        Write-Error "the last checkpoint in $outFile did not complete; resuming from it is unsafe"
        exit 2
    }
    $runDir = $begun[-1].Matches[0].Groups[1].Value.Trim()
    if (-not (Test-Path -LiteralPath (Join-Path $runDir 'queue.chkpt'))) {
        Write-Error "no checkpoint in $runDir"
        exit 2
    }
    $settings = Get-Content -LiteralPath (Join-Path $runDir 'settings.chkpt') -Raw
    $seed = [regex]::Match($settings, 'seed=(-?\d+)').Groups[1].Value
    $fpIndex = [regex]::Match($settings, 'fpIndex=(\d+)').Groups[1].Value
    $saved = [regex]::Match($settings, 'workers=(\d+)').Groups[1].Value
    if (-not $seed -or -not $fpIndex -or -not $saved) {
        Write-Error "cannot read the seed, fingerprint function and workers from $runDir\settings.chkpt"
        exit 2
    }
    if ($Fp -ge 0 -and $Fp -ne [int]$fpIndex) {
        Write-Error "the checkpoint was made with fp $fpIndex, not $Fp"
        exit 2
    }
    if ($Workers -ne 'auto' -and $Workers -ne $saved) {
        Write-Error "the checkpoint was made with $saved workers, and a resume must use the same number"
        exit 2
    }
    $Fp = [int]$fpIndex
    $Workers = $saved
    $tlcArgs[3] = $Workers
    $tlcArgs += @('-recover', $runDir, '-seed', $seed)
    Add-Content -LiteralPath $outFile -Value "=== resumed $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') from $runDir with fp $Fp, workers $Workers, heap ${HeapGB}g, fingerprints ${FingerprintGB}g"
} else {
    $tlcArgs += @('-metadir', (Join-Path $outDir 'states'))
    Remove-Item -LiteralPath $outFile -ErrorAction SilentlyContinue
}
if ($Fp -ge 0) {
    $tlcArgs += @('-fp', $Fp)
}

$jvm = @('-XX:+UseParallelGC')
if ($HeapGB -gt 0) { $jvm += "-Xmx$($HeapGB)g" }
if ($FingerprintGB -gt 0) {
    $jvm += "-XX:MaxDirectMemorySize=$($FingerprintGB)g"
    $jvm += '-Dtlc2.tool.fp.FPSet.impl=tlc2.tool.fp.OffHeapDiskFPSet'
}

# TLC resolves EXTENDS against the spec's directory, so run from there.
Push-Location (Split-Path -Parent $specPath)
try {
    & java @jvm -cp $Jar tlc2.TLC @tlcArgs $specPath 2>&1 | Tee-Object -FilePath $outFile -Append
    $code = $LASTEXITCODE
}
finally {
    Pop-Location
}

if ($code -eq 0) {
    Write-Host "TLC: no violations ($Config). Output: $outFile"
} else {
    Write-Host "TLC: exit code $code ($Config). Output: $outFile"
}
exit $code
