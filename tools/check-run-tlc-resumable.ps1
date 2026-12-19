# Copyright (c) Michael Grier.
#
# tools/check-run-tlc-resumable.ps1 -- verify run-tlc-resumable.ps1 (start, interrupted checkpoint,
# incompatible-change rejection, successful resume) and the profile sampling wrapper (constraint-
# admitted states only, strictly one sample per distinct count).

[CmdletBinding()]
param(
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar')
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$runner = Join-Path $PSScriptRoot 'run-tlc-resumable.ps1'
$summarizer = Join-Path $PSScriptRoot 'tlc-profile-summary.ps1'
$work = Join-Path $repoRoot '.scratch\tlc\check-resumable'
if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
New-Item -ItemType Directory -Force -Path $work | Out-Null
$utf8 = New-Object Text.UTF8Encoding($false)

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
}

# --- Part 1: Profile sampling wrapper (constraint-admitted, strictly one sample per distinct count) ---
Write-Host '1. Testing profile sampling wrapper and manifest/stamp creation...'
$profileOut = Join-Path $work 'profile-run'
$spSpec = Join-Path $repoRoot 'crates\canopy\spec\SharedPublicationCheck.tla'
$spCfg = Join-Path $repoRoot 'crates\canopy\spec\SharedPublicationCheck-FaultFree-OneClient-Transactions.cfg'

& pwsh -NoProfile -File $runner -Spec $spSpec -Config $spCfg -Workers 4 -HeapGB 4 `
    -Profile -ProfileInstruments sampling -ProfileEvery 100 -OutDir $profileOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 0) "profiled run exited $LASTEXITCODE (expected 0)"

$manifestPath = Join-Path $profileOut 'SharedPublicationCheck-FaultFree-OneClient-Transactions.manifest.json'
$outPath = Join-Path $profileOut 'SharedPublicationCheck-FaultFree-OneClient-Transactions.out'
Assert-True (Test-Path -LiteralPath $manifestPath) "manifest missing at $manifestPath"
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
Assert-True ([bool]$manifest.profile) 'manifest.profile should be true'
Assert-True ($manifest.profileEvery -eq 100) "manifest.profileEvery=$($manifest.profileEvery)"
Assert-True (Test-Path -LiteralPath $manifest.stampPath) "stamp missing at $($manifest.stampPath)"
Assert-True ($manifest.version -eq 2 -and $manifest.effectiveInputs.spec -and $manifest.effectiveInputs.config) 'effective input hashes missing from profile manifest'
Assert-True ($manifest.effectiveInputs.modules.PSObject.Properties.Name -contains 'Coordination.tla') 'copied dependency missing from effective module hashes'

foreach ($target in @(
    @{ Path = $manifest.effectiveConfigPath; Message = 'effective config contents changed' },
    @{ Path = $manifest.effectiveSpecPath; Message = 'effective spec contents changed' },
    @{ Path = (Join-Path (Split-Path -Parent $manifest.effectiveSpecPath) 'Coordination.tla'); Message = 'effective module changed or missing: Coordination.tla' }
)) {
    $saved = [IO.File]::ReadAllText($target.Path)
    try {
        [IO.File]::WriteAllText($target.Path, $saved + "`n\* edited`n", $utf8)
        $refusal = @(& pwsh -NoProfile -File $runner -Spec $spSpec -Config $spCfg -Resume -Workers 4 -HeapGB 4 `
            -Profile -ProfileInstruments sampling -ProfileEvery 100 -OutDir $profileOut -Jar $Jar 2>&1)
        Assert-True ($LASTEXITCODE -eq 2) "modified effective input should fail with exit 2, got $LASTEXITCODE"
        Assert-True (($refusal -join "`n") -like "*$($target.Message)*") "effective input mismatch was not reported for $($target.Path)"
    } finally {
        [IO.File]::WriteAllText($target.Path, $saved, $utf8)
    }
}
Write-Host '   PASS: generated config, spec and copied dependency changes refused.'

