---
description: 'Conventions for writing and editing source code -- comments, module size and splitting with a provenance trail, atomics, named constants -- and the testing standards. Load whenever code or tests are written or changed, in any language.'
applyTo: '**/*.rs, **/*.ps1, **/*.psm1, **/*.psd1, **/*.py, **/*.tla, **/*.ts, **/*.js'
---

# Code and tests

## Coding conventions

### Comments describe the code as it is, never how it got there

A code comment is written for a reader in the distant future who has this file at its current
revision and possibly nothing else -- no repository history, no review thread, no memory of
what the code used to be. **The history of a change belongs in the commit message; the comment
explains the present.** A comment that narrates the change ("now checks X", "no longer
syncs", "previously this deleted first", "fixed to ...", "added to handle the case where")
makes that reader reconstruct a past state they never saw in order to understand the one in
front of them, which is drag on their mental model, not help.

**Comment what a reader cannot get by glancing at the code:**

- an invariant the code relies on or maintains, and who else depends on it;
- an ordering or durability requirement whose violation is silent (why this fsync comes before
  that rename);
- a constraint that lives far away -- in another module, another process, the OS, a file
  format -- that the reader would otherwise have to go and find;
- why a non-obvious algorithm or data structure was chosen over the obvious one, when the
  obvious one is wrong or too costly here;
- the design decision behind it, cited by id (`D41`) beside prose that already says the point.

**Do not comment what the code already says** (restating the next line), and **never** what
changed, what was wrong before, which review or work item prompted it, or what the code
"no longer" or "now" does.

**Actionable check -- apply it to every comment you write or edit, before finishing:**

1. Read the comment as someone who has only this file at HEAD. Does it mention a previous state,
   a change, a fix, or an event (a review, a bug report, a work item)? Words like *now*,
   *no longer*, *previously*, *used to*, *instead of the old*, *was changed*, *fixed*, *added*
   are the usual tells. If so, rewrite it to state the present fact and its reason, or delete it.
2. Would the reader lose something real if the comment were deleted? If not, delete it.
3. Is it one short line? If it needs more, it must be because the unobvious thing is genuinely
   that large -- an invariant with several parts, a hazard with a non-local cause. A long
   comment explaining a small change is a commit message in the wrong place.

When you edit code that already carries a change-narrating comment, rewrite that comment to the
present tense as part of the edit; do not leave it, and do not add a second comment beside it.
The principle is recorded in [DESIGN-NOTES.md](../../DESIGN-NOTES.md) "Code comments are for the
reader at HEAD".

### Source module size — measured in bytes, split at fracture points

Line counts are a poor proxy for module complexity, and an arbitrary line cap is a poor
design criterion. Judge a source file instead by its **size in bytes on disk**, on a
power-of-two scale. The scale applies to a **single source file**, not to a directory or a
crate. Crossing a threshold does not mandate a split; it raises the *pressure* to find a
fracture point, and that pressure compounds at every subsequent threshold.

**The scale is a smoke alarm, not a blueprint.** It decides *whether to go looking*; it never
decides *where to cut* or *how many parts to make* — that comes entirely from the fracture
points the file already has. A file may sit two thresholds up and still be right to leave
whole, and a file below every threshold may still be worth splitting when it obviously wants
to be two things. Never reach for the byte count to justify a cut.

| Size on disk | Name | Default posture |
|---|---|---|
| < 32 KiB | normal | No action. |
| >= 32 KiB | **large** | Look for a fracture point the next time you materially edit the file. Split if a clean one exists; leaving it whole is fine if none does. |
| >= 64 KiB | **extra large** (XL) | The default answer flips: **split**, unless you can name what makes the module indivisible. |
| >= 128 KiB | **XXL** | Split, or record a decision in the nearest DESIGN-NOTES.md naming the specific property that makes this module irreducible. |
| >= 256 KiB | **XXXL** | As XXL, and the file is a standing defect: queue the split as a CHECKLIST.md item rather than deferring it again. |

The scale continues by powers of two — each doubling adds one "extra" (32 KiB * 2^n = n
"extra"s) — and each step raises the bar for the justification that lets the file stay whole.

Rules:

- **Measure, do not estimate.** Use `tpu_stat_file` (`size`) or `tpu_count_file`; never infer
  size from a line count or from how large the file "feels".
- **Check at the moment you add.** Whenever you materially add to a source file, check whether
  the addition pushes it across a threshold. That is the moment to decide — not a later audit
  that nobody is scheduled to perform.
- **Split at fracture points, never at byte budgets.** A fracture point is a subset of the
  module with its own coherent responsibility and a narrow interface to the rest. If there is
  no fracture point, do not cut. **Never** split a module by relocating its trailing N bytes
  into a new file: a mechanical cut yields two modules that are each individually
  incomprehensible, which is strictly worse than one large coherent module.
- **A split is a refactor and lands on its own commit.** The module's public surface does not
  change, behavior does not change, and no other work rides along. Every split must also carry
  the provenance trail described below. This is the one deliberate exception to committing
  only at milestone boundaries: before splitting, `git stash push --include-untracked` the
  in-flight milestone work, make the split commit on a clean tree, then `git stash pop`.
- **A split must not subvert layering.** See PLATFORM INTEGRITY above: if the only available
  fracture point would collapse or re-route a layer boundary, raise it with the engineer
  instead of taking it.
- **Some modules are legitimately irreducible** — a single exhaustive dispatch, a data table,
  a state machine whose states only make sense together. Say exactly that in the DESIGN-NOTES
  decision when such a module crosses XXL. **Generated code is exempt at every threshold.**
- **Test modules split more readily, not less.** They sit on the same scale, and their fracture
  points (by feature area, by scenario) are usually obvious — a large `tests.rs` should almost
  always become a `tests/` directory of focused siblings. For an **integration** test there is
  a layout trap: a test crate root resolves `mod x;` against the directory that *contains* it
  (`tests/`), not against a directory named after itself, so `tests/<name>/<part>.rs` is
  unreachable from `tests/<name>.rs` and parts placed in `tests/` would each be compiled as
  their own test target. `git mv tests/<name>.rs tests/<name>/main.rs` first — cargo
  auto-discovers that layout and the target keeps its name — then the parts resolve normally.
- **Prefer facade-preserving splits.** Promote `src/foo.rs` into `src/foo.rs` plus
  `src/foo/<part>.rs` (Rust 2018 style — no `mod.rs`), keeping `foo` as the facade that
  re-exports the parts, so every existing `use` path keeps working. A glob re-export
  (`pub use self::<part>::*;`) preserves both the paths and the public surface without naming
  each item, and it also puts the parts' public types back in scope for the facade's own code.
- **Watch the facade: if it is still the largest part, you split the periphery, not the module.**
  Shared items accumulate in the parent, so a split can report success against the byte scale
  while leaving the real mass exactly where it was. When the facade remains the biggest file in
  its own family, say so plainly rather than counting the split as done: that residue *is* the
  module. Either find the fracture inside it, or record what makes it irreducible.

#### Before you cut: check the privacy graph

Coherent responsibility is what makes a fracture point *worth* taking; **reachability** is what
makes it *possible*. In Rust that is decided by item visibility, and the shape is asymmetric:

- a child module **can** see its ancestors' private items;
- a parent **cannot** see its children's private items;
- siblings **cannot** see each other's private items.

So before cutting, list every **private** item defined in the candidate subset, and every
private item the subset references, then check the direction of each reference:

- defined in the subset, referenced only inside it — moves cleanly;
- defined in the parent, referenced by the subset — fine, no action;
- defined in the subset, referenced by the parent or by another part — **the cut is not viable
  as drawn**: that item belongs in the parent.

The reference that is easiest to miss, and the most expensive, is a private *type* named in a
parent-owned struct's field, because it drags its whole cluster back with it. In `canopy`'s
store, `Store` holds a private `Genesis`, whose impl reads `GenesisConfig`'s private fields,
which read `StoreId`'s — so all three types had to stay with `Store` even though the `init` /
`open` paths moved out cleanly. The same applies to private *methods*: a `fn` on the shared
type that two parts both call must live in the parent, not in whichever part happened to
define it first.

When a private item turns out to be shared, **move it to the parent — never widen it to
`pub(super)` to make the cut work.** Widening is a visibility change, which a pure relocation
forbids (see below); and "this item moved to the parent" is the honest signal that it is
shared, where a widened item silently stays in a module that no longer owns it.

Running this check with grep before cutting costs a minute. Discovering it from `E0624` /
`E0425` afterwards costs a full reset-and-retry of the split, and it has already cost three of
them on one file.

### Splitting a module — the mandatory provenance trail

Git has **no model of file identity**. It stores whole-tree snapshots and *infers* renames
and copies at query time by content similarity; nothing about a split is recorded in the
commit. A split is a **copy**, not a rename (the source file survives), so `git log --follow`
and GitLens's file history silently dead-end at the split commit and every line in the
extracted file appears to have been authored by whoever performed the split. To stop that,
three layers of trail are **mandatory** on every split, and all three land in the split
commit itself:

1. **Pure relocation** — so git's copy-detection heuristics can recover the lines.
2. **Commit trailers** — the only durable, machine-readable, non-heuristic record.
3. **A provenance header** in each extracted file — the human-visible pointer.

**1. Pure relocation.** The split commit moves bytes and does nothing else: no reflow, no
rename of any item, no visibility change, no behavior change, no unrelated work. Preserve
each moved block's **indentation level** so `cargo fmt` is a no-op on it (if `fmt` reflows
moved code, the cut was not clean — reconsider the fracture point). Keep `use`/import fixups
to the literal minimum needed to compile: **every line you touch is a line that loses its
provenance**.

