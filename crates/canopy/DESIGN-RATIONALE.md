# canopy design rationale

## Operation-owned exclusion

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Writer exclusion belongs to an
operation". Keeping exclusion on an attached handle prevents independent writers from taking
turns, even though the admission tiers intentionally permit them to stay attached. Retaining the
clone-local reentrant gate preserves nested write verbs without coupling distinct attachments.

Discarding every cache on every acquisition would be correct but would redo durable-name work
on consecutive writes by one handle. Comparing the contract's found and advanced generations
retains that work only when no other holder came between. Comparing software versions without
refreshing on an intervening holder would instead let one agent silently retain another's stamp.

Reading the work list after an unguarded discovery would misclassify a writer that acquired in
between. The lower layer therefore lends a read-only inspection inside its probe, rather than
asking canopy to infer freedom from a count or acquire a bookkeeping-bearing hold for diagnosis.

Recovery phase caches cannot outlive an intervening writer unconditionally. Retaining completed
unit identities allows concurrent recoveries to progress; the modification count invalidates
those identities when a newer operation has begun. This distinguishes an old run from the work
it might otherwise erase at completion. Claims retained across scrub holds have the same lifetime
problem, and belong to the guard that excludes resolving while their operation is live.

## Process-test barriers

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Process tests stop at protocol
boundaries". Explicit acknowledgments tie a kill, recovery step or competing operation to a
particular protocol state. Large interleaved workloads exercise the shared modification count
and transaction journal, while targeted checkpoints discriminate between abandoned ownership
and an operation still in progress. Keeping recovery control in the parent also exposes stale
phase state between units.

A successful completion checkpoint is deliberately different from an interrupted unit: killing
an attached process after recovery has released exclusion must not manufacture another recovery
need. The tests preserve that distinction. Artifact damage uses validated name values because
case-insensitive filesystems can hide the difference between an input spelling and its canonical
on-disk name; execution on Linux makes that boundary observable.

## Attachment lease context

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Attachment operations are leased
and drains are cancellable". A handle-wide outstanding count cannot distinguish an upgrade
called from an operation that would wait for itself from one begun beside another clone's work.
Caller context therefore records synchronous operation ownership separately from the attachment's
drain counter. Making that context span attachments also excludes a callback waiting for another
handle whose writer is queued behind the callback's exclusion hold.

RAII leases give reads and callbacks the same attachment lifetime protection as writes without
making reads take writer exclusion. Nested work remains part of the admitted operation, rather
than failing halfway through completion when a drain begins. Whole-pass leases and per-document
writer holds remain separate, preserving the scrub's turn-taking behavior.

A drain guard keeps cancellation under the caller's control and retains its tiers while waiting.
The registry is a diagnostic record rather than the operation-admission lock: holding that lock
across registration would let a slow filesystem delay refusal. Serializing current-state payloads
without the admission or agent mutex avoids that dependency while preserving the final registry
state when cancellation races a later drain. Fallible status and observer calls make refusal
explicit without redefining draining as recovery or silently discarding an installation.

## Schema conversion and announcements

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Schema-only upgrades convert tiers
and publish admission". Releasing shared tiers before waiting on the gate preserves the lock
order and keeps cancellation from having an unbounded obligation to restore an attachment.
Incremental acquisition lets the caller cancel between lock attempts without a blocked helper
thread. Reader safety depends on the retained reader floor because judging against current would
silently abandon readers admitted by an earlier safe upgrade.

Target readers require an admission descriptor before the reader gate opens. That descriptor
cannot be rolled back after those readers attach, so cancellation of a prepared upgrade preserves
it for recovery rather than undoing the announced target. Making the descriptor part of the marker
keeps admission and schema metadata in one atomic value. Its recovery completion is schema-only:
there are no migration units to replay, and journal settlement precedes metadata advancement.

## Durable migration-unit cursors

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Caller-driven migration units have
durable intent". A marker announcement describes admission but cannot identify which migration
units remain. A separate root intent makes that work part of resolving's own durable work list.
The cursor is written after journal settlement so retrying an unacknowledged unit cannot bury a
transaction whose commit decision has already become durable.

Journal and claim cleanup precedes the recovery callback because ordinary writes and nonce claims
use those same records. Completing metadata first or treating every body as schema-only would make
an interrupted unit disappear. A callback that is not supplied is therefore a visible refusal, not
a no-op. The engine retains the schema-only baseline alongside the declared-body path.

The marker-format barrier is needed because a pre-upgrade implementation can ignore unknown fields
and clear a fence without understanding the root intent. Offline migration is preferable to a
homogeneous-deployment assumption; preserving existing format-8 metadata avoids silently resetting
reader floors while introducing the recovery contract.

A store-owned Canopy migration cannot be defined from an arbitrary unit count or a caller closure.
It needs a concrete schema change. The engineer chose to reject unsupported transitions and keep
that specification-dependent work queued, rather than invent a format transformation. The generic
engine, interruption protocol and agent units are independent of that missing specification.

## Upgrade process checkpoints

The canonical record is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Upgrade boundaries are checked across
processes". Outright process termination proves the operating system releases tier and exclusion
holds without a destructor; a thread or injected return cannot prove it. Intent and cursor
checkpoints distinguish unfinished units from a finished body whose schema or intent cleanup
is interrupted. Document batches make a resumable cursor accountable to actual migrated data.

A reader-gate acknowledgment separates a blocked admission attempt from process startup.
Registry membership is checked beside the blockers rather than inferred from a wait time.
Competing conversions are staged with both source attachments present so the release-before-gate
ordering is exercised, and a changed source is a refusal instead of a fabricated second success.

## Bounded process evidence

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Bounded process measurements retain
censoring". Compressing an exponential hour lifetime into milliseconds would change the gate and
tier workload instead of shortening its observation. A finite window preserves that distribution
and records a lower bound when a handle still blocks; it cannot establish the monthly-upgrade
budget. Conditioning the cooperative workload on one burst likewise preserves its member work
without claiming to observe repeated 120-second periods or a stationary service queue.

An armed notice must be followed by a count sample because its callback can run at the deadline
without a writer. Treating that ring as publication success would silently validate a notification
experiment whose measured writer never advanced the count. Paired seeded schedules isolate mode
differences without asserting that the operating system replays the same scheduler decisions.
The observed publication calls include the filesystem and notification behavior they really incur.

A reduction that fills absent measurements with zero turns a rare writer's empty window into a
false low-latency claim. Null measurements and absent confidence intervals keep that distinction
visible. Independent replications support intervals of the finite-window estimates; they do not
make overlapping snapshots independent Bernoulli trials or create unobserved tails. Original
simulation claims and budgets therefore remain named beside measured results and their limits,
not replaced by a universal pass/fail label.

## Windows bounded comparison

The canonical finding is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Windows finite-window comparison".
Preserving unfinished burst work prevents a short campaign from claiming that the members it
never ran would have met the budget. The oversized-burst breach survives that limitation because
the operations actually observed already exceed the absolute target. The processor-scale case
does not support the same inference, so it cannot undo the deliberate unordered baseline.

Paired metadata schedules compare the same writer arrivals across notification modes, while the
armed-notice control distinguishes a changed count from the primitive's deadline callback. Both
controls matter: a low snapshot failure count without writer overlap says nothing about waiting,
and a ring without a count change says nothing about publication. Finite windows leave those
missing conditions visible rather than treating them as evidence for the rare-failure budget.

## Linux bounded comparison

The canonical finding is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Linux finite-window comparison".
The kernel executing a workload and the filesystem carrying its durable operations are separate
variables. A Linux executable over a Windows-backed WSL mount establishes real Linux locking
and notification behavior, but its durable hold cost is not evidence for native ext4 performance.
Keeping that distinction explicit prevents a storage mismatch from being diagnosed as a fairness
defect or an OS-only latency difference.

Reducing arrival rates after a slow calibration preserves requested utilization rather than
changing the workload to produce a convenient sample count. The consequence in a bounded window
is missing service evidence, which is recorded as unknown. The burst's capacity breach is already
visible among completed operations, while the unissued member work and long-lived attachment
drains retain their censoring. The engineer chose a separate native checkout for the next run,
without overwriting the existing checkout or rewriting this campaign's storage provenance.

## Native wait safety parity

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Native wait lending matches the
sealed safety profile". Windows handle access masks do not protect a protocol once safe code can
recover a handle; Linux eventfd has no wait-only rights at all. A sealed owned capability is the
common boundary: its safe operations wait without consuming the level, and raw target recovery
requires an unsafe promise that every use and derived alias remain nonmutating.

The engineer chose to retire the Windows legacy unsafe accessor when the published sealed
family became available and then asked for Linux's types to match that unsafe profile. Linux
therefore gains a safe sealed accessor while keeping its existing unsafe borrow for compatible
custom integration. No mutable lower-layer signal API is removed, and no formal doorbell rule
changes: producer/consumer ordering and signal control stay owned by the protocol.

## Trace corpus

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The trace corpus". TLC's own JSON
error trace repeats both states of every transition and names nothing but the action, so the
corpus has a format of its own: the configuration's constants and the trace's origin, which the
harness needs and TLC does not record, and each action with only the variables it changes. Full
states per action were the alternative; the delta keeps a `Coordination` behaviour, with its
several dozen variables, small enough to review in a diff.

Simulation was first exported through an invariant bounding the walk's length with
`TLCGet("level")`, so that TLC would dump the walk as an error trace. For `Coordination` TLC
reported the same seven-state behaviour whatever the bound, while its printed levels showed walks
reaching it. Rather than depend on that, the exporter reads the walks TLC's simulation mode writes
as modules and replays the chosen one state by state, a second pass that costs a second or two and
yields exactly the walk TLC took in the encoding the other traces use. Many walks end within a
handful of steps -- a process gives up or dies early -- so a seed keeps the longest of several.

## Trace replay

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Replaying a trace against the code".
Three questions arose before any replay ran, and the engineer decided each.

**Controls.** Of the timelines, all but three are read from configurations that break a rule.
Replaying only the configurations that match the code would have left those timelines checked
against the model alone. Requiring the code to agree up to the broken rule and depart there keeps
them as evidence: the prefix pins the code to the timeline's setting, and the departure shows the
code does not do what the control does.

**Scope.** The single-process spec can run each store operation whole, injecting a failure or a
crash at a chosen filesystem call and comparing every intermediate state. The other specs
interleave processes, and `Coordination`'s actions -- attachment, admission, the count, the fence
-- happen inside the coordination implementations, one of which keeps its state in mapped memory
rather than files. One item for all of them would have been an item of unbounded size, so the work
was split by bridge.

**The bite check.** The plan was to remove collection's namespace sync and watch the replay of the
`DANGLING-DURABLE` counterexample fail. That counterexample is read from a model with no record
guard, and model checking the configuration as built without the sync showed the record guard
alone prevents `DANGLING-DURABLE`. Three alternatives were considered: catch the removal as a
mismatch at the `CollSync` step of a trace of the protocol as built (chosen); additionally break a
record-guard rule and replay that control's counterexample; or add a test-only switch that
disables the record guard in production code. The third was rejected because it would put a fault
mode into the store to serve a test.

## Publication replay

The canonical decisions are [DESIGN-NOTES.md](DESIGN-NOTES.md) "The publication model describes
the store's commit log" and "The PointerPublication replay".

**Which side moves.** The first replay found the store emptying the commit log where the model did
not: a rolled-back transaction and every recovery. Changing the store to match would have made
recovery leave records for the next open to replay and a failed transaction leave its ingested
blob, both behaviours the store had chosen for good reasons. Annotating the traces as expected
departures would have left most simulated behaviours unreplayable past their first failed
transaction. The engineer chose to refine the model, which is meant to describe the protocol as
built; refining it then exposed the settle's collection and the begin record, which the same
reasoning covered.

