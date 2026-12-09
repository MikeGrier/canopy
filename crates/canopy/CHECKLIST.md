# CHECKLIST -- formal state model (TLA+) and code conformance

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Formal state model in TLA+". Discussion:
[DESIGN-SESSION-2026-11-10-formal-model.md](design-sessions/DESIGN-SESSION-2026-11-10-formal-model.md).
Completed items: [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md).

An item's ID is its milestone and its place there (`M6-2`, or `G-1` for a gated item); `(was ...)`
names the ID that design notes and the archive cite it by.

## Gated -- waiting on an event this checklist does not schedule

Each item here names the event it waits on; it joins a milestone once that event has happened.

- [ ] **G-1** (was `SPEC-2.4`) -- Verify the TLA+ sweep workflow on `main`, as
  [DESIGN-NOTES.md](DESIGN-NOTES.md) "The full sweep runs when main changes what it covers"
  specifies: the push that brings it to `main` starts a run of the probes and the sweep, and a push
  that changes nothing it covers starts none. Time that run on the hosted runner, and decide with
  the engineer whether the runner stays hosted or becomes self-hosted, recorded in the same
  decision. Waits on the workflow reaching `main`.

- [x] **G-3** -- The quotient soundness obligations supersede long positive unreduced closures;
  bounded pairs still compare outcomes and reduced violations still require raw confirmation.
  -> [completed 2026-12-05](COMPLETED-CHECKLIST.md#g-3-2026-12-05)

## M9+ -- Concrete Canopy schema migrations

- [ ] **CANOPY-MIGRATION** -- Specify a concrete Canopy source/target schema change and supply its
  store-owned idempotent units to the migration engine. **BLOCKER:** the repository defines Canopy
  schema 1 but no newer schema's data or layout changes. The engineer agreed on 2026-11-14 that the
  engine must reject undefined transitions rather than invent a format change. Graduate this item
  when a concrete schema change is specified; the generic engine is the current milestone's work.

## M11 -- Conformance harness

- [x] **M11-1** (was `FM-3.1`) -- Export TLC behaviours as a JSON trace corpus: every timeline's replay, random walks of the protocol as built, and the named defects' counterexamples. -> [completed 2026-11-15](COMPLETED-CHECKLIST.md#m11-1)

- [x] **M11-2** (was `FM-3.2`) -- The replay harness and `PointerPublication`'s bridge: every `PointerPublication` trace replays against `Store` on `MemFs` + `FaultyFs`, with the model refined to the store's commit-log handling. -> [completed 2026-11-15](COMPLETED-CHECKLIST.md#m11-2)

- [x] **M11-3** -- `Creation`'s bridge and the step scheduler: every `Creation` trace replays against acadia's creation contract through both implementations, with the model refined to the code's decisions. -> [completed 2026-11-15](COMPLETED-CHECKLIST.md#m11-3)

- [x] **M11-4** -- Map `Coordination`'s writer actions to the code, and agree the step hook with the engineer: the inventory, the hook's interface, the abstract write's binding, and the writer-only corpus. -> [completed 2026-11-15](COMPLETED-CHECKLIST.md#m11-4)
  > **CROSS-COMPONENT HANDOFF:** next work is in component `crates/acadia` -> M4 -> `AC-5` (the
  > shared implementation's step hook). See [COMPLETED-CHECKLIST.md](../acadia/COMPLETED-CHECKLIST.md#ac-5).

- [x] **M11-5** -- `Coordination`'s writer actions bound to the code: every writer trace replays against acadia's contract through each implementation whose behaviour it is, with the model refined to the code's recovery and crash. -> [completed 2026-11-15](COMPLETED-CHECKLIST.md#m11-5)

- [x] **M11-6** -- The SharedPublication Store replay binds document and recovery steps to both coordination implementations. -> [completed 2026-11-16](COMPLETED-CHECKLIST.md#m11-6)

- [x] **M11-7** -- Bound the remaining Coordination bridge actions and classified every control timeline. -> [completed 2026-11-20](COMPLETED-CHECKLIST.md#m11-7)

- [x] **M11-8** -- The conformance replay detects removal of collection's namespace sync at the durable-changing `CollSync` action. -> [completed 2026-11-20](COMPLETED-CHECKLIST.md#m11-8)

- [x] **M11-9** -- Establish the recovery quotient through an executable reduced/unreduced pair gate. -> [completed 2026-11-22](COMPLETED-CHECKLIST.md#m11-9)

- [x] **M11-10** -- Recovery completion rechecks claims after an intervening holder. -> [completed 2026-11-20](COMPLETED-CHECKLIST.md#m11-10)

- [x] **M11-11** -- Check the soundness of `SharedPublicationCheck`'s `QuotientView` one step at a time. -> [completed 2026-11-22](COMPLETED-CHECKLIST.md#m11-11)

- [x] **M11-12** -- Collapse unnamed blob versions in `QuotientView`. -> [completed 2026-11-22](COMPLETED-CHECKLIST.md#m11-12)

## M12 -- Extend the publication model

- [x] **M12-1** -- Extend the publication model to multi-document transaction swap sets. -> [completed 2026-11-23](COMPLETED-CHECKLIST.md#m12-1)

- [x] **M12-2** -- Extended publication swap sets with namespace removal, directory creation and torn directory intent recovery. -> [completed 2026-11-25](COMPLETED-CHECKLIST.md#m12-2)

- [x] **M12-3** -- Direct repair from bounded external replica damage is modelled and replayed. -> [completed 2026-11-26](COMPLETED-CHECKLIST.md#m12-3)

- [x] **M12-4** -- Scrub snapshot, per-document repair, removal races and retry are modelled and replayed. -> [completed 2026-11-26](COMPLETED-CHECKLIST.md#m12-4)

- [x] **M12-5** -- Bounded read reports, oldest eviction, loss and reverified drain are modelled and replayed. -> [completed 2026-11-26](COMPLETED-CHECKLIST.md#m12-5)

## M13 -- Prove the recovery view sound

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "The recovery view's soundness is proved per action".

M13 and M13+ are the intended plan, a stake in the ground that is revised as it meets reality. Any
finding that bears on what a later item assumes stops the work at that point, and every item after
it in this checklist, G-3 and M14+ included, is reconsidered with the engineer before any of them
proceeds. A disproof of a reduction -- a soundness or commutation obligation that fails other than
through a mistake in how it is written, or a reduced and an unreduced run whose outcomes disagree --
is the clearest such finding, but not the only one: a defect of the model, a cost far from its
estimate, a tool that cannot do what an item expects of it, or a result that changes what the
remaining items are for all qualify. A finding that is work gets an item of its own.

- [x] **M13-0** -- Live transactions end without recovery, node removal follows its path, and the shared-publication corpus replays against Store. -> [completed 2026-12-04](COMPLETED-CHECKLIST.md#m13-0)

- [x] **M13-1** -- Publication actions are named for TLC coverage, and M13-0's state growth is attributed. -> [completed 2026-12-04](COMPLETED-CHECKLIST.md#m13-1)

- [x] **M13-2** -- Recovery runs end at the first acquisition that finds nothing left, with bounded step waits. -> [completed 2026-12-04](COMPLETED-CHECKLIST.md#m13-2)

- [x] **M13-3** -- Apalache v0.63.0 is pinned beside TLC with a checked runner on JDK 25. -> [completed 2026-12-04](COMPLETED-CHECKLIST.md#m13-3)

- [x] **M13-4** -- The publication chain typechecks through Apalache without changing TLC outcomes. -> [completed 2026-12-04](COMPLETED-CHECKLIST.md#m13-4)

- [x] <a id="second-process-commutation-before-view-proof"></a>**M13-4A** -- A waiting process's
  local work is ordered before holder work when no observable fault remains. -> [completed 2026-12-05](COMPLETED-CHECKLIST.md#m13-4a)

- [x] **M13-5** -- The quotient's induction facts are initiation- and consecution-checked at the
  model's maximum dimensions. -> [completed 2026-12-05](COMPLETED-CHECKLIST.md#m13-5)

- [x] **M13-6** -- Every quotient action family commutes with version, count and transaction-cell
  renaming. -> [completed 2026-12-05](COMPLETED-CHECKLIST.md#m13-6)

- [x] **M13-7** -- Every non-bijective distinction forgotten by the view has a same-action
  irrelevance obligation. -> [completed 2026-12-05](COMPLETED-CHECKLIST.md#m13-7)

- [x] **M13-8** -- The over-approximation theorem and the proof-backed pair gate. -> [completed 2026-12-05](COMPLETED-CHECKLIST.md#m13-8)

- [x] **M13-9** -- TLC profile mode records action coverage and sampled quotient views without
  changing the checked outcome. -> [completed 2026-12-05](COMPLETED-CHECKLIST.md#m13-9)

- [x] <a id="closure-blocking-model-defects"></a>**M13-10** -- The closure estimate's three model
  defects are fixed, each with a witness or control replayed against Store. ->
  [completed 2026-12-06](COMPLETED-CHECKLIST.md#m13-10)

- [ ] <a id="request-budget-guard"></a>**M13-11** -- The ordinary request and write budget is a
  guard on the step rather than only a constraint on the state. No behaviour within the bound
  changes. Proposed as removing 28.6 percent of the two-process `HealthyTransactions` states; that
  figure was a sampling artifact -- TLC evaluates the sampling invariant on successors the
  constraint then discards, and never stores them. Measured 2026-12-07 with the guard in place
  (`OperationCounts` in [SharedPublication.tla](spec/SharedPublication.tla)): the one-process
  `HealthyTransactions` closure is unchanged at 1,845,216 distinct states and generates 4 percent
  fewer successors (3,215,751 against 3,357,277). Kept because it is cheap and neutral; remaining
  work is the verification below.

  The two-process `HealthyTransactions` closure with the guard, run for coverage on 2026-12-08, is
  also unchanged at 190,489,786 distinct states and generates 13 percent fewer (470,224,894 against
  541,475,034).

  Verify: the one-process `HealthyTransactions` (done: 1,845,216, unchanged) and `RecordTxn` pass;
  every item-tier configuration keeps its outcome.

- [ ] <a id="stateless-recovery-steps"></a>**M13-12** -- A recovery step chooses its unit from
  durable state alone. Each acquisition of writer exclusion in a recovery run finds the first
  phase with durable work -- the directory record, a pending publication, a prepared or begun
  transaction, an ended one to collect, the claims, an upgrade body, and last the completion --
  does that one unit, and releases. Nothing a process remembers between steps decides what it
  does next, so a run cannot be stale and a second recoverer's run is the same run. `Store`'s
  `Recovery` keeps only what it reports (`done`, `known`); the model drops `runPhase`,
  `runCount`, `unitReady`, `unitIntervened` and `runDirectories`, and the stale-run machinery,
  view components, controls and witnesses that rest on them go or are restated. The directory
  phase is one unit, because per-directory progress is not durable. Profiled
  ([DESIGN-SESSION-2026-12-07-what-the-transaction-profiles-show.md](design-sessions/DESIGN-SESSION-2026-12-07-what-the-transaction-profiles-show.md)):
  92 percent of the two-process `HealthyTransactions` states hold a saved recovery run.

  Verify: `Store`'s recovery tests and the shared-publication replay pass; the corpus is
  regenerated; the one-process closures pass with fewer states; every item-tier configuration
  keeps its outcome or is restated with its reason recorded; Apalache typechecks the chain; the
  quotient obligations still hold.

- [ ] <a id="recovery-error-ends-the-instance"></a>**M13-13** -- An I/O error inside a recovery
  unit ends the instance cleanly: it releases exclusion and refuses every later write and recovery
  step, and a new instance recovers. This takes the signed-off simplification "A fault while
  handling a fault may end in a clean terminal state" for recovery (engineer, 2026-12-07); the
  model's stop inside a unit becomes that end, and a stop between units stays an ordinary release.

  Verify: a `Store` test shows a failed unit leaves the instance refusing writes and recovery while
  a new instance recovers; the replay passes; the one-process closures pass; every item-tier
  configuration keeps its outcome or is restated with its reason recorded.

- [ ] <a id="depth-bounded-model-checking"></a>**M13-14** -- `run-tlc.ps1 -Depth N` bounds a
  model-checking run. It passes TLC's `-depth`, which only simulation reads: a breadth-first run
  ignores it, and the coverage run of the two-process `HealthyTransactions` started with `-Depth
  100` on 2026-12-08 closed the whole space instead, 190,489,786 states at depth 304. Bound the run
  by level instead -- a generated constraint on `TLCGet("level")`, or stopping at the first
  progress line past depth N -- and recheck every result that rested on a fixed-depth comparison,
  the second-process reduction's measurement in [m13-4a](COMPLETED-CHECKLIST.md#m13-4a) among
  them.

  Verify: a `-Depth 20` run of a configuration whose closure is deeper stops at depth 20 and reports
  its states there; each rechecked comparison is recorded, corrected where it changes.

- [ ] <a id="profiled-transaction-closures"></a>**M13-15** -- Close
  `SharedPublicationCheck-RecordTxn` and `SharedPublicationCheck-HealthyTransactions` through the
  view, profiled. Re-planned 2026-12-07: the first closures measured the model before M13-11 to
  M13-13 -- `HealthyTransactions` passed at 190,489,786 states, and `RecordTxn` is stopped when
  those items need the machine -- and their summaries are kept as M13+-1's input; this item closes
  the simplified model, re-estimating its cost first. The first `RecordTxn` closure passed on
  2026-12-08 at 666,037,672 distinct states, depth 328, in 1 day 12 hours with sampling, inside the
  12-50 hour estimate; its summary is committed. The coverage summary of the two-process
  `HealthyTransactions` is a whole closure, not the depth-100 run intended (see
  [depth-bounded-model-checking](CHECKLIST.md#depth-bounded-model-checking)), and attributes its
  states chiefly to the acquisition cycle: `Lock` 26.8 million, `Record` 23.9 million,
  `RecoveryRequest` 17.6 million, `Release` 15.0 million. Before the rerun, the profile wrapper
  samples only states the configuration's constraint
  admits and the summary keeps one sample per distinct count: the sampling invariant also runs on
  successors the constraint discards, and repeats while the distinct count stays at a multiple of
  K. Before starting, estimate the cost from runs
  of the model as M13-13 leaves it -- its one-process closures are the baseline -- not the
  2026-11-30 partial runs or the unbounded model the first estimate met. On
  2026-12-03 the reduced prepared-transaction control at its former bounds reached its violation at
  the same depth as before M13-0 but through four times the distinct states, the two searches
  matching level by level to depth 40 and diverging from depth 41. Transactions that end without
  recovery and go on to further work would explain that; M13-1 attributes it. Also weigh the
  obligations' effect on the model, choose K, and
  agree both with the engineer, as a multi-day run requires. Agreed 2026-12-06: K is 100,000 and
  250,000, the heap 34 GB, and the closures run with `-ProfileInstruments sampling`, because
  coverage costs them 37 percent at 16 workers; the attribution to actions comes from coverage runs
  of the one-process closures and of the two-process `HealthyTransactions` to depth 100, whose
  summaries are committed with the closures'. Run them with `-Profile` on one machine,
  one at a time with `-Workers 16` and a `-HeapGB` of all the memory free when the run starts, less
  headroom for the operating system and the JVM's memory outside its heap, so the run never pages.
  The shorter runs first: `HealthyTransactions` and then `RecordTxn`. That order rests on the
  2026-11-30 partial runs, which at the same search depth (89) had found about a quarter as many
  distinct states for `HealthyTransactions` as for `RecordTxn`; depth, unlike elapsed time, does
  not depend on the worker count, which differed between them. The estimate rechecks the order on the
  fixed model, and the shorter runs first if it reverses. A violation is a defect of the model and a
  finding under the rule at the head of this milestone, so the second run does not start until the
  plan has been reconsidered; the long run then checks the corrected model. Keep the samples outside
  the repository; commit the summaries under `tlc-results/profiles/`, stamped like the pair results
  with the model fingerprint, TLC and JDK. If the run is stopped, its summary is still kept.

  Verify: both hold, or each violation has its item; the summaries of the runs made are committed.

## M13+ -- Attribute and reduce the publication composition's states

- [ ] **M13+-1** -- Attribute the reduced model's size from M13-15's profiles, and record the
  findings in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md):
  - **Interleaving:** the actions whose distinct states dominate, and the process program-counter
    combinations the samples hold.
  - **Composition:** whether the sub-protocols' variable groups (attachment, lock, recovery,
    directories, scrub, repair, transactions) vary independently in the samples, so that the state
    count is close to the product of theirs and checking each against an interface would pay.
  - **Residue:** how many sampled states differ only in fault residue -- pointer replicas, durable
    copies, records -- that recovery, collection and repair read through the same summary, which
    bounds what a stronger view could merge.
  - **Counters:** whether any count-valued component the view keeps still grows with depth.

  Each finding worth pursuing becomes a checklist item in the same change; a stronger view also
  needs M13-7's obligations for what it forgets. Graduates when M13 is done.

  Verify: the findings are recorded, and each candidate pursued has its item.

- [ ] **M13+-2** -- Reduce the remaining interleavings M13+-1 attributes, with each reduction
  proved. The [second-process reduction](CHECKLIST.md#second-process-commutation-before-view-proof)
  moved ahead of the view proof after the 25.6-times multiplier was measured. The collection
  no-op fusion preserved the violation but increased the pre-violation frontier by 8.4 percent;
  it remains a secondary hypothesis, not a claimed reduction, until a proved composition improves
  a matching-depth comparison. Order or fuse each selected M13+-1 candidate in a reduced
  composition kept beside the current one ("A reduction keeps the original it answers to"). Each commutation and fusion is an Apalache obligation of
  M13's kind: two steps that commute reach the same state in either order, and a sequence is fused
  only where every crash, termination or damage between its steps leaves a state one of its ends
  reaches. Graduates when M13 is done.

  Verify: the reduced composition's outcomes match the current one's on every configuration; a probe
  fusing across a crash point that matters fails its obligation.

## M14+ -- TLA futures

Work on how the models are checked that waits until the milestones above are done.

- [ ] **M14+-1** (was `SPEC-3`) -- Generate mutants of a spec mechanically, to find the rules no property checks.
  The probe corpus under `spec/probes/` is written by hand, one mutant per rule someone named, so
  it shows whether each named rule's property can fail and says nothing about a rule nobody
  named. Build in `tools/` a generator that applies a small set of operators to every action of a
  spec -- drop a conjunct, negate a guard, leave a primed variable unchanged, widen a set
  membership -- and runs each mutant against the configurations that reach the action, the way
  `cargo mutants` is run over code. A mutant no configuration catches is triaged into a new
  property, a new scenario or bound that exposes it, or a recorded equivalent, and the triage is
  what the pass is for. Deferred by the engineer on 2026-11-11 until the milestones above are
  done: building the generator is substantial work, and a full pass is expected to take days of
  TLC time, which the current work cannot spare. When it is taken up, its runs belong with
  SPEC-2's scheduled full run, scoped by SPEC-2's impact analysis.

  Verify: a spec edit that removes a guard checked by no property yields a surviving mutant, and
  one checked by a property does not.
