---
description: 'Running cargo through the cargo-mcp tools, the pinned 1.98 toolchain, cross-compiling, and running tests on Linux through WSL. Load for any Rust build, test, clippy, fmt or toolchain work.'
applyTo: '**/*.rs, **/Cargo.toml, **/Cargo.lock, **/rust-toolchain.toml, **/.cargo/**, tools/cargo-wsl*'
---

# Rust: cargo and the toolchain

## Cargo commands — use cargo-mcp tools, never the terminal

Always use the `cargo_*` MCP tools instead of running `cargo` commands in a terminal.
This applies even inside a larger workflow — do not switch to the terminal for cargo
just because a previous step used the terminal.

**Always set `working_dir` to the workspace root** (the absolute path of the
repository root, which holds the workspace `Cargo.toml`). Every
cargo-running tool accepts a `working_dir` parameter. If you omit it, the call
defaults to the cargo-mcp server's own working directory (typically the user's
home folder), which is almost never this project — the call then fails to find a
`Cargo.toml`/toolchain, or operates on the wrong manifest. Pass the absolute path
of the workspace root on every call. The server rejects a `working_dir` from which
no `Cargo.toml` can be found by walking upward, returning an actionable error
instead of running in the wrong place.

| MCP tool | Replaces |
|---|---|
| `cargo_metadata` | `cargo metadata` |
| `cargo_check` | `cargo check` |
| `cargo_build` | `cargo build` |
| `cargo_test` | `cargo test` |
| `cargo_clippy` | `cargo clippy` |
| `cargo_fmt_check` | `cargo fmt --check` |
| `cargo_fmt` | `cargo fmt` |
| `cargo_tree` | `cargo tree` |
| `cargo_doc` | `cargo doc` |
| `cargo_clean` | `cargo clean` |
| `cargo_update` | `cargo update` |
| `cargo_fix` | `cargo fix` |
| `cargo_add` | `cargo add` |
| `cargo_remove` | `cargo remove` |
| `cargo_publish` | `cargo publish` |
| `cargo_nextest_run` | `cargo nextest run` (requires cargo-nextest) |
| `cargo_nextest_list` | `cargo nextest list` (requires cargo-nextest) |
| `cargo_setup` | *(no terminal equivalent)* |
| `cargo_diagnostic` | *(no terminal equivalent)* |

### Boolean arguments

Boolean flags (`all_targets`, `release`, `workspace`, `lib`, `tests`,
`all_features`, `no_default_features`, `locked`, `offline`, …) expect a JSON
boolean (`true`/`false`). The server also accepts loose forms (`"true"`,
`"1"`, `"yes"`, `"on"` and their negatives, case-insensitive, plus the
integers `0`/`1`), but prefer the native boolean. The same coercion applies
to nested boolean fields such as `cargo_test`'s `test_filter.include_ignored`.

An unrecognised value (e.g. `"maybe"`, an object, an integer other than
`0`/`1`) is treated as `false` and the server emits a `warning` MCP
notification naming the field. **If a flag you expected (`--all-targets`,
`--release`, …) is missing from the echoed `x-cargo-mcp-invocation` argv,
look for that warning — you almost certainly sent the boolean in an
unrecognised shape.**

### Test selection — which knobs belong to which tool

`cargo_test` and `cargo_nextest_run` have **separate, non-interchangeable**
selection parameters. The server **rejects unknown arguments** with an
actionable error (including a "did you mean" hint), so a mismatched knob fails
fast instead of silently running the entire suite.

- **`cargo_test` only:** `test_name` (substring, or `exact: true`),
  `test_filter` (`{ "pattern": "<regex>", "include_ignored": <bool> }`),
  `per_test_timeout_secs` (only meaningful with `test_filter`), and
  `doc: true` (doctests — nextest cannot run these).
- **`cargo_nextest_run` only:** `filter` (substring over test names) and
  `filter_expr` (the nextest `-E '<expr>'` filterset DSL).

For a workspace with many tests across many binaries, a full run can exceed any
reasonable wall-clock cap. Narrow it with the correct tool's filter, or run
intentionally unbounded with `timeout_secs: 0`.

### cargo_test — phases & timeouts