**Why the begin is a step of its own.** Folding the begin record into the step that enters the
ingest would have kept the existing timelines replaying, but that step can also be the end of a
settle, whose clearing sync the store makes before the begin. Comparing runs of calls needs each
change the store makes in order to be a step the model takes in the same order, so the begin
became a step and the one timeline that passed through it was superseded.

**Placing faults by position.** Counting calls of a kind would have failed the wrong call whenever
the store makes a call the model does not name -- a settle that finds no record file makes no
sync at all, and a record append looks at the file first. Placing a fault after the changes both
sides have made, at the first call of the kind the model's next step begins with, follows the
store through the calls the model leaves out.

## Creation decisions

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The creation model describes the
coordination's decisions".

**Validity before choice.** The first replay of `Creation`'s simulations found a creator that had
looked at an empty root ending `occupied` or `exists` under the exclusion where the model said it
lost the race, and an opener refused for another implementation where the model said the root was
not yet a store. Choosing between the model and the code was put second: the first question was
whether the model accepts what the code does. A copy of the spec that made the code's decisions
was checked in every configuration before anything was chosen. Every property held, every control
still broke the property it targets, and one witness -- a creator losing the race between two
creators of one implementation with the same inputs -- was no longer reached, which is the takeover
itself. With validity established, refining the model kept the code's behaviour, which finishes a
dead creator's work rather than leaving it for a later creator to resume.

**Separate actions.** The fresh creator's reading under the exclusion became three actions --
`LoseRace`, `TakeOver` and `CreatedUnderExclusion` -- rather than one action with branches, so a
trace names which conclusion was reached and a timeline can cite the takeover by name.

## Creation replay

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The Creation replay".

**Which code.** The model describes the coordination contract, and canopy's `Store::init` does not
create through it: it reserves, then works under writer exclusion. Driving `Store::init` would
have checked a creation the model does not describe, and driving the contract leaves `Store::init`
unchecked. The engineer chose to drive the contract, through both implementations, and to queue
the question of `Store::init` as a decision rather than settle it inside the harness.

**Scheduling by the model's state.** The step a process takes next is a function of its state in
the model, so the replay stops each process before the first call of that step without consulting
the trace's next action. A trace that ends with a process mid-creation therefore still leaves that
process stopped where the model has it, and the comparison after the last step is as exact as the
others.

**Settling a crash's choices.** The model's crash chooses which files that are not durable
survive, while the filesystem's crash keeps exactly what is durable. Making the survivors durable
and removing the lost before the crash makes the filesystem's outcome the model's, which a random
crash could not, so a trace with a crash replays deterministically.

## Contract bridge order

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The contract is bridged before the
documents above it, and the shared implementation announces its steps".

**Order.** The checklist first had `SharedPublication`'s bridge before `Coordination`'s, as if the
documents could be replayed with the step scheduler alone. Its behaviours are the contract's with
documents added, so that order would have bound most of the contract inside the documents' bridge,
where a mismatch in the contract shows only as a document gone wrong. Two orders were weighed:
widening the documents' item to bind the part of the contract it needs, or binding the contract's
writer actions first, on its own traces. The engineer chose the second, with the rest of the
contract -- the registry, the upgrade, clones, reads and discovery -- as an item after the
documents.

**Stepping the shared implementation.** Its contract state is shared words, not files, so the
scheduler, which holds a process at a filesystem call, cannot hold it at those steps. Three ways
were weighed: a test-support hook in acadia through which each step announces itself and its words
can be read (chosen); bridging the file-based implementation now and queuing the shared one, which
would narrow the platform to the implementation the harness happens to reach; and running each
coordination call whole, which would lose every interleaving inside a call, the very interleavings
the model checks.

## Writer action binding

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The contract's writer actions in the
code".

**What the abstract write stands for.** `Coordination`'s write changes two cells in turn, and with
`Txn` on is a transaction over a commit log; none of that is the contract's. Three bindings were
weighed: the replay as the contract's own client, keeping the cells, the log and staging itself
(chosen); the same for an unlogged write but a `Store` transaction of two documents for a logged
one; and every write through `Store`, which has no unlogged write of two cells. Binding each model
to the layer it describes keeps a mismatch where it lives: a fault in acadia shows in
`Coordination`'s replay, and one in canopy's transactions or recovery in `SharedPublication`'s.

**Escapes later.** The model lets a waiting writer withdraw even while the lock is free, while the
code's nearest equivalent, an acquisition that does not wait, fails only while the lock is held;
and a refusal follows eligibility, which upgrades change. Binding them with the writer actions
would have mixed a likely mismatch into the first replay of the contract, so the engineer moved
them to the item that binds eligibility and upgrades.

**New configurations rather than the old.** Of the existing configurations only two are writers
alone, and neither has a host crash, unlogged recovery or mixed writes. Two generated
configurations cover those, and are checked by the sweep like any other.

**Choosing walks.** The longest walk of a writer configuration was a death, a crash and then a
recovery started and stopped until the depth ran out, which exercises almost nothing. Keeping the
walk with the most kinds of action, from many more walks, is a selection a corpus entry opts into,
so the existing entries keep the walks they had.


## Coordination writer replay

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The Coordination writer replay".

**Two divergences, both settled in the model.** The first replay left five file-based traces where
a recoverer stopped between publishing the count and clearing the fence, which `complete_recovery`
does in one call, and two shared traces where the fence was set after a crash that the model had
clear. A scratch copy of the spec with `RecStop` not enabled at `recClear` and `Crash` free to set
the fence passed every item-tier configuration, so the model accepts both; the engineer chose to
refine the spec to describe the code rather than split `complete_recovery`, start a rebuilt shared
state unfenced, or mark the traces as departures.

**Fabricating a fence was rejected.** The replay's crash keeps or loses the file-based records as
the model's crash chooses. Making it create a fence the model's crash set would have replayed a
behaviour the file-based implementation cannot have, so each implementation replays only the
traces that are its behaviours instead.

**Walks of the shared implementation's own.** Most walks chosen for coverage take a failing
publication, which the shared implementation cannot, so it replayed few of them. Three ways were
weighed: two constants stating an implementation's narrower behaviour and a configuration that
sets them (chosen, since TLC then checks every property under that behaviour too); having the
exporter keep only walks that avoid the actions and crashes the shared implementation cannot take,
which leaves the model unchecked under it; and leaving it at the few walks there were.


## [Superseded 2026-12-11] Failed unlogged write

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "An unlogged write that fails after
its record fails unresolved".

**How it was found.** Mapping the store's unlogged write to `SharedPublication`'s steps found that
a write failing after its record's append closed its modification settled, and the next
operation's settle finished it. A scratch copy of the model with that behaviour violated
`OutcomeIsFixedOnceRecovered`: a settled-looking store with a publication pending.

**Alternatives weighed.** Fixing the store to fail unresolved (chosen), which restores the
guarantee at the cost of refusing writes until recovery; and weakening the model to accept
closing settled, which keeps writes available but lets a document change after a "settled" read
with no write to it. Correctness first decided it.


## Recovery and rollback order

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The model recovers and rolls back as
the store does". The analysis is
[DESIGN-SESSION-2026-11-15-store-recovery-order.md](design-sessions/DESIGN-SESSION-2026-11-15-store-recovery-order.md).

**Judged by what each does to the system.** The first framing asked only which side changes to
make the store and the model agree. The engineer asked instead what each behaviour does for the
system -- writes while recovery is finishing, whether the log can be reset, crashes part-way,
performance -- and on those terms every one of the store's choices was the sounder: keeping a
rolled-back transaction's `begin` keeps the list of what to collect, emptying the log before the
fence clears closes a window with stale records, and collecting on rollback and after a
roll-forward prevents a leak.

**Alternatives weighed.** Refining `Coordination`'s client-side recovery and abort and modelling
recovery in units in the composition (chosen), which checks every property against the recovery
the store runs and adds two checks the model lacked; giving the composition client steps of its
own, which would restate `Coordination`'s commit log and break the rule that the composition
restates nothing; and keeping the model's order with the affected traces marked as departures,
which would leave the store's recovery of transactions unchecked by the replay. Changing the store
to the model's order would make the system worse in each case.

## Recovery-unit verification cost

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "State-space reduction for recovery-unit
verification". On 2026-11-16, the unreduced two-writer transaction candidate had explored
more than 30 million distinct states after roughly an hour, with its queue still growing.
The acquisition budget allowed the separate holds that complete recovery; raising that
budget also retained many different acquisition histories. Focused witnesses established
completion, between-unit refusal and restart of stale progress. Removing the count-restart
guard produced the expected publication-safety violation, so the guard has discriminating
evidence, but those focused checks do not discharge the broader safety obligation.

The engineer chose to establish a behavior-preserving state-space reduction. Continuing the
unreduced exhaustive runs avoids a new abstraction argument but pays the enumeration cost
on every model revision. Restricting verification to selected schedules would be cheaper,
but cannot establish safety for interleavings excluded by those schedules. A justified
reduction costs model work and reference comparisons once, while preserving the behavior
the broad checks must cover. No particular discarded distinction is justified by this
choice alone; the argument and checks are part of implementing it.

### Recovery quotient argument

The candidate separates the finite budget for ordinary requests from recovery reacquisition.
A recovery request has the same eligibility, pending-request and exclusion steps as an
ordinary request; only the bookkeeping counter ceases to consume its budget. Every bounded
reference behavior therefore remains possible after erasing the recovery contributions to
that counter. Unlimited recovery retries add behaviors rather than remove them. Safety in
this over-approximation covers the bounded reference; liveness is not inferred from it.

The fingerprint retains ordinary-request budgets, process and admission state, ownership,
fence, trust, failures, log phase, staging, document versions, collection position and keep
set, and each recovery run's progress. It omits the cached log revision, which the composition
does not use to choose an action or check a result. Abstract transaction cells keep their
relative offsets and explicit staging/prepare presence, preserving both the equality tests
and next-version arithmetic without preserving irrelevant absolute revision numbers.

Document versions and the current generation are ranked together, preserving zero, equality,
order and fresh-generation allocation. No stored version may be ahead of the generation,
and active document work must use the current holder's generation; these are explicit checks.
Remembered generations retain whether they equal the current generation, because acquisition
uses that distinction to detect an intervening holder. An absent and an older generation are
equivalent for that test. The count
keeps its parity, and each recovery run keeps whether its saved count is absent, current or
stale. A saved count must never lead the current count: completed recovery and writes move
it forward, and a host crash discards every run. Therefore a stale saved count cannot become
current without the run refreshing it. The view changes state identity for checking, not the
variables or concrete traces that the replay consumes.

This argument is scoped to the composition without reads, upgrades, callbacks or notifications;
the view asserts those restrictions. Coordination's independent checks retain those features
and their original state. Extending the composition to one of them requires extending this
argument before reusing the view. Matching small unreduced runs and the collection, refusal,
completion and stale-progress controls are necessary checks, not a substitute for the argument.

Per-acquisition request intent and readiness are retained only while that acquisition can use
them. A new request replaces its intent, and recording the acquired hold replaces readiness
and the intervening-holder result. Values left behind after release therefore cannot choose a
future action. The checker omits those inactive values but retains the recovery cursor, saved
count and remembered-generation equality that a later acquisition actually reads.

## Directory-debt recovery boundaries

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Directory-debt units in the publication
composition". A real Store replay returned directory-debt work before publication recovery.
The fixture's record was empty live but retained durable text, so a crash exposed it again.
Repeated recovery was not a substitute for identifying which state survived the crash.

The engineer chose to add the recovery boundaries without pulling the entire namespace model
forward. Keeping each sync and the clear under its own exclusion hold preserves the acquisition
behavior the bridge checks. A fixed document set already supplies the shard directories its
future versions use; an explicit pending-debt fixture exercises the recovery boundaries without
pretending to verify directory creation or torn appends. Those broader rules remain separately
scheduled. Ignoring the returned phase would let a replay pass while the Store performs a
different sequence of exclusion holds, and was rejected.

