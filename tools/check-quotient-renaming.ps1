# Copyright (c) Michael Grier.
#
# Check version, count and cell renaming equivariance for every quotient action family.

[CmdletBinding()]
param([int]$HeapGB = 4)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$spec = Join-Path $repoRoot 'crates\canopy\spec\QuotientRenaming.tla'
$work = Join-Path $repoRoot '.scratch\apalache\quotient-renaming'
$runner = Join-Path $PSScriptRoot 'run-apalache.ps1'
$utf8 = New-Object System.Text.UTF8Encoding($false)
New-Item -ItemType Directory -Force -Path $work | Out-Null

function Write-Config {
    param(
        [Parameter(Mandatory)][string]$Family,
        [Parameter(Mandatory)][string]$Renaming,
        [Parameter(Mandatory)][bool]$Control
    )

    $name = "$Family-$Renaming" + $(if ($Control) { '-Control' } else { '' })
    $path = Join-Path $work "$name.cfg"
    [IO.File]::WriteAllText(
        $path,
        "\* Copyright (c) Michael Grier.`n" +
        "CONSTANTS`n" +
        "    ActionFamily = `"$Family`"`n" +
        "    RenamingKind = `"$Renaming`"`n" +
        "    LiteralControl = $(if ($Control) { 'TRUE' } else { 'FALSE' })`n" +
        "SPECIFICATION RenamingSpec`nINVARIANTS`n    RenamingEquivariance`n",
        $utf8
    )
    return $path
}

$families = @('coordination', 'publication', 'recovery', 'transaction')
$renamings = @('version', 'count', 'cells')
foreach ($family in $families) {
    foreach ($renaming in $renamings) {
        $config = Write-Config $family $renaming $false
        & pwsh -NoProfile -File $runner -Spec $spec -Command check `
            -Init RenamingInit -Next RenamingNext -Invariant RenamingEquivariance `
            -Length 1 -HeapGB $HeapGB -Config $config
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
}

foreach ($mutation in @(
    [pscustomobject]@{ Family = 'publication'; Renaming = 'version' },
    [pscustomobject]@{ Family = 'recovery'; Renaming = 'count' }
)) {
    $config = Write-Config $mutation.Family $mutation.Renaming $true
    & pwsh -NoProfile -File $runner -Spec $spec -Command check `
        -Init RenamingInit -Next RenamingNext -Invariant RenamingEquivariance `
        -Length 1 -HeapGB $HeapGB -Config $config
    if ($LASTEXITCODE -ne 12) {
        throw "$($mutation.Family) $($mutation.Renaming) literal mutant did not fail"
    }
}
Write-Host 'version and count literal mutations failed as required'

& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'run-tlc-all.ps1') `
    -Spec (Join-Path $repoRoot 'crates\canopy\spec\QuotientSoundness.tla') `
    -Tier item -FailFast
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
