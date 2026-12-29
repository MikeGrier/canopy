# Copyright (c) Michael Grier
#
# tools/run-tlc.ps1 -- model-check one TLA+ spec with TLC and fail on any violation.
#
# Usage:
#   pwsh tools/run-tlc.ps1 -Spec crates/canopy/spec/PointerPublication.tla
#   pwsh tools/run-tlc.ps1 -Spec <spec.tla> -Config <other.cfg> -Workers 4 -HeapGB 8
#   pwsh tools/run-tlc.ps1 -Spec <spec.tla> -Config <other.cfg> -Depth 20
#   pwsh tools/run-tlc.ps1 -Spec <SharedPublicationCheck.tla> -Profile -ProfileEvery 10000
#   pwsh tools/run-tlc.ps1 -Spec <spec.tla> -Config <other.cfg> -TimeLimitMinutes 30
#   pwsh tools/run-tlc.ps1 -Spec <spec.tla> -Config <other.cfg> -Simulate -Depth 400 -TimeLimitMinutes 30
#
# The config defaults to the spec's sibling `.cfg`. TLC's full output goes to
# .scratch/tlc/<config-name>.out and its state files under .scratch/tlc/states/<config-name>,
# so nothing is written beside the spec. Each configuration has its own state root because
# TLC's -cleanup deletes the whole root when a run starts: a shared root would delete the files
# of any other run still going, a multi-day closure's disk queue among them.
# A module absent beside a spec is resolved across sibling crates/*/spec directories and passed
# to TLC as TLA-Library; duplicate names are an error, and standard modules stay with TLC.
# -HeapGB caps the JVM's heap; without it Java takes its
# default, a quarter of physical memory. -Depth N stops the breadth-first search at TLC's depth N --
# behaviours of at most N states, the initial state counting as depth 1 -- so the distinct count is
# that of every state within N, for fixed-depth comparisons. TLC checks invariants and action
# properties on every successor it generates, as it does past any constraint, so a violation one
# step past N is reported too. It is a bounded run, not a closure, and a configuration that checks
# a liveness property is refused, since a truncated graph decides nothing about one.
# -Profile writes a stamp (model fingerprint, TLC, JDK, settings) under
# .scratch/tlc/profile/<config-name>/ when the run starts, and summarizes the log when TLC exits;
# for a run stopped before that, run tools/tlc-profile-summary.ps1 on the log. A run identifier
# in the log binds its stamp; a later non-profile run cannot inherit it.
# -TimeLimitMinutes M stops TLC after M minutes; a breadth-first run stopped there has still checked
# every state shallower than the depth it reached, so it finds defects without being a closure. Its
# output is teed live to the terminal and log. -ProgressSeconds reports a heartbeat even when TLC
# is silent (default 15 seconds); it names the latest TLC state counts when available. -Simulate runs TLC's
# random simulation instead of a breadth-first search: walks of at most -Depth states (TLC's default
# 100 when -Depth is 0), from -Seed when given. It reaches far deeper than a breadth-first run and
# proves nothing, so it needs a time limit and is refused with -Profile or a liveness property.
#
# Exit code is TLC's own: 0 when every invariant and property holds, non-zero
# for a violation, a deadlock, or a parse or semantic error -- so a spec check
# can gate a milestone the way `cargo test` does. A run stopped at its time limit with no
# violation exits 3, so it can never be read as a pass.
#
# Requires a JDK (11+) on PATH and tla2tools.jar; see the "TLA+ / TLC" section
# of .github/instructions/tla.instructions.md for the pinned versions.

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Spec,
    [string]$Config,
    [string]$Workers = 'auto',
    [int]$HeapGB = 0,
    [int]$Depth = 0,
    [switch]$Profile,
    [ValidateSet('all', 'coverage', 'sampling')]
    [string]$ProfileInstruments = 'all',
    [int]$ProfileEvery = 10000,
    [int]$CoverageMinutes = 1,
    [double]$TimeLimitMinutes = 0,
    [int]$ProgressSeconds = 15,
    [switch]$Simulate,
    [string]$Seed,
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar')
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')

