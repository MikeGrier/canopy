---
description: 'The TLA+ / TLC toolchain and workflow: pinned JDK and tla2tools.jar, run-tlc and run-tlc-all, generated configurations, timelines, the trace corpus, tiers, probes and audience tags. Load for any spec, configuration, TLC run, corpus export or probe work.'
applyTo: '**/spec/**, **/*.tla, **/*.cfg, tools/run-tlc*.ps1, tools/run-apalache.ps1, tools/check-run-tlc-all.ps1, tools/run-probes.ps1, tools/export-trace-corpus.ps1, tools/gen-*.ps1, tools/gen-coordination-cfgs/**, tools/trace-*.ps1, tools/fmt-header.ps1, tools/check-audience-tags.ps1, tools/lib/**'
---

# TLA+ and TLC

## TLA+ / TLC

Protocol specs live in a crate's `spec/` directory as `<Name>.tla` with a sibling
`<Name>.cfg`. Why the repository has them, and how code is held to them, is the formal-model
decision in [crates/canopy/DESIGN-NOTES.md](../../crates/canopy/DESIGN-NOTES.md).

A spec that grows past the source-module size scale is a chain of modules, each `EXTENDS` the one
before it, split at the same fracture points and with the same provenance trail as source. A
chain's `<Name>.tla` is a facade that extends the last module, so configurations and the tools
below name it unchanged.

**Pinned toolchain** (Windows host):

- JDK: Microsoft Build of OpenJDK 25 -- `winget install -e --id Microsoft.OpenJDK.25`.
  Open a new terminal afterwards so `java` is on `PATH`. If Java must be named explicitly,
  discover it beneath the environment-selected Program Files directory:
  `$java = Get-ChildItem (Join-Path $env:ProgramFiles 'Microsoft\jdk-25*\bin\java.exe') |
  Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName`.
- `tla2tools.jar` **v1.8.0**, kept outside the repository at
  `%USERPROFILE%\.tla\1.8.0\tla2tools.jar`:

  ```powershell
  $dir = Join-Path $env:USERPROFILE '.tla\1.8.0'
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  Invoke-WebRequest -Uri 'https://github.com/tlaplus/tlaplus/releases/download/v1.8.0/tla2tools.jar' -OutFile (Join-Path $dir 'tla2tools.jar') -UseBasicParsing
  (Get-FileHash (Join-Path $dir 'tla2tools.jar') -Algorithm SHA256).Hash
  ```

  The SHA-256 must be
  `660e7b331afbf57249801377f8352d12d953c838bf94e1dedd6b4c42bc6766c8` (GitHub's published
  digest for the asset uploaded 2026-12-27, which reports
  `TLC2 Version 2026.12.27.014309 (rev: 52a6ba2)`). The `rolling` release published the same
  jar for this build. Upstream's release assets
  are mutable -- `v1.8.0` was a rolling pre-release until 2026-12-16 and `rolling` is replaced
  with every build -- so a digest mismatch on a fresh download means the asset moved, not that
  the download is corrupt. Re-pinning to a newer build is a deliberate change to this section and
  to [tools/lib/tlc-toolchain.json](../../tools/lib/tlc-toolchain.json), read by
  `Get-PinnedTlcToolchain` in [tools/lib/Tlc.ps1](../../tools/lib/Tlc.ps1), the
  [TLA+ sweep workflow](../workflows/tla-sweep.yml), the pair gate and Acadia's Rust trace
  validator, not a silent upgrade.