**2. Commit trailers.** The split commit's message ends with a trailer block: one
`Split-Source:` line naming the file the content came from, and one `Split-Into:` line per
extracted file, all paths repository-relative. The block must be the **final paragraph**,
preceded by a blank line, containing **only** `Key: value` lines — a stray prose line inside
it makes git refuse to parse any of it.

**3. Provenance header.** Each extracted file carries, immediately after the copyright line,
a single comment naming its immediate source and the **pre-split commit** (that is `HEAD`
before you commit, so it is knowable while you author):

```rust
// Copyright (c) Michael Grier.
// Split from store.rs at ffffeeee.
```

The facade file needs no header — its `mod` declarations are the forward pointer. When a file
that was itself split is split again, the header names only its immediate source; the chain
is walked one hop at a time.

#### Procedure — command-line git (PowerShell)

1. Start from a clean tree (stash in-flight milestone work first, see above); the split is
   its own commit.
   - A module whose uncommitted text is the text to split has nothing to stash: commit it
     whole first, limited to its path (`git add -- <file>`), and name that commit in the headers.
     A file that only needs a wiring line, and has other uncommitted edits, goes into the split
     commit as its committed text plus that line (`git hash-object -w`, then
     `git update-index --cacheinfo`), so no other work rides along.
2. Capture the pre-split commit for the header:
   `git --no-pager rev-parse --short HEAD`
