# Copyright (c) Michael Grier.
#
# tools/run-tlc-resumable.ps1 -- model-check one TLA+ configuration with TLC so that the run can be
# stopped and resumed from its last completed checkpoint, with manifest validation and optional
# profiling provenance.
#
# Usage:
#   pwsh tools/run-tlc-resumable.ps1 -Spec <spec.tla> -Config <cfg> -Workers 8 -HeapGB 12
#   pwsh tools/run-tlc-resumable.ps1 -Spec <spec.tla> -Config <cfg> -Resume -Workers 8 -HeapGB 12
#   pwsh tools/run-tlc-resumable.ps1 -Spec <spec.tla> -Config <cfg> -AutoResume -TimeLimitMinutes 240
#   pwsh tools/run-tlc-resumable.ps1 -Spec <spec.tla> -Config <cfg> -Profile -ProfileEvery 10000 -Workers 8 -HeapGB 12
#
# A fresh run writes:
#   - TLC output to <OutDir>/<config-name>.out (default .scratch/tlc/<config-name>.out)
#   - Recovery manifest to <OutDir>/<config-name>.manifest.json
#   - State/checkpoint files under <OutDir>/states/<config-name>/<run>; each configuration owns its cleanup root
#   - When -Profile is set, generated profile module + stamp.json under <OutDir>/profile/<config-name>/
#   - A fresh run without -Profile has a new identifier, so it cannot inherit the preceding stamp
#
# -Resume validates the recovery manifest against the current model, config, profile inputs,
# TLC jar, JDK, and checkpoint settings, refusing with exit code 2 after any incompatible change
# or an interrupted checkpoint. HeapGB and FingerprintGB may be changed on resume; workers and fp
# must match the checkpoint's settings.chkpt. The log and stamp retain the fresh run's identifier
# across resumes. -AutoResume selects a completed checkpoint if one exists, including an earlier
# one in a separate directory when the latest attempt was interrupted; without a checkpoint it starts fresh.
# -TimeLimitMinutes requests a stop at the next completed checkpoint; -ProgressSeconds reports a
# live heartbeat (default 15). -StopMarker names the request file; it is deleted when a run starts.
#
# Exit code is TLC's own (0 when every invariant and property holds), or 2 for usage/manifest/
# checkpoint validation errors.

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Spec,
    [string]$Config,
    [switch]$Resume,
    [switch]$AutoResume,
    [string]$Workers = 'auto',
    [int]$HeapGB = 0,
    [int]$FingerprintGB = 0,
    [int]$CheckpointMinutes = 30,
    [int]$Fp = -1,
    [switch]$Profile,
    [ValidateSet('all', 'coverage', 'sampling')]
    [string]$ProfileInstruments = 'all',
    [int]$ProfileEvery = 10000,
    [int]$CoverageMinutes = 5,
    [double]$TimeLimitMinutes = 0,
    [int]$ProgressSeconds = 15,
    [string]$StopMarker,
    [string]$OutDir,
    [string]$Jar = (Join-Path $env:USERPROFILE '.tla\1.8.0\tla2tools.jar')
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Spec)) {
    Write-Error "spec not found: $Spec" -ErrorAction Continue
    exit 2
}
if (-not $Config) {
    $Config = [System.IO.Path]::ChangeExtension($Spec, '.cfg')
}
if (-not (Test-Path -LiteralPath $Config)) {
    Write-Error "config not found: $Config" -ErrorAction Continue
    exit 2
}
if (-not (Test-Path -LiteralPath $Jar)) {
    Write-Error "tla2tools.jar not found at $Jar; see .github/instructions/tla.instructions.md" -ErrorAction Continue
    exit 2
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    Write-Error 'java not found on PATH; see .github/instructions/tla.instructions.md' -ErrorAction Continue
    exit 2
}
if ($CheckpointMinutes -lt 0) {
    Write-Error "-CheckpointMinutes must be non-negative: $CheckpointMinutes" -ErrorAction Continue
    exit 2
}
if ($AutoResume -and $Resume) {
    Write-Error '-AutoResume and -Resume are mutually exclusive' -ErrorAction Continue
    exit 2
}
if ($TimeLimitMinutes -lt 0 -or $ProgressSeconds -lt 1) {
    Write-Error '-TimeLimitMinutes must be non-negative and -ProgressSeconds must be positive' -ErrorAction Continue
    exit 2
}
if ($Profile -and $ProfileEvery -lt 1) {
    Write-Error "-ProfileEvery must be positive: $ProfileEvery" -ErrorAction Continue
    exit 2
}
if ($Profile -and $CoverageMinutes -lt 1) {
    Write-Error "-CoverageMinutes must be positive: $CoverageMinutes" -ErrorAction Continue
    exit 2
}