## Writer request outcomes

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A writer's request ends served, withdrawn or
dead". The model had carried a per-request eligibility flag, an external `Disqualify` step that
cleared it, and a `Refuse` step that ended a pending request when it was clear. They entered when
the model was drafted, and no decision of the engineer's defined what event they stood for. The
nearest stated reason was that eligibility follows upgrades, but the attachment tiers already keep
an upgrade from finishing while a writer stays attached. Binding the model to the code would have
meant inventing a policy to give the flag a meaning. The engineer chose the simpler model, with
the understanding that a real cause for refusing a waiting writer would be added back with its own
decision.

## Reductions keep their original

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A reduction keeps the original it answers
to". A reduction is justified by an argument and by comparison with the unreduced form. Retiring
the unreduced form once the two matched would leave the argument as the only link to the original,
and a later revision of the model could break the argument with nothing left that could show it.
Keeping the original costs space and, when it runs, time. The engineer judged that cost acceptable
while the model is developed, and wants any compression or loss of information to keep a way back
to the original unless the original is superseded or excessively large.

## The queued client contract

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#the-queued-client-contract-is-the-public-model-2026-11-16).
M14's primary product is a model another system can compose with, not an engine API whose TLA+
model happens to omit some fields. The opaque boundary is authored and checked first; the
asynchronous session and queue API realizes it rather than defining it.

**Why expose a standalone contract.** A dependent that imports `Ring.tla`, `Coordination.tla` or a
publication composition has imported mechanism choices. It would change when a lock, doorbell,
journal phase or scheduler representation changed even if its observable behavior did not. A
standalone contract gives the dependent only command, result, request, pair, logical-store and
recovery observations. The toy dependent in M14-1 is the acceptance test: it must compile and
model-check without naming an internal mechanism variable.

**Why the public lifecycle has no started or withdrawn state.** A caller can observe submission
acceptance or refusal and completion while a pair lives. When the pair is dropped or lost, the
client no longer receives per-request terminal outcomes. Whether an accepted command was withdrawn
before store work or completed invisibly is therefore not observable. Exposing one state to hide
that distinction would force a client to depend on an engine transition it cannot query. The
contract exposes `CompletionUnavailable`, while the ring mechanism separately checks that a
pre-start withdrawal has no effect and a post-start command finishes atomically. The same behavior
also covers process death and session loss without manufacturing a false negative result.

**Why a request identity is only local.** A durable status service for every accepted request would
need identity issuance, retention, uniqueness, garbage collection, crash recovery and a query API.
It would also be unable to distinguish every application operation without storing command intent.
That is a storage subsystem with a different durability and capacity design, not a consequence of
the ring. The chosen `RequestId` therefore matches one completion to one accepted submission only
for the lifetime of its pair. A caller that needs a durable distinction places a unique token or
other idempotency fact in the transaction itself.

**Why the fundamental transaction submit is one-shot.** Automatically retrying an accepted command
can apply an operation twice when the prior result is unknown. Retry after a definite precondition
rejection is different, but deciding how to rebuild arbitrary application input belongs to the
caller. The `transform` helper is restricted to a closure that may run repeatedly and has no
external side effect; it receives an explicit attempt bound and rebuilds outside exclusion. The
caller-facing `transact` operation submits once. This keeps uncertain effects visible instead of
hiding them behind an uncheckable exactly-once claim.

**Ring scheduling alternatives.** Unordered service has the smallest implementation but permits
one continuously ready pair to pass another indefinitely. An asynchronous boundary that gives
clients no way to distinguish starvation from a slow command would make that problem needlessly
hard to diagnose and use. Strong fairness on every engine or store step is broader and would expand
the model without solving the unordered coordination waits below the ring. The selected rule is
round-robin among pairs whose head is currently eligible: one service turn each, with blocked heads
parked and reinserted at the back. It gives bounded bypass at the ring with little state and leaves
per-pair FIFO intact. A later command in one pair cannot bypass a blocked head; its pair is parked,
so its pressure does not block the engine's other pairs.

**Coordination fairness stays unchanged.** The round-robin rule does not impose an order on writer
exclusion, attaching handles or upgrades, and it does not turn a contention wait into a wall-clock
promise. The existing client model remains correct to permit a wait to continue while coordination
progress is absent. Stronger fairness returns only with evidence that `ClientLiveSpec`'s explicit
progress assumptions fail important client workloads. At that point the smallest affected layer is
reconsidered; a fairness requirement is not rejected on principle and is not added preemptively.

**Versioning and compatibility.** The implementation may refine the contract by removing admitted
behaviors. A new permitted outcome, a weakened ordering or completion guarantee, a changed meaning
of effect certainty, or a stronger dependency in `ClientLiveSpec` is a breaking client contract.
A breaking model gets a new module name and the previous model remains usable by dependents. Rust
major-versioning carries the corresponding API boundary; adding only an optional command that old
dependents need not match is compatible.

**How the boundary is held.** `ClientSpec` and `ClientLiveSpec` are independently checkable. The
ring, coordination and publication models project into the same state, and negative controls break
effect certainty, completion correlation, pair order, loss ambiguity and ready-pair service. A toy
dependent remains unchanged as the projections refine the contract. That composition proof, not
API aesthetics or the current Rust shape, is the criterion for opaqueness.

## Byte append is the bounded format-free primitive

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Store-evaluated transaction primitives
stay byte-oriented". CQ-1 establishes that time added to every writer hold affects utilization and
that a short tail matters at moderate load, but it does not justify a caller-shaped callback. It
also leaves optimistic conflict retry as the alternative whose cost the store must bound. Append is
therefore evaluated inside the store so multiple append-only submissions do not invalidate one
another's read checks, while the caller still supplies only data.

Raw concatenation is selected because absence has an unambiguous empty-byte interpretation and the
result has no format decision. Numeric operations would silently choose an integer width, byte order,
signedness and overflow behavior, which would make canopy the owner of a body format under a method
name that does not admit that responsibility. A separate format-owning layer can define those
operations later without changing the generic byte store.

The suffix and resulting-body limits make the primitive's allocation and body-to-hash work bounded.
Materializing the append as an ordinary swap before the prepare record keeps recovery and observer
semantics from acquiring a second operation language. A separate public operation enum was rejected:
it would make every future primitive a dependent's exhaustive match obligation even when that
primitive is irrelevant to the dependent.

## Compose at the request history, not at implementation variables

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Ring and store outcomes refine the
opaque client contract". Ring and the durable store models own different facts. Ring knows that an
entry was accepted, whether a pair remains available and which request may be served next. The
publication and coordination composition knows whether a store operation applied, had no effect or
left that fact uncertain and requiring recovery. Neither mechanism's internal state is a useful
contract for a dependent.

The projection therefore joins them at request correlation. A pair drop first changes availability:
queued work projects to no public completion, and running work can settle only as an unavailable
request. The later store outcome may change logical contents, but it cannot manufacture a completion
or rewrite uncertainty. An explicit post-loss settlement transition is necessary because making
pair loss erase the operation would be stronger than the implementation promises, while making pair
loss wait for the operation would hold the dependent to mechanism timing.

A `started` field was rejected from the public projection because exposing it would let a dependent
distinguish pre-start withdrawal from a running operation whose result was later lost. The client
contract deliberately offers only the unavailable completion and an uncertainty rule. The toy
model remains an unchanged instance of that contract; it does not gain Ring or Store variables.

## Creation is idempotent, and a store's nonce is set by its first user

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Store creation is idempotent". It
came from an intermittent failure of the test that runs two identical creators at once
([UNRESOLVED-TEST-FAILURES.md](UNRESOLVED-TEST-FAILURES.md), 2026-11-17 update). The loser's
occupancy check, made before any exclusion, saw the winner's half-built trees and refused the root
as not empty, although the store being built was exactly the one the loser asked for. The outcome a
creator saw depended on when it looked.

Two simple models remove that dependence. In the first, the root must be empty and one atomic claim
picks the only creator; every other creator is refused, whenever it arrives. In the second, creation
is idempotent: every creator with one identity ends with the same store. The engineer preferred the
second. Every creator then waits for the outcome rather than guessing it from a listing, and a
retry after a crash, a race between processes and a repeated call are the same case.

Two refinements of the idempotent model were rejected. Returning `AlreadyInitialized` to an
identical creator that waited, which the earlier decision promised, keeps the error for a store the
caller asked for and can open, and forces every caller to treat the error as success. Comparing
every creation input, as the reservation did, makes two processes creating one store disagree on
their own creation time and agent version, so idempotency would hold only within one process. The
identity a creator compares is therefore what an opener must also match, and the rest is the
winner's provenance.

Reporting whether a call made the store or found it made was also rejected. No caller in the
repository branched on the difference, and the use it invites -- seed the store only when this call
made it -- is unsafe under idempotent creation: a creator that dies after the marker and before
seeding leaves a store every later call reports as found, so it is never seeded. Seeding must be
idempotent regardless, and then the report adds nothing. What collapsing gives up is "fail if it
already exists", and that is narrower than it looks: a store of another identity is still refused,
and a caller that needs a fresh store can make its identity unique, so that the only identical
store is its own retry's. The coordination contract keeps the distinction (acadia's
`Created::Existing`), where the model and the replay hold it; canopy does not pass it on.

`Store::init` creating through `Creation::create` settles how canopy's creation relates to the
contract, which had been left open: the contract already resumes a creation with matching inputs and
decides under its exclusion, which is what idempotent creation needs, and the existing replay of the
contract then covers `init`.

A nonce derived from the inputs was the reason creation could resume after a crash, and with
identity-only inputs it would tell nothing apart that the inputs do not. A zero nonce says so.
Distinguishing this store from another of the same identity -- one removed and created again at the
same path -- is left to the first operation that needs it, which holds writer exclusion and the
caller's nonce source, so setting the value cannot race and needs no new dependency. The value is
kept in a record canopy owns rather than written into the reservation, because the reservation is
what creators of every implementation read and compare, and is never rewritten once published.

## Lowercase is the schema-2 spelling, not a transparent rename

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Caller-derived names are lowercase in
Canopy schema 2". Replacing only the public name types was rejected: path hashes, shards, blob names,
staging paths and repair records derive from those spellings, so an uppercase emitter left in the
write path would split one logical document across two persisted conventions. Changing every
emitter together gives schema 2 one address for each accepted input.

A same-format migration was also rejected. Lowercasing an existing namespace is not a spelling fix on
case-sensitive filesystems: it changes every derived owner hash and every blob reference, and on a
case-insensitive filesystem a rename of a name that folds equal may not establish a distinct durable
entry. With no important deployed stores, treating schema 1 as inadmissible is simpler and avoids
silently interpreting uppercase-schema data under lowercase semantics. Schema admission records the
boundary without pretending to migrate it. Decoder acceptance of either base32 case remains useful
because case-folding can happen in transport or filesystem presentation without changing the encoded
bytes, and because accepting both cases costs no ambiguity.

## Cancelling a request without a cancellable blocking acquire

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Coordination cancellation is a client nonblocking
loop". A blocking acquire was rejected as the cancellation mechanism because unwinding an OS wait
would add a second publication/cancellation protocol beside the coordination contract. Keeping a
caller request local and retrying `Waiting::Never` requires no lock queue and preserves the same
`WouldWait` cleanup production callers already receive. A conformance death was also rejected for
withdrawal: process termination releases locks as a crash, not as a clean client decision.

The upgrade drain is intentionally different. It is already admitted and owns a cancellable lease
token, so cancelling it reopens operations while retaining the attachment. Conversion after detach
is incremental and nonblocking through `poll_gate` and `poll_tiers`; a cancelled conversion leaves
the handle detached. Keeping these two mechanisms separate matches where the caller still owns a
pending attempt and where it already owns admitted state.