3. **Move the bytes by copy-then-delete, never by retyping.** `tpu_copy_file` the whole source
   file onto each new part, then issue **one** `tpu_edit_file` per part that deletes everything
   that part does not keep. All positions in a `tpu_edit_file` call reference the *original*
   file and are applied without interfering, so a single call carries every `delete` range plus
   the `insert` of the part's header. Then do the same to the source file itself, deleting the
   complement of what the facade keeps. This is what makes byte-identical relocation practical:
   re-emitting the text through the model reflows it, and blame then attributes the whole file
   to the split.
   - Include one adjacent blank line in each deleted range, or `rustfmt` collapses the doubled
     blank afterwards and adds noise to the diff.
   - When methods move out of an `impl` block, give each part its own `impl Type {` / `}`
     wrapper — two new lines — so the moved methods keep their original indentation and
     `cargo fmt` stays a no-op on them.
   - Derive the ranges from doc-comment starts, not from the `fn` / `struct` line, so each
     item's doc block travels with it.
4. Add the provenance header to each extracted file; wire the facade's `mod` / re-exports.
5. Run the Rust pre-commit gate (`cargo_fmt`, then `cargo_clippy --all-targets`) and the
   in-scope tests. `cargo fmt` should produce no diff inside the moved blocks.
6. Write the message to a scratch file with `tpu_write_file`, which overwrites, so that a message
   left there by an earlier commit is never the one committed (multi-line messages must never go
   through `-m`):

   ```
   Split store.rs: extract recovery and scrub

   Pure relocation, no behavior change. store.rs had reached 71 KiB (XL);
   recovery and scrub each carry their own responsibility behind a narrow
   interface.

   Split-Source: crates/canopy/src/store.rs
   Split-Into: crates/canopy/src/store/recover.rs
   Split-Into: crates/canopy/src/store/scrub.rs
   ```

   then `git add -A` the source, the new files, and the facade, and
   `git commit -F .scratch/split-commit.txt`.
