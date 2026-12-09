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

M13 to M16 and the parked milestones after them are the intended plan, a stake in the ground that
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

## <a id="fault-free-n-client"></a>M14 -- Several clients are correct without faults

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Storage faults are budgeted, and clients are checked
without them first". The rule at the head of M13 governs M14 to M16 as well.

- [ ] <a id="storage-fault-budget"></a>**M14-1** -- The publication composition budgets its storage
  faults with `MaxStorageFaults`. Count each failure inside an operation that the decision names
  against a new counter in [SharedPublication.tla](spec/SharedPublication.tla), guarded on the step
  as the write budget is (`OperationCounts`), and give every `SharedPublication*` table entry in
  [gen-shared-publication-cfgs.ps1](../../tools/gen-shared-publication-cfgs.ps1) a setting: unbudgeted
  for every existing configuration, which must leave its outcome and its distinct-state count as they
  are -- so the counter is not part of the state while faults are unbudgeted -- and the budget a
  witness or control needs where one should say so. Carry the counter through everything that reads
  the composition's variables: `QuotientTypeOK` and `QuotientView`, the Apalache annotations and the
  quotient gates' obligations ([check-quotient-obligations.ps1](../../tools/check-quotient-obligations.ps1)),
  [gen-split-next.ps1](../../tools/gen-split-next.ps1), the probes, and the trace corpus and its
  replay.

  Verify: every `SharedPublication` and `SharedPublicationCheck` configuration comes out as before,
  with its recorded distinct count where it has one; `check-quotient-obligations.ps1` passes; a
  witness that a storage fault is taken is violated at budget 1 and holds at budget 0.

- [ ] <a id="fault-free-client-configurations"></a>**M14-2** -- Configurations check several
  clients with no faults: `MaxStorageFaults`, `MaxTerminations`, `MaxCrashes` and `MaxDamages` 0,
  `PublicationsFail` FALSE, `MaxRequests` equal to `MaxWrites` so the bound says what it does, and
  at least as many writes as writing clients, since a client with no write left only contends. Cover
  transactions and plain publications; writers only, and a reader beside writers; one client in the
  item tier and two clients with three writes in the milestone tier. What these check is durability
  and exclusion under concurrent access, so each has witnesses that the contention it is for is
  reached: a writer waits while another holds; each client's write is published; a reader observes a
  write another client published; a client abandons a transaction and rolls it back live. An
  invariant that only a fault can exercise is named in the configuration's header as vacuous there,
  not dropped.

  Verify: every new configuration comes out as its header states, and each witness is violated.

- [ ] <a id="fault-free-profile"></a>**M14-3** -- Profile the fault-free two-client, three-write
  transaction closure with both instruments (`-Profile -ProfileInstruments all`), and the one-client
  closure as the baseline the second client's growth is measured from. The closures are short
  enough that coverage's cost does not matter; choose K from each one's size. Commit the summaries
  under `tlc-results/profiles/` and keep the samples outside the repository.

  Verify: both summaries are committed and stamped.

