# CHECKLIST -- acadia

Completed items: [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md).

The plan for grounding acadia's models in its code. Each implementation's executions are recorded
as events at the points where its transitions take effect and checked against the model it
implements ([DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md)).
For durability, the surface acadia projects is a contract with named theorems, which `MemFs`'s
model refines and `OsFs` is verified against, with the theorems canopy relies on proved
([DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md)).

## M3N -- Case-preserving, case-insensitive names in MemFs and traces

Per [DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-case-modes-follow-the-windows-upcase-table).

- [ ] **CN-1** -- Record the Windows upper-case mapping of every UTF-16 code unit
  (U+0000..U+FFFF; surrogate code units, and so every code point above U+FFFF, map to
  themselves) into a checked-in, memory-dense table with a lookup, and a Windows-only generator
  that rewrites it from the host. The mapping is the locale-independent OS table that NTFS's case
  mapping is built from (as `CompareStringOrdinal` uses when ignoring case), not a locale-sensitive
  one. Proposed encoding: runs of start, length, delta and stride, searched by binary search. The
  generator is run on demand; nothing checks the table against later Windows releases.

- [ ] **CN-2** -- Give `MemFs` a case mode fixed when it is constructed: case-sensitive (today's
  behavior), or case-preserving and case-insensitive by the CN-1 table. In the insensitive mode
  every lookup compares folded names, an entry keeps the spelling it was created with, a rename
  that changes only case changes that spelling in place, and the durable tree carries spellings
  so a crash recovers the durable one. `MemFs::new` stays case-sensitive; the insensitive mode has
  its own constructor.

- [ ] **CN-3** -- Identify durability-trace paths by the backend's name comparison: a
  case-insensitive `MemFs` by the CN-1 table, and `OsFs` on a case-insensitive host the same way,
  so a rename that changes only case is the in-place rename and later operations through either
  spelling reach the same model path. Add a Windows `OsFs` trace test and a case-insensitive
  `MemFs` trace test that rename a name to a different case and keep using both spellings.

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

## M-infinity -- Horizon

- [ ] **SR-1** -- Reduce the TLC sweep's run time, starting with `MemFsDurability-Extended`, whose
  closure takes hours of exploration. Look for new quotients (a `VIEW` or symmetry that keeps only
  what its properties read), smaller configurations that reach the same rules, or other
  reductions, and re-tier any configuration whose cost stays in hours. Its run time was accepted
  as it is at the M3P boundary.
