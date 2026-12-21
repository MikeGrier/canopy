# Copyright (c) Michael Grier.
#
# Summarize TLC progress, action coverage and observational samples. Incomplete logs are valid:
# a stopped run's summary reports how far it got.
#
# Usage:
#   pwsh tools/tlc-profile-summary.ps1 -InputPath .scratch/tlc/<config>.out -ProfileEvery 10000
#   pwsh tools/tlc-profile-summary.ps1 -InputPath .scratch/tlc/<config>.out `
#       -OutputPath tlc-results/profiles/<config>.md
#
# The summary carries the run's stamp -- model fingerprint, TLC and JDK -- which run-tlc.ps1
# -Profile writes beside the generated profile module when the run starts. It keeps one progress
# row per search depth and only the latest complete coverage report, so a multi-day log
# summarizes to a file of bounded size. The samples go to a separate file that stays under
# .scratch/. A stamp without the log's run identifier is ignored, not attributed to that log.
# The adjacent stamp is preferred; use -StampPath when summarizing a log copied elsewhere.

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$InputPath,
    [int]$ProfileEvery = 0,
    [string]$OutputPath,
    [string]$SamplesPath,
    [string]$StampPath
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $InputPath)) { throw "profile output not found: $InputPath" }
if ($ProfileEvery -lt 0) { throw "-ProfileEvery must be non-negative: $ProfileEvery" }

. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')

$repoRoot = Split-Path -Parent $PSScriptRoot
$inputFull = (Resolve-Path -LiteralPath $InputPath).Path
$name = [IO.Path]::GetFileNameWithoutExtension($inputFull)
$profileDir = Join-Path $repoRoot '.scratch\tlc\profiles'
New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
if (-not $OutputPath) { $OutputPath = Join-Path $profileDir "$name-summary.md" }
if (-not $SamplesPath) { $SamplesPath = Join-Path $profileDir "$name-samples.txt" }
if (-not $StampPath) {
    $adjacentStamp = Get-TlcProfileStampPath (Split-Path -Parent $inputFull) $name
    $StampPath = if (Test-Path -LiteralPath $adjacentStamp) { $adjacentStamp }
                 else { Get-TlcProfileStampPath (Join-Path $repoRoot '.scratch\tlc') $name }
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent ([IO.Path]::GetFullPath($OutputPath))) | Out-Null

# Shared access, so a run still writing its log can be summarized.
$stream = [IO.FileStream]::new($inputFull, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
try {
    $reader = [IO.StreamReader]::new($stream)
    $text = $reader.ReadToEnd() -replace "`r`n", "`n"
} finally {
    $stream.Dispose()
}
$lines = $text -split "`n"
$runId = Get-TlcLogRunId $text
$stamp = $null
$stampStatus = '_none found; the run was not started by run-tlc.ps1 -Profile_'
if (Test-Path -LiteralPath $StampPath) {
    $candidate = Get-Content -LiteralPath $StampPath -Raw | ConvertFrom-Json
    if ($runId -and $candidate.PSObject.Properties['runId'] -and $candidate.runId -eq $runId) {
        $stamp = $candidate
    } else {
        $stampStatus = '_ignored: the stamp has no matching run identifier in this log_'
    }
}
if ($ProfileEvery -eq 0) {
    $ProfileEvery = if ($stamp -and $stamp.profileEvery) { [int]$stamp.profileEvery } else { 10000 }
}

# One row per search depth: the last progress line TLC printed at that depth.
$progressPattern = '^Progress\((?<depth>\d+)\) at (?<time>[^:]+:\d\d:\d\d): (?<generated>[\d,]+) states generated(?: \((?<rate>[\d,]+) s/min\))?, (?<distinct>[\d,]+) distinct states found(?: \([^)]+\))?, (?<queue>[\d,]+) states left on queue\.$'
$byDepth = [ordered]@{}
foreach ($line in $lines) {
    $m = [regex]::Match($line, $progressPattern)
    if ($m.Success) { $byDepth[$m.Groups['depth'].Value] = $m }
}

# A sample is its "TLC_PROFILE_SAMPLE" line and the indented lines TLC continues it with.
# Keep strictly one sample per distinct count (two workers can observe the same multiple of K).
$samples = [Collections.Generic.List[string]]::new()
$seenDistinct = [Collections.Generic.HashSet[long]]::new()
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -notmatch '^<< "TLC_PROFILE_SAMPLE",') { continue }
    $block = [Collections.Generic.List[string]]::new()
    $block.Add($lines[$i])
    while ($i + 1 -lt $lines.Count -and $lines[$i + 1] -match '^\s+\S') {
        $i++
        $block.Add($lines[$i])
    }
    $joined = $block -join "`n"
    if ($joined -match '^<< "TLC_PROFILE_SAMPLE",\s*(?<distinct>\d+),') {
        if ($seenDistinct.Add([long]$Matches.distinct)) {
            $samples.Add($joined)
        }
    } else {
        $samples.Add($joined)
    }
}

