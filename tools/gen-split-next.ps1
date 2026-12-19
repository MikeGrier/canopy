# Copyright (c) Michael Grier.
#
# tools/gen-split-next.ps1 -- generate a coverage-readable split of SpNextCore.
#
# Usage:
#   pwsh tools/gen-split-next.ps1
#   pwsh tools/gen-split-next.ps1 -Config SharedPublicationCheck-TransactionUnits.cfg
#   pwsh tools/gen-split-next.ps1 -Profile -ProfileEvery 10000
#
# The generated modules and configurations live under .scratch/. The committed specification is
# read but never changed. Each top-level action of SpNextCore becomes a named relation so TLC can
# report distinct states per action through -coverage.

[CmdletBinding()]
param(
    [string]$Spec = (Join-Path (Split-Path -Parent $PSScriptRoot) 'crates/canopy/spec/SharedPublication.tla'),
    [string[]]$Config = @(
        'SharedPublicationCheck-TransactionUnits.cfg',
        'SharedPublicationCheck-Control-PreparedTransactionRolledBack.cfg'
    ),
    [switch]$Profile,
    [int]$ProfileEvery = 10000,
    [string]$OutputDirectory = (Join-Path (Split-Path -Parent $PSScriptRoot) '.scratch/tlc/split-next')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-TopLevelDisjunctionParts {
    param([Parameter(Mandatory)][string]$Expression)

    $parts = [System.Collections.Generic.List[string]]::new()
    $start = 0
    $paren = 0
    $bracket = 0
    $brace = 0
    $found = $false
    for ($index = 0; $index -lt $Expression.Length; $index++) {
        $char = $Expression[$index]
        if ($char -eq '(') { $paren++ }
        elseif ($char -eq ')') { $paren--; if ($paren -lt 0) { throw "Unbalanced parentheses in SpNextCore: $Expression" } }
        elseif ($char -eq '[') { $bracket++ }
        elseif ($char -eq ']') { $bracket--; if ($bracket -lt 0) { throw "Unbalanced brackets in SpNextCore: $Expression" } }
        elseif ($char -eq '{') { $brace++ }
        elseif ($char -eq '}') { $brace--; if ($brace -lt 0) { throw "Unbalanced braces in SpNextCore: $Expression" } }
        if ($char -eq '\' -and $index + 1 -lt $Expression.Length -and $Expression[$index + 1] -eq '/' -and
            $paren -eq 0 -and $bracket -eq 0 -and $brace -eq 0) {
            $parts.Add($Expression.Substring($start, $index - $start).Trim())
            $start = $index + 2
            $index++
            $found = $true
        }
    }
    if ($paren -ne 0 -or $bracket -ne 0 -or $brace -ne 0) {
        throw "Unbalanced delimiters in SpNextCore: $Expression"
    }
    if (-not $found) { return $null }
    $parts.Add($Expression.Substring($start).Trim())
    return $parts.ToArray()
}

function Get-OuterParenthesesRemoved {
    param([Parameter(Mandatory)][string]$Expression)

    $text = $Expression.Trim()
    while ($text.Length -ge 2 -and $text[0] -eq '(' -and $text[$text.Length - 1] -eq ')') {
        $depth = 0
        $covers = $true
        for ($index = 0; $index -lt $text.Length; $index++) {
            if ($text[$index] -eq '(') { $depth++ }
            elseif ($text[$index] -eq ')') {
                $depth--
                if ($depth -eq 0 -and $index -ne $text.Length - 1) { $covers = $false; break }
            }
        }
        if (-not $covers -or $depth -ne 0) { break }
        $text = $text.Substring(1, $text.Length - 2).Trim()
    }
    return $text
}

function Protect-QuantifierBodies {
    param([Parameter(Mandatory)][string]$Expression)

    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in @($Expression -split "`n")) { $lines.Add($line.TrimEnd()) }
    if ($lines.Count -gt 0 -and $lines[0] -match '^\\/\s*\\E\b') { $lines[0] = '    ' + $lines[0] }
    for ($index = $lines.Count - 1; $index -ge 0; $index--) {
        if ($lines[$index] -notmatch '^(?<indent>\s*)\\/\s*\\E\b.*:\s*$') { continue }
        $indent = $matches['indent'].Length
        $end = $index + 1
        while ($end -lt $lines.Count) {
            if ($lines[$end] -match '^(?<indent>\s*)\\/' -and $matches['indent'].Length -le $indent) { break }
            $end++
        }
        if ($end -eq $index + 1) { throw "Quantifier at line $index has no body in SpNextCore." }
        $lines[$index] += ' ('
        $lines.Insert($end, (' ' * ($indent + 4)) + ')')
    }
    return $lines.ToArray() -join "`n"
}

