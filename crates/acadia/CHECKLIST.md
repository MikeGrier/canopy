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

## Open design questions -- what acadia's models establish

Raised in [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md).
Their answers decide the remedies for `MR-3`, `MR-4` and `MR-5` below.

- [x] **TG-1** -- Acadia states a durability contract with named theorems. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#tg-1)

- [x] **TG-2** -- MemFsDurability stays and refines the contract, checked exhaustively and per trace. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#tg-2)

- [x] **TG-3** -- OsFs is assumed to conform, verified by traces, directed tests and a VM crash suite. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#tg-3)

- [x] **TG-4** -- Prove the contract and record-log safety theorems; check lock invariants; small scope for the rest. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#tg-4)

- [x] **TG-6** -- The contract is whole-file, except record logs. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#tg-6)

- [x] **TG-7** -- The contract promises nothing about an unsynced in-place overwrite. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#tg-7)

- [ ] **TG-9** -- Decide whether the byte-level fact behind a recognisable torn record is a stated
  assumption: an unsynced append reads after a crash as a prefix of the appended bytes, possibly
  followed by zeros, never later bytes without earlier ones. Canopy's commit log, directory-sync
  debt record and publication record rely on it; without it a log could read as zeros followed by
  a newline-terminated fragment, which canopy reports as corruption (`D56`). Establish what NTFS,
  ext4 and the other target filesystems actually guarantee, from documentation or a crash test.
  Moot once `RL-1` lands: checksummed records read as torn however the append was persisted.

- [x] **TG-10** -- Acadia owns a record log, framed as checksummed UTF-8 text lines. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#tg-10)

