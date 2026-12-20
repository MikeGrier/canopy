# Copyright (c) Michael Grier.
# List the specifications with sweep configurations, or the probe corpora, for both components.

[CmdletBinding()]
param([switch]$Probes)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
foreach ($component in @('canopy', 'acadia')) {
    $specDir = Join-Path $repoRoot "crates/$component/spec"
    if ($Probes) {
        $probeDir = Join-Path $specDir 'probes'
        if (Test-Path -LiteralPath $probeDir) {
            foreach ($corpus in Get-ChildItem -LiteralPath $probeDir -Directory | Sort-Object Name) {
                $spec = Join-Path $specDir "$($corpus.Name).tla"
                if (-not (Test-Path -LiteralPath $spec)) { throw "Probe corpus has no specification: $spec" }
                [IO.Path]::GetRelativePath($repoRoot, $spec).Replace('\', '/')
            }
        }
    } else {
        foreach ($spec in Get-ChildItem -LiteralPath $specDir -Filter '*.tla' | Sort-Object Name) {
            # SharedPublication is covered by its checked counterpart; quotient skeletons run in Apalache.
            if ($component -eq 'canopy' -and $spec.Name -in @(
                'SharedPublication.tla', 'QuotientInductive.tla', 'QuotientOverApproximation.tla',
                'QuotientRenaming.tla', 'QuotientIrrelevance.tla')) { continue }
            if ((Test-Path -LiteralPath (Join-Path $specDir "$($spec.BaseName).cfg")) -or
                @(Get-ChildItem -LiteralPath $specDir -Filter "$($spec.BaseName)-*.cfg").Count -gt 0) {
                [IO.Path]::GetRelativePath($repoRoot, $spec.FullName).Replace('\', '/')
            }
        }
    }
}