- Apalache **v0.63.0**, kept outside the repository at
  `%USERPROFILE%\.apalache\0.63.0\apalache-0.63.0\`:

  ```powershell
  $dir = Join-Path $env:USERPROFILE '.apalache\0.63.0'
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $zip = Join-Path $dir 'apalache-0.63.0.zip'
  Invoke-WebRequest -Uri 'https://github.com/apalache-mc/apalache/releases/download/v0.63.0/apalache-0.63.0.zip' -OutFile $zip -UseBasicParsing
  (Get-FileHash $zip -Algorithm SHA256).Hash
  Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force
  ```

  The zip SHA-256 must be
  `5dcd53dfe118fa5b1433ae74c6b350937c88a01aa2aa4c4cc0f052fe4c63e21d` (the official
  v0.63.0 release digest). Run it with the same pinned JDK 25 as TLC. Changing either the pinned
  version or digest is a deliberate toolchain change, never a silent upgrade.

- TLAPS **1.6.0-pre**, commit `b02ff33`, is installed in WSL Ubuntu at
  `$HOME/.local/lib/tlaps/1.6.0-pre/tlapm/bin/tlapm`. The Linux x86_64 asset is
  `tlapm-1.6.0-pre-x86_64-linux-gnu.tar.gz`; its SHA-256 is
  `ad8a2d44cc23f606ec7503448390fa0a26fbfa7a5c4d32c85fa71d78af2d01e8`.
  The release tag is rolling, so pin both the asset digest and the `--version` commit.
  [tools/run-tlaps.ps1](../../tools/run-tlaps.ps1) verifies the commit, runs with `--strict`,
  and can install or restore the verified asset with `-Install`. Its pin is in
  [tools/lib/tlaps-toolchain.json](../../tools/lib/tlaps-toolchain.json). The optional WSL
  `cvc5` backend is Ubuntu package `1.3.2-1build1`; select it with `-Solver cvc5`.

  Traps in this TLAPS version, each of which costs a confusing failure:

  - The SMT backend mistranslates the escaped string literal `"\n"`, so any obligation that
    mentions it fails as a backend error. Name it through a definition kept opaque
    (`NL == "\n"` in [RecordLogRecursionTheorems.tla](../../crates/acadia/spec/RecordLogRecursionTheorems.tla))
    and prove the few facts about the literal itself with Zenon.
  - With `SequenceTheorems` and the induction modules (`NaturalsInduction`, `WellFoundedInduction`)
    both in scope, `FiniteNatInductiveDef` cannot be applied: its conclusion operator is renamed in
    the obligation. Prove recursion lemmas in a module that does not extend `SequenceTheorems`, and
    extend that module where they are used.
  - A hidden definition carries no type for SMT. A step that does arithmetic on one must cite the
    fact that types it (`m \in Nat`), or even `x <= y => ~(x > y)` fails.
  - SMT rarely finds an instantiation for a lemma whose bound variables occur only in equalities
    (`Len(a) = m`); state such lemmas over the terms themselves (`Len(a)`), or instantiate with Zenon.
  - No backend supports a set comprehension over two bound variables, `{e : x \in S, y \in T}`.
    Write it as `UNION {{e : x \in S} : y \in T}`, which is the same set.
  - SMT cannot show that the brace literals `"{"` and `"}"` are strings, though it tells them apart
    from other literals; such facts come from an assumption, cited through Zenon.
  - An instantiated module's operators keep the instance prefix when expanded: `Walk` under
    `Vfs == INSTANCE VfsDurability` uses `Vfs!Cardinality`, which must be equated with `Cardinality`
    (Zenon, `DEF Vfs!Cardinality, Cardinality`) before facts about the latter apply.
  - Only named assumptions can be cited; name any assumption a proof needs.
  - Two instances of one module with identical substitutions are unrelated to the provers: `Vfs!X`
    and `VA!X` are equal only after both are expanded down to shared terms (`DEF Vfs!X, VA!X, ...`).
  - A theorem of an instantiated module holds only under that instance's assumptions, and TLAPS
    makes the user prove them: cite a theorem stating them in the instance's own names (`VA!...`)
    beside every `VA!` theorem, or the step fails with the theorem listed but unusable.

**Run a spec** with [tools/run-tlc.ps1](../../tools/run-tlc.ps1):

```powershell
pwsh tools/run-tlc.ps1 -Spec crates/canopy/spec/<Name>.tla
pwsh tools/run-tlc.ps1 -Spec crates/canopy/spec/<Name>.tla -Depth 20
```

It uses the sibling `.cfg` (or `-Config`), writes TLC's output to `.scratch/tlc/<name>.out`
and its state files under `.scratch/tlc/states`, suppresses TLC's generated trace-explorer
spec so nothing is written beside the spec, and exits with TLC's code: `0` when every
invariant and property holds, non-zero otherwise (`12` for a safety violation). A spec check
is therefore a gate like `cargo test`.
Every TLC launch takes its JVM arguments from `Get-TlcJvmArguments` in
[tools/lib/Tlc.ps1](../../tools/lib/Tlc.ps1) (the Rust trace validator passes the same arguments).
They set TLC's `aggressiveConstantCaching`: without it TLC re-evaluates a definition substituted
for a constant (`C <- Def`) at every reference, which rebuilt a trace model's tables over
thousands of paths on every lookup. They also give TLC a 1 GiB thread stack reservation (`-Xss1g`), address space that is committed only as the stack grows: TLC
evaluates recursion on the Java stack, and the durability contract's crash outcomes recurse once
per path, which overflows the default stack on a crash over a few dozen paths. A new tool that
starts `java ... tlc2.TLC` uses them too.
When running TLC, sweeps or probes from Copilot, keep the live output visible: tee stdout/stderr
to the log and do not pipe it through `Select-Object -Last` or another buffering filter. A
wrapper reports each configuration or probe as it starts and finishes, and forwards TLC progress
with its configuration label. Report completed, active and queued work when known, and a rate
when it can be measured; if a runner does not expose a queue, say `queued=unknown`.
[tools/run-tlc-resumable.ps1](../../tools/run-tlc-resumable.ps1) isolates fresh runs under
`.scratch/tlc/states/<config-name>/<run>`; TLC's `-cleanup` can therefore delete only that
configuration's own state. Resume reads the exact checkpoint named in that run's log.
`-AutoResume` selects the latest completed checkpoint with surviving queue/settings files, falling
back past an interrupted attempt only when its directory is separate; with no checkpoint it starts fresh. Checkpoint data without a
manifest or completed log is preserved and reported rather than silently deleted. The resumable
runner also accepts `-TimeLimitMinutes` and `-ProgressSeconds` for live timed runs. At the limit
it writes `-StopMarker` (default `<output>.stop-at-checkpoint`), waits for the next completed
checkpoint, then stops; it deletes the marker at start. An external caller may create it to request
the same stop. With checkpoints disabled, the time limit remains immediate.
`-Depth N` stops the breadth-first search at TLC's depth N -- behaviours of at most N states, the
initial state counting as depth 1 -- and reports the distinct states within it. TLC's own `-depth`
bounds only simulation, so the bound is a state constraint on `TLCGet("level")`, conjoined with the
configuration's own in a module generated under `.scratch/tlc/depth/`; the specification and its
configuration are untouched, and the states at the bound are not deadlocks. TLC checks invariants
and action properties on every successor it generates, including those the bound discards, so a
violation one step past N is reported too. A bounded pass says it is not a closure, and a
configuration that checks a liveness property is refused (exit 2): a truncated graph decides
nothing about one, and TLC passes it. [tools/check-run-tlc-depth.ps1](../../tools/check-run-tlc-depth.ps1)
checks all of this on a toy spec whose counts are known in closed form, and is run when `run-tlc.ps1`
changes.

A fixed-depth comparison is weak where the bound admits nearly the whole closure, and biased for a
reduction that reorders or fuses steps, which moves states deeper as well as removing them; compare
closures where they are affordable.

For defect hunting rather than validation, `-TimeLimitMinutes M` stops TLC after M minutes (a
fraction is allowed). A breadth-first run stopped there has checked every state shallower than the
depth it reached and reports the shallowest violation within it; with no violation it exits 3 and
`Get-Outcome` reads its log as `STOPPED`, never as a pass. `-Simulate` runs TLC's random simulation
instead -- walks of at most `-Depth` states, from `-Seed` when given -- which reaches far deeper than
a breadth-first run and proves nothing; it requires a time limit and refuses `-Profile` and
liveness. A time-limited run tees its output live to the terminal and the log; it does not wait
until the end to show progress. It emits a heartbeat every 15 seconds (`-ProgressSeconds` changes
it), including elapsed and remaining time, and the latest TLC state counts, queue, depth and rate
when available; unavailable values are `unknown`. The stop marker is emitted to stdout as well as
the log so an outer tee records it.
Breadth-first search finds shallow defects that simulation can miss for half an hour, and
simulation reaches depths breadth-first never will, so a hunt runs both.

Stopping the shell that runs `run-tlc.ps1` does not stop TLC: its `java` process keeps running, and
an unbounded run left that way saturates the host (it has starved WSL until its VM could not start).
Bound a run with `-TimeLimitMinutes` rather than stopping it, and if one must be stopped, find its
`java` process by the configuration on its command line and stop that process by id.

`-Profile` runs a publication configuration through the generated action-split relation. The
runner passes the `SharedPublication.tla` beside the requested spec to the generator, so an
alternate model directory supplies both the executed model and the fingerprint. It adds
TLC coverage and an always-true sampled-view invariant; `-ProfileInstruments coverage|sampling|all`
selects one instrument, `-CoverageMinutes N` sets the coverage interval, and `-ProfileEvery K`
sets the sample interval. The splitter reads `SharedPublication.tla` beside the requested spec
and copies that model's sibling modules. Each fresh run records an identifier in its log; a profile
stamp records the same identifier, model fingerprint, TLC and JDK, and settings under
`.scratch/tlc/profile/<config>/stamp.json`. Resumes retain that identifier.
[tools/tlc-profile-summary.ps1](../../tools/tlc-profile-summary.ps1) extracts the stamp, one
progress row per depth, the latest complete action-coverage report and the samples from a
completed, stopped or still-running log; `-OutputPath tlc-results/profiles/<config>.md` writes the
summary to be committed, and the samples stay under `.scratch/`. The adjacent stamp is preferred;
pass `-StampPath` when copying a log elsewhere. A stamp without the log's identifier is ignored
and reported: a non-profile rerun cannot attribute an earlier run's provenance to its log. Older
unmarked logs can still be summarized without a stamp. Completion duration is copied as TLC prints
it, including multiword times. Run
[tools/check-tlc-profile-summary.ps1](../../tools/check-tlc-profile-summary.ps1) for its parser
regressions, [tools/check-tlc-profile-inputs.ps1](../../tools/check-tlc-profile-inputs.ps1) for
alternate model and stamp regressions, and
[tools/check-run-tlc-resumable.ps1](../../tools/check-run-tlc-resumable.ps1) for checkpoint and
sampling behavior.

**Typecheck or bounded-model-check a spec** with
[tools/run-apalache.ps1](../../tools/run-apalache.ps1):

```powershell
pwsh tools/run-apalache.ps1 -Spec crates/canopy/spec/<Name>.tla -Command typecheck
pwsh tools/run-apalache.ps1 -Spec crates/canopy/spec/<Name>.tla -Command check -Init Init -Next Next -Invariant Inv -Length 10
```

It requires JDK 25, runs the pinned `apalache-mc.bat`, and writes Apalache's output and run
directories beneath `.scratch/apalache/`. The command propagates Apalache's exit code: a
typecheck, parse, configuration or invariant failure is non-zero (`12` for an invariant
violation), while a held check exits `0`. A check must name its invariant explicitly. `-HeapGB`
invokes the distribution jar with that heap directly because the bundled batch wrapper otherwise
forces a 4 GB maximum.

The second-process publication reduction has two checked drivers:
[tools/check-second-process-commutation.ps1](../../tools/check-second-process-commutation.ps1)
runs the decomposed Apalache obligation and its external-order and endpoint mutations, and
[tools/check-second-process-reduction.ps1](../../tools/check-second-process-reduction.ps1)
runs the reduced TLC relation against every selected `SharedPublicationCheck` configuration and
measures the reduction on `FaultFree-TwoWriters-Transactions`, generating explicit original and
reduced inputs from the same two-writer scenario, which budgets storage faults at zero and disables
publication failures, so it has no fault budget for it to wait out: at
`-MeasurementDepth` (20 by default), or as closures with `-MeasurementDepth 0`. The exact
reduction leaves observable storage-fault and double-fault scenarios unreduced, including after
a budgeted fault has been spent; fault-free configurations retain the ordering reduction.

The complete quotient theorem gate is
[tools/check-quotient-obligations.ps1](../../tools/check-quotient-obligations.ps1). It checks
recovery-request budget over-approximation, runs induction, renaming and irrelevance, and requires
every M13 mutation to fail. The pair tool remains the bounded reduced/raw outcome oracle and a
counterexample-confirmation tool; configurations marked `Pair closure: proof-covered` do not need
multi-day positive raw closures.

The quotient induction gate uses
[tools/check-quotient-inductive.ps1](../../tools/check-quotient-inductive.ps1). By default it
checks initiation and arbitrary consecution in the maximum-dimension Apalache skeleton and
requires its generation-leading control to fail. The TLA+ sweep installs Apalache and runs the
complete quotient obligations gate, which includes induction, renaming and irrelevance; the
Apalache-only skeletons are excluded from TLC discovery because their unbounded arithmetic is not
a TLC closure. `-FullModel` additionally attempts the exact
90-variable publication predicates, and is intentionally opt-in because their inlining exceeds
24 GB on the current host.

The quotient renaming gate uses
[tools/check-quotient-renaming.ps1](../../tools/check-quotient-renaming.ps1). It checks the
coordination, publication, recovery and transaction action families under version, even-count and
transaction-cell renaming; requires the literal version/count mutations to fail; and then runs the
item-tier `QuotientSoundness` configurations as the exact full-model state/step oracle.

The quotient irrelevance gate uses
[tools/check-quotient-irrelevance.ps1](../../tools/check-quotient-irrelevance.ps1). It checks
every unreferenced, stale, forgotten, cached, intent, readiness and intervention distinction
against every action family, requires the fence and waiting-request-intent controls to fail, and
then runs the item-tier `QuotientSoundness` configurations for the exact full-model oracle.

**Run every configuration of a spec** with
[tools/run-tlc-all.ps1](../../tools/run-tlc-all.ps1):

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/canopy/spec/<Name>.tla
pwsh tools/run-tlc-all.ps1 -Spec crates/canopy/spec/<Name>.tla -Filter '*Witness*'
pwsh tools/run-tlc-all.ps1 -Spec crates/canopy/spec/<Name>.tla -Filter '*Cumulative*,<Name>-Txn' -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/canopy/spec/<Name>.tla -Tier item
pwsh tools/run-tlc-all.ps1 -Spec crates/canopy/spec/<Name>.tla -Tier evidence -Parallel 6
```