- [ ] <a id="fault-free-attribution"></a>**M14-4** -- Attribute the fault-free closure's states
  from [fault-free-profile](CHECKLIST.md#fault-free-profile), in the terms
  [publication-state-attribution](CHECKLIST.md#publication-state-attribution) uses (interleaving,
  composition, residue, counters), and record the findings in
  [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md). Look for two kinds of candidate. An execution
  simplification: a step the implementation could merge, reorder or drop without changing what a
  client observes, proposed to the engineer and recorded as its own decision once signed off. An
  identity the model can promote: states no client can tell apart, which the view, a symmetry
  between identical clients, or a proved reduction may merge. Each candidate taken becomes its own
  item ahead of M14-5, carrying the obligation that proves it.

  Verify: the findings are recorded, and each candidate taken has its item.

- [ ] <a id="three-client-closure"></a>**M14-5** -- Close the fault-free transaction composition
  with three clients and three writes, the evidence of n-client correctness this milestone is for.
  Estimate its cost from the two-client closure and the reductions M14-4's items made, and agree it
  with the engineer as a multi-hour closure requires.

  Verify: it holds, or each violation has its item.

## <a id="client-misbehaviour"></a>M15 -- Clients that terminate or stall

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Storage faults are budgeted, and clients are checked
without them first", and "A process ending is a termination in the formal models".

- [ ] <a id="termination-at-every-point"></a>**M15-1** -- A client that terminates at any point of
  its execution leaves the others correct. On M14's fault-free two-client configurations, budget one
  termination and then two: the OS releases the terminated client's exclusions and nothing it left
  on disk changes (`STerminate`). Each configuration has a witness for each point at which a
  termination leaves different durable state behind: waiting, holding before `begin`, after `begin`
  and before prepare, during the swaps, during collection, and during a recovery step. The
  survivors' guarantees hold, and the store is writable again once one of them recovers.

  Verify: the configurations come out as their headers state, and each witness is violated.

- [ ] <a id="stalled-client"></a>**M15-2** -- A client that stalls indefinitely. Safety needs no new
  action: a behaviour in which a client stops taking steps, at any point, is already one TLC
  explores, so M14 and M15-1 cover it. What a stall adds is progress for the others. Agree with the
  engineer what the store promises while a client stalls holding exclusion, attached, or waiting --
  for instance that every other client's request ends, granted or given up ("Coordination
  cancellation is a client nonblocking loop") -- record it as a decision, and check it as a
  liveness property under fairness for every client but the stalled one, in the evidence tier if
  its cost needs it.

  Verify: the promise is a recorded decision, its property holds, and a control in which a waiter
  cannot give up violates it.

## <a id="storage-faults"></a>M16 -- Storage faults, one and then two

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Storage faults are budgeted, and clients are checked
without them first".

- [ ] <a id="single-storage-fault"></a>**M16-1** -- Single-fault configurations: M14's two-client
  transaction and publication configurations with `MaxStorageFaults` 1, and separately with one host
  crash. Estimate each cost from one-client runs first; profile each and attribute its states
  against the fault-free closure, so the fault regime's growth is measured rather than assumed.

  Verify: each holds, or each violation has its item; the summaries are committed.

- [ ] <a id="double-storage-fault"></a>**M16-2** -- Double-fault configurations: `MaxStorageFaults`
  2, under "A fault while handling a fault may end in a clean terminal state" in
  [DESIGN-NOTES.md](DESIGN-NOTES.md) "Two simplifications the model may take, each with the
  engineer's sign-off". Estimate the cost and agree it with the engineer as a multi-day closure
  requires.

  Verify: each holds, or each violation has its item; the summaries are committed.

- [ ] <a id="profiled-transaction-closures"></a>**M16-3** -- Close
  `SharedPublicationCheck-RecordTxn` and `SharedPublicationCheck-HealthyTransactions` through the
  view, profiled. Re-planned 2026-12-09: moved behind the fault-free and misbehaving-client
  milestones. Its configurations predate the storage-fault budget and take faults without bound;
  before it starts, decide with the engineer whether those closures still answer a question the
  single- and double-fault closures do not, and restate or retire it accordingly. Re-planned
  2026-12-07: the first closures measured the model before M13-11 to
  M13-13 -- `HealthyTransactions` passed at 190,489,786 states, and `RecordTxn` is stopped when
  those items need the machine -- and their summaries are kept as M16+-1's input; this item closes
  the simplified model, re-estimating its cost first. The first `RecordTxn` closure passed on
  2026-12-08 at 666,037,672 distinct states, depth 328, in 1 day 12 hours with sampling, inside the
  12-50 hour estimate; its summary is committed. The coverage summary of the two-process
  `HealthyTransactions` is a whole closure, not the depth-100 run intended (see
  [depth-bounded-model-checking](COMPLETED-CHECKLIST.md#depth-bounded-model-checking)), and attributes its
  states chiefly to the acquisition cycle: `Lock` 26.8 million, `Record` 23.9 million,
  `RecoveryRequest` 17.6 million, `Release` 15.0 million. Before the rerun, harden
  [run-tlc-resumable.ps1](../../tools/run-tlc-resumable.ps1), which is checked in as an interim,
  unwired checkpoint runner: record a recovery manifest for the exact model, config, profile
  inputs, TLC/JDK, checkpoint settings and output stamp; refuse a resume after any incompatible
  change; preserve profile sampling and summary provenance; and test start, interrupted checkpoint,
  reject, and successful resume paths. The profile wrapper samples only states the configuration's
  constraint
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
  finding under the rule at the head of M13, so the second run does not start until the
  plan has been reconsidered; the long run then checks the corrected model. Keep the samples outside
  the repository; commit the summaries under `tlc-results/profiles/`, stamped like the pair results
  with the model fingerprint, TLC and JDK. If the run is stopped, its summary is still kept.

  Verify: both hold, or each violation has its item; the summaries of the runs made are committed.

## M16+ -- Attribute and reduce the publication composition's states

- [ ] <a id="publication-state-attribution"></a>**M16+-1** -- Attribute the reduced model's size
  from M16-3's profiles, and record the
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
  needs M13-7's obligations for what it forgets. Graduates when M16 is done.

  Verify: the findings are recorded, and each candidate pursued has its item.

- [ ] <a id="publication-interleaving-reduction"></a>**M16+-2** -- Reduce the remaining
  interleavings M16+-1 attributes, with each reduction
  proved. The [second-process reduction](COMPLETED-CHECKLIST.md#second-process-commutation-before-view-proof)
  moved ahead of the view proof after the 25.6-times multiplier was measured. The collection
  no-op fusion preserved the violation but increased the pre-violation frontier by 8.4 percent;
  it remains a secondary hypothesis, not a claimed reduction, until a proved composition improves
  a matching-depth comparison. Order or fuse each selected M16+-1 candidate in a reduced
  composition kept beside the current one ("A reduction keeps the original it answers to"). Each commutation and fusion is an Apalache obligation of
  M13's kind: two steps that commute reach the same state in either order, and a sequence is fused
  only where every crash, termination or damage between its steps leaves a state one of its ends
  reaches. Graduates when M16 is done.

  Verify: the reduced composition's outcomes match the current one's on every configuration; a probe
  fusing across a crash point that matters fails its obligation.

## M16+ -- TLA futures

Work on how the models are checked that waits until the milestones above are done.

- [ ] **M16+-3** (was `SPEC-3`) -- Generate mutants of a spec mechanically, to find the rules no property checks.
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
