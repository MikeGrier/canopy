# Copyright (c) Michael Grier.
#
# tools/check-run-tlc-resumable.ps1 -- verify run-tlc-resumable.ps1 (start, interrupted checkpoint,
# incompatible-change rejection, successful resume) and the profile sampling wrapper (constraint-
# admitted states only, strictly one sample per distinct count). A fresh unprofiled run cannot
# inherit the preceding stamp; a resume retains the log and its stamp.

[CmdletBinding()]
param(
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar')
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$runner = Join-Path $PSScriptRoot 'run-tlc-resumable.ps1'
$summarizer = Join-Path $PSScriptRoot 'tlc-profile-summary.ps1'
. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
$work = Join-Path $repoRoot '.scratch\tlc\check-resumable'
if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
New-Item -ItemType Directory -Force -Path $work | Out-Null
$utf8 = New-Object Text.UTF8Encoding($false)

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
}

function Get-RunLog([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    try {
        $stream = [IO.FileStream]::new($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        try { return ([IO.StreamReader]::new($stream)).ReadToEnd() } finally { $stream.Dispose() }
    } catch { return '' }
}

# --- Part 1: Profile sampling wrapper (constraint-admitted, strictly one sample per distinct count) ---
Write-Host '1. Testing profile sampling wrapper and manifest/stamp creation...'
$profileOut = Join-Path $work 'profile-run'
$spSpec = Join-Path $repoRoot 'crates\canopy\spec\SharedPublicationCheck.tla'
$spCfg = Join-Path $repoRoot 'crates\canopy\spec\SharedPublicationCheck-FaultFree-OneClient-Transactions.cfg'

# A single worker observes every exact sampling multiple; overlapping checkpoint runs below still use two.
& pwsh -NoProfile -File $runner -Spec $spSpec -Config $spCfg -Workers 1 -HeapGB 4 `
    -Profile -ProfileInstruments sampling -ProfileEvery 100 -OutDir $profileOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 0) "profiled run exited $LASTEXITCODE (expected 0)"

$manifestPath = Join-Path $profileOut 'SharedPublicationCheck-FaultFree-OneClient-Transactions.manifest.json'
$outPath = Join-Path $profileOut 'SharedPublicationCheck-FaultFree-OneClient-Transactions.out'
Assert-True (Test-Path -LiteralPath $manifestPath) "manifest missing at $manifestPath"
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
Assert-True ([bool]$manifest.profile) 'manifest.profile should be true'
Assert-True ($manifest.runId -and (Get-Content -LiteralPath $outPath -Raw) -match "run-tlc: run $($manifest.runId)") 'profile manifest has no matching log identity'
Assert-True ($manifest.profileEvery -eq 100) "manifest.profileEvery=$($manifest.profileEvery)"
Assert-True ($manifest.stateRoot -eq (Join-Path $profileOut 'states/SharedPublicationCheck-FaultFree-OneClient-Transactions')) 'profile manifest has no isolated state root'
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
        $refusal = @(& pwsh -NoProfile -File $runner -Spec $spSpec -Config $spCfg -Resume -Workers 1 -HeapGB 4 `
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

$summary = [IO.File]::ReadAllText($summaryPath)
Assert-True ($summary.Contains($manifest.modelFingerprint)) 'profile summary did not use its stamp'
& pwsh -NoProfile -File $runner -Spec $spSpec -Config $spCfg -Workers 1 -HeapGB 4 `
    -OutDir $profileOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 0) "fresh unprofiled run exited $LASTEXITCODE (expected 0)"
Assert-True (Test-Path -LiteralPath $manifest.stampPath) 'the preceding stamp was removed before its identity could be checked'
$newId = Get-TlcLogRunId ([IO.File]::ReadAllText($outPath))
Assert-True ($newId -and $newId -ne $manifest.runId) 'fresh unprofiled run reused the prior identity'
& pwsh -NoProfile -File $summarizer -InputPath $outPath -OutputPath $summaryPath `
    -SamplesPath $samplesPath *> $null
Assert-True ($LASTEXITCODE -eq 0) "tlc-profile-summary exited $LASTEXITCODE"
$summary = [IO.File]::ReadAllText($summaryPath)
Assert-True ($summary.Contains('_ignored: the stamp has no matching run identifier in this log_') -and -not $summary.Contains('Model fingerprint:') -and -not $summary.Contains('JDK:')) 'fresh unprofiled run reported the old profile stamp'
Write-Host '   PASS: fresh unprofiled replacement rejected the prior stamp.'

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
$otherCfg = Join-Path $toyDir 'ResumableToyOther.cfg'
[IO.File]::WriteAllText($otherCfg, ($cfgContent -replace 'Limit = 9', 'Limit = 5' -replace "`r`n", "`n") + "`n", $utf8)

$freshOut = Join-Path $work 'fresh-auto'
$fresh = @(& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -AutoResume -TimeLimitMinutes 0.1 -ProgressSeconds 1 -CheckpointMinutes 0 -OutDir $freshOut -Jar $Jar 2>&1 | ForEach-Object { "$_" })
Assert-True ($LASTEXITCODE -eq 3 -and ($fresh -join "`n") -match 'checkpoint_minutes=0' -and ($fresh -join "`n") -match 'checkpoint=none checkpoint_age=unknown phase=') 'auto resume without a checkpoint did not start a timed fresh run'
Assert-True (Test-Path -LiteralPath (Join-Path $freshOut 'ResumableToy.manifest.json')) 'fresh auto resume did not write its recovery manifest'
Write-Host '   PASS: auto resume starts fresh without a checkpoint and retains timed progress.'

$markerOut = Join-Path $work 'marker-run'
$marker = Join-Path $markerOut 'stop-at-checkpoint'
$markerLog = Join-Path $markerOut 'ResumableToy.out'
New-Item -ItemType Directory -Force -Path $markerOut | Out-Null
[IO.File]::WriteAllText($marker, 'old request')
$markerProc = Start-Process pwsh -ArgumentList @('-NoProfile', '-File', $runner, '-Spec', $toyTla, '-Config', $toyCfg,
    '-AutoResume', '-Workers', '2', '-HeapGB', '2', '-CheckpointMinutes', '1', '-TimeLimitMinutes', '0.05',
    '-ProgressSeconds', '1', '-StopMarker', $marker, '-OutDir', $markerOut, '-Jar', $Jar) -NoNewWindow -PassThru
try {
    $deadline = [DateTime]::UtcNow.AddSeconds(20)
    $cleared = $false
    while ([DateTime]::UtcNow -lt $deadline) {
        if (-not (Test-Path -LiteralPath $marker)) { $cleared = $true }
        elseif ([IO.File]::ReadAllText($marker) -match 'time limit reached') { break }
        if ($markerProc.HasExited) { break }
        Start-Sleep -Milliseconds 200
    }
    Assert-True ($cleared -and (Test-Path -LiteralPath $marker) -and ([IO.File]::ReadAllText($marker) -match 'time limit reached')) 'the time limit did not replace the old marker with a new request'
    Assert-True (-not $markerProc.HasExited) 'the deadline killed TLC before its next checkpoint'
    $markerProc.WaitForExit(120000) | Out-Null
    Assert-True ($markerProc.HasExited -and $markerProc.ExitCode -eq 3) 'TLC did not stop after its next checkpoint'
    $markerText = Get-RunLog $markerLog
    Assert-True ($markerText -match 'Checkpointing completed at ' -and $markerText -match 'stopped at checkpoint requested by marker') 'the checkpoint-friendly stop was not recorded'
    Assert-True (Test-Path -LiteralPath $marker) 'the stop marker did not survive the completed stop'
    Write-Host '   PASS: deadline writes a marker, waits for the next checkpoint, then stops.'
} finally {
    if (-not $markerProc.HasExited) { $markerProc.Kill($true); $markerProc.WaitForExit() }
}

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
    $text = Get-RunLog $toyLog
    if ($text -match 'Checkpointing completed at ') {
        $checkpointDone = $true
        break
    }
    if ($proc.HasExited) { break }
    Start-Sleep -Milliseconds 500
}

Assert-True $checkpointDone 'TLC did not complete a checkpoint within 120s (try raising Limit)'
Assert-True (-not $proc.HasExited) 'first configuration exited before the concurrent start'
$firstLog = Get-RunLog $toyLog
$firstCheckpoint = [regex]::Matches($firstLog, '(?m)^Checkpointing of run (.+)$') | Select-Object -Last 1
$firstRunDir = $firstCheckpoint.Groups[1].Value.Trim()
$firstManifest = Get-Content -LiteralPath (Join-Path $toyOut 'ResumableToy.manifest.json') -Raw | ConvertFrom-Json
Assert-True ($firstManifest.stateRoot -eq (Join-Path $toyOut 'states/ResumableToy')) 'first manifest has no isolated state root'
Assert-True ($firstRunDir.StartsWith($firstManifest.stateRoot)) "first checkpoint is outside its configuration root: $firstRunDir"

$otherLog = Join-Path $toyOut 'ResumableToyOther.out'
$other = Start-Process pwsh -ArgumentList @(
    '-NoProfile', '-File', $runner,
    '-Spec', $toyTla, '-Config', $otherCfg,
    '-Workers', '2', '-HeapGB', '2', '-CheckpointMinutes', '1',
    '-OutDir', $toyOut, '-Jar', $Jar
) -NoNewWindow -PassThru
try {
    $otherStarted = $false
    $deadline = [DateTime]::UtcNow.AddSeconds(120)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ((Get-RunLog $otherLog) -match 'Finished computing initial states') { $otherStarted = $true; break }
        if ($other.HasExited) { break }
        Start-Sleep -Milliseconds 500
    }
    Assert-True $otherStarted 'second configuration did not start in the same output directory'
    if (-not $proc.HasExited) { $proc.Kill($true); $proc.WaitForExit() }
    Assert-True ((Test-Path -LiteralPath (Join-Path $firstRunDir 'queue.chkpt')) -and
                 (Test-Path -LiteralPath (Join-Path $firstRunDir 'settings.chkpt'))) 'starting another configuration deleted the first checkpoint'
    $otherManifest = Get-Content -LiteralPath (Join-Path $toyOut 'ResumableToyOther.manifest.json') -Raw | ConvertFrom-Json
    Assert-True ($otherManifest.stateRoot -eq (Join-Path $toyOut 'states/ResumableToyOther') -and
                 $otherManifest.stateRoot -ne $firstManifest.stateRoot) 'configurations share a cleanup root'
    Write-Host '   PASS: concurrent configurations retain separate state roots and the first checkpoint.'

# 2a. Interrupted checkpoint must be refused (exit 2).
$savedLog = [IO.File]::ReadAllText($toyLog)
[IO.File]::WriteAllText($toyLog, $savedLog + "`nCheckpointing of run Z:\nonexistent\interrupted`n", $utf8)
& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -Resume -Workers 2 -HeapGB 2 -OutDir $toyOut -Jar $Jar *> $null
Assert-True ($LASTEXITCODE -eq 2) "interrupted checkpoint should fail with exit 2, got $LASTEXITCODE"
$auto = @(& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -AutoResume -Workers 4 -HeapGB 2 -OutDir $toyOut -Jar $Jar 2>&1 | ForEach-Object { "$_" })
Assert-True ($LASTEXITCODE -eq 2 -and ($auto -join "`n") -match 'checkpoint was made with 2 workers') 'auto resume did not select the earlier completed checkpoint'
[IO.File]::WriteAllText($toyLog, $savedLog + "`nCheckpointing of run $firstRunDir`n", $utf8)
$same = @(& pwsh -NoProfile -File $runner -Spec $toyTla -Config $toyCfg -AutoResume -Workers 2 -HeapGB 2 -OutDir $toyOut -Jar $Jar 2>&1 | ForEach-Object { "$_" })
Assert-True ($LASTEXITCODE -eq 2 -and ($same -join "`n") -match 'no completed checkpoint to recover safely') 'auto resume trusted a possibly overwritten checkpoint in the same directory'
[IO.File]::WriteAllText($toyLog, $savedLog, $utf8)
Write-Host '   PASS: explicit resume refuses interruption; auto resume selects only a separate intact checkpoint.'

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
Assert-True ($toyManifest.runId -and @([regex]::Matches($finalLog, "run-tlc: run $($toyManifest.runId)")).Count -eq 2) 'fresh and resumed logs did not retain the same identity'
Write-Host '   PASS: valid resume completed cleanly with provenance recorded.'

    if (-not $other.HasExited) { $other.WaitForExit(300000) | Out-Null }
    Assert-True $other.HasExited 'second configuration did not finish'
    Assert-True ($other.ExitCode -eq 0) "second configuration exited $($other.ExitCode)"
    Assert-True ((Get-RunLog $otherLog) -match 'Model checking completed\. No error has been found\.') 'second configuration did not complete cleanly'
    Write-Host '   PASS: overlapping configuration completed cleanly in the same output directory.'
} finally {
    if (-not $proc.HasExited) { $proc.Kill($true); $proc.WaitForExit() }
    if (-not $other.HasExited) { $other.Kill($true); $other.WaitForExit() }
}

Write-Host 'ALL RESUMABLE-RUNNER AND SAMPLING CHECKS PASSED.'