A `-Filter` list is one comma-separated string, so that it arrives whole however `pwsh` is started.
`-Parallel N` runs N configurations at once, each with an equal share of the processors and of
three quarters of memory (`-Workers` and `-HeapGB` override them); TLC's liveness check uses about
one thread per branch, so liveness configurations side by side use cores a single run leaves idle.

A spec's configurations are its sibling `<Name>.cfg` and `<Name>-*.cfg` files. Each states the
outcome it requires in its header comment -- `TLC must report <Name> violated` for a negative
control or a witness, `TLC must report a deadlock` for a negative control for a wait that never
ends, or `every invariant and property holds` -- and the tool runs each one and compares. It
exits non-zero when any outcome differs, so a negative control that stops failing, or a witness
whose state becomes unreachable, is caught instead of passing. A configuration whose header
states no outcome is listed as unchecked. Write the header so it can be read: a new
configuration of a spec this tool covers states its outcome in one of those three forms.

**Configurations are generated.** Every `Coordination*.cfg` is written by
[tools/gen-coordination-cfgs.ps1](../../tools/gen-coordination-cfgs.ps1), every `Acquisition*.cfg` by
[tools/gen-acquisition-cfgs.ps1](../../tools/gen-acquisition-cfgs.ps1), every `Creation*.cfg` by
[tools/gen-creation-cfgs.ps1](../../tools/gen-creation-cfgs.ps1), every `PointerPublication*.cfg` by
[tools/gen-pointer-publication-cfgs.ps1](../../tools/gen-pointer-publication-cfgs.ps1), every
`SharedPublication*.cfg` by
[tools/gen-shared-publication-cfgs.ps1](../../tools/gen-shared-publication-cfgs.ps1), every
`QuotientSoundness*.cfg`, and the generated `QuotientSoundnessPair.tla`, by
[tools/gen-quotient-soundness.ps1](../../tools/gen-quotient-soundness.ps1) and every
`Doorbell*.cfg` by [tools/gen-doorbell-cfgs.ps1](../../tools/gen-doorbell-cfgs.ps1), from tables --
the parts under `tools/gen-coordination-cfgs/` for Coordination -- that carry each configuration's
constants, its required outcome and its tier. Change a configuration by changing its table and
regenerating, never the generated file; regenerating changes no file when the tables have not. A new
configuration is a new table entry.