function Split-Disjunction {
    param([Parameter(Mandatory)][string]$Expression)

    $text = Get-OuterParenthesesRemoved $Expression
    $quantified = [regex]::Match($text, '(?s)^(?<head>\\E\b[^:]*:)\s*(?<body>.*)$')
    if ($quantified.Success) {
        $wrapped = $quantified.Groups['body'].Value.Trim()
        $body = Get-OuterParenthesesRemoved $wrapped
        if ($body -ne $wrapped) {
            $actions = [System.Collections.Generic.List[string]]::new()
            foreach ($action in @(Split-Disjunction $body)) {
                $actions.Add("$($quantified.Groups['head'].Value)`n$action")
            }
            return $actions.ToArray()
        }
    }
    $parts = @(Get-TopLevelDisjunctionParts $text)
    if ($parts.Count -eq 0 -or -not $parts) { return ,$text }

    if ($parts[0] -eq '') { $parts = $parts[1..($parts.Count - 1)] }
    $actions = [System.Collections.Generic.List[string]]::new()
    foreach ($part in $parts) {
        if ($part -eq '') { throw "Empty disjunct in SpNextCore expression: $text" }
        foreach ($action in @(Split-Disjunction $part)) { $actions.Add($action) }
    }
    return $actions.ToArray()
}

function Get-ActionLabel {
    param([Parameter(Mandatory)][string]$Action)

    $calls = [regex]::Matches($Action, '(?<![A-Za-z0-9_])([A-Z][A-Za-z0-9_]*)\s*\(')
    foreach ($call in $calls) {
        if ($call.Groups[1].Value -ne 'Quiet') { return $call.Groups[1].Value }
    }
    $identifiers = [regex]::Matches($Action, '(?<![A-Za-z0-9_])([A-Z][A-Za-z0-9_]*)')
    foreach ($identifier in $identifiers) {
        if ($identifier.Groups[1].Value -notin @('E', 'A', 'Quiet', 'Procs', 'Docs', 'Ptr', 'Blob', 'Vers')) { return $identifier.Groups[1].Value }
    }
    return 'Step'
}

