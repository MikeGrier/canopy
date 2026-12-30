# Copyright (c) Michael Grier.
# What the tools that run TLC share: what a TLC output file says happened.

# The published v1.8.0 asset is rolling; pin both its source and its exact build for installation and gates.
. (Join-Path $PSScriptRoot 'TlaModules.ps1')

function Get-PinnedTlcToolchain {
    $pin = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'tlc-toolchain.json') -Raw | ConvertFrom-Json
    return [ordered]@{
        DownloadUrl = $pin.downloadUrl
        Sha256 = $pin.sha256
    }
}

# The JVM arguments every TLC launch shares. TLC re-evaluates a definition substituted for a
# CONSTANT (`C <- Def` in a configuration) at every reference unless aggressiveConstantCaching is
# set (documented in TLC's SpecProcessor); a trace model's tables over thousands of paths are then
# rebuilt on every lookup. Caching reuses the value TLC already computes at startup, which differs
# only for a substituted definition that is itself nondeterministic, such as RandomElement.
# TLC evaluates a recursive definition on the Java stack, many frames per level, and the
# durability contract's crash outcomes recurse once per path, so the default thread stack
# overflows on a crash over a few dozen paths. The 1 GiB reservation, address space committed only as the stack grows, is a stopgap until that
# recursion is bounded by the input's structure rather than its size; -Xss sets the stack of the
# threads TLC evaluates on.
function Get-TlcJvmArguments {
    return @('-Xss1g', '-XX:+UseParallelGC', '-Dtlc2.tool.impl.SpecProcessor.aggressiveConstantCaching=true')
}

# The action splitter reads the raw publication source, including when the requested spec is its checked facade.
function Get-PublicationSourceSpec([string]$spec) {
    $path = Join-Path (Split-Path -Parent $spec) 'SharedPublication.tla'
    if (-not (Test-Path -LiteralPath $path)) {
        throw "publication profiling needs SharedPublication.tla beside the requested spec: $spec"
    }
    return (Resolve-Path -LiteralPath $path).Path
}

# The marker is distinct for a fresh invocation and is reused by a resumable run's checkpoints.
function Write-TlcRunMarker([string]$path, [string]$runId, [bool]$append) {
    if (-not $runId) { return }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $text = "run-tlc: run $runId`n"
    if ($append) { [IO.File]::AppendAllText($path, $text, $utf8) }
    else { [IO.File]::WriteAllText($path, $text, $utf8) }
}

function New-TlcProgress([int]$total) {
    return [hashtable]::Synchronized(@{
        total = $total; started = 0; completed = 0; clock = [Diagnostics.Stopwatch]::StartNew()
    })
}

function Write-TlcProgress($progress, [string]$label, [string]$event) {
    [Threading.Monitor]::Enter($progress.SyncRoot)
    try {
        if ($event -eq 'start') { $progress.started++ }
        elseif ($event -eq 'finish') { $progress.completed++ }
        $started = $progress.started
        $completed = $progress.completed
        $total = $progress.total
        $minutes = [Math]::Max(1.0 / 60, $progress.clock.Elapsed.TotalMinutes)
    } finally {
        [Threading.Monitor]::Exit($progress.SyncRoot)
    }
    $queued = $total - $started
    $active = $started - $completed
    $rate = $completed / $minutes
    Write-Output ('progress: {0} {1}; completed={2} active={3} queued={4} rate={5:N2}/min' -f
        $event, $label, $completed, $active, $queued, $rate)
}

function Write-TlcChildProgress([string]$label, [string]$line) {
    if ($line -match '^(Progress|Starting|Finished|TLC:|Error:|Warning:|run-tlc:)') {
        Write-Output "[$label] $line"
    }
}

