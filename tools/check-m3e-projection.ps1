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

$ok = @(& pwsh -NoProfile -File $tool -Worker a -Check 2>&1 | ForEach-Object { "$_" })
if ($LASTEXITCODE -ne 0 -or ($ok -join "`n") -notmatch 'preflight: all checks passed') {
    throw "worker preflight failed: $($ok -join "`n")"
}
if (($ok -join "`n") -notmatch 'preflight: ok progress interval -- 15 seconds') {
    throw "worker heartbeat default is missing: $($ok -join "`n")"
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
Write-Output 'M3E worker preflight checks passed.'
