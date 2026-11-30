# Copyright (c) Michael Grier.
#
# Check every selected SharedPublicationCheck configuration against its unreduced
# SharedPublication counterpart. Both generated files must promise the same outcome, and
# TLC must produce that same outcome from both models.
#
# An unreduced counterpart whose header carries "Pair closure: boundary." is too large to close
# while the model is revised; without -Closure only its reduced side is checked, and the pair is
# reported as deferred. -Closure runs every unreduced counterpart, for a frozen boundary.
#
# Usage:
#   pwsh tools/check-shared-publication-pairs.ps1 -List
#   pwsh tools/check-shared-publication-pairs.ps1 -Tier item
#   pwsh tools/check-shared-publication-pairs.ps1 -Filter '*Control-NoGuard*' -FailFast
#   pwsh tools/check-shared-publication-pairs.ps1 -Tier all -Closure -ProgressSeconds 15
#   pwsh tools/check-shared-publication-pairs.ps1 -Tier all -Closure -Shard 1 -ShardCount 4 -MachineLabel M1
#   pwsh tools/check-shared-publication-pairs.ps1 -Tier all -Closure -ExpectedModelFingerprint <fingerprint>
#
# Each shard writes its durable, mergeable summary to
# tlc-results/shared-publication-pairs/shard-XX-of-YY.json.

