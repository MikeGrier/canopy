# Copyright (c) Michael Grier.
#
# Run one M3E projection benchmark. Workers a, b, c and d have distinct output directories and
# optional result branches, so they can run from the same checkout without colliding.
# Run with -Check to validate the host and pinned tools without starting TLC.
# A completed checkpoint is resumed automatically; -Fresh discards it and starts over.

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('a', 'b', 'c', 'd')]
    [string]$Worker,
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar'),
    [int]$HeapGB = 12,
    [double]$TimeLimitMinutes = 480,
    [int]$ProgressSeconds = 15,
    [int]$CheckpointMinutes = 30,
    [switch]$List,
    [switch]$Check,
    [switch]$PrepareOnly,
    [switch]$Fresh,
    [switch]$Push
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
. (Join-Path $PSScriptRoot 'lib/Impact.ps1')
$work = Join-Path $repo ".scratch\m3e\$Worker"
$runnerOut = Join-Path $work 'tlc'
$stopMarker = Join-Path $runnerOut 'stop-at-checkpoint'
$result = Join-Path $repo "results\m3e\$Worker"
$relative = "results/m3e/$Worker"

$jobs = @{
    a = @{ Model = 'MemFsDurabilityTrace'; Depth = 25; Fixture = 'M3E-25k-memfs.ndjson.gz'; Hash = '98AD740E27E443A9835E07AAD9C38A82F480527920441F742BA168A4D0CB2403' }
    b = @{ Model = 'VfsDurabilityTrace'; Depth = 25; Fixture = 'M3E-25k-vfs.ndjson.gz'; Hash = '5B7664DC044BB832363C76ED7481D2C7C9F69E74166010D4F6CB8F170898D4AB' }
    c = @{ Model = 'VfsDurabilityTrace'; Depth = 50; Fixture = 'M3E-25k-vfs.ndjson.gz'; Hash = '5B7664DC044BB832363C76ED7481D2C7C9F69E74166010D4F6CB8F170898D4AB' }
    d = @{ Model = 'VfsDurabilityTrace'; Depth = 100; Fixture = 'M3E-25k-vfs.ndjson.gz'; Hash = '5B7664DC044BB832363C76ED7481D2C7C9F69E74166010D4F6CB8F170898D4AB' }
}
$job = $jobs[$Worker]
if ($List) {
    Write-Output "worker=$Worker model=$($job.Model) depth=$($job.Depth) fixture=$($job.Fixture)"
    exit 0
}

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
if ($pwsh) {
    $child = CommandOutput $pwsh.Source @('-NoProfile', '-Command', '$PSVersionTable.PSVersion.ToString()')
    $childVersion = if ($child.Exit -eq 0) { $child.Text.Trim() } else { '' }
    Check 'pwsh child' ($childVersion -match '^7\.') "PATH resolves to $($pwsh.Source); child=$childVersion." "child=$childVersion path=$($pwsh.Source)"
}

$git = Get-Command git -ErrorAction SilentlyContinue
Check 'Git' ($null -ne $git) 'Git is required for checkout identity and result pushes; install Git for Windows and reopen the shell.'
if ($git) {
    $gitVersion = CommandOutput $git.Source @('--version')
    Check 'Git version' ($gitVersion.Exit -eq 0) $gitVersion.Text $gitVersion.Text
    $inside = CommandOutput $git.Source @('-C', $repo, 'rev-parse', '--is-inside-work-tree')
    Check 'checkout' ($inside.Exit -eq 0 -and $inside.Text.Trim() -eq 'true') "Run from a Git checkout: $repo." $repo
    $head = CommandOutput $git.Source @('-C', $repo, 'rev-parse', 'HEAD')
    Check 'HEAD' ($head.Exit -eq 0) 'The checkout has no HEAD; fetch the branch before running.' $head.Text.Trim()
}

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