. (Join-Path $PSScriptRoot 'lib/Tlc.ps1')

$repoRoot = Split-Path -Parent $PSScriptRoot
$outDirPath = if ($OutDir) { [IO.Path]::GetFullPath($OutDir) } else { Join-Path $repoRoot '.scratch\tlc' }
New-Item -ItemType Directory -Force -Path $outDirPath | Out-Null

$originalSpecPath = (Resolve-Path -LiteralPath $Spec).Path
$originalConfigPath = (Resolve-Path -LiteralPath $Config).Path
$originalSpecDir = Split-Path -Parent $originalSpecPath
$originalSpecModule = [IO.Path]::GetFileNameWithoutExtension($originalSpecPath)
$tlcLibraries = @(Get-TlaLibraries $originalSpecDir $originalSpecModule)
$externalModules = @(Get-TlaModuleFiles $originalSpecDir $originalSpecModule | ForEach-Object { $_.FullName })
$name = [IO.Path]::GetFileNameWithoutExtension($originalConfigPath)
$outFile = Join-Path $outDirPath "$name.out"
if (-not $StopMarker) { $StopMarker = "$outFile.stop-at-checkpoint" }
$defaultStampPath = Get-TlcProfileStampPath $outDirPath $name
$manifestFile = Join-Path $outDirPath "$name.manifest.json"
$stateRoot = Join-Path $outDirPath "states\$name"
$utf8 = New-Object Text.UTF8Encoding($false)
$runId = $null
if ($AutoResume) {
    $hasManifest = Test-Path -LiteralPath $manifestFile
    $hasState = Test-TlcCheckpointFiles $stateRoot
    if ($hasManifest) {
        $checkpoint = Get-TlcCheckpoint $outFile
        if ($checkpoint.path) { $Resume = $true }
        elseif ($hasState) {
            Write-Error "checkpoint files exist but $outFile has no completed checkpoint to recover safely; preserving $stateRoot" -ErrorAction Continue
            exit 2
        }
    } elseif ($hasState) {
        Write-Error "checkpoint files exist without a recovery manifest at $manifestFile; preserving $stateRoot" -ErrorAction Continue
        exit 2
    }
}

