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

- [x] **TC-1** -- Read a directory sync's per-child base snapshot without building it. -> [completed 2026-12-31](COMPLETED-CHECKLIST.md#tc-1)

- [x] **TC-2** -- Made MemFs's per-path work in a step constant. -> [completed 2026-12-31](COMPLETED-CHECKLIST.md#tc-2)

- [x] **TC-4** -- Checked a family of traces that share a history in one TLC run, as a tree. -> [completed 2026-12-31](COMPLETED-CHECKLIST.md#tc-4)

- [x] **TC-5** -- Validated exported traces by family in the full durability run. -> [completed 2026-12-31](COMPLETED-CHECKLIST.md#tc-5)

TC-3 makes a step's cost follow what it changes rather than the namespace (the horizon item SR-2,
graduated here). Measured on the first 2,000 events of the longest trace: 5:58 as the model
stands, 3:33 with every contract action replaced by "contract unchanged", and the contract's
directory sync and move alone account for the difference. The refinement check `ContractMatches'`
runs only at a crash, which the long traces do not contain, so it is not in scope. The contract is
TLAPS-proved, so its expensive actions are restated beside it for trace checking and proved
equivalent, rather than changed in place; MemFs is not proved and is restated in place.

- [x] **TC-3.1** -- Checked traces against fast restatements of the contract's directory sync and move. -> [completed 2026-12-31](COMPLETED-CHECKLIST.md#tc-31)

- [x] **TC-3.2** -- Proved with TLAPS that the fast directory sync and move are the contract's. -> [completed 2026-12-31](COMPLETED-CHECKLIST.md#tc-32)

- [x] **TC-3.3** -- Built MemFs's table of subtrees down its table of children. -> [completed 2026-12-31](COMPLETED-CHECKLIST.md#tc-33)

- [x] **TC-3.4** -- Made MemFs's inode collection read the successor's inodes once per step rather than once per inode. -> [completed 2026-12-31](COMPLETED-CHECKLIST.md#tc-34)

- [x] **TC-6** -- Ran the full durability run on canopy's suite and recorded its cost beside the 39-hour baseline. -> [completed 2027-01-01](COMPLETED-CHECKLIST.md#tc-6)

- [x] **TC-7** -- Decided that the restated sync and move stay a trace-checking path beside the contract's own. -> [completed 2027-01-01](COMPLETED-CHECKLIST.md#tc-7)

- [ ] **TC-8** -- Schedule a full run so its wall time approaches its longest check. In TC-6
  ([DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-full-durability-run-after-the-restatements-and-families))
  two waits set the wall time, both from the queue's head waiting for every slot it needs while
  nothing may pass it:
  - the family of the eight `blob::scale` traces held all six slots for its 5,888 seconds, so the
    longest trace started only after it;
  - once the checks beside the longest trace ended, the 166-member family at the head of the queue
    waited for six slots, so for about two hours the longest trace ran alone with five slots idle
    and 615 checks queued behind the family; everything else then finished in about 14 minutes.

  Started at once beside the first family, the longest trace would have ended the run at about 2
  hours 20 minutes instead of 4 hours 12. A family's workers are idle through its shared history,
  so holding them all from the start buys little. Decide how a family's workers and the queue's
  order share the slots -- a family taking what is free rather than waiting for all it could use,
  the longest single checks starting first, smaller checks filling slots a waiting head cannot --
  and measure it with a full run.

- [ ] **TC-9** -- Establish whether a long TLC check slows with the age of its process. Resumed
  from its own checkpoint at event 29,060, the longest trace stepped at about twice the rate the
  process that wrote the checkpoint had been keeping over the same events
  ([DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-primed-aggregate-is-bound-as-a-value)). If it
  does, find the cause, or have the full run restart a long check from its checkpoint when its
  rate falls.

- [ ] **TC-10** -- Let short traces that share a fixture form families. A trace shorter than
  `-FamilyMinShared` events can join no family, so in TC-6 the 352 traces of
  `every_outcome_of_a_small_prepare_tail_rolls_back_or_forward_as_its_frame_requires`, of about 85
  events each, were checked one by one, each paying a TLC start for a few seconds of checking.
  Decide how a family's threshold should treat traces no longer than it -- a threshold relative to
  their length, or grouping by the longest prefix a set of traces shares -- and measure it.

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