# The latest coverage report TLC finished printing; a report cut off by a stop is skipped.
$coverage = @()
$coverageAt = ''
$reportStart = -1
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^The coverage statistics at (?<at>\S+ \S+)') {
        $reportStart = $i
        $pendingAt = $Matches.at
    } elseif ($lines[$i] -match '^End of statistics\b' -and $reportStart -ge 0) {
        $coverage = @(
            $lines[($reportStart + 1)..($i - 1)] | ForEach-Object {
                $m = [regex]::Match($_, '^<(?<action>\S+) line \d+, col \d+ to line \d+, col \d+ of module (?<module>\S+)>: (?<distinct>\d+):(?<generated>\d+)$')
                if ($m.Success) {
                    [pscustomobject]@{
                        Action = $m.Groups['action'].Value
                        Module = $m.Groups['module'].Value
                        Distinct = [long]$m.Groups['distinct'].Value
                        Generated = [long]$m.Groups['generated'].Value
                    }
                }
            }
        )
        $coverageAt = $pendingAt
        $reportStart = -1
    }
}

$outcome = if ($text -match '(?m)^Finished in ') { Get-Outcome $inputFull } else { 'OTHER' }
$complete = $outcome -notin @('OTHER', 'NO-OUTPUT')
$finalMatches = [regex]::Matches($text, '(?m)^(?<generated>[\d,]+) states generated, (?<distinct>[\d,]+) distinct states found, (?<queue>[\d,]+) states left on queue\.$')
$final = if ($finalMatches.Count -gt 0) { $finalMatches[$finalMatches.Count - 1] } else { [regex]::Match('', 'a^') }
$searchDepthMatches = [regex]::Matches($text, '(?m)^The depth of the complete state graph search is (?<depth>\d+)\.$')
$searchDepth = if ($searchDepthMatches.Count -gt 0) { $searchDepthMatches[$searchDepthMatches.Count - 1] } else { [regex]::Match('', 'a^') }
$started = [regex]::Match($text, '(?m)^Starting\.\.\. \((?<at>[^)]+)\)$')
$finishedMatches = [regex]::Matches($text, '(?m)^Finished in (?<took>.+?) at \((?<at>[^)]+)\)$')
$finished = if ($finishedMatches.Count -gt 0) { $finishedMatches[$finishedMatches.Count - 1] } else { [regex]::Match('', 'a^') }
$runLine = [regex]::Match($text, '(?m)^Running breadth-first search Model-Checking with (?<rest>.*)$')

$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($SamplesPath, (($samples -join "`n") + $(if ($samples.Count) { "`n" })), $utf8)

