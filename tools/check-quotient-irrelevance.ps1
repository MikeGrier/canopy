# Copyright (c) Michael Grier.
#
# Check every non-bijective quotient perturbation for every action family.

[CmdletBinding()]
param([int]$HeapGB = 4)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$spec = Join-Path $repoRoot 'crates\canopy\spec\QuotientIrrelevance.tla'
$work = Join-Path $repoRoot '.scratch\apalache\quotient-irrelevance'
$runner = Join-Path $PSScriptRoot 'run-apalache.ps1'
$utf8 = New-Object System.Text.UTF8Encoding($false)
New-Item -ItemType Directory -Force -Path $work | Out-Null

function Write-Config {
    param(
        [Parameter(Mandatory)][string]$Family,
        [Parameter(Mandatory)][string]$Perturbation,
        [Parameter(Mandatory)][string]$Control
    )

    $name = "$Family-$Perturbation-$Control"
    $path = Join-Path $work "$name.cfg"
    [IO.File]::WriteAllText(
        $path,
        "\* Copyright (c) Michael Grier.`n" +
        "CONSTANTS`n" +
        "    ActionFamily = `"$Family`"`n" +
        "    Distinction = `"$Perturbation`"`n" +
        "    IrrelevanceControl = `"$Control`"`n" +
        "SPECIFICATION IrrelevanceSpec`nINVARIANTS`n    IrrelevanceObligation`n",
        $utf8
    )
    return $path
}

$families = @('coordination', 'publication', 'recovery', 'transaction')
$perturbations = @(
    'garbageLive', 'garbageDur', 'stale', 'forgotten', 'older',
    'shared', 'cache', 'intent', 'ready', 'intervened'
)

foreach ($family in $families) {
    foreach ($perturbation in $perturbations) {
        $config = Write-Config $family $perturbation 'none'
        & pwsh -NoProfile -File $runner -Spec $spec -Command check `
            -Init IrrelevanceInit -Next IrrelevanceNext -Invariant IrrelevanceObligation `
            -Length 1 -HeapGB $HeapGB -Config $config
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
}

foreach ($control in @(
    [pscustomobject]@{ Family = 'coordination'; Perturbation = 'cache'; Name = 'hide-fence' },
    [pscustomobject]@{ Family = 'recovery'; Perturbation = 'intent'; Name = 'hide-intent-while-waiting' }
)) {
    $config = Write-Config $control.Family $control.Perturbation $control.Name
    & pwsh -NoProfile -File $runner -Spec $spec -Command check `
        -Init IrrelevanceInit -Next IrrelevanceNext -Invariant IrrelevanceObligation `
        -Length 1 -HeapGB $HeapGB -Config $config
    if ($LASTEXITCODE -ne 12) {
        throw "$($control.Name) did not violate the irrelevance obligation"
    }
}
Write-Host 'fence and waiting-request-intent controls failed as required'

& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'run-tlc-all.ps1') `
    -Spec (Join-Path $repoRoot 'crates\canopy\spec\QuotientSoundness.tla') `
    -Tier item -FailFast
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
