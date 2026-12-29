# CHECKLIST -- acadia

Completed items: [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md).

The plan for grounding acadia's models in its code. Each implementation's executions are recorded
as events at the points where its transitions take effect and checked against the model it
implements ([DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md)).
For durability, the surface acadia projects is a contract with named theorems, which `MemFs`'s
model refines and `OsFs` is verified against, with the theorems canopy relies on proved
([DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md)).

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

- [x] **MR-2.1** -- Emit timed TLC heartbeats and classify worker timeouts; verify live output.

- [x] **MR-2.2** -- Auto-resume M3E workers from completed checkpoints and emit them every 30 minutes.

- [x] **MR-2.3** -- Default M3E projection workers to eight hours.

- [x] **MR-2.4** -- Stop timed workers at the next checkpoint using a marker removed on start.

- [x] **MR-2.5** -- TLC spends hours before its first state on a 7,138-path trace header. A
  configuration that substitutes a definition for a constant (`ParentTable <- TraceParents`) is
  re-evaluated at every reference unless TLC's `aggressiveConstantCaching` is set, and
  `TraceParents` filtered, rebuilt and sorted every parent entry for each path. Launch TLC with
  constant caching from every runner (the PowerShell tools through `Get-TlcJvmArguments`, and the
  Rust trace validator), build `TraceParents` in `MemFsDurabilityTrace` and `VfsDurabilityTrace`
  by one native sort and a binary search per path, and check the header's shape in one pass.
  Measure TLC's startup on the M3E headers before relaunching the workers.

- [x] **MR-2.6** -- `MemFsDurability` checks each action against an `INSTANCE` of the public
  contract whose substitutions include state variables, and TLC does not cache that instance's
  derived tables (`ChildrenOf`, `AncestorsOf`, `BelowOf`): on a 7,138-path header a single
  `SyncDir` rebuilds them for minutes. Restate the contract's path relations so that they need no
  caching: compute `Children` and `Ancestors` per use, test subtree membership per path with
  `Under`, decide per path whether a directory sync discards it, re-prove the contract's theorems
  with TLAPS, and re-measure the M3E workers
  ([DESIGN-NOTES.md](DESIGN-NOTES.md#the-contract-computes-path-relations-per-use)).

- [ ] **MR-2.7** -- `MemFsDurability`'s `carried` maps every path to a snapshot that is itself a
  function over every path, so each state TLC generates fingerprints a Paths x Paths table and
  `SnapshotEmpty` scans every path; on a 7,138-path header MemFs worker `a` advances about five
  states a minute, which puts the full 25,709-event trace out of reach. **BLOCKER:** a
  design decision on the implementation model's state. A sparse representation (a snapshot as a
  function over only the paths it records, or `carried` over only the paths that carry one)
  changes `MemFsDurability`'s variables and every action that reads them, and with them the
  quotient and trace modules built on it. Decide with the engineer.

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

## M-infinity -- Horizon

- [ ] **SR-1** -- Reduce the TLC sweep's run time, starting with `MemFsDurability-Extended`, whose
  closure takes hours of exploration. Look for new quotients (a `VIEW` or symmetry that keeps only
  what its properties read), smaller configurations that reach the same rules, or other
  reductions, and re-tier any configuration whose cost stays in hours. Its run time was accepted
  as it is at the M3P boundary.
