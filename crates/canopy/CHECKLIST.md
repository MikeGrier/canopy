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

- [ ] <a id="quotient-soundness-pair-closures"></a>**G-4** -- Measure the closures of the four
  `QuotientSoundness` pairs moved to evidence
  ([quotient-soundness-pairs-evidence](COMPLETED-CHECKLIST.md#quotient-soundness-pairs-evidence)), estimating from
  bounded or depth-limited runs first, and decide their tier from the cost. Waits on the
  engineer's approval of a multi-hour closure.

- [ ] **G-5** -- Move the commit log, the directory-sync debt record (`.dir-sync-debt`) and the
  publication record (`.publication`) onto acadia's record log
  ([DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md#acadia-owns-a-text-record-log)), deleting their
  hand-written append, sync, torn-tail and clear code. The directory-sync debt becomes one record
  per append holding every path it names, not one line per path. Decide the migration of a store
  that opens with a non-empty log in the old format (the commit log is empty at quiescence, the
  other two once settled), and whether it needs a store format version. Until this lands, the
  three logs' newline-only framing relies on a filesystem persisting an interrupted append in
  order; if one does not, a log can read as zeros followed by a newline-terminated fragment, which
  canopy reports as corruption (`D56`) rather than a torn tail. Waits on acadia's `RL-1`.

  > **CROSS-COMPONENT PREREQUISITE:** `crates/acadia` -> `M3C` -> `RL-1` (the record log) must
  > land first. See [CHECKLIST.md](../acadia/CHECKLIST.md).

- [ ] **G-6** (was acadia's `TG-5`) -- Decide whether canopy's models consume acadia's contracts
  (the durability contract and the record log, see
  [DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md#acadia-states-a-durability-contract)) instead of
  restating fsync and crash semantics themselves, as the publication models do today. Raised in
  acadia's [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](../acadia/design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md).
  Waits on the rationalization of canopy's models beginning.

- [ ] **G-7** -- Run canopy's crash and recovery tests under the crash outcomes `MemFs` can now
  produce ([DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md#memfs-produces-every-permitted-crash-outcome)):
  each test under the policy that keeps every unsynced change as well as the default, the record
  logs under torn and zero-filled tails, and the small recovery scenarios under every permitted
  outcome. Treat each new failure as a possible canopy defect, not a test to relax. Waits on
  acadia's `MF-2`.

  > **CROSS-COMPONENT PREREQUISITE:** `crates/acadia` -> `M3M` -> `MF-2` must land first. See
  > [CHECKLIST.md](../acadia/CHECKLIST.md).

## M9+ -- Concrete Canopy schema migrations

- [ ] **CANOPY-MIGRATION** -- Specify a concrete Canopy source/target schema change and supply its
  store-owned idempotent units to the migration engine. **BLOCKER:** the repository defines Canopy
  schema 1 but no newer schema's data or layout changes. The engineer agreed on 2026-11-14 that the
  engine must reject undefined transitions rather than invent a format change. Graduate this item
  when a concrete schema change is specified; the generic engine is the current milestone's work.

## M11 -- Conformance harness

The checked entries below are historical. The model-first branch does not contain the generated
trace corpus or Rust replay harness; it does not assert that conformance runs here. The separate
implementation stream is queued as [model-to-code conformance](#model-to-code-conformance).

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

M13 to M18 and the parked milestones after them are the intended plan, a stake in the ground that
is revised as it meets reality; it was re-planned with the engineer on 2026-12-09 to check several
clients without faults first. Any finding that bears on what a later item assumes stops the work at
that point, and every item after it in this checklist, G-3 included, is reconsidered with the
engineer before any of them proceeds. A disproof of a reduction -- a soundness or commutation obligation that fails other than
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

- [x] <a id="request-budget-guard"></a>**M13-11** -- The ordinary request and write budgets are
  guarded on the step rather than only constrained on the state. -> [completed 2026-12-07](COMPLETED-CHECKLIST.md#m13-11)

- [x] <a id="stateless-recovery-steps"></a>**M13-12** -- A recovery step chooses its unit from
  durable state alone. -> [completed 2026-12-08](COMPLETED-CHECKLIST.md#m13-12)

- [x] <a id="recovery-error-ends-the-instance"></a>**M13-13** -- An I/O error inside a recovery
  unit ends the instance cleanly. -> [completed 2026-12-09](COMPLETED-CHECKLIST.md#m13-13)

- [x] <a id="depth-bounded-model-checking"></a>**M13-14** -- `run-tlc.ps1 -Depth N` bounds a
  model-checking run, and the results that rested on it are rechecked. ->
  [completed 2026-12-09](COMPLETED-CHECKLIST.md#m13-14)

Found on 2026-12-09 by a time-boxed defect hunt -- the item-tier sweep of every spec, then a
breadth-first run and a simulation of each `SharedPublicationCheck` milestone configuration not yet
checked on the model as M13-13 leaves it. Each is a consequence of
[stateless-recovery-steps](COMPLETED-CHECKLIST.md#stateless-recovery-steps) that its verification,
which ran the item tier of the publication specs only, did not reach.

- [x] <a id="begun-rollback-witness"></a>**M13-15** -- `Witness_ARecoveryRollsABegunTransactionBack`
  in [CoordinationWitnesses.tla](spec/CoordinationWitnesses.tla) holds, so its state is no longer
  reached: it names `RecReset` taking the log from `begun` to `empty`, but `RecEnd` now appends the
  end record of an unprepared transaction's rollback (`begun` to `ended`), so `RecReset` only ever
  resets `ended`. The rollback still happens; restate the witness on the step that now performs it
  (`RecEnd` with `log = "begun"` and `log' = "ended"`, staging swept), update its description in
  [Witnesses.ps1](../../tools/gen-coordination-cfgs/Witnesses.ps1) and regenerate.

  Verify: `run-tlc-all.ps1 -Spec crates/canopy/spec/Coordination.tla -Filter '*-Witness-ARecoveryRollsABegunTransactionBack'`
  reports the witness violated.

- [x] <a id="resolve-guard-stateless-recovery"></a>**M13-16** -- Retire the `resolve` guard
  against `STRANDED-VOTE` from the model: every configuration with `Fix = "resolve"` and the value
  itself. It no longer holds under stateless recovery: `SharedPublicationCheck-Resolve`,
  `-MixedResolve`, `-ResolveThreeRequests` and `-UnitMultiWriterResolve` violate
  `AHealthyHolderFindsEveryDocumentSettled` at depth 37, as does the unreduced
  `SharedPublication-Resolve`. An unlogged write fails after renaming every pointer replica but
  before syncing the last, so the live replicas agree and the durable ones do not;
  `DurableRecoveryPhase` judges the guard's work by live disagreement alone, which
  [DESIGN-NOTES.md](DESIGN-NOTES.md) "Guards against `STRANDED-VOTE`, compared in the model"
  already records as a guard that fails. Decided 2026-12-09: `Store` never implemented the guard
  and the unlogged path it guards retires
  ([content-ingest](COMPLETED-CHECKLIST.md#content-ingest)), so it is retired rather than repaired. Restate
  on the record guard any check only a `resolve` configuration carries -- among them
  `Witness_ARecoveryUnitLeavesDurablePublication`, the refusal witness of
  `-Control-RecoveryLeavesTheDocumentsResolve`.

  Verify: the generator tables hold no `resolve` entry, regenerating removes those
  configurations, and each restated check comes out as its header states.

- [x] **M13-17** -- Retag as `Tier: milestone` the item-tier configurations the sweep reported
  slow, `Coordination-NoDeadlock-CumulativeLayerPairBody` and
  `SharedPublicationCheck-Control-AbandonedRecordReplacedWithoutTheFence` (its `Resolve` twin
  retires in M13-16), through their generator tables.

  Verify: `run-tlc-all.ps1 -Tier milestone -List` names them and the item-tier sweep does not.

- [x] <a id="streaming-write-mechanism"></a>**M13-18** -- How the store streams content beside
  transactions is decided: ingest freely, name only in transactions. ->
  [completed 2026-12-09](COMPLETED-CHECKLIST.md#m13-18)

## M14 -- Content is ingested freely and named only by transactions

Completed; archived as [M14](COMPLETED-CHECKLIST.md#content-ingest).

## M15 -- A double fault halts the store and the model

Completed; archived as [M15](COMPLETED-CHECKLIST.md#double-fault-halts).

## M16 -- Several clients are correct without faults

Completed; archived as [M16](COMPLETED-CHECKLIST.md#fault-free-n-client).

## M17 -- Clients that terminate or stall

Completed; archived as [M17](COMPLETED-CHECKLIST.md#client-misbehaviour).

## M18 -- Storage faults, one and then two

Completed; archived as [M18](COMPLETED-CHECKLIST.md#storage-faults).

## M19 -- Attribute and reduce the publication composition's fault states

Completed; archived as [M19](COMPLETED-CHECKLIST.md#fault-state-reduction).

## M20 -- A double-faulted store recovers, and says what went wrong

Completed; archived as [M20](COMPLETED-CHECKLIST.md#rollback-failure-fenced).

## M20R -- Publication model and tooling review fixes

Completed; archived as [M20R](COMPLETED-CHECKLIST.md#publication-review-fixes).

## M20S -- Full local sweep findings

Completed; archived as [M20S](COMPLETED-CHECKLIST.md#full-sweep-findings).

## M20T -- Model review fixes after the full sweep

Completed; archived as [M20T](COMPLETED-CHECKLIST.md#post-sweep-review-fixes).

## M20U -- PR 19 profile provenance

Completed; archived as [M20U](COMPLETED-CHECKLIST.md#pr19-profile-provenance).

## M20+ -- TLA futures

Work on how the models are checked that waits until the milestones above are done.

- [ ] **M20+-1** (was `SPEC-3`) -- Generate mutants of a spec mechanically, to find the rules no property checks.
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

## M21 -- Model-to-code conformance delivery

- [ ] <a id="model-to-code-conformance"></a>**M21-1** -- Bring the generated trace corpus and Rust replay harness into the implementation stream, then prove current code conforms to the merged model. The model-first branch contains only the exporter and corpus manifest. The implementation branch `mikegrier/coord` has the historical corpus and harness; import or regenerate them there, reconcile any current model differences, and run the conformance suite. The [scope correction](COMPLETED-CHECKLIST.md#model-first-conformance-scope) records why the earlier completed entries do not establish this branch's readiness.
