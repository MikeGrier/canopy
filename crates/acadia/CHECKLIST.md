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

- [ ] **MR-2.18** -- Record the bytes of every file a crash outcome keeps, including a file with no
  durable bytes, which reads as empty. The recorder writes a crash outcome's data only for inodes
  with durable bytes, so a surviving file that was never synced -- a store's lock file, created
  empty, whose name a directory sync made durable -- is recorded as holding none. The model gives
  such a file `""` whenever `""` is a modelled value, and MR-2.17 made it one by recording the lock
  file's empty creation; four canopy record-log tail traces are then rejected at a crash outcome
  that loses every path. Taking the data from the event relies on the recorder writing every
  surviving file's bytes
  ([DESIGN-NOTES.md](DESIGN-NOTES.md#a-recorded-crash-outcome-is-checked-without-enumeration)).
  Record `""` for a kept file without durable bytes, add a test that a crash losing a never-synced
  empty file's unsynced state is accepted, and check the four rejected traces.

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

- [ ] **SR-2** -- Encode `MemFsDurability`'s per-path state (`live`, `durable`) as the namespace
  on entry to the trace plus a compacted overlay of the paths that differ from it, one entry per
  differing path and none for a path back at its base value, so that a state's size follows the
  working set rather than the header. Gated on a trace header large enough that one entry per
  header path costs more per state than the working set does; until then the per-path encoding is
  the cheaper one ([DESIGN-NOTES.md](DESIGN-NOTES.md#carried-snapshots-are-sparse)).

- [ ] **SR-3** -- Drop the events of a file created and removed between syncs, with nothing observing
  it between, from a recorded trace. Unlike extending an append this changes the model's state,
  since the contract records the removal as pending, so it needs its own argument, against the
  quotient's treatment of such a path as untouched. Gated on a trace whose cost comes from such
  files ([DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#an-append-extends-the-write-it-follows)).
