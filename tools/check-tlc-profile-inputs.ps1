# Copyright (c) Michael Grier.
# Verify publication profile inputs and the identity that ties a stamp to its log.

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$work = Join-Path $repoRoot '.scratch/tlc/check-profile-inputs'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$model = Join-Path $work 'model'
New-Item -ItemType Directory -Force -Path $model | Out-Null
$source = Join-Path $repoRoot 'crates/canopy/spec'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$ordinary = Join-Path $PSScriptRoot 'run-tlc.ps1'
$resumable = Join-Path $PSScriptRoot 'run-tlc-resumable.ps1'
$summarizer = Join-Path $PSScriptRoot 'tlc-profile-summary.ps1'
. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')

function Assert([bool]$condition, [string]$message) {
    if (-not $condition) { throw "ASSERTION FAILED: $message" }
}

function Read-Log([string]$path) { return [IO.File]::ReadAllText($path) }

Get-ChildItem -LiteralPath $source -File -Filter '*.tla' | Copy-Item -Destination $model -Force
$raw = Join-Path $model 'SharedPublication.tla'
$rawText = Read-Log $raw
$old = 'SpExistingNextCore /\ UNCHANGED ingest /\ UNCHANGED blobDamage'
Assert ($rawText.Contains($old)) 'alternate raw action was not found'
[IO.File]::WriteAllText($raw, $rawText.Replace($old, "$old /\ TRUE"), $utf8)
$rawHash = (Get-FileHash -LiteralPath $raw -Algorithm SHA256).Hash

$baseConfig = Join-Path $source 'SharedPublicationCheck-FaultFree-OneClient-Transactions.cfg'
$ordinaryName = 'AlternateProfileRun'
$resumableName = 'AlternateProfileResume'
foreach ($name in @($ordinaryName, $resumableName)) {
    Copy-Item -LiteralPath $baseConfig -Destination (Join-Path $model "$name.cfg") -Force
}
$spec = Join-Path $model 'SharedPublicationCheck.tla'

& pwsh -NoProfile -File $ordinary -Spec $spec -Config (Join-Path $model "$ordinaryName.cfg") `
    -Workers 1 -HeapGB 4 -Profile -ProfileInstruments sampling -ProfileEvery 777 `
    -TimeLimitMinutes 1 *> $null
Assert ($LASTEXITCODE -eq 0) "ordinary alternate profile exited $LASTEXITCODE"
$ordinaryDir = Join-Path $repoRoot ".scratch/tlc/profile/$ordinaryName"
$ordinaryLog = Join-Path $repoRoot ".scratch/tlc/$ordinaryName.out"
$ordinaryStamp = Join-Path $ordinaryDir 'stamp.json'
$stamp = Get-Content -LiteralPath $ordinaryStamp -Raw | ConvertFrom-Json
$ordinaryId = Get-TlcLogRunId (Read-Log $ordinaryLog)
Assert ($ordinaryId -and $stamp.runId -eq $ordinaryId) 'ordinary stamp is not tied to the log run'
Assert ($stamp.spec -like '*check-profile-inputs/model/SharedPublicationCheck.tla') 'ordinary stamp did not record the requested model'
Assert ((Get-FileHash -LiteralPath (Join-Path $ordinaryDir 'SharedPublication.tla') -Algorithm SHA256).Hash -eq $rawHash) 'ordinary profile copied the wrong raw publication model'
Assert ((Read-Log (Join-Path $ordinaryDir 'SharedPublicationCheckSplit.tla')).Contains('/\ UNCHANGED ingest /\ UNCHANGED blobDamage /\ TRUE')) 'ordinary profile did not split the alternate raw action'

$resumeDir = Join-Path $work 'resumable'
& pwsh -NoProfile -File $resumable -Spec $spec -Config (Join-Path $model "$resumableName.cfg") `
    -Workers 1 -HeapGB 4 -Profile -ProfileInstruments sampling -ProfileEvery 777 `
    -OutDir $resumeDir *> $null