function Write-Module {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Module,
        [Parameter(Mandatory)][string]$Extends,
        [Parameter(Mandatory)][string[]]$Actions,
        [Parameter(Mandatory)][string[]]$Names,
        [Parameter(Mandatory)][bool]$Checked,
        [string]$Guard = ''
    )

    $lines = @(
        '\* Copyright (c) Michael Grier.',
        "----------------------- MODULE $Module ----------------------",
        "EXTENDS $Extends",
        '',
        '\* Generated by tools/gen-split-next.ps1. Every action is a separate disjunct so TLC coverage can name it.'
    )
    for ($index = 0; $index -lt $Actions.Count; $index++) {
        $lines += ''
        $lines += "$($Names[$index]) =="
        $lines += $Actions[$index] -split "`n" | ForEach-Object { "    $_" }
    }
    foreach ($kind in @('Sp', 'SpFile', 'SpShared')) {
        for ($index = 0; $index -lt $Names.Count; $index++) {
            $raw = $Names[$index]
            $name = $raw -replace '^SplitAction', "Split$($kind)Action"
            $lines += ''
            $lines += "$name =="
            if ($Guard) { $lines += "    ($Guard) /\ $raw /\ SpStepFrame" }
            else { $lines += "    $raw /\ SpStepFrame" }
            $lines += '    /\ (healthy \/ Control \in {"double-fault-continues", "double-fault-transactional"} \/ ~SpTransactionalStep)'
            if ($kind -eq 'SpFile') {
                $lines += "    /\ (crashes' # crashes /\ ~fence => ~fence')"
            } elseif ($kind -eq 'SpShared') {
                $lines += '    /\ SpSharedAdmissible'
            }
        }
    }
    $lines += ''
    $lines += 'SplitSpNext =='
    foreach ($name in $Names) { $lines += "    \/ $($name -replace '^SplitAction', 'SplitSpAction')" }
    $lines += '    \/ (SpDoubleFault /\ SpStepFrame)'
    $lines += 'SplitSpSpec == SpInit /\ [][SplitSpNext]_spvars'
    $lines += ''
    $lines += 'SplitSpFileNext =='
    foreach ($name in $Names) { $lines += "    \/ $($name -replace '^SplitAction', 'SplitSpFileAction')" }
    $lines += "    \/ (SpDoubleFault /\ SpStepFrame /\ (crashes' # crashes /\ ~fence => ~fence'))"
    $lines += 'SplitSpFileSpec == SpInit /\ [][SplitSpFileNext]_spvars'
    $lines += ''
    $lines += 'SplitSpSharedNext =='
    foreach ($name in $Names) { $lines += "    \/ $($name -replace '^SplitAction', 'SplitSpSharedAction')" }
    $lines += '    \/ (SpDoubleFault /\ SpStepFrame /\ SpSharedAdmissible)'
    $lines += 'SplitSpSharedSpec == SpInit /\ [][SplitSpSharedNext]_spvars'
    if ($Checked) {
        for ($index = 0; $index -lt $Names.Count; $index++) {
            $raw = $Names[$index]
            $name = $raw -replace '^SplitAction', 'SplitQuotientAction'
            $lines += ''
            $lines += "$name =="
            if ($Guard) { $lines += "    ($Guard) /\ $raw /\ SpStepFrame /\ ~IsRecoveryRequest" }
            else { $lines += "    $raw /\ SpStepFrame /\ ~IsRecoveryRequest" }
            $lines += '    /\ (healthy \/ Control \in {"double-fault-continues", "double-fault-transactional"} \/ ~SpTransactionalStep)'
        }
        $lines += ''
        $lines += 'SplitQuotientNext =='
        foreach ($name in $Names) { $lines += "    \/ $($name -replace '^SplitAction', 'SplitQuotientAction')" }
        $lines += '    \/ (SpDoubleFault /\ SpStepFrame /\ ~IsRecoveryRequest)'
        $lines += '    \/ \E holder \in Procs : RecoveryRequest(holder)'
        $lines += 'SplitQuotientSpec == SpInit /\ [][SplitQuotientNext]_spvars'
        for ($index = 0; $index -lt $Names.Count; $index++) {
            $raw = $Names[$index]
            $qName = $raw -replace '^SplitAction', 'SplitQuotientAction'
            $rName = $raw -replace '^SplitAction', 'SplitReducedQuotientAction'
            $lines += ''
            $lines += "$rName =="
            $lines += "    $qName /\ ~(SpHolderDocumentTransition /\ SpWaitingProcessCanStep /\ ~ObservableExternalWorkRemains) /\ ~NonCanonicalStageReplicaStep"
        }
        $lines += ''
        $lines += 'SplitReducedQuotientNext =='
        foreach ($name in $Names) { $lines += "    \/ $($name -replace '^SplitAction', 'SplitReducedQuotientAction')" }
        $lines += '    \/ (SpDoubleFault /\ SpStepFrame /\ ~IsRecoveryRequest)'
        $lines += '    \/ \E holder \in Procs : RecoveryRequest(holder)'
        $lines += 'SplitReducedQuotientSpec == SpInit /\ [][SplitReducedQuotientNext]_spvars'
    }
    $lines += '============================================================================='

    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, (($lines -join "`n") + "`n"), $utf8)
}