[CmdletBinding()]
param(
    [string[]]$Filter = '*',
    [ValidateSet('item', 'milestone', 'all')]
    [string]$Tier = 'item',
    [switch]$FailFast,
    [switch]$List,
    [switch]$Closure,
    [string]$Workers = 'auto',
    [int]$HeapGB = 0,
    [ValidateRange(1, 3600)]
    [int]$ProgressSeconds = 30,
    [ValidateNotNullOrEmpty()]
    [string]$MachineLabel = '',
    [ValidateRange(1, 64)]
    [int]$ShardCount = 1,
    [ValidateRange(1, 64)]
    [int]$Shard = 1,
    [ValidatePattern('^([0-9a-fA-F]{64})?$')]
    [string]$ExpectedModelFingerprint = '',
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar')
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$pinnedTlcSha256 = 'DF7CEF5D37BCCA879817424C001696E07FD094D68A72690449AF3045FD972469'
$pinnedTlcDownloadUrl = 'https://github.com/tlaplus/tlaplus/releases/download/v1.8.0/tla2tools.jar'
$requiredJdkMajor = 25
$specDir = Join-Path $repoRoot 'crates/canopy/spec'
$checkSpec = Join-Path $specDir 'SharedPublicationCheck.tla'
$rawSpec = Join-Path $specDir 'SharedPublication.tla'
$runTlc = Join-Path $PSScriptRoot 'run-tlc.ps1'
$outDir = Join-Path $repoRoot '.scratch/tlc'
$resultDir = Join-Path $repoRoot 'tlc-results/shared-publication-pairs'

if (-not (Test-Path -LiteralPath $checkSpec) -or -not (Test-Path -LiteralPath $rawSpec)) {
    Write-Error 'SharedPublicationCheck.tla and SharedPublication.tla are both required' -ErrorAction Continue
    exit 2
}
if (-not (Test-Path -LiteralPath $Jar)) {
    Write-Error "tla2tools.jar not found at $Jar" -ErrorAction Continue
    exit 2
}
$jarSha256 = (Get-FileHash -LiteralPath $Jar -Algorithm SHA256).Hash
if ($jarSha256 -ne $pinnedTlcSha256) {
    Write-Error "tla2tools.jar SHA-256 is $jarSha256, expected $pinnedTlcSha256 from $pinnedTlcDownloadUrl" -ErrorAction Continue
    exit 2
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    Write-Error 'java not found on PATH' -ErrorAction Continue
    exit 2
}
$javaVersion = & java -version 2>&1 | Select-Object -First 1
if ($javaVersion -notmatch 'version\s+"(?<major>\d+)') {
    Write-Error "cannot parse Java version from: $javaVersion" -ErrorAction Continue
    exit 2
}
$javaMajor = [int]$Matches.major
if ($javaMajor -ne $requiredJdkMajor) {
    Write-Error "JDK major is $javaMajor, expected $requiredJdkMajor (Microsoft OpenJDK is the pinned distribution)" -ErrorAction Continue
    exit 2
}

if ($Shard -gt $ShardCount) {
    Write-Error "Shard $Shard is outside ShardCount $ShardCount" -ErrorAction Continue
    exit 2
}

$machinePrefix = if ($MachineLabel) { "[$MachineLabel] " } else { '' }

function Get-ModelFingerprint {
    $files = @(
        Get-ChildItem -LiteralPath $specDir -File |
            Where-Object { $_.Extension -in @('.tla', '.cfg') }
        Get-Item -LiteralPath $PSCommandPath, (Join-Path $PSScriptRoot 'run-tlc.ps1'),
            (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
    ) | Sort-Object FullName
    $hash = [Security.Cryptography.SHA256]::Create()
    try {
        foreach ($file in $files) {
            $relative = [IO.Path]::GetRelativePath($repoRoot, $file.FullName).Replace('\', '/')
            $nameBytes = [Text.Encoding]::UTF8.GetBytes("$relative`0")
            $contentBytes = [IO.File]::ReadAllBytes($file.FullName)
            $hash.TransformBlock($nameBytes, 0, $nameBytes.Length, $null, 0) | Out-Null
            $hash.TransformBlock($contentBytes, 0, $contentBytes.Length, $null, 0) | Out-Null
        }
        $hash.TransformFinalBlock([byte[]]@(), 0, 0) | Out-Null
        return [Convert]::ToHexString($hash.Hash).ToLowerInvariant()
    } finally {
        $hash.Dispose()
    }
}

$modelFingerprint = Get-ModelFingerprint
if ($ExpectedModelFingerprint -and $modelFingerprint -ne $ExpectedModelFingerprint.ToLowerInvariant()) {
    Write-Error "model fingerprint is $modelFingerprint, expected $ExpectedModelFingerprint" -ErrorAction Continue
    exit 2
}
Write-Host "${machinePrefix}toolchain: JDK major $javaMajor; TLC 1.8.0 $jarSha256; model $modelFingerprint"

function Get-Header([string]$path) {
    return (Get-Content -LiteralPath $path |
        Where-Object { $_.StartsWith('\*') } |
        ForEach-Object { $_.Substring(2).Trim() }) -join ' '
}

function Get-Tier([string]$path) {
    $header = Get-Header $path
    if ($header -match '\bTier: milestone\b') { return 'milestone' }
    if ($header -match '\bTier: evidence\b') { return 'evidence' }
    return 'item'
}

function Test-BoundaryClosure([string]$path) {
    return (Get-Header $path) -match '\bPair closure: boundary\.'
}

function Get-Expectation([string]$path) {
    $header = Get-Header $path
    if ($header -match 'must report a deadlock') { return 'DEADLOCK' }
    if ($header -match 'must report (\S+) violated') { return $Matches[1] }
    if ($header -match 'every invariant and property holds') { return 'PASS' }
    return $null
}

. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')

function Invoke-TlcWithProgress {
    param(
        [string]$Label,
        [string]$Spec,
        [string]$Config,
        [string]$OutFile,
        [string]$PairNumber,
        [int]$TotalPairs
    )

    $displayLabel = "$Label $([IO.Path]::GetFileNameWithoutExtension($Config))"
    Write-Host "${machinePrefix}[$PairNumber/$TotalPairs] ${displayLabel}: starting"
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $job = Start-Job -ArgumentList $runTlc, $Spec, $Config, $Workers, $HeapGB, $Jar -ScriptBlock {
        param($script, $specPath, $configPath, $workers, $heapGb, $jar)
        & pwsh -NoProfile -File $script -Spec $specPath -Config $configPath `
            -Workers $workers -HeapGB $heapGb -Jar $jar *> $null
        [int]$LASTEXITCODE
    }
    $lastProgress = $null
    try {
        do {
            Start-Sleep -Seconds $ProgressSeconds
            $job = Get-Job -Id $job.Id
            if ($job.State -in @('Completed', 'Failed', 'Stopped')) { break }

            $progress = if (Test-Path -LiteralPath $OutFile) {
                Get-Content -LiteralPath $OutFile -Tail 80 |
                    Where-Object { $_ -match '^(Progress\(|Starting\.\.\.|Computing initial states|Finished computing initial states)' } |
                    Select-Object -Last 1
            } else {
                $null
            }
            if ($progress -and $progress -ne $lastProgress) {
                Write-Host "${machinePrefix}[$PairNumber/$TotalPairs] ${displayLabel}: $progress"
                $lastProgress = $progress
            } else {
                Write-Host ('{0}[{1}/{2}] {3}: still running ({4:mm\:ss} elapsed)' -f
                    $machinePrefix, $PairNumber, $TotalPairs, $displayLabel, $clock.Elapsed)
            }
        } while ($true)
    }
    finally {
        if ($job.State -notin @('Completed', 'Failed', 'Stopped')) {
            Stop-Job $job
        }
        $result = @(Receive-Job $job -Wait)
        Remove-Job $job
    }

    $clock.Stop()
    Write-Host ('{0}[{1}/{2}] {3}: finished in {4:mm\:ss}' -f
        $machinePrefix, $PairNumber, $TotalPairs, $displayLabel, $clock.Elapsed)
    return [int]($result | Select-Object -Last 1)
}

$patterns = @($Filter | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$configs = @(Get-ChildItem -LiteralPath $specDir -File |
    Where-Object { $_.Name -eq 'SharedPublicationCheck.cfg' -or
                   $_.Name.StartsWith('SharedPublicationCheck-') -and $_.Extension -eq '.cfg' } |
    Where-Object {
        $name = $_.BaseName
        @($patterns | Where-Object { $name -like $_ }).Count -gt 0
    } |
    Where-Object { $Tier -eq 'all' -or (Get-Tier $_.FullName) -eq $Tier } |
    Sort-Object Name)

if ($configs.Count -eq 0) {
    Write-Error "no SharedPublicationCheck configuration in tier '$Tier' matches '$($patterns -join ', ')'" -ErrorAction Continue
    exit 2
}

$allPairs = @(foreach ($check in $configs) {
    $rawName = $check.Name -replace '^SharedPublicationCheck', 'SharedPublication'
    $rawPath = Join-Path $specDir $rawName
    if (-not (Test-Path -LiteralPath $rawPath)) {
        Write-Error "missing unreduced counterpart for $($check.Name): $rawName" -ErrorAction Continue
        exit 2
    }
    $expectedCheck = Get-Expectation $check.FullName
    $expectedRaw = Get-Expectation $rawPath
    if (-not $expectedCheck -or -not $expectedRaw) {
        Write-Error "a paired configuration has no outcome in its header: $($check.Name)" -ErrorAction Continue
        exit 2
    }
    [pscustomobject]@{
        Check = $check
        Raw = Get-Item -LiteralPath $rawPath
        ExpectedCheck = $expectedCheck
        ExpectedRaw = $expectedRaw
        Deferred = -not $Closure -and (Test-BoundaryClosure $rawPath)
    }
})

function Get-PairWeight([object]$pair) {
    if (Test-BoundaryClosure $pair.Raw.FullName) { return 100 }
    if ((Get-Tier $pair.Check.FullName) -eq 'milestone') { return 10 }
    return 1
}

$loads = @(0) * $ShardCount
$assignments = @{}
foreach ($pair in @($allPairs | Sort-Object -Property `
        @{ Expression = { Get-PairWeight $_ }; Descending = $true }, `
        @{ Expression = { $_.Check.Name }; Descending = $false })) {
    $target = 0
    for ($candidate = 1; $candidate -lt $ShardCount; $candidate++) {
        if ($loads[$candidate] -lt $loads[$target]) { $target = $candidate }
    }
    $assignments[$pair.Check.Name] = $target + 1
    $loads[$target] += Get-PairWeight $pair
}

$pairs = @($allPairs | Where-Object { $assignments[$_.Check.Name] -eq $Shard })
if ($pairs.Count -eq 0) {
    Write-Error "shard $Shard of $ShardCount contains no matching pairs" -ErrorAction Continue
    exit 2
}

if ($List) {
    foreach ($pair in $pairs) {
        '{0}{1,-9} {2} <=> {3}{4}' -f $machinePrefix, (Get-Tier $pair.Check.FullName),
            $pair.Check.Name, $pair.Raw.Name,
            $(if ($pair.Deferred) { ' (closure deferred)' } else { '' })
    }
    "${machinePrefix}listed: $($pairs.Count) of $($allPairs.Count) pairs (shard $Shard of $ShardCount)"
    exit 0
}

$startedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
$resultPath = Join-Path $resultDir ('shard-{0:D2}-of-{1:D2}.json' -f $Shard, $ShardCount)
$pairResults = [Collections.Generic.List[object]]::new()
$assignedPairs = @($pairs | ForEach-Object {
    [ordered]@{
        check = $_.Check.BaseName
        raw = $_.Raw.BaseName
        tier = Get-Tier $_.Check.FullName
        boundaryClosure = (Test-BoundaryClosure $_.Raw.FullName)
        expectedCheck = $_.ExpectedCheck
        expectedRaw = $_.ExpectedRaw
    }
})

function Write-ShardResult([string]$status) {
    New-Item -ItemType Directory -Force -Path $resultDir | Out-Null
    $record = [ordered]@{
        schemaVersion = 1
        status = $status
        shard = $Shard
        shardCount = $ShardCount
        machineLabel = $MachineLabel
        startedAtUtc = $startedAtUtc
        finishedAtUtc = if ($status -eq 'running') { $null } else { [DateTimeOffset]::UtcNow.ToString('o') }
        tier = $Tier
        closure = [bool]$Closure
        filter = @($Filter)
        totalPairs = $allPairs.Count
        assignedPairs = $assignedPairs
        completedResults = @($pairResults)
        checked = $ran
        mismatched = $mismatched
        deferred = $deferred
        notRun = $pairs.Count - $ran
        modelFingerprint = $modelFingerprint
        tlcSha256 = $jarSha256
        jdkMajor = $javaMajor
    }
    $temporaryPath = "$resultPath.tmp"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($temporaryPath, ($record | ConvertTo-Json -Depth 8) + "`n", $utf8)
    Move-Item -LiteralPath $temporaryPath -Destination $resultPath -Force
}

$mismatched = 0
$ran = 0
$deferred = 0
$notRun = 0
Write-ShardResult 'running'
foreach ($pair in $pairs) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $checkOut = Join-Path $outDir ($pair.Check.BaseName + '.out')
    $rawOut = Join-Path $outDir ($pair.Raw.BaseName + '.out')
    Remove-Item -LiteralPath $checkOut, $rawOut -ErrorAction SilentlyContinue
    $pairNumber = $ran + 1

    Invoke-TlcWithProgress 'reduced' $checkSpec $pair.Check.FullName $checkOut $pairNumber $pairs.Count | Out-Null
    $checkActual = Get-Outcome $checkOut
    if ($pair.Deferred) {
        $rawActual = 'deferred'
        $deferred++
        $matched = $pair.ExpectedCheck -eq $pair.ExpectedRaw -and $checkActual -eq $pair.ExpectedCheck
    } else {
        Invoke-TlcWithProgress 'raw' $rawSpec $pair.Raw.FullName $rawOut $pairNumber $pairs.Count | Out-Null
        $rawActual = Get-Outcome $rawOut
        $matched = $pair.ExpectedCheck -eq $pair.ExpectedRaw -and
                   $checkActual -eq $pair.ExpectedCheck -and
                   $rawActual -eq $pair.ExpectedRaw -and
                   $checkActual -eq $rawActual
    }
    if (-not $matched) { $mismatched++ }
    $ran++
    $pairResults.Add([ordered]@{
        pairNumber = $pairNumber
        check = $pair.Check.BaseName
        raw = $pair.Raw.BaseName
        expectedCheck = $pair.ExpectedCheck
        expectedRaw = $pair.ExpectedRaw
        reducedOutcome = $checkActual
        rawOutcome = $rawActual
        matched = $matched
        elapsedSeconds = [int]$clock.Elapsed.TotalSeconds
    })
    Write-ShardResult 'running'
    '{0}{1} {2,-52} expected {3}; reduced {4}, raw {5} ({6} s)' -f
        $machinePrefix, $(if ($matched) { 'ok      ' } else { 'MISMATCH' }),
        $pair.Check.BaseName, $pair.ExpectedCheck, $checkActual, $rawActual,
        [int]$clock.Elapsed.TotalSeconds
    if (-not $matched -and $FailFast) {
        $notRun = $pairs.Count - $ran
        break
    }
}

Write-ShardResult $(if ($mismatched -gt 0 -or $notRun -gt 0) { 'failed' } else { 'passed' })
"${machinePrefix}result: $resultPath"
"${machinePrefix}checked: $ran, mismatched: $mismatched, unreduced closure deferred: $deferred"
if ($notRun -gt 0) { "${machinePrefix}stopped at the first mismatch: $notRun pair(s) not run" }
if ($mismatched -gt 0) { exit 1 }
exit 0