## Unreduced closure cost

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Unreduced closures wait for a frozen
boundary". On 2026-11-22 the unreduced `SharedPublication-HealthyPublication` closure had explored
more than 737 million distinct states over about 35 hours, at reachable depth 106 with its queue
still growing, and was stopped; its reduced counterpart closes in about six minutes. The same day,
the unreduced `UnitMultiWriter` positives and `StaleRecoverySchedule` were each still growing after
ten minutes, while `PublicationUnits` and `TransactionUnits` closed in seconds. Twelve unreduced
pairs had already matched their reduced outcomes, including controls whose unreduced closures ran
for more than an hour.

A closure of this size would be invalidated by the next change to an action it reaches, and the
open protocol-model work changes collection, directory intent and the modification count, which
this composition reaches. Its finding would not outlive the work stream it was paid for in. The
unreduced form stays runnable, as "A reduction keeps the original it answers to" requires, and is
closed at a frozen boundary instead.

Fixed-seed random simulation of the unreduced model was tried as a cheap substitute and rejected.
5000 behaviours of 200 steps for each of three negative controls whose violations exhaustive
checking finds within seconds found none of them; every behaviour used its full depth without
reaching the faulty step. A one-step check of the view's soundness is the durable replacement: its
cost does not grow with the bounds, and a revision that breaks the view names the action.

## Cycle-closed checking

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Views normalize counters; budgets bound
faults". The engineer asked whether a model whose counters only matter within a cycle could close on
its cycles, so that no budget had to pick an arbitrary stopping point. On 2026-11-22 that was tried
on `SharedPublicationCheck` with the write and request budgets removed, the request budget replaced
by an unreachable sentinel whose invariant showed it never bound, and the budget counters removed
from the view.

- The first run kept growing. Bound invariants checked with `-continue` showed the version ranks,
  the generation's rank and the transaction offsets stayed small; the blob version sets did not.
  A failed collection leaves superseded versions on a blob replica, and with unbounded writes they
  accumulate, each a distinct value that also shifts every other version's rank.
- Every action that reads a blob set either tests membership of a version something still names, or
  removes everything outside the keep set at once, and every action that writes a version writes
  one that is named. So a version nothing names is garbage, and the view keeps only whether a
  replica holds any. With that collapse, the live-version, generation-rank and offset bounds all
  held: the counters no longer distinguished one cycle from the next.
- The budget-free closure was still far larger than the budgeted one. `ReferencePublication`, one
  writer and one document, passed 1.1 million distinct states unclosed in fifteen minutes against
  25 thousand with its budget; bounding only the work unsettled within a cycle, at most three live
  versions, still passed 530 thousand unclosed. Naming versions by equality rather than rank, since
  the protocol only compares them for equality, gave no further reduction. The growth is genuine:
  repeated failed publications leave pointer replicas, durable copies and records in combinations
  one failed write cannot reach.
- With the budgets kept, collapsing unnamed blob versions reduced `HealthyPublication` from 943,392
  to 843,422 distinct states and `Control-NoGuard` from 1,004,122 to 911,081, with the same
  outcomes and search depths.

So the history the counters carry is removed by the view, and what a budget still bounds is the
number of faults the checks consider. Dropping budgets was rejected because the resulting closures
were larger, not smaller, than the budgeted ones. Bounding faults per cycle instead of per run was
rejected for the same reason at the sizes measured.

## One-step view soundness

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The recovery view is checked one step at a
time". The pair gate compares outcomes at chosen bounds, so a view that merges two states the
protocol tells apart is found only if some configuration reaches a property that depends on the
difference, and a full unreduced closure to rule that out costs days. A one-step check asks the
question directly at each view the reduced model reaches.

- **TLC rather than Apalache.** A product of two copies runs on the pinned TLC with the existing
  sweep, tiers and outcome headers, and its failures are ordinary TLC traces that end at the
  action responsible. Apalache would prove an inductive version for every state rather than every
  reached one, but needs a second toolchain and type annotations across the whole Coordination
  chain; it remains the stronger check if the reached-state form proves too weak.
- **Perturbations rather than a fixed renaming.** Checking that each step commutes with one fixed
  renaming of versions or counts is cheaper, but the view's classes are relative to the current
  state -- a saved count is current or stale against the count, a remembered generation equal to the
  generation or not -- and a step that advances the count moves a saved count from one class to the
  other. No fixed renaming commutes with that step although the view handles it soundly, so
  commutation would report errors that are not there. Giving the second copy a perturbation of each
  reached state and letting it answer with any step avoids that.
- **What it does not check.** Perturbations are applied one at a time, and only to the state TLC
  keeps for each view. That two perturbations compose, and that each class is reached from its kept
  state by the listed perturbations, rests on the argument in "Recovery quotient argument".

The first run found a fault in the view. A process whose request ended with its intent set kept the
flag through release, exit and a new attachment; the view hid it only in `new`, `idle`, `exited` and
`terminated`, so a re-attaching process showed the stale intent again, and two states with one view
stepped to different views. The intent is written when a process requests and read until it
releases, which is `InOperationStates`, and the view now keeps it exactly there. No checked outcome
had depended on the stale flag; the fault would have merged or split states wrongly on a path no
configuration's property distinguished.

## Unnamed blob versions

This extends "Recovery quotient argument" above to the collapse that [DESIGN-NOTES.md](DESIGN-NOTES.md)
"Views normalize counters; budgets bound faults" describes. A version is named when the generation, the
prepare, a pointer replica, a record or the keep set holds it. `QuotientView` ranks versions among the
named ones only, and keeps of each blob replica its named versions by rank and whether it holds any other.

- **No step names an unnamed version again.** A write stores the holder's generation, which is named, and
  a publication or recovery copies a version that a pointer, record or prepare names. Nothing assigns a
  pointer, record, prepare or keep set a version read out of a blob set.
- **Nothing tests an unnamed version.** A blob set is read by membership of a named version, and
  collection removes every version outside the keep set together, so two replicas whose unnamed versions
  differ take the same steps and reach the same named contents.
- **Fresh versions do not collide.** No stored version leads the generation, an explicit check that
  still ranges over every blob version, so the next generation is fresh whichever unnamed versions
  are held.

Ranking among named versions only also removes the shift an unnamed version made in every larger
version's rank, which is where most of the reduction comes from. [QuotientSoundness.tla](spec/QuotientSoundness.tla)
covers the collapse with a perturbation that replaces a replica's unnamed versions with others. A scratch
mutant whose view kept them verbatim was caught by that perturbation alone, with the gap perturbation
removed, so the check is not carried by the rank perturbations.

## Multi-document transaction bodies

This extends "Recovery quotient argument" above for a transaction that changes more than one
document. `SharedPublication.tla` keeps the insertion-ordered swap set in `prep`. Before commit
it is process-local planning state; after `Begin`, a separate `wph`/`wdoc` cursor ingests every body
before `Prepare` hardens the complete set. A process death or host crash discards `prep` unless the
log says the prepare record is durable. Precondition checks therefore happen while the log is
still empty, and every mismatch ends the operation without a document change or log append.

The prepare record retains each target, body version, precondition and expected version as forensic
input, but recovery never evaluates the preconditions again. They passed before the transaction's
single commit point, and recovery must roll the prepared set forward even if the live document has
subsequently changed. `txnDoc` iterates that ordered set for apply, rollback collection and recovery
collection. The quotient keeps the complete ranked swap records and the current document; because
swap targets are distinct, the current document identifies the cursor's position, so the cursor
itself need not enlarge the view.

The one-step soundness check perturbs the version gap in both the target version and the expected
precondition version. Multi-document witnesses require two swaps to be planned, accepted, left in a
prepare record by a crash and recovered through the second swap. Negative controls require a digest
mismatch and an expected-absent mismatch to reject with the log, pointers, blobs and records
unchanged.

## View soundness proof

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The recovery view's soundness is proved per
action". The pair gate's closures were run with `-Closure` in five shards. On 2026-12-02 the
`RecordTxn` pair reported the same violation of `LivePointersHaveTheirNode` through the view in 26
minutes and in the unreduced model in about 28 hours; only one shard was still making progress, and
the closures were stopped. The violation is a
model defect, `NODE-REMOVAL-CLEARS-EVERY-DOCUMENT`[^m13-0], and its fix changes an action every
transaction configuration reaches, so the closures already paid for would not have outlived it.

- **Where the unreduced states come from.** `SharedPublicationCheck` takes every `SpNext` step and
  also recovery requests that spend no budget, so it explores more behaviours than the unreduced
  model, and differs from it otherwise only in its `VIEW`. Yet `HealthyPublication` closes at
  843,422 distinct states through the view, while its unreduced closure passed 737 million unclosed
  (see "Unreduced closure cost"). The states only the unreduced model has are therefore renamings
  of counters and versions, and values nothing reads -- the distinctions the view forgets -- not
  interleavings, which both forms explore alike. Proving the view sound removes the need for the
  unreduced positive closure; reducing interleavings would not.
- **Equivariance does not meet the objection to a fixed renaming.** "One-step view soundness"
  rejected checking that steps commute with one fixed renaming, because a step that advances the
  count moves a saved count between the current and stale classes. That holds of a renaming that
  moves some count-valued values and not others. A renaming that shifts the count and every value
  compared with it by the same even amount keeps each class, so it commutes with every step that
  reads counts only through equality, parity and successor. The values the view collapses
  without a bijection are the irrelevance obligations', not the renaming's.
- **Apalache rather than TLC first.** Constructive witnesses would make the TLC product cheaper
  and need no new toolchain, but would still check only reached states. The engineer chose to go
  straight to Apalache, whose inductive checks close that gap at the cost of a second pinned
  toolchain, type annotations across the `Coordination` chain, and an inductive invariant.
- **The Apalache type pass is a representation change, not a model change.** Its inventory
  found no recursive operators in the reachable publication chain. `CHOOSE` remained where its
  result domain is explicit, with typed operands and a scenario correspondence expressed
  element by element. The incompatible cases were TLC-module dependencies, a parameterized
  `INSTANCE`, a polymorphic function-update helper, direct equality between a sequence and a
  function, `<<...>>` ambiguity between tuple and sequence, and type predicates that included
  generation-specific bounds. Acquisition's scenario table now uses a typed `CASE` and direct
  function updates; its sentinels and process sets have instance-local names. The coordination
  refinement uses a static Acquisition instance and an explicit local scenario copy. The numeric
  no-holder sentinel already kept its process sets homogeneous, and the annotations now make that
  contract explicit. Shared type cores are separate from scenario assumptions, so the publication
  check composes `TypeOKCore` and `SpTypeOKCore` without a second `Procs`. Sequence sizes were
  replaced with `DOMAIN` where the typed value is a function. Apalache still warns when it
  substitutes the temporal `LEADS_TO` expressions, but TLC remains the authority for those
  outcomes: all changed item-tier configurations preserved their required pass, witness, or
  control result.
- **TLAPS** would remove the size bound as well, at an authoring cost not justified while the model
  is revised.
- **An unreduced search guided by the reduced counterexample** would confirm a violation cheaply,
  but says nothing about a pass; it is an option for the gate decision, not an alternative to the
  proof.
- **Interleaving reduction** -- ordering commuting steps and fusing step sequences -- is real
  redundancy in both forms, and is scheduled after the view proof. A crash, termination or damage
  between two steps can observe the state between them, so a fusion needs its own proof.
- **The waiting process's local input is a bounded reduction.** The 25.6-times two-process
  multiplier is worth ordering before the view proof, but only in the strict disjoint case.
  `SpReducedQuotientNext` lets a non-holder finish attachment and request input before work
  scoped to an existing holder. It retains the original relation whenever crash, termination or
  damage choices remain, and it does not classify lockless repair or an admission that changes
  documents as holder work. This guard preserved the restart and lockless-repair controls, which
  initially showed why reducing across observable external choices is unsound. The exact
  publication model is checked by TLC beside the original; Apalache's smaller skeleton proves
  the disjoint ordering and rejects a mutation that makes the holder observe the local input.
