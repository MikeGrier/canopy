# Copyright (c) Michael Grier.
# Verify failure preservation and publication of timelines and simulations in one export.

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$exporter = Join-Path $PSScriptRoot 'export-trace-corpus.ps1'
$work = Join-Path $repoRoot '.scratch/tlc/check-export-trace-corpus'
$spec = Join-Path $work 'spec'
$corpus = Join-Path $work 'corpus'
$output = Join-Path $work 'output'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Assert-True([bool]$condition, [string]$message) {
    if (-not $condition) { throw "ASSERTION FAILED: $message" }
}

if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
New-Item -ItemType Directory -Force -Path (Join-Path $spec 'timelines/Coordination'), (Join-Path $corpus 'Coordination') | Out-Null

$model = @'
---- MODULE ReplayCoordination ----
EXTENDS Naturals
VARIABLE x
Init == x = 0
Step == x = 0 /\ x' = 1
ReplaySpecT1 == Init /\ [][Step]_x
Witness_T1Replayed == x # 1
====
'@
[IO.File]::WriteAllText((Join-Path $spec 'ReplayCoordination.tla'), ($model -replace "`r`n", "`n") + "`n", $utf8)
[IO.File]::WriteAllText((Join-Path $spec 'ReplayCoordination-T1.cfg'), "SPECIFICATION ReplaySpecT1`nINVARIANT`n    Witness_T1Replayed`nCHECK_DEADLOCK FALSE`n", $utf8)
[IO.File]::WriteAllText((Join-Path $spec 'timelines/Coordination/T1.psd1'), "@{ Timeline = 'T1'; Base = 'ReplayCoordination-T1'; Steps = @(@{ Id = 'step'; Actions = @('Step') }) }`n", $utf8)
$simulation = @'
---- MODULE Coordination ----
EXTENDS Naturals
VARIABLE x
Init == x = 0
Step == x' = (x + 1) % 2
Spec == Init /\ [][Step]_x
====
'@
[IO.File]::WriteAllText((Join-Path $spec 'Coordination.tla'), ($simulation -replace "`r`n", "`n") + "`n", $utf8)
[IO.File]::WriteAllText((Join-Path $spec 'Coordination.cfg'), "SPECIFICATION Spec`nCHECK_DEADLOCK FALSE`n", $utf8)
$manifest = Join-Path $spec 'corpus.psd1'
$validManifest = "@{ Simulations = @(@{ Spec = 'Coordination'; Config = 'Coordination'; Depth = 3; Seeds = 1; Walks = 1 }); Witnesses = @(); Counterexamples = @(); Derived = @{} }`n"
$invalidManifest = "@{ Simulations = @(@{ Spec = 'Coordination'; Config = 'Missing'; Depth = 1; Seeds = 1 }); Witnesses = @(); Counterexamples = @(); Derived = @{} }`n"
[IO.File]::WriteAllText($manifest, $invalidManifest, $utf8)

$target = Join-Path $corpus 'Coordination/T1.json'
$simulationTarget = Join-Path $corpus 'Coordination/sim-Coordination-s1.json'
$stale = Join-Path $corpus 'Coordination/stale.json'
[IO.File]::WriteAllText($target, 'previous valid trace', $utf8)
[IO.File]::WriteAllText($stale, 'previous stale trace', $utf8)
$export = @('-SpecDirectory', $spec, '-CorpusDirectory', $corpus, '-WorkDirectory', $output)
$failure = @(& pwsh -NoProfile -File $exporter @export 2>&1)
Assert-True ($LASTEXITCODE -eq 1) "failing export exited $LASTEXITCODE"
Assert-True (($failure -join "`n") -like '*configuration Missing not found*') 'the expected export failure was not reported'
Assert-True ([IO.File]::ReadAllText($target) -eq 'previous valid trace') 'a successful trace overwrote prior evidence before the export failed'
Assert-True ([IO.File]::ReadAllText($stale) -eq 'previous stale trace') 'a failed export deleted prior evidence'

[IO.File]::WriteAllText($manifest, $validManifest, $utf8)
& pwsh -NoProfile -File $exporter @export *> $null
Assert-True ($LASTEXITCODE -eq 0) "successful export exited $LASTEXITCODE"
$generated = [IO.File]::ReadAllText($target)
Assert-True ($generated -like '*"spec":"Coordination"*' -or $generated -like '*"spec": "Coordination"*') 'the successful export did not publish the trace'
Assert-True (-not (Test-Path -LiteralPath $stale)) 'a successful full export did not remove stale evidence'
Assert-True (Test-Path -LiteralPath $simulationTarget) 'the simulation was not published'
$simulationData = Get-Content -LiteralPath $simulationTarget -Raw | ConvertFrom-Json
Assert-True ($simulationData.origin.kind -eq 'simulation' -and $simulationData.steps.Count -gt 0) 'the simulation trace is incomplete'
$simulationText = [IO.File]::ReadAllText($simulationTarget)
& pwsh -NoProfile -File $exporter @export *> $null
Assert-True ($LASTEXITCODE -eq 0) "repeat export exited $LASTEXITCODE"
Assert-True ([IO.File]::ReadAllText($target) -eq $generated) 'repeat export changed identical evidence'
Assert-True ([IO.File]::ReadAllText($simulationTarget) -eq $simulationText) 'repeat export changed the simulation'
Remove-Item -LiteralPath $work -Recurse -Force
Write-Output 'failed exports preserve prior evidence; timelines and simulations publish and prune'