Assert ($LASTEXITCODE -eq 0) "resumable alternate profile exited $LASTEXITCODE"
$resumeLog = Join-Path $resumeDir "$resumableName.out"
$resumeManifest = Get-Content -LiteralPath (Join-Path $resumeDir "$resumableName.manifest.json") -Raw | ConvertFrom-Json
$resumeStamp = Get-Content -LiteralPath $resumeManifest.stampPath -Raw | ConvertFrom-Json
$resumeId = Get-TlcLogRunId (Read-Log $resumeLog)
Assert ($resumeId -and $resumeStamp.runId -eq $resumeId -and $resumeManifest.runId -eq $resumeId) 'resumable stamp and manifest are not tied to the log run'
Assert ($resumeManifest.spec -like '*check-profile-inputs/model/SharedPublicationCheck.tla') 'resumable manifest did not record the requested model'
Assert ((Get-FileHash -LiteralPath (Join-Path (Split-Path -Parent $resumeManifest.effectiveSpecPath) 'SharedPublication.tla') -Algorithm SHA256).Hash -eq $rawHash) 'resumable profile copied the wrong raw publication model'
Assert ((Read-Log (Join-Path (Split-Path -Parent $resumeManifest.effectiveSpecPath) 'SharedPublicationCheckSplit.tla')).Contains('/\ UNCHANGED ingest /\ UNCHANGED blobDamage /\ TRUE')) 'resumable profile did not split the alternate raw action'

function Summarize([string]$log, [string]$stampPath, [string]$name) {
    $summary = Join-Path $work "$name-summary.md"
    & pwsh -NoProfile -File $summarizer -InputPath $log -StampPath $stampPath -OutputPath $summary `
        -SamplesPath (Join-Path $work "$name-samples.txt") *> $null
    Assert ($LASTEXITCODE -eq 0) "summary failed for $name"
    return Read-Log $summary
}

$summary = Summarize $ordinaryLog $ordinaryStamp 'ordinary-profile'
Assert ($summary.Contains("- Model fingerprint: ``$($stamp.modelFingerprint)``")) 'matching ordinary stamp was ignored'
$summary = Summarize $resumeLog $resumeManifest.stampPath 'resumable-profile'
Assert ($summary.Contains("- Model fingerprint: ``$($resumeStamp.modelFingerprint)``")) 'matching resumable stamp was ignored'
$defaultSummary = Join-Path $work 'default-summary.md'
& pwsh -NoProfile -File $summarizer -InputPath $resumeLog -OutputPath $defaultSummary `
    -SamplesPath (Join-Path $work 'default-samples.txt') *> $null
Assert ($LASTEXITCODE -eq 0 -and (Read-Log $defaultSummary).Contains("- Model fingerprint: ``$($resumeStamp.modelFingerprint)``")) 'adjacent resumable stamp was not discovered'

& pwsh -NoProfile -File $ordinary -Spec $spec -Config (Join-Path $model "$ordinaryName.cfg") `
    -Workers 1 -HeapGB 4 -TimeLimitMinutes 1 *> $null
Assert ($LASTEXITCODE -eq 0) "ordinary non-profile rerun exited $LASTEXITCODE"
$ordinaryNewId = Get-TlcLogRunId (Read-Log $ordinaryLog)
Assert ($ordinaryNewId -and $ordinaryNewId -ne $ordinaryId) 'ordinary fresh run reused its identity'
$summary = Summarize $ordinaryLog $ordinaryStamp 'ordinary-stale'
Assert ($summary.Contains('_ignored: the stamp has no matching run identifier in this log_')) 'ordinary stale stamp was not identified'
Assert (-not $summary.Contains("- Model fingerprint: ``$($stamp.modelFingerprint)``")) 'ordinary stale stamp was attributed to a non-profile run'
Assert ($summary.Contains('- Sample interval: 10000 distinct states')) 'ordinary stale stamp supplied its old sample interval'

& pwsh -NoProfile -File $resumable -Spec $spec -Config (Join-Path $model "$resumableName.cfg") `
    -Workers 1 -HeapGB 4 -OutDir $resumeDir *> $null
Assert ($LASTEXITCODE -eq 0) "resumable non-profile rerun exited $LASTEXITCODE"
$resumeNewId = Get-TlcLogRunId (Read-Log $resumeLog)
Assert ($resumeNewId -and $resumeNewId -ne $resumeId) 'resumable fresh run reused its identity'
$summary = Summarize $resumeLog $resumeManifest.stampPath 'resumable-stale'
Assert ($summary.Contains('_ignored: the stamp has no matching run identifier in this log_')) 'resumable stale stamp was not identified'
Assert (-not $summary.Contains("- Model fingerprint: ``$($resumeStamp.modelFingerprint)``")) 'resumable stale stamp was attributed to a non-profile run'

Write-Output 'publication profile input and run-stamp provenance passed'