# Multiple markers are valid only when a resumed log keeps the same run identity throughout.
function Get-TlcLogRunId([string]$text) {
    $ids = @([regex]::Matches($text, '(?m)^run-tlc: run (\S+)$') |
        ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    if ($ids.Count -eq 1) { return $ids[0] }
    return $null
}

# The stamp is looked up beside its log; the run identifier still decides whether it belongs to it.
function Get-TlcProfileStampPath([string]$outDir, [string]$name) {
    return Join-Path $outDir "profile\$name\stamp.json"
}

# A checkpoint is usable only when TLC reported completion and both state files survived.
function Get-TlcCheckpoint([string]$outFile) {
    $state = @{ candidates = @(); latest = $null; interrupted = $false }
    if (-not (Test-Path -LiteralPath $outFile)) { return $state }
    $pending = $null
    foreach ($line in (Get-Content -LiteralPath $outFile)) {
        if ($line -match '^Checkpointing of run (.+)$') {
            $pending = $Matches[1].Trim()
            $state.latest = $pending
            $state.interrupted = $true
        } elseif ($line -match '^Checkpointing completed at ' -and $pending) {
            $state.candidates += $pending
            $state.interrupted = $false
            $pending = $null
        }
    }
    $state.completed = @($state.candidates | Where-Object {
        (-not $state.interrupted -or $_ -ine $state.latest) -and
        (Test-Path -LiteralPath (Join-Path $_ 'queue.chkpt')) -and
        (Test-Path -LiteralPath (Join-Path $_ 'settings.chkpt'))
    })
    $state.path = if ($state.completed.Count -gt 0) { $state.completed[-1] } else { $null }
    return $state
}

function Test-TlcCheckpointFiles([string]$stateRoot) {
    if (-not (Test-Path -LiteralPath $stateRoot)) { return $false }
    return [bool]@(Get-ChildItem -LiteralPath $stateRoot -Recurse -Force -File -Filter 'queue.chkpt' -ErrorAction SilentlyContinue).Count
}

function Get-TlcStopMarkerTime([string]$path) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $null }
    $item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
    if ($item) { return $item.LastWriteTimeUtc }
    return $null
}

function Set-TlcStopMarker([string]$path, [string]$reason) {
    if (Test-Path -LiteralPath $path) { return }
    $parent = Split-Path -Parent $path
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    [IO.File]::WriteAllText($path, "$reason`n")
}

function Test-TlcCheckpointStop($state, [string]$path) {
    $marker = Get-TlcStopMarkerTime $path
    return ($marker -and $state.checkpoint -eq 'completed' -and $state.checkpointAt -and $state.checkpointAt -ge $marker)
}

function Read-TlcTimedLine($state, [string]$line) {
    if ($line -match '^Progress\((?<depth>\d+)\) at [^:]+:\d\d:\d\d: (?<generated>[\d,]+) states generated(?: \((?<rate>[\d,]+) s/min\))?, (?<distinct>[\d,]+) distinct states found(?: \([^)]+\))?, (?<queue>[\d,]+) states left on queue\.') {
        $state.progress = [ordered]@{
            depth = $Matches.depth; generated = $Matches.generated; distinct = $Matches.distinct
            queued = $Matches.queue; rate = if ($Matches.rate) { "$($Matches.rate)/min" } else { 'unknown' }
        }
        $state.progressAt = [DateTime]::UtcNow
        $state.phase = 'searching'
    } elseif ($line -match '^Starting\.\.\.') {
        $state.phase = 'starting'
    } elseif ($line -match '^Computing initial states') {
        $state.phase = 'initial-states'
    } elseif ($line -match '^Finished computing initial states') {
        $state.phase = 'searching'
    } elseif ($line -match '^Checkpointing of run ') {
        $state.checkpoint = 'started'
    } elseif ($line -match '^Checkpointing completed at ') {
        $state.checkpoint = 'completed'
        $state.checkpointAt = [DateTime]::UtcNow
    } elseif ($line -match '^Model checking completed') {
        $state.phase = 'finished'
    }
}

function Write-TlcTimedLines($state, [string]$stream, [bool]$final) {
    $source = $state.streams[$stream]
    $end = $source.text.IndexOf("`n")
    while ($end -ge 0) {
        $line = $source.text.Substring(0, $end).TrimEnd([char]13)
        Read-TlcTimedLine $state $line
        Write-Output $line
        $source.text = $source.text.Substring($end + 1)
        $end = $source.text.IndexOf("`n")
    }
    if ($final -and $source.text) {
        Read-TlcTimedLine $state $source.text
        Write-Output $source.text
        $source.text = ''
    }
}

function Copy-TlcTimedOutput($state, [IO.FileStream]$source, [IO.FileStream]$destination, [string]$stream, [bool]$final = $false) {
    $inputState = $state.streams[$stream]
    $buffer = [byte[]]::new(65536)
    $read = $source.Read($buffer, 0, $buffer.Length)
    while ($read -gt 0) {
        $destination.Write($buffer, 0, $read)
        $destination.Flush()
        $chars = [char[]]::new($read + 4)
        $count = $inputState.decoder.GetChars($buffer, 0, $read, $chars, 0, $false)
        $inputState.text += [string]::new($chars, 0, $count)
        Write-TlcTimedLines $state $stream $false
        $read = $source.Read($buffer, 0, $buffer.Length)
    }
    if ($final) {
        $chars = [char[]]::new(8)
        $count = $inputState.decoder.GetChars([byte[]]@(), 0, 0, $chars, 0, $true)
        $inputState.text += [string]::new($chars, 0, $count)
        Write-TlcTimedLines $state $stream $true
    }
}