$summaryPath = Join-Path $profileOut 'summary.md'
$samplesPath = Join-Path $profileOut 'samples.txt'
& pwsh -NoProfile -File $summarizer -InputPath $outPath -OutputPath $summaryPath `
    -SamplesPath $samplesPath -StampPath $manifest.stampPath *> $null
Assert-True ($LASTEXITCODE -eq 0) "tlc-profile-summary exited $LASTEXITCODE"

$sampleText = [IO.File]::ReadAllText($samplesPath)
$blocks = @($sampleText -split '(?=<< "TLC_PROFILE_SAMPLE",)' | Where-Object { $_.Trim() -ne '' })
Assert-True ($blocks.Count -ge 10) "expected >= 10 samples at K=100, got $($blocks.Count)"
$distinctSet = [Collections.Generic.HashSet[long]]::new()
foreach ($b in $blocks) {
    Assert-True ($b -match '^<< "TLC_PROFILE_SAMPLE",\s*(?<d>\d+),') "malformed sample header: $($b.Substring(0, [Math]::Min(60, $b.Length)))"
    $d = [long]$Matches.d
    Assert-True ($d -gt 0 -and ($d % 100) -eq 0) "sample distinct=$d is not a positive multiple of 100"
    Assert-True ($distinctSet.Add($d)) "duplicate sample for distinct=$d"
    # WritesBounded for OneClient-Transactions requires writes <= 1 and ordinaryRequests <= 1
    # (the last 4 tuple elements of QuotientView are writes, ingests, ordinaryRequests, storageFaults).
    Assert-True ($b -match ',\s*(?<writes>\d+),\s*(?<ingests>\d+),\s*(?<ord>\d+),\s*(?<sf>\d+)\s*>>\s*>>\s*$') "could not parse trailing counters in sample distinct=$d"
    Assert-True ([int]$Matches.writes -le 1 -and [int]$Matches.ord -le 1) "sample distinct=$d violated WritesBounded (writes=$($Matches.writes), ord=$($Matches.ord))"
}
Write-Host "   PASS: $($blocks.Count) unique constraint-admitted samples verified."

# --- Part 2: Start, real checkpoint, stop, interrupted-checkpoint refusal, incompatible-change refusals, resume ---
Write-Host '2. Testing real TLC checkpoint, interrupted-checkpoint refusal, manifest rejections, and resume...'
$toyDir = Join-Path $work 'toy-spec'
$toyOut = Join-Path $work 'toy-run'
New-Item -ItemType Directory -Force -Path $toyDir | Out-Null

$toyTla = Join-Path $toyDir 'ResumableToy.tla'
$toyCfg = Join-Path $toyDir 'ResumableToy.cfg'
$tlaContent = @'
\* Copyright (c) Michael Grier.
---- MODULE ResumableToy ----
EXTENDS Naturals, Sequences, FiniteSets

CONSTANT Limit

VARIABLES x, y, history

Init == x = 0 /\ y = 0 /\ history = <<0>>

Next ==
    \/ (x < Limit /\ x' = x + 1 /\ y' = y /\ history' = Append(history, x'))
    \/ (y < Limit /\ y' = y + 1 /\ x' = x /\ history' = Append(history, y'))

WithinLimit == x + y <= 2 * Limit
TypeOK == x \in 0..Limit /\ y \in 0..Limit /\ Cardinality({S \in SUBSET (1..16) : x \in S \/ x = 0}) >= 0
Spec == Init /\ [][Next]_<<x, y, history>>
====
'@
$cfgContent = @'
\* Copyright (c) Michael Grier.
CONSTANTS
    Limit = 9
SPECIFICATION Spec
CONSTRAINT WithinLimit
INVARIANTS
    TypeOK
CHECK_DEADLOCK FALSE
'@
[IO.File]::WriteAllText($toyTla, ($tlaContent -replace "`r`n", "`n") + "`n", $utf8)
[IO.File]::WriteAllText($toyCfg, ($cfgContent -replace "`r`n", "`n") + "`n", $utf8)

# Start run-tlc-resumable in the background with -CheckpointMinutes 1 and stop it as soon as
# the first checkpoint completes (so we test a genuine TLC checkpoint and recovery).
$toyLog = Join-Path $toyOut 'ResumableToy.out'
$proc = Start-Process pwsh -ArgumentList @(
    '-NoProfile', '-File', $runner,
    '-Spec', $toyTla, '-Config', $toyCfg,
    '-Workers', '2', '-HeapGB', '2', '-CheckpointMinutes', '1',
    '-OutDir', $toyOut, '-Jar', $Jar
) -NoNewWindow -PassThru

$checkpointDone = $false
$deadline = [DateTime]::UtcNow.AddSeconds(120)
while ([DateTime]::UtcNow -lt $deadline) {
    if (Test-Path -LiteralPath $toyLog) {
        $text = ''
        try {
            $fs = [IO.FileStream]::new($toyLog, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
            try { $text = ([IO.StreamReader]::new($fs)).ReadToEnd() } finally { $fs.Dispose() }
        } catch {}
        if ($text -match 'Checkpointing completed at ') {
            $checkpointDone = $true
            break
        }
    }
    if ($proc.HasExited) { break }
    Start-Sleep -Milliseconds 500
}

if (-not $proc.HasExited) {
    $proc.Kill($true)
    $proc.WaitForExit()
}
Assert-True $checkpointDone 'TLC did not complete a checkpoint within 120s (try raising Limit)'
Write-Host '   Captured completed checkpoint and stopped TLC.'

# 2a. Interrupted checkpoint must be refused (exit 2).
$savedLog = [IO.File]::ReadAllText($toyLog)
[IO.File]::WriteAllText($toyLog, $savedLog + "`nCheckpointing of run Z:\nonexistent\interrupted`n", $utf8)
& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -Resume -Workers 2 -HeapGB 2 -OutDir $toyOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 2) "interrupted checkpoint should fail with exit 2, got $LASTEXITCODE"
[IO.File]::WriteAllText($toyLog, $savedLog, $utf8)
Write-Host '   PASS: interrupted checkpoint refused.'

# 2b. Modified config must be refused (exit 2).
$savedCfg = [IO.File]::ReadAllText($toyCfg)
[IO.File]::WriteAllText($toyCfg, $savedCfg + "\* edited`n", $utf8)
& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -Resume -Workers 2 -HeapGB 2 -OutDir $toyOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 2) "modified config should fail with exit 2, got $LASTEXITCODE"
[IO.File]::WriteAllText($toyCfg, $savedCfg, $utf8)
Write-Host '   PASS: modified config refused.'