function Get-RepoPath([string]$path) {
    $full = [IO.Path]::GetFullPath($path)
    $relative = [IO.Path]::GetRelativePath($repoRoot, $full)
    if ($relative.StartsWith('..')) { return $full }
    return $relative.Replace('\', '/')
}

$summary = [Collections.Generic.List[string]]::new()
$summary.Add("# TLC profile summary -- $name")
$summary.Add('')
if ($stamp) {
    $summary.Add("- Configuration: ``$($stamp.config)``")
    $summary.Add("- Specification: ``$($stamp.spec)``")
    $summary.Add("- Model fingerprint: ``$($stamp.modelFingerprint)``")
    $summary.Add("- TLC: 1.8.0, ``tla2tools.jar`` SHA-256 ``$($stamp.tlcSha256)``")
    $summary.Add("- JDK: major $($stamp.jdkMajor) (``$($stamp.jdkVersion)``)")
    $summary.Add("- Workers: $($stamp.workers); heap: $(if ($stamp.heapGB) { "$($stamp.heapGB) GB" } else { 'JVM default' }); depth bound: $(if ($stamp.depth) { $stamp.depth } else { 'none' })")
    $summary.Add("- Instruments: $($stamp.instruments); coverage every $($stamp.coverageMinutes) min")
    $startedAt = if ($stamp.startedAtUtc -is [datetime]) {
        $stamp.startedAtUtc.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    } else { $stamp.startedAtUtc }
    $summary.Add("- Started (UTC): $startedAt")
    if ($stamp.PSObject.Properties.Name -contains 'resumes' -and @($stamp.resumes).Count -gt 0) {
        $summary.Add("- Resumes: $(@($stamp.resumes).Count)")
    }
} else {
    $summary.Add("- Stamp: $stampStatus")
}
$summary.Add("- Source log: ``$(Get-RepoPath $inputFull)``")
$summary.Add("- Sample interval: $ProfileEvery distinct states")
$summary.Add("- Samples: $($samples.Count), kept outside the repository at ``$(Get-RepoPath $SamplesPath)``")
if ($runLine.Success) { $summary.Add("- TLC: $($runLine.Groups['rest'].Value)") }
if ($started.Success) { $summary.Add("- TLC started: $($started.Groups['at'].Value)") }
$summary.Add('')
$summary.Add('## Outcome')
$summary.Add('')
if ($complete) {
    $summary.Add("- Run complete: yes; outcome ``$outcome``")
} else {
    $summary.Add('- Run complete: no (stopped or still running; partial log)')
}
if ($final.Success) {
    $summary.Add("- States: $($final.Groups['distinct'].Value) distinct, $($final.Groups['generated'].Value) generated, $($final.Groups['queue'].Value) left on queue")
} elseif ($byDepth.Count) {
    $last = @($byDepth.Values)[-1]
    $summary.Add("- Last progress: depth $($last.Groups['depth'].Value), $($last.Groups['distinct'].Value) distinct, $($last.Groups['generated'].Value) generated, $($last.Groups['queue'].Value) on queue at $($last.Groups['time'].Value)")
}
if ($searchDepth.Success) { $summary.Add("- Search depth: $($searchDepth.Groups['depth'].Value)") }
if ($finished.Success) { $summary.Add("- Finished: $($finished.Groups['at'].Value), after $($finished.Groups['took'].Value)") }
$summary.Add('')
$summary.Add('## Progress by depth')
$summary.Add('')
$summary.Add('The last progress line TLC printed at each depth.')
$summary.Add('')
$summary.Add('| Depth | Distinct | Queue | Generated | Generated/min | Time |')
$summary.Add('|---:|---:|---:|---:|---:|---|')
foreach ($item in $byDepth.Values) {
    $summary.Add(('| {0} | {1} | {2} | {3} | {4} | {5} |' -f
        $item.Groups['depth'].Value, $item.Groups['distinct'].Value, $item.Groups['queue'].Value,
        $item.Groups['generated'].Value, $item.Groups['rate'].Value, $item.Groups['time'].Value))
}
$summary.Add('')
$summary.Add('## Latest coverage')
$summary.Add('')
if ($coverage.Count -eq 0) {
    $summary.Add('_No complete coverage report found._')
} else {
    $summary.Add("Reported at $coverageAt, ordered by distinct states.")
    $summary.Add('')
    $summary.Add('| Action | Distinct | Generated |')
    $summary.Add('|---|---:|---:|')
    foreach ($row in ($coverage | Sort-Object -Property @{ Expression = 'Distinct'; Descending = $true }, Action)) {
        $summary.Add(('| `{0}` | {1:N0} | {2:N0} |' -f $row.Action, $row.Distinct, $row.Generated))
    }
}
[IO.File]::WriteAllText($OutputPath, (($summary -join "`n") + "`n"), $utf8)
Write-Host "Profile summary: $OutputPath"
Write-Host "Profile samples: $SamplesPath"