Every `cargo_test` and `cargo_nextest_run` call runs in **two independently
timed phases**: a **build** phase (`cargo test --no-run`) followed by a **test
execution** phase. `timeout_secs` applies to each phase on its own clock, so build
time is never counted against the execution budget. A `TimeoutError` names the
phase that fired ("... during the build phase" vs "... during the test execution
phase"), so a slow compile is distinguishable from a hung test.

**Doctests are the exception.** Cargo rejects `cargo test --doc --no-run`, so
`doc: true` runs as a single phase on one clock (labelled `doc test` in a
`TimeoutError`). `no_run`, `test_filter`, and `bisect` are all rejected together
with `doc: true`.

**`timeout_secs` — hard overall wall-clock cap**, the same meaning in every mode,
applied to each phase independently.
- Unfiltered runs: server default from `cargo-mcp.test.timeoutSecs` (**30 s** via
  the VS Code extension; none otherwise).
- Filter mode (`test_filter` set): **no default** — omit to let a long matched
  run complete; pass a value to cap it.
- Pass `timeout_secs: 0` to disable for this call regardless of the server
  default.

**`test_timeout_secs` — execution-phase-only override (unfiltered mode).**
Overrides the execution phase's budget while `timeout_secs` still governs the
build. Rejected together with `doc: true`, `test_filter`, or `bisect` (each has its
own timeout model).
- If `timeout_secs` is omitted, the build phase is left **unbounded** — useful on
  a cold cache or a crate with a known-slow build.
- If `timeout_secs` is also set, `test_timeout_secs` is clamped to it: it can only
  tighten the execution budget, never loosen it.
- `test_timeout_secs: 0` is the same as leaving it unset.

**`per_test_timeout_secs` — per-test budget (filter mode only).** Ignored when
`test_filter` is not set; its clock arms on cargo's `build-finished` record, so a
slow build never trips it. Its semantics depend on the
`cargo-mcp.test.perTestExecution` setting:
- **Batched mode** (default): an idle watchdog. The clock resets on every
  `test … ok|FAILED|ignored` line, so a long suite of fast tests is fine but a
  single hung test (which stops emitting output) trips it; the offending binary's
  cargo process is killed and the orchestrator moves on. The hung test is not
  named — the last `x-cargo-mcp-test-output` line before the gap is the closest
  indicator.
- **Per-test mode** (`perTestExecution` on): a simple wall-clock cap per
  invocation. Each test runs in its own cargo process, so the timed-out test is
  named unambiguously in the `x-cargo-mcp-invocation` `argv` (`--exact <name>`).

Default is the server setting; when that is absent or `0`, filter mode still
applies a hard-coded **30 s** fallback so hung-test protection is always on. Pass
`per_test_timeout_secs: 0` to fully disable for a call.

Raise (or `0`) any of these knobs for runs you know are slow (long integration
suites, a single test that sleeps/polls); lower one when sanity-checking a fix and
you want fast feedback if a change spun into an infinite loop.

### cargo_test — per-test execution mode

When the `cargo-mcp.test.perTestExecution` VS Code setting is enabled, each
matched test in `test_filter` mode runs as its own `cargo test -- --exact <name>`
invocation (one cargo process per test). Benefits: the hung/timed-out test is
named unambiguously (in the invocation `argv`), `per_test_timeout_secs` becomes a
plain wall-clock cap rather than an idle watchdog, and tests run serially so there
is no ambiguity about which test was executing. Cost: one cargo launch per matched
test (~200–500 ms each) — fine for targeted re-runs, but use batched mode for
broad filter runs.

### Per-call environment variables (`env`)

Every `cargo_*` tool that spawns cargo accepts an optional `env` object that
sets or unsets environment variables on the cargo subprocess for that one
call. Keys are env var names; values are a string (set) or `null` (unset).
The map layers on top of cargo-mcp's defaults (`CARGO_TERM_COLOR`,
`NO_COLOR`, `RUSTC`), so a caller-supplied value wins.

Use this — never a terminal — to apply a one-shot debug knob such as
`RUSTFLAGS`, `RUST_LOG`, `RUST_BACKTRACE`, `RUSTC_BOOTSTRAP`, or a
compiler-internal dump such as a crate-specific `*_DUMP_*` variable:

```json
{ "env": { "RUST_LOG": "canopy=debug", "RUST_BACKTRACE": "1" } }
```

Do **not** use `env` for permanent/project-wide config (put that in
`Cargo.toml`, `.cargo/config.toml`, or `rust-toolchain.toml`) or for
secrets (the block is visible via OS process inspection and may be captured by
future logging).

### Redirecting full output to a file (`output_path`)

`cargo_check`, `cargo_build`, `cargo_test`, `cargo_clippy`, and `cargo_doc`
accept an optional `output_path`: a relative path (under the working
directory; no `..`; parent must already exist) that receives the **complete**
NDJSON output. When set, the tool result is a compact SUMMARY (invocation
header, an `x-cargo-mcp-output-file` pointer, all `level: error` messages,
`build-finished`, stderr, status trailer, and — for `cargo_test` — libtest
summary/failure markers); warnings, passing-test lines, artifact records, and
captured `println!` replays are dropped from the summary but preserved in the
file.