- [x] **TG-8** -- MemFs produces every permitted crash outcome, selected explicitly. -> [completed 2026-12-22](COMPLETED-CHECKLIST.md#tg-8)

## M3C -- The durability contract

- [ ] **DC-1** -- Write acadia's durability contract as a TLA+ module with no mechanism, per
  [DESIGN-NOTES.md](DESIGN-NOTES.md#acadia-states-a-durability-contract): a live tree, its durable
  state, and a nondeterministic crash. State as named properties what a consumer relies on (a
  synced file under synced names survives with its synced bytes; a rename leaves the old or the new
  destination, never a mixture), give each permission (an unsynced change may be lost) a witness,
  write the no-stale-data assumption as an assumption, and check it exhaustively at two or three
  paths with negative controls. No step counters and no allocated identities: state is per path,
  over finite sets of paths and values, so equivalent trees are equal states and the reachable
  graph is finite without a bound; the record log's maximum length is the only size parameter.

- [ ] **DC-2** -- Write the refinement mapping from [MemFsDurability.tla](spec/MemFsDurability.tla)
  to `DC-1`'s contract, per
  [DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-refines-the-durability-contract), and check it
  as a property both in the exhaustive configurations (the original and the extended relation) and
  in every `MemFsDurabilityTrace` configuration, with a negative control showing a broken mapping or
  a contract-violating action is caught. Re-evaluate `MR-3` and `MR-4` against it: under a
  refinement, modelling `MemFs`'s own choices is legitimate wherever the mapping holds.

- [ ] **RL-1** -- Implement acadia's record log as
  [DESIGN-NOTES.md](DESIGN-NOTES.md#acadia-owns-a-text-record-log) specifies: `open`, `append`,
  `records` and `clear` over `Vfs`, lines `<checksum> <payload>\n` in UTF-8, payloads refused if
  not UTF-8 or containing a newline, a torn final line cut durably on open, a failing non-final line
  reported as corruption, and a pre-checksum log recognised as such. The checksum is CRC-32C,
  eight lowercase hex digits. Record its operations as trace events
  and validate them against `DC-1`'s contract, on `MemFs` and `OsFs`.

  > **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> `Gated` -> `G-5`
  > (adopt acadia's record log for canopy's three logs). See [CHECKLIST.md](../canopy/CHECKLIST.md).

## M3M -- MemFs produces every permitted crash outcome

Per [DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-produces-every-permitted-crash-outcome). Follows
`DC-2`, whose refinement checks that every outcome stays within the contract.

- [ ] **MF-1** -- Model the crash outcome choice in [MemFsDurability.tla](spec/MemFsDurability.tla):
  per unsynced change, lost or kept; per unsynced append, a prefix; per unsynced extension, the
  data or zeros; with `DC-2`'s refinement holding over every choice. Do `MR-8` first if the
  added choices make the exhaustive configurations too large.

- [ ] **MF-2** -- Implement the selection in `MemFs`: a crash policy (lose every unsynced change,
  the default; keep every one; tear unsynced appends at a given point), per-path outcome rules in
  the fault-injection model, and an iterator over every permitted outcome of a small scenario.
  Record the chosen outcome in the durability trace so trace validation checks it. Tests: each
  policy, rules on named paths, the iterator's count for a fixed scenario, and the record log's
  torn-tail recognition run against torn and zero-filled tails produced this way.

  > **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> `Gated` -> `G-7`
  > (run canopy's crash tests under the new outcomes). See [CHECKLIST.md](../canopy/CHECKLIST.md).

## M3V -- Verifying OsFs against the durability contract

Per [DESIGN-NOTES.md](DESIGN-NOTES.md#osfs-is-assumed-and-verified-by-directed-tests).

- [ ] **OV-1** -- Record `OsFs`'s durability operations (writes, appends, truncates, renames,
  creations, removals, file and directory syncs, `publish_new`'s stage, sync and placement, and
  `copy_file`) as traces on Windows and Linux, and validate them against `DC-1`'s contract in the
  same Rust runner as the lock traces.

- [ ] **OV-2** -- Directed tests of `OsFs`'s composites: `publish_new` with taken staging names,
  a failure after staging, and the leftover staging sibling; `copy_file`'s offloaded and chunked
  paths and its refusals.

- [ ] **OV-3** -- A Linux crash suite under WSL2 with `dm-flakey`, per
  [DESIGN-NOTES.md](DESIGN-NOTES.md#osfs-is-assumed-and-verified-by-directed-tests): one scenario
  per durability contract theorem and per record-log rule, run through `OsFs` on ext4 and XFS made
  on a loop device beneath a `dm-flakey` target, crashed at each operation boundary of the scenario
  in turn (switch to dropping writes, suspended without freezing or flushing, remount the loop
  device) and the surviving state checked against the contract. Needs root in the guest, not a
  reboot. Decide with the engineer whether it runs in the ordinary Linux suite or on request.
  The probe script is `.scratch/flakeyprobe.sh`
  ([DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md)).

- [ ] **OV-4** -- Linux crash states inside one operation: build `dm-log-writes` as a module for
  the running WSL kernel (it loads unsigned modules), record each scenario's writes beneath the
  target filesystem, and replay every prefix of the log into a fresh image, checking each against
  the contract. This is where a torn append on Linux is found, if one exists; use appends that
  span a page boundary. Record how the module is built so a WSL kernel update can be followed.

## M3P -- Inductive invariants and proofs

Per [DESIGN-NOTES.md](DESIGN-NOTES.md#what-acadia-proves-and-what-it-checks).

- [ ] **PV-1** -- Write an inductive invariant for each safety theorem of `DC-1`'s durability
  contract, the record log's prefix property included, such that `Init => Inv`,
  `Inv /\ Next => Inv'` and `Inv => Theorem`. Check inductiveness with TLC from every state
  satisfying the invariant (not only reachable ones) and with Apalache at instances TLC cannot
  reach, adding the type annotations Apalache needs. Record the largest instances checked.

- [ ] **PV-2** -- Give `BoundedLock`'s safety properties (`CompatibleHolders`,
  `TimedOutHoldsNothing`, `StrayHasARequest`, `StrayRequiresPendingAcquisition`) inductive
  invariants, checked with TLC and Apalache as in `PV-1`. Checked, not proved.

- [ ] **PV-3** -- Prove `PV-1`'s invariants and the theorems they imply with TLAPS, for every
  instance. Install TLAPS where it runs (Linux, under WSL on this machine), pin its version in the
  repository's instructions alongside TLC's, and add a tool that checks the proofs and fails when
  any obligation is unproved.

## Gated -- waiting on infrastructure this checklist does not provide

- [ ] **OV-5** -- A Windows crash suite: the contract's scenarios run through `OsFs` against NTFS
  in a Windows virtual machine crashed by a hard power-off, settling first what flushing a
  directory handle persists. Plan it separately; it is a substantial undertaking. **BLOCKER:**
  needs infrastructure the repository does not have: a Windows guest under Hyper-V and a host
  allowed to power it off. A container cannot substitute, since it can neither mount a target
  filesystem nor lose the kernel's page cache. Decide with the engineer where the VM runs and who
  provisions it.

## M3R -- Findings from reviewing M3

Problems found in the M3 work after it landed. Each names the defect; none has an agreed remedy
yet, and settling the remedy is part of the item.

- [ ] **MR-1** -- `copy_file`'s durability event is not recorded where its transition takes
  effect. The copy runs as several chunked tree operations, each under its own acquisition of the
  tree mutex, and the `CopyFile` event is recorded afterwards under a fresh acquisition, so a
  concurrent mutation of the destination can be ordered wrongly in the log and no check of the log
  can detect it. This breaks the recording rule in
  [DESIGN-NOTES.md](DESIGN-NOTES.md#executions-are-checked-against-the-models), and the claim in
  [DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-durability-events-and-coverage-gaps) that mutations are
  recorded under the tree mutex at their transition is false for copy; the remedy includes
  superseding that claim.

- [ ] **MR-2** -- Durability traces are validated only by tests that opt in through
  `durability_fs()`, while lock traces are validated on every `MemFs` automatically. Canopy's
  tests, the heaviest users of `MemFs`, contribute no durability evidence, so the checker sees only
  hand-picked executions.

- [ ] **MR-3** -- `Metadata` events record reads, which change no durability state. `exists`
  reaches them through `metadata`, so traces grow with read traffic while the model gains almost
  nothing to check. The action was modeled because metadata had been listed as a coverage gap,
  not because it carries evidence; whether reads belong in the durability trace at all is open.

- [ ] **MR-4** -- `PublishNew` models `MemFs`'s single atomic step, not the `Vfs` contract.
  `OsFs` stages, syncs and links, and the contract permits a crash to leave a staging sibling, so
  [MemFsDurability.tla](spec/MemFsDurability.tla) now describes the simulator's implementation
  choice rather than the behaviour every backend owes. Whether the model is of `MemFs` or of the
  contract needs deciding for publication, and probably for the model as a whole.

- [ ] **MR-5** -- The extended exhaustive configuration
  ([MemFsDurability-Extended.cfg](spec/MemFsDurability-Extended.cfg)) has two paths and three
  steps. It shows the new actions are well-formed; it is weak evidence that append, truncate, copy,
  publication and root-file sync compose correctly with renames, removals and crashes. There are
  no scenarios, controls or probes for the new actions in
  [MemFsScenarios.tla](spec/MemFsScenarios.tla).

- [ ] **MR-6** -- [vfs.rs](src/mem/vfs.rs) crossed the 32 KiB "large" threshold with the
  durability recording. Look for a fracture point; split only if a clean one exists.

- [ ] **MR-7** -- M2 is complete but its items still sit in this file. Move them to
  [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md) under a milestone heading.

- [ ] **MR-8** -- [MemFsDurability.tla](spec/MemFsDurability.tla) carries a step counter
  (`steps`) and monotonically allocated inode numbers (`nextInode`), so states that differ only in
  path length or allocation order never merge: the pattern that made canopy's models explode.
  Before `DC-2` relies on the model at larger instances, allocate the smallest free inode (or use
  model-value inodes under a `SYMMETRY`) and bound the exhaustive relation by its finite domains
  instead of a step count, keeping step counters only in the scenario modules. Compare distinct
  state counts before and after.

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