$specPath = (Resolve-Path -LiteralPath $Spec).Path
$specDirectory = Split-Path -Parent $specPath
$source = [System.IO.File]::ReadAllText($specPath)
$match = [regex]::Match($source, '(?ms)^SpNextCore\s*==\s*(?<body>.*?)(?=^\s*$\s*^WritesBounded\s*==)')
if (-not $match.Success) { throw "SpNextCore and the following WritesBounded definition were not found in $specPath" }
$body = $match.Groups['body'].Value.Trim()
$guard = ''
$guardMatch = [regex]::Match(
    $body,
    '(?s)^\s*/\\\s*(?<guard>healthy\s*\\/\s*Control\s*=\s*"double-fault-continues")\s*/\\\s*(?<body>\\/.*)$'
)
if ($guardMatch.Success) {
    $guard = $guardMatch.Groups['guard'].Value.Trim()
    $body = $guardMatch.Groups['body'].Value
}
$topActions = @(Split-Disjunction (Protect-QuantifierBodies $body))
$actions = [System.Collections.Generic.List[string]]::new()
foreach ($top in $topActions) {
    $ref = [regex]::Match($top, '(?s)^(?<name>Sp\w+NextCore)(?<suffix>\s*/\\.*)?$')
    if ($ref.Success) {
        $helperName = $ref.Groups['name'].Value
        $suffix = $ref.Groups['suffix'].Value.Trim()
        $helperMatch = [regex]::Match($source, "(?ms)^$([regex]::Escape($helperName))\s*==\s*(?<body>.*?)(?=^\s*$\s*^[A-Za-z_]\w*\s*==)")
        if (-not $helperMatch.Success) { throw "Helper $helperName referenced by SpNextCore was not found in $specPath" }
        foreach ($sub in @(Split-Disjunction (Protect-QuantifierBodies $helperMatch.Groups['body'].Value))) {
            if ($suffix) { $actions.Add("($sub)`n$suffix") }
            else { $actions.Add($sub) }
        }
    } else {
        $actions.Add($top)
    }
}
$actions = $actions.ToArray()
if ($actions.Count -eq 0) { throw 'SpNextCore produced no actions.' }
$unplaced = @($actions | Where-Object { $_ -match '(?m)^\s*\\/|(?<!\\)\\/' })
if ($unplaced.Count -gt 0) {
    throw "A SpNextCore disjunction could not be placed into an action: $($unplaced[0])"
}

$names = [string[]]@()
for ($index = 0; $index -lt $actions.Count; $index++) {
    $names += 'SplitAction{0:D3}_{1}' -f ($index + 1), (Get-ActionLabel $actions[$index])
}
if (($names | Select-Object -Unique).Count -ne $names.Count) { throw 'Generated action names are not unique.' }

New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
Get-ChildItem -LiteralPath $specDirectory -File -Filter '*.tla' | Copy-Item -Destination $OutputDirectory -Force
Write-Module (Join-Path $OutputDirectory 'SharedPublicationSplit.tla') 'SharedPublicationSplit' 'SharedPublication' $actions $names $false $guard
Write-Module (Join-Path $OutputDirectory 'SharedPublicationCheckSplit.tla') 'SharedPublicationCheckSplit' 'SharedPublicationCheck' $actions $names $true $guard
$profileConstraints = @()
$profileView = 'QuotientView'
if ($Profile -and $Config.Count -gt 0) {
    $firstConfigPath = if ([System.IO.Path]::IsPathRooted($Config[0])) { $Config[0] }
                       else { Join-Path $specDirectory $Config[0] }
    $firstConfigText = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $firstConfigPath).Path)
    $constraintMatches = [regex]::Matches($firstConfigText, '(?m)^CONSTRAINT\s+(\w+)\s*$')
    if ($constraintMatches.Count -gt 0) {
        $profileConstraints = @($constraintMatches | ForEach-Object {
            $cName = $_.Groups[1].Value
            $defMatch = [regex]::Match($source, "(?ms)^$([regex]::Escape($cName))\s*==\s*(?<body>.*?)(?=^\s*$)")
            if ($defMatch.Success) { "($($defMatch.Groups['body'].Value.Trim()))" } else { $cName }
        })
    }
    $viewMatch = [regex]::Match($firstConfigText, '(?m)^VIEW\s+(\w+)\s*$')
    if ($viewMatch.Success) {
        $profileView = $viewMatch.Groups[1].Value
    }
}
$profileConstraintExpr = if ($profileConstraints.Count -gt 0) { $profileConstraints -join ' /\ ' } else { 'TRUE' }