$pinPath = Join-Path $PSScriptRoot 'lib/tlc-toolchain.json'
if (-not (Test-Path -LiteralPath $pinPath)) {
    Check 'TLC pin' $false "Missing $pinPath; restore tools/lib/tlc-toolchain.json from Git."
    exit 2
}
$pin = Get-PinnedTlcToolchain
Check 'TLC jar' (Test-Path -LiteralPath $Jar) "Missing $Jar. Download $($pin.DownloadUrl) to that path." $Jar
if (Test-Path -LiteralPath $Jar) {
    $actual = (Get-FileHash $Jar -Algorithm SHA256).Hash
    Check 'TLC jar SHA-256' ($actual -eq $pin.Sha256) `
        "expected=$($pin.Sha256) actual=$actual. Replace $Jar from $($pin.DownloadUrl); do not use another build." $actual
}

$fixture = Join-Path $repo "crates\acadia\spec\traces\$($job.Fixture)"
Check 'fixture' (Test-Path -LiteralPath $fixture) "Missing $fixture; fetch and check out the pushed benchmark branch." $fixture
if (Test-Path -LiteralPath $fixture) {
    $actual = (Get-FileHash $fixture -Algorithm SHA256).Hash
    Check 'fixture SHA-256' ($actual -eq $job.Hash) "expected=$($job.Hash) actual=$actual. Restore the fixture from Git." $actual
}
$spec = Join-Path $repo "crates\acadia\spec\$($job.Model).tla"
Check 'spec' (Test-Path -LiteralPath $spec) "Missing $spec; fetch and check out the pushed benchmark branch." $spec
Check 'TLC runner' (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'run-tlc-resumable.ps1')) 'Missing tools/run-tlc-resumable.ps1; restore it from Git.'
Check 'heap' ($HeapGB -gt 0) 'HeapGB must be positive.' "$HeapGB GiB"
Check 'time limit' ($TimeLimitMinutes -gt 0) 'TimeLimitMinutes must be positive; use 480 for the eight-hour worker limit.' "$TimeLimitMinutes minutes"
Check 'progress interval' ($ProgressSeconds -gt 0) 'ProgressSeconds must be positive; use 15 for a 15-second heartbeat.' "$ProgressSeconds seconds"
Check 'checkpoint interval' ($CheckpointMinutes -gt 0) 'CheckpointMinutes must be positive; use 30 for a 30-minute checkpoint.' "$CheckpointMinutes minutes"
Check 'stop marker' $true '' $stopMarker
if ($IsWindows) {
    $memory = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB
    Check 'heap fits host' ($HeapGB -le [Math]::Floor($memory * 0.75)) `
        "HeapGB=$HeapGB; host RAM=$([Math]::Round($memory, 1)) GiB. Lower -HeapGB below three quarters of RAM." `
        "host RAM=$([Math]::Round($memory, 1)) GiB"
}

if ($Push -and $git) {
    $name = CommandOutput $git.Source @('-C', $repo, 'config', 'user.name')
    $email = CommandOutput $git.Source @('-C', $repo, 'config', 'user.email')
    Check 'Git identity' ($name.Exit -eq 0 -and $name.Text.Trim() -and $email.Exit -eq 0 -and $email.Text.Trim()) `
        'Set git config user.name and user.email before using -Push.'
    $remote = CommandOutput $git.Source @('-C', $repo, 'remote', 'get-url', 'origin')
    Check 'origin' ($remote.Exit -eq 0 -and $remote.Text.Trim()) 'Add the GitHub origin remote before using -Push.'
    if ($remote.Exit -eq 0) {
        $reachable = CommandOutput $git.Source @('-C', $repo, 'ls-remote', '--exit-code', 'origin', 'HEAD')
        Check 'origin access' ($reachable.Exit -eq 0) 'Cannot read origin; check network access and gh auth login or SSH credentials.'
        $branch = "refs/heads/m3e-results-$Worker"
        $existing = CommandOutput $git.Source @('-C', $repo, 'ls-remote', '--exit-code', 'origin', $branch)
        if ($existing.Exit -eq 0) {
            $remoteHead = ($existing.Text -split '\s+')[0]
            $fetch = CommandOutput $git.Source @('-C', $repo, 'fetch', 'origin', $branch)
            $ancestor = CommandOutput $git.Source @('-C', $repo, 'merge-base', '--is-ancestor', $remoteHead, 'HEAD')
            Check 'result branch' ($fetch.Exit -eq 0 -and $ancestor.Exit -eq 0) "origin/$branch exists and is not an ancestor of HEAD; fetch and switch to it, or use a fresh result branch."
        } elseif ($existing.Exit -ne 2) {
            Check 'result branch' $false "Cannot inspect origin/$branch; check network access and credentials."
        }
    }
}

if ($failures -gt 0) { Write-Output "preflight: $failures failed; no benchmark started."; exit 2 }
if ($Check) { Write-Output "preflight: all checks passed for worker=$Worker"; exit 0 }
New-Item -ItemType Directory -Force -Path $work, $result | Out-Null

$full = Join-Path $work 'full.ndjson'
$prefix = Join-Path $work 'prefix.ndjson'
$input = [IO.File]::OpenRead($fixture)
$gzip = New-Object IO.Compression.GZipStream($input, [IO.Compression.CompressionMode]::Decompress)
$output = [IO.File]::Create($full)
try { $gzip.CopyTo($output) } finally { $gzip.Dispose(); $output.Dispose(); $input.Dispose() }