- **The induction assumptions are facts owned by the quotient, not incidental TLC reachability.**
  Later equivariance and irrelevance obligations start from any state admitted by
  `QuotientInductive`. Its generation, count and holder facts are therefore named and checked
  independently of a particular counterexample. A 90-variable inlined Apalache check is currently
  beyond the host's memory, so the symbolic arithmetic skeleton uses every maximum cardinality
  while the exact configurations continue to enforce each full-model predicate. The negative
  generation-leading transition shows that the selected invariant catches the precise failure
  that would invalidate version renaming.
- **Equivariance is checked by explicit paired successors.** A translation of all version names,
  an even translation of all count samples, and a common translation of transaction cells are the
  renamings for which the quotient does not assign meaning to absolute values. The action-family
  skeleton applies the same deterministic action to both copies and compares normalized view,
  state facts and step facts. This is intentionally stricter than merely showing that some renamed
  action exists. The existing exact soundness product then checks the concrete model definitions
  that instantiate the four families. Controls that compare a version or count to a literal fail,
  demonstrating that the proof rejects dependence on incidental current values.
- **Irrelevance covers the values no bijection can name.** The view also collapses values by
  class: unreferenced blob versions, stale count values, old generation observations and
  irrelevant process-local readiness bits. Each class gets a same-action obligation because its
  members may change independently rather than move together. The state and step predicates are
  included in the answer requirement, so "same view" alone cannot conceal a changed guarantee.
  Fence and waiting-request-intent mutations remain explicit counterexamples: both are observable
  when the model says the action can read them and therefore must not be forgotten globally.
- **A safety pass through the quotient is the raw model's at the same bounds.** The induction
  invariant supplies the arbitrary-state assumptions, equivariance identifies the absolute
  version/count/cell values the view normalizes, and irrelevance supplies the same-action answers
  for values the view collapses. The final over-approximation step maps the raw request transition
  after erasing recovery's contribution to the bounded request counter to `RecoveryRequest`; all
  ordinary requests, writes and recovery intent otherwise agree. These obligations replace a
  multi-day raw positive closure for safety results. They do not prove liveness, and a reduced
  violation can be introduced by over-approximation, so its raw counterpart or a raw constrained
  search remains mandatory.

[^m13-0]: `M13-0` in [CHECKLIST.md](CHECKLIST.md)

## Profiling long closures

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A long closure records where its states come
from". The engineer asked whether the publication composition's size comes from counters that run
away, from work that is never retired, or from something less visible. The view removes the
counters' history, and budgets bound new work, so the candidates for the reduced model's remaining
size are interleavings of independent steps, the product of sub-protocols that rarely interact,
fault residue that the protocol reads only through a summary, and any count-valued component the
view keeps that still grows. Telling them apart needs the reachable states, which a long closure
explores anyway.

- **The reduced model is not small for transactions.** On 2026-11-30 the reduced
  `SharedPublicationCheck-RecordTxn` had found 8.8 million distinct states at depth 89 in 26
  minutes, its queue still growing, when it reported the `LivePointersHaveTheirNode` violation,
  while `HealthyPublication` closes through the view at 843,422. Its closure after the fix is
  expected to take days, which is what makes recording its states worth an instrument.
- **The publication actions are named by a generated split relation.** `SpNext` conjoins
  `SpNextCore` with `SpStepFrame`, and its `SpFileNext`, `SpSharedNext` and `QuotientNext` wrappers
  each conjoin another condition. TLC does not unfold those conjunctions for coverage, so a
  coverage run credits every publication step to the wrapper. `tools/gen-split-next.ps1` reads
  every `SpNextCore` disjunct from the specification text and distributes each wrapper's frame and
  condition to one generated action. It fails on a disjunct it cannot place. The generated module
  and configurations live under `.scratch/`, and the committed relation remains unchanged.
- **The state growth is interleaving first.** At the former prepared-transaction control's
  bounds, the pre-M13-0 relation reached its violation after 40,033,870 generated states and
  4,514,515 distinct states at depth 65. After M13-0, the same control reached it after
  204,402,999 generated and 20,076,331 distinct states at depth 66. With the same post-M13-0 model
  and one process, it reached the violation after 4,618,566 generated and 785,628 distinct states
  at depth 65. Thus the second process multiplies the distinct frontier by 25.6, while M13-0's new
  successful-transaction behaviour is reached in its larger model. Per-action coverage attributes
  the post-M13-0 increase chiefly to `SCrash`, `STerminate`, `SEndEmpty`, `PlanNodeRemoval` and
  `FinishNodePlan`, followed by `Lock`, `Release` and `Record`.
- **The no-op collection fusion is not yet a reduction.** A scratch copy fused `CollSync` steps
  whose durable replica already matched and `CollRem` steps with no garbage. It preserved the
  control's violation, at depth 65 rather than 66, but explored 224,115,327 generated and
  21,772,709 distinct states -- 8.4 percent more distinct states than the unfused run before the
  violation. The frontier's changed ordering explains why a shallower violation can cost more to
  reach, but this experiment does not size a useful reduction. It needs a proved, outcome-matched
  composition with a matching-depth comparison before it is promoted.
- **What TLC can report, checked 2026-12-02 on a throwaway spec with the pinned jar.** `-coverage`
  prints each action's distinct and generated states at an interval; an invariant can read
  `TLCGet("stats").distinct` and `TLCGet("level")` and print a value; `TLCGet("action")` read from
  an invariant does not name the action that produced the state, so the attribution to actions
  comes from coverage alone. With two workers two states read the same distinct count, so sampling
  by that count takes a sample of discovery order, not a reproducible set of states.
- **Rejected: dumping every state.** TLC's `-dump` writes each distinct state, a cost in disk and
  time proportional to the closure.
- **Rejected: a separate profiling run.** It pays for the closure twice; profiling the closure that
  has to run anyway costs only the instruments.
- **Rejected: one run per projection.** Closing the model through views that drop one variable group
  at a time measures each group's contribution exactly, at a closure per group.
- **The profiled closures run after the view proof.** The rewrites Apalache needs change the
  specification's text, and an obligation that fails can change the view; either would invalidate a
  closure run before them.
- **Profiling is observational.** The action-split relation distributes the unchanged
  `SpNextCore` and `SpStepFrame` over disjuncts, and `ProfileSample` prints a view before
  returning true. On the `HealthyPublication` milestone configuration at depth 55, plain TLC,
  coverage-only and sampling-only all reached 1,068,127 distinct states. Their throughput was
  6,174.3, 6,191.3 and 6,448.2 states/s respectively. That 0.3-percent coverage difference and
  4.4-percent sampling difference are inside the ten-percent budget and below run-to-run noise.
  The sample interval defaults to 10,000 and remains a per-run setting so million-state closures
  do not produce unbounded text.
- **At 16 workers coverage is not cheap.** On 2026-12-06 the two-process `HealthyTransactions`
  found 2,907,110 distinct states in its first five minutes plain, 2,552,450 with sampling only
  and 1,823,781 with coverage only, and both together found 3,416,585 against 5,879,435 plain in
  ten minutes: 12, 37 and 42 percent less. Coverage counts every evaluation in counters the workers
  share, whatever its print interval; the M13-9 measurement used eight workers. The engineer chose
  to run the closures with sampling only and to take the attribution to actions from coverage
  runs that are short: the one-process closures, two and eleven minutes plain, and a two-process
  run bounded at depth 100. A one-process configuration is the milestone configuration with
  `Procs = {1}` and `Scenario = "Plain1"`; its file is generated under `.scratch/` and its summary,
  committed, names it.
- **The closures' cost, re-estimated on 2026-12-06.** The two-process `HealthyTransactions`, plain,
  reached 35,335,146 distinct states at depth 98 in an hour, about 1.1 million new states per level
  and slowly rising, its queue at 1.09 million; the one-process closures end at depths 217 and 252.
  The estimate was 150 to 600 million states, 5 to 18 hours, for `HealthyTransactions` and about
  2.8 times that for `RecordTxn`, 12 to 50 hours, before the sampling's cost. K is 100,000 and
  250,000 respectively, a few thousand samples each.
- **Correction, 2026-12-09: the M13-9 measurement was a closure.** `run-tlc.ps1 -Depth` did not
  bound a breadth-first run until depth-bounded-model-checking[^depth-bounded-model-checking]. Rerun
  on the model of commit `87991e8`, `HealthyPublication` closes at 1,068,127 distinct states at depth
  167, and depth 55 holds 230,026. The three runs above explored the same closure, so the costs
  measured against each other stand; only "at depth 55" is wrong.