if ($Profile) {
    if ($ProfileEvery -lt 1) { throw "-ProfileEvery must be positive: $ProfileEvery" }
    $profileLines = @(
        '\* Copyright (c) Michael Grier.',
        '---------------------- MODULE SharedPublicationProfile ---------------------',
        'EXTENDS SharedPublicationCheckSplit',
        '',
        'CONSTANT ProfileEvery',
        '',
        '\* Audience: internal. Samples only constraint-admitted states; tlc-profile-summary.ps1',
        '\* deduplicates by distinct count so strictly one sample per multiple of ProfileEvery is kept.',
        'ProfileSample ==',
        '    LET distinct == TLCGet("stats").distinct',
        '        level == TLCGet("level")',
        "    IN IF distinct > 0 /\ distinct % ProfileEvery = 0 /\ $profileConstraintExpr",
        "       THEN PrintT(<<`"TLC_PROFILE_SAMPLE`", distinct, level, $profileView>>) /\ TRUE",
        '       ELSE TRUE',
        '',
        'ProfileSpec == SplitQuotientSpec',
        'ProfileReducedSpec == SplitReducedQuotientSpec',
        '============================================================================='
    )
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText(
        (Join-Path $OutputDirectory 'SharedPublicationProfile.tla'),
        (($profileLines -join "`n") + "`n"),
        $utf8
    )
}

$specificationNames = @{
    SpSpec = 'SplitSpSpec'
    SpFileSpec = 'SplitSpFileSpec'
    SpSharedSpec = 'SplitSpSharedSpec'
    QuotientSpec = 'SplitQuotientSpec'
    SpReducedQuotientSpec = 'SplitReducedQuotientSpec'
}
if ($Profile) {
    $specificationNames.QuotientSpec = 'ProfileSpec'
    $specificationNames.SpReducedQuotientSpec = 'ProfileReducedSpec'
}
$utf8 = New-Object System.Text.UTF8Encoding($false)
foreach ($configName in $Config) {
    $configPath = if ([System.IO.Path]::IsPathRooted($configName)) { $configName }
                  else { Join-Path $specDirectory $configName }
    $configPath = (Resolve-Path -LiteralPath $configPath).Path
    $configText = [System.IO.File]::ReadAllText($configPath)
    $lineMatch = [regex]::Match($configText, '(?m)^SPECIFICATION\s+(\w+)\s*$')
    if (-not $lineMatch.Success -or -not $specificationNames.ContainsKey($lineMatch.Groups[1].Value)) {
        throw "Unsupported SPECIFICATION in $configPath"
    }
    $targetSpec = $specificationNames[$lineMatch.Groups[1].Value]
    $replacement = "SPECIFICATION $targetSpec"
    $configText = $configText.Substring(0, $lineMatch.Index) + $replacement + $configText.Substring($lineMatch.Index + $lineMatch.Length)
    if ($Profile) {
        $invariant = [regex]::Match($configText, '(?m)^INVARIANTS\s*$')
        if (-not $invariant.Success) {
            $property = [regex]::Match($configText, '(?m)^PROPERTIES\s*$')
            if (-not $property.Success) { throw "Profile config has no INVARIANTS or PROPERTIES: $configPath" }
            $configText = $configText.Insert($property.Index, "INVARIANTS`n    ProfileSample`n")
        } else {
            $configText = [regex]::Replace(
                $configText,
                '(?m)^INVARIANTS\s*$',
                "INVARIANTS`n    ProfileSample",
                1
            )
        }
        $configText = [regex]::Replace(
            $configText,
            "(?m)^SPECIFICATION\s+$targetSpec\s*$",
            "    ProfileEvery = $ProfileEvery`nSPECIFICATION $targetSpec",
            1
        )
    }
    [System.IO.File]::WriteAllText((Join-Path $OutputDirectory ([System.IO.Path]::GetFileName($configPath))), $configText, $utf8)
}

Write-Host "Generated $($actions.Count) actions in $OutputDirectory$(if ($Profile) { ' with profiling' })"