7. **Verify the trailers parsed** — this must echo every extracted path; empty output means
   the block is malformed:
   `git --no-pager log -1 --format="%(trailers:key=Split-Into,valueonly)"`
8. **Verify blame traces through the split** — count the extracted file's lines still
   attributed to the split commit; expect only the provenance header and whatever you had to
   edit to compile:

   ```powershell
   $split = git --no-pager rev-parse --short HEAD
   git --no-pager blame -w -C1 -C1 -- crates/canopy/src/store/recover.rs |
     Select-String "^$split" | Measure-Object | Select-Object -ExpandProperty Count
   ```

   **Both parts of `-C1 -C1` matter, and they mean different things.** *Repeating* `-C`
   widens the search: a single `-C` only inspects files modified in the same commit, while
   **twice** makes blame inspect the other files in *the commit that created this file*,
   which is exactly the split case. The *numeric* argument is the detection threshold --
   the minimum run of alphanumeric characters a moved block must contain before blame will
   attribute it -- and it defaults to **40**, which is far too coarse for real source: code
   is full of short lines (`}`, `);`, `.expect("...")`) and whole extracted modules silently
   fail to trace at the default. Measured on a 16-way split of a large `tests.rs` in the repository these instructions came from:
   at the default threshold only 6 of 16 files traced at all, while `-C1 -C1` recovered
   **5,267 of 5,669 moved lines (93%)**.

   Expect a small residue attributed to the split: the provenance header, anything you had
   to edit to compile, and some short boilerplate lines that fall below matching confidence.
   If instead *most* of the file is attributed to the split, the relocation was not pure --
   fix it and `git commit --amend -F .scratch/split-commit.txt` (the commit has not been
   pushed yet).

#### Procedure — VS Code with GitLens

Same three layers; only the mechanics differ.

- **Authoring the message with trailers:** in the Source Control input box, `Enter` inserts a
  newline and `Ctrl+Enter` commits — so type the subject, a blank line, the body, a blank
  line, then the `Split-Source:` / `Split-Into:` lines. (The scratch-file + `git commit -F`
  route above is equally acceptable and is required if you are driving git from the terminal.)
- **Confirming the trailers:** open the GitLens **Commit Graph** or **Commit Details** view
  and check the trailer lines appear verbatim at the end of the message body.
