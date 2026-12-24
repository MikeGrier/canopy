# CHECKLIST -- acadia

Completed items: [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md).

The plan for grounding acadia's models in its code. Each implementation's executions are recorded
as events at the points where its transitions take effect and checked against the model it
implements ([DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md)).
For durability, the surface acadia projects is a contract with named theorems, which `MemFs`'s
model refines and `OsFs` is verified against, with the theorems canopy relies on proved
([DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md)).

## M3V -- Verifying OsFs against the durability contract

Per [DESIGN-NOTES.md](DESIGN-NOTES.md#osfs-is-assumed-and-verified-by-directed-tests).

OV-1 is split at the trace boundary. OV-1.1 and OV-1.2 can proceed independently against the
same NDJSON action schema; OV-1.3 is independently implementable. OV-1.4 joins the first two for
end-to-end validation. Use the contract action names (`Write`, `AppendFile`, `Truncate`, `Move`,
`CreateDir`/`CreateDirAll`, `RemoveFile`/`RemoveDir`/`RemoveTree`, `Copy`, `SyncFile`/`SyncDir`,
`PublishNew`) and name paths and parents, move pairs when needed, and the values each action needs.
Publication is one event at placement, not its staging or hard-link steps
([DESIGN-NOTES.md](DESIGN-NOTES.md#publication-is-one-contract-action)).

- [x] <a id="ov-1"></a><a id="ov-11"></a>**OV-1.1** -- Added direct Vfs durability trace replay and Rust dispatch. -> [completed 2026-12-23](COMPLETED-CHECKLIST.md#ov-11)

- [x] <a id="ov-12"></a>**OV-1.2** -- Instrumented OsFs durability operations and publication placement. -> [completed 2026-12-23](COMPLETED-CHECKLIST.md#ov-12)

- [x] <a id="ov-13"></a>**OV-1.3** -- Validated record-log operations and torn-tail recovery on OsFs. -> [completed 2026-12-24](COMPLETED-CHECKLIST.md#ov-13)

- [ ] <a id="ov-14"></a>**OV-1.4** -- Run end-to-end `OsFs` durability traces on native Windows
  and Linux under WSL, through the Rust runner, and verify they are accepted by `DC-1`'s contract.
  Include a rejection control and record how to run both platforms. Depends on `OV-1.1` and
  `OV-1.2`; does not wait for `OV-1.3`.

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