if (-not (Test-Path -LiteralPath $Spec)) {
    Write-Error "spec not found: $Spec"
    exit 2
}
if (-not $Config) {
    $Config = [System.IO.Path]::ChangeExtension($Spec, '.cfg')
}
if (-not (Test-Path -LiteralPath $Config)) {
    Write-Error "config not found: $Config"
    exit 2
}
if (-not (Test-Path -LiteralPath $Jar)) {
    Write-Error "tla2tools.jar not found at $Jar; see .github/instructions/tla.instructions.md"
    exit 2
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    Write-Error 'java not found on PATH; see .github/instructions/tla.instructions.md'
    exit 2
}
if ($Depth -lt 0) {
    Write-Error "-Depth must be non-negative: $Depth" -ErrorAction Continue
    exit 2
}
if ($ProfileEvery -lt 1) {
    Write-Error "-ProfileEvery must be positive: $ProfileEvery" -ErrorAction Continue
    exit 2
}
if ($CoverageMinutes -lt 1) {
    Write-Error "-CoverageMinutes must be positive: $CoverageMinutes" -ErrorAction Continue
    exit 2
}
if ($TimeLimitMinutes -lt 0) {
    Write-Error "-TimeLimitMinutes must be non-negative: $TimeLimitMinutes" -ErrorAction Continue
    exit 2
}
if ($ProgressSeconds -lt 1) {
    Write-Error "-ProgressSeconds must be positive: $ProgressSeconds" -ErrorAction Continue
    exit 2
}
if ($Simulate -and $TimeLimitMinutes -eq 0) {
    Write-Error '-Simulate runs until stopped, so it needs -TimeLimitMinutes' -ErrorAction Continue
    exit 2
}
if ($Simulate -and $Profile) {
    Write-Error '-Simulate cannot be profiled: the profile summary reads a breadth-first log' -ErrorAction Continue
    exit 2
}
if ($Seed -and -not $Simulate) {
    Write-Error '-Seed applies only to -Simulate' -ErrorAction Continue
    exit 2
}
# The exit code of a run stopped at -TimeLimitMinutes with no violation; TLC uses none below 10
# for an outcome.
$StoppedAtTimeLimit = 3

$repoRoot = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $repoRoot '.scratch\tlc'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$name = [System.IO.Path]::GetFileNameWithoutExtension($Config)
$outFile = Join-Path $outDir "$name.out"
$runId = [guid]::NewGuid().ToString()
$stopped = $false
$stampPath = Get-TlcProfileStampPath $outDir $name

