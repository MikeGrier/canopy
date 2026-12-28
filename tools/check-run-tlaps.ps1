# Copyright (c) Michael Grier.
#
# The strict proof gate must accept proved obligations and reject an unproved one.

[CmdletBinding()]
param([string]$Distro = 'Ubuntu')

$ErrorActionPreference = 'Stop'
$runner = Join-Path $PSScriptRoot 'run-tlaps.ps1'
$pass = Join-Path $PSScriptRoot 'tests\TlapsStrictPass.tla'
$failure = Join-Path $PSScriptRoot 'tests\TlapsStrictFailure.tla'

& pwsh -NoProfile -File $runner -Spec $pass -Distro $Distro | Out-Host
if ($LASTEXITCODE -ne 0) { throw 'strict TLAPS gate rejected a proved fixture' }

$output = & pwsh -NoProfile -File $runner -Spec $failure -Distro $Distro 2>&1
if ($LASTEXITCODE -eq 0) { throw 'strict TLAPS gate accepted an unproved fixture' }
if (($output -join "`n") -notmatch 'Could not prove|obligations failed') {
    throw 'strict TLAPS gate failed for a reason other than the unproved fixture'
}
Write-Host 'strict TLAPS gate: proved fixture accepted; unproved fixture rejected'
