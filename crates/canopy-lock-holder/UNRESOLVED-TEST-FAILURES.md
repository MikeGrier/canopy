# Unresolved Test Failures

## 2026-12-09 -- `shared_count` upgrader unit steps can exceed `STEP_DEADLINE` in the full suite

Seen on Windows while verifying canopy's M13-13 (an I/O error inside a recovery unit ends the
instance). In one full `cargo test -p canopy-lock-holder` run,
`upgrades::competing_upgraders_release_shared_tiers_and_finish_without_deadlock` and
`upgrades::an_unsafe_upgrade_drains_attached_readers_of_every_admissible_schema` failed at
[shared_count.rs](tests/shared_count.rs) `Writer::expect` with
`the writer did not report "unit:3": Err(Timeout)`; the next full run of the `shared_count` binary
passed all 36 tests.

- **Not caused by the change under test.** The failing step is one `SchemaUpgrade::step`, whose
  migration unit is a 64-document transaction; M13-13 changes recovery steps, not upgrade steps.
- **Load, measured but not fixed.** A fresh unit took about 5 s with one upgrade test alone and
  about 12 s with three running together, so the full binary's parallel cross-process tests can
  push one unit past the 30 s deadline. The resumption form of this timeout was resolved by
  bounding each recovery step ([RESOLVED-TEST-FAILURES.md](RESOLVED-TEST-FAILURES.md)); a single
  unit has no smaller step to bound, so the remaining choices are a deadline sized for a loaded
  machine, fewer documents per fixture unit, or serializing the upgrade tests.
