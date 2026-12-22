# CHECKLIST -- acadia

Completed items: [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md).

The plan for grounding acadia's models in its code: an execution of each implementation is recorded
as events at the points where its transitions take effect, and the recording is checked against the
model it implements. The investigation, the evidence for each choice and the prior art are in
[DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md).
Each milestone grounds one model against one implementation, smallest first; the recording side is
the lasting part, and the checker consumes it.

## M2 -- BoundedLock and WaiterQueue over `OsFs`'s locks

- [x] **OL-1** -- WSL recordings are replayed on Windows by the same Rust test. -> [completed 2026-12-21](COMPLETED-CHECKLIST.md#ol-1)

- [x] **OL-2** -- Linux OsFs records bounded requests, grants, expiry, releases and stray holds. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#ol-2)

- [x] **OL-3** -- WaiterQueue process identities and deadline ranks are configurable. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#ol-3)

- [x] **OL-4** -- WaiterQueue transitions are recorded and validated from Linux tests. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#ol-4)

- [x] **OL-5** -- Windows overlapped waits record grants, expiry and cancellation outcomes. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#ol-5)

## M3 -- MemFsDurability over `MemFs`

- [ ] **MD-1** -- Reconsider the checker for this model with the engineer. Its unlogged values
  range over inode tags and contents, where TLC must enumerate and Apalache need not; measure TLC on
  representative traces, and spike a windowed Apalache encoding (trace split into windows whose
  boundary states are logged) against it before deciding.

- [ ] **MD-2** -- Make [MemFsDurability.tla](spec/MemFsDurability.tla) take its paths, `Parent`
  table, `Moves` and step bound from the trace, leaving every exhaustive configuration's outcome
  and distinct-state count unchanged.

- [ ] **MD-3** -- Record `MemFs`'s durability events -- writes, renames, removals, syncs and
  crashes -- and validate traces from the durability and replay tests. An operation the model does
  not describe (append, `copy_file`, publication, metadata) is reported as a coverage gap, not
  filtered.

- [ ] **MD-4** -- Decide with the engineer, for each coverage gap MD-3 reports, whether the model
  grows to describe it or the gap is recorded as outside the model.

## M4 -- Creation and Coordination over acadia's implementations

- [ ] **CC-1** -- Decide with the engineer where acadia's Creation and Coordination conformance
  lives while canopy's import is parked. Canopy's harness on the implementation stash replays
  those models' TLC traces against acadia's contracts; its Creation replay depends only on acadia,
  while its Coordination process fixture uses canopy's store leases. The models themselves are in
  [canopy's spec directory](../canopy/spec/Coordination.tla).

- [ ] **CC-2** -- As CC-1 decides, regenerate the Creation corpus from `main`'s model and replay
  it against both coordination implementations.

- [ ] **CC-3** -- Trace validation of Coordination: record the shared implementation's steps
  through its step hook, one log per process with a per-process counter, merge them, and validate
  against a Coordination trace spec.