**Timelines are replayed.** Each timeline in a design note has a scenario table under
`crates/canopy/spec/timelines/<Spec>/`, and
[tools/gen-timeline-replays.ps1](../../tools/gen-timeline-replays.ps1) writes from them
`Replay<Spec>.tla` and one `Replay<Spec>-<Timeline>.cfg` each, witnesses that the sweep runs as
`-Spec crates/canopy/spec/Replay<Spec>.tla`. A new timeline gets a table in the same change;
[tools/trace-to-scenario.ps1](../../tools/trace-to-scenario.ps1) drafts one from the counterexample
it was read from.

**Traces are exported.** [tools/export-trace-corpus.ps1](../../tools/export-trace-corpus.ps1) writes
the trace corpus for the Rust replay harness, `crates/canopy/tests/traces/`, from TLC: every
timeline's replay, random walks of the configurations [corpus.psd1](../../crates/canopy/spec/corpus.psd1)
lists, and the counterexamples it names. The model-first branch contains the exporter and manifest,
not the generated corpus or Rust harness; the implementation stream owns their delivery and replay.
Re-run the exporter when the spec, scenario tables or corpus table change. A successful whole run
removes stale outputs; a failed run preserves prior evidence. `-Filter '<Spec>/<name>'` exports a
part. A full run takes several minutes, so start it in a terminal of its own and run nothing else
there until it ends.