# 2c. Modified model must be refused (exit 2).
$savedTla = [IO.File]::ReadAllText($toyTla)
[IO.File]::WriteAllText($toyTla, $savedTla + "\* edited`n", $utf8)
& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -Resume -Workers 2 -HeapGB 2 -OutDir $toyOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 2) "modified model should fail with exit 2, got $LASTEXITCODE"
[IO.File]::WriteAllText($toyTla, $savedTla, $utf8)
Write-Host '   PASS: modified model refused.'

# 2d. Changed worker count must be refused (exit 2).
& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -Resume -Workers 4 -HeapGB 2 -OutDir $toyOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 2) "changed workers should fail with exit 2, got $LASTEXITCODE"
Write-Host '   PASS: changed workers refused.'

# 2e. Changed profile mode must be refused (exit 2).
& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -Resume -Profile -Workers 2 -HeapGB 2 -OutDir $toyOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 2) "changed profile mode should fail with exit 2, got $LASTEXITCODE"
Write-Host '   PASS: changed profile mode refused.'

# 2f. Valid resume must succeed (exit 0) and record resume provenance.
& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -Resume -Workers 2 -HeapGB 3 -OutDir $toyOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 0) "valid resume exited $LASTEXITCODE (expected 0)"
$finalLog = [IO.File]::ReadAllText($toyLog)
Assert-True ($finalLog -match 'Model checking completed\. No error has been found\.') 'resumed run did not complete cleanly'
$toyManifest = Get-Content -LiteralPath (Join-Path $toyOut 'ResumableToy.manifest.json') -Raw | ConvertFrom-Json
Assert-True (@($toyManifest.resumes).Count -eq 1) "expected 1 resume entry, got $(@($toyManifest.resumes).Count)"
Write-Host '   PASS: valid resume completed cleanly with provenance recorded.'

Write-Host 'ALL RESUMABLE-RUNNER AND SAMPLING CHECKS PASSED.'
