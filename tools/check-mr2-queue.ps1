# Copyright (c) Michael Grier.

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib/Mr2Queue.ps1')
. (Join-Path $PSScriptRoot 'lib/Mr2Progress.ps1')

function Check([string]$name, [bool]$holds) {
    if ($holds) { Write-Output "ok $name" }
    else { $script:failed++; Write-Output "FAIL $name" }
}
function Item([string]$name, [int]$members = 0, [int]$slots = 1, $checkpoint = $null, [int]$depth = 0) {
    [pscustomobject]@{ Name = $name; Members = if ($members) { @(1..$members) } else { $null }; Slots = $slots; CheckpointWorkers = $checkpoint; Depth = $depth }
}
function Queue([object[]]$items) {
    $queue = [Collections.Generic.List[object]]::new()
    foreach ($item in $items) { $queue.Add($item) }
    return , $queue
}
function Running([object[]]$jobs) {
    $running = [ordered]@{}
    foreach ($job in $jobs) { $running[$job.Name] = [pscustomobject]@{ Item = $job } }
    return $running
}

$failed = 0
$q = Queue @((Item 'single'), (Item 'family' 8 6))
$r = Running @()
$a = Get-Mr2NextJob $q $r 6
$r[$a.Name] = [pscustomobject]@{ Item = $a }
$b = Get-Mr2NextJob $q $r 6
Check 'a single starts first and the family takes the remaining slots' ($a.Name -eq 'single' -and $b.Name -eq 'family' -and $b.Slots -eq 5 -and $q.Count -eq 0)

$q = Queue @((Item 'family' 8 6), (Item 'single'))
$r = Running @()
$a = Get-Mr2NextJob $q $r 6
$r[$a.Name] = [pscustomobject]@{ Item = $a }
$b = Get-Mr2NextJob $q $r 6
Check 'a head family leaves a slot for a pending single' ($a.Name -eq 'family' -and $a.Slots -eq 5 -and $b.Name -eq 'single')

$q = Queue @((Item 'family' 166 6 6), (Item 'short1'), (Item 'short2'))
$r = Running @((Item 'long'))
$a = Get-Mr2NextJob $q $r 6
$b = Get-Mr2NextJob $q $r 6
Check 'a checkpoint family waiting for fixed slots cannot hold up short jobs' ($a.Name -eq 'short1' -and $b.Name -eq 'short2' -and $q[0].Name -eq 'family')

$q = Queue @((Item 'family' 166 6 3), (Item 'short'))
$r = Running @((Item 'long'))
$a = Get-Mr2NextJob $q $r 6
Check 'a checkpoint family takes exactly its saved worker count' ($a.Name -eq 'family' -and $a.Slots -eq 3 -and $q[0].Name -eq 'short')

$q = Queue @((Item 'family' 8 6))
$r = Running @()
$a = Get-Mr2NextJob $q $r 6
Check 'a family takes all available slots when no single is pending' ($a.Slots -eq 6)

$q = Queue @((Item 'single'), (Item 'family' 8 6))
$r = Running @((Item 'busy'))
$a = Get-Mr2NextJob $q $r 1
Check 'a full scheduler leaves the queue intact' ($null -eq $a -and $q.Count -eq 2)

$q = Queue @((Item 'large-family' 265 6 $null 8978), (Item 'short'))
$r = Running @((Item 'busy1'), (Item 'busy2'), (Item 'busy3'), (Item 'busy4'), (Item 'busy5'))
$a = Get-Mr2NextJob $q $r 6
Check 'a deep many-way family waits for two workers but does not block a fitting single' ($a.Name -eq 'short' -and $q[0].Name -eq 'large-family')

$job = [pscustomobject]@{ Rates = [Collections.Generic.List[object]]::new() }
foreach ($sample in @(@(2100, 100), @(2400, 100), @(2700, 100), @(3000, 40), @(3300, 40), @(3600, 40))) {
    Add-Mr2Rate $job $sample[0] $sample[1]
}
Check 'a sustained rate fall triggers only when compared to an earlier window' (Test-Mr2Slow $job 3600 0.5 3)
Add-Mr2Rate $job 3900 90
Check 'a recovery breaks the slow streak' (-not (Test-Mr2Slow $job 3900 0.5 3))
$job.Rates.Clear()
foreach ($sample in @(@(2100, 100), @(2400, 100), @(2700, 100), @(3000, 80), @(3300, 80), @(3600, 80))) {
    Add-Mr2Rate $job $sample[0] $sample[1]
}
Check 'a moderate decline does not restart' (-not (Test-Mr2Slow $job 3600 0.5 3))
$out = Join-Path $env:TEMP "mr2-rate-$PID.log"
try {
    [IO.File]::WriteAllText($out, "run-tlc: progress rate=900/min`nrun-tlc: started spec=a`nProgress(100) (120 s/min)`n")
    Check 'the rate comes only from the current process' ((Get-Mr2Rate $out) -eq 120)
    [IO.File]::WriteAllText($out, "run-tlc: progress rate=900/min`nrun-tlc: started spec=a`n")
    Check 'a fresh process does not inherit an old rate' ($null -eq (Get-Mr2Rate $out))
} finally { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue }

if ($failed) { exit 1 }
