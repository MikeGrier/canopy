# Copyright (c) Michael Grier.
#
# Run the complete M13 quotient-obligation gate.

[CmdletBinding()]
param([int]$HeapGB = 8)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$spec = Join-Path $repoRoot 'crates\canopy\spec\QuotientOverApproximation.tla'
$work = Join-Path $repoRoot '.scratch\apalache\quotient-over-approximation'
$runner = Join-Path $PSScriptRoot 'run-apalache.ps1'
$utf8 = New-Object System.Text.UTF8Encoding($false)
New-Item -ItemType Directory -Force -Path $work | Out-Null

function Write-Config([string]$family, [bool]$control) {
    $path = Join-Path $work "$family-$(if ($control) { 'control' } else { 'held' }).cfg"
    [IO.File]::WriteAllText(
        $path,
        "\* Copyright (c) Michael Grier.`n" +
        "CONSTANTS`n" +
        "    ActionFamily = `"$family`"`n" +
        "    ErasureControl = $(if ($control) { 'TRUE' } else { 'FALSE' })`n" +
        "SPECIFICATION OverApproximationSpec`nINVARIANTS`n" +
        "    RecoveryBudgetOverApproximation`n",
        $utf8
    )
    return $path
}

foreach ($family in @('coordination', 'publication', 'recovery', 'transaction')) {
    $config = Write-Config $family $false
    & pwsh -NoProfile -File $runner -Spec $spec -Command check `
        -Init OverApproximationInit -Next OverApproximationNext `
        -Invariant RecoveryBudgetOverApproximation -Length 1 `
        -HeapGB $HeapGB -Config $config
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$control = Write-Config 'recovery' $true
& pwsh -NoProfile -File $runner -Spec $spec -Command check `
    -Init OverApproximationInit -Next OverApproximationNext `
    -Invariant RecoveryBudgetOverApproximation -Length 1 `
    -HeapGB $HeapGB -Config $control
if ($LASTEXITCODE -ne 12) {
    throw 'Recovery request erasure mutant did not fail'
}
Write-Host 'recovery request erasure mutant failed as required'

foreach ($check in @(
    'check-quotient-inductive.ps1',
    'check-quotient-renaming.ps1',
    'check-quotient-irrelevance.ps1'
)) {
    & pwsh -NoProfile -File (Join-Path $PSScriptRoot $check) -HeapGB $HeapGB
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
