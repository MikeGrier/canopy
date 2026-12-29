# Unresolved test failures

## 2026-12-29 -- TLC profile/depth and alternate-model fingerprint checks

[tools/check-run-tlc-depth.ps1](tools/check-run-tlc-depth.ps1), without `-SkipProfile`, fails
on existing profile assertions. The same failures are present in the baseline:

- Combining `-Profile -Depth` with the transaction-units configuration exits 151: the generated
  depth facade extends the original `SharedPublicationCheck`, but the generated configuration names
  `SplitQuotientSpec`, which that facade does not export. The ordinary alternate-model case fails
  the same way. The resumable alternate-model case runs.
- The test computes alternate-model fingerprints without
  [tools/lib/TlaModules.ps1](tools/lib/TlaModules.ps1), while both runners include it. The
  ordinary and resumable alternate-model fingerprint assertions therefore differ; the resumable
  provenance assertion also fails on that mismatch.

The non-profile depth checks, live heartbeat check and sweep forwarding checks pass. The
profile failures do not affect the M3E worker's timed, non-profile TLC runs.
