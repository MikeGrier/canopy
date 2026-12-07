# Copyright (c) Michael Grier.
#
# Check QuotientInductive initiation and one-step consecution at the largest dimensions.

[CmdletBinding()]
param(
    [int]$HeapGB = 24,
    [ValidateSet('initiation', 'consecution', 'all')]
    [string]$Check = 'all',
    [string]$Fact,
    [switch]$FullModel
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$specDir = Join-Path $repoRoot 'crates\canopy\spec'
$spec = Join-Path $specDir 'SharedPublicationCheck.tla'
$work = Join-Path $repoRoot '.scratch\apalache\quotient-inductive'
$runner = Join-Path $PSScriptRoot 'run-apalache.ps1'
$utf8 = New-Object System.Text.UTF8Encoding($false)
New-Item -ItemType Directory -Force -Path $work | Out-Null

$abstractSpec = Join-Path $specDir 'QuotientInductive.tla'
$abstractConfig = Join-Path $specDir 'QuotientInductive-Maximum.cfg'
if ($Check -in @('initiation', 'all')) {
    & pwsh -NoProfile -File $runner `
        -Spec $abstractSpec -Command check `
        -Init InductiveInit -Next InductiveInitStutter -Invariant QuotientInductiveSkeleton `
        -Length 0 -HeapGB ([math]::Min($HeapGB, 8)) -Config $abstractConfig
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if ($Check -in @('consecution', 'all')) {
    & pwsh -NoProfile -File $runner `
        -Spec $abstractSpec -Command check `
        -Init QuotientInductiveSkeleton -Next InductiveNext -Invariant QuotientInductiveSkeleton `
        -Length 1 -HeapGB ([math]::Min($HeapGB, 8)) -Config $abstractConfig
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    & pwsh -NoProfile -File $runner `
        -Spec $abstractSpec -Command check `
        -Init InductiveInit -Next InductiveNext -Invariant QuotientInductiveSkeleton `
        -Length 4 -HeapGB ([math]::Min($HeapGB, 8)) `
        -Config (Join-Path $specDir 'QuotientInductive-Control-GenerationLeads.cfg')
    if ($LASTEXITCODE -ne 12) {
        throw "The generation-leads mutant did not violate the invariant (exit $LASTEXITCODE)"
    }
    Write-Host 'generation-leads mutation failed as required'
}

if (-not $FullModel) { exit 0 }

function Write-ApalacheConfig {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Init,
        [Parameter(Mandatory)][string]$Next
    )

    $source = Join-Path $specDir $Name
    $text = [IO.File]::ReadAllText($source)
    $constants = [regex]::Match($text, '(?ms)^CONSTANTS\s*$.*?(?=^SPECIFICATION\b)')
    if (-not $constants.Success) { throw "No constants block in $source" }
    $output = Join-Path $work $Name
    [IO.File]::WriteAllText(
        $output,
        ($constants.Value.TrimEnd() + "`nINIT $Init`nNEXT $Next`n"),
        $utf8
    )
    return $output
}

$facts = @(
    'QuotientTypeOK',
    'DocumentWorkUsesCurrentGeneration',
    'SavedRecoveryCountNeverLeads',
    'StoredVersionsNeverLeadTheGeneration',
    'OnlyOrdinaryRequestsConsumeTheBudget',
    'WritesBounded'
)
if ($Fact) { $facts = @($Fact) }
$configs = @(
    'SharedPublicationCheck-ThreeWriters.cfg',
    'SharedPublicationCheck-ThreeDocs.cfg'
)

foreach ($name in $configs) {
    if ($Check -in @('initiation', 'all')) {
        $config = Write-ApalacheConfig $name SpInit InductiveInitStutter
        foreach ($invariant in $facts) {
            & pwsh -NoProfile -File $runner -Spec $spec -Command check `
                -Init SpInit -Next InductiveInitStutter -Invariant $invariant `
                -Length 0 -HeapGB $HeapGB -Config $config
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
    }
    if ($Check -in @('consecution', 'all')) {
        $config = Write-ApalacheConfig $name QuotientInductive InductiveQuotientNext
        foreach ($invariant in $facts) {
            & pwsh -NoProfile -File $runner -Spec $spec -Command check `
                -Init QuotientInductive -Next InductiveQuotientNext -Invariant $invariant `
                -Length 1 -HeapGB $HeapGB -Config $config
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
    }
}
