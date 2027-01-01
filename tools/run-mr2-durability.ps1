# Copyright (c) Michael Grier.
#
# tools/run-mr2-durability.ps1 -- the full durability run: every MemFs durability trace a test
# suite records, checked against the MemFs model, resumable across interruptions.
#
# Usage:
#   pwsh tools/run-mr2-durability.ps1 -Check
#   pwsh tools/run-mr2-durability.ps1
#   pwsh tools/run-mr2-durability.ps1 -Jobs 6 -TimeLimitMinutes 240
#   pwsh tools/run-mr2-durability.ps1 -Package acadia,canopy -RunDir .scratch\mr2-all
#   pwsh tools/run-mr2-durability.ps1 -CargoArgs '--test canopy_m3' -RunDir .scratch\mr2-m3
#   pwsh tools/run-mr2-durability.ps1 -Trace 6493ceeac99ab7f5 -Jobs 1
#   pwsh tools/run-mr2-durability.ps1 -FamilyMinShared 0
#
# Collect: runs `cargo test` for -Package, with -CargoArgs and -TestFilter if given, and every trace
# selected (ACADIA_DURABILITY_SAMPLE=all).
# A trace short enough for the automatic DFS cross-check is checked in the test process; a longer
# one is exported to <RunDir>\traces with the configuration the automatic check uses
# (ACADIA_DURABILITY_EXPORT). A passing collection is recorded in <RunDir>\collected.json and is
# not repeated until -Recollect. A failing test stops the run.
#
# Validate: checks each exported trace with tools/run-tlc-resumable.ps1, longest first, -Jobs at
# a time, each on one TLC worker with a checkpoint every -CheckpointMinutes. A passed trace is
# recorded in <RunDir>\ledger\<model>\<trace>.json, where <model> digests the TLC jar and every
# acadia spec module: a trace is checked once per model, and a model change checks it again.
# Running the same command again resumes: passed traces are skipped and interrupted checks resume
# from their last completed checkpoint. A rejected or failed check is recorded under
# <RunDir>\failures\<model> and retried by the next invocation.
#
# Stop: create <RunDir>\stop, or reach -TimeLimitMinutes. No new check starts and each running
# check stops at its next completed checkpoint; small checks simply finish. A check that has not
# stopped -StopGraceMinutes after the request (default: two checkpoint intervals) is killed: one
# computing a single state's successors for hours never reaches a checkpoint. A killed check
# resumes from its last completed checkpoint. The marker is deleted when a run starts. Ctrl+C also
# stops, but kills the running checks at once.
#
# Timeout: with -CheckTimeoutMinutes, a check running longer than that in this invocation is
# killed and recorded under <RunDir>\timeouts\<model>, so one slow trace cannot hold a slot for the
# whole run. It stays pending; the next invocation queues it after every trace that has not timed
# out, and it resumes from its last completed checkpoint.
#
# Families: traces whose first -FamilyMinShared events are the same history -- forks of one
# fixture -- and whose configurations agree are merged by acadia's acadia-trace-families tool into
# one tree trace, checked as one job on as many free TLC workers as it has members, up to -Jobs.
# Single traces can run beside it; a family leaves one slot for a pending single when possible.
# Short traces may instead share three quarters of the shortest member (rounded up), with a
# minimum of 20 events or -FamilyMinShared if smaller; a group spanning more than twice its
# shortest member still needs -FamilyMinShared.
# The shared history is checked once. A member whose end the check reports
# is recorded in the ledger as passed; any other member is then checked alone, so a rejection is
# reported against its own trace. A member that a completed family check missed but that passes
# alone is a defect of the merge: it is recorded under <RunDir>\family-defects\<model> and fails
# the run. A family is formed from the traces still pending, so a resumed run and -Trace work per
# trace, and the same members form the same family, which resumes from its checkpoint.
# -FamilyMinShared 0 checks every trace alone.
#
# Long traces: TLC writes a state's level to disk as a 16-bit number, so a checkpoint fails once a
# behaviour passes 32,767 states. A trace longer than that is checked without checkpoints; it
# cannot stop at a checkpoint or resume, and a stop or timeout kills it and loses its progress.
# A checkpointable check whose rate stays below -RestartRateFraction of its previous window for
# -RestartSamples spaced samples, after -RestartAfterMinutes, is stopped at its checkpoint and
# restarted once per invocation. Set -RestartAfterMinutes 0 to disable it.
#
# Progress: a heartbeat every -ProgressSeconds, on the terminal and in <RunDir>\run.log, with each
# running check's depth. Each check's TLC output is <RunDir>\tlc\<model>\<trace>.out.
#
# Selection: -Trace names exported traces by digest, the file name under <RunDir>\traces, as a
# comma-separated list (a unique prefix is enough); only those are validated, and the counts and
# exit code describe only them. Other traces' ledger, failure and timeout records are untouched.
#
# Exit: 0 when every trace passed; 1 when a test failed, a trace was rejected or could not be
# checked, or a family missed a member's end; 2 for a failed preflight; 3 when stopped, or a check
# timed out, before every trace was checked.

