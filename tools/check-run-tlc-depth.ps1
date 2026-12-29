# Copyright (c) Michael Grier.
#
# tools/check-run-tlc-depth.ps1 -- check tools/run-tlc.ps1's bounded runs: -Depth, -TimeLimitMinutes
# and -Simulate.
#
# Usage:
#   pwsh tools/check-run-tlc-depth.ps1
#   pwsh tools/check-run-tlc-depth.ps1 -SkipProfile
#
# A toy spec under .scratch/depth-check walks a 41 x 41 grid from (0, 0), one coordinate up by one
# per step, so the states within depth N are exactly the N * (N + 1) / 2 points with x + y < N and
# every count below is known in closed form. The checks: a bounded run stops at depth N with that
# count; an unbounded run closes the grid; the configuration's own constraint still applies; the
# states at the bound are not deadlocks, while the grid's real corner deadlock is still found
# unbounded; an invariant first violated at depth N is found at -Depth N - 1, since TLC checks
# invariants on every successor it generates, those the bound discards included, and not at
# -Depth N - 2; an action property is checked; a liveness property is refused; a module that would
# replace the bound is refused; and nothing is written beside the spec. A breadth-first run of a
# larger grid stopped at its time limit exits 3 and is read as STOPPED, never as a pass; a simulation
# finds a violation deeper than any breadth-first bound here reaches, and one with none to find is
# stopped the same way; and a simulation without a time limit, with a liveness property, or -Seed
# without -Simulate is refused. Unless -SkipProfile, a -Profile run of a
# SharedPublicationCheck configuration stops at the bound too and stamps it; fresh ordinary and
# timed runs cannot inherit that stamp. Both runners also profile and fingerprint an alternate model directory.
# Exit code is 0 when
# every check holds, 1 when any does not, and 2 when java or tla2tools.jar cannot be found.