function Write-TlcTimedHeartbeat($state, [IO.FileStream]$destination, [Diagnostics.Stopwatch]$clock, [DateTime]$deadline) {
    $elapsed = [int]$clock.Elapsed.TotalSeconds
    $remaining = [Math]::Max(0, [int]($deadline - [DateTime]::UtcNow).TotalSeconds)
    $depth = $generated = $distinct = $queued = $rate = $age = $checkpointAge = 'unknown'
    if ($state.progress) {
        $depth = $state.progress.depth
        $generated = $state.progress.generated
        $distinct = $state.progress.distinct
        $queued = $state.progress.queued
        $rate = $state.progress.rate
        $age = "$([int]([DateTime]::UtcNow - $state.progressAt).TotalSeconds)s"
    }
    if ($state.checkpointAt) { $checkpointAge = "$([int]([DateTime]::UtcNow - $state.checkpointAt).TotalSeconds)s" }
    $line = "run-tlc: progress elapsed=${elapsed}s remaining=${remaining}s active=1 completed=0 queued=$queued rate=$rate generated=$generated distinct=$distinct depth=$depth tlc_age=$age checkpoint=$($state.checkpoint) checkpoint_age=$checkpointAge phase=$($state.phase) stop_requested=$($state.stopRequested)"
    $bytes = [Text.Encoding]::UTF8.GetBytes("$line`n")
    $destination.Write($bytes, 0, $bytes.Length)
    $destination.Flush()
    Write-Output $line
}

function Invoke-TlcTimedRun([string[]]$javaArguments, [string]$outFile, [string]$spec, [string]$config,
    [double]$minutes, [int]$progressSeconds, [int]$checkpointMinutes, [bool]$resumed, [string]$stopMarker, $status) {
    $state = @{
        streams = @{
            stdout = @{ decoder = [Text.UTF8Encoding]::new($false).GetDecoder(); text = '' }
            stderr = @{ decoder = [Text.UTF8Encoding]::new($false).GetDecoder(); text = '' }
        }
        progress = $null; progressAt = $null
        checkpoint = if ($resumed) { 'completed' } else { 'none' }; checkpointAt = $null
        phase = 'launching'; stopRequested = $false
    }
    if ($stopMarker) { Remove-Item -LiteralPath $stopMarker -Force -ErrorAction SilentlyContinue }
    $startLine = "run-tlc: started spec=$spec config=$config checkpoint_minutes=$checkpointMinutes time_limit_minutes=$minutes progress_seconds=$progressSeconds$(if ($stopMarker) { " stop_marker=$stopMarker" })"
    [IO.File]::AppendAllText($outFile, "$startLine`n")
    Write-Output $startLine
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $errFile = "$outFile.stderr"
    $rawFile = "$outFile.stdout"
    $quoted = $javaArguments | ForEach-Object {
        if ("$_" -match '[\s"]') { '"' + ("$_" -replace '"', '\"') + '"' } else { "$_" }
    }
    $process = Start-Process java -ArgumentList ($quoted -join ' ') -NoNewWindow -PassThru `
        -RedirectStandardOutput $rawFile -RedirectStandardError $errFile
    $null = $process.Handle
    $source = [IO.File]::Open($rawFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    $errorSource = [IO.File]::Open($errFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    $destination = [IO.File]::Open($outFile, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
    try {
        $deadline = [DateTime]::UtcNow.AddMinutes($minutes)
        $nextProgress = $progressSeconds
        while (-not $process.WaitForExit(200)) {
            Copy-TlcTimedOutput $state $source $destination 'stdout'
            Copy-TlcTimedOutput $state $errorSource $destination 'stderr'
            if ([DateTime]::UtcNow -ge $deadline -and $stopMarker) {
                Set-TlcStopMarker $stopMarker "time limit reached: $minutes minutes"
            }
            if ($stopMarker -and (Get-TlcStopMarkerTime $stopMarker)) {
                if (-not $state.stopRequested) {
                    $state.stopRequested = $true
                    $request = "run-tlc: checkpoint stop requested; waiting for the next completed checkpoint marker=$stopMarker"
                    $bytes = [Text.Encoding]::UTF8.GetBytes("$request`n")
                    $destination.Write($bytes, 0, $bytes.Length)
                    $destination.Flush()
                    Write-Output $request
                }
                if (Test-TlcCheckpointStop $state $stopMarker) {
                    $status.stopped = $true
                    $status.checkpoint = $true
                    $process.Kill($true)
                    break
                }
            }
            if ($clock.Elapsed.TotalSeconds -ge $nextProgress) {
                Write-TlcTimedHeartbeat $state $destination $clock $deadline
                $nextProgress += $progressSeconds
            }
            if (-not $stopMarker -and [DateTime]::UtcNow -ge $deadline) {
                $status.stopped = $true
                $process.Kill($true)
                break
            }
        }
        $process.WaitForExit()
        Copy-TlcTimedOutput $state $source $destination 'stdout' $true
        Copy-TlcTimedOutput $state $errorSource $destination 'stderr' $true
    } finally {
        if (-not $process.HasExited) { $process.Kill($true); $process.WaitForExit() }
        $source.Dispose()
        $errorSource.Dispose()
        $destination.Dispose()
        Remove-Item -LiteralPath $rawFile -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $errFile -ErrorAction SilentlyContinue
    }
    $status.code = $process.ExitCode
    if ($status.stopped) {
        $stopLine = if ($status.checkpoint) {
            "run-tlc: stopped at checkpoint requested by marker=$stopMarker (time_limit_minutes=$minutes); no violation reported"
        } else {
            "run-tlc: stopped at the time limit of $minutes minutes with no violation reported"
        }
        [IO.File]::AppendAllText($outFile, "$stopLine`n")
        Write-Output $stopLine
        $status.code = 3
    }
}