Use `output_path` when the full transcript would bloat context (long
`cargo_test` runs, large workspaces) instead of piping to a temp file. Per
the scratch-directory rule below, target `.scratch/` (e.g.
`".scratch/test-run.ndjson"`). Read the summary first; if `exit_code` is
non-zero or failure markers appear, open the file for the full transcript.

### Hang / slow-test bisection (`bisect`)

`cargo_test` and `cargo_nextest_run` accept an optional `bisect` object that
switches the call into a bisection engine for **finding which test hangs or runs
long**. It builds once, enumerates every test, then runs groups of tests under a
short kill-deadline (always single-threaded). Any group that times out (hangs) or
exceeds the slow threshold is recursively subdivided until the culprit test(s)
are isolated. It works identically on both tools (it runs the compiled libtest
binaries directly).

Only `group_timeout_secs` is required:

```json
{ "bisect": { "group_timeout_secs": 10 } }
```

Knobs (all optional except `group_timeout_secs`):

- `group_timeout_secs` (REQUIRED) — per-group kill-deadline in seconds; a group
  that exceeds it is treated as hung.
- `slow_threshold_secs` — must be < `group_timeout_secs`; a group that finishes
  but takes longer than this is `slow` and gets subdivided. Omit to detect hangs
  only.
- `split_factor` (default 2) — sub-groups per subdivision (binary search).
- `split_percent` — alternative to `split_factor`: yields ceil(100/p) sub-groups
  (mutually exclusive with `split_factor`).
- `min_group_size` (default 1) — stop subdividing at this size and report the
  members as culprits.
- `initial_group_size` / `initial_groups` — shape the first-level groups
  (mutually exclusive); default is one group of all tests.
- `max_rounds` (default 32) — cap on subdivision depth.
- `pattern` — RE2 regex; only matching `module::path::test_name` tests
  participate. `include_ignored` — also bisect `#[ignore]` tests.

The result is an NDJSON stream of `x-cargo-mcp-bisect-config`,
`x-cargo-mcp-bisect-group`, `x-cargo-mcp-bisect-culprit`, and
`x-cargo-mcp-bisect-summary` records; `output_path` is honoured (full body to
file, compact summary inline). The call is an error when any culprit is found.

### Reading cargo_test output

`cargo_test` returns a strict NDJSON stream. Parse it line-by-line; every
non-blank line is a JSON object. The `reason` field identifies the record type:

| `reason` | Content | Key fields |
|---|---|---|
| `x-cargo-mcp-invocation` | Effective command and working dir (first line) | `argv`, `cwd` |
| `compiler-message` | Compilation error or warning | `message` (rustc diagnostic) |
| `build-finished` | Build phase outcome | `success` (bool) |
| `x-cargo-mcp-test-output` | One line of libtest harness output or captured `println!` | `text` |
| `x-cargo-mcp-stderr` | `eprintln!` and other test stderr (when non-empty) | `text` |
| *(last line)* | Exit status | `status` (`"success"` or `"error"`), `exit_code` (on error) |

`println!` inside tests is captured by libtest and replayed as
`x-cargo-mcp-test-output` lines only when the test fails (standard libtest
behaviour). `eprintln!` bypasses libtest capture and always appears in
`x-cargo-mcp-stderr`.

### Optional: cargo-nextest

`cargo-nextest` is available, but this workspace has no `.config/nextest.toml`, so
`cargo_test` remains the canonical test tool. Prefer `cargo_nextest_run` when the
user asks for nextest or a run benefits from per-test process isolation, built-in
retries, or filterset expressions. `cargo_test` is the **only** way to run
doctests (nextest does not run them). `cargo_nextest_list` enumerates tests as
structured JSON when you need discovery without execution.

## Rust toolchain: `rustup`, pinned to `1.98`

This workspace pins its Rust toolchain via `rust-toolchain.toml` (`channel = "1.98"`),
installed and managed through ordinary `rustup`. No internal distribution, no
multiplexer, and no special `PATH` handling is needed: `rustup toolchain list`, `rustup
show`, and `rustup target add <triple>` all operate on it directly, the same as any other
toolchain `rustup` manages.

### Cross-compiling

```powershell
$env:CARGO_INCREMENTAL = '0'
cargo check -p <crate> --all-targets --target x86_64-unknown-linux-gnu
```

