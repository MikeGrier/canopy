# Copyright (c) Michael Grier.
#
# Run one M3E projection benchmark. Workers a, b, c and d have distinct output directories and
# optional result branches, so they can run from the same checkout without colliding.

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('a', 'b', 'c', 'd')]
    [string]$Worker,
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar'),
    [int]$HeapGB = 12,
    [double]$TimeLimitMinutes = 240,
    [switch]$List,
    [switch]$PrepareOnly,
    [switch]$Push
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$work = Join-Path $repo ".scratch\m3e\$Worker"
$result = Join-Path $repo "results\m3e\$Worker"
$relative = "results/m3e/$Worker"
New-Item -ItemType Directory -Force -Path $work, $result | Out-Null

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
$fixture = Join-Path $repo "crates\acadia\spec\traces\$($job.Fixture)"
if ((Get-FileHash $fixture -Algorithm SHA256).Hash -ne $job.Hash) { throw "Fixture hash differs: $fixture" }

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

$spec = Join-Path $repo "crates\acadia\spec\$($job.Model).tla"
$log = Join-Path $result 'tlc.log'
$started = [DateTimeOffset]::UtcNow
$clock = [Diagnostics.Stopwatch]::StartNew()
Write-Host "worker=$Worker model=$($job.Model) depth=$($job.Depth) output=$result"
$env:JAVA_TOOL_OPTIONS = '-Xss8m'
& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'run-tlc.ps1') -Spec $spec -Config $config `
    -Workers 1 -HeapGB $HeapGB -TimeLimitMinutes $TimeLimitMinutes -Jar $Jar 2>&1 |
    Tee-Object -FilePath $log
$code = $LASTEXITCODE
$clock.Stop()
$ended = [DateTimeOffset]::UtcNow

. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
. (Join-Path $PSScriptRoot 'lib/Impact.ps1')
$states = Get-DistinctStates $log
$outcome = Get-Outcome $log
$resultData = [ordered]@{
    worker = $Worker; model = $job.Model; depth = $job.Depth; fixture = $job.Fixture
    fixture_sha256 = $job.Hash; events = $count; paths = (Get-Content $prefix -TotalCount 1 | ConvertFrom-Json).paths.Count
    started = $started.ToString('o'); ended = $ended.ToString('o'); elapsed_ms = [int64]$clock.ElapsedMilliseconds
    exit = $code; outcome = $outcome; distinct_states = $states
    commit = (& git -C $repo rev-parse HEAD).Trim(); host = $env:COMPUTERNAME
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
