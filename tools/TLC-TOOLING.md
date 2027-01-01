<!-- Copyright (c) Michael Grier. -->

# TLC tooling: feature inventory

This is an inventory of the TLA+ / TLC tooling built in this repository: what each tool does, the
features it has grown, the TLC behaviours it works around, and its known limits. It is written as
the starting point for planning that tooling as a project of its own, in its own repository. It
describes the tools as they are; where a feature is specific to a model in this repository rather
than to TLC, it says so.

The workflow rules for using these tools in this repository are in
[tla.instructions.md](../.github/instructions/tla.instructions.md); this document does not repeat
the rules, only the features.

**Direction.** The tooling is to be rewritten as a Rust toolset, in its own repository, that runs
TLC in the background as a managed service, with two clients: Copilot agents, and a console
monitor for the engineer. This inventory is the feature baseline that toolset starts from.

## Contents

1. [Layers](#layers)
2. [Toolchain and launch](#toolchain-and-launch)
3. [Single runs](#single-runs)
4. [Timed runs, heartbeats and stop markers](#timed-runs-heartbeats-and-stop-markers)
5. [Outcome classification](#outcome-classification)
6. [Resumable runs](#resumable-runs)
7. [Profiling](#profiling)
8. [Sweeps](#sweeps)
9. [Selection by what changed](#selection-by-what-changed)
10. [Mutation probes](#mutation-probes)
11. [Configuration conventions and generators](#configuration-conventions-and-generators)
12. [Timelines, replays and the trace corpus](#timelines-replays-and-the-trace-corpus)
13. [Trace validation from Rust](#trace-validation-from-rust)
14. [Full trace runs](#full-trace-runs)
15. [Long benchmark workers](#long-benchmark-workers)
16. [Other provers](#other-provers)
17. [Self-tests](#self-tests)
18. [TLC behaviours the tools work around](#tlc-behaviours-the-tools-work-around)
19. [Known limits and open problems](#known-limits-and-open-problems)
20. [Coupling to this repository](#coupling-to-this-repository)
21. [Design considerations for the Rust toolset](#design-considerations-for-the-rust-toolset)

## Layers

| Layer | Tool | Role |
|---|---|---|
| Toolchain | [lib/Tlc.ps1](lib/Tlc.ps1), [lib/tlc-toolchain.json](lib/tlc-toolchain.json) | Pins, JVM arguments, timed runs, checkpoints, outcomes, fingerprints |
| Module resolution | [lib/TlaModules.ps1](lib/TlaModules.ps1) | `EXTENDS` / `INSTANCE` dependencies across spec directories |
| Single run | [run-tlc.ps1](run-tlc.ps1) | One spec and configuration: bounded, timed, simulated or profiled |
| Resumable run | [run-tlc-resumable.ps1](run-tlc-resumable.ps1) | One configuration with checkpoints, a recovery manifest and safe resume |
| Sweep | [run-tlc-all.ps1](run-tlc-all.ps1) | Every configuration of a spec against the outcome each one states |
| Impact | [lib/Impact.ps1](lib/Impact.ps1) | What a change can affect; records of runs that came out as required |
| Probes | [run-probes.ps1](run-probes.ps1), [lib/Probes.ps1](lib/Probes.ps1) | Mutation testing of a model's checks |
| Generated inputs | `gen-*-cfgs.ps1`, [gen-timeline-replays.ps1](gen-timeline-replays.ps1), [gen-split-next.ps1](gen-split-next.ps1) | Configurations, replay modules and profiling modules from tables |
| Traces | [export-trace-corpus.ps1](export-trace-corpus.ps1), [trace-summary.ps1](trace-summary.ps1), [trace-to-scenario.ps1](trace-to-scenario.ps1) | Counterexamples and walks in, corpus out |
| Trace validation | [lock_trace_validation.rs](../crates/acadia/src/tests/lock_trace_validation.rs), [auto_trace.rs](../crates/acadia/src/mem/auto_trace.rs) | Implementation traces checked against a model from Rust tests |
| Long runs | [run-mr2-durability.ps1](run-mr2-durability.ps1), [run-m3e-projection.ps1](run-m3e-projection.ps1) | Supervisors for runs measured in hours |
| Other provers | [run-apalache.ps1](run-apalache.ps1), [run-tlaps.ps1](run-tlaps.ps1) | Apalache and TLAPS with the same pinning discipline |

Each layer calls the one beneath it rather than starting `java` itself, with two exceptions: the
Rust runner launches TLC directly with the same arguments, and the sweep and probes launch through
the shared timed-run helper.

## Toolchain and launch

- **Pinned TLC.** The jar's download URL and SHA-256 live in
  [lib/tlc-toolchain.json](lib/tlc-toolchain.json), read by `Get-PinnedTlcToolchain`, by the CI
  sweep and by the Rust runner. Upstream's release assets are mutable, so the pin is a digest, not
  a version name; a mismatch is reported with the download URL.
- **Pinned JDK.** Microsoft OpenJDK 25; tools check the major version and vendor in their
  preflight.
- **One source of JVM arguments.** `Get-TlcJvmArguments` returns them for every launch, and the
  Rust runner passes the same ones:
  - `-Xss1g`: a 1 GiB thread-stack reservation, committed only as used; TLC evaluates recursion on
    the Java stack (see [TLC behaviours](#tlc-behaviours-the-tools-work-around)). It is a stopgap
    until model recursion depth is bounded
    ([DESIGN-NOTES.md](../crates/acadia/DESIGN-NOTES.md#tlc-runs-with-a-64-mib-thread-stack)).
  - `-XX:+UseParallelGC`.
  - TLC's `aggressiveConstantCaching`, so a definition substituted for a constant is evaluated once.
- **Heap and fingerprint memory.** `-HeapGB` sets `-Xmx`; the resumable runner's `-FingerprintGB`
  selects TLC's off-heap disk fingerprint set with a direct-memory limit.
- **No files beside the spec.** Every run passes `-noGenerateSpecTE` and a `-metadir` under
  `.scratch/tlc/states/<config>`; per-configuration state roots let TLC's `-cleanup` delete only
  that configuration's state.
- **Run from the spec's directory.** TLC resolves `EXTENDS` against it.
- **Cross-directory modules.** [lib/TlaModules.ps1](lib/TlaModules.ps1) walks `EXTENDS` and
  `INSTANCE` (comments stripped), finds a module locally or in a sibling `crates/*/spec`, refuses
  duplicates, and hands TLC the external library directories.

## Single runs

[run-tlc.ps1](run-tlc.ps1) runs one specification with its sibling `.cfg` or `-Config`.

- **Output** goes to `.scratch/tlc/<config>.out`; the exit code is TLC's, so a run is a gate:
  `0` when everything holds, `12` for a safety violation, `2` for a usage or toolchain error, `3`
  for a run stopped by its time limit with no violation.
- **`-Workers`** (default `auto`) and **`-HeapGB`**.
- **`-Depth N`** bounds breadth-first search at TLC level N. TLC's own `-depth` bounds only
  simulation, so the bound is a generated state constraint on `TLCGet("level")`, conjoined with the
  configuration's own constraints in a module under `.scratch/tlc/depth/`. States at the bound are
  not deadlocks, invariants are still checked on successors the bound discards, and a configuration
  with a liveness property is refused: a truncated graph decides nothing about liveness. A bounded
  pass says it is not a closure.
- **`-TimeLimitMinutes`** (fractions allowed) for defect hunting: a breadth-first run stopped there
  has checked every shallower state.
- **`-Simulate`** runs TLC's random simulation, walks of at most `-Depth` states from `-Seed`; it
  requires a time limit and refuses profiling and liveness, and never reports a pass.
- **`-Profile`** (see [Profiling](#profiling)).

## Timed runs, heartbeats and stop markers

`Invoke-TlcTimedRun` in [lib/Tlc.ps1](lib/Tlc.ps1) is shared by every timed launch.

- **Live output.** Both streams are teed to the terminal and the log as they arrive, decoded
  incrementally; nothing waits for the end.
- **Heartbeats** every `-ProgressSeconds`, even while TLC is silent: elapsed and remaining time,
  generated and distinct states, queue, depth, rate, the age of TLC's last progress line, the
  checkpoint state and its age, the search phase, and whether a stop was requested. A value not yet
  known is printed as `unknown` rather than omitted.
- **Deadline.** At the time limit, a run without checkpoints is stopped immediately; a run with
  checkpoints writes its stop marker and stops at the next completed checkpoint, so no work is lost.
- **Stop markers.** A file whose presence asks a run to stop at its next completed checkpoint; any
  external process may create it. A checkpoint completed after the marker's timestamp triggers the
  stop. The marker is removed when a run starts, and the stop is echoed to stdout so an outer tee
  records it.
- **Multi-run progress.** `New-TlcProgress` / `Write-TlcProgress` keep started, completed, active
  and queued counts and a rate for wrappers that run several children, and
  `Write-TlcChildProgress` forwards a child's progress lines with its label.

## Outcome classification

`Get-Outcome` reads a TLC log and returns one of: `PASS`; the name of the violated invariant or
property; `DEADLOCK`; `STOPPED` (a time-limited or marker stop, never a pass); `NO-OUTPUT`;
`OTHER`. `Get-DefinitionAt` maps a violated action property's source location back to its
definition name. `Get-DistinctStates` reads the final distinct-state count.

## Resumable runs

[run-tlc-resumable.ps1](run-tlc-resumable.ps1) runs one configuration so that it can survive
interruption.

- **Recovery manifest** `<config>.manifest.json`: a run identifier; the spec and configuration paths
  and the configuration's hash; a model fingerprint; the jar hash; the JDK major and version; the
  checkpoint interval; profile settings; the effective (generated) spec, configuration and module
  hashes; the state root; and one record per resume.
- **Model fingerprint** (`Get-ModelFingerprint`): SHA-256 over the spec directory's `.tla` and `.cfg`
  files, external modules, and the runner scripts themselves, by relative path and content.
- **Resume validation.** `-Resume` refuses, with exit 2, a changed spec or configuration path or
  content, model fingerprint, jar, JDK major, profile mode or settings, a missing or changed effective
  input, or a log whose run identifier does not match the manifest.
- **Checkpoint choice.** `-Resume` needs the latest checkpoint completed, with intact `queue.chkpt`
  and `settings.chkpt`, and refuses an interrupted one. `-AutoResume` takes the latest completed
  checkpoint, falls back past an interrupted attempt only when that attempt's directory is
  separate, and starts fresh when there is none.
- **Never deletes evidence it cannot verify.** Checkpoint files without a manifest, or with no
  completed checkpoint in the log, are preserved and reported (exit 2), not cleared.
- **Resume constraints.** Worker count and fingerprint index must match the checkpoint; heap,
  fingerprint memory and checkpoint interval may change. Each resume is appended to the manifest and
  keeps the run identifier and log.
- **Time limits and stop markers** as in [Timed runs](#timed-runs-heartbeats-and-stop-markers);
  `-CheckpointMinutes 0` disables checkpoints and, with them, marker stops.

## Profiling

- **Action split.** [gen-split-next.ps1](gen-split-next.ps1) rewrites a model's next-state relation
  into one named action per top-level disjunct, so TLC's coverage report names actions rather than
  source lines. It copies the model into `.scratch`, never editing the committed spec. (Specific to
  the `SharedPublication` model today.)
- **Instruments.** `-ProfileInstruments coverage|sampling|all`: TLC coverage every
  `-CoverageMinutes`, and a sampled-view invariant that records a state every `-ProfileEvery`
  distinct states, only for states the constraints admit.
- **Provenance stamp** `.scratch/tlc/profile/<config>/stamp.json`: run identifier, model
  fingerprint, jar, JDK, workers, heap, depth, instruments and intervals. A stamp is attributed to a
  log only when the run identifiers match, so a later non-profile run cannot inherit it.
- **Summary.** [tlc-profile-summary.ps1](tlc-profile-summary.ps1) reads a completed, stopped or
  still-running log and writes one progress row per depth, the latest complete coverage report and
  the samples, with the stamp's provenance.

## Sweeps

[run-tlc-all.ps1](run-tlc-all.ps1) runs every configuration of a spec, `<Name>.cfg` and
`<Name>-*.cfg`, and compares each with the outcome its header states.

- **Stated outcomes.** A header says `TLC must report <Name> violated`, `TLC must report a
  deadlock`, or `every invariant and property holds`. A mismatch fails the sweep, so a negative
  control that stops failing, or a witness whose state becomes unreachable, is caught. A
  configuration with no stated outcome is run and reported as unchecked.
- **Tiers** from a header line `\* Tier: milestone.` or `\* Tier: evidence.`, otherwise `item`.
  `-Tier sweep` (default) runs item and milestone and names the evidence configurations it skipped;
  `all`, `item`, `milestone` and `evidence` select directly. An item-tier configuration that runs a
  minute or more is reported as slow, so tags stay honest.
- **`-Filter`**: comma-separated wildcards on configuration names, one string so it survives any
  way `pwsh` is started. **`-List`** shows the selection without running.
- **`-Parallel N`**: N configurations at once, each with an equal share of processors and of three
  quarters of memory unless `-Workers` / `-HeapGB` say otherwise; progress lines are labelled per
  configuration.
- **`-FailFast`** stops at the first mismatch (not combinable with `-Parallel`).
- **`-Changed`** (see below) and **`-Profile`**.

## Selection by what changed

[lib/Impact.ps1](lib/Impact.ps1), used by the sweep and by probes.

- **Footprint** of a configuration: its `.cfg` text, the jar digest, the definitions it reaches from
  its roots (following references, including instance-qualified ones), and the declarations of the
  namespaces it reaches. Comments and strings do not count as references, and a comment edit does
  not change a definition's digest.
- **Records** of every run that came out as required, with a pass's distinct-state count, under
  `.scratch/tlc/record`. `-Changed` runs only configurations whose footprint differs from their
  record and says why each was selected (configuration, TLC, declaration, definition, no record,
  reachability). A run without `-Changed` ignores the record but reports a state count that differs
  from it.

## Mutation probes

[run-probes.ps1](run-probes.ps1) with [lib/Probes.ps1](lib/Probes.ps1).

- **Mutants are data**: `<spec dir>/probes/<Name>/*.psd1`, each mutant a `Name`, one or more `Base`
  configurations, `Kind` (`INVARIANTS` or `PROPERTIES`), an optional single `Property`, `Expect`
  (`violated`, or `passes` for an equivalence), constant `Overrides`, and an edit: `Old` / `New`,
  optionally scoped to a `Def`, or a list of `Edits`; `Module` names the module edited when the rule
  is checked through a harness that extends it.
- **Targeted configuration**: the base configuration with its checks replaced by the one property
  under test, constants overridden, deadlock checking off; unknown sections are errors.
- **Edits must match exactly once**; the contents of an `UNCHANGED` tuple are not compared, so a
  variable added to a frame does not stale a mutant. A mutant that no longer matches is **STALE**: it
  is reported before any TLC run, fails the run and is never skipped; `-Check` finds stale mutants
  without TLC.
- **Verdicts**: CAUGHT, EQUIVALENT, SURVIVED, UNEXPECTED, ERROR; a survivor fails the run.
- **`-Parallel`**, **`-Filter`**, **`-List`**, **`-Changed`** as in the sweep.

## Configuration conventions and generators

- **Generated configurations.** Each family of configurations is written from tables by a
  generator (`gen-coordination-cfgs.ps1` and its parts, `gen-acquisition-cfgs.ps1`,
  `gen-creation-cfgs.ps1`, `gen-pointer-publication-cfgs.ps1`,
  `gen-shared-publication-cfgs.ps1`, `gen-quotient-soundness.ps1`, `gen-doorbell-cfgs.ps1`). A
  table entry carries constants, the required outcome and the tier; the generator writes the header
  prose the sweep parses, `CONSTANTS`, `SPECIFICATION`, the checks and the deadlock setting,
  removes stale outputs, writes LF, and rewrites only changed files. The generators are model
  specific; the pattern is generic.
- **Audience tags.** [check-audience-tags.ps1](check-audience-tags.ps1) requires every checked
  invariant and property other than `Witness_*` to open with `\* Audience: client.` or
  `\* Audience: internal.`, and a client one to say what it `Shows through:`.
- **Header formatting.** [fmt-header.ps1](fmt-header.ps1) wraps a spec header comment at the box
  width.

## Timelines, replays and the trace corpus

- **Timeline replays.** [gen-timeline-replays.ps1](gen-timeline-replays.ps1) turns scenario tables
  (`timelines/<Spec>/<Timeline>.psd1`: base configuration, overrides, ordered steps of actions with
  stable ids, projected and omitted steps) into `Replay<Spec>.tla` and one witness configuration
  per timeline, validating ids and actions and removing outputs whose table is gone.
- **Counterexample tools.** [trace-summary.ps1](trace-summary.ps1) prints each state's action and
  the selected variables that changed; [trace-to-scenario.ps1](trace-to-scenario.ps1) drafts a
  scenario table from a counterexample.
- **Trace corpus.** [export-trace-corpus.ps1](export-trace-corpus.ps1) writes JSON traces for a Rust
  replay harness from timeline replays, seeded single-worker simulations (selected for action
  variety, then length), witnesses and named counterexamples. Each trace records its origin,
  constants, initial state and steps with action names, arguments and changed variables. Output is
  canonical JSON with LF, staged and published only when every selected export succeeds; a full run
  prunes stale files, a filtered one does not.

## Trace validation from Rust

[lock_trace_validation.rs](../crates/acadia/src/tests/lock_trace_validation.rs) checks traces recorded
by the implementation's tests against a model, from inside `cargo test`.

- **Toolchain.** `java` from `PATH` or `ACADIA_TLC_JAVA`; the jar from `ACADIA_TLC_JAR` or the pinned
  location, verified against [lib/tlc-toolchain.json](lib/tlc-toolchain.json). Missing TLC skips a
  check unless `ACADIA_REQUIRE_TLC=1`.
- **Generated configuration** per model: the trace file, the model's trace constants (derived from
  the trace for some models), `TraceSpec`, `TraceAccepted`, deadlock checking off.
- **Two searches.** A trace's depth is its event count plus one. A short trace is checked by
  breadth-first search and by depth-first iterative deepening on its prefix at once, and the two
  are reconciled; a long one by breadth-first search alone. Acceptance needs exit 0 and TLC's
  no-error line; rejection needs exit 10 with `TraceAccepted` false.
- **Artifacts** under `target/acadia-model-traces/<pid>-<n>`: the trace, configuration, states and
  log; a rejected trace keeps them and the error names their location.
- **Automatic traces.** [auto_trace.rs](../crates/acadia/src/mem/auto_trace.rs) samples in-memory
  filesystems to record durability traces and checks each when the filesystem is dropped:
  - `ACADIA_DURABILITY_SAMPLE` (percentage, `all`, `none`; default 1%) and
    `ACADIA_DURABILITY_SEED`, with deterministic selection by thread and ordinal;
  - `ACADIA_DURABILITY_JOBS` bounds concurrent TLC checks;
  - `ACADIA_DURABILITY_PROGRESS` publishes progress snapshots (unique temporary names, renamed into
    place under the stats lock);
  - `ACADIA_DURABILITY_EXPORT` writes long traces to a directory instead of checking them: trace,
    configuration and description, named by a digest of the trace with its recorder's name blanked.
- **Recorders** (`model_trace/`) write NDJSON. The durability recorder coalesces an append that
  directly follows a write or append of the same file into that event, verifying the result is the
  earlier content followed by the suffix
  ([DESIGN-NOTES.md](../crates/acadia/DESIGN-NOTES.md#an-append-extends-the-write-it-follows)).

## Full trace runs

[run-mr2-durability.ps1](run-mr2-durability.ps1) checks every trace a test suite records, over hours,
resumably ([DESIGN-NOTES.md](../crates/acadia/DESIGN-NOTES.md#the-full-durability-run-checks-long-traces-outside-the-tests),
[DESIGN-NOTES.md](../crates/acadia/DESIGN-NOTES.md#a-full-run-check-that-will-not-stop-is-killed)).

- **Preflight** (`-Check`): PowerShell 7, Git, cargo, JDK 25 vendor and version, jar digest, spec and
  runner present, settings valid, total heap within three quarters of host memory.
- **Collect**: `cargo test` with every trace selected and export on; short traces are checked in
  process, long ones exported. A passing collection is cached with its commit and dirty state, and a
  reuse from a different tree is warned about; `-Recollect` repeats it.
- **Validate**: longest first, `-Jobs` slots at a time, one TLC worker per trace, through the
  resumable runner. A family takes the free slots up to its member count, leaves one for a pending
  single trace when possible, and cannot block a smaller check that fits the remaining slots. A fresh
  family with at least eight members and depth 1,000 waits for two slots when the run has two or more.
- **Families** (`-FamilyMinShared`, 0 to disable): pending traces whose first events are the same
  history are merged by acadia's `acadia-trace-families` tool into one tree trace and checked as one
  job. Shorter traces may share three quarters of the shortest member (rounded up), with a minimum
  of 20 events, or the configured threshold if smaller; a group spanning more than twice its
  shortest member still needs the configured threshold. A checkpoint fixes a family's worker count
  ([DESIGN-NOTES.md](../crates/acadia/DESIGN-NOTES.md#traces-that-share-a-history-are-checked-as-one-tree)).
  Each member whose end the check prints is recorded in the ledger; the others are checked alone. A
  member a completed family missed but that passes alone is a merge defect, recorded and failing the
  run. The same pending members form the same family, which resumes from its checkpoint.
- **Ledger** keyed by trace digest and a model digest (jar plus every spec module): a trace passes
  once per model, and a model change checks everything again. Failures, timeouts and passes are
  separate records; `summary.json` lists failed, timed-out and pending traces.
- **Stop**: a `stop` file or `-TimeLimitMinutes` stops new checks and asks running ones to stop at
  their next checkpoint; any still running `-StopGraceMinutes` later is killed and resumes from its
  last checkpoint.
- **`-CheckTimeoutMinutes`**: a slow check is killed, recorded as a timeout (not a failure), and
  queued after the others next time.
- **`-RestartAfterMinutes`** (60; 0 disables, otherwise at least 30): a checkpointable check whose latest three
  five-minute rate samples stay below half of its earlier fifteen-to-thirty-minute window is stopped
  at the next checkpoint and requeued once per invocation. `-RestartRateFraction` and
  `-RestartSamples` (2 or 3) tune the comparison; a fresh process never inherits old rates.
- **Long traces** past TLC's 32,767-level checkpoint limit run without checkpoints.
- **`-Trace`** validates only named traces, by digest or unique prefix.
- **Progress** every `-ProgressSeconds`: passed, failed, timed out, active, queued, events checked,
  a rate counting only work done in this invocation, and each active check's depth.
- **Exit codes**: 0 all passed, 1 a test failed, a trace was rejected or could not be checked, or a
  merge defect, 2 preflight or selection, 3 stopped or timed out with work pending.

## Long benchmark workers

[run-m3e-projection.ps1](run-m3e-projection.ps1) runs one of a fixed set of projection benchmarks
(`-Worker a|b|c|d`) on a pinned, hashed fixture, with per-worker directories so workers on one
machine or several do not collide. It has a preflight (including Git identity and push access with
`-Push`), `-PrepareOnly`, `-Fresh` versus automatic resume, an eight-hour default time limit, a
`result.json` with timing, outcome, checkpoint and toolchain provenance, and `-Push` to commit only
that worker's results to a per-worker branch: the mechanism for running workers on several machines.

## Other provers

- **Apalache.** [run-apalache.ps1](run-apalache.ps1) runs a pinned v0.63.0 with JDK 25:
  `typecheck`, or `check` with a named invariant, `-Init`, `-Next` and `-Length`; `-HeapGB` invokes
  the jar directly because the bundled wrapper fixes the heap. Output under `.scratch/apalache/`;
  Apalache's exit code is propagated.
- **TLAPS.** [run-tlaps.ps1](run-tlaps.ps1) runs a pinned TLAPS build in WSL with `--strict`,
  verifies the build's commit, can install the verified asset with `-Install`, and selects a solver
  with `-Solver`. The pin is in [lib/tlaps-toolchain.json](lib/tlaps-toolchain.json).

## Self-tests

Each runner has a check script that pins its behaviour on small fixtures with known answers, run
when the runner changes:

- [check-run-tlc-depth.ps1](check-run-tlc-depth.ps1): depth bounds against closed-form counts,
  boundary states not deadlocks, invariants checked past the bound, liveness refused, timed stops,
  heartbeats, simulation, and profile provenance.
- [check-run-tlc-resumable.ps1](check-run-tlc-resumable.ps1): manifests and stamps, refusal on every
  changed input, marker stops at the next checkpoint, isolation between configurations, checkpoint
  selection after an interrupted attempt, and a compatible resume that keeps its identity.
- [check-run-tlc-all.ps1](check-run-tlc-all.ps1): that the sweep can fail; outcome parsing, filters,
  tiers, parallelism, `-Changed` selection and probe impact.
- [check-tlc-profile-summary.ps1](check-tlc-profile-summary.ps1),
  [check-tlc-profile-inputs.ps1](check-tlc-profile-inputs.ps1): summary parsing and stamp ownership.
- [check-gen-timeline-replays.ps1](check-gen-timeline-replays.ps1),
  [check-export-trace-corpus.ps1](check-export-trace-corpus.ps1),
  [check-run-tlaps.ps1](check-run-tlaps.ps1), [check-m3e-projection.ps1](check-m3e-projection.ps1).
- Rust unit tests for export naming, concurrent publication and sampling settings beside
  [auto_trace.rs](../crates/acadia/src/mem/auto_trace.rs).

## TLC behaviours the tools work around

These were each found by a failure, and each shapes a feature above. They are properties of TLC
1.8.0 as pinned.

- **Constants substituted by a definition** (`C <- Def`) are re-evaluated at every reference
  unless `aggressiveConstantCaching` is on; with it, the cached value is deep-normalized once.
- **Recursion runs on the Java stack**, many frames per TLA+ level, so a definition that recurses
  once per path, byte or event overflows the default stack on ordinary inputs. Hence `-Xss1g`, and
  model definitions written as closed forms or by halving.
- **A checkpoint is taken only between states.** A run computing one state's successors for hours
  cannot stop at a checkpoint; the only stop is a kill, losing everything since the last one.
- **A checkpoint caps behaviour length at 32,767 states.** TLC keeps a state's level as an `int` in
  memory but writes it as a 16-bit number, so the first checkpoint past that depth fails with
  `TLC_TRACE_TOO_LONG` (whose message says 65,536). A search that never checkpoints has no limit.
- **TLC's `-depth` bounds simulation only**, so breadth-first bounds are a generated constraint.
- **TLC checks invariants on successors a constraint discards**, so a bounded run still reports a
  violation one step past its bound.
- **A truncated graph passes liveness vacuously**, so bounded and simulated runs refuse it.
- **`EXTENDS` resolves against the spec's directory**, so runs start there.
- **`-cleanup` deletes the whole metadir**, so each configuration gets its own.
- **The trace-explorer spec is written beside the spec** unless `-noGenerateSpecTE`.
- **Stopping the shell does not stop TLC** on Windows: its `java` child keeps running. Supervisors
  kill the whole process tree.
- **Set membership enumerates the set.** `x \in {q \in S : P(q)}` builds the whole set; an
  existential is generate-and-test, never solved. This is a model-authoring hazard rather than a
  tool feature, but it is the commonest cause of a trace check that does not finish.
- **A step forks on every disjunction it evaluates.** Inside an action TLC treats `A \/ B` as two
  continuations of the rest of the step, beneath `\A` and whether or not either side is primed, so
  a quantified disjunction true on both sides for n elements repeats the rest of the step 2^n times.
  The same predicate as an invariant is evaluated once. A check that stalls at one state while its
  conjuncts evaluated as an invariant are fast is this
  ([DESIGN-NOTES.md](../crates/acadia/DESIGN-NOTES.md#a-step-never-forks-on-a-state-predicate)).
  Finding it took timestamps printed between the step's conjuncts (`PrintT(JavaTime)`); a Java
  stack sample could not name the operator. A service that diagnoses stalls would want both.

## Known limits and open problems

- **No way to interrupt a stuck state.** Stops and timeouts can only kill a check that never reaches
  a checkpoint. Per-state time accounting, or a way to report which action is being expanded, would
  turn "stuck" into a diagnosis.
- **Long traces cannot resume.** Past 32,767 levels there are no checkpoints. Splitting a trace into
  parts, each starting from the state the previous one ended in, would restore resumption; it needs
  the runner to save and reload TLC states between parts.
- **Stack use grows with the input** until model recursion is bounded; `-Xss1g` is a stopgap.
- **Three notions of model identity**: the resumable runner's fingerprint (spec directory, modules
  and runner scripts), the full run's model digest (jar and spec modules), and the impact footprint
  (reached definitions). A standalone tool should have one, with the others derived from it.
- **Two launchers.** PowerShell and Rust each build JVM arguments and configurations; they agree by
  convention and a shared pin file, not by sharing code.
- **Text parsing of TLC output.** Progress, checkpoints and outcomes are scraped from TLC's
  human-readable log.
- **Single host per run.** Work is spread across machines only by hand (projection workers pushing
  to branches); the full run's ledger is a directory that could be shared but is not coordinated.
- **Windows host only for TLC**; TLAPS runs in WSL.
- **PowerShell constraints**: `-File` cannot pass arrays, so lists are comma-separated strings, and
  variable names are case-insensitive, so a loop variable can silently alias a parameter of the same
  name.

## Coupling to this repository

Generic, and candidates to move as they are: the toolchain library, single, resumable and timed
runs, outcome classification, the sweep with stated outcomes and tiers, impact selection, mutation
probes, timeline replays, the trace corpus format, the Apalache and TLAPS runners, and the
self-tests.

Coupled to this repository, and needing a seam before they move:

- module discovery assumes specs live in `crates/*/spec`;
- profiling's action split reads the `SharedPublication` model;
- the configuration generators and their tables are per model;
- the Rust trace runner, its environment variables and its recorders are part of the `acadia`
  crate and its models;
- the full trace run and the projection workers name `acadia`'s specs, fixtures and test packages.

## Design considerations for the Rust toolset

An analysis of what the toolset named under **Direction** at the top should be built
around, drawn from what the tools above cost to learn. Most of that cost came from one gap: nothing
owned a run for its whole life. The shell, the script and the agent session each came and went, and
TLC outlived all of them.

**A service owns the runs.** A long-lived service holds the job queue, the ledger and the Java
processes; the console monitor and Copilot are thin clients that attach, detach and reattach. On
Windows each TLC is started inside a Job Object, so killing a job kills its whole process tree and
the death of a client never leaves a stray `java` behind. Durable state -- manifests, checkpoints,
the ledger, run records -- stays on disk, so a restarted service resumes its work rather than
losing it.

**TLC is read through a structured channel, not its log text.** TLC's `-tool` mode wraps every
message in delimited blocks with a message code; it is what the TLA+ Toolbox and the VS Code
extension parse. TLC also exposes statistics over JMX, and is believed to expose operations such as
checkpoint and stop there too, which is to be verified against the pinned 1.8.0. Either replaces
the regular-expression scraping in `Get-Outcome` and the heartbeat parser. A JMX stop would be a
better stop request than a marker file, though no stop reaches inside a single state's successor
computation.

**A stuck check is diagnosed, not just reported as silent.** The first full durability run lost a
night to checks that stalled at one state for hours, and their logs showed only silence. The
stall was found by evaluating the step's conjuncts as an invariant, which was fast, and then
running the step with timestamps between its conjuncts, which showed TLC re-entering the step
after one quantified disjunction. A Java stack sample (`jcmd <pid> Thread.print`, no native
debugger needed) fit that and a wrong explanation equally. The service can automate both probes
for a stalled job -- replay to the stalled state with the step's conjuncts as timed invariants,
then as a timed step -- so the report names the conjunct that forks or the operator that is slow.

**The safety rules become a library, not a convention.** Refusing an unverifiable checkpoint,
refusing a resume over changed inputs, a state directory per configuration, refusing liveness under
a depth bound, and never treating a stop as a pass are today enforced in PowerShell and pinned by
the `check-*.ps1` self-tests. They become one Rust library whose test suite carries those
self-tests over. The same crate then serves `acadia`'s Rust trace runner, which removes the second
launcher.

**One model identity.** The resumable runner's fingerprint, the full run's model digest and the
impact footprint are three answers to one question. The service computes the impact footprint once
and derives ledger keys and resume validation from it.

**The Copilot surface is a tool contract.** An MCP server, in the manner of cargo-mcp, offers
operations such as: submit a job, list jobs, a job's status (state, depth, rate, phase, age of the
last progress), tail its output, stop or kill it, its outcome, and the ledger. The design work is
in the outcome vocabulary: an agent must never be able to read stopped, timed out or could not
run as passed -- the confusion a supervisor's `failed` count, which mixed a rejected trace with one
that never started, invited. Results are structured fields rather than prose, and a status query
never blocks.

**The console monitor is the same API rendered live**, for example with ratatui: the queue, each
job's depth over time, slots in use, stop and kill controls, and a job's output on demand.

**Any client sees any job.** A run started from one client -- an engineer's terminal -- must be
visible to every other, including an agent asked how it is going. A run owned by a terminal is
invisible to the agent until someone thinks to ask, and its progress is read by scraping a log.

**Scheduling reacts to stalls.** A queue ordered once, longest first, let a block of traces stuck in
one state's successors hold every slot for an hour each while hundreds of short traces waited
behind them. The scheduler watches each job's depth: a job that makes no progress for a set time is
preempted and demoted behind jobs that are progressing, and the cost it showed is remembered for
the next ordering, so a known-slow class of traces stops monopolizing slots without a hand-tuned
timeout.

**Distribution comes later, behind a seam planned now.** With the ledger and the queue behind an
interface, a later coordinator can lease jobs to services on several machines, which is the
question of splitting a full trace run across systems.

**A queue in git lets machines share work without a server.** A git ref update is a
compare-and-swap: a push that is not a fast-forward is refused. A queue on its own orphan branch
(`tlc-queue`, sharing no history with source and ignored by CI) can therefore be claimed by pushing
a commit, with no coordinator.

- Layout: `items/<id>.json` (trace digest, the model commit to check it at, configuration,
  estimated cost), `claims/<id>.json` (worker, host, claimed at, lease expiry), and
  `results/<id>.json` (outcome and provenance). An item is pending with neither claim nor result,
  running with a live claim, and reclaimable when the lease has expired.
- To claim, a worker fetches, picks an unclaimed item, commits a claim and pushes; a refused push
  means another worker moved first, so it resets to the remote and picks again. Workers never
  merge: a merge can combine two claims that a fast-forward would refuse.
- A claim is a lease, renewed by pushing an updated claim every ten to twenty minutes; an expired
  claim may be taken by any worker. The result is one commit that adds the result and removes the
  claim.
- Checkpoints are gigabytes of binary and stay out of git, so a reclaimed item restarts unless its
  checkpoint is on storage both hosts reach. The original host gets first refusal on its own expired
  claim, and another host takes it only after a longer grace period.
- Items carry their inputs. Exported traces are not reproducible -- concurrent tests interleave
  differently on each run, so collecting again yields a different set -- so the queue holds each
  trace's content (text, which compresses well), not only its digest; a content-addressed store
  keyed by digest is the fallback for much larger corpora.
- Each item names the commit of the model it is checked at, and a worker checks that commit out,
  so two machines never validate one trace against different models.
- GitHub's push rate limits bound the design at scale; a few hundred items with periodic renewals
  is well within them, while tens of thousands would call for batched claims.

The projection workers' `-Push`, which commits each worker's results to its own branch, is the
precedent. A shared directory, where renaming a file into `claims\` is the atomic step, is the
simpler alternative for one network. The git queue, a directory queue and a local queue are
implementations of the one queue interface, chosen when the service starts.

**Decisions open for the first milestone:**

- whether the service is per user, sharing capacity across repositories, or per repository,
  keeping its state beside the work;
- whether the PowerShell tools are wrapped first or replaced outright. Running the new toolset as a
  duplicate path beside the PowerShell tools, and deciding to merge or delete when it is proven, is
  how this repository handles speculative work.