`CARGO_INCREMENTAL=0` avoids `error finalizing incremental compilation session
directory ... Access is denied. (os error 5)` on cross-target builds (a Windows
file-locking issue, unrelated to which toolchain manager is in use).

### Running tests on Linux via WSL

There is a WSL2 Ubuntu distribution with a native `cargo`/`rustc` and `gcc`, which is how
Linux-only paths get **executed** rather than merely cross-checked.

Use the cargo MCP tools for these runs too. On the Windows host, install the opt-in Rustup
bridge with [setup-cargo-wsl.ps1](../../tools/setup-cargo-wsl.ps1):

```powershell
pwsh -NoProfile -File tools/setup-cargo-wsl.ps1
```

Then select its toolchain on `cargo_test` (or another cargo-running MCP tool):

```json
{"working_dir":"Q:/github/canopy","toolchain":"canopy-wsl","package":"canopy-lock-holder","offline":true,"timeout_secs":300}
```

The bridge leaves the project's pinned toolchain unchanged. It uses WSL's login environment,
unsets the Windows `RUSTC` and the bridge's `RUSTUP_TOOLCHAIN`, and lets the repository choose its
Linux compiler. Its source is [cargo-wsl.rs](../../tools/cargo-wsl.rs); its own unit tests run via
`cargo_test` with `working_dir` at the repository root and
`manifest_path: ".scratch/cargo-wsl-tests/Cargo.toml"`, which setup generates. Do not add this
scratch package to the workspace. `CANOPY_WSL_DISTRO` selects the distribution (default `Ubuntu`),
and `CANOPY_WSL_TARGET_DIR` selects its Linux artifact directory (default `/tmp/canopy-linux`).
`CANOPY_WSL_ROOT` optionally selects an absolute Linux-native checkout instead of translating the
Windows working directory; omit it to keep the existing mounted-workspace path. Set it through
the cargo tool's per-call `env`, keep `working_dir` at the Windows workspace root, and set
`CANOPY_WSL_TARGET_DIR` beneath the native checkout when native source and artifacts are required.
The native checkout must contain the intended source revision before the call; the bridge does
not copy changes for the caller. Benchmark data belongs beneath that checkout's `.scratch/` too.
For a narrowed WSL test call use `test_name`, not `test_filter` or `bisect`: modes that enumerate
or execute compiled test binaries on the Windows host cannot run Linux executables.

- WSL's own `rustup` must have the `1.98` toolchain installed to resolve
  `rust-toolchain.toml` (`rustup toolchain install 1.98` there if it is missing).
- `CARGO_HOME` pointed at the Windows cargo home plus `--offline` reuses the already
  populated registry cache instead of downloading every dependency again inside WSL.
- A separate `CARGO_TARGET_DIR` keeps the Linux build from clobbering the Windows one
  (and `/tmp` is far faster than `/mnt`).

A cross-*check* proves a platform's code compiles. It proves nothing about behavior --
anything whose value is what the OS does at runtime (locking, process death, signals)
must actually run here.

Every crate in this workspace builds and runs under WSL. That is how the POSIX `flock` path
of `acadia`'s exclusive lock, and the `canopy-lock-holder` cross-process lock tests, are
exercised on a real Linux kernel.

### Restoring a file after a revert-probe must bump its mtime

A revert-probe (deliberately neuter the implementation, confirm the tests fail, restore)
is only sound if the restore actually causes a rebuild. On Windows, `Copy-Item` **preserves
the source's `LastWriteTime`**, so restoring from a `.orig` backup written *before* the
probe leaves the file looking **older than the artifacts built from the probed source**.
Cargo then considers the crate up to date and silently reuses the **probe's** binary.

The failure is nasty because it looks like a real regression: the next `cargo test` run
reports exactly the tests the probe was designed to break, against a working tree that is
provably correct. This cost a confusing round trip while implementing `EI-2`.

It only bites when nothing else touches that file between the restore and the next build --
if the next step edits the same file, the mtime bump hides the problem, which is why it can
go unnoticed for several probes in a row.

After restoring, touch the file:

```powershell
Copy-Item "$f.orig" $f -Force
(Get-Item $f).LastWriteTime = Get-Date
```

Writing the original text back with `tpu_write_file` (or any normal edit) is equally safe,
since that sets a current timestamp. The hazard is specific to timestamp-preserving copies.

### `cargo clean --target` is not narrow

`cargo clean --target <triple>` removed the **entire** `target/` tree in this workspace
(78,044 files, 32.8 GiB), not just that target's subdirectory. Expect a full cold rebuild
afterwards, and prefer deleting the specific subdirectory if that is what you meant.