[tools/check-run-tlc-all.ps1](../../tools/check-run-tlc-all.ps1) checks that the sweep can fail, and
is run when the sweep tool changes. [tools/trace-summary.ps1](../../tools/trace-summary.ps1) prints a
counterexample as each state's action and the variables that changed in it, and
[tools/fmt-header.ps1](../../tools/fmt-header.ps1) formats a spec's header comment at the box width.

**Tiers.** A configuration whose header carries the line `\* Tier: milestone.` is slow enough
that the sweep keeps it out of the work-item loop; every other configuration is in the `item`
tier, apart from the `evidence` tier below. `-Tier item` runs the item tier, `-Tier milestone`
the milestone tier, and the default sweep runs both. `-List` shows what a filter and tier select
without running anything, and a sweep reports any item-tier configuration that ran slowly, so the
tags stay honest.

A configuration whose header carries `\* Tier: evidence.` takes a quarter of an hour to hours --
the liveness checks under strong fairness are the case -- and establishes a finding recorded in a
design note rather than guarding a rule. The default sweep, the milestone boundary's included,
leaves it out and names it as not run. It is run with `-Tier evidence` (and a `-Filter`) only when
a change touches what its finding rests on, which the table that tags it says; a work item whose
change does names those configurations in its `Verify:` line with `-Tier evidence`. `-Tier all`
runs every tier.

