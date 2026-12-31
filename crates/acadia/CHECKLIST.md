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

- [x] **MR-2.5** -- Built trace tables once per TLC run: constant caching on every launch, a sorted parent search, one-pass header checks. -> [completed 2026-12-29](COMPLETED-CHECKLIST.md#mr-25)

- [x] **MR-2.6** -- Computed the durability contract's path relations per use, so TLC no longer rebuilds them inside MemFs's contract instance. -> [completed 2026-12-29](COMPLETED-CHECKLIST.md#mr-26)

- [x] **MR-2.7** -- Encoded MemFs's carried snapshots sparsely, so a state grows with the snapshots in flight rather than Paths x Paths. -> [completed 2026-12-29](COMPLETED-CHECKLIST.md#mr-27)

- [x] **MR-2.8** -- Exported long automatic traces and checked them in a resumable, checkpointed run, [run-mr2-durability.ps1](../../tools/run-mr2-durability.ps1). -> [completed 2026-12-29](COMPLETED-CHECKLIST.md#mr-28)

- [x] **MR-2.9** -- Decoded MemFs values and zero fills without per-byte recursion, which overflowed TLC's stack. -> [completed 2026-12-29](COMPLETED-CHECKLIST.md#mr-29)

- [x] **MR-2.10** -- Publish durability progress under the stats lock through a unique temporary file.

- [x] **MR-2.11** -- Recorded adjacent appends to one file as one event and shrank the dribbled-ingest test to a 4,099-byte body. -> [completed 2026-12-29](COMPLETED-CHECKLIST.md#mr-211)

- [ ] **MR-2.12** -- Check the composition law that extending an append rests on: in the contract and
  in `MemFsDurability`, appending `a` then `b` reaches the state of appending `a` followed by `b`, and
  writing `v` then appending `s` the state of writing `v` followed by `s`, from every reachable state
  where the first step is enabled. State it as a TLAPS lemma for the contract and a TLC check for
  MemFs ([DESIGN-NOTES.md](DESIGN-NOTES.md#an-append-extends-the-write-it-follows)).

- [x] **MR-2.16** -- Rewrote the predicates a step evaluates under a quantifier so TLC does not fork on them. -> [completed 2026-12-30](COMPLETED-CHECKLIST.md#mr-216)

- [x] **MR-2.17** -- Recorded the creation of a lock's file in MemFs's durability trace. -> [completed 2026-12-30](COMPLETED-CHECKLIST.md#mr-217)

- [x] **MR-2.18** -- Recorded every kept file's bytes in a crash outcome, a file without durable bytes as empty. -> [completed 2026-12-30](COMPLETED-CHECKLIST.md#mr-218)

- [ ] **MR-2.13** -- Measure whether checking a trace's crash against the contract's crash
  enumeration still dominates once MR-2.16 has landed, and settle how trace checking maps a
  concrete crash onto the contract only if it does. `Vfs!Crash` ranges over
  `CrashStates(Paths, Empty)`, the product of each path's candidate nodes, which grows
  exponentially with the paths left unsynced. The stalls first attributed to it were TLC forking
  on disjunctions (MR-2.16): at a stalled 74-path `CrashOutcome` the product had 64 states and
  evaluated in under a second. It does dominate when many new names are unsynced: a crash outcome
  after creating 40 directories without syncing their parent has 2^40 crash states and does not
  finish. Options, if the enumeration does dominate on some trace: build the
  crash states path by path from only the candidates that match the concrete outcome, a
  deterministic refinement mapping that picks the most precise matching node, or check only
  MemFs's own crash outcome in traces and leave the contract's crash to the exhaustive
  configurations and proofs. Decide with the engineer
  ([DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-step-never-forks-on-a-state-predicate)).

- [ ] **MR-2.14** -- Bound the depth of every recursion TLC evaluates: logarithmic in its input,
  or bounded by structure such as directory nesting, never linear in paths, events or bytes. TLC
  evaluates each level on the Java stack, about 14 KB per level for the contract's crash
  outcomes, so linear recursion makes stack use grow with the input. Linear today: the contract's
  `CrashStates` (per path), `Zeros` (per byte) and `RecordLog`'s `Frames` (per record), all proved
  by TLAPS, and `RecordLogTrace`'s `Chars`, `TraceDecodeAt` and `HexAscii` (per character).
  Restate each as a closed form over positions where its shape allows, or by halving, and
  re-prove the contract definitions; add a test that checks a large trace with a crash on the
  default stack, then remove the `-Xss1g` reservation
  ([DESIGN-NOTES.md](DESIGN-NOTES.md#tlc-runs-with-a-64-mib-thread-stack)).

- [x] **MR-2.15** -- Killed full-run checks that outlast a stop or a check timeout, and checked traces past TLC's checkpoint level limit without checkpoints. -> [completed 2026-12-30](COMPLETED-CHECKLIST.md#mr-215)

## M3F -- Trace checking that costs what a step does

The full durability run over canopy's suite took 39 hours of single-worker TLC time, 35 of them in
twelve traces of 20,000 to 36,000 events. Two causes, measured on the first 2,000 events of the
longest trace: a step's cost grows with the namespace (13,660 paths) and, in a directory sync,
with a subtree's size squared; and eight of the twelve share an identical 20,331-event history
(a fixture forked per test), so that history is checked eight times. The goal is that checking a
trace costs what its steps change and what its history does not share, so a full run fits the
ordinary flow of development.

- [ ] **TC-1** -- Evaluate each child's base snapshot once per directory sync in
  `MemFsDurability`. `SyncedEntry`, `HasSnapshotBelow`, `SnapshotBelow`, `ReplacedBelow` and the
  refreshed snapshot call `BaseForChild(child)` for every path below the child, and
  `BaseForChild` builds the child's whole present subtree through `Recorded`, so one sync costs
  the square of the subtree: line 63 (`Recorded`) took 4.4 billion of the evaluations in 400
  events, an order of magnitude more than everything else. Bind the bases once per sync, test a
  base's emptiness without building it, and read a present subtree's entry directly. Verify: every
  `MemFsDurability*` and `MemFsScenarios` configuration keeps its outcome and, where it does not
  depend on worker scheduling, its distinct-state count; the durability trace tests pass; the
  2,000-event head is re-profiled and the gain recorded.

- [ ] **TC-2** -- Re-profile the 2,000-event head after TC-1 and remove every remaining term of a
  step whose cost grows faster than the namespace, in `MemFsDurability` and in the contract; the
  contract's directory sync walks each path's ancestors per path (`VfsDurability` line 111) and is
  the known candidate. Re-run the TLAPS gate for any contract definition that changes.

- [ ] **TC-3** -- Make a step's cost follow what it changes rather than the namespace (the horizon item
  SR-2, graduated here). After TC-1 and TC-2 a step still evaluates functions over every path -- full
  constructions in directory sync and move, and the refinement check `ContractMatches'` over every
  path -- so its cost is the namespace's size. Restate MemFs's per-path state as a base plus a
  compacted overlay of the paths that differ, and confine per-step evaluation, the refinement
  check included, to the paths a step can affect, with an argument recorded for why checking those
  paths suffices. Decide the scope with the measurements from TC-1 and TC-2 in hand, recording the
  decision; the contract's representation is TLAPS-proved and changes only with its proofs.

- [ ] **TC-4** -- Check a family of traces that share a history in one TLC run, as a tree. Exported
  traces whose events agree up to a fork (a fixture forked per test, a crash outcome applied to a
  fork) are merged into one trace whose events form a tree: the trace module consumes a child of
  the event it last consumed, so the shared history is checked once and each branch continues
  from its state. Merge headers when every shared path has one parent, and renumber a branch's
  paths otherwise. Acceptance is that every branch reaches its end; on a failure the runner checks
  the failing members on their own, so a rejection reports its event as now. Add tests: a family
  whose branches all pass, one with a rejected branch, and a single trace checked unchanged.

- [ ] **TC-5** -- Validate exported traces by family in
  [run-mr2-durability.ps1](../../tools/run-mr2-durability.ps1): group traces whose shared history
  is long enough to repay a merge, check each family as one job, and record every member in the
  ledger, so a resumed run and `-Trace` keep working per trace.

- [ ] **TC-6** -- Run the full durability run on canopy's suite and record its cost beside the
  39-hour baseline, in the decision that TC-4 and TC-5 record.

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

- [ ] **SR-3** -- Drop the events of a file created and removed between syncs, with nothing observing
  it between, from a recorded trace. Unlike extending an append this changes the model's state,
  since the contract records the removal as pending, so it needs its own argument, against the
  quotient's treatment of such a path as untouched. Gated on a trace whose cost comes from such
  files ([DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#an-append-extends-the-write-it-follows)).