[^depth-bounded-model-checking]: [depth-bounded-model-checking](COMPLETED-CHECKLIST.md#depth-bounded-model-checking)

## Model simplifications with sign-off

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Two simplifications the model may take, each
with the engineer's sign-off". The engineer raised both on 2026-12-03, while the fixes for
`LIVE-TRANSACTION-NEVER-COMPLETES` and `NODE-REMOVAL-CLEARS-EVERY-DOCUMENT`[^m13-0] were finding
that the publication composition's fault paths and transaction shapes are where its
defects and its state count both come from.

- **Giving up after a second fault.** The engineer's comparison is a CPU's machine check: a device
  error, then a device error while interacting with the log to recover from it, is a point at which
  stopping cleanly is reasonable, perhaps after a bounded retry. Recovering from a fault met during
  recovery is otherwise a branch of the model that multiplies with every fault the bounds allow.
  The engineer defined a clean stop the same day: the instance that detected it permits no writes
  but repairs, and a new instance may try to recover; a recovery that completes without error is
  fine. Recovery stays explicit, as every mutation's entry already requires: a mutation refuses
  with `RecoveryRequired` rather than recovering, and settles only a pending single-document
  publication before it acts.
- **Limiting transactions.** The engineer called this undesirable, because it narrows what a client
  can express, and acceptable if it lets a solid model be built that can later be expanded.
- **Sign-off on each use, not a blanket permission.** Either simplification, applied without a
  precise statement of what it removes, would let the model stop checking behaviour the code still
  has; the engineer wants to approve each limitation as stated.

## A recovery run's early end

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A recovery run ends at the first acquisition
that finds nothing left". The engineer raised it on 2026-12-03 as a requirement that had not been
settled: recovery must be idempotent and synchronized when n callers begin it concurrently.

- **Idempotent was already true.** Every recovery step is bounded and idempotent, and a later run
  is the same recovery from the start ("Recovery is a run the caller drives").
- **Rejected: single-flight recovery.** One recoverer would proceed and the others wait for it,
  through a recovery claim in acadia's coordination. It needed a way to wait across handles and
  processes, and answers to what a waiter does when the run fails, is abandoned between steps or
  dies with its process. Interleaving needs none of that: a run that stops leaves its work for the
  next step of any recoverer, from what is durable.
- **Kept: interleaving, with an early end.** Each step already takes writer exclusion, re-measures
  after another holder and restarts after a modification. What it lacked was ending: a recoverer
  that arrived after another finished still passed through the publication, claims and completion
  phases, an acquisition each. The engineer asked that it sense the completed recovery on one
  acquisition, and then that every acquisition in the run make the same check.
- **A step's wait is the caller's to bound.** A step can spend its whole time waiting for other
  clients and then do nothing, so the engineer asked that its documentation say so, and that it
  take an optional timeout whose expiry is a result of its own rather than an error: a caller that
  bounds the wait expects it to run out sometimes. A zero timeout is the existing never-wait
  acquisition. `RecoveryStep::TimedOut` is returned without changing the run or store; the same
  deadline covers the clone-local writer gate and `Waiting::Until` through acadia, and an acquired
  local gate is released when acadia times out.
- **The model and replay hold the early return to one acquisition.** The model names that
  transition `RecoveryEnd`, and its control leaves the transition disabled so
  `ARecoveryWithNothingToDoDoesNotStartAUnit` fails. The witness `RecoveryEnd` trace checks Store's
  `Recovery` object whether one already exists: a run begun before another completes uses its next
  step to end, while a new clean run ends while it begins.
- **Writers keep failing fast.** A writer refused with `StoreError::RecoveryRequired` is unchanged.

## Collection failure after a transaction's end

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A collection failure after a transaction's end
is reported without fencing". On 2026-12-03 the replay of the two-document node-removal witness
failed `Store`'s collection where the model takes `CollFails`, and the two disagreed. In the
witness a transaction removes a document: its pointer is removed and synced on every replica and
`end` is written; the collection's first call, a read of the removed document's pointer entry to
decide which blobs to keep, fails. The namespace's change is durable and the transaction's outcome
is not in doubt; only an unreferenced blob is left.

- **The error reaches the caller.** The engineer judged relaying the I/O error reasonable and
  responsible; `Store` already did so for transactions and for ordinary writes.
- **Rejected: fencing so recovery collects the garbage.** `Store`'s transaction path set the fence,
  but not by decision: its error path refuses to roll back once a `prepare` is in the log and marks
  whatever it does not roll back unresolved, without telling a failure before the commit from one
  after it. Refusing every writer until recovery runs, to delete a blob nothing names, costs
  availability and buys no correctness, and an ordinary write whose collection fails was never
  fenced.
- **Kept: the model's account.** `CollFails` leaves the garbage and ends the operation; `Store` was
  changed to match it.
- **The staging sweep stays unresolved.** It also runs after `end`, and exempting it too was tried
  first; the replay of `witness-recovery-collects-committed` then disagreed with the contract,
  which fails a sweep unresolved from `ended`. The engineer's agreement covered collection, so the
  sweep keeps the contract's behaviour.

## Model defects found estimating the transaction closures

The decisions are [DESIGN-NOTES.md](DESIGN-NOTES.md) "A directory intent already recorded is not
appended again", "A node directory whose name is not durable is synced before a pointer enters
it" and "A recovery unit's start is judged when it starts". All three were found on 2026-12-05 and
2026-12-06 by the runs that were to estimate the cost of the profiled transaction closures, before
any closure started; each masked the next, because breadth-first search reports the shallowest
violation.

- **The record's growth.** The unchanged `SharedPublicationCheck-HealthyTransactions`, 16 workers
  and a 24 GB heap, violated `QuotientTypeOK` at depth 95 after 31,215,311 distinct states and 52
  minutes; the second process never attached, and the same configuration with one process failed
  the same way at depth 95 after 1,199,127 states in 79 seconds. Recovery stopped after appending a
  directory intent, resumed in the same phase, and appended it again. `Store` did the same: a
  step-wise `Recovery` that keeps failing past the append wrote the same line on every retry, which
  [a_retried_directory_creation_records_its_intent_once](src/tests/hierarchy.rs) shows with three
  identical lines before the fix. `recover()` hides it, because each call is a new run, and a new
  run empties the record first.
- **Rejected: widening the type bound.** Recovery requests consume no budget, so the count would
  still have no bound and the closure no end.
- **Rejected: a model-only saturating count.** It would make the model disagree with `Store` about
  the record's length, which the replay compares, and leave `Store`'s record unbounded.
- **Rejected: discharging the debt before a resumed unit.** It changes the order of recovery's
  phases, which [DESIGN-NOTES.md](DESIGN-NOTES.md) fixes, to cure a growth that skipping the
  duplicate append cures in place.
- **A count cannot say what the record names.** Deduplication has to know whether this chain is
  already there, and with several pointer replicas the record can legitimately name more than one
  chain: a creation stopped after its directory exists is skipped on resume, and the next replica's
  chain is appended beside it. Hence the two replica sets beside the counts, and the bound
  `InitialDirectoryDebt + NPtr` rather than `InitialDirectoryDebt + 1`.
- **The unsynced directory.** With the record bounded, the one-process configuration violated
  `DurablePointersHaveTheirNode` at depth 99 after 1,263,835 states. The model's stop at
  `dirRename` sits inside what is one call in `Store`; the resumed swap then treated a live
  directory as present. Routing such a write through a parent sync matches both of `Store`'s
  outcomes for a failed sync without modelling its in-memory list.
- **The completion's tail.** With both fixed, the one-process configuration closes: 1,845,216
  distinct states, depth 217, 2 minutes 13 seconds. The one-process `RecordTxn` then violated
  `ARecoveryWithNothingToDoDoesNotStartAUnit` at depth 44 after an unfenced crash. The 2026-12-05
  pair sweep had confirmed the control `RecoveryContinuesAfterEmpty` in 121 seconds in both models,
  probably through this false alarm rather than the behaviour it names: as an action property its
  unreduced counterpart at the old bounds took 34,118,404 states and 29 minutes to reach depth 61.
  At two writers and one document without terminations or crashes it takes 14 seconds reduced and
  5 minutes 21 seconds unreduced, both at depth 66.
- **Both one-process transaction configurations close.** With all three fixed,
  `HealthyTransactions` at one process closes at 1,845,216 distinct states, depth 217, in about two
  minutes, and `RecordTxn` at one process at 5,223,569 distinct states, depth 252, in 11 minutes,
  16 workers. They are the baseline from which M13-11's two-process cost is re-estimated.

## Fault-free checking first

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Storage faults are budgeted, and clients are
checked without them first". It came out of the engineer's review on 2026-12-09 of why the
two-process `SharedPublicationCheck-HealthyTransactions` closure reached depth 304. The engineer
separated two concerns: the store's behaviour under faults and its recovery, which is where most of
the model's complexity lies, and its durability and correctness when several clients share it
without faults. The second matters more in the short term, and client software failure is far
likelier than storage failure.

Measured on 2026-12-09 in a scratch copy of the specification whose storage failures were turned
off, with `PublicationsFail` off as well, at the configuration's other bounds (two documents, three
pointer replicas, transactions, two writes); every invariant and property held:

- One client: 58,101 distinct states, depth 118, against 1,273,077 states, depth 154, with storage
  faults.
- Two clients: 1,450,130 states, depth 129, in about three minutes at four workers, against
  190,489,786 states, depth 304, in about ten hours at sixteen.
- Two clients and three writes: 8,271,853 states, depth 163, in about twenty minutes at eight
  workers.
- Three clients and two writes was stopped at 7,292,624 states at depth 57 with its queue growing
  again, a closure of hours. With two writes shared by three clients the third never writes, so a
  check of n writers needs at least n writes.

Turning off `PublicationsFail` alone removed about one percent of the one-client states: almost
all of the fault regime's cost is the failures inside operations, which no switch covered. The
closure's depth is set by the write budget and the step granularity; `MaxRequests` does not bind,
because recovery requests do not consume it and ordinary requests are capped by `MaxWrites`.