[CmdletBinding()]
param(
    [switch]$SkipProfile,
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar')
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$tool = Join-Path $PSScriptRoot 'run-tlc.ps1'
. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')

if (-not (Test-Path -LiteralPath $Jar)) {
    Write-Error "tla2tools.jar not found at $Jar; see .github/instructions/tla.instructions.md" -ErrorAction Continue
    exit 2
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    Write-Error 'java not found on PATH; see .github/instructions/tla.instructions.md' -ErrorAction Continue
    exit 2
}

$report = New-Object System.Collections.Generic.List[string]
$failures = 0
function Check([string]$what, [bool]$holds, [string]$detail = '') {
    if (-not $holds) { $script:failures++ }
    $report.Add(('{0} {1}{2}' -f $(if ($holds) { 'ok  ' } else { 'FAIL' }), $what, $(if (-not $holds -and $detail) { " -- $detail" } else { '' })))
}

$dir = Join-Path $repoRoot '.scratch/depth-check'
Remove-Item -Recurse -Force $dir -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Write-Text([string]$path, [string[]]$lines) {
    [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"), $utf8)
}

Write-Text (Join-Path $dir 'DepthGrid.tla') @(
    '---- MODULE DepthGrid ----'
    'EXTENDS Naturals'
    'CONSTANT Max'
    'VARIABLES x, y'
    'vars == <<x, y>>'
    'Init == x = 0 /\ y = 0'
    'Next == \/ x < Max /\ x'' = x + 1 /\ y'' = y'
    '        \/ y < Max /\ y'' = y + 1 /\ x'' = x'
    'Spec == Init /\ [][Next]_vars'
    'LiveSpec == Spec /\ WF_vars(Next)'
    'XAtMostTen == x <= 10'
    'XBelowThirty == x < 30'
    'SumBelowSeventy == x + y < 70'
    'YNeverDecreases == [][y'' >= y]_vars'
    'ReachesTheCorner == <>(x = Max /\ y = Max)'
    '===='
)
$configs = [ordered]@{
    'DepthGrid-Plain'      = @('SPECIFICATION Spec', 'CHECK_DEADLOCK FALSE')
    'DepthGrid-Constraint' = @('SPECIFICATION Spec', 'CONSTRAINT XAtMostTen', 'CHECK_DEADLOCK FALSE')
    'DepthGrid-Deadlock'   = @('SPECIFICATION Spec')
    'DepthGrid-Invariant'  = @('SPECIFICATION Spec', 'INVARIANT XBelowThirty', 'CHECK_DEADLOCK FALSE')
    'DepthGrid-Action'     = @('SPECIFICATION Spec', 'PROPERTY YNeverDecreases', 'CHECK_DEADLOCK FALSE')
    'DepthGrid-Liveness'   = @('SPECIFICATION LiveSpec', 'PROPERTY ReachesTheCorner', 'CHECK_DEADLOCK FALSE')
    'DepthGrid-Deep'       = @('SPECIFICATION Spec', 'INVARIANT SumBelowSeventy', 'CHECK_DEADLOCK FALSE')
}
foreach ($name in $configs.Keys) {
    Write-Text (Join-Path $dir "$name.cfg") (@('CONSTANT Max = 40') + $configs[$name])
}
# Large enough that a breadth-first run is still going when a few seconds' limit stops it.
Write-Text (Join-Path $dir 'DepthGrid-Large.cfg') @('CONSTANT Max = 5000', 'SPECIFICATION Spec', 'CHECK_DEADLOCK FALSE')
$spec = Join-Path $dir 'DepthGrid.tla'
$before = @(Get-ChildItem -LiteralPath $dir -File | ForEach-Object { "$($_.Name) $((Get-FileHash -LiteralPath $_.FullName).Hash)" })

# One run-tlc.ps1 run as a child process: its exit code, its last line, and what its log says.
function Run-Tlc([string]$config, [string[]]$extra = @()) {
    $lines = @(& pwsh -NoProfile -File $tool -Spec $spec -Config (Join-Path $dir "$config.cfg") -Workers 2 @extra 2>&1 |
        ForEach-Object { "$_" })
    $exit = $LASTEXITCODE
    $out = Join-Path $repoRoot ".scratch/tlc/$config.out"
    $depth = $null
    $found = Select-String -LiteralPath $out -Pattern 'depth of the complete state graph search is (\d+)' -ErrorAction SilentlyContinue |
        Select-Object -Last 1
    if ($found) { $depth = [int]$found.Matches[0].Groups[1].Value }
    $distinct = $null
    $found = Select-String -LiteralPath $out -Pattern '([\d,]+) distinct states found' -ErrorAction SilentlyContinue |
        Select-Object -Last 1
    if ($found) { $distinct = [long]($found.Matches[0].Groups[1].Value -replace ',', '') }
    return [pscustomobject]@{
        Exit = $exit; Text = ($lines -join "`n"); Depth = $depth; Distinct = $distinct
        Outcome = (Get-Outcome $out)
    }
}
function Within([int]$n) { return [long]($n * ($n + 1) / 2) }
function Read-LiveText([string]$path) {
    $stream = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    $reader = [IO.StreamReader]::new($stream)
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

$r = Run-Tlc 'DepthGrid-Plain' @('-Depth', '20')
Check '-Depth 20 stops at depth 20' ($r.Exit -eq 0 -and $r.Depth -eq 20) "exit $($r.Exit), depth $($r.Depth)"
Check '-Depth 20 finds every state within depth 20 and no other' ($r.Distinct -eq (Within 20)) "distinct $($r.Distinct)"
Check 'a bounded pass says it is not a closure' ($r.Text -match 'within depth 20, a bounded run and not a closure')

$r = Run-Tlc 'DepthGrid-Plain' @('-Depth', '1')
Check '-Depth 1 is the initial state alone' ($r.Exit -eq 0 -and $r.Depth -eq 1 -and $r.Distinct -eq 1) "depth $($r.Depth), distinct $($r.Distinct)"

$r = Run-Tlc 'DepthGrid-Plain' @('-Depth', '200')
Check 'a bound past the closure closes it' ($r.Exit -eq 0 -and $r.Depth -eq 81 -and $r.Distinct -eq 1681) "depth $($r.Depth), distinct $($r.Distinct)"

$r = Run-Tlc 'DepthGrid-Plain'
Check 'without -Depth the grid closes' ($r.Exit -eq 0 -and $r.Depth -eq 81 -and $r.Distinct -eq 1681) "depth $($r.Depth), distinct $($r.Distinct)"
Check 'an unbounded pass does not call itself bounded' ($r.Text -notmatch 'bounded run')

$r = Run-Tlc 'DepthGrid-Constraint' @('-Depth', '20')
$expected = 0; foreach ($x in 0..10) { $expected += 20 - $x }
Check "the configuration's own constraint still applies" ($r.Exit -eq 0 -and $r.Distinct -eq $expected) "distinct $($r.Distinct), expected $expected"

$r = Run-Tlc 'DepthGrid-Deadlock' @('-Depth', '20')
Check 'the states at the bound are not deadlocks' ($r.Exit -eq 0 -and $r.Outcome -eq 'PASS') "exit $($r.Exit), $($r.Outcome)"
$r = Run-Tlc 'DepthGrid-Deadlock'
Check "the grid's corner deadlock is found unbounded" ($r.Outcome -eq 'DEADLOCK') $r.Outcome

$r = Run-Tlc 'DepthGrid-Invariant' @('-Depth', '30')
Check 'an invariant first violated at depth 31 is found at -Depth 30, on a successor the bound discards' ($r.Outcome -eq 'XBelowThirty' -and $r.Exit -ne 0) "exit $($r.Exit), $($r.Outcome)"
$r = Run-Tlc 'DepthGrid-Invariant' @('-Depth', '29')
Check 'and is not found at -Depth 29' ($r.Exit -eq 0 -and $r.Outcome -eq 'PASS' -and $r.Distinct -eq (Within 29)) "exit $($r.Exit), $($r.Outcome), distinct $($r.Distinct)"

$r = Run-Tlc 'DepthGrid-Action' @('-Depth', '20')
Check 'an action property is checked within the bound' ($r.Exit -eq 0 -and $r.Outcome -eq 'PASS' -and $r.Distinct -eq (Within 20)) "exit $($r.Exit), $($r.Outcome)"

$r = Run-Tlc 'DepthGrid-Liveness' @('-Depth', '20')
Check 'a liveness property is refused under -Depth: exit 2' ($r.Exit -eq 2 -and $r.Text -match 'cannot check a liveness property') "exit $($r.Exit)"
$r = Run-Tlc 'DepthGrid-Liveness'
Check 'and holds unbounded' ($r.Exit -eq 0 -and $r.Outcome -eq 'PASS') "exit $($r.Exit), $($r.Outcome)"

$r = Run-Tlc 'DepthGrid-Large' @('-TimeLimitMinutes', '0.1')
Check 'a breadth-first run stopped at its time limit exits 3' ($r.Exit -eq 3) "exit $($r.Exit)"
Check 'and is read as STOPPED, not as a pass' ($r.Outcome -eq 'STOPPED' -and $r.Text -match 'stopped at the time limit') $r.Outcome

$liveDir = Join-Path $dir 'live'
New-Item -ItemType Directory -Force -Path $liveDir | Out-Null
$historical = Join-Path $liveDir 'historical.log'
Write-Text $historical @('TLC: stopped at the time limit with no violation reported, not a closure (projection.cfg).')
Check 'the historical outer-tee stop is also read as STOPPED' ((Get-Outcome $historical) -eq 'STOPPED')

$live = Join-Path $liveDir 'live.log'
$liveError = Join-Path $liveDir 'live.err'
$liveArgs = @('-NoProfile', '-File', $tool, '-Spec', $spec, '-Config', (Join-Path $dir 'DepthGrid-Large.cfg'), '-Workers', '1', '-TimeLimitMinutes', '0.15', '-ProgressSeconds', '1')
$process = Start-Process pwsh -ArgumentList $liveArgs -NoNewWindow -PassThru -RedirectStandardOutput $live -RedirectStandardError $liveError
$null = $process.Handle
$liveClock = [Diagnostics.Stopwatch]::StartNew()
$seen = $false
try {
    while (-not $process.WaitForExit(200) -and $liveClock.Elapsed.TotalSeconds -lt 6) {
        if (Test-Path -LiteralPath $live) {
            $text = Read-LiveText $live
            if ($text -match '(?m)^run-tlc: progress elapsed=\d+s remaining=\d+s active=1 completed=0 queued=unknown rate=unknown') {
                $seen = $true
                break
            }
        }
    }
    Check 'a timed run streams its heartbeat before it exits, even without TLC progress' ($seen -and -not $process.HasExited)
    $null = $process.WaitForExit(15000)
    if (-not $process.HasExited) { $process.Kill($true); $process.WaitForExit() }
    $liveText = Read-LiveText $live
    Check 'the start and stop markers are also on stdout' ($process.ExitCode -eq 3 -and $liveText -match '(?m)^run-tlc: started .*time_limit_minutes=0\.15 progress_seconds=1\r?$' -and $liveText -match '(?m)^run-tlc: stopped at the time limit' -and (Get-Outcome $live) -eq 'STOPPED') "exit $($process.ExitCode)"
    Check 'a heartbeat reports the latest TLC phase and checkpoint status' ($liveText -match 'checkpoint=none checkpoint_age=unknown phase=(starting|initial-states|searching)')
    if ($liveText -match '(?m)^Progress\(') {
        Check 'a heartbeat retains the latest native TLC state counts and rate' ($liveText -match 'run-tlc: progress .*queued=[\d,]+ rate=[\d,]+/min generated=[\d,]+ distinct=[\d,]+ depth=\d+ tlc_age=\d+s')
    }
} finally {
    if (-not $process.HasExited) { $process.Kill($true) }
}

$r = Run-Tlc 'DepthGrid-Deep' @('-Simulate', '-Depth', '200', '-TimeLimitMinutes', '1')
Check 'a simulation finds a violation at depth 71 or deeper' ($r.Exit -ne 0 -and $r.Outcome -eq 'SumBelowSeventy') "exit $($r.Exit), $($r.Outcome)"
$r = Run-Tlc 'DepthGrid-Plain' @('-Simulate', '-Depth', '200', '-TimeLimitMinutes', '0.1', '-Seed', '1')
Check 'a simulation with nothing to find is stopped at its limit: exit 3, STOPPED' ($r.Exit -eq 3 -and $r.Outcome -eq 'STOPPED') "exit $($r.Exit), $($r.Outcome)"
$r = Run-Tlc 'DepthGrid-Plain' @('-Simulate')
Check 'a simulation without a time limit is refused: exit 2' ($r.Exit -eq 2) "exit $($r.Exit)"
$r = Run-Tlc 'DepthGrid-Liveness' @('-Simulate', '-TimeLimitMinutes', '0.1')
Check 'a simulation of a liveness property is refused: exit 2' ($r.Exit -eq 2 -and $r.Text -match 'cannot check a liveness property') "exit $($r.Exit)"
$r = Run-Tlc 'DepthGrid-Plain' @('-Seed', '1')
Check '-Seed without -Simulate is refused: exit 2' ($r.Exit -eq 2) "exit $($r.Exit)"

$after = @(Get-ChildItem -LiteralPath $dir -File | ForEach-Object { "$($_.Name) $((Get-FileHash -LiteralPath $_.FullName).Hash)" })
Check 'nothing is written beside the spec' ((Compare-Object $before $after) -eq $null)

$shadowDir = Join-Path $dir 'shadow'
New-Item -ItemType Directory -Force -Path $shadowDir | Out-Null
Copy-Item -LiteralPath $spec, (Join-Path $dir 'DepthGrid-Plain.cfg') -Destination $shadowDir
Write-Text (Join-Path $shadowDir 'TlcDepthBound.tla') @('---- MODULE TlcDepthBound ----', '====')
& pwsh -NoProfile -File $tool -Spec (Join-Path $shadowDir 'DepthGrid.tla') -Config (Join-Path $shadowDir 'DepthGrid-Plain.cfg') -Depth 20 *> $null
Check 'a module beside the spec that would replace the bound is refused: exit 2' ($LASTEXITCODE -eq 2) "exit $LASTEXITCODE"

if (-not $SkipProfile) {
    $profileConfig = 'SharedPublicationCheck-TransactionUnits'
    $sharedSpec = Join-Path $repoRoot 'crates/canopy/spec/SharedPublicationCheck.tla'
    & pwsh -NoProfile -File $tool -Spec $sharedSpec -Config (Join-Path $repoRoot "crates/canopy/spec/$profileConfig.cfg") `
        -Workers 2 -Depth 20 -Profile -ProfileInstruments coverage *> $null
    $exit = $LASTEXITCODE
    $out = Join-Path $repoRoot ".scratch/tlc/$profileConfig.out"
    $found = Select-String -LiteralPath $out -Pattern 'depth of the complete state graph search is (\d+)' | Select-Object -Last 1
    $depth = if ($found) { [int]$found.Matches[0].Groups[1].Value } else { $null }
    $stamp = Get-Content -Raw (Join-Path $repoRoot ".scratch/tlc/profile/$profileConfig/stamp.json") | ConvertFrom-Json
    Check 'a -Profile run stops at the bound' ($exit -eq 0 -and $depth -eq 20) "exit $exit, depth $depth"
    Check 'and its stamp records the bound' ($stamp.depth -eq 20) "stamp depth $($stamp.depth)"

    $stampPath = Join-Path $repoRoot ".scratch/tlc/profile/$profileConfig/stamp.json"
    $summarizer = Join-Path $PSScriptRoot 'tlc-profile-summary.ps1'
    $summary = Join-Path $dir 'profile-summary.md'
    $samples = Join-Path $dir 'profile-samples.txt'
    $profileArgs = @('-Spec', $sharedSpec, '-Config', (Join-Path $repoRoot "crates/canopy/spec/$profileConfig.cfg"), '-Workers', '2')
    & pwsh -NoProfile -File $summarizer -InputPath $out -OutputPath $summary -SamplesPath $samples *> $null
    Check 'the summary uses the current profile stamp' ($LASTEXITCODE -eq 0 -and ([IO.File]::ReadAllText($summary) -match [regex]::Escape($stamp.modelFingerprint)))

    foreach ($timed in @($false, $true)) {
        if ($timed) {
            & pwsh -NoProfile -File $tool @profileArgs -Depth 20 -Profile -ProfileInstruments coverage *> $null
            $newStamp = Get-Content -LiteralPath $stampPath -Raw | ConvertFrom-Json
            Check 'a fresh profile run gives its stamp a new identity' ($LASTEXITCODE -eq 0 -and $newStamp.runId -and $newStamp.runId -ne $stamp.runId) "exit $LASTEXITCODE"
            $stamp = $newStamp
        }
        $extra = @('-Depth', '1')
        if ($timed) { $extra += @('-TimeLimitMinutes', '1') }
        & pwsh -NoProfile -File $tool @profileArgs @extra *> $null
        $exit = $LASTEXITCODE
        $newId = Get-TlcLogRunId ([IO.File]::ReadAllText($out))
        Check "a fresh $(if ($timed) { 'timed' } else { 'ordinary' }) run cannot reuse the previous stamp" ($exit -eq 0 -and (Test-Path -LiteralPath $stampPath) -and $newId -and $newId -ne $stamp.runId) "exit $exit"
        & pwsh -NoProfile -File $summarizer -InputPath $out -OutputPath $summary -SamplesPath $samples *> $null
        $text = [IO.File]::ReadAllText($summary)
        Check "a $(if ($timed) { 'timed' } else { 'ordinary' }) replacement cannot report stale profile data" ($LASTEXITCODE -eq 0 -and $text.Contains('_ignored: the stamp has no matching run identifier in this log_') -and -not $text.Contains('Model fingerprint:') -and -not $text.Contains('JDK:') -and -not $text.Contains('depth bound: 20'))
    }

    $modelDir = Split-Path -Parent $sharedSpec
    $alternateDir = Join-Path $dir 'alternate-model'
    New-Item -ItemType Directory -Force -Path $alternateDir | Out-Null
    Get-ChildItem -LiteralPath $modelDir -File -Filter '*.tla' | Copy-Item -Destination $alternateDir
    $alternateName = 'SharedPublicationCheck-AlternateModel'
    $alternateSpec = Join-Path $alternateDir 'SharedPublicationCheck.tla'
    $alternateConfig = Join-Path $alternateDir "$alternateName.cfg"
    $configText = [IO.File]::ReadAllText((Join-Path $modelDir "$profileConfig.cfg"))
    if (-not $configText.Contains('MaxRequests = 9')) { throw 'The alternate-model fixture cannot bound its requests' }
    [IO.File]::WriteAllText($alternateConfig, $configText.Replace('MaxRequests = 9', 'MaxRequests = 1'), $utf8)
    $alternateModel = Join-Path $alternateDir 'SharedPublication.tla'
    $modelText = [IO.File]::ReadAllText($alternateModel)
    $action = '    \/ SpExistingNextCore /\ UNCHANGED ingest /\ UNCHANGED blobDamage'
    if (-not $modelText.Contains($action) -or -not $modelText.Contains('SpNextCore ==')) { throw 'The alternate-model fixture cannot mark the publication action' }
    $modelText = $modelText.Replace('SpNextCore ==', "AlternatePublicationModel == TRUE`n`nSpNextCore ==")
    $modelText = $modelText.Replace($action, "$action /\ AlternatePublicationModel")
    [IO.File]::WriteAllText($alternateModel, $modelText, $utf8)

    $cases = @(
        @{ Name = 'ordinary'; Runner = $tool; OutDir = (Join-Path $repoRoot '.scratch/tlc'); Instruments = 'coverage'; Extra = @('-Depth', '3') },
        @{ Name = 'resumable'; Runner = (Join-Path $PSScriptRoot 'run-tlc-resumable.ps1'); OutDir = (Join-Path $dir 'resumable-alternate'); Instruments = 'sampling'; Extra = @('-OutDir', (Join-Path $dir 'resumable-alternate'), '-CheckpointMinutes', '0') }
    )
    foreach ($case in $cases) {
        $runArgs = @('-Spec', $alternateSpec, '-Config', $alternateConfig, '-Workers', '2', '-HeapGB', '2', '-Profile', '-ProfileInstruments', $case.Instruments, '-Jar', $Jar) + $case.Extra
        & pwsh -NoProfile -File $case.Runner @runArgs *> $null
        $exit = $LASTEXITCODE
        Check "$($case.Name) profiles an alternate publication model" ($exit -eq 0) "exit $exit"
        $outputDir = $case.OutDir
        $profileDir = Join-Path $outputDir "profile/$alternateName"
        $generatedModel = Join-Path $profileDir 'SharedPublication.tla'
        $split = Join-Path $profileDir 'SharedPublicationCheckSplit.tla'
        $log = Join-Path $outputDir "$alternateName.out"
        $stampPath = Get-TlcProfileStampPath $outputDir $alternateName
        $expectedFingerprint = Get-ModelFingerprint $repoRoot $alternateDir @(
            $case.Runner, (Join-Path $PSScriptRoot 'lib/Tlc.ps1'),
            (Join-Path $PSScriptRoot 'gen-split-next.ps1'), $summarizer
        )
        Check "$($case.Name) generates actions from the alternate publication model" ((Test-Path -LiteralPath $split) -and ([IO.File]::ReadAllText($split).Contains('AlternatePublicationModel')))
        Check "$($case.Name) executes the copied alternate publication model" ((Test-Path -LiteralPath $generatedModel) -and (Test-Path -LiteralPath $log) -and ([IO.File]::ReadAllText($generatedModel).Contains('AlternatePublicationModel == TRUE')) -and ([IO.File]::ReadAllText($log) -match [regex]::Escape($generatedModel)))
        if (Test-Path -LiteralPath $stampPath) {
            $stamp = Get-Content -LiteralPath $stampPath -Raw | ConvertFrom-Json
            Check "$($case.Name) fingerprints the requested alternate model" ($stamp.modelFingerprint -eq $expectedFingerprint) "stamp $($stamp.modelFingerprint), expected $expectedFingerprint"
        } else { Check "$($case.Name) writes its alternate-model stamp" $false }
        if ($case.Name -eq 'resumable') {
            $manifestPath = Join-Path $outputDir "$alternateName.manifest.json"
            if (Test-Path -LiteralPath $manifestPath) {
                $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
                $copiedHash = $manifest.effectiveInputs.modules.PSObject.Properties['SharedPublication.tla'].Value
                Check 'resume provenance fingerprints the requested alternate model' ($manifest.modelFingerprint -eq $expectedFingerprint -and $copiedHash -eq (Get-FileHash -LiteralPath $alternateModel -Algorithm SHA256).Hash)
            } else { Check 'resume writes its alternate-model manifest' $false }
        }
    }
}

$report
if ($failures -eq 0) { 'all checks hold' } else { "$failures check(s) failed" }
exit $(if ($failures -eq 0) { 0 } else { 1 })
