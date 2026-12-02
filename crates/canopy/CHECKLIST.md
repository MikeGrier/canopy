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

- [ ] **G-3** -- Close the deferred unreduced `SharedPublication` pairs: run
  `tools/check-shared-publication-pairs.ps1 -Tier all -Closure`, so that every positive
  configuration in the generator's `$boundaryClosure` table is closed in the unreduced model as
  well as through the view ([DESIGN-NOTES.md](DESIGN-NOTES.md) "Unreduced closures wait for a frozen
  boundary"). Before starting, estimate the cost from the latest measurements and agree it with the
  engineer. Waits on a frozen milestone or release candidate of the publication composition, and on
  M13-7's decision whether the view's proved soundness replaces these closures.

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

- [ ] **M13-1** -- Fix `NODE-REMOVAL-CLEARS-EVERY-DOCUMENT` in
  [SharedPublication.tla](spec/SharedPublication.tla). The `nodeRen` step in `TxnTargets` clears
  `nodeLive[d][wix]` for every document `d`, whatever paths `removeNodes` plans, while the removal
  guards (`RemovalCrossesDocument`, `NodeRemovalPreconditionsHold`) admit a removal at or below a
  document whose pointer is absent while another document is live, and `Store`'s node removal
  removes only the planned path. The pair gate's `RecordTxn` configuration reached it in both forms:
  a removal at `<<1,1>>` left document 2's live pointer without its node, violating
  `LivePointersHaveTheirNode`. The committed at- and below-document witnesses use one document,
  whose live pointer makes the planned removal fail its preconditions, so no replayed trace reaches
  `nodeRen` with a path other than `NamespaceRoot`. The engineer confirmed the shared-node reading,
  which is the one the conformance projection reads: `nodeLive[d][r]` is the one node directory
  that holds every document, on replica `r`, the same for every `d`, so only removing
  `NamespaceRoot` itself clears it, and a removal at or below a document leaves it. Make the effect
  follow the path, and record in
  [DESIGN-NOTES.md](DESIGN-NOTES.md) what `nodeLive` and `nodeDur` stand for and the defect's name.
  Add to the generator's table in
  [gen-shared-publication-cfgs.ps1](../../tools/gen-shared-publication-cfgs.ps1) and to
  [corpus.psd1](spec/corpus.psd1) a two-document witness of a removal at an absent document that
  leaves the other document's node and pointer live, export it with
  [export-trace-corpus.ps1](../../tools/export-trace-corpus.ps1) and replay it.

  Verify: the new witness is reached (`-FailFast`); the shared-publication conformance replay
  passes; a probe restoring the path-insensitive effect fails `LivePointersHaveTheirNode` on the new
  witness. The closures of `SharedPublicationCheck-RecordTxn` and
  `SharedPublicationCheck-HealthyTransactions`, which reported this violation, are M13-9's: M13-3's
  rewrites and any view change M13-6 forces would invalidate a closure run before them.

- [ ] **M13-2** -- Pin Apalache v0.63.0 beside TLC: a download kept outside the repository at
  `%USERPROFILE%\.apalache\0.63.0\` with its SHA-256 recorded, run on the pinned JDK 25, and a
  `tools/run-apalache.ps1` that, like [run-tlc.ps1](../../tools/run-tlc.ps1), writes its output under
  `.scratch/apalache/` and exits non-zero unless the check holds. Document it in the TLA+ section of
  [copilot-instructions.md](../../.github/copilot-instructions.md), where changing the pinned version
  is a deliberate change.

  Verify: the tool typechecks a two-line spec, and reports a false invariant as a failure.

- [ ] **M13-3** -- Bring [SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla),
  [SharedPublication.tla](spec/SharedPublication.tla) and the `Coordination` chain they extend through
  Apalache's type checker: `@type:` annotations wherever Apalache cannot infer a type, and a rewrite
  of each construct it does not support. Inventory those constructs first (`CHOOSE`, recursive
  operators, TLC-module operators, mixed-type sets and sentinels). A rewrite that would change a
  checked TLC outcome is a blocker raised with the engineer before continuing.

  Verify: Apalache typechecks `SharedPublicationCheck.tla`; `run-tlc-all.ps1 -Tier item -Changed
  -FailFast` for each spec a rewrite touched. The milestone-tier closures a rewrite reaches are run
  in M13-9.

- [ ] **M13-4** -- An inductive invariant for the obligations to assume. The obligations below start
  from an arbitrary state, not a reached one, so the facts the view's argument rests on -- no stored
  version leads the generation, a saved recovery count never leads the count, document work uses the
  current generation, `QuotientTypeOK`, and whatever else the obligations need -- must be admitted by
  `SpInit` and preserved by every `QuotientNext` step. Write `QuotientInductive` and check initiation
  and consecution with Apalache at the largest process, document and replica counts the
  configurations use.

  Verify: both checks hold; removing a conjunct an obligation needs makes consecution or that
  obligation fail.

- [ ] **M13-5** -- Renaming equivariance. For each action family of `QuotientNext`, check with
  Apalache that a step commutes with every renaming that preserves the relations the view keeps: an
  order-preserving bijection of versions, applied to the generation and every version-valued
  variable together, and one even shift of the count, every saved count and sample, with the
  transaction cells shifted together. The obligation has an explicit witness and no existential --
  `QuotientInductive(s) /\ A(s, s') => A(R(s), R(s'))` -- and every checked state and step predicate
  takes the same value on both. Because every count-valued variable shifts together, no saved count
  moves between the current and stale classes.

  Verify: one obligation per action family holds; a probe making an action compare a version or the
  count with a literal fails that action's obligation.

- [ ] **M13-6** -- Irrelevance. For each value the view forgets without a bijection -- versions
  nothing names, a stale saved count's value, request intent, readiness and intervention outside
  the window a step reads them, the cached revision -- check with Apalache, per action family, that
  replacing the value with any other the view identifies lets the same action step to a view-equal
  successor, with every checked predicate agreeing. These are the distinctions
  [QuotientSoundness.tla](spec/QuotientSoundness.tla) perturbs; each perturbation there has an
  obligation here, and a distinction the view stops keeping in future gets both.

  Verify: the obligations hold; a view that also forgets the fence, and a view that hides request
  intent while its holder waits, each fail one.

- [ ] **M13-7** -- The over-approximation, the theorem, and the gate. Check per step that every
  unreduced step the pairs run, with recovery requests' contribution to the request budget erased,
  is a `QuotientNext` step. Write out in [DESIGN-NOTES.md](DESIGN-NOTES.md) how M13-4 to M13-7 compose:
  a safety property's outcome through the view is the unreduced model's at the same bounds; liveness
  is not covered; a violation found through the view needs an unreduced behaviour, because the
  over-approximation can add one. With the engineer, decide the pair gate's role -- superseding
  "Unreduced closures wait for a frozen boundary" so the obligations replace G-3's positive closures
  -- and how a violation through the view is confirmed in the unreduced model (its control runs as
  now, or an unreduced search constrained to follow the reduced counterexample). Update
  [check-shared-publication-pairs.ps1](../../tools/check-shared-publication-pairs.ps1), the generator
  and G-3 to match.

  Verify: one command runs every obligation; the mutants of M13-5 and M13-6 still fail it.

- [ ] **M13-8** -- Profile a closure without changing its outcome. Add a `-Profile` mode to
  [run-tlc.ps1](../../tools/run-tlc.ps1) and [run-tlc-all.ps1](../../tools/run-tlc-all.ps1) that
  runs a configuration unchanged apart from two instruments, so a long closure also records where its
  states come from ([DESIGN-NOTES.md](DESIGN-NOTES.md) "A long closure records where its states come
  from"):
  - TLC's `-coverage` at an interval, which reports each action's distinct and generated states;
  - an always-true sampling invariant, added through a wrapper module and configuration written
    under `.scratch/` and never committed, that prints every K-th newly found state's view value
    with its level (`TLCGet("stats").distinct` and `TLCGet("level")`). K is a parameter, chosen per
    run from its cost estimate so the samples stay within a size agreed with the engineer.

  Add `tools/tlc-profile-summary.ps1`, which reads a run's output, including that of a run stopped
  before it ends, and writes a summary: the distinct states and queue at each level from the
  progress lines, each action's latest coverage counts, and the samples extracted to a file of
  their own. Measure each instrument's cost on a milestone-tier configuration that runs for minutes,
  as distinct states per minute at matching depths with and without it; an instrument that costs
  more than a tenth of throughput is reported to the engineer before M13-9 uses it.

  Verify: on an item-tier configuration the profiled run reports the same outcome and distinct-state
  count as the plain run; the summary is written from a completed run and from one stopped early;
  each instrument's measured cost is recorded in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md)
  "Profiling long closures".

- [ ] **M13-9** -- Close `SharedPublicationCheck-RecordTxn` and
  `SharedPublicationCheck-HealthyTransactions` through the view, profiled. Before starting, estimate
  the cost from the 2026-11-30 partial runs and the obligations' effect on the model, choose K, and
  agree both with the engineer, as a multi-day run requires. Run them with `-Profile` on one machine,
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

- [ ] **M13+-1** -- Attribute the reduced model's size from M13-9's profiles, and record the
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
  needs M13-6's obligations for what it forgets. Graduates when M13 is done.

  Verify: the findings are recorded, and each candidate pursued has its item.

- [ ] **M13+-2** -- Reduce the interleavings the publication composition explores, with each
  reduction proved. From M13+-1's attribution, find the action pairs whose orderings multiply
  the states -- one process's local steps against the holder's per-replica loop is the first
  candidate -- and order or fuse them in a reduced composition kept beside the current one ("A
  reduction keeps the original it answers to"). Each commutation and fusion is an Apalache
  obligation of M13's kind: two steps that commute reach the same state in either order, and a
  sequence is fused only where every crash, termination or damage between its steps leaves a state
  one of its ends reaches. Graduates when M13 is done.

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