[CmdletBinding()]
param(
    [string[]]$Package = @('canopy'),
    [string]$CargoArgs = '',
    [string]$TestFilter,
    [string]$RunDir,
    [int]$Jobs = 4,
    [int]$HeapGB = 8,
    [int]$CheckpointMinutes = 30,
    [int]$ProgressSeconds = 30,
    [double]$TimeLimitMinutes = 0,
    [double]$StopGraceMinutes = -1,
    [double]$CheckTimeoutMinutes = 0,
    [double]$RestartAfterMinutes = 60,
    [double]$RestartRateFraction = 0.5,
    [int]$RestartSamples = 3,
    [string]$Trace = '',
    [int]$FamilyMinShared = 100,
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar'),
    [switch]$Recollect,
    [switch]$Fresh,
    [switch]$Check
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
. (Join-Path $PSScriptRoot 'lib/Impact.ps1')
. (Join-Path $PSScriptRoot 'lib/Mr2Queue.ps1')
. (Join-Path $PSScriptRoot 'lib/Mr2Progress.ps1')

$RunDir = if ($RunDir) { [IO.Path]::GetFullPath($RunDir, $repo) } else { Join-Path $repo '.scratch\mr2' }
$spec = Join-Path $repo 'crates\acadia\spec\MemFsDurabilityTrace.tla'
$specDir = Split-Path -Parent $spec
$resumable = Join-Path $PSScriptRoot 'run-tlc-resumable.ps1'
$traceDir = Join-Path $RunDir 'traces'
$progressDir = Join-Path $RunDir 'progress'
$collected = Join-Path $RunDir 'collected.json'
$collectLog = Join-Path $RunDir 'collect.log'
$stopFile = Join-Path $RunDir 'stop'
$runLog = Join-Path $RunDir 'run.log'
# Each check runs in timed mode, which is what gives it heartbeats and checkpoint stops; the run
# as a whole is limited by -TimeLimitMinutes through the stop markers instead.
$checkMinutes = 525600

$failures = 0
function Check([string]$name, [bool]$ok, [string]$detail, [string]$success = '') {
    if ($ok) { Write-Output "preflight: ok $name$(if ($success) { " -- $success" })" }
    else { $script:failures++; Write-Output "preflight: FAIL $name -- $detail" }
}
function CommandOutput([string]$command, [string[]]$arguments) {
    $ErrorActionPreference = 'Continue'
    $output = @(& $command @arguments 2>&1 | ForEach-Object { "$_" })
    return [pscustomobject]@{ Exit = $LASTEXITCODE; Text = ($output -join "`n") }
}

$pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
Check 'PowerShell' ($null -ne $pwsh -and $PSVersionTable.PSVersion.Major -ge 7) `
    "PowerShell 7+ is required; current=$($PSVersionTable.PSVersion). Install with winget install --id Microsoft.PowerShell -e." `
    "current=$($PSVersionTable.PSVersion)"
$git = Get-Command git -ErrorAction SilentlyContinue
Check 'Git' ($null -ne $git) 'Git is required to record the commit each trace came from.'
$cargo = Get-Command cargo -ErrorAction SilentlyContinue
Check 'cargo' ($null -ne $cargo) 'cargo is required on PATH; install rustup and reopen the shell.'
$java = Get-Command java -ErrorAction SilentlyContinue
Check 'Java' ($null -ne $java) 'Java 25 is required on PATH; install with winget install -e --id Microsoft.OpenJDK.25, then reopen the shell.'
if ($java) {
    $javaVersion = CommandOutput $java.Source @('-version')
    $major = if ($javaVersion.Text -match 'version "(\d+)') { $Matches[1] } else { '' }
    $vendor = if ($javaVersion.Text -match 'Microsoft') { 'Microsoft' } else { 'unknown or another vendor' }
    Check 'JDK 25' ($javaVersion.Exit -eq 0 -and $major -eq '25' -and $vendor -eq 'Microsoft') `
        "PATH resolves to $($java.Source); major=$major vendor=$vendor. Install Microsoft OpenJDK 25 with winget install -e --id Microsoft.OpenJDK.25 and reopen the shell." `
        "major=$major vendor=$vendor path=$($java.Source)"
}
$pin = Get-PinnedTlcToolchain
Check 'TLC jar' (Test-Path -LiteralPath $Jar) "Missing $Jar. Download $($pin.DownloadUrl) to that path." $Jar
if (Test-Path -LiteralPath $Jar) {
    $jarHash = (Get-FileHash $Jar -Algorithm SHA256).Hash
    Check 'TLC jar SHA-256' ($jarHash -eq $pin.Sha256) `
        "expected=$($pin.Sha256) actual=$jarHash. Replace $Jar from $($pin.DownloadUrl); do not use another build." $jarHash
}
Check 'spec' (Test-Path -LiteralPath $spec) "Missing $spec." $spec
Check 'TLC runner' (Test-Path -LiteralPath $resumable) 'Missing tools/run-tlc-resumable.ps1; restore it from Git.'
Check 'packages' ($Package.Count -gt 0) 'Name at least one package with -Package.' ($Package -join ',')
Check 'jobs' ($Jobs -gt 0) 'Jobs must be positive.' "$Jobs"
Check 'heap' ($HeapGB -gt 0) 'HeapGB must be positive.' "$HeapGB GiB per check"
Check 'checkpoint interval' ($CheckpointMinutes -gt 0) 'CheckpointMinutes must be positive; use 30.' "$CheckpointMinutes minutes"
Check 'progress interval' ($ProgressSeconds -gt 0) 'ProgressSeconds must be positive.' "$ProgressSeconds seconds"
Check 'time limit' ($TimeLimitMinutes -ge 0) 'TimeLimitMinutes must be 0 (none) or positive.' $(if ($TimeLimitMinutes -gt 0) { "$TimeLimitMinutes minutes" } else { 'none' })
if ($StopGraceMinutes -lt 0) { $StopGraceMinutes = 2 * $CheckpointMinutes }
Check 'stop grace' ($StopGraceMinutes -gt 0) 'StopGraceMinutes must be positive.' "$StopGraceMinutes minutes"
Check 'family threshold' ($FamilyMinShared -ge 0) 'FamilyMinShared must be 0 (no families) or positive.' $(if ($FamilyMinShared -gt 0) { "$FamilyMinShared shared events" } else { 'none' })
Check 'check timeout' ($CheckTimeoutMinutes -ge 0) 'CheckTimeoutMinutes must be 0 (none) or positive.' $(if ($CheckTimeoutMinutes -gt 0) { "$CheckTimeoutMinutes minutes" } else { 'none' })
Check 'restart age' ($RestartAfterMinutes -eq 0 -or $RestartAfterMinutes -ge 30) 'RestartAfterMinutes must be 0 (disabled) or at least 30.' "$RestartAfterMinutes minutes"
Check 'restart rate' ($RestartRateFraction -gt 0 -and $RestartRateFraction -lt 1) 'RestartRateFraction must be between 0 and 1.' "$RestartRateFraction"
Check 'restart samples' ($RestartSamples -ge 2 -and $RestartSamples -le 3) 'RestartSamples must be 2 or 3.' "$RestartSamples"
if ($IsWindows) {
    $memory = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB
    Check 'heap fits host' (($Jobs * $HeapGB) -le [Math]::Floor($memory * 0.75)) `
        "Jobs x HeapGB = $($Jobs * $HeapGB) GiB; host RAM=$([Math]::Round($memory, 1)) GiB. Lower -Jobs or -HeapGB." `
        "$($Jobs * $HeapGB) GiB of $([Math]::Round($memory, 1)) GiB"
}
Check 'run directory' $true '' $RunDir
if ($failures -gt 0) { Write-Output "preflight: $failures failed; nothing started."; exit 2 }
if ($Check) { Write-Output 'preflight: all checks passed'; exit 0 }

if ($Fresh) { Remove-Item -LiteralPath $RunDir -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Force -Path $RunDir | Out-Null
Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue

function Log([string]$line) {
    Write-Host $line
    [IO.File]::AppendAllText($runLog, "$line`n")
}

function Get-ModelDigest {
    $hash = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
    $hash.AppendData([Text.Encoding]::UTF8.GetBytes("jar=$jarHash`n"))
    foreach ($file in Get-ChildItem -LiteralPath $specDir -Filter *.tla | Sort-Object Name) {
        $hash.AppendData([Text.Encoding]::UTF8.GetBytes("$($file.Name)`n"))
        $hash.AppendData([IO.File]::ReadAllBytes($file.FullName))
    }
    return -join ($hash.GetHashAndReset()[0..7] | ForEach-Object { $_.ToString('x2') })
}

function Write-Json([string]$path, $value) {
    [IO.File]::WriteAllText($path, (($value | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n", [Text.UTF8Encoding]::new($false))
}

$head = (& git -C $repo rev-parse HEAD).Trim()
$dirty = [bool](& git -C $repo status --porcelain --untracked-files=no)
$clock = [Diagnostics.Stopwatch]::StartNew()
Log "mr2: started run_dir=$RunDir commit=$head dirty=$dirty packages=$($Package -join ',') jobs=$Jobs heap_gb=$HeapGB family_min_shared=$FamilyMinShared checkpoint_minutes=$CheckpointMinutes time_limit_minutes=$TimeLimitMinutes restart_after_minutes=$RestartAfterMinutes restart_rate_fraction=$RestartRateFraction restart_samples=$RestartSamples stop_marker=$stopFile"

# Collect.
if ($Recollect) { Remove-Item -LiteralPath $collected -Force -ErrorAction SilentlyContinue }
if (Test-Path -LiteralPath $collected) {
    $record = Get-Content -LiteralPath $collected -Raw | ConvertFrom-Json
    Log "mr2: collection reused from $($record.ended) commit=$($record.commit) exported=$($record.exported)"
    if ($record.commit -ne $head -or $record.dirty -or $dirty) {
        Log "mr2: WARNING the traces were collected at $($record.commit) (dirty=$($record.dirty)); the tree is $head (dirty=$dirty). Pass -Recollect to collect from the current tree."
    }
} else {
    Remove-Item -LiteralPath $traceDir, $progressDir, $collectLog -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $traceDir, $progressDir | Out-Null
    $env:ACADIA_DURABILITY_SAMPLE = 'all'
    $env:ACADIA_DURABILITY_EXPORT = $traceDir
    $env:ACADIA_DURABILITY_PROGRESS = $progressDir
    $env:ACADIA_DURABILITY_JOBS = "$Jobs"
    $env:ACADIA_REQUIRE_TLC = '1'
    $env:ACADIA_TLC_JAR = $Jar
    $cargoCommand = @('test') + @($Package | ForEach-Object { '-p', $_ }) + @('--no-fail-fast') +
        @($CargoArgs -split '\s+' | Where-Object { $_ })
    if ($TestFilter) { $cargoCommand += $TestFilter }
    $collectStarted = [DateTimeOffset]::UtcNow
    Log "mr2: collect started command=cargo $($cargoCommand -join ' ') export=$traceDir log=$collectLog"
    $ErrorActionPreference = 'Continue'
    & cargo @cargoCommand 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $collectLog -Append
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $exported = @(Get-ChildItem -LiteralPath $traceDir -Filter *.ndjson).Count
    $inProcess = 0
    foreach ($file in Get-ChildItem -LiteralPath $progressDir -Filter 'progress-*.json' -ErrorAction SilentlyContinue) {
        $inProcess += [int](Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json).completed
    }
    $ran = [int64]((Select-String -LiteralPath $collectLog -Pattern '^test result: \w+\. (\d+) passed' |
        ForEach-Object { [int64]$_.Matches[0].Groups[1].Value } | Measure-Object -Sum).Sum)
    if ($code -eq 0 -and $ran -eq 0) {
        Log "mr2: collect FAILED: no test ran; check -Package, -CargoArgs and -TestFilter. See $collectLog"
        exit 1
    }
    if ($code -ne 0) {
        Log "mr2: collect FAILED exit=$code checked_in_process=$inProcess exported=$exported; a test failed or a short trace was rejected. See $collectLog"
        Select-String -LiteralPath $collectLog -Pattern 'durability trace .* rejected|^test .* FAILED|panicked at' |
            Select-Object -First 20 | ForEach-Object { Log "mr2:   $($_.Line)" }
        exit 1
    }
    Write-Json $collected ([ordered]@{
        commit = $head; dirty = $dirty; packages = $Package; cargo_args = $CargoArgs; test_filter = $TestFilter
        started = $collectStarted.ToString('o'); ended = [DateTimeOffset]::UtcNow.ToString('o')
        tests_passed = $ran; checked_in_process = $inProcess; exported = $exported
    })
    Log "mr2: collect passed tests=$ran checked_in_process=$inProcess exported=$exported elapsed=$([int]$clock.Elapsed.TotalSeconds)s"
}

# Validate.
$model = Get-ModelDigest
$ledgerDir = Join-Path $RunDir "ledger\$model"
$failureDir = Join-Path $RunDir "failures\$model"
$tlcDir = Join-Path $RunDir "tlc\$model"
$timeoutDir = Join-Path $RunDir "timeouts\$model"
$defectDir = Join-Path $RunDir "family-defects\$model"
$familyDir = Join-Path $RunDir 'families'
New-Item -ItemType Directory -Force -Path $ledgerDir, $failureDir, $tlcDir, $timeoutDir, $defectDir | Out-Null
# TLC writes a state's level to disk as a 16-bit number (TLCState), so a checkpoint of a behaviour
# longer than this many states fails.
$checkpointLevelLimit = 32767

$items = @(foreach ($traceFile in Get-ChildItem -LiteralPath $traceDir -Filter *.ndjson) {
    $describe = Join-Path $traceDir "$($traceFile.BaseName).json"
    $info = if (Test-Path -LiteralPath $describe) { Get-Content -LiteralPath $describe -Raw | ConvertFrom-Json } else { $null }
    [pscustomobject]@{
        Name = $traceFile.BaseName; Trace = $traceFile.FullName
        Config = Join-Path $traceDir "$($traceFile.BaseName).cfg"
        Events = if ($info) { [int64]$info.events } else { [int64]0 }
        Source = if ($info) { $info.source } else { '' }
        Thread = if ($info) { $info.thread } else { '' }
        Depth = if ($info) { [int64]$info.events } else { [int64]0 }
        Members = $null; Ends = $null; Slots = 1; CheckpointWorkers = $null; FromFamily = $null; Restarted = $false
    }
}) | Sort-Object @{ Expression = 'Events'; Descending = $true }, Name
$items = @($items)
if ($Trace) {
    $selected = [Collections.Generic.List[object]]::new()
    foreach ($wanted in @($Trace -split '[,\s]+' | Where-Object { $_ })) {
        $matched = @($items | Where-Object { $_.Name.StartsWith($wanted, [StringComparison]::OrdinalIgnoreCase) })
        if ($matched.Count -ne 1) {
            Log "mr2: -Trace $wanted matches $($matched.Count) exported traces in $traceDir; name one by its digest or a unique prefix"
            exit 2
        }
        if (-not $selected.Contains($matched[0])) { $selected.Add($matched[0]) }
    }
    $items = @($selected | Sort-Object @{ Expression = 'Events'; Descending = $true }, Name)
    Log "mr2: selected $($items.Count) trace(s) by -Trace: $(($items | ForEach-Object Name) -join ',')"
}
function Test-Passed($item) { Test-Path -LiteralPath (Join-Path $ledgerDir "$($item.Name).json") }
function Test-TimedOut($item) {
    if ($item.Members) { return [bool]@($item.Members | Where-Object { Test-TimedOut $_ }).Count }
    Test-Path -LiteralPath (Join-Path $timeoutDir "$($item.Name).json")
}
function Get-Label($item) {
    if ($item.Members) { "family=$($item.Name) members=$($item.Members.Count)" } else { "trace=$($item.Name)" }
}
$totalEvents = [int64](($items | Measure-Object -Property Events -Sum).Sum)
$pendingItems = @($items | Where-Object { -not (Test-Passed $_) })

# Families: the pending traces are grouped by their configuration apart from the trace file, and
# the tool merges each group's traces that share -FamilyMinShared leading events.
$families = @()
if ($FamilyMinShared -gt 0 -and $pendingItems.Count -gt 1) {
    Remove-Item -LiteralPath $familyDir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $familyDir | Out-Null
    $familyLog = Join-Path $familyDir 'families.log'
    # A trace with a failure on record is checked alone, where its rejection is reported.
    $candidates = @($pendingItems | Where-Object { -not (Test-Path -LiteralPath (Join-Path $failureDir "$($_.Name).json")) })
    $shapes = @($candidates | Group-Object {
        (Get-Content -LiteralPath $_.Config | Where-Object { $_ -notmatch '^\s*TraceFile\s*=' }) -join "`n"
    })
    $shapeIndex = 0
    foreach ($shape in $shapes) {
        if ($shape.Count -lt 2) { continue }
        $shapeIndex++
        $byTrace = @{}
        foreach ($member in $shape.Group) { $byTrace[[IO.Path]::GetFullPath($member.Trace)] = $member }
        $list = Join-Path $familyDir "members-$shapeIndex.txt"
        [IO.File]::WriteAllText($list, (($shape.Group | Sort-Object Name | ForEach-Object Trace) -join "`n") + "`n")
        $ErrorActionPreference = 'Continue'
        $records = @(& cargo run -q --release --manifest-path (Join-Path $repo 'Cargo.toml') -p acadia --features model-trace --bin acadia-trace-families -- `
                --shared $FamilyMinShared --out $familyDir $list 2>> $familyLog)
        $code = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        if ($code -ne 0) {
            Log "mr2: grouping into families FAILED exit=$code; see $familyLog"
            exit 1
        }
        foreach ($record in @($records | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })) {
            $members = @($record.members | ForEach-Object { $byTrace[[IO.Path]::GetFullPath($_)] })
            $config = Join-Path $familyDir "$($record.family).cfg"
            $treePath = ([IO.Path]::GetFullPath($record.trace)) -replace '\\', '/'
            $lines = foreach ($line in Get-Content -LiteralPath $members[0].Config) {
                if ($line -match '^\s*POSTCONDITION\b') { continue }
                if ($line -match '^(\s*TraceFile\s*=)') { "$($Matches[1]) `"$treePath`"" } else { $line }
            }
            [IO.File]::WriteAllText($config, (($lines -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
            $families += [pscustomobject]@{
                Name = $record.family; Trace = $record.trace; Config = $config
                Events = [int64]$record.events; Source = ''; Thread = "family of $($members.Count)"
                Depth = [int64]$record.depth; Members = $members; Ends = @($record.ends | ForEach-Object { [int64]$_ })
                Slots = [Math]::Min($members.Count, $Jobs); CheckpointWorkers = $null; FromFamily = $null; Restarted = $false
            }
        }
    }
    $grouped = @($families | ForEach-Object { $_.Members.Count } | Measure-Object -Sum).Sum
    $treeEvents = [int64](($families | Measure-Object -Property Events -Sum).Sum)
    $memberEvents = [int64](($families | ForEach-Object { $_.Members } | Measure-Object -Property Events -Sum).Sum)
    Log "mr2: families=$($families.Count) members=$grouped member_events=$memberEvents tree_events=$treeEvents trees=$familyDir"
    foreach ($family in $families) {
        Log "mr2:   family=$($family.Name) members=$($family.Members.Count) events=$($family.Events) depth=$($family.Depth) traces=$(($family.Members | ForEach-Object Name) -join ',')"
    }
}
$inFamily = @{}
foreach ($family in $families) {
    foreach ($member in $family.Members) { $inFamily[$member.Name] = $true }
    $checkpoint = Get-TlcCheckpoint (Join-Path $tlcDir "$($family.Name).out")
    if ($checkpoint.path) {
        $settings = Get-Content -LiteralPath (Join-Path $checkpoint.path 'settings.chkpt') -Raw
        $savedWorkers = [regex]::Match($settings, 'workers=(\d+)').Groups[1].Value
        if (-not $savedWorkers) { throw "cannot read checkpoint workers for $($family.Name)" }
        $family.CheckpointWorkers = [int]$savedWorkers
        if ($family.CheckpointWorkers -gt $Jobs) {
            throw "family $($family.Name) checkpoint needs $($family.CheckpointWorkers) workers; -Jobs is $Jobs"
        }
    }
}
$work = @(@($families) + @($pendingItems | Where-Object { -not $inFamily.ContainsKey($_.Name) }) |
    Sort-Object @{ Expression = 'Depth'; Descending = $true }, @{ Expression = 'Events'; Descending = $true }, Name)
$queue = [Collections.Generic.List[object]]::new()
foreach ($item in @($work | Where-Object { -not (Test-TimedOut $_) }) + @($work | Where-Object { Test-TimedOut $_ })) {
    $queue.Add($item)
}
$passedEvents = [int64](($items | Where-Object { Test-Passed $_ } | Measure-Object -Property Events -Sum).Sum)
$passed = $items.Count - $pendingItems.Count
$defects = 0
$failed = 0
$stopped = 0
$timedOut = 0
$restarts = 0
Log "mr2: validate started model=$model traces=$($items.Count) passed_before=$passed pending=$($pendingItems.Count) jobs_queued=$($queue.Count) timed_out_before=$(@($pendingItems | Where-Object { Test-TimedOut $_ }).Count) events=$totalEvents"

function Get-Depth([string]$name) {
    $out = Join-Path $tlcDir "$name.out"
    if (-not (Test-Path -LiteralPath $out)) { return $null }
    $tail = @(Get-Content -LiteralPath $out -Tail 40 -ErrorAction SilentlyContinue)
    for ($i = $tail.Count - 1; $i -ge 0; $i--) {
        if ($tail[$i] -match 'depth=(\d+)') { return [int64]$Matches[1] }
        if ($tail[$i] -match '^Progress\((\d+)\)') { return [int64]$Matches[1] }
    }
    return $null
}

function Start-TraceCheck($item) {
    $marker = Join-Path $tlcDir "$($item.Name).stop"
    $log = Join-Path $tlcDir "$($item.Name).runner.log"
    $checkpoints = if ($item.Depth + 1 -gt $checkpointLevelLimit) { 0 } else { $CheckpointMinutes }
    $arguments = @('-NoProfile', '-File', $resumable, '-Spec', $spec, '-Config', $item.Config,
        '-Workers', $item.Slots, '-HeapGB', $HeapGB, '-CheckpointMinutes', $checkpoints,
        '-TimeLimitMinutes', $checkMinutes, '-ProgressSeconds', $ProgressSeconds,
        '-StopMarker', $marker, '-OutDir', $tlcDir, '-Jar', $Jar)
    # A check without checkpoints has nothing to resume, and checkpoint files left by an earlier
    # attempt that wrote them are unusable past the level limit; it starts afresh, which clears them.
    if ($checkpoints -gt 0) { $arguments += '-AutoResume' }
    $quoted = $arguments | ForEach-Object {
        $text = "$_"
        if ($text -match '[\s"]') { '"' + ($text -replace '"', '\"') + '"' } else { $text }
    }
    $process = Start-Process -FilePath $pwsh.Source -ArgumentList ($quoted -join ' ') -PassThru `
        -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $null = $process.Handle
    Log "mr2: check started $(Get-Label $item) events=$($item.Events) depth=$($item.Depth) workers=$($item.Slots) checkpoints=$(if ($checkpoints -gt 0) { "${checkpoints}m" } else { 'off' }) source=$($item.Source) thread=$($item.Thread)"
    return [pscustomobject]@{ Item = $item; Process = $process; Marker = $marker; Clock = [Diagnostics.Stopwatch]::StartNew(); BaseDepth = $null; Killed = $null; Restart = $false; Rates = [Collections.Generic.List[object]]::new() }
}

# The 1-based events of a family's tree whose end its check printed; a resumed check appends to
# the same output, so the ends reached before a stop are kept.
function Get-EndsReached([string]$out) {
    $ends = [Collections.Generic.HashSet[int64]]::new()
    if (Test-Path -LiteralPath $out) {
        foreach ($line in Select-String -LiteralPath $out -Pattern '"trace end reached at event", (\d+)\s*>>') {
            [void]$ends.Add([int64]$line.Matches[0].Groups[1].Value)
        }
    }
    return , $ends
}

function Write-Pass($item, $states, [int]$elapsed, [string]$family) {
    $script:passed++
    $script:passedEvents += $item.Events
    Write-Json (Join-Path $ledgerDir "$($item.Name).json") ([ordered]@{
        trace = $item.Name; events = $item.Events; source = $item.Source; thread = $item.Thread
        family = if ($family) { $family } else { $null }
        distinct_states = $states; elapsed_seconds = $elapsed
        finished = [DateTimeOffset]::UtcNow.ToString('o'); commit = $head; model = $model
    })
    Remove-Item -LiteralPath (Join-Path $failureDir "$($item.Name).json") -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $timeoutDir "$($item.Name).json") -ErrorAction SilentlyContinue
    Log "mr2: passed trace=$($item.Name) events=$($item.Events) elapsed=${elapsed}s$(if ($family) { " family=$family" })"
}

function Stop-TraceCheck($job, [string]$reason) {
    $job.Killed = $reason
    try { $job.Process.Kill($true) } catch { }
    $job.Process.WaitForExit()
}

$running = [ordered]@{}
$stopping = $false
$stopClock = $null
$nextProgress = 0
# Events checked by this invocation, for the rate: a resumed check counts only what it adds
# beyond the first depth seen for it.
$gainedEvents = [int64]0
try {
    while ($running.Count -gt 0 -or ($queue.Count -gt 0 -and -not $stopping)) {
        if (-not $stopping -and ((Test-Path -LiteralPath $stopFile) -or
                ($TimeLimitMinutes -gt 0 -and $clock.Elapsed.TotalMinutes -ge $TimeLimitMinutes))) {
            $stopping = $true
            $stopClock = [Diagnostics.Stopwatch]::StartNew()
            Log "mr2: stop requested; no new checks, running checks stop at their next completed checkpoint, and any still running in $StopGraceMinutes minutes is killed"
            foreach ($job in $running.Values) { Set-TlcStopMarker $job.Marker 'stop requested by run-mr2-durability' }
        }

        foreach ($job in @($running.Values)) {
            if ($job.Process.HasExited) { continue }
            if ($stopping -and $stopClock.Elapsed.TotalMinutes -ge $StopGraceMinutes) {
                Log "mr2: killing check $(Get-Label $job.Item) $StopGraceMinutes minutes after the stop request"
                Stop-TraceCheck $job 'stop'
            } elseif ($CheckTimeoutMinutes -gt 0 -and $job.Clock.Elapsed.TotalMinutes -ge $CheckTimeoutMinutes) {
                Log "mr2: killing check $(Get-Label $job.Item) after the $CheckTimeoutMinutes minute check timeout"
                Stop-TraceCheck $job 'timeout'
            }
        }

        foreach ($name in @($running.Keys)) {
            $job = $running[$name]
            if (-not $job.Process.HasExited) { continue }
            $running.Remove($name)
            $item = $job.Item
            $out = Join-Path $tlcDir "$name.out"
            $code = $job.Process.ExitCode
            $outcome = Get-Outcome $out
            $elapsed = [int]$job.Clock.Elapsed.TotalSeconds
            $base = if ($job.BaseDepth) { [Math]::Max([int64]0, $job.BaseDepth - 1) } else { [int64]0 }
            if ($job.Killed -eq 'stop') {
                $stopped++
                Log "mr2: stopped by kill $(Get-Label $item) events=$($item.Events) elapsed=${elapsed}s; it resumes from its last completed checkpoint on the next run"
            } elseif ($job.Killed -eq 'timeout') {
                $members = if ($item.Members) { $item.Members } else { @($item) }
                $timedOut += $members.Count
                foreach ($member in $members) {
                    Remove-Item -LiteralPath (Join-Path $failureDir "$($member.Name).json") -ErrorAction SilentlyContinue
                    Write-Json (Join-Path $timeoutDir "$($member.Name).json") ([ordered]@{
                        trace = $member.Name; events = $member.Events; source = $member.Source; thread = $member.Thread
                        family = if ($item.Members) { $name } else { $null }
                        depth = Get-Depth $name; elapsed_seconds = $elapsed; timeout_minutes = $CheckTimeoutMinutes
                        finished = [DateTimeOffset]::UtcNow.ToString('o'); commit = $head; model = $model
                    })
                }
                Log "mr2: timed out $(Get-Label $item) events=$($item.Events) depth=$(Get-Depth $name) elapsed=${elapsed}s thread=$($item.Thread); it is queued last on the next run"
            } elseif ($code -eq 3 -or $outcome -eq 'STOPPED') {
                if ($job.Restart) {
                    $item.CheckpointWorkers = $item.Slots
                    $item.Restarted = $true
                    $queue.Add($item)
                    $restarts++
                    Log "mr2: restarting slow $(Get-Label $item) from checkpoint; it is requeued"
                    continue
                }
                $stopped++
                Log "mr2: stopped at checkpoint $(Get-Label $item) events=$($item.Events); it resumes on the next run"
            } elseif ($item.Members) {
                $reached = Get-EndsReached $out
                $states = Get-DistinctStates $out
                $missed = [Collections.Generic.List[object]]::new()
                $reachedEvents = [int64]0
                for ($i = 0; $i -lt $item.Members.Count; $i++) {
                    if ($reached.Contains($item.Ends[$i])) {
                        Write-Pass $item.Members[$i] $states $elapsed $name
                        $reachedEvents += $item.Members[$i].Events
                    } else {
                        $missed.Add($item.Members[$i])
                    }
                }
                $gainedEvents += [Math]::Max([int64]0, $reachedEvents - $base)
                Log "mr2: family finished family=$name outcome=$outcome exit=$code reached=$($item.Members.Count - $missed.Count)/$($item.Members.Count) elapsed=${elapsed}s output=$out"
                foreach ($member in $missed) {
                    # Only a completed check that missed an end implicates the merge if the member
                    # then passes alone; a check that ended in an error reached what it reached.
                    $member.FromFamily = if ($code -eq 0 -and $outcome -eq 'PASS') { $name } else { $null }
                    $queue.Add($member)
                    Log "mr2:   re-checking alone trace=$($member.Name) events=$($member.Events) thread=$($member.Thread); its end was not reached in the family"
                }
            } elseif ($code -eq 0 -and $outcome -eq 'PASS') {
                $gainedEvents += $item.Events - $base
                Write-Pass $item (Get-DistinctStates $out) $elapsed $null
                if ($item.FromFamily) {
                    $defects++
                    Write-Json (Join-Path $defectDir "$name.json") ([ordered]@{
                        trace = $name; family = $item.FromFamily; events = $item.Events; thread = $item.Thread
                        trace_file = $item.Trace; family_trace = Join-Path $familyDir "$($item.FromFamily).ndjson"
                        family_output = Join-Path $tlcDir "$($item.FromFamily).out"
                        finished = [DateTimeOffset]::UtcNow.ToString('o'); commit = $head; model = $model
                    })
                    Log "mr2: MERGE DEFECT trace=$name passed alone but family=$($item.FromFamily) did not reach its end; see $(Join-Path $defectDir "$name.json")"
                }
            } else {
                $failed++
                $kind = if ($outcome -eq 'TraceAccepted') { 'rejected' } else { 'error' }
                Write-Json (Join-Path $failureDir "$name.json") ([ordered]@{
                    trace = $name; kind = $kind; outcome = $outcome; exit = $code; events = $item.Events
                    source = $item.Source; thread = $item.Thread; trace_file = $item.Trace; tlc_output = $out
                    finished = [DateTimeOffset]::UtcNow.ToString('o'); commit = $head; model = $model
                })
                Log "mr2: FAILED ($kind) trace=$name outcome=$outcome exit=$code events=$($item.Events) thread=$($item.Thread) output=$out trace_file=$($item.Trace)"
            }
        }

        while (-not $stopping -and $queue.Count -gt 0) {
            $item = Get-Mr2NextJob $queue $running $Jobs
            if (-not $item) { break }
            $running[$item.Name] = Start-TraceCheck $item
        }

        if ($clock.Elapsed.TotalSeconds -ge $nextProgress) {
            $nextProgress = $clock.Elapsed.TotalSeconds + $ProgressSeconds
            $activeEvents = [int64]0
            $activeGain = [int64]0
            $lines = foreach ($job in $running.Values) {
                $depth = Get-Depth $job.Item.Name
                if ($depth) {
                    if ($null -eq $job.BaseDepth) { $job.BaseDepth = $depth }
                    $activeEvents += [Math]::Max([int64]0, $depth - 1)
                    $activeGain += [Math]::Max([int64]0, $depth - $job.BaseDepth)
                }
                $age = $job.Clock.Elapsed.TotalSeconds
                $rate = Get-Mr2Rate (Join-Path $tlcDir "$($job.Item.Name).out")
                if ($null -ne $rate) { Add-Mr2Rate $job $age $rate }
                if ($RestartAfterMinutes -gt 0 -and $age -ge ($RestartAfterMinutes * 60) -and
                    -not $job.Restart -and -not $job.Item.Restarted -and $job.Item.Depth -lt $checkpointLevelLimit -and
                    (Test-Mr2Slow $job $age $RestartRateFraction $RestartSamples)) {
                    $checkpoint = Get-TlcCheckpoint (Join-Path $tlcDir "$($job.Item.Name).out")
                    if ($checkpoint.path) {
                        $job.Restart = $true
                        Set-TlcStopMarker $job.Marker 'restart requested after a sustained rate decline'
                        Log "mr2: slow $(Get-Label $job.Item) age=${age}s rate=$rate/min; restarting at next checkpoint"
                    }
                }
                "mr2:   active $(Get-Label $job.Item) events=$($job.Item.Events) depth=$(if ($depth) { $depth } else { 'unknown' }) elapsed=$([int]$job.Clock.Elapsed.TotalSeconds)s thread=$($job.Item.Thread)"
            }
            $checked = $passedEvents + $activeEvents
            $minutes = [Math]::Max($clock.Elapsed.TotalMinutes, 1.0 / 60)
            $rate = [Math]::Round(($gainedEvents + $activeGain) / $minutes, 1)
            Log "mr2: progress elapsed=$([int]$clock.Elapsed.TotalSeconds)s passed=$passed/$($items.Count) failed=$failed timed_out=$timedOut active=$($running.Count) queued=$($queue.Count) events_checked=$checked/$totalEvents rate=$rate/min stop_requested=$stopping"
            foreach ($line in $lines) { Log $line }
        }
        Start-Sleep -Milliseconds 500
    }
} finally {
    foreach ($job in $running.Values) {
        if (-not $job.Process.HasExited) {
            Log "mr2: interrupted; killing check $(Get-Label $job.Item), which resumes from its last checkpoint"
            $job.Process.Kill($true)
        }
    }
}

$pending = @($items | Where-Object { -not (Test-Passed $_) })
$failedNames = @($items | Where-Object { Test-Path -LiteralPath (Join-Path $failureDir "$($_.Name).json") } | ForEach-Object Name)
$timedOutNames = @($pending | Where-Object { Test-TimedOut $_ } | ForEach-Object Name)
Write-Json (Join-Path $RunDir 'summary.json') ([ordered]@{
    model = $model; commit = $head; traces = $items.Count; passed = $items.Count - $pending.Count
    failed = $failedNames; timed_out = $timedOutNames; pending = @($pending | ForEach-Object Name)
    families = @($families | ForEach-Object { [ordered]@{ family = $_.Name; members = @($_.Members | ForEach-Object Name) } })
    merge_defects = $defects
    restarts = $restarts
    elapsed_seconds = [int]$clock.Elapsed.TotalSeconds; ended = [DateTimeOffset]::UtcNow.ToString('o')
})
Log "mr2: finished passed=$($items.Count - $pending.Count)/$($items.Count) failed=$($failedNames.Count) timed_out=$($timedOutNames.Count) merge_defects=$defects restarts=$restarts stopped=$stopped elapsed=$([int]$clock.Elapsed.TotalSeconds)s summary=$(Join-Path $RunDir 'summary.json')"
if ($failedNames.Count -gt 0 -or $defects -gt 0) { exit 1 }
if ($pending.Count -gt 0) { exit 3 }
exit 0