- **Rejected: an on/off switch.** It answers the fault-free question but not the single-fault and
  double-fault ones the engineer wants to distinguish; a budget answers all three, as the other
  fault budgets do ([DESIGN-NOTES.md](DESIGN-NOTES.md) "Views normalize counters; budgets bound
  faults").
- **Not chosen: counting the count's publication failures in the same budget.** The engineer kept
  `PublicationsFail` as its own switch.
- **Rejected: treating a live rollback as a fault.** The model lets a holder start a rollback from
  `begun` or `ingested` with no failure before it; the engineer identified that as a client
  abandoning its transaction, which a fault-free check must include. A client that disappears is a
  termination and belongs with the misbehaving clients. Gating the rollback as well removed only
  about five percent more of the fault-free states.

## Content ingest and transactional naming

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Content is ingested freely and named only by
transactions". It came from the 2026-12-09 defect hunt, which found the `resolve` guard's recovery
broken by stateless recovery steps, and from the engineer's question of whether the unlogged write
was paying for itself in complexity. The engineer gave its purpose -- streaming content into a
store without conflicting with ongoing transactions -- and the goal: content indexed and replicated
best effort on the way in, a storage quorum when a transaction names it.

The unlogged write did not deliver that purpose. It takes the writer gate before it ingests and
holds it to the end, as a transaction does, and it takes an in-memory body. What lets content
arrive without holding off writers is staging outside the gate, which `ingest_blob` already does for
its first replica and which does not depend on how the pointer is published. Making the unlogged
write safe cost a second publication mechanism: the publication record, a settle that fsyncs it
in every operation, the fail-unresolved split, a recovery phase, the `STRANDED-VOTE` guard and its
comparison variants, and the defects of mixing it with transactions (T24, T25), with the model's
`Fix`, `RecordDetail`, `UnloggedRecovery` and `MixedWrites` surface beside them. The stateless
recovery defect was found in that surface.

- **Rejected: keep the unlogged path and make it stream.** It keeps every cost above for a property
  staging provides on its own.
- **Rejected: both paths.** The same, with a third way to reach the content store.
- **Rejected: ingest into the content store with a grace period before collection.** Collection is
  a per-document set difference run after every write, so it would have to learn to spare young
  unnamed content, across processes. Keeping content in staging until a transaction names it
  leaves collection as it is. Naming content by digest alone, which would allow deduplication
  across documents, would need store-wide collection; the engineer chose not to reopen the
  naming, which rests on earlier findings.
- **Rejected: settling a legacy publication record at open.** The engineer chose a format version
  bump that refuses older roots over any code that upgrades a format.
- **Batching saves naming fsyncs, not end-to-end durability work.** Measured on 2026-12-11 with
  release builds over the real `OsFs` backend on `Z:\` (Windows), three blob and three pointer
  replicas, 65,536-byte bodies, 10 warmups and 100 samples. The ignored
  [ingest measurement](tests/ingest_measurement.rs) observes fsyncs on the measuring thread and
  excludes the setup, reporting median counts and latency percentiles:

  | Path | Documents | Ingest p50 | Name p50 / p90 / p99 / max | Ingest fsyncs | Name fsyncs |
  |---|---:|---:|---:|---:|---:|
  | Unlogged write | 1 | -- | 25.01 / 26.00 / 26.36 / 153.90 ms | -- | 20 |
  | Ingest and one-swap transaction | 1 | 12.60 ms | 27.80 / 30.23 / 33.84 / 39.22 ms | 11 | 20 |
  | Staged transaction | 1 | 12.48 ms | 28.42 / 29.97 / 79.85 / 123.83 ms | 11 | 20 |
  | Staged transaction | 4 | 42.84 ms | 75.01 / 80.11 / 566.13 / 570.33 ms | 44 | 65 |
  | Staged transaction | 8 | 83.73 ms | 144.83 / 152.61 / 651.88 / 657.23 ms | 88 | 125 |

  Naming one staged document costs the same 20 fsyncs as one unlogged write, while four and eight
  documents cost 65 and 125 instead of 80 and 160 from independent unlogged writes. Ingest adds 11
  fsyncs per document, so one document's end-to-end staged path costs 31 rather than 20; batching
  does not erase the earlier ingest cost. This is a single-volume observation, not a portable
  latency bound.
- **Concurrent ingest frees the writer gate but still contends for storage.** In the same run, a
  continuous background stream completed 350 ingests while 110 one-document transactions ran (10
  warmup and 100 measured). The transaction's median measured name latency rose to 82.27 ms (p90
  89.69 ms, p99 121.95 ms, max 258.64 ms), versus the isolated 28.42 ms, while its 20 main-thread
  fsyncs stayed unchanged. Ingest p50 rose from 12.48 to 36.69 ms. The evidence proves gate
  independence, not storage-latency independence.

The path was retired on 2026-12-11 after that evidence and the M14-2 correctness gates. The
convenience write is now staged ingest followed by one transaction. The separate publication
record, every-operation settle, failure split, recovery phase, model guard and corpus stories it
alone needed are removed. Genesis format 10 refuses format 9 instead of defining an upgrade for a
root whose interpretation depended on that retired record.

## Double faults

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A double fault stops transactional work, and
maintenance keeps trying". It came from the 2026-12-12 investigation of the Coordination probe
drift, which found `Witness_PrepareFailsWithoutARecord` unreachable: the model had stopped letting
a pre-prepare rollback fail, while `Store` fences the store when `rollback_unprepared` cannot
finish. The engineer named the pattern as faults met while recovering from faults, and set the
policy for it the same day.

- **Not corrupting further is the whole obligation.** The engineer's framing: once the store is
  double-faulted, normal work owes no progress, so a transactional path checks and stops as soon as
  it holds exclusion. A query is held to the same contract, but nothing requires blocking one that
  happens to be able to proceed.
- **Maintenance cannot share that contract.** `recover` exists to get a damaged store back, so a
  past double fault cannot be a reason for it to give up; it must at least try. Because some code
  serves both kinds of caller, the contract has to be explicit in how that code is labeled or
  layered rather than implied by where it is called from.
- **A distinct record.** The engineer chose a durable record of the double fault distinct from
  the ordinary recovery-required state, over reusing that state, so that maintenance -- and any
  later policy on retrying -- can tell the two apart. The `.double-faults` JSON-lines log is
  best effort after marker deletion; a failed diagnostic append never restores the marker. The
  log is append-only across recovery, and an incomplete final line from a failed append is ignored.
  Replica repair and scrub are maintenance: they may proceed while the marker is absent, but
  ordinary unresolved work still requires recovery and a stopped instance still refuses them.
- **Transactional retry is explicitly caller-driven (M20-1, engineer, 2026-12-16).** A
  transactional path returns `DoubleFaulted` and does not attempt recovery automatically. The
  engineer chose to keep the decision to retry outside normal work: when faults are transient,
  a caller may retry `recover` explicitly; when they are permanent and revisiting the I/O can
  damage the device further, the caller can choose not to. A query that can proceed without
  exclusion by happenstance is not blocked.
- **Recovery-unit I/O failures end the current instance (M20-1, engineer, 2026-12-16).** The
  recovery run/instance that meets an I/O error inside a recovery unit ends and refuses further
  steps; a newly opened instance's `recover` may retry from durable state. This reconciles
  "maintenance keeps trying" without making the failed instance retry in place.
- **The formal marker is durable and independent of any instance (M20-2).** The failed process
  is halted, but other processes retain their state and may perform maintenance. Reopening the
  failed process does not recreate the marker; only successful recovery does. Repair and scrub
  may run during maintenance, but a pointer is never published into a node that is not live and
  durable, and scrub does not classify a transaction's in-flight removal as unrepairable.
- **Mutation checks and fault closures (M20-5).** The six coordination and seven publication
  mutants are caught; the enabled-action contracts are written as `ENABLED` state invariants so
  an absent action cannot masquerade as a passing transition property. The budgeted two-writer
  transactions closure passed at 10,095,900 distinct states (depth 165, 27m 35s); staged ingest
  passed at 85,963,004 distinct states (depth 154, 5h 36m for the resumed run). The first ingest
  attempt hit the Z-drive space limit and resumed from its completed checkpoint on C; the run's
  published result is from the resumed closure. The narrow one-document handover and both
  one-client baselines also passed.
- **The model gains as much as the code.** Stopping transactional actions at the record removes
  the behaviors after a double fault that a recovering model would otherwise multiply with every
  fault its bounds allow, which is why repair from that state waits for its own milestone.
- **The halt is brought forward, in its most trivial form.** The engineer wanted processing and
  analysis to halt at a double fault before the fault-free and fault milestones, not after them. The
  record is a 0-byte `.healthy` file present while the store is healthy, which a double fault
  deletes: deleting a name is the least a failing device can be asked to do, and an absent marker
  stops transactional work whatever removed it, so the check fails closed. It is part of format 10,
  which M14 introduced and has not yet released, so no format is bumped. A log of what went wrong
  was judged worth having but not needed to start. A `recover` that completes recreates the marker,
  as "A fault while handling a fault may end in a clean terminal state" already lets a recovery that
  finishes without error make the store usable again. The models halt every action, maintenance
  included, until repair is modeled.

## Fault-free state attribution

Measured from the stamped profiles in
[SharedPublicationCheck-FaultFree-OneClient-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-FaultFree-OneClient-Transactions.md)
(2,681 distinct states, 5,266 generated, depth 63, K=100, 25 samples) and
[SharedPublicationCheck-FaultFree-TwoWriters-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-FaultFree-TwoWriters-Transactions.md)
(7,920,487 distinct states, 21,735,373 generated, depth 163, K=100,000, 79 samples). Adding a
second writer and raising the write budget from 1 to 3 multiplies the closure by 2,954x.

- **Interleaving.** Three local planning actions account for more than two-thirds of every distinct
  state in both closures: `SEndEmpty` (1,877,201; 23.7%), `PlanNodeRemoval` (1,761,929; 22.2%) and
  `FinishNodePlan` (1,732,323; 21.9%) -- together 5,371,453 of 7,920,487 distinct states (67.8%;
  70.3% in the one-client baseline). In the 79 two-client samples, 59 (75%) sit in local planning
  or empty-end phases (`done` 23, `planned` 21, `planRemove*` 15) where nothing durable has been
  written. Across clients, 22 of 79 samples (28%) hold the non-holder mid-attachment (`attaching`
  paired with `open`, `writing`, or `wrote`), cross-multiplying six attachment sub-steps against
  every holder state because the fault-free configuration runs `QuotientSpec` rather than the
  proved `SpReducedQuotientSpec` (where `~ObservableExternalWorkRemains` holds from `Init`
  throughout a fault-free closure). In addition, `Procs = {1, 2}` in `Plain2` (and `{1, 2, 3}` in
  `Plain3`) are identical writers, so every state has a symmetric permutation (up to 2x for two
  clients and up to 6x for three).
- **Composition.** Per-replica transaction apply and collection (`TxRen` 380,950, `TxSync`
  369,581, `NodeRen` 209,907, `NodeSync` 175,045, `CollSync` 140,764, `RbColl*` and `RbBegin`
  258,332) account for ~20.5% of distinct states, driven by stepping three pointer replicas one
  rename/fsync at a time. `RecoveryRequest` still fires on a healthy store (1,237,968 generated,
  43,870 distinct, 0.55%) with `SRunStart`/`RunUnitEnd`/`SRunEnd` adding ~12,200 distinct states.
  Scrubbing adds 5,738 distinct states (0.07%).
- **Residue.** Fault residue is absent (`storageFaults`, `damages`, `crashes`, `terminations` all
  0; `fence = FALSE`; `trusted = TRUE`; `repairBacklog = <<>>`). Planning residue is large:
  `SEndEmpty` leaves `prep` and `removeNodes` populated in `wph = "done"` (`pc = "wrote"`) until
  `SBeginClose` clears them, even though no client or recovery step reads them once an empty
  operation ends. That residue accounts for `SEndEmpty`'s 1,877,201 distinct states (23.7%, 23 of
  79 samples).
- **Counters.** All bounded counters (`writes`, `ordinaryRequests`, `requests` in `0..3`; fault
  counters at `0`) and normalized version ranks stay tightly bounded; no counter grows with depth.

**Candidates.** No execution simplification is needed for the three-client closure. Four
model-identity candidates were selected with the engineer and queued ahead of the three-client
closure: (1) clearing `prep` and `removeNodes` in `SEndEmpty` (or forgetting them in
`QuotientView` when `wph = "done"` and `log # "prepared"`), (2) fusing `PlanNodeRemoval` and
`FinishNodePlan` into one local planning step, (3) running the proved `SpReducedQuotientSpec` on
fault-free multi-client closures, and (4) canonicalizing identical writers in `Plain2`/`Plain3`.

### Fault-free reductions and three-client closure

Applying the four model-identity candidates in sequence reduced the two-client, three-write
transaction closure (`SharedPublicationCheck-FaultFree-TwoWriters-Transactions`) by 8.29x:

- Baseline (M16-3): 7,920,487 distinct states, depth 163, 11m 08s.
- Forget inactive `prep`/`removeNodes` in `QuotientView` when `wph = "done"` and
  `log # "prepared"` (M16-5, with `planResidue` irrelevance obligation): 6,027,453 (-23.9%,
  9m 02s).
- Fuse `PlanNodeRemoval` + `FinishNodePlan` into one local planning step over
  `PlannedRemovalPaths` (M16-6): 4,257,483 (-29.4%, 8m 12s).
- Run `SpReducedQuotientSpec` on fault-free multi-client closures (M16-7): 1,911,255 (-55.1%,
  4m 45s).
- Canonicalize process identities via `SymmetricQuotientView` (a multiset `ProcBag` over
  per-process state bundled with role and `lockHolder`/`owner`/`stageOwner` flags, avoiding
  TLC `SYMMETRY` collisions with integer constants `Docs`/`Ptr`/`gen`/`count`, M16-8): 955,931
  (-50.0%, 2m 50s).

With all four reductions in place, the three-client, three-write transaction closure
(`SharedPublicationCheck-FaultFree-ThreeWriters-Transactions`, 8 workers, 12 GB heap) closed on
2026-12-14 with no violations: 3,256,627 distinct states, 13,420,781 generated, depth 171, in
15m 05s.

## Stalled-client progress

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#stalled-client-progress-promise) "A stalled
client never traps another client". Under a single-host filesystem coordination contract, OS file
locks are released only when the owning process unlocks them or exits. A live process that stalls
(for example, paused by a debugger, starved by the scheduler, or hung in caller code) therefore
retains any exclusive lock it holds.

- **Rejected: lease-based lock eviction.** Breaking a live holder's lock on a wall-clock timeout
  would require fencing the live process out of every filesystem write (or introducing a second
  fencing protocol beyond OS locks), risking split-brain corruption if the stalled process resumes
  mid-syscall. The engineer rejected lock stealing in favor of preserving OS-lock exclusivity.
- **Kept: bounded non-blocking exit for writers, reads and ingest.** Because exclusion and
  attachment use nonblocking `Waiting::Never` attempts ("Coordination cancellation is a client
  nonblocking loop"), a waiting writer is never trapped in an uninterruptible OS wait: its
  request ends either granted or withdrawn. Readers observe the published count without taking
  writer exclusion, so they always complete (accepted or rejected). Staged ingest runs outside
  writer exclusion, so a stalled holder never blocks another client from streaming and replicating
  staged content.
- **Verification shape.** Checking the promise requires fairness only for the non-stalled
  clients' own steps (including `Withdraw`/`GiveUp`), with no fairness for the stalled client. A
  negative control in which a waiter cannot withdraw must violate the property when the holder
  stalls.

## Single-storage-fault attribution

Measured on 2026-12-15 with `MaxStorageFaults = 1`, `MaxCrashes = 0`, `MaxTerminations = 0`,
`SpReducedQuotientSpec` and `SymmetricQuotientView` active (`-Profile -ProfileInstruments all`,
8 workers, 12 GB heap):

- **One-client baselines.** `SingleFault-OneClient-Transactions` closed at 5,451 distinct states
  (depth 66, 2 s) against 1,408 fault-free (**3.87x**); `SingleFault-OneClient-SingleDocIngest`
  closed at 10,333 distinct states (depth 57, 3 s) against 2,899 fault-free (**3.56x**).
- **Two-client transactions.**
  [SharedPublicationCheck-SingleFault-TwoWriters-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-SingleFault-TwoWriters-Transactions.md)
  closed with `PASS` at **1,289,384** distinct states (3,949,447 generated, depth 128, 21 unique
  samples at K=50,000). Top actions: `PlanNodeRemoval` (361,038; 28.0%), `TxRen` + `TxSync`
  (280,136; 21.7%), `NodeRen` + `NodeSync` (102,544; 8.0%), and the fault/recovery acquisition
  cycle (`Lock` 49,387, `Record` 31,084, `Unlock` 30,590, `Release` 30,564, `SRunStart` 27,190,
  `SFailUnresolved` 21,404).
- **Two-client staged ingest.**
  [SharedPublicationCheck-SingleFault-TwoWriters-SingleDocIngest.md](../../tlc-results/profiles/SharedPublicationCheck-SingleFault-TwoWriters-SingleDocIngest.md)
  closed with `PASS` at **12,719,893** distinct states (62,510,571 generated, depth 120, 1h 59m)
  against 1,766,552 fault-free (**7.20x**). The dominant driver is unexcluded staging interleaving
  across recovery acquisitions: `StageCopy` (2,843,423 distinct / 22.4%, 15.8M generated),
  `SweepStaging` (508,524 / 4.0%, 10.6M generated), `StageSync` (444,347), and `StageWrite`
  (201,653), alongside `PlanNodeRemoval` (1,066,327), `NodeRen` + `NodeSync` (1,241,205), and
  `TxRen` + `TxSync` (1,014,435).

## Single-host-crash attribution

Measured on 2026-12-15 with `MaxCrashes = 1`, `MaxStorageFaults = 0`, `MaxTerminations = 0`,
`SymmetricQuotientView` active and `SpReducedQuotientSpec` active post-crash
(`-Profile -ProfileInstruments all -CoverageMinutes 30`, 8 workers, 12 GB heap):

- **One-client baselines.** `SingleCrash-OneClient-Transactions` closed at 3,062 distinct states
  (depth 62, 2 s) against 1,408 fault-free (**2.17x**); `SingleCrash-OneClient-SingleDocIngest`
  closed at 7,993 distinct states (depth 57, 3 s) against 2,899 fault-free (**2.76x**).
- **Two-client transactions.**
  [SharedPublicationCheck-SingleCrash-TwoWriters-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-SingleCrash-TwoWriters-Transactions.md)
  closed with `PASS` at **990,099** distinct states (10,914,847 generated, depth 129, 15m 55s).
  Top actions: `SCrash` (207,240; 20.9%, 2.83M generated), `PlanNodeRemoval` (174,382; 17.6%),
  the six pre-crash attachment steps (`BeginAttach`..`SAdmit`: ~179,649; 18.1% combined while
  `SpReducedQuotientSpec` is off pre-crash), and `TxRen` + `TxSync` (129,561; 13.1%).
- **Two-client staged ingest.**
  [SharedPublicationCheck-SingleCrash-TwoWriters-SingleDocIngest.md](../../tlc-results/profiles/SharedPublicationCheck-SingleCrash-TwoWriters-SingleDocIngest.md)
  closed with `PASS` at **9,315,003** distinct states (69,062,504 generated, depth 121, 1h 55m)
  against 1,766,552 fault-free (**5.27x**). Three actions account for 45.5% of distinct states:
  `SIngestCrash` (1,943,086; 20.9%, 36.3M generated), `StageCopy` (1,397,123; 15.0%), and
  `SweepStaging` (897,320; 9.6%, 8.5M generated).

## Double-storage-fault attribution

Measured on 2026-12-15 with `MaxStorageFaults = 2`, `MaxCrashes = 0`, `MaxTerminations = 0`,
M15's terminal double-fault halt, `SpReducedQuotientSpec`, and `SymmetricQuotientView`
(`-Profile -ProfileInstruments all -CoverageMinutes 30`, 8 workers, 12 GB heap):

- **Baselines (M18-4).** `DoubleFault-OneClient-Transactions` closed at 5,880 distinct states
  (1.08x single-fault, depth 66, 2 s); `DoubleFault-OneClient-SingleDocIngest` closed at 11,081
  (1.07x single-fault, depth 57, 3 s); `DoubleFault-TwoWriters-OneDoc` (`Docs = {1}`,
  `MaxWrites = 2`) closed at 132,712 distinct states (depth 100, 28 s). All three passed.
- **Two-client transactions (M18-5).**
  [SharedPublicationCheck-DoubleFault-TwoWriters-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-DoubleFault-TwoWriters-Transactions.md)
  closed with `PASS` at **3,020,394** distinct states (6,988,695 generated, depth 128, 15m 10s),
  a **2.34x** multiplier over `SingleFault-TwoWriters-Transactions` (1,289,384). `PlanNodeRemoval`
  is essentially flat (361,038 -> 361,258); nearly all of the +1.73M growth is in the second
  fault's apply and recovery acquisition cycle (`TxRen` + `TxSync`: 280k -> 795k, 2.84x;
  `Lock`/`Record`/`Release`/`Unlock`/`SRunStart`: 169k -> 705k, 4.18x; `SFailUnresolved`:
  21k -> 101k, 4.74x; `NodeRen` + `NodeSync`: 103k -> 255k, 2.48x).
- **Two-client staged ingest (M18-6).**
  [SharedPublicationCheck-DoubleFault-TwoWriters-SingleDocIngest.md](../../tlc-results/profiles/SharedPublicationCheck-DoubleFault-TwoWriters-SingleDocIngest.md)
  closed with `PASS` at **27,678,148** distinct states (124,365,461 generated, depth 120, 1h 57m,
  `-ProfileInstruments sampling`, 104 unique samples at K=250,000), a **2.18x** multiplier over
  `SingleFault-TwoWriters-SingleDocIngest` (12,719,893) with identical search depth (120).
- **Retirement of legacy unbudgeted reruns (M18-7).** The engineer retired the unbudgeted
  `HealthyTransactions` and `RecordTxn` reruns on 2026-12-15
  ([DESIGN-NOTES.md](DESIGN-NOTES.md#unbudgeted-transaction-closures-retired)): `RecordTxn` no
  longer exists after `M14-4`, and with M15's double-fault halt already terminating
  fault-during-recovery paths, `HealthyTransactions` adds only `PublicationsFail = TRUE` (~1% of
  states) and >2 independent faults over `M18-5`. The pre-M14 summaries remain committed as
  historical baselines.

## Fault-regime state attribution

Synthesized on 2026-12-15 from all six M18 profile sample sets (377 total unique samples) and the
four stamped coverage summaries (`SingleFault`, `SingleCrash`, and `DoubleFault` across
`TwoWriters-Transactions` and `TwoWriters-SingleDocIngest`):

- **Interleaving.** Unexcluded staging is the dominant multiplier in the fault regime. In
  `SingleFault-TwoWriters-SingleDocIngest` (12.7M distinct), `StageCopy` accounts for 2,843,423
  distinct states (22.4%, 15.8M generated) and `SweepStaging` 508,524 (4.0%, 10.6M generated). In
  `SingleCrash-TwoWriters-SingleDocIngest` (9.3M distinct), `SIngestCrash` (20.9%), `StageCopy`
  (15.0%), and `SweepStaging` (9.6%) account for 45.5% of distinct states. Across the
  staged-ingest samples, 67% (80/120 in `SingleFault`), 57% (51/90 in `SingleCrash`), and 74%
  (77/104 in `DoubleFault`) hold partial staged replicas while the store is fenced or prepared.
  In `SingleCrash` closures, pre-crash non-holder attachment (`BeginAttach`..`SAdmit`) adds 18.1%
  because `SpReducedQuotientSpec` stays off while `crashes < MaxCrashes`. In `SingleFault` and
  `DoubleFault` transaction closures (1.29M and 3.02M), `SpReducedQuotientSpec` is active
  (`attaching = 0` in all samples) and growth is cleanly in the second fault's apply + recovery
  cycle.
- **Composition.** The dominant independent product is unexcluded staging (`ingest`: `stageLive`,
  `stageDur`, `stagePhase`) multiplied against transaction/recovery (`docs`/`work`/`fence`/`log`).
  `scrub`, `repair`, and `directories` remain inactive (zero states) in the core transaction and
  staged-ingest fault closures.
- **Residue.** Under `MaxDamages = 0`, `StageCopy` and `StageTopUp` branch over all missing
  `Blob` replica indices (`2` and `3` in either order), creating distinct subset states
  (`<<TRUE, TRUE, FALSE>>` vs `<<TRUE, FALSE, TRUE>>`) that `StagingQuorum` and symmetric blob
  placement cannot distinguish. Pointer/node apply (`TxRen`/`NodeRen`) already steps in replica
  index order (`wix = 1..NPtr`).
- **Counters.** All bounded counters (`writes`, `ingests`, `ordinaryRequests`, `storageFaults`
  in `0..2`), normalized version ranks (`VersionRank(gen) <= 3` across all 377 samples), and
  search depths (120-129 across 0, 1, and 2 faults) stay completely flat.

**Selected candidates (implemented as M19-2 and M19-3 ahead of M20):** (1) canonical replica order
for `StageCopy`/`StageTopUp` (`NonCanonicalStageReplicaStep` in `SpReducedNext` when
`MaxDamages = 0`), and (2) extending `SpWaitingProcessLocal` to order non-holder `StageWrite`,
`StageSync`, and undamaged `StageCopy` before holder document transitions when
`~ObservableExternalWorkRemains` (with `SpHolderDocumentTransition` explicitly disjoint from
`SpWaitingProcessLocal` and `"staging"` proved in `SecondProcessCommutation.tla`).

- **Measured results on `SingleFault-TwoWriters-SingleDocIngest`:** baseline 12,719,893 distinct
  (62,510,571 generated) -> M19-2: 9,394,563 distinct (-26.1%, 40,963,887 generated, -34.5%,
  31m 31s) -> M19-3: 9,386,247 distinct (32,347,977 generated, -21.0% / -48.3% cumulative,
  29m 44s). On `FaultFree-TwoWriters-SingleDocIngest`: 1,766,552 -> 1,296,855 distinct (-26.6%)
  and 4,740,657 generated (4m 12s). M19-3 cuts generated states sharply while leaving distinct
  states nearly unchanged because `StageStart` remains a free client choice during `wph = "none"`
  recovery acquisitions.

## <a id="g6-publication-choice"></a>G-6 publication choice

The engineer explicitly chose retention of the current unlogged publication implementation for
G-6 on 2026-12-23. The earlier retirement was recorded in the archive and remains there as
history; it does not describe this branch's current code or its v7 migration. The current
branch still contains the `.publication` log and its settle; G-5 had just migrated that log to
Acadia's checksummed framing. Removing it silently during G-6 would erase that live behavior
and make the G-5 work misleading. The composition therefore models publication as a separate
Acadia log and keeps its current recovery ordering distinct from commit-log recovery.

## <a id="g6-durability-composition"></a>G-6 durability composition

The current Canopy branch and its transaction-only baselines are not interchangeable: the branch
has a publication record and settles it before ordinary work, while the existing PointerPublication
and SharedPublication models describe transactional naming without that path. Folding the new
composition into those baselines would either silently erase the retained publication behavior or
change what the baseline is evidence for. Keeping them separate preserves both claims. The
composition is small enough to check independently and reuses Acadia's record instances rather
than reimplementing their crash and framing rules.

The controls break four distinct boundaries: an acknowledged commit record that was never synced,
accepting an indeterminate publication tail as complete, and moving a publication or commit
pointer before its own sync. The witnesses reach publication, commit and debt recovery, a torn
publication tail, a single grouped directory intent and recovery with all three logs pending.

## <a id="checksummed-record-log-migration"></a>Checksummed record log migration

Converting a log before advancing the marker would let an older binary open a root it still
accepted and interpret the checksum prefix as commit or publication JSON, or silently skip a
directory intent. Advancing the marker first fences out those readers. A crash after the barrier
leaves only legacy data that a current open knows how to convert, so the conversion is retryable
without a second marker or migration record. The conversion stages a sibling, syncs it, renames
it atomically over the old file and syncs the parent; either file is semantically equivalent.

The old directory debt had no boundary between groups of paths written in one append. Grouping
all surviving legacy paths into one record preserves every intent; new records retain the
append's actual group. Rejected: automatic conversion without a version barrier, and in-place
rewriting before the barrier, both of which leave an older reader able to misread the new format.

## <a id="crash-recovery-checks-retained-and-lost-state"></a>Crash recovery checks retained and lost state

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#crash-recovery-checks-retained-and-lost-state).
A process restart over live state checks recovery logic but does not prove an fsync. Loss checks
that proof; retention checks the separate case where an operation's bytes survive without its
acknowledgment. Enumerating a small log tail rather than sampling it catches the boundary between
a final torn frame and a complete prepare. The three store logs are separate recovery inputs, so
each gets its own fixture and exhaustive tail instead of a combined fixture that could hide which
one recovery touched.