- **Blame that traces through the split:** GitLens does **not** pass `-C` by default. The
  repository does not check in VS Code settings, so set
  `gitlens.advanced.blame.customArguments` to `["-w", "-C1", "-C1"]` in your user or
  workspace settings; with that in place, *GitLens: Toggle File
  Blame* on an extracted file attributes the moved lines to their original commits and authors
  rather than to the split. If you see the split commit on every line, either the setting is
  not active or the relocation was not pure. (See step 8 above for why the threshold must be
  `-C1` and not a bare `-C`.)
- **File history:** GitLens's file history follows renames only, so it will still stop at the
  split — that is expected and is why the trailer exists. Read `Split-Source` off the split
  commit and open the history of that path to continue.
- Note that **GitHub's web blame does not apply `-C`** and will always show the split commit
  as the origin. Local blame and GitLens (configured as above) are the tools of record.

#### One-time repository setup

```powershell
git config --local diff.renames copies
git config --local alias.blame-split "blame -w -C1 -C1"
```

The alias gives `git blame-split -- <file>` as shorthand for the verification in step 8.

### Atomics use acquire and release, never `SeqCst`

Write lock-free code with `Acquire` loads, `Release` stores and `AcqRel` read-modify-writes, and
design the protocol so that those are enough. Never use `Ordering::SeqCst` or `fence(SeqCst)`, and
never mix them with acquire/release operations on the same data.

- **Cost.** A `SeqCst` fence or access is a full barrier on every architecture that matters, and
  dear on arm64 in particular, where acquire/release maps onto `ldar`/`ldapr`/`stlr` and costs far
  less.
- **Mixing is not sound in practice.** The instructions code generators emit for `SeqCst` fences and
  accesses and for acquire/release primitives are not guaranteed to order with one another in the
  store buffers on arm64, so a protocol that relies on a `SeqCst` fence beside acquire/release
  accesses is relying on more than either model promises.