**Do not start a multi-hour or multi-day exhaustive TLC closure without approval.** Before
launching one, state the exact decision or finding the result will establish, estimate its cost from
smaller bounds or prior runs, identify which upcoming model changes could invalidate it, and show why
bounded reference runs, controls, witnesses, reduction proofs, or deterministic simulation cannot
answer the question. Obtain the engineer's explicit approval for the cost; while a work stream is
still changing the reached model, a multi-day positive closure is an exception rather than the
normal gate. Reserve it for a frozen milestone, release candidate, or other durable evidence point.
If a run's queue and reachable depth keep growing beyond the estimate, stop and reassess rather than
letting calendar time substitute for a decision to continue.

**Counters are normalized by a view; budgets bound faults.** When a spec models a counter the
implementation keeps unbounded -- a modification count, a generation, a content version -- check it
through a `VIEW` that keeps only the relations the protocol reads (equality, order, parity,
successor, current-or-stale against a saved value), and keeps a value nothing can name again only
as present or absent. Do not bound a counter's history with a budget to make TLC stop. A budget
constant bounds the operations or faults the checks are scoped to; say which in the configuration's
header. The decision and its measurements are in
[DESIGN-NOTES.md](../../crates/canopy/DESIGN-NOTES.md) "Views normalize counters; budgets bound faults".

