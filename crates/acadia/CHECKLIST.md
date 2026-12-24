# CHECKLIST -- acadia

Completed items: [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md).

The plan for grounding acadia's models in its code. Each implementation's executions are recorded
as events at the points where its transitions take effect and checked against the model it
implements ([DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md)).
For durability, the surface acadia projects is a contract with named theorems, which `MemFs`'s
model refines and `OsFs` is verified against, with the theorems canopy relies on proved
([DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md)).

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
