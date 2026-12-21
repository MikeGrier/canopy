# Copyright (c) Michael Grier.
# Verify TLC completion durations and that stamps are discovered beside their own log.

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$summarizer = Join-Path $PSScriptRoot 'tlc-profile-summary.ps1'
$work = Join-Path $repoRoot '.scratch/tlc/check-profile-summary'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$stamp = Join-Path $work 'no-stamp.json'
$cases = @(
    @{ Name = 'seconds'; Finishes = @('01s'); Expected = '01s' },
    @{ Name = 'minutes'; Finishes = @('01min 58s'); Expected = '01min 58s' },
    @{ Name = 'hours'; Finishes = @('06h 15min'); Expected = '06h 15min' },
    @{ Name = 'hours-seconds'; Finishes = @('01h 02min 03s'); Expected = '01h 02min 03s' },
    @{ Name = 'latest'; Finishes = @('01s', '02min 03s'); Expected = '02min 03s' },
    @{ Name = 'incomplete'; Finishes = @(); Expected = '' }
)

foreach ($case in $cases) {
    $inputPath = Join-Path $work "$($case.Name).out"
    $outputPath = Join-Path $work "$($case.Name).md"
    $samplesPath = Join-Path $work "$($case.Name)-samples.txt"
    $lines = @('Starting... (2026-12-20 10:00:00)')
    foreach ($finish in $case.Finishes) {
        $lines += "Finished in $finish at (2026-12-20 11:00:00)"
    }
    if ($case.Finishes.Count -gt 0) {
        $lines += 'Model checking completed. No error has been found.'
    }
    [IO.File]::WriteAllText($inputPath, ($lines -join "`n") + "`n", $utf8)
    & pwsh -NoProfile -File $summarizer -InputPath $inputPath -OutputPath $outputPath `
        -SamplesPath $samplesPath -StampPath $stamp *> $null
    if ($LASTEXITCODE -ne 0) { throw "Summarizer failed for $($case.Name): $LASTEXITCODE" }
    $summary = [IO.File]::ReadAllText($outputPath)
    if ($case.Expected) {
        $expectedLine = "- Finished: 2026-12-20 11:00:00, after $($case.Expected)"
        if (-not ($summary -split "`n").Contains($expectedLine)) { throw "Missing completion for $($case.Name): $expectedLine" }
        if (-not $summary.Contains('- Run complete: yes; outcome `PASS`')) { throw "Completed log was not recognized: $($case.Name)" }
        if ($case.Finishes.Count -gt 1 -and $summary.Contains('- Finished: 2026-12-20 11:00:00, after 01s')) { throw 'Summary retained an earlier completion' }
    } elseif ($summary.Contains('- Finished:') -or -not $summary.Contains('- Run complete: no')) {
        throw 'Incomplete log reported a completion'
    }
}

