# Resolved Test Failures

## Resolved 2026-12-09 09:50:30 -05:00 -- Upgrade resumption bounded as a whole

The established cause was the deadline, not a stall: a resuming writer reported nothing between
`opened` and `recovered`, so `STEP_DEADLINE` (30 s) bounded the whole resumption, whose length
grows with its migration units. Each fresh unit is a 64-document transaction that took about 5 s
with the test alone and about 12 s with three such tests running together, against Collection at
0.8 s and Completion at 18 ms. The `resume-upgrade` fixture mode now reports `recovery-step:<phase>`
after each step, from `RecoveryProgress::unit_phase`, and `Writer::expect_recovered` in
[shared_count.rs](tests/shared_count.rs) bounds each step rather than the resumption. The test
and the two other resumption tests that had started failing the same way
(`upgrades::a_failed_body_leaves_fence_and_intent_without_an_abandoned_owner_record`,
`shared_backend::interrupted_shared_schema_upgrade_resumes_with_target_units`) pass in the full
suite. A single unit taking longer than the deadline under load remains possible and is recorded
separately in [UNRESOLVED-TEST-FAILURES.md](UNRESOLVED-TEST-FAILURES.md). The original
observation follows, unchanged.

### Observed 2026-11-18 -- `shared_count` `upgrades::a_killed_upgrader_resumes_after_every_durable_body_boundary` times out in the full suite

Seen on Windows while finishing acadia's fifth-review fixes (acadia
[CHECKLIST.md](../acadia/COMPLETED-CHECKLIST.md) M28 to M31). Run with the rest of the package, the test
fails at
[shared_count.rs](tests/shared_count.rs) `Writer::expect`: the resuming writer does not report
`recovered` within `STEP_DEADLINE` (30 s). Run alone it passes, taking about 33 s for all its
units.

- **Not caused by the change under test.** With the acadia changes stashed, the full suite at
  `e422686` fails the same way, three runs out of three; the same commit's full run passed on
  2026-11-17.
- **Suspected load, not established.** The test kills and resumes an upgrader once per body unit,
  each resume spawning a process that recovers the store, while the other cross-process tests in
  the binary run in parallel. A per-step deadline sized for an idle machine is the first thing to
  check; a resume that genuinely stalls behind another test's process is the second.
