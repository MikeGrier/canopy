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
    if ($line -match '^(Progress|Starting|Finished|TLC:|Error:|Warning:|run-tlc: stopped)') {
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
    $stopped = Select-String -LiteralPath $outFile -Pattern '^run-tlc: stopped at the time limit' |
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