function Get-EffectiveInputs([string]$spec, [string]$config) {
    $modules = [ordered]@{}
    foreach ($module in Get-ChildItem -LiteralPath (Split-Path -Parent $spec) -File -Filter '*.tla' | Sort-Object Name) {
        $modules[$module.Name] = (Get-FileHash -LiteralPath $module.FullName -Algorithm SHA256).Hash
    }
    foreach ($module in $externalModules) {
        $key = [IO.Path]::GetRelativePath($repoRoot, $module).Replace('\', '/')
        $modules[$key] = (Get-FileHash -LiteralPath $module -Algorithm SHA256).Hash
    }
    return [ordered]@{
        spec = (Get-FileHash -LiteralPath $spec -Algorithm SHA256).Hash
        config = (Get-FileHash -LiteralPath $config -Algorithm SHA256).Hash
        modules = $modules
    }
}

function Get-PortablePath([string]$path) {
    $full = [IO.Path]::GetFullPath($path)
    $rel = [IO.Path]::GetRelativePath($repoRoot, $full)
    if ($rel.StartsWith('..')) { return $full.Replace('\', '/') }
    return $rel.Replace('\', '/')
}

$specRel = Get-PortablePath $originalSpecPath
$configRel = Get-PortablePath $originalConfigPath
$configSha256 = (Get-FileHash -LiteralPath $originalConfigPath -Algorithm SHA256).Hash
$modelFingerprint = Get-ModelFingerprint $repoRoot (Split-Path -Parent $originalSpecPath) (@(
    $PSCommandPath
    (Join-Path $PSScriptRoot 'lib/Tlc.ps1')
    (Join-Path $PSScriptRoot 'lib/TlaModules.ps1')
    (Join-Path $PSScriptRoot 'gen-split-next.ps1')
    (Join-Path $PSScriptRoot 'tlc-profile-summary.ps1')
) + $externalModules)
$tlcSha256 = (Get-FileHash -LiteralPath $Jar -Algorithm SHA256).Hash
$javaVersion = (& java -version 2>&1 | Select-Object -First 1).ToString()
$jdkMajor = if ($javaVersion -match 'version\s+"(?<major>\d+)') { [int]$Matches.major } else { $null }

$effectiveSpecPath = $originalSpecPath
$effectiveConfigPath = $originalConfigPath
$stampPath = $null
$effectiveProfile = [bool]$Profile
$effectiveInstruments = $ProfileInstruments
$effectiveProfileEvery = $ProfileEvery
$effectiveCoverageMinutes = $CoverageMinutes

if ($Resume) {
    if (-not (Test-Path -LiteralPath $manifestFile)) {
        Write-Error "no recovery manifest to resume from: $manifestFile does not exist" -ErrorAction Continue
        exit 2
    }
    try {
        $manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
    } catch {
        Write-Error "recovery manifest is unreadable: $manifestFile ($($_.Exception.Message))" -ErrorAction Continue
        exit 2
    }
    if (-not (Test-Path -LiteralPath $outFile)) {
        Write-Error "no earlier run log to resume: $outFile does not exist" -ErrorAction Continue
        exit 2
    }

    $mismatches = [Collections.Generic.List[string]]::new()
    if ($manifest.spec -ne $specRel) { $mismatches.Add("spec changed (was '$($manifest.spec)', now '$specRel')") }
    if ($manifest.config -ne $configRel) { $mismatches.Add("config changed (was '$($manifest.config)', now '$configRel')") }
    if ($manifest.configSha256 -ne $configSha256) { $mismatches.Add('config file contents changed (SHA-256 mismatch)') }
    if ($manifest.modelFingerprint -ne $modelFingerprint) { $mismatches.Add('model or runner scripts changed (modelFingerprint mismatch)') }
    if ($manifest.tlcSha256 -ne $tlcSha256) { $mismatches.Add('tla2tools.jar changed (SHA-256 mismatch)') }
    if ($manifest.jdkMajor -ne $jdkMajor) { $mismatches.Add("JDK major version changed (was $($manifest.jdkMajor), now $jdkMajor)") }
    if ([bool]$manifest.profile -ne [bool]$Profile) { $mismatches.Add("profile mode changed (was $([bool]$manifest.profile), now $([bool]$Profile))") }
    if ([bool]$manifest.profile) {
        if ($manifest.profileInstruments -ne $ProfileInstruments) {
            $mismatches.Add("profile instruments changed (was '$($manifest.profileInstruments)', now '$ProfileInstruments')")
        }
        if ([int]$manifest.profileEvery -ne $ProfileEvery) {
            $mismatches.Add("profileEvery changed (was $($manifest.profileEvery), now $ProfileEvery)")
        }
        if ([int]$manifest.coverageMinutes -ne $CoverageMinutes) {
            $mismatches.Add("coverageMinutes changed (was $($manifest.coverageMinutes), now $CoverageMinutes)")
        }
        if (-not $manifest.stampPath -or -not (Test-Path -LiteralPath $manifest.stampPath)) {
            $mismatches.Add("profile stamp missing: $($manifest.stampPath)")
        }
    }
    if (-not $manifest.effectiveSpecPath -or -not (Test-Path -LiteralPath $manifest.effectiveSpecPath)) {
        $mismatches.Add("effective spec missing: $($manifest.effectiveSpecPath)")
    }
    if (-not $manifest.effectiveConfigPath -or -not (Test-Path -LiteralPath $manifest.effectiveConfigPath)) {
        $mismatches.Add("effective config missing: $($manifest.effectiveConfigPath)")
    }
    if ($manifest.profile -and (-not $manifest.PSObject.Properties['effectiveInputs'] -or -not $manifest.effectiveInputs)) {
        $mismatches.Add('effective input hashes missing from profile manifest; start a fresh run')
    } elseif ($manifest.effectiveSpecPath -and $manifest.effectiveConfigPath -and
              (Test-Path -LiteralPath $manifest.effectiveSpecPath) -and (Test-Path -LiteralPath $manifest.effectiveConfigPath)) {
        $currentInputs = Get-EffectiveInputs $manifest.effectiveSpecPath $manifest.effectiveConfigPath
        if ($manifest.PSObject.Properties['effectiveInputs'] -and $manifest.effectiveInputs) {
            if ($manifest.effectiveInputs.spec -ne $currentInputs.spec) { $mismatches.Add('effective spec contents changed (SHA-256 mismatch)') }
            if ($manifest.effectiveInputs.config -ne $currentInputs.config) { $mismatches.Add('effective config contents changed (SHA-256 mismatch)') }
            $savedModules = @($manifest.effectiveInputs.modules.PSObject.Properties.Name)
            $currentModules = @($currentInputs.modules.Keys)
            foreach ($module in @($savedModules + $currentModules | Sort-Object -Unique)) {
                $savedHash = $manifest.effectiveInputs.modules.PSObject.Properties[$module]
                if (-not $savedHash -or -not $currentInputs.modules.Contains($module) -or $savedHash.Value -ne $currentInputs.modules[$module]) {
                    $mismatches.Add("effective module changed or missing: $module (SHA-256 mismatch)")
                }
            }
        }
    }
    if ($mismatches.Count -gt 0) {
        Write-Error ("cannot resume: incompatible change detected:`n  - " + ($mismatches -join "`n  - ")) -ErrorAction Continue
        exit 2
    }

    $lines = Get-Content -LiteralPath $outFile
    if ($manifest.PSObject.Properties['runId'] -and $manifest.runId) {
        $runId = $manifest.runId
        if ((Get-TlcLogRunId ($lines -join "`n")) -ne $runId) {
            Write-Error "cannot resume: $outFile does not belong to manifest run $runId" -ErrorAction Continue
            exit 2
        }
    }
    $checkpoint = Get-TlcCheckpoint $outFile
    if ($checkpoint.candidates.Count -eq 0) {
        Write-Error "$outFile records no completed checkpoint" -ErrorAction Continue
        exit 2
    }
    # A checkpoint begun after the last completed one may have been cut short by the stop.
    if (-not $AutoResume -and $checkpoint.interrupted) {
        Write-Error "the last checkpoint in $outFile did not complete; resuming from it is unsafe" -ErrorAction Continue
        exit 2
    }
    $runDir = if ($AutoResume) { $checkpoint.path } else { $checkpoint.candidates[-1] }
    if (-not $runDir -or -not (Test-Path -LiteralPath (Join-Path $runDir 'queue.chkpt'))) {
        Write-Error "no checkpoint in $runDir (queue.chkpt missing)" -ErrorAction Continue
        exit 2
    }
    $settingsPath = Join-Path $runDir 'settings.chkpt'
    if (-not (Test-Path -LiteralPath $settingsPath)) {
        Write-Error "no checkpoint settings in $runDir (settings.chkpt missing)" -ErrorAction Continue
        exit 2
    }
    $settings = Get-Content -LiteralPath $settingsPath -Raw
    $seed = [regex]::Match($settings, 'seed=(-?\d+)').Groups[1].Value
    $fpIndex = [regex]::Match($settings, 'fpIndex=(\d+)').Groups[1].Value
    $savedWorkers = [regex]::Match($settings, 'workers=(\d+)').Groups[1].Value
    if (-not $seed -or -not $fpIndex -or -not $savedWorkers) {
        Write-Error "cannot read seed, fpIndex, and workers from $settingsPath" -ErrorAction Continue
        exit 2
    }
    if ($Fp -ge 0 -and $Fp -ne [int]$fpIndex) {
        Write-Error "the checkpoint was made with fp $fpIndex, not $Fp" -ErrorAction Continue
        exit 2
    }
    if ($Workers -ne 'auto' -and $Workers -ne $savedWorkers) {
        Write-Error "the checkpoint was made with $savedWorkers workers, and a resume must use the same number" -ErrorAction Continue
        exit 2
    }

    $Fp = [int]$fpIndex
    $Workers = $savedWorkers
    $effectiveSpecPath = $manifest.effectiveSpecPath
    $effectiveConfigPath = $manifest.effectiveConfigPath
    $stampPath = $manifest.stampPath

    $resumeRecord = [ordered]@{
        resumedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
        runDir = $runDir
        workers = $Workers
        fp = $Fp
        heapGB = $HeapGB
        fingerprintGB = $FingerprintGB
        checkpointMinutes = $CheckpointMinutes
    }
    $existingResumes = @()
    if ($manifest.PSObject.Properties.Name -contains 'resumes' -and $null -ne $manifest.resumes) {
        $existingResumes = @($manifest.resumes)
    }
    $manifest | Add-Member -NotePropertyName resumes -NotePropertyValue @($existingResumes + $resumeRecord) -Force
    $manifestJson = ($manifest | ConvertTo-Json -Depth 6) -replace "`r`n", "`n"
    [IO.File]::WriteAllText($manifestFile, "$manifestJson`n", $utf8)

    Write-TlcRunMarker $outFile $runId $true
    if ($effectiveProfile -and $stampPath -and (Test-Path -LiteralPath $stampPath)) {
        $stampObj = Get-Content -LiteralPath $stampPath -Raw | ConvertFrom-Json
        $stampResumes = @()
        if ($stampObj.PSObject.Properties.Name -contains 'resumes' -and $null -ne $stampObj.resumes) {
            $stampResumes = @($stampObj.resumes)
        }
        $stampObj | Add-Member -NotePropertyName resumes -NotePropertyValue @($stampResumes + $resumeRecord) -Force
        $stampJson = ($stampObj | ConvertTo-Json -Depth 6) -replace "`r`n", "`n"
        [IO.File]::WriteAllText($stampPath, "$stampJson`n", $utf8)
    }

    $tlcArgs = @('-config', $effectiveConfigPath, '-workers', $Workers, '-checkpoint', $CheckpointMinutes,
        '-cleanup', '-noGenerateSpecTE', '-recover', $runDir, '-seed', $seed)
    if ($effectiveProfile -and $effectiveInstruments -in @('all', 'coverage')) {
        $tlcArgs += @('-coverage', $effectiveCoverageMinutes)
    }
    $resumeLine = "=== resumed $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') from $runDir with fp $Fp, workers $Workers, heap ${HeapGB}g, fingerprints ${FingerprintGB}g"
    Add-Content -LiteralPath $outFile -Value $resumeLine
    Write-Output $resumeLine
} else {
    $runId = [guid]::NewGuid().ToString()
    if ($effectiveProfile) {
        $profileRoot = Join-Path $outDirPath "profile\$name"
        New-Item -ItemType Directory -Force -Path $profileRoot | Out-Null
        $generator = @(
            '-Spec', (Get-PublicationSourceSpec $originalSpecPath),
            '-Config', $originalConfigPath,
            '-OutputDirectory', $profileRoot
        )
        if ($effectiveInstruments -in @('all', 'sampling')) {
            $generator += @('-Profile', '-ProfileEvery', $effectiveProfileEvery)
        }
        & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'gen-split-next.ps1') @generator
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $effectiveSpecPath = if ($effectiveInstruments -in @('all', 'sampling')) {
            Join-Path $profileRoot 'SharedPublicationProfile.tla'
        } else {
            Join-Path $profileRoot 'SharedPublicationCheckSplit.tla'
        }
        $effectiveConfigPath = Join-Path $profileRoot ([IO.Path]::GetFileName($originalConfigPath))
        $stampPath = $defaultStampPath
        $stamp = [ordered]@{
            runId = $runId
            config = $configRel
            spec = $specRel
            modelFingerprint = $modelFingerprint
            tlcSha256 = $tlcSha256
            jdkMajor = $jdkMajor
            jdkVersion = $javaVersion
            workers = $Workers
            heapGB = $HeapGB
            fingerprintGB = $FingerprintGB
            checkpointMinutes = $CheckpointMinutes
            resumable = $true
            depth = 0
            instruments = $effectiveInstruments
            profileEvery = $effectiveProfileEvery
            coverageMinutes = $effectiveCoverageMinutes
            startedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
            resumes = @()
        }
    }

    $manifest = [ordered]@{
        version = 2
        runId = $runId
        spec = $specRel
        config = $configRel
        configSha256 = $configSha256
        modelFingerprint = $modelFingerprint
        tlcSha256 = $tlcSha256
        jdkMajor = $jdkMajor
        jdkVersion = $javaVersion
        checkpointMinutes = $CheckpointMinutes
        profile = $effectiveProfile
        profileInstruments = $effectiveInstruments
        profileEvery = $effectiveProfileEvery
        coverageMinutes = $effectiveCoverageMinutes
        effectiveSpecPath = $effectiveSpecPath
        effectiveConfigPath = $effectiveConfigPath
        effectiveInputs = (Get-EffectiveInputs $effectiveSpecPath $effectiveConfigPath)
        stateRoot = $stateRoot
        stampPath = $stampPath
        outFile = $outFile
        startedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
        resumes = @()
    }
    $manifestJson = ($manifest | ConvertTo-Json -Depth 6) -replace "`r`n", "`n"
    [IO.File]::WriteAllText($manifestFile, "$manifestJson`n", $utf8)

    if ($effectiveProfile) {
        $stampJson = ($stamp | ConvertTo-Json -Depth 6) -replace "`r`n", "`n"
        [IO.File]::WriteAllText($stampPath, "$stampJson`n", $utf8)
    }
    Remove-Item -LiteralPath $outFile -ErrorAction SilentlyContinue
    Write-TlcRunMarker $outFile $runId $false
    $tlcArgs = @('-config', $effectiveConfigPath, '-workers', $Workers, '-checkpoint', $CheckpointMinutes,
        '-cleanup', '-noGenerateSpecTE', '-metadir', $stateRoot)
    if ($effectiveProfile -and $effectiveInstruments -in @('all', 'coverage')) {
        $tlcArgs += @('-coverage', $effectiveCoverageMinutes)
    }
}

if ($Fp -ge 0) {
    $tlcArgs += @('-fp', $Fp)
}

$jvm = @('-XX:+UseParallelGC')
if ($HeapGB -gt 0) { $jvm += "-Xmx$($HeapGB)g" }
if ($tlcLibraries.Count -gt 0) { $jvm += "-DTLA-Library=$($tlcLibraries -join [IO.Path]::PathSeparator)" }
if ($FingerprintGB -gt 0) {
    $jvm += "-XX:MaxDirectMemorySize=$($FingerprintGB)g"
    $jvm += '-Dtlc2.tool.fp.FPSet.impl=tlc2.tool.fp.OffHeapDiskFPSet'
}

# TLC resolves EXTENDS against the spec's directory, so run from there.
Push-Location (Split-Path -Parent $effectiveSpecPath)
try {
    if ($TimeLimitMinutes -eq 0 -or $CheckpointMinutes -eq 0) {
        Remove-Item -LiteralPath $StopMarker -Force -ErrorAction SilentlyContinue
    }
    $javaArguments = @($jvm) + @('-cp', $Jar, 'tlc2.TLC') + $tlcArgs + @($effectiveSpecPath)
    if ($TimeLimitMinutes -gt 0) {
        $timed = @{ code = 0; stopped = $false; checkpoint = $false }
        $effectiveStopMarker = if ($CheckpointMinutes -gt 0) { $StopMarker } else { '' }
        Invoke-TlcTimedRun $javaArguments $outFile $effectiveSpecPath $effectiveConfigPath $TimeLimitMinutes $ProgressSeconds $CheckpointMinutes $Resume $effectiveStopMarker $timed
        $code = $timed.code
    } else {
        & java @javaArguments 2>&1 | Tee-Object -FilePath $outFile -Append
        $code = $LASTEXITCODE
    }
}
finally {
    Pop-Location
}

if ($TimeLimitMinutes -gt 0 -and $timed.stopped) {
    if ($timed.checkpoint) { Write-Host "TLC: stopped at checkpoint requested by marker, not a closure ($Config). Output: $outFile" }
    else { Write-Host "TLC: stopped at the time limit with no violation reported, not a closure ($Config). Output: $outFile" }
} elseif ($code -eq 0) {
    Write-Host "TLC: no violations ($Config). Output: $outFile"
} else {
    Write-Host "TLC: exit code $code ($Config). Output: $outFile"
}
exit $code
