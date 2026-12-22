# Design session 2026-12-21 -- Tracing acadia's implementation against its TLA+ models

Investigation, not yet a decision. It asks whether `tla-connect` should be the means of checking
that acadia's implementation behaves as its models say, and proposes how to record and check
traces. The open questions are the decision items in [CHECKLIST.md](../CHECKLIST.md) (`TV-1`,
`MD-1`, `MD-4`, `CC-1`), which also carries the resulting plan.
No decision ids resulted.

## What acadia checks against its models today

- [mem_model.rs](../src/tests/mem_model.rs) drives `MemFs` through hand-written action lists
  that mirror [MemFsScenarios.tla](../spec/MemFsScenarios.tla), audits inode references after
  every step and checks a final projection ([DESIGN-NOTES.md](../DESIGN-NOTES.md) "MemFs
  durability reference and replay"). The direction is model to code, and only for the scenarios
  someone wrote down.
- [BoundedLock.tla](../spec/BoundedLock.tla) and [WaiterQueue.tla](../spec/WaiterQueue.tla) are
  checked by TLC, and the Rust waiter state machine by loom; no execution of `OsFs`, `MemFs` or
  the Unix worker is compared with either model.
- The coordination contract's model lives in canopy ([Coordination.tla](../../canopy/spec/Coordination.tla)),
  and its conformance is canopy's TLC-trace replay, whose harness is still on
  `mikegrier/coord` ([CHECKLIST.md](../../canopy/CHECKLIST.md#model-to-code-conformance)). The
  shared implementation already announces its model steps to a `test-support` hook
  ([DESIGN-NOTES.md](../DESIGN-NOTES.md) "The shared implementation announces its steps to a
  test-support hook").

Nothing records what an implementation actually did and asks a model whether that was allowed.
That is the direction trace validation adds: replay finds a case the model allows and the code
mishandles; trace validation finds the code doing something the model does not allow, on every
execution a test happens to make, not only the scenarios someone wrote.

## What `tla-connect` 0.0.4 offers

Read from its README, docs.rs and the source of `trace_validation`. It resolves through the
configured registry. It has three approaches: Apalache generates ITF traces that a Rust `Driver`
replays; a `Driver` steps with Apalache's JSON-RPC explorer; and a `StateEmitter` records NDJSON
that `validate_trace` checks against a hand-written TraceSpec.

The third is the one that matches this question, and as built it does not fit acadia:

- **It needs Apalache-typed specs.** It writes the trace as a `TraceData` module with a Snowcat
  type annotation and runs `apalache-mc check --length=N`. None of acadia's four specs carries a
  type annotation.
- **Its value domain is narrower than the models'.** Types are inferred from the first NDJSON line;
  only integers, strings, booleans, homogeneous arrays (as sequences) and string-keyed objects (as
  records) are accepted, `null` becomes the string `"null"`, and every line must have the same
  keys. The models use sets and functions over paths and processes.
- **One emitter, one stream.** `StateEmitter::emit` takes `&mut self`; ordering events from several
  threads or processes is left to the caller.
- **Its format is its own.** The repository defines its trace formats ([canopy
  DESIGN-NOTES.md](../../canopy/DESIGN-NOTES.md) "The trace corpus": "The format is ours").
- It is early: version 0.0.4 of a project with eleven commits. Its validator is about two hundred
  lines around one Apalache invocation, so depending on it buys little.

Its ITF replay overlaps canopy's TLC trace corpus, which already serves the model-to-code
direction with TLC, the repository's primary checker.

## TLC can validate a trace with the pinned toolchain

The pinned `tla2tools.jar` bundles `Json.tla` with `ndJsonDeserialize`, which is how TLC's own
trace-validation method reads a log. A trace spec extends the model, adds a cursor `l` into the
log, and lets each step take the model action the next event names, constrained by whatever state
the event records; a `POSTCONDITION` accepts the trace only if some behaviour consumed every
event. Logging can be partial -- actions only, or actions with a few variables -- and TLC fills in
what was not logged by exploring the model's choices. No type annotations are needed, sets and
functions are ordinary values, and the run is an ordinary TLC run that the existing tools can
drive.

A spike under `.scratch/trace-spike/` wrote `BoundedLockTrace.tla` over the unmodified
[BoundedLock.tla](../spec/BoundedLock.tla), substituting `Procs` and `Bounded` from the trace:

- the stray-hold sequence of the Linux failure (a holder; a bounded wait that times out; the
  release; the worker's grant for no caller; a refusal; the worker's release), with the stray
  hold recorded after each worker step, was accepted;
- the same sequence without the worker's grant was rejected at the refusal, the event a holder
  must explain.

## What each model needs before a real execution fits it

- **BoundedLock over `MemFs`'s locks.** Fits now. `Procs` and `Bounded` are constants. `MemFs`
  keeps every lock in one table behind one mutex with one condition variable, so recording each
  request, grant, refusal, expiry, release and process end inside that mutex gives the exact order
  with no clock. One trace per lock (path and range); `MemFs` has no stray hold, so a stray event
  in its trace is itself a failure. Every acadia and canopy test on `MemFs` would then be checked
  against the contract.
- **WaiterQueue over the Unix worker.** Its processes are fixed (`Local == {1, 2}`, one `Other`,
  `Worker`, `Asker`), so a trace with more callers does not fit until the process sets become
  constants. The queue's transitions happen under its own mutex, which orders them; the kernel
  grant is observed by the worker, so it is ordered at the point the worker takes the mutex.
  Records only on Linux (WSL), and TLC runs on the Windows host.
- **MemFsDurability over `MemFs`.** Shaped for exhaustive checking: `ASSUME Paths \subseteq 1..14`
  with `Parent` a fixed table, `Moves` enumerated, and `MaxSteps` bounding inode tags. A real
  execution needs the path tree, moves and bound taken from the trace. `MemFs` also does things the
  model does not describe (append, `copy_file`, publication, metadata); an event the trace spec
  cannot match is a coverage gap the validation reports, not noise to filter.
- **Coordination over acadia's implementations.** Several processes; the shared implementation's
  step hook is a ready source of events, but a trace across processes needs an order the
  processes agree on. Last, and next to canopy's replay rather than instead of it.

## Proposed shape

1. **Recording is test support, never production cost.** Events are recorded only with the
   `test-support` feature (or a feature of its own) and compile to nothing otherwise. A trace sink
   is attached to one instance (`MemFs`, a waiter queue), not set globally, because tests run in
   parallel. Events are recorded inside the mutex whose order they report, into memory, and written
   out after the test -- never filesystem calls under that mutex.
2. **The format is ours.** NDJSON, one object per event: the model action's name, its arguments,
   and optionally the model variables the implementation can observe after it. Values are encoded
   as `Json.tla` decodes them.
3. **One trace spec per model, beside it in `spec/`**, extending the model unchanged where it can
   (BoundedLock), and through a generalised or trace-specific wrapper where the model's constants
   are fixed (WaiterQueue, MemFsDurability) -- kept beside the exhaustive configurations, whose
   distinct-state counts must not change.
4. **Validation is a tool, like `run-tlc.ps1`.** Rust tests write traces under `.scratch/`; a
   PowerShell tool runs TLC over each and fails on any rejection. TLC needs a JDK and runs on the
   Windows host only, so it does not run inside `cargo test`.
5. **Every trace spec has a control,** a recorded trace it must reject, so a trace spec that
   accepts everything is caught -- the same rule as configurations and probes.

## Open questions

1. Adopt `tla-connect`, or validate with TLC and our own format as above? The recommendation is
   TLC.
2. Which model and implementation first? The recommendation is BoundedLock over `MemFs`'s locks:
   it needs no model change and orders exactly.
3. Where does validation run, and how often: as a tool at the milestone boundary, as part of the
   TLA+ sweep, or invoked by a test that is skipped without a JDK?
4. A feature of its own for recording, or `test-support`? Canopy enables `test-support` in its
   tests, so recording there would also make canopy's tests recordable.

## Answers, later the same session

- **First model:** BoundedLock over `MemFs`'s locks.
- **Cadence:** validation runs from `cargo test`, through a test that invokes the checker and is
  skipped when no JDK is present. This replaces item 4 of the proposed shape.
- **Feature:** recording gets a feature of its own, not `test-support`.
- **Engine:** the engineer would prefer to adapt to Apalache, but wants its cost and downsides
  understood first; a conversation, not an A/B choice. The evidence gathered for it follows.

## Apalache, measured

Spikes under `.scratch/apalache-spike/` and `.scratch/tla-connect-spike/`, against Apalache 0.63.0
as pinned by `tools/run-apalache.ps1`.

**Typing BoundedLock is cheap.** A copy of [BoundedLock.tla](../spec/BoundedLock.tla) passes
Snowcat with seven annotations: six on its constants and variables (`Set(Str)`, `Str -> Str`,
`Str`), and one on the polymorphic `Set(f, p, value)` helper. No behaviour changed. The other
models cost more: WaiterQueue and MemFsDurability use functions over paths and processes, sets of
records and a `CASE` table for `Parent`, which is the kind of rewriting canopy's chain needed when
it was typed (polymorphic helpers, TLC-only operators, tuple versus sequence ambiguity).

**Apalache's restrictions reach the trace spec.** `{... : i \in 1..Len(TraceLog)}` is refused
("Expected a constant integer range"); the trace spec has to be written around such limits.

**`tla-connect` reports traces it cannot follow as valid.** It runs `apalache-mc check` with the
trace-finished predicate as the invariant and reads exit 12 (violation) as valid, but does not pass
`--no-deadlock`. A trace the model cannot follow deadlocks, Apalache reports the deadlock as exit
12, and the trace is reported valid. The rejected control from the TLC spike was reported valid;
the same run with `--no-deadlock` rejected it. Using it would need that fixed upstream or worked
around, and a control trace for every trace spec is what catches this class of fault.

**Apalache does not scale to test-length traces.** Same model, same generated traces of `k`
acquisitions by one-shot processes (three events each), TLC with `ndJsonDeserialize` and Apalache
with a `tla-connect`-shaped trace spec (constant `TraceLog`, cursor `l`, `--length` = events):

| events | TLC | Apalache |
|---|---|---|
| 30 | 0.8 s | 104 s |
| 150 | 0.9 s | stopped after 18 min |
| 300 | 1.2 s | not run |

TLC's cost is its JVM start; the trace is followed in milliseconds. Apalache unrolls the whole
trace into one SMT query, and in this encoding every step indexes the log through a symbolic
cursor, so the query grows faster than the trace (likely about quadratically, not measured). A
different encoding might do better -- splitting the trace into windows whose boundary states are
logged, for instance -- but a bounded model checker solving one query per trace is the wrong shape
for logs whose length a test decides.

**Where Apalache does earn its keep:** type checking that catches spec mistakes TLC only finds
when it reaches them; symbolic choice of values a log leaves out, without enumerating them; ITF
traces and the JSON-RPC explorer for the model-to-code direction; inductive-invariant checks that
TLC cannot do. None of these needs Apalache to validate the traces.

**A split that keeps both.** Type the models for Apalache -- the cost measured above, paid once
per model and checked by Snowcat -- and validate traces with TLC, which reads the same untyped
`.tla`. A typed spec stays a TLC spec (canopy's chain did), so nothing is lost by typing early, and
Apalache remains available for the jobs it does well.

## What validating with TLC gives up

Asked by the engineer of the split above.

- **Symbolic choice of what a log leaves out.** TLC fills an unlogged value by enumerating every
  value the model allows, so the domain must be finite and small; Apalache leaves it to the solver.
  This bites where a model chooses from a large or unbounded domain -- inode tags, contents,
  integers -- which is MemFsDurability rather than BoundedLock. The TLC remedy is to log that value,
  which also makes a rejection easier to read.
- **A typed trace.** Apalache rejects a trace whose values have the wrong type when it loads it.
  TLC compares what `ndJsonDeserialize` produced: a string where the spec expects a number, or a
  sequence where it expects a set, makes the event unmatchable. That fails toward rejection, never
  acceptance, but reads as a model mismatch. `Json.tla` is TLC-only, so a trace spec that loads the
  log cannot itself be type-checked; keeping the loader in a small module of its own lets the rest
  of the trace spec be typed.
- **Not given up:** the model-to-code tools (ITF, the explorer, `tla-connect`'s driver) and
  Apalache's own checks, since the models are typed either way.
- **Owed by the split:** Snowcat must check every typed model on each change, or the types rot
  unseen while TLC keeps passing.
- **Not established:** that Apalache cannot validate long traces. Only the `tla-connect`
  encoding was measured; a windowed encoding was not tried.
- **The choice is cheap to reverse.** The recording side -- the events, the feature, the sink, the
  format -- does not depend on the checker. Changing checker later replaces a trace spec and its
  loader, not the instrumentation.

## The instrumentation is the problem; the checker consumes it

The engineer's framing: the core value is instrumenting the code so that its execution becomes
evidence that it follows the model. Auditing that the instrumentation is correct and complete is a
separate problem.

The split holds for **completeness** -- whether every transition the model describes is recorded
-- which can be audited afterwards against the code. It does not hold for **faithfulness**, which
belongs to the instrumentation itself: each event must be recorded where its transition takes
effect, in the order the transitions took effect, under the identity the model uses for it (a
fresh model process per acquisition). An event recorded outside the lock that orders it yields a
log that is wrong in a way no audit of the log can detect. The event vocabulary for each model --
which action, with which arguments and which observable variables -- is the contract between code
and model, and is part of the instrumentation, not of the checker.

The instrumentation is also the part that does not depend on the checker, so it is the durable
asset. It is proved usable only when a checker consumes it: one model's trace spec with a control
is the smallest consumer that shows the recorded evidence can be checked at all.

`tla-connect` does not supply this. Its recording side is `StateEmitter`: it serializes a value to
a JSON object, adds an `action` key and writes the line to a buffered file it owns. It takes
`&mut self`, so one stream, with ordering left to the caller; its buffer flushes to the file from
inside `emit`, which would be file I/O under the mutex whose order is being recorded; it returns a
`Result` from every call and has no way to compile to nothing; and its records are flat state
snapshots with the same keys on every line, the first being the initial state, which is the shape
its Apalache type inference needs rather than events with arguments. The parts that make
execution evidence -- where events are recorded, their order, their identity, their cost when
off -- are not in it under any choice. Its other approaches (ITF replay, the RPC driver) serve the
model-to-code direction and remain usable from tests independently.

## Prior art: the published method

Raised from another conversation and checked against the papers.

- **Cirstea, Kuppe, Loillier and Merz, "Validating Traces of Distributed Programs Against TLA+
  Specifications"** (SEFM 2024; extended version arXiv 2404.16075). The method the TLC spike above
  reproduced: a trace spec extends the model with a cursor `l`, reads the log with
  `ndJsonDeserialize`, conjoins each action with "the current event names it", and accepts with the
  postcondition `TLCGet("stats").diameter - 1 = Len(Trace)`. Their Java library records, per event,
  the action name and arguments, updates to model variables as operations (`Update`, `Add`,
  `Remove` at a path) rather than whole values, and a clock; each process writes its own file and a
  script merges them by clock before TLC runs. Any variable may be left unlogged, and TLC fills it in.
- **Howard, Kuppe and others, "Smart Casual Verification of CCF's Distributed Consensus and
  Consistency Protocols"** (arXiv 2406.17455; NSDI 2025). The same method applied to Microsoft's
  Confidential Consortium Framework.

What they say that bears on acadia:

- **Instrumentation is choosing linearization points.** Both name it the main problem, and both
  name lock operations as natural ones. CCF logged state changes "immediately after acquiring a
  global lock", and replaced wall-clock time with one global clock to order events across nodes.
  This is the faithfulness argument above, arrived at independently.
- **The instrumentation is the cheap part; reading the verdict is the expensive one.** CCF's
  logging took about a day. A trace spec that validated most traces took about two engineer-months,
  spent on extending TLC (now in the pinned jar), on deciding whether each rejection was a bug in
  the spec, the implementation or both, and on bridging differences of atomicity. A second model,
  written with the implementation in mind, took about an engineer-week.
- **A rejection has four causes:** bogus logging, a wrong mapping from implementation state to
  model state, a model stricter than intended, or a real bug. Rejection is therefore also the main
  signal that the instrumentation is wrong, so auditing instrumentation is separate in principle
  but arrives with the first rejected trace.
- **Acceptance is existence, not refinement.** A trace is accepted if some behaviour of the model
  matches it; the less it logs, the more it accepts, down to a log that records nothing and accepts
  everything. How much the instrumentation records sets how strong the evidence is. This is why
  every trace spec needs a control.
- **Grains of atomicity are bridged in the trace spec, not the code.** One implementation step
  that is two model actions becomes a composed action in the trace spec; an event with no model
  action is a stuttering step; an unlogged event (CCF's message loss) is a fault action composed
  with the trace's next-state relation.
- **Depth-first search.** Validating needs one matching behaviour, not all of them. CCF added a
  depth-first queue to TLC and reports orders of magnitude over breadth-first on traces with much
  nondeterminism (under a second against about an hour). The pinned jar carries it
  (`tlc2.tool.queue.StateDeque`) and the TLA+ debugger.
- **Their tools are prior art, not a dependency.** The Java library and its TLA+ operators
  (`github.com/lbinria/trace_validation_tools`) are not Rust and are not imported; their event
  shape -- action, arguments, variable updates, clock -- is the one to measure acadia's format
  against.

## What CCF does now

Checked in the public `microsoft/CCF` repository (Apache-2.0), 2026-12-21.

- **The TLA+ trace validation is in history, not on `main`.** The trace specs
  (`tla/consensus/Traceccfraft.tla`, `tla/consistency/TraceMultiNodeReads.tla`), checked-in
  consistency traces and the TLC tooling were removed on 2026-11-05 by microsoft/CCF#8663; the last
  tree holding them is commit `e173bb242a`.
- **They moved to Lean, for proofs.** The removal's stated motivation: Lean models covering more of
  the system (the KV store and disaster recovery as well as consensus and consistency), whose
  safety properties are machine-checked proofs for all instances rather than results of bounded
  model checking or simulation, and no longer worth maintaining beside TLA+.
- **Their traces are still validated -- by Lean replay.** Native captures are replayed against the
  Lean model (`lean/consensus/replay/README.md`), and the KV, consistency and disaster-recovery
  packages have trace validation of their own. Replay is a reduction, not a search: each node's
  stream is reduced into groups by named rules, with backtracking only between top-level
  alternatives.
- **The instrumentation survived the change of checker.** The removal states that trace emission
  in the C++ driver and node was unchanged; the Lean replay consumes the same raw captures. That is
  the "instrumentation is the durable asset" claim above, observed in a project that changed
  checkers.
- **Their instrumentation contract**, as the replay states it: native code emits consensus events
  while holding the node's consensus lock, so one node's events are in the order of its lock
  holds; each record carries the emitting process and a per-process counter that never repeats
  (gaps allowed, because other event kinds share it); records from all processes may arrive in any
  order, and replay orders each process's records by the counter and splits them per node. The
  format is MessagePack Fluentd Forward records with compact keys, so the same events also feed
  their observability pipeline (Fluentd); unknown keys in an event are skipped, in a state or
  packet rejected.

## Lean against TLA+, as asked

The engineer asked whether acadia should follow CCF to Lean.

- **They answer different questions.** TLC checks a model with its constants fixed small -- two or
  three processes, a handful of paths -- by visiting every reachable state, and gives a
  counterexample when a property fails. Lean is a proof assistant: a property is proved by a
  written argument the kernel checks, and then holds for every number of processes and every size.
  A model checker is push-button and finds bugs; a proof establishes their absence beyond the sizes
  checked, at the cost of writing the argument -- for a safety property usually an inductive
  invariant, which is the hard part. A failed proof does not hand back a counterexample.
- **The order CCF took matters.** CCF model-checked, simulated and trace-validated with TLA+ for
  years, found its bugs there, and moved to proofs once the designs had settled. Proof effort
  spent on a design that is still changing is spent again at each change.
- **A Lean model is a program.** It runs and compiles, so a trace is replayed by executing the
  model, with no search. That needs a trace complete enough to decide each step; TLC's search fills
  in what a trace leaves out. Events recorded inside the mutex that orders them, as proposed here,
  suit either.
- **TLA+ has a proof route of its own**, TLAPS, which proves properties of the same `.tla` models
  for all instances. It was not evaluated here.
- **The instrumentation does not depend on the answer.** CCF changed checker and kept its event
  emission unchanged, so the first step proposed in this session is the same whichever checker
  follows.

## Are the models still grounded in code?

The engineer's concern: the models for acadia and canopy moved ahead of the code, and may now
describe an abstraction with nothing physical beneath it; grounding them may be a Rust task or may
change the models; and if it is large, it may be time for a new foundation derived from both.

Measured 2026-12-21 against the stash that holds the implementation branch's full worktree
(`7873d3f`, 2026-12-19):

- **Code and models advanced together through M20.** The implementation branch's canopy checklist
  carries the same milestones as `main` through M20, and their archive entries record code and
  replay work alongside the model work (M15's healthy marker and its replay, M20's double-fault
  log and entry-point contracts). The stash holds the conformance harness and the trace corpus.
- **The model-only drift is small.** The `.tla` files on `main` differ from the stash's in ten
  files, by 171 lines added and 67 removed. Acadia's share is BoundedLock and WaiterQueue gaining
  request-owned grants (a kernel grant spends a pending request), which is the stray-hold fix whose
  code came in with the acadia import. The rest is canopy's review fixes (M20R to M20T).
- **What is not established** is that the stash's code replays the current models: whether its
  harness passed at the stash's date is not recorded, and the corpus must be regenerated from the
  merged models. That is canopy's model-to-code conformance item, M21-1.
- **Grounding has always changed the models.** Every bridge in M11 ends "with the model refined to
  the code's decisions", and CCF's trace validation changed its spec more than a hundred times.
  Expect M21-1 and acadia's trace validation to be Rust work and model work both.
- **Some modules have no physical counterpart by design** -- the quotient soundness and checking
  modules are machinery for checking, not descriptions of behaviour -- and grounding is not owed
  for them.
- **Acadia was never grounded by execution.** Its models are checked by TLC, its waiter state
  machine by loom, and `MemFs` against scenarios mirrored by hand; no execution is compared with a
  model. That is the gap trace validation closes.

A new foundation would face the same grounding problem from nothing, and would give up the one
pairing of code and model that was replayed. M21-1 is bounded and gives the evidence the question
needs: a replay failure that is structural -- a model abstraction the code cannot be bridged to --
rather than local to the drift above, would be the signal to reconsider the foundation.

## Apalache's solver and encoding options, measured

Same 30-event trace, Apalache 0.63.0, four variants run side by side: Z3 with the default
`oopsla19` encoding accepted it in 118 s, with `arrays` in 329 s, with `funArrays` in 305 s; the
experimental cvc5 backend had not finished after 15 minutes. Neither the solver nor the encoding
changes the shape found above, and TLC's time on the same trace is almost all JVM start and parsing,
which at the scale of a test run is not worth engineering around.

## A Rust TLA+ checker, measured

Asked by the engineer: should trace validation use a Rust-based checker instead of TLC? Measured
2026-12-21 with `bbcvc/tla-rs` v0.3.0 (MIT; released 2026-11-20, first release 2026-11-05; the
Windows binary from its GitHub release, checked against the release's `SHA256SUMS`). It interprets
the full language, takes TLC's configuration files and options, returns TLC's exit codes and
includes TLC's Java-backed modules; its conformance claim (same verdicts and state counts as TLC on
the models it records) is its own. `ddalton/tla-mc` compiles a spec into a native checker and is
aimed at large exhaustive runs; it was not tried.

- **Same answers on the spike.** The accepted stray-hold trace was accepted; the control was
  rejected at event 5 of 6 with exit 10, 28 states generated and 22 distinct -- exactly TLC's
  output on the same files. About 0.1 s each, against TLC's 0.8 s.
- **It recomputes constant definitions.** With the trace read by `ndJsonDeserialize` and `Procs`
  substituted by `Procs <- TraceProcs`, 30 events took 0.46 s, 150 took 18 s and 300 took 125 s
  (TLC: 0.8, 0.9 and 1.2 s). With `Procs` written literally in the configuration, 150 events took
  2.3 s; with the trace also written as a TLA+ sequence literal, 0.05 s. TLC evaluates
  constant-level definitions once; `tla-rs` evaluates them at each use. A trace emitted as a TLA+
  module, with its process sets as literals, avoids it.
- **What it lacks:** a depth-first queue, which CCF found decisive for traces that leave much
  unlogged (the lock traces here have one successor per state, so the order of search does not
  matter for them); simulation; checkpoint and resume; and any state storage but memory. The
  repository's TLC tooling -- resumable runs, profiles, the pinned-jar digest checks -- is built on
  TLC.
- **It runs natively on Linux,** so traces recorded under WSL, where there is no JDK, could be
  validated where they are recorded.
- **It is young:** a few weeks old, one maintainer.

## Outcome

The engineer chose TLC on 2026-12-21. The open questions above are answered: TLC with a format of
our own; BoundedLock over `MemFs` first; validation in `cargo test`, the skip reported and made a
failure by `ACADIA_REQUIRE_TLC=1`; and a recording feature of its own, `model-trace`. The decision is
[DESIGN-NOTES.md](../DESIGN-NOTES.md#executions-are-checked-against-the-models), its rationale
[DESIGN-RATIONALE.md](../DESIGN-RATIONALE.md#recorded-executions-and-their-checker), and the work
[CHECKLIST.md](../CHECKLIST.md).

## MemFsDurability checker spike, 2026-12-22

MD-1's comparison uses the unchanged [MemFsDurability.tla](../spec/MemFsDurability.tla) in a
scratch copy. The TLC trace wrapper reads generated NDJSON and selects the named action; it leaves
values unlogged only when requested. The representative traces are 30, 150 and 300 events: create
and sync a directory, create and sync a file, then repeat write/file-sync/directory-sync, ending in
a write. The paths are 1, 2 and 3; the file is at 2 and only one inode is allocated. The invalid
control asks to sync absent path 3 at the last event. TLC's wall time, including starting a fresh
PowerShell and JVM, was 2.0 s, 1.8 s and 1.8 s respectively; the control rejected event 30 (after
29 accepted events) in 1.7 s. Hiding only the final write's value produced 32, 46 and 94 distinct
states for domains of 2, 16 and 64 values; those runs took 1.7-1.8 s each. The model allocates
inode tags from `nextInode`, so recording every create event decides the tag; content values are
what the last-event experiment actually left for the checker to choose.

The original model does not pass Apalache's typecheck: its first reported error is the missing
annotation on `live`. The window spike is a separately typed projection of the same representative
transition subset (directory and file creation, file write, file sync, directory sync), not a
claim that the whole model is typed or that Apalache can execute it as written. It records live
and durable directory names, file inode maps, inode contents and `nextInode` at each boundary, and
uses a static trace sequence in each generated window. The checker is started separately for each
window; Apalache 0.63.0's default `oopsla19`/Z3 was used. All valid windows reached the end: exit
12 is the explicit completion-witness violation, not a deadlock. A five-event window took 6.0-6.2 s;
width 10 took 6.3-6.7 s (one 8.0 s), and width 15 took 6.9 s. The sequential totals were 36.52 s
at width 5, 19.52 s at width 10 and 13.82 s at width 15 for 30 events; 99.61 s for 150 events at
width 10; and 195.69 s for 300 at width 10. The absent-path control was a deadlock, not a completion
witness, and was distinguishable in Apalache's output. An unlogged final value in a 64-value domain
was constrained by the logged end boundary: the boundary invariant held (exit 0), and the completion
witness was violated at the last event (exit 12), about 5.8 s each. Without that constraint the
boundary invariant failed, because the solver could select another value.

The comparison favors retaining TLC for these recorded executions: it is roughly an order of
magnitude cheaper even with windows, and the whole model is already consumable without a separate
typed projection. Logging content at model-visible writes also removes the enumeration concern
without requiring a separate checker. The engineer confirmed TLC for MemFsDurability on 2026-12-22 and chose to log content values.
The checker choice is recorded in [DESIGN-NOTES.md](../DESIGN-NOTES.md#memfsdurability-traces-use-tlc).
