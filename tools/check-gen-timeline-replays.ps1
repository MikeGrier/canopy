# Copyright (c) Michael Grier.
# Verify timeline output cleanup and repeatability without touching repository specs.

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$generator = Join-Path $PSScriptRoot 'gen-timeline-replays.ps1'
$work = Join-Path $repoRoot '.scratch/tlc/check-gen-timeline-replays'
$spec = Join-Path $work 'spec'
$timelines = Join-Path $spec 'timelines/Coordination'
$utf8 = New-Object System.Text.UTF8Encoding($false)

if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
New-Item -ItemType Directory -Force -Path $timelines | Out-Null
[IO.File]::WriteAllText((Join-Path $spec 'Coordination.cfg'), "CONSTANTS`n    Dummy = 1`nSPECIFICATION Spec`n", $utf8)
$table = Join-Path $timelines 'T1.psd1'
[IO.File]::WriteAllText($table, "@{ Timeline = 'T1'; Base = 'Coordination'; Steps = @(@{ Id = 'first'; Actions = @('TRUE') }) }`n", $utf8)

& pwsh -NoProfile -File $generator -SpecDirectory $spec *> $null
if ($LASTEXITCODE -ne 0) { throw 'Initial generation failed' }
$module = Join-Path $spec 'ReplayCoordination.tla'
$config = Join-Path $spec 'ReplayCoordination-T1.cfg'
if (-not (Test-Path -LiteralPath $module) -or -not (Test-Path -LiteralPath $config)) { throw 'Initial outputs missing' }
$before = (Get-FileHash -LiteralPath $config -Algorithm SHA256).Hash
& pwsh -NoProfile -File $generator -SpecDirectory $spec *> $null
if ($LASTEXITCODE -ne 0 -or (Get-FileHash -LiteralPath $config -Algorithm SHA256).Hash -ne $before) { throw 'Generation was not idempotent' }

$stale = Join-Path $spec 'ReplayCoordination-T99.cfg'
$unrelated = Join-Path $spec 'ReplayCoordination-Other.cfg'
[IO.File]::WriteAllText($stale, 'stale', $utf8)
[IO.File]::WriteAllText($unrelated, 'keep', $utf8)
& pwsh -NoProfile -File $generator -SpecDirectory $spec *> $null
if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath $stale) -or -not (Test-Path -LiteralPath $unrelated)) { throw 'Stale cleanup was not scoped to timeline configs' }

Remove-Item -LiteralPath $table
& pwsh -NoProfile -File $generator -SpecDirectory $spec *> $null
if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath $config) -or (Test-Path -LiteralPath $module) -or -not (Test-Path -LiteralPath $unrelated)) { throw 'Deleting the last table did not remove its generated outputs' }
& pwsh -NoProfile -File $generator -SpecDirectory $spec *> $null
if ($LASTEXITCODE -ne 0) { throw 'Generation after deleting the last table failed' }
Write-Output 'timeline replay cleanup and idempotence passed'
