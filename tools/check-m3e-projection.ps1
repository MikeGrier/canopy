# Copyright (c) Michael Grier.
#
# Check the M3E worker preflight and its actionable failure diagnostics.

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$tool = Join-Path $PSScriptRoot 'run-m3e-projection.ps1'
$scratch = Join-Path $repo '.scratch'
New-Item -ItemType Directory -Force -Path $scratch | Out-Null
. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')

$ok = @(& pwsh -NoProfile -File $tool -Worker a -Check 2>&1 | ForEach-Object { "$_" })
if ($LASTEXITCODE -ne 0 -or ($ok -join "`n") -notmatch 'preflight: all checks passed') {
    throw "worker preflight failed: $($ok -join "`n")"
}
if (($ok -join "`n") -notmatch 'preflight: ok time limit -- 480 minutes') {
    throw "worker time limit default is missing: $($ok -join "`n")"
}
if (($ok -join "`n") -notmatch 'preflight: ok progress interval -- 15 seconds') {
    throw "worker heartbeat default is missing: $($ok -join "`n")"
}
if (($ok -join "`n") -notmatch 'preflight: ok checkpoint interval -- 30 minutes') {
    throw "worker checkpoint default is missing: $($ok -join "`n")"
}
if (($ok -join "`n") -notmatch 'preflight: ok stop marker -- .*m3e.a.tlc.stop-at-checkpoint') {
    throw "worker stop marker is missing: $($ok -join "`n")"
}

$missing = Join-Path $scratch 'm3e-missing.jar'
Remove-Item -LiteralPath $missing -ErrorAction SilentlyContinue
$bad = @(& pwsh -NoProfile -File $tool -Worker a -Check -Jar $missing 2>&1 | ForEach-Object { "$_" })
if ($LASTEXITCODE -ne 2 -or ($bad -join "`n") -notmatch 'TLC jar -- Missing' -or ($bad -join "`n") -notmatch 'https://github.com/tlaplus') {
    throw "missing jar diagnostic failed: $($bad -join "`n")"
}

$wrong = Join-Path $scratch 'm3e-wrong.jar'
[IO.File]::WriteAllText($wrong, 'not the pinned jar')
$bad = @(& pwsh -NoProfile -File $tool -Worker a -Check -Jar $wrong 2>&1 | ForEach-Object { "$_" })
if ($LASTEXITCODE -ne 2 -or ($bad -join "`n") -notmatch 'expected=' -or ($bad -join "`n") -notmatch 'actual=') {
    throw "wrong jar diagnostic failed: $($bad -join "`n")"
}
Remove-Item -LiteralPath $wrong

$checkpointRoot = Join-Path $scratch 'm3e-checkpoint-test'
$first = Join-Path $checkpointRoot 'first'
$second = Join-Path $checkpointRoot 'second'
New-Item -ItemType Directory -Force -Path $first, $second | Out-Null
foreach ($dir in @($first, $second)) {
    [IO.File]::WriteAllText((Join-Path $dir 'queue.chkpt'), '')
    [IO.File]::WriteAllText((Join-Path $dir 'settings.chkpt'), '')
}
$checkpointLog = Join-Path $checkpointRoot 'run.out'
$completed = "Checkpointing of run $first`nCheckpointing completed at first`n"
[IO.File]::WriteAllText($checkpointLog, $completed + "Checkpointing of run $second`n")
$checkpoint = Get-TlcCheckpoint $checkpointLog
if ($checkpoint.path -ne $first -or -not $checkpoint.interrupted) { throw 'a separate intact checkpoint was not selected' }
[IO.File]::WriteAllText($checkpointLog, $completed + "Checkpointing of run $first`n")
$checkpoint = Get-TlcCheckpoint $checkpointLog
if ($checkpoint.path) { throw 'an interrupted checkpoint in the same directory was trusted' }
[IO.File]::WriteAllText($checkpointLog, $completed + "Checkpointing of run $second`nCheckpointing completed at second`n")
$checkpoint = Get-TlcCheckpoint $checkpointLog
if ($checkpoint.path -ne $second -or $checkpoint.interrupted) { throw 'the latest completed checkpoint was not selected' }
$marker = Join-Path $checkpointRoot 'stop-at-checkpoint'
$now = [DateTime]::UtcNow
Set-TlcStopMarker $marker 'test'
[IO.File]::SetLastWriteTimeUtc($marker, $now)
if (Test-TlcCheckpointStop @{ checkpoint = 'completed'; checkpointAt = $now.AddSeconds(-1) } $marker) { throw 'a checkpoint before the marker stopped the run' }
if (-not (Test-TlcCheckpointStop @{ checkpoint = 'completed'; checkpointAt = $now.AddSeconds(1) } $marker)) { throw 'a checkpoint after the marker did not stop the run' }
Remove-Item -LiteralPath $marker
Write-Output 'M3E worker preflight checks passed.'