# The outcome TLC's output records: PASS, the name of the first violated invariant or
# property, DEADLOCK when it found a state with no successor, STOPPED when run-tlc.ps1 stopped it
# at its time limit with none reported, NO-OUTPUT when TLC never wrote one, or OTHER for anything
# else (a parse error).
function Get-Outcome([string]$outFile) {
    if (-not (Test-Path -LiteralPath $outFile)) { return 'NO-OUTPUT' }
    $postcondition = Select-String -LiteralPath $outFile -Pattern '^Error: Postcondition (\S+)(?: at .*)? is false' |
        Select-Object -First 1
    if ($postcondition) { return $postcondition.Matches[0].Groups[1].Value }
    # TLC names a violated action property by its source location, not its name.
    $located = Select-String -LiteralPath $outFile -Pattern '^Error: (?:Action )?[Pp]roperty line (\d+), col \d+ to line \d+, col \d+ of module (\S+) is violated' |
        Select-Object -First 1
    if ($located) { return Get-DefinitionAt $outFile $located.Matches[0].Groups[2].Value ([int]$located.Matches[0].Groups[1].Value) }
    $violated = Select-String -LiteralPath $outFile -Pattern '^Error: .* (\S+) is violated' |
        Select-Object -First 1
    if ($violated) { return $violated.Matches[0].Groups[1].Value }
    $temporal = Select-String -LiteralPath $outFile -Pattern '^Error: Temporal property (\S+) was violated' |
        Select-Object -First 1
    if ($temporal) { return $temporal.Matches[0].Groups[1].Value }
    $deadlock = Select-String -LiteralPath $outFile -Pattern '^Error: Deadlock reached\.' |
        Select-Object -First 1
    if ($deadlock) { return 'DEADLOCK' }
    $clean = Select-String -LiteralPath $outFile -Pattern 'No error has been found' |
        Select-Object -First 1
    if ($clean) { return 'PASS' }
    $stopped = Select-String -LiteralPath $outFile -Pattern '^(run-tlc|TLC): stopped at (the time limit|checkpoint)' |
        Select-Object -First 1
    if ($stopped) { return 'STOPPED' }
    return 'OTHER'
}

# The name of the definition in module $module that holds line $line, read from the file TLC
# parsed for it; the module's name when that file cannot be found.
function Get-DefinitionAt([string]$outFile, [string]$module, [int]$line) {
    $parsed = Select-String -LiteralPath $outFile -Pattern ('^Parsing file (.*[\\/]' + [regex]::Escape($module) + '\.tla)$') |
        Select-Object -First 1
    if (-not $parsed) { return $module }
    $path = $parsed.Matches[0].Groups[1].Value
    if (-not (Test-Path -LiteralPath $path)) { return $module }
    $lines = @(Get-Content -LiteralPath $path)
    for ($i = [Math]::Min($line, $lines.Count) - 1; $i -ge 0; $i--) {
        if ($lines[$i] -match '^([A-Za-z_]\w*)\s*(\(.*\))?\s*==') { return $Matches[1] }
    }
    return $module
}

# A SHA-256 over every .tla and .cfg file in $specDir and the given tool files, each hashed with
# its repository-relative path, in path order. Two results stamped with the same fingerprint were
# produced from the same model and the same tooling.
function Get-ModelFingerprint([string]$repoRoot, [string]$specDir, [string[]]$toolFiles) {
    $files = @(
        Get-ChildItem -LiteralPath $specDir -File |
            Where-Object { $_.Extension -in @('.tla', '.cfg') }
        Get-Item -LiteralPath $toolFiles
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