$specPath = (Resolve-Path -LiteralPath $Spec).Path
$configPath = (Resolve-Path -LiteralPath $Config).Path
$specDir = Split-Path -Parent $specPath
$specModule = [IO.Path]::GetFileNameWithoutExtension($specPath)
$tlcLibraries = @(Get-TlaLibraries $specDir $specModule)
$externalModules = @(Get-TlaModuleFiles $specDir $specModule | ForEach-Object { $_.FullName })
if ($Profile) {
    $profileRoot = Join-Path $outDir "profile\$name"
    New-Item -ItemType Directory -Force -Path $profileRoot | Out-Null
    $generator = @(
        '-Spec', (Get-PublicationSourceSpec $specPath),
        '-Config', $configPath,
        '-OutputDirectory', $profileRoot
    )
    if ($ProfileInstruments -in @('all', 'sampling')) {
        $generator += @('-Profile', '-ProfileEvery', $ProfileEvery)
    }
    & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'gen-split-next.ps1') @generator
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $specPath = if ($ProfileInstruments -in @('all', 'sampling')) {
        Join-Path $profileRoot 'SharedPublicationProfile.tla'
    } else {
        Join-Path $profileRoot 'SharedPublicationCheckSplit.tla'
    }
    $configPath = Join-Path $profileRoot ([IO.Path]::GetFileName($configPath))

    # The stamp tlc-profile-summary.ps1 copies into the summary: what model and toolchain the run
    # checked, taken when it starts, so an edit made while a multi-day run is going cannot change it.
    $originalSpec = (Resolve-Path -LiteralPath $Spec).Path
    $javaVersion = (& java -version 2>&1 | Select-Object -First 1).ToString()
    $stamp = [ordered]@{
        runId = $runId
        config = [IO.Path]::GetRelativePath($repoRoot, (Resolve-Path -LiteralPath $Config).Path).Replace('\', '/')
        spec = [IO.Path]::GetRelativePath($repoRoot, $originalSpec).Replace('\', '/')
        modelFingerprint = Get-ModelFingerprint $repoRoot (Split-Path -Parent $originalSpec) (@(
            $PSCommandPath
            (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
            (Join-Path $PSScriptRoot 'lib/TlaModules.ps1')
            (Join-Path $PSScriptRoot 'gen-split-next.ps1')
            (Join-Path $PSScriptRoot 'tlc-profile-summary.ps1')
        ) + $externalModules)
        tlcSha256 = (Get-FileHash -LiteralPath $Jar -Algorithm SHA256).Hash
        jdkMajor = if ($javaVersion -match 'version\s+"(?<major>\d+)') { [int]$Matches.major } else { $null }
        jdkVersion = $javaVersion
        workers = $Workers
        heapGB = $HeapGB
        depth = $Depth
        instruments = $ProfileInstruments
        profileEvery = $ProfileEvery
        coverageMinutes = $CoverageMinutes
        startedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
    }
}

# TLC's own -depth bounds only simulation; a breadth-first run ignores it. The bound is therefore a
# state constraint on TLC's level, conjoined with the configuration's own, in a generated module
# that extends the specification. A constraint keeps TLC from exploring a state past the bound
# without making the states at the bound deadlocks.
if ($Depth -gt 0 -and -not $Simulate) {
    $boundModule = 'TlcDepthBound'
    if ($specModule -eq $boundModule -or (Test-Path -LiteralPath (Join-Path $specDir "$boundModule.tla"))) {
        Write-Error "a module named $boundModule beside the spec would replace the depth bound: $specPath" -ErrorAction Continue
        exit 2
    }
    $depthRoot = Join-Path $outDir "depth\$name"
    New-Item -ItemType Directory -Force -Path $depthRoot | Out-Null
    $utf8 = New-Object Text.UTF8Encoding($false)
    $boundLines = @(
        '\* Copyright (c) Michael Grier.',
        "---- MODULE $boundModule ----",
        '\* Generated by tools/run-tlc.ps1 -Depth.',
        "EXTENDS $specModule, TLC",
        "WithinDepthBound == TLCGet(`"level`") <= $Depth",
        '===='
    )
    [IO.File]::WriteAllText((Join-Path $depthRoot "$boundModule.tla"), (($boundLines -join "`n") + "`n"), $utf8)
    $boundConfig = Join-Path $depthRoot ([IO.Path]::GetFileName($configPath))
    $configText = [IO.File]::ReadAllText($configPath).TrimEnd() + "`nCONSTRAINT WithinDepthBound`n"
    [IO.File]::WriteAllText($boundConfig, $configText, $utf8)
    $tlcLibraries += $specDir
    $specPath = Join-Path $depthRoot "$boundModule.tla"
    $configPath = $boundConfig
}
$tlcLibrary = if ($tlcLibraries.Count -gt 0) { $tlcLibraries -join [IO.Path]::PathSeparator } else { $null }

if ($Profile) {
    $stampJson = ($stamp | ConvertTo-Json) -replace "`r`n", "`n"
    [IO.File]::WriteAllText($stampPath, "$stampJson`n", (New-Object Text.UTF8Encoding($false)))
}

# The marker precedes TLC's output in both ordinary and timed runs, including when profiling is off.
Write-TlcRunMarker $outFile $runId $false
$progressStreams = @{
    stdout = @{ decoder = [Text.UTF8Encoding]::new($false).GetDecoder(); text = '' }
    stderr = @{ decoder = [Text.UTF8Encoding]::new($false).GetDecoder(); text = '' }
}
$lastTlcProgress = $null
$lastTlcProgressAt = $null
function Read-TlcRunProgress([string]$line) {
    if ($line -match '^Progress\((?<depth>\d+)\) at [^:]+:\d\d:\d\d: (?<generated>[\d,]+) states generated(?: \((?<rate>[\d,]+) s/min\))?, (?<distinct>[\d,]+) distinct states found(?: \([^)]+\))?, (?<queue>[\d,]+) states left on queue\.') {
        $script:lastTlcProgress = [ordered]@{
            depth = $Matches.depth; generated = $Matches.generated; distinct = $Matches.distinct
            queued = $Matches.queue; rate = if ($Matches.rate) { "$($Matches.rate)/min" } else { 'unknown' }
        }
        $script:lastTlcProgressAt = [DateTime]::UtcNow
    }
}
function Write-TlcRunLines([string]$stream, [bool]$final) {
    $state = $script:progressStreams[$stream]
    $end = $state.text.IndexOf("`n")
    while ($end -ge 0) {
        $line = $state.text.Substring(0, $end).TrimEnd([char]13)
        Read-TlcRunProgress $line
        Write-Output $line
        $state.text = $state.text.Substring($end + 1)
        $end = $state.text.IndexOf("`n")
    }
    if ($final -and $state.text) {
        Read-TlcRunProgress $state.text
        Write-Output $state.text
        $state.text = ''
    }
}
function Copy-TlcRunOutput([IO.FileStream]$source, [IO.FileStream]$destination, [string]$stream, [bool]$final = $false) {
    $state = $script:progressStreams[$stream]
    $buffer = [byte[]]::new(65536)
    $read = $source.Read($buffer, 0, $buffer.Length)
    while ($read -gt 0) {
        $destination.Write($buffer, 0, $read)
        $destination.Flush()
        $chars = [char[]]::new($read + 4)
        $count = $state.decoder.GetChars($buffer, 0, $read, $chars, 0, $false)
        $state.text += [string]::new($chars, 0, $count)
        Write-TlcRunLines $stream $false
        $read = $source.Read($buffer, 0, $buffer.Length)
    }
    if ($final) {
        $chars = [char[]]::new(8)
        $count = $state.decoder.GetChars([byte[]]@(), 0, 0, $chars, 0, $true)
        $state.text += [string]::new($chars, 0, $count)
        Write-TlcRunLines $stream $true
    }
}
function Write-TlcRunHeartbeat([IO.FileStream]$destination, [Diagnostics.Stopwatch]$clock, [DateTime]$deadline) {
    $elapsed = [int]$clock.Elapsed.TotalSeconds
    $remaining = [Math]::Max(0, [int]($deadline - [DateTime]::UtcNow).TotalSeconds)
    $depth = $generated = $distinct = $queued = $rate = $age = 'unknown'
    if ($script:lastTlcProgress) {
        $depth = $script:lastTlcProgress.depth
        $generated = $script:lastTlcProgress.generated
        $distinct = $script:lastTlcProgress.distinct
        $queued = $script:lastTlcProgress.queued
        $rate = $script:lastTlcProgress.rate
        $age = "$([int]([DateTime]::UtcNow - $script:lastTlcProgressAt).TotalSeconds)s"
    }
    $line = "run-tlc: progress elapsed=${elapsed}s remaining=${remaining}s active=1 completed=0 queued=$queued rate=$rate generated=$generated distinct=$distinct depth=$depth tlc_age=$age"
    $bytes = [Text.Encoding]::UTF8.GetBytes("$line`n")
    $destination.Write($bytes, 0, $bytes.Length)
    $destination.Flush()
    Write-Output $line
}

# TLC resolves EXTENDS against the spec's directory, so run from there; a depth-bounded run's
# generated module finds the specification through TLA-Library.
Push-Location (Split-Path -Parent $specPath)
try {
    $jvm = @('-XX:+UseParallelGC')
    if ($HeapGB -gt 0) { $jvm += "-Xmx$($HeapGB)g" }
    if ($tlcLibrary) { $jvm += "-DTLA-Library=$tlcLibrary" }
    $tlc = @()
    if ($Profile -and $ProfileInstruments -in @('all', 'coverage')) {
        $tlc += @('-coverage', $CoverageMinutes)
    }
    if ($Simulate) {
        $tlc += '-simulate'
        if ($Depth -gt 0) { $tlc += @('-depth', $Depth) }
        if ($Seed) { $tlc += @('-seed', $Seed) }
    }
    $arguments = @($jvm) + @('-cp', $Jar, 'tlc2.TLC') + $tlc + @(
        '-config', $configPath,
        '-workers', $Workers,
        '-metadir', (Join-Path $outDir "states\$name"),
        '-cleanup',
        '-noGenerateSpecTE',
        $specPath
    )
    if ($TimeLimitMinutes -gt 0) {
        $startLine = "run-tlc: started spec=$specPath config=$configPath time_limit_minutes=$TimeLimitMinutes progress_seconds=$ProgressSeconds"
        [IO.File]::AppendAllText($outFile, "$startLine`n")
        Write-Output $startLine
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $errFile = "$outFile.stderr"
        $rawFile = "$outFile.stdout"
        $quoted = $arguments | ForEach-Object {
            if ("$_" -match '[\s"]') { '"' + ("$_" -replace '"', '\"') + '"' } else { "$_" }
        }
        $process = Start-Process java -ArgumentList ($quoted -join ' ') -NoNewWindow -PassThru `
            -RedirectStandardOutput $rawFile -RedirectStandardError $errFile
        # The exit code is only retained once the handle has been opened.
        $null = $process.Handle
        $source = [IO.File]::Open($rawFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $errorSource = [IO.File]::Open($errFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $destination = [IO.File]::Open($outFile, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        try {
            $deadline = [DateTime]::UtcNow.AddMinutes($TimeLimitMinutes)
            $nextProgress = $ProgressSeconds
            while (-not $process.WaitForExit(200)) {
                Copy-TlcRunOutput $source $destination 'stdout'
                Copy-TlcRunOutput $errorSource $destination 'stderr'
                if ($clock.Elapsed.TotalSeconds -ge $nextProgress) {
                    Write-TlcRunHeartbeat $destination $clock $deadline
                    $nextProgress += $ProgressSeconds
                }
                if ([DateTime]::UtcNow -ge $deadline) {
                    $stopped = $true
                    $process.Kill($true)
                    break
                }
            }
            $process.WaitForExit()
            Copy-TlcRunOutput $source $destination 'stdout' $true
            Copy-TlcRunOutput $errorSource $destination 'stderr' $true
        } finally {
            $source.Dispose()
            $errorSource.Dispose()
            $destination.Dispose()
            Remove-Item -LiteralPath $rawFile -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $errFile -ErrorAction SilentlyContinue
        }
        $code = $process.ExitCode
        if ($stopped) {
            $stopLine = "run-tlc: stopped at the time limit of $TimeLimitMinutes minutes with no violation reported"
            [IO.File]::AppendAllText($outFile, "$stopLine`n")
            Write-Output $stopLine
            $code = $StoppedAtTimeLimit
        }
    } else {
        & java @arguments 2>&1 | Tee-Object -FilePath $outFile -Append
        $code = $LASTEXITCODE
    }
}
finally {
    Pop-Location
}

if (($Depth -gt 0 -or $Simulate) -and (Select-String -LiteralPath $outFile -Pattern '^Implied-temporal checking' -Quiet)) {
    Write-Error "A bounded run cannot check a liveness property: a truncated graph or a finite walk decides nothing about one, so the verdict on $Config means nothing. Use a configuration without one." -ErrorAction Continue
    $code = 2
}

if ($Profile) {
    & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'tlc-profile-summary.ps1') `
        -InputPath $outFile -ProfileEvery $ProfileEvery
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if ($stopped -and $code -eq $StoppedAtTimeLimit) {
    Write-Host "TLC: stopped at the time limit with no violation reported, not a closure ($Config). Output: $outFile"
} elseif ($code -eq 0 -and $Simulate) {
    Write-Host "TLC: no violations in the simulated walks, not a closure ($Config). Output: $outFile"
} elseif ($code -eq 0 -and $Depth -gt 0) {
    Write-Host "TLC: no violations within depth $Depth, a bounded run and not a closure ($Config). Output: $outFile"
} elseif ($code -eq 0) {
    Write-Host "TLC: no violations ($Config). Output: $outFile"
} else {
    Write-Host "TLC: exit code $code ($Config). Output: $outFile"
}
exit $code