function Check-Stamp([string]$name, [string[]]$logLines, [string]$stampId, [bool]$matches) {
    $inputPath = Join-Path $work "$name.out"
    $outputPath = Join-Path $work "$name.md"
    $stampPath = Join-Path $work "$name-stamp.json"
    [IO.File]::WriteAllText($inputPath, ($logLines -join "`n") + "`n", $utf8)
    $stamp = [ordered]@{
        runId = $stampId; config = 'fixture.cfg'; spec = 'fixture.tla'
        modelFingerprint = 'fixture-fingerprint'; profileEvery = 777
    }
    [IO.File]::WriteAllText($stampPath, ($stamp | ConvertTo-Json) + "`n", $utf8)
    & pwsh -NoProfile -File $summarizer -InputPath $inputPath -OutputPath $outputPath `
        -SamplesPath (Join-Path $work "$name-samples.txt") -StampPath $stampPath *> $null
    if ($LASTEXITCODE -ne 0) { throw "Summarizer failed for $name" }
    $summary = [IO.File]::ReadAllText($outputPath)
    if ($matches) {
        if (-not $summary.Contains('fixture-fingerprint') -or -not $summary.Contains('Sample interval: 777')) { throw "Matching stamp was ignored: $name" }
    } elseif ($summary.Contains('fixture-fingerprint') -or $summary.Contains('Sample interval: 777') -or
              -not $summary.Contains('_ignored: the stamp has no matching run identifier in this log_')) {
        throw "Mismatched stamp was accepted: $name"
    }
}

Check-Stamp 'matching-stamp' @('run-tlc: run current', 'Model checking completed. No error has been found.') 'current' $true
Check-Stamp 'wrong-stamp' @('run-tlc: run current', 'Model checking completed. No error has been found.') 'previous' $false
Check-Stamp 'old-log' @('Model checking completed. No error has been found.') 'previous' $false
Check-Stamp 'multiple-run-ids' @('run-tlc: run one', 'run-tlc: run two') 'one' $false
Check-Stamp 'repeated-run-id' @('run-tlc: run current', 'run-tlc: run current') 'current' $true

$stampDir = Join-Path $work 'profile/stamp-owner'
$otherDir = Join-Path $work 'elsewhere'
New-Item -ItemType Directory -Force -Path $stampDir, $otherDir | Out-Null
$ownedLog = Join-Path $work 'stamp-owner.out'
$copiedLog = Join-Path $otherDir 'stamp-owner.out'
$ownedStamp = Join-Path $stampDir 'stamp.json'
$ownedSummary = Join-Path $work 'stamp-owner.md'
$ownedSamples = Join-Path $work 'stamp-owner-samples.txt'
$copiedSummary = Join-Path $work 'copied-summary.md'
$copiedSamples = Join-Path $work 'copied-samples.txt'
$log = "run-tlc: run stamp-owner`nStarting... (2026-12-20 10:00:00)`n"
[IO.File]::WriteAllText($ownedLog, $log, $utf8)
[IO.File]::WriteAllText($copiedLog, $log, $utf8)
$stampData = [ordered]@{
    runId = 'stamp-owner'; config = 'stamp-owner.cfg'; spec = 'stamp-owner.tla'; modelFingerprint = 'owned-fingerprint'
    tlcSha256 = 'owned-tlc'; jdkMajor = 25; jdkVersion = 'owned-jdk'; workers = '2'; heapGB = 4
    depth = 7; instruments = 'sampling'; profileEvery = 37; coverageMinutes = 2
    startedAtUtc = '2026-12-20T10:00:00Z'
}
[IO.File]::WriteAllText($ownedStamp, ($stampData | ConvertTo-Json) + "`n", $utf8)

& pwsh -NoProfile -File $summarizer -InputPath $ownedLog -OutputPath $ownedSummary -SamplesPath $ownedSamples *> $null
if ($LASTEXITCODE -ne 0) { throw "Summarizer failed for the owned log: $LASTEXITCODE" }
$summary = [IO.File]::ReadAllText($ownedSummary)
if (-not $summary.Contains('owned-fingerprint') -or -not $summary.Contains('owned-jdk') -or -not $summary.Contains('depth bound: 7') -or -not $summary.Contains('Sample interval: 37')) { throw 'The adjacent stamp was not used' }

& pwsh -NoProfile -File $summarizer -InputPath $copiedLog -OutputPath $copiedSummary -SamplesPath $copiedSamples *> $null
if ($LASTEXITCODE -ne 0) { throw "Summarizer failed for the copied log: $LASTEXITCODE" }
$summary = [IO.File]::ReadAllText($copiedSummary)
if (-not $summary.Contains('Stamp: _none found') -or $summary.Contains('owned-fingerprint') -or -not $summary.Contains('Sample interval: 10000')) { throw 'A stamp was inferred from a copied log name' }

& pwsh -NoProfile -File $summarizer -InputPath $copiedLog -OutputPath $copiedSummary -SamplesPath $copiedSamples -StampPath $ownedStamp *> $null
if ($LASTEXITCODE -ne 0) { throw "Summarizer failed with an explicit stamp: $LASTEXITCODE" }
$summary = [IO.File]::ReadAllText($copiedSummary)
if (-not $summary.Contains('owned-fingerprint') -or -not $summary.Contains('Sample interval: 37')) { throw 'An explicit stamp for a copied log was not used' }

Write-Output 'TLC profile completion duration and stamp lookup checks passed'