- **When a protocol seems to need `SeqCst`, change the protocol.** The store-buffer shape -- each
  side stores one location and then loads another -- is the usual reason, and the remedy is to make
  the two sides meet on one location with read-modify-writes, which are totally ordered on that
  location, so `AcqRel` is enough. `canopy::ring::Doorbell` is the worked example: its clear is a
  swap, not a store ([DESIGN-NOTES.md](../../crates/canopy/DESIGN-NOTES.md) "The doorbell's orderings,
  checked by loom").

### No manifest numeric constants in source code

Never write bare integer or byte literals as discriminants or protocol tags inline in logic code.
Instead, use **either** a named `#[repr(u8)]` enum **or** a `mod` of typed `const` values, and use
those named identifiers everywhere — in match arms, `vec![]` pushes, assertions, and doc tables.
Both approaches are acceptable; consistency within a single file or module is what matters.

**Bad:**
```rust
v.push(4u8);   // what is 4?
vec![255u8]    // magic
assert_eq!(key, vec![0u8]);
```

**Good (enum approach):**
```rust
#[repr(u8)]
enum ValueKeyTag { DbNull = 0, Text = 4, Err = 255, ... }

v.push(ValueKeyTag::Text as u8);
vec![ValueKeyTag::Err as u8]
assert_eq!(key, vec![ValueKeyTag::DbNull as u8]);
```

**Good (const approach):**
```rust
mod tags {
    pub const DBNULL: u8 = 0;
    pub const TEXT:   u8 = 4;
    pub const ERR:    u8 = 255;
}

v.push(tags::TEXT);
vec![tags::ERR]
assert_eq!(key, vec![tags::DBNULL]);
```

This rule applies to all binary encoding schemes, wire protocols, file format tags, sort-key type
bytes, and any other place where a numeric value carries identity meaning. The enum or const module
is defined in the same file or module as the logic that uses it, and its doc comment must note that
changing any value is a breaking change.

## Quality

When providing testing, always provide extensive testing to test at least 10 normal cases, as well as all identifiable edge cases, unless the
computation required to test the edge cases would be excessive on a modern system. The unit tests for a submodule should be able to complete
in under one second of elapsed time on an AMD Ryzen R7 processor running at 1.5ghz with 16gb of memory.

If there are tests which seem vital that would take longer, put an item in a CHECKLIST.md file with special importance for the user to
decide on whether to include them or not.

In any case, if the test is vital it must be authored and be run as part of the integration tests rather than the unit tests.

### Milestone vs sub-milestone checklist work

When working on checklist items organized into milestones, build and test only the
source-component in scope, not the entire repository.

To complete the milestone, perform the implicit end-of-milestone steps described under
"CHECKLIST file hygiene" in [documents.instructions.md](documents.instructions.md) (repo-wide build
with zero warnings, in-scope tests, sync with origin and push).

The in-scope tests at a milestone end include the crate's integration tests; between milestones they
are not part of the per-item loop (see "Integration tests" below).

### Unit tests

Unit tests should always be reproducible and not use random sampling techniques at runtime without the developer's explicit approval and then
it should be recorded in a design note.

**No test names a port, and none binds a port, releases it and binds the number again.** The system
hands out an ephemeral port at `127.0.0.1:0` and the test reads the address it was given
(`local_addr`, or what the code under test reports having bound); a number written into a test is a
collision waiting for the day two tests run at once, and a number released and rebound can be given
to any other process in between. Where a test needs one address to outlive the servers behind it -- a
server that goes down and comes back while a client keeps dialing, or an address handed out before
anything listens -- hold the listening socket for the whole test and forward to whichever server
is behind it, rather than releasing the port and binding the number again. A port in a
configuration value that is only parsed, never bound, is data and is fine.

### Integration tests

Integration tests should use larger scale data.

There is no required minimum, but in general should start with data volume in the hundreds or thousands.

The data does not have to be necessarily stable. A guideline might be that smaller data sets (<10kb) should be checked in whether in
a separate file or somehow encoded in source files. Larger data sets may be generated at run time, whether exhaustively or
via random techniques.

Integration tests that start processes run in parallel with each other, so each process they start
that listens is told to bind port 0 (`127.0.0.1:0`) and is asked what it bound, never given a number
chosen by the test.

**Integration tests are milestone gates, not part of the per-item loop.** They are slow by design
(larger data, real processes, restarts at scale), and running them after every work item adds minutes
to each one for little information. So:

- **Per work item,** run the smallest set that covers the change: format, clippy on the crates
  touched, and the unit tests for the code changed (a filter on the new or affected test module, or
  `--lib` for a crate). Do not run a crate's integration suites, the cross-process tests, or a multi-crate
  run as a habit.
- **At a milestone end,** run the in-scope crate's full suite, integration tests included.
- **Between those, run one when the churn warrants it:** a component has been substantially
  reworked, a boundary it relies on has moved, or a change is the kind unit tests cannot vouch for
  (concurrency, restart and recovery, the wire between processes). Then the run is a deliberate
  point-in-time re-assertion of quality, run to find issues. Say why it was run.
- **Evidence decides the cadence.** If a suite keeps finding real issues, that is reason to keep
  running it more often; if it keeps passing on changes that do not touch what it covers, running it
  is only spending CPU.

Running one is never wrong. The point is that it is a decision with a reason, not a step of the
ordinary process.

## Architectural pre-steps

**Never call `stdout`/`stderr`/`print`/`eprintln` (or the language equivalent) from
more than one site in a tool.** At the first occurrence, introduce an output
abstraction — a writer trait, a sink, or a formatter — and route every subsequent
output through it. The abstraction need not be elaborate (a single trait with one
`write_str` method, or a UTF-8 character stream, is enough); the requirement is that
the storage target (file, channel, stdout, stderr) and the formatting concern be
separable from the call sites that produce content.

This applies to any feature whose output may plausibly need to be retargeted later:
CLI output, log output, diagnostic output, generated artifacts.