$writer = [IO.StreamWriter]::new($prefix, $false, [Text.UTF8Encoding]::new($false))
$reader = [IO.StreamReader]::new($full)
$count = 0
try {
    $header = $reader.ReadLine()
    $writer.WriteLine($header)
    while ($count -lt $job.Depth -and $null -ne ($line = $reader.ReadLine())) {
        $writer.WriteLine($line)
        $count++
    }
} finally { $writer.Dispose(); $reader.Dispose() }
if ($count -ne $job.Depth) { throw "The fixture has only $count events; $($job.Depth) requested." }

$config = Join-Path $work 'projection.cfg'
$tracePath = $prefix.Replace('\', '/')
$common = @(
    'CONSTANTS',
    "    TraceFile = `"$tracePath`"",
    '    Paths <- TracePaths',
    '    ParentTable <- TraceParents',
    '    Moves <- TraceMoves'
)
if ($job.Model -eq 'MemFsDurabilityTrace') {
    $common += @('    MaxInodes <- TraceMaxInodes', '    Values <- TraceValues', '    Control = "none"')
} else {
    $common += @('    Staging <- TraceStaging', '    Values <- TraceValues', '    NoStaleData = TRUE', '    Control = "none"')
}
$common += @('SPECIFICATION TraceSpec', 'POSTCONDITION TraceAccepted', 'CHECK_DEADLOCK FALSE')
[IO.File]::WriteAllText($config, (($common -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
if ($PrepareOnly) {
    Write-Output "prepared worker=$Worker events=$count paths=$((Get-Content $prefix -TotalCount 1 | ConvertFrom-Json).paths.Count) config=$config"
    exit 0
}

$log = Join-Path $result 'tlc.log'
$runnerLog = Join-Path $runnerOut 'projection.out'
$manifestFile = Join-Path $runnerOut 'projection.manifest.json'
$started = [DateTimeOffset]::UtcNow
$clock = [Diagnostics.Stopwatch]::StartNew()
$attempt = "worker=$Worker model=$($job.Model) depth=$($job.Depth) time_limit_minutes=$TimeLimitMinutes progress_seconds=$ProgressSeconds checkpoint_minutes=$CheckpointMinutes fresh=$([bool]$Fresh) output=$result"
[IO.File]::AppendAllText($log, "$attempt`n")
Write-Host $attempt
$env:JAVA_TOOL_OPTIONS = '-Xss8m'
$runnerArgs = @('-Spec', $spec, '-Config', $config, '-Workers', '1', '-HeapGB', $HeapGB,
    '-TimeLimitMinutes', $TimeLimitMinutes, '-ProgressSeconds', $ProgressSeconds,
    '-CheckpointMinutes', $CheckpointMinutes, '-StopMarker', $stopMarker, '-OutDir', $runnerOut, '-Jar', $Jar)
if (-not $Fresh) { $runnerArgs += '-AutoResume' }
& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'run-tlc-resumable.ps1') @runnerArgs 2>&1 |
    Tee-Object -FilePath $log -Append
$code = $LASTEXITCODE
$clock.Stop()
$ended = [DateTimeOffset]::UtcNow

. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
. (Join-Path $PSScriptRoot 'lib/Impact.ps1')
$states = Get-DistinctStates $runnerLog
$outcome = Get-Outcome $runnerLog
$checkpoint = Get-TlcCheckpoint $runnerLog
$resumedFrom = $null
if (Test-Path -LiteralPath $manifestFile) {
    $manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
    if ($manifest.resumes -and $manifest.resumes.Count -gt 0) { $resumedFrom = $manifest.resumes[-1].runDir }
}
$resultData = [ordered]@{
    worker = $Worker; model = $job.Model; depth = $job.Depth; fixture = $job.Fixture
    fixture_sha256 = $job.Hash; events = $count; paths = (Get-Content $prefix -TotalCount 1 | ConvertFrom-Json).paths.Count
    started = $started.ToString('o'); ended = $ended.ToString('o'); elapsed_ms = [int64]$clock.ElapsedMilliseconds
    exit = $code; outcome = $outcome; distinct_states = $states
    time_limit_minutes = $TimeLimitMinutes; progress_seconds = $ProgressSeconds; checkpoint_minutes = $CheckpointMinutes
    checkpoint = $checkpoint.path; resumed_from = $resumedFrom; stop_marker = $stopMarker
    commit = (& git -C $repo rev-parse HEAD).Trim(); host = $env:COMPUTERNAME
    powershell = $PSVersionTable.PSVersion.ToString(); java = $javaVersion.Text; tlc_sha256 = $pin.Sha256
}
[IO.File]::WriteAllText((Join-Path $result 'result.json'), (($resultData | ConvertTo-Json -Depth 5) + "`n"), [Text.UTF8Encoding]::new($false))

if ($Push) {
    & git -C $repo add -A -- $relative
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & git -C $repo commit --only -m "M3E projection result: $Worker" -m 'Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>' -- $relative
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & git -C $repo push origin "HEAD:refs/heads/m3e-results-$Worker"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
exit $code
