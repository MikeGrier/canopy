# CHECKLIST -- acadia

Completed items: [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md).

The plan for grounding acadia's models in its code. Each implementation's executions are recorded
as events at the points where its transitions take effect and checked against the model it
implements ([DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md)).
For durability, the surface acadia projects is a contract with named theorems, which `MemFs`'s
model refines and `OsFs` is verified against, with the theorems canopy relies on proved
([DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md)).

## M3R -- Preparing the MemFs durability model

Defects found reviewing M3, fixed before the contract's refinement leans on the model. Settling
each remedy is part of its item.

- [ ] **MR-1** -- `copy_file`'s durability event is not recorded where its transition takes
  effect. The copy runs as several chunked tree operations, each under its own acquisition of the
  tree mutex, and the `CopyFile` event is recorded afterwards under a fresh acquisition, so a
  concurrent mutation of the destination can be ordered wrongly in the log and no check of the log
  can detect it. This breaks the recording rule in
  [DESIGN-NOTES.md](DESIGN-NOTES.md#executions-are-checked-against-the-models), and the claim in
  [DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-durability-events-and-coverage-gaps) that mutations are
  recorded under the tree mutex at their transition is false for copy; the remedy includes
  superseding that claim.

- [ ] **MR-8** -- [MemFsDurability.tla](spec/MemFsDurability.tla) carries a step counter
  (`steps`) and monotonically allocated inode numbers (`nextInode`), so states that differ only in
  path length or allocation order never merge: the pattern that made canopy's models explode.
  Allocate the smallest free inode (or use model-value inodes under a `SYMMETRY`) and bound the
  exhaustive relation by its finite domains instead of a step count, keeping step counters only in
  the scenario modules. Compare distinct state counts before and after.

- [ ] **MR-5** -- The extended exhaustive configuration
  ([MemFsDurability-Extended.cfg](spec/MemFsDurability-Extended.cfg)) has two paths and three
  steps. It shows the new actions are well-formed; it is weak evidence that append, truncate, copy,
  publication and root-file sync compose correctly with renames, removals and crashes. Grow it as
  far as `MR-8` allows, and add scenarios, controls and probes for the new actions to
  [MemFsScenarios.tla](spec/MemFsScenarios.tla).

- [ ] **MR-3** -- `Metadata` events record reads, which change no durability state. `exists`
  reaches them through `metadata`, so traces grow with read traffic while the model gains almost
  nothing to check. The action was modeled because metadata had been listed as a coverage gap,
  not because it carries evidence; decide whether reads belong in the durability trace at all,
  keeping them only if they record an observed result the trace consumer checks.

- [ ] **MR-6** -- [vfs.rs](src/mem/vfs.rs) crossed the 32 KiB "large" threshold with the
  durability recording, and `MF-2` adds to it. Look for a fracture point; split only if a clean one
  exists.

## M3C -- The durability contract

- [ ] **DC-1** -- Write the `Vfs` durability contract as `spec/VfsDurability.tla`, a module with no
  mechanism, per [DESIGN-NOTES.md](DESIGN-NOTES.md#acadia-states-a-durability-contract),
  [DESIGN-NOTES.md](DESIGN-NOTES.md#the-durability-contract-is-whole-file-except-record-logs),
  [DESIGN-NOTES.md](DESIGN-NOTES.md#an-unsynced-append-keeps-the-synced-bytes) and
  [DESIGN-NOTES.md](DESIGN-NOTES.md#publication-is-one-contract-action): a live tree, its durable
  state, and a nondeterministic crash. Cover every durability-relevant `Vfs` operation (write,
  append, truncate, rename, file and directory creation and removal, copy, publication, file and
  directory sync). State as named properties what a consumer relies on (a synced file under synced
  names survives with its synced bytes; a rename leaves the old or the new destination, never a
  mixture; an unsynced append keeps the synced bytes), give each permission a witness (an unsynced
  change lost, an unsynced change kept, an append's tail, a leftover staging name), write the
  no-stale-data assumption as an assumption, and check it exhaustively at two or three paths with
  negative controls. No step counters and no allocated identities: state is per path, over finite
  sets of paths and values, so equivalent trees are equal states and the reachable graph is finite
  without a bound. Take the path topology as `MemFsDurability` does (`ParentTable`), so `DC-2`'s
  mapping also works for topologies taken from traces, and write Apalache type annotations from the
  start.

- [ ] **DC-2** -- Write the refinement mapping from [MemFsDurability.tla](spec/MemFsDurability.tla)
  to `DC-1`'s contract, per
  [DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-refines-the-durability-contract), and check it
  as a property both in the exhaustive configurations (the original and the extended relation) and
  in every `MemFsDurabilityTrace` configuration, with a negative control showing a broken mapping or
  a contract-violating action is caught. The mapping drops inode numbers; `MemFs`'s single-step
  publication maps to the contract's one publication action.

- [ ] **DC-3** -- Write the record log's contract as `spec/RecordLog.tla`, per
  [DESIGN-NOTES.md](DESIGN-NOTES.md#the-record-log-is-a-layer-over-the-vfs-contract): it
  `INSTANCE`s `DC-1`'s contract and describes `open`, `append`, `records` and `clear` as the `Vfs`
  actions they perform. State its theorem (after a crash the log reads as its synced records, then
  a prefix of the later ones, with at most a final torn record recognised as torn) and check it
  exhaustively at small scope, with negative controls (an append without its sync, a checksum that
  accepts a torn line). The record count is bounded by a maximum length, the only size parameter.

- [ ] **RL-1** -- Implement acadia's record log as
  [DESIGN-NOTES.md](DESIGN-NOTES.md#acadia-owns-a-text-record-log) specifies: `open`, `append`,
  `records` and `clear` over `Vfs`, lines `<checksum> <payload>\n` in UTF-8, payloads refused if
  not UTF-8 or containing a newline, a torn final line cut durably on open, a failing non-final line
  reported as corruption, and a pre-checksum log recognised as such. The checksum is CRC-32C,
  eight lowercase hex digits. Record its operations as trace events and validate them on `MemFs`
  against `DC-3`'s contract; `OV-1` covers `OsFs`.

  > **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> `Gated` -> `G-5`
  > (adopt acadia's record log for canopy's three logs). See [CHECKLIST.md](../canopy/CHECKLIST.md).

## M3M -- MemFs produces every permitted crash outcome

Per [DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-produces-every-permitted-crash-outcome).

- [ ] **MF-1** -- Model the crash outcome choice in [MemFsDurability.tla](spec/MemFsDurability.tla):
  each unsynced change lost or kept, and each indeterminate file or append tail resolved to one of
  the decision's five values (the synced bytes, the live bytes, a prefix of an unsynced append,
  zeros, nothing), with `DC-2`'s refinement holding over every choice.

- [ ] **MF-2** -- Implement the selection in `MemFs`. Start with a short design, recorded in
  [DESIGN-NOTES.md](DESIGN-NOTES.md), of how the fault-injection model gains its new kind of effect:
  an outcome chosen at a crash for a path, rather than the failure of a `Vfs` call. Then: a crash
  policy (lose every unsynced change, the default; keep every one; tear unsynced appends at a given
  point), per-path outcome rules, and an iterator over every permitted outcome of a small scenario.
  Record the chosen outcome in the durability trace so trace validation checks it. Tests: each
  policy, rules on named paths, the iterator's count for a fixed scenario, and the record log's
  torn-tail recognition run against torn and zero-filled tails produced this way.

  > **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> `Gated` -> `G-7`
  > (run canopy's crash tests under the new outcomes). See [CHECKLIST.md](../canopy/CHECKLIST.md).

## M3V -- Verifying OsFs against the durability contract

Per [DESIGN-NOTES.md](DESIGN-NOTES.md#osfs-is-assumed-and-verified-by-directed-tests).

- [ ] **OV-1** -- Record `OsFs`'s durability operations (writes, appends, truncates, renames,
  creations, removals, copies, file and directory syncs, and publication as one event at its
  placement, per [DESIGN-NOTES.md](DESIGN-NOTES.md#publication-is-one-contract-action)) as traces on
  Windows and Linux, and validate them against `DC-1`'s contract in the same Rust runner as the lock
  traces. Validate the record log's operations on `OsFs` against `DC-3`'s contract.

- [ ] **OV-2** -- Directed tests of `OsFs`'s composites: `publish_new` with taken staging names,
  a failure after staging, and the leftover staging sibling; `copy_file`'s offloaded and chunked
  paths and its refusals.

- [ ] **OV-3** -- A Linux crash suite under WSL2 with `dm-flakey`, per
  [DESIGN-NOTES.md](DESIGN-NOTES.md#osfs-is-assumed-and-verified-by-directed-tests): one scenario
  per durability contract theorem and per record-log rule, run through `OsFs` on ext4 and XFS made
  on a loop device beneath a `dm-flakey` target, crashed at each operation boundary of the scenario
  in turn (switch to dropping writes, suspended without freezing or flushing, remount the loop
  device). Check each surviving state by recording the scenario's operations and the observed state
  after the crash as a trace and validating it against the contracts with TLC. Needs root in the
  guest, not a reboot. Measure a full run's cost; if it is too slow for development, run a seeded
  random subset of crash points during development and all of them at the milestone's end, per
  [DESIGN-NOTES.md](DESIGN-NOTES.md#trace-validation-samples-during-development). The probe script
  is `.scratch/flakeyprobe.sh`
  ([DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md)).

- [ ] **OV-4** -- Linux crash states inside one operation: build `dm-log-writes` as a module for
  the running WSL kernel (it loads unsigned modules), record each scenario's writes beneath the
  target filesystem, and replay every prefix of the log into a fresh image, checking each against
  the contracts as `OV-3` does. This is where a torn append on Linux is found, if one exists; use
  appends that span a page boundary. Record how the module is built so a WSL kernel update can be
  followed.

## M3P -- Inductive invariants and proofs

Per [DESIGN-NOTES.md](DESIGN-NOTES.md#what-acadia-proves-and-what-it-checks).

- [ ] **PV-1** -- Write an inductive invariant for each safety theorem of `DC-1`'s contract and for
  `DC-3`'s record-log theorem, such that `Init => Inv`, `Inv /\ Next => Inv'` and
  `Inv => Theorem`; the record log's derives from the `Vfs` contract's append guarantee and the
  checksum rule. Check inductiveness with TLC from every state satisfying the invariant (not only
  reachable ones) and with Apalache at instances TLC cannot reach. Record the largest instances
  checked.

- [ ] **PV-2** -- Give `BoundedLock`'s safety properties (`CompatibleHolders`,
  `TimedOutHoldsNothing`, `StrayHasARequest`, `StrayRequiresPendingAcquisition`) inductive
  invariants, checked with TLC and Apalache as in `PV-1`. Checked, not proved. Depends on nothing
  in this file and may be done at any point.

- [ ] **PV-3** -- Prove `PV-1`'s invariants and the theorems they imply with TLAPS, for every
  instance. Install TLAPS where it runs (Linux, under WSL on this machine), pin its version in the
  repository's instructions alongside TLC's, and add a tool that checks the proofs and fails when
  any obligation is unproved.

## M3E -- Durability evidence from every MemFs run

- [ ] **MR-2** -- Durability traces are validated only by tests that opt in through
  `durability_fs()`, while lock traces are validated on every `MemFs` automatically. Canopy's
  tests, the heaviest users of `MemFs`, contribute no durability evidence, so the checker sees only
  hand-picked executions. Per
  [DESIGN-NOTES.md](DESIGN-NOTES.md#trace-validation-samples-during-development): record a
  durability trace from every `MemFs`, and validate a seeded random subset of them during
  development (seed printed with every run and settable, subset size a setting) and all of them in
  a full run at the milestone's end, before its commit. Document how to select the full run, and
  measure its cost on canopy's suite.

## Gated -- waiting on infrastructure this checklist does not provide

- [ ] **OV-5** -- A Windows crash suite: the contract's scenarios run through `OsFs` against NTFS
  in a Windows virtual machine crashed by a hard power-off, settling first what flushing a
  directory handle persists. Plan it separately; it is a substantial undertaking, and the approach
  is undecided. **BLOCKER:** needs infrastructure the repository does not have: a Windows guest
  under Hyper-V, which needs a Windows operating-system disk image to provision, and a host allowed
  to power it off. A container cannot substitute, since it can neither mount a target filesystem
  nor lose the kernel's page cache. Decide with the engineer how the guest is provisioned, where it
  runs, and who maintains it.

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
