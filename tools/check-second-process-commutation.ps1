# Copyright (c) Michael Grier.
#
# Run the decomposed Apalache ordering obligations for M13-4A.

[CmdletBinding()]
param([int]$HeapGB = 4)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$spec = Join-Path $repoRoot 'crates\canopy\spec\SecondProcessCommutation.tla'
$specDir = Split-Path -Parent $spec
$runner = Join-Path $PSScriptRoot 'run-apalache.ps1'

foreach ($config in @(
    'SecondProcessCommutation-Publication.cfg',
    'SecondProcessCommutation-Transaction.cfg',
    'SecondProcessCommutation-Staging.cfg'
)) {
    & pwsh -NoProfile -File $runner -Spec $spec -Command check `
        -Init CommutationInit -Next CommutationNext -Invariant CommutationObligation `
        -Length 2 -HeapGB $HeapGB -Config (Join-Path $specDir $config)
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

foreach ($control in @('Crash', 'Endpoint')) {
    & pwsh -NoProfile -File $runner -Spec $spec -Command check `
        -Init CommutationInit -Next CommutationNext -Invariant CommutationObligation `
        -Length 2 -HeapGB $HeapGB `
        -Config (Join-Path $specDir "SecondProcessCommutation-Control-$control.cfg")
    if ($LASTEXITCODE -ne 12) {
        throw "The $control mutant did not violate the obligation (exit $LASTEXITCODE)"
    }
    Write-Host "$control mutation failed as required"
}