**A step never forks on a state predicate.** TLC evaluates `A \/ B` inside a step as a choice
between two continuations of the rest of the step -- beneath `\A` too, and whether or not either
side is primed -- so a quantified disjunction whose sides both hold on n elements runs the rest of
the step 2^n times. In anything an action reaches, write a guard as `A => B` and a case split as
`IF`; keep `\/` for choices between genuinely different successors. A predicate primed as a whole,
such as `ContractMatches'`, is evaluated as a value and does not fork. A step that stalls while the
same conjuncts evaluated as an invariant are fast is this.
The decision is in [DESIGN-NOTES.md](../../crates/acadia/DESIGN-NOTES.md#a-step-never-forks-on-a-state-predicate).
Two related costs: `x \in {y \in S : P(y)}` builds the whole set to test one element, so a per-element
test is written as `P(x)`; and an existential is evaluated by generating each element and testing
it, never by solving for the witness.
A third: TLC evaluates an operator argument lazily and re-evaluates one that mentions a primed
variable at every use, so an operator that tests each of many elements against a primed aggregate
(`Keep(data, Nodes(live'))`) recomputes the aggregate per element; bind it once as the argument of
a one-element function, `[u \in {used} |-> ...][used]`, where it is a value
([DESIGN-NOTES.md](../../crates/acadia/DESIGN-NOTES.md#a-primed-aggregate-is-bound-as-a-value)).

**Cadence: guardrails, not a lawyer for every adjustment.** A work item that changes a spec ends
with a `Verify:` line naming the `-Filter` patterns of the configurations that show it -- its
controls and witnesses, and the mains it touches -- and is checked by running exactly those with
`-FailFast`. The full sweep belongs to the milestone boundary, and an hour there is welcome once
the PR has merged; a mismatch it finds is ordinary realignment, not a failure of the item. A
change to a definition every configuration shares may justify a broader run sooner (`-Tier
item`); say why it was run. While a model's rules are being authored such changes are frequent
and the cost is accepted, but a broad run is never the standard cadence.

**Selection by what changed.** `run-tlc-all.ps1 -Changed` and `run-probes.ps1 -Changed` run only
the configurations and probes whose outcome can have changed since each last came out as it
should: a configuration is selected when its `.cfg`, the TLC jar, a declaration it reaches or a
definition it reaches changed, and `-List` says which. Every run that comes out as required is
recorded, with a pass's distinct-state count, in git-ignored state under `.scratch/tlc/record`; a
run without `-Changed` ignores the record, and a count that differs from it is reported. An edit
to `Init`, `vars` or an action reaches nearly every configuration, so `-Changed` narrows the run
only once edits are local to a property, a witness or a scenario; `-Changed -FailFast` can then
stand in for a hand-written `Verify:` filter.

**Probes.** A probe is a mutation test of a model: in a scratch copy of the spec one rule is
broken, and the property written for that rule must fail. A mutant that survives shows a check
that cannot fail. Probes are written and run at the milestone boundary, never per work item or
per build, and before the boundary's sweep, because a survivor can change a scenario and so the
configurations the sweep runs. Choose them from the milestone's diff: a mutant for each rule it
adds or changes, and the existing mutants whose targets, or the definitions those depend on, it
changes. A full probe run belongs with the full sweep.

The mutants of a spec are data: `<spec dir>/probes/<Name>/*.psd1`, one file per subject, each
mutant a name, a base configuration, the one property that must fail and an `Old`/`New` text
edit. [tools/run-probes.ps1](../../tools/run-probes.ps1) runs them, `-Parallel` at a time, and its
header describes every field. A rule stated in one module but checked only by a harness that extends
it is probed under the harness, with `Module` naming the module the edit is in:

```powershell
pwsh tools/run-probes.ps1 -Spec crates/canopy/spec/<Name>.tla -Check
pwsh tools/run-probes.ps1 -Spec crates/canopy/spec/<Name>.tla -Filter 'terminate-*,*upgrade*' -Parallel 6
```

`Old` must occur exactly once -- in the body of the mutant's `Def` when it names one -- and an
UNCHANGED tuple's contents are not compared, so a variable added to a frame leaves a mutant as it
was. A mutant whose text no longer matches is STALE: it is reported before any TLC run, it fails
the run, and it is never skipped. `-Check` finds the stale ones without running TLC, and
re-expressing them against the current text, or retiring them on purpose, is the first step of the
boundary's probe work: it is what a rule having changed costs, not a defect in the milestone. A
repaired mutant is trusted only once it has run and come out as recorded.

**Audience tags.** Every invariant and property a configuration checks, other than the `Witness_`
ones, opens its header comment with `\* Audience: client.` or `\* Audience: internal.`; a client
one states the guarantee in a user's words and the outcome it `Shows through:`. The rule for which
is in [crates/canopy/DESIGN-NOTES.md](../../crates/canopy/DESIGN-NOTES.md) "Who a property is for", and
[tools/check-audience-tags.ps1](../../tools/check-audience-tags.ps1) `-Spec <spec.tla>` fails a spec
in which a property has none, so a work item that adds a property tags it and runs the check.

A configuration cannot state a sequence, so a spec that needs per-process data names it with a
string constant that selects a table in the spec itself (`Scenario` in `Coordination.tla`).
TLC also refuses to compare values of different kinds, so a "no process" sentinel for a set of
numbered processes is a number, not a string.

WSL has no JDK installed, so TLC runs on the Windows host only.

**Narrow TLC filters include the separator.** Use `*-PublicationUnits`, not
`*PublicationUnits`: the latter can also match a default spec named
`SharedPublicationUnits` and start its exhaustive reference run. Use `-List` before
a new filter whose suffix can also match the spec name.

**Stopping a terminal may leave TLC descendants running.** Inspect the `java.exe`
and `pwsh.exe` command lines with `Get-CimInstance Win32_Process`. Stop only launcher
trees whose spec/configuration paths identify the superseded run; on Windows,
`taskkill /PID <verified-launcher-pid> /T /F` stops that launcher and its Java children.
Never stop every Java process by name. Verify those descendants ended before starting
replacement checks, and never count an interrupted log as a pass.
