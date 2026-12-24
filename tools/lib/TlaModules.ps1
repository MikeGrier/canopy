# Copyright (c) Michael Grier.
# Resolve repository modules across component spec directories without duplicating a contract.

function Find-TlaModule([string]$specDir, [string]$module) {
    $local = Join-Path $specDir "${module}.tla"
    if (Test-Path -LiteralPath $local) { return (Resolve-Path -LiteralPath $local).Path }
    $component = Split-Path -Parent $specDir
    $components = Split-Path -Parent $component
    if ((Split-Path -Leaf $specDir) -ne 'spec' -or (Split-Path -Leaf $components) -ne 'crates') { return $null }
    $matches = @(Get-ChildItem -LiteralPath $components -Directory | ForEach-Object {
        $candidate = Join-Path $_.FullName "spec\${module}.tla"
        if (Test-Path -LiteralPath $candidate) { (Resolve-Path -LiteralPath $candidate).Path }
    })
    if ($matches.Count -gt 1) { throw "ambiguous TLA+ module $module in ${specDir}: $($matches -join ', ')" }
    if ($matches.Count -eq 1) { return $matches[0] }
    return $null
}

# The external search directories a spec and its dependencies use. TLC's own standard modules
# are not in the repository and are left to TLC; local modules stay beside the spec.
function Get-TlaLibraries([string]$specDir, [string]$root) {
    $seen = @{}
    $libraries = @{}
    $pending = [System.Collections.Generic.Queue[string]]::new()
    $pending.Enqueue($root)
    while ($pending.Count -gt 0) {
        $module = $pending.Dequeue()
        if ($seen.ContainsKey($module)) { continue }
        $seen[$module] = $true
        $path = Find-TlaModule $specDir $module
        if (-not $path) { continue }
        $dir = Split-Path -Parent $path
        if ($dir -ne $specDir) { $libraries[$dir] = $true }
        $text = [IO.File]::ReadAllText($path)
        $text = [regex]::Replace($text, '(?s)\(\*.*?\*\)|\\\*[^\n]*', { param($m) $m.Value -replace '[^\n]', ' ' })
        foreach ($match in [regex]::Matches($text, '(?m)^\s*EXTENDS\s+([^\r\n]+)')) {
            foreach ($name in ($match.Groups[1].Value -split ',')) {
                $name = $name.Trim()
                if ($name) { $pending.Enqueue($name) }
            }
        }
        foreach ($match in [regex]::Matches($text, '\bINSTANCE\s+(\w+)')) { $pending.Enqueue($match.Groups[1].Value) }
    }
    return @($libraries.Keys | Sort-Object)
}

function Get-TlaModuleFiles([string]$specDir, [string]$root) {
    foreach ($dir in (Get-TlaLibraries $specDir $root)) {
        Get-ChildItem -LiteralPath $dir -File -Filter '*.tla'
    }
}
