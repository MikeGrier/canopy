# Copyright (c) Michael Grier.

# Rate samples are spaced so a sustained decline, not a single slow state, triggers a restart.
function Get-Mr2Rate([string]$out) {
    if (-not (Test-Path -LiteralPath $out)) { return $null }
    $tail = @(Get-Content -LiteralPath $out -Tail 40 -ErrorAction SilentlyContinue)
    for ($i = $tail.Count - 1; $i -ge 0; $i--) {
        if ($tail[$i] -match '^run-tlc: started ') { break }
        if ($tail[$i] -match '(?:rate=|\()(?<rate>[\d,]+)(?:/min| s/min)') {
            return [int64]($Matches.rate -replace ',', '')
        }
    }
    return $null
}

function Add-Mr2Rate($job, [double]$now, [int64]$rate) {
    if ($rate -le 0) { return }
    if ($job.Rates.Count -and $now - $job.Rates[-1].time -lt 300) { return }
    $job.Rates.Add([pscustomobject]@{ time = $now; rate = $rate })
    while ($job.Rates.Count -and $now - $job.Rates[0].time -gt 1800) { $job.Rates.RemoveAt(0) }
}

function Test-Mr2Slow($job, [double]$now, [double]$fraction, [int]$samples) {
    if ($now -lt 1800 -or $job.Rates.Count -lt $samples + 2) { return $false }
    $prior = @($job.Rates | Where-Object { $_.time -le $now - 900 -and $_.time -ge $now - 1800 })
    $current = @($job.Rates | Where-Object { $_.time -ge $now - 600 })
    if ($prior.Count -lt 2 -or $current.Count -lt $samples) { return $false }
    $baseline = ($prior | Measure-Object -Property rate -Average).Average
    if ($baseline -le 0) { return $false }
    foreach ($sample in $current | Select-Object -Last $samples) {
        if ($sample.rate -ge $baseline * $fraction) { return $false }
    }
    return $true
}
