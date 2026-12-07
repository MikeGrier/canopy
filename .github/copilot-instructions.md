# Copilot Instructions

Use LF line endings.

## PRIME DIRECTIVE — never defer work for a perceived lack of need

**Do not defer, drop, or narrow a feature merely because you cannot currently see a
consumer/client for it.** "Nothing calls this yet," "no client needs it now," "YAGNI,"
and "we'll add it when a caller appears" are **not** acceptable reasons to defer work
that the design or the task calls for. Absence of a visible client is not a blocker — it
is just absence of information, and it must never be used as a justification to shrink
scope.

The **only** legitimate reason to defer a piece of work is a genuine **blocking factor** —
a real dependency that does not yet exist, a hard technical impossibility, an unresolved
design decision, an external constraint, or a resource/tooling gap. When you hit a genuine
blocker:

1. **Name the blocker explicitly** — state precisely what is blocking the work and why.
2. **Raise it with the user** and discuss how to work *around* the block (build the missing
   dependency, sequence differently, find an alternative approach) rather than silently
   parking the feature.
3. **Only defer if the user agrees** the block is real and cannot be worked around now — and
   record the specific blocker (not "no client") as the deferral reason.

When in doubt, **implement it now** and surface the decision, rather than deferring and
moving on. If you find yourself writing a deferral note whose rationale is "no consumer
yet," "not needed for this witness," or any variant of "we don't need it," **stop** — that
is exactly the anti-pattern this directive forbids. Convert it into either (a) implementing
the work, or (b) an explicit blocker conversation with the user.

## PLATFORM INTEGRITY — layers and platforms are isolation boundaries, never collapsed for convenience

**This repository is built as layers and platforms on purpose. Do not omit, tune,
merge, delete, or "optimize" a feature in a way that subverts the intent of that
layering.** Treating a layer boundary as an inefficiency to be collapsed — folding two
paths into one, dropping a lower baseline to serve a higher one, skipping a platform's
feature because the currently-visible goal does not exercise it — is a **recurring,
costly anti-pattern** that undoes deliberate design and delays the project. When you
see what looks like a "layering inefficiency," **assume it is deliberate isolation and
ask about intent before proposing to consolidate it.** An assistant's efficiency
instinct is never a licence to redesign a plan the engineer built deliberately; help
coax the plan out and execute it, do not subvert it.

Three binding rules follow:

1. **Duplicate-then-decide is standard procedure for speculative work.** Building a new
   capability as a *separate, duplicated* path alongside the existing one — so the
   speculative work proceeds *without interfering with or disrupting* the working path —
   is correct and expected, **especially** for a feature whose dependency is not yet
   certain. The duplication is **not** debt to be minimized; it is the mechanism that
   keeps the working layer stable while the new one is proven. The **merge-or-delete**
   decision is made **when the new path is proven**, never pre-empted mid-development,
   and never traded away for a testing/efficiency shortcut that re-couples the paths.
   Track the *when-done* merge-or-delete decision so it is not forgotten — a duplicated
   path silently becoming permanent because nobody circled back is the real failure
   mode, not the duplication.

2. **Depend on specified primitives, never on incidental current behavior.** A consumer
   must bind to a layer's *specified* contract — its primitives, its documented
   semantics — never to how the layer happens to behave right now. Leaning on an
   implementation's incidental behavior (e.g. relying on how a code generator currently
   emits code plus a specific CPU's memory-ordering side effects, instead of using the
   specified atomic / memory-ordering primitives) is a correctness trap that has already
   cost days of preventable waste. This is the consumer-side twin of "Design Autonomy —
   Behavior is owned, never inherited from dependencies" below: each layer owns its
   behavior, and each consumer binds only to that owned specification.

3. **Do not narrow the platform to serve the visible goal.** Every platform component
   must remain a *level* platform — its lower baselines and less-exercised features are
   first-class, not optional trimmings to cut because the current task does not need
   them. This is the PRIME DIRECTIVE above viewed from the platform side: absence of a
   visible consumer for a layer or feature is never a licence to omit, downgrade, or
   collapse it.

When a genuine constraint (a real cost, a real blocker) makes a layer duplication or a
baseline truly unaffordable, that is a **decision for the engineer driving the work**,
raised explicitly per the PRIME DIRECTIVE's blocker protocol — never a shortcut an
assistant takes unilaterally in the name of efficiency.

## Line endings in tool parameters

All text content passed to tpu tools (`content`, `replacement`, `data` in edit ops) is
automatically normalized to LF before processing. You do not need to worry about whether
the text you send uses LF or CRLF — tpu handles the conversion. The file's existing
line-ending convention (LF or CRLF) is preserved on disk automatically.

**Creating a new file: use `tpu_write_file`, never the built-in `create_file`.**
This repo is LF-only. The built-in `create_file` writes **CRLF** on Windows even when
the `content` you pass uses LF, and git then rejects the commit with
`fatal: CRLF would be replaced by LF`. `tpu_write_file` writes LF by default for a new
file (verified: identical content is 17 bytes via `tpu_write_file` vs 20 bytes via
`create_file`). The same "prefer `tpu_*` over the built-in file tools" rule applies to
edits (`tpu_replace_in_file` / `tpu_edit_file`), not only to PowerShell/shell.

## Terminal / Git rules — hang prevention

**These rules prevent terminal hangs that freeze the session.**

- Every `git` command that can produce paged output **must** be run with
  `git --no-pager <subcommand>`. The list below is illustrative, not exhaustive:
  `diff`, `show`, `log`, `blame`, `reflog`, `stash list`, `branch -v`,
  `shortlog`, `tag -n`, `whatchanged`, `grep`. **If unsure whether a `git`
  subcommand may page, use `--no-pager`.** `git fetch` is an explicit exception:
  it does not invoke a pager and does not accept `--no-pager`, so run it as plain
  `git fetch`.
- Never run `git commit` without `-m "…"`. Commit messages must be a **single
  line** when supplied via `-m`. For longer messages write the message to a
  file under `.scratch/` and use `git commit -F .scratch/<file>`. Never use
  PowerShell here-strings (`@"…"@`) or embedded newlines inside `-m` —
  PowerShell will either hang waiting for terminator or pass `\n` literally.
- **Rust pre-commit gate:** If any staged file has a `.rs` extension, you
  **must** run `cargo fmt` then `cargo clippy --all-targets` (via the
  `mcp_cargo-mcp_cargo_fmt` and `mcp_cargo-mcp_cargo_clippy` tools) and fix
  all issues before running `git commit`. Any issue reported by either tool
  must be resolved before continuing — do not proceed to `git commit` while
  any formatting diff or Clippy diagnostic remains. You **must** also verify
  the staged diff adds no inline `#[cfg(test)] mod tests { ... }` block
  (`git --no-pager diff --cached -U0 -- "*.rs" | Select-String '^\+\s*mod tests\s*\{'`);
  any hit is a blocking violation — move those tests into a sibling `tests.rs`
  first.
- **Commit every file `cargo fmt` reformats, even outside your task's scope.**
  `cargo fmt` rewrites *all* files in the formatted scope, not just the ones you
  edited — so a run can clean up a pre-existing formatting drift in a file your
  current change never touched. When that happens you **must** stage and commit
  that reformatting too (in the same commit, or a separate `Format <file> (cargo
  fmt)` commit if you want to keep it isolated). **Never** leave a
  `cargo fmt`-produced diff unstaged on the grounds that the file is "out of
  scope": doing so leaves the working tree dirty, silently defers the cleanup,
  and lets the next contributor mistake it for their own change. If a fmt run
  touches files you did not expect, that is expected behavior — commit them, do
  not `git checkout` them away.
- Never run `git pull` or `git merge` without `--no-edit`. **`--no-edit` is a
  `merge`/`pull` flag only** — `git rebase` does **not** accept `--no-edit` (passing
  it makes `git rebase` fail and print its usage). A plain, non-interactive
  `git rebase <upstream>` opens no editor on its own, so it needs no such flag: run
  it bare (never add `--no-edit`, and never use `-i`).
- Never run interactive commands: `git rebase -i`, `git add -p`, etc.
- Do not use `less`, `more`, or any other interactive pager.
- Never use PowerShell multi-line string operators (`@"…"@`) in terminal commands.

## Scratch directory for temporary files

When you need to capture command output, test results, debug logs, build warnings, or any
other temporary/diagnostic data to a file, **always write it under the `.scratch/` directory**
at the repository root. This directory is git-ignored.

- Create `.scratch/` if it does not exist.
- Use descriptive filenames (e.g., `.scratch/test_parser_output.txt`, `.scratch/build_warnings.txt`).
- **Never** write scratch or debug files to the repository root or any source directory.

## General instructions for this repository
- All code is Copyright Michael Grier.
- All source code should include a copyright statement. The statement should be brief, a single line comment as the first line of the file which reads something like: Copyright (c) Michael Grier.
- If the source file is also part of an open source library, there may be additional lines giving the details, but in general, open source content should not be checked in to this source repository except as part of a patching process to provide a patch over defective open source dependencies which have to be addressed for security or business continuity reasons.

## Engineering priorities

These are the maintainer's standing priorities. They govern design, implementation, and
code-review decisions across this repository.

1. **Correctness and reliability come first -- non-negotiable.** Never trade correctness or
   reliability for speed. If a thing does not have to work right, it can be made as fast as
   you like; but when the two conflict, correctness and reliability win by default.
2. **Design APIs that are safe by construction.** Prefer interfaces that are easy to use
   safely and that guide their consumers toward safe patterns of use -- make misuse hard and
   make the safe path the path of least resistance.
3. **Treat performance as resource "good citizenship."** Performance matters, but chiefly in
   the realm of efficiency rather than raw algorithmic speed: as the host comes under load,
   (a) do not place undue burden on it, (b) extract the best performance available from it,
   and (c) avoid large or unpredictable variation in performance. Favor eliminating needless
   work (allocations, copies), tolerating contention gracefully, and keeping latency
   predictable.

## Interaction Guidelines
- Prefer concise responses: minimize verbosity, reduce repetition, and avoid excessive formatting/emojis. Get straight to the point in all interactions.

## Checklist execution discipline

When executing checklist items (CHECKLIST.md files):

- **Implement one item at a time, in order.** Finish item N -- implemented, tested, checked
  off -- before you start reading, planning, or editing for item N+1. This is a sequencing
  rule: it stops item N+1's concerns from leaking into item N while item N is still being
  written. It says nothing about commits.
- **No reaching ahead for convenience.** Do not start item N+1 early because the work is
  similar, the context is loaded, or doing both at once feels efficient. Convenience is not a
  reason to pull future work into the current item.
- **A checklist item may legitimately be large.** There is no upper bound on an item's diff
  size, file count, or scope. If an item's work is genuinely coupled -- for example, a schema
  change that must update several layers and their tests to compile at all -- do it as one
  item. Do **not** invent sub-items (`M1.1.1`, `M1.1.2`, ...) to make it feel smaller.
- **If items are mis-structured, say so; do not paper over it.** If two items turn out not to
  be implementable independently (one cannot compile or pass tests without the other), that
  is a checklist-structuring defect. Name it, then either merge the items or restructure the
  checklist before continuing.
- **Re-plan when execution reveals planning was wrong.** A checklist is a hopeful projection,
  not a contract. When execution shows items are coupled, an item decomposes into unforeseen
  work, an item is already done, or an item's scope has changed, **stop and update the
  checklist before continuing.** Restructuring mid-execution is normal; silently working
  around a wrong plan is not.
- **Check the item off** in CHECKLIST.md (change `- [ ]` to `- [x]`) when it is done.
- **Tests must pass** before an item is checked off. Run the appropriate test command (per
  the language-specific instructions) after each item and fix failures first. Pre-existing
  failures unrelated to the current item do not block it, but must be recorded in
  `UNRESOLVED-TEST-FAILURES.md`. When such a failure is later **resolved**, do not delete its
  entry -- move it out of `UNRESOLVED-TEST-FAILURES.md` into a sibling
  `RESOLVED-TEST-FAILURES.md` (append-only) under a
  `## Resolved <YYYY-MM-DD HH:MM:SS +hh:mm> -- <description>` heading recording the date and
  time the resolution was finalized, in the same change that removes it from the unresolved
  file.
- **Commit at milestone boundaries, not per item.** When a milestone's items are all done
  and the implicit end-of-milestone steps pass (see "CHECKLIST file hygiene" in
  [documents.instructions.md](instructions/documents.instructions.md)), commit the
  milestone's work as **one** commit. Do not split finished work into per-item commits after
  the fact. Commit earlier only when the engineer asks.
- **Commit message format:** a one-line subject naming the milestone, then one
  `Completed item:` line per item the commit completes, giving its position and, if it has one, its
  permalink, e.g.:
  ```
  Completed milestone: M2 -- Test-support robustness

  Completed item: RF-6 (test-timers-rename-detection): Detect renamed and table-form test-timers dependencies
  Completed item: RF-7: Run the interval test on a paused clock
  ```
- **Rebase between work items.** After each item (and at the start of a work session), run
  `git fetch` then `git rebase --autostash <upstream>`, so drift is resolved in small steps
  rather than one large conflict at the milestone. `--autostash` carries the uncommitted
  milestone work across the rebase, so no per-item commit is needed. `git add` new files
  first -- the autostash covers tracked files only. If reapplying the stash conflicts,
  resolve the markers and `git stash drop` the leftover entry. Push at milestone
  boundaries; outside them, ask before pushing.
- **When the last item in a CHECKLIST file is completed**, update its PLANS.md entry to
  "completed" in the same commit.
- **Cross-component handoff callouts.** When the next required action in a checklist sequence shifts to a different source-component (see "Source-Components" above) — i.e. the next dependency-ordered item cannot be worked in the current component because it lives in another component — the item whose completion triggers the shift must end with an explicit handoff callout naming the destination component and linking the destination item by its permalink. Use the reciprocal form on the destination side: the destination's first dependent item must carry a `CROSS-COMPONENT PREREQUISITE` callout linking the source item by its permalink, and (if control returns) a `CROSS-COMPONENT HANDOFF` callout at the end pointing back. A callout never names an item by position, because the other component renumbers its items without knowing about the callout. Recommended format (markdown blockquote so it stands out when scanning):
  > **➡ CROSS-COMPONENT HANDOFF:** next work is in component `<component-path>` → [`<permalink>`](<path-to-CHECKLIST.md>#<permalink>) (`<short title>`).
  The goal is that a reader executing a checklist linearly never has to infer cross-component dependencies from surrounding prose — the boundary is always called out at the exact item where the handoff occurs.

## Design Autonomy — Behavior is owned, never inherited from dependencies

We **define** our behavior. We **choose** dependencies that can satisfy our definition.

It is never acceptable to describe our behavior as "whatever crate X does" or "we delegate to
library Y." That framing surrenders our autonomy to decide what is correct for our users and makes
it impossible to reason about correctness, versioning risk, or future migration.

The correct framing is always:
1. State **what our specified behavior is** (inputs we accept, outputs we produce, errors we raise).
2. Note **which dependency is used to achieve it** and that the dependency was chosen because its
   behavior matches our specification.
3. If a dependency's actual behavior diverges from our specification, the dependency is wrong,
   not our specification. We either constrain the dependency, wrap it, or replace it.

We may align our specification with a dependency's behavior when that behavior is sensible for our
users — but the specification must still be written down explicitly and owned by us. When a
dependency is upgraded or replaced, our specification does not change; only the implementation does.

This applies everywhere: file formats, parse rules, error messages, wire protocols, encoding choices.

## Mono-repo bug policy — fix the layer, don't work around it

All crates in this repository are under active development. When work in one component
reveals a bug or deficiency in an underlying layer (another crate in the repo), **fix it
at the source** rather than working around it in the consuming crate. The whole point of
the mono-repo is that we own every layer and can change them together.

If the fix demands significant refactoring that would derail the current task, raise the
issue back to the engineer driving forward progress so we can decide together whether to
fix it now or defer it. But the default is always: fix the bug where it lives.

## Source-Components

- Source-Components are directory hierarchies in the repository rooted at some directory.
- Source-Components are identified by the presence of either a Cargo.toml file or a COMPONENT.md file in the directory.
- The root of the repository contains a Cargo.toml file, so the entire repository is a source-component, but there are also smaller source-components within the repository which may have their own Cargo.toml or COMPONENT.md files.

Examples:
- `src/tools/csv/` (has COMPONENT.md)
- `src/tools/csv/csv/` (has Cargo.toml)

## Always plan
- Always form a plan in the form of a CHECKLIST.md, at the lowest common source-component for the change
- Keep the plan up to date as you execute on the plan
- Keep a file at the root of each component, called PLANS.md, which tracks all the CHECKLIST.md files in the repository and their status (not started, in progress, completed). If it does not exist, create it. If it does exist, update it with the new CHECKLIST.md file and its status.
- When a CHECKLIST.md file is completed, move it to a table in a different file called COMPLETED-PLANS.md in the same directory, with a brief summary of the work completed, and remove it from PLANS.md.



PLANS.md format (markdown table):
| Path to CHECKLIST.md | Status | Brief description | Design Notes |
|---|---|---|---|

COMPLETED-PLANS.md format (markdown table):
| Path to CHECKLIST.md | Completion Date | Brief description | Design Notes |
|---|---|---|---|

Status values: "not started", "in progress", "completed"

Design Notes column: Path(s) to DESIGN-NOTES.md file(s) that document the work, or "N/A" if none exist

## Plan sizing

If a plan exceeds roughly 10 work items or 3 levels of grouping/nesting, checkpoint it
into a CHECKLIST.md file in the repository before continuing. The goal is that the plan
survives a lost session — if the plan only exists in the chat, it will be lost.

## Design notes are not a work queue

Design notes (DESIGN-NOTES.md, DESIGN-RATIONALE.md, and related files) record *decisions*
— what was chosen and why. They steer future work, but they do **not** schedule it. The
only mechanism that queues work on existing code is a CHECKLIST.md item. A decision that is
recorded only in a design note, with the work it implies never transcribed into a checklist
item, is effectively orphaned: nothing will ever cause that work to be picked up.

This matters because the repository is worked by multiple people and multiple automated
agent sessions, often in parallel and on different machines. None of them share local or
session-private memory. The only directive any contributor — human or agent — can rely on
seeing is what is committed to the repository. Therefore work must be queued in committed
CHECKLIST.md files, never parked in an agent's memory, a chat thread, or a design note that
no one is obligated to act on.

When recording a decision that implies a change to existing code:

- In the same change that records the decision, ensure the implied work exists as a
  CHECKLIST.md item (creating or updating the checklist as needed), and reference the
  decision from that item so the two can be traced to each other.
- If a decision deliberately schedules **no** work — a reservation, a deferral, or a
  "leave as-is for now" choice — state that explicitly in the decision so the absence of a
  checklist item is visibly intentional rather than an oversight.

A component may layer additional, stricter conventions on top of this rule (for example, a
required cross-reference syntax between decision IDs and checklist items). Follow the
nearest applicable component instructions in addition to this baseline.

## Agent memory is scratch: promote what matters into the repository

An assistant's memory files (`/memories/`, including the repo-scoped and session-scoped
tiers) are **private, unversioned, machine-local, and invisible to the engineer**. They are
the same category the rule above forbids work from living in: "an agent's memory". They are
useful *within* a session -- for a gotcha you hit once and must not repeat -- and they are
worthless as a record, because no other contributor, machine, or future session is
obligated to or able to see them.

**Anything in memory that a different contributor would need is unrecorded until it is
committed.** Treat memory as a staging area, and promote out of it continuously rather than
at the end of a session that may never get an end.

Where each kind of thing goes:

| What you learned | Where it belongs |
|---|---|
| A decision, or *why* something is the way it is | the nearest `DESIGN-NOTES.md` (see "Design note files" in [documents.instructions.md](instructions/documents.instructions.md)) |
| Work that someone must do | a committed `CHECKLIST.md` item |
| How to build, test, or drive the tooling | this instructions file |
| Why an approach was rejected | the decision that rejected it, as a named alternative |
| A trap in a dependency or platform | a code comment at the site, **and** the decision that relies on it |

Rules:

- **Promote at the moment of learning, not later.** The session may end abruptly; a note
  that only exists in memory when it does is lost, and the next session pays the same cost
  again. If a fact was worth writing to memory, ask immediately whether it is worth
  committing -- and it usually is.
- **Never cite memory as the record.** "I noted that in memory" is not a substitute for a
  design note or a checklist item, and must not be offered as one.
- **Never let a chat message be the only home for an observation.** Raising something in
  conversation and moving on is the same failure as parking it in memory. If it matters,
  it lands in a file in the same change; if it does not matter, say so and drop it.
- **Prefer deleting a memory entry once promoted**, or reduce it to a pointer at the
  committed location, so the two cannot drift and the memory does not become a competing
  source of truth.
- **Correct the repository when memory turns out to be wrong**, not just the memory. A
  wrong belief that was acted on has usually left a trace in a comment, a decision, or a
  checklist item, and that trace is what the next contributor will read.

## Terse labels are for short-lived correlation; anything that lasts gets a descriptive name

**Very brief identifiers are appropriate for short-lived correlation, and must not become
long-lived edifices.** A review round's `E1`, a session's "option 2", a scratch numbering of
cases -- these are fine while they connect a finding to its fix within one review, one session,
one change. They are not names. They carry no meaning on their own, they collide across rounds
(every review has an `E1`), and a reader months later cannot tell what `D1` was without
archaeology.

**The moment a thing outlives the context that coined its label, give it a descriptive name**
and use that name everywhere from then on. A thing outlives its context when it is carried into
a live document, a spec, code, a test name, a checklist item meant for a later milestone, or a
design decision. Typical candidates are a defect that stays open past its review round, an
invariant or property, a protocol state, a design concept, and a failure mode a test pins.

Rules:

- **A name says what the thing is.** It is a short noun phrase in `UPPER-KEBAB-CASE` when it is
  a defect, state or property id -- `STRANDED-VOTE`, `DANGLING-DURABLE` -- or an ordinary
  identifier in the host language when it is code (`DurablePointerHasBlob`,
  `a_stale_intent_below_what_is_now_a_document_does_not_block_reopening`). A reader who sees
  only the name should be able to guess roughly what it means.
- **Record the name where the thing is defined**, in the nearest `DESIGN-NOTES.md`, with one
  sentence saying what it is and, if it replaces a terse label, which label and from where
  ("supersedes the review-round label `E1`, eighth review round, 2026-11-10"). That sentence is
  the bridge from the history to the present; the terse label appears nowhere else in live
  content.
- **Do not rewrite history to apply a name.** Append-only and immutable records
  (`COMPLETED-CHECKLIST.md`, `COMPLETED-PLANS.md`, committed design decisions, `design-sessions/`,
  saved review reports) keep the label they were written with; the naming decision is what
  connects them to the name.
- **Design-decision ids are the exception.** Decision numbers (`D53`) are assigned from a
  managed register that never reuses them, so they stay valid indefinitely and do not have the
  collision and archaeology problems above. They are the right way to cite a decision.
- **Checklist work-item ids are short-lived correlation, not durable references.** `FM-2.1`,
  `RV7-1` and their kind exist to tie a checklist item to its commit, its archive entry and its
  neighbours while the checklist is live. They are not managed across the repository -- each
  checklist picks its own mnemonic prefix without consulting the others, so duplicates exist --
  and a completed checklist moves to its archive. So **a work-item id is only ever a clarifier
  beside prose that already says what was done** -- never the substance: not a heading's
  payload ("Fifth review fixes (`RV5-1`..`RV5-8`)"), not a bare "fixed by `RV7-1`", not a label
  a reader must look up to understand the sentence. Another document links an item by its
  permalink or archive anchor ("Item positions renumber; links to an item never use a live
  position" in [documents.instructions.md](instructions/documents.instructions.md)), never by its id.
- **A work-item citation is a footnote that leads to the item.** The prose carries the meaning
  and a footnote marker carries the reference; the footnote definition holds:
  - a link to the item's permalink -- or, for an archived item that has none, its archive anchor
    -- with that anchor as the link text, in the checklist that holds the item; never the item's
    live position, which a renumbering would falsify;
  - once the item is complete, in square brackets: its completion date and the abbreviated
    hash(es) of the commit(s) that delivered it, as inline code -- resolvable with
    `git show`, and tied to no hosting service.

  ```
  ... the namespace sync before collection[^namespace-sync-before-collection].

  [^namespace-sync-before-collection]: [namespace-sync-before-collection](../../COMPLETED-CHECKLIST.md#namespace-sync-before-collection)
      [completed 2026-11-10; `6e8f351`]
  ```

  The footnote label is that anchor. Footnotes keep the extended reference out of line, so the
  sentence reads as
  prose. GitHub renders them; VS Code's built-in preview shows the raw `[^label]`, but the links
  inside the definition are still Ctrl+Clickable in the editor.
- **Work-item ids never appear in source code** -- not in comments, doc comments, test names,
  or string literals. A design decision is a durable reason and may be cited from code
  (`D41`); a work item is only the occasion on which something was done, which the code does
  not need and the commit history already records. Code says what it does and why, in prose,
  citing the decision where the why lives in one. This binds new and edited code; the ids that
  came in with the imported crates are removed by a queued cleanup[^src-1], so do not copy
  their style.

  [^src-1]: `SRC-1` in [CHECKLIST.md](../CHECKLIST.md)
- **Completing the item revises its citations -- the one permitted edit to otherwise immutable
  text.** A citation written while the item is open links the permalink in the live checklist.
  When the item completes, every footnote citing it is revised in place: the link's file becomes
  the archive (the anchor is unchanged) and the bracketed completion context is added. Nothing
  else in the citing document changes, which is why this is allowed even in a committed design
  decision. A commit hash is only known once the commit exists, so the revision lands in the
  commit after the one that completes the item -- normally the milestone commit that archives
  it. The archive (`COMPLETED-CHECKLIST.md`, the commit message) is the
  only place they remain, and it is out of scope for this cleanup: it is the historical record,
  kept as archaeological evidence, not documentation a reader is expected to follow. Prefer prose from the start in anything expected to outlive the
  checklist, so there is nothing to rewrite.
- **A reference never replaces prose; it refines it and makes it exact.** Even a permanent id
  is opaque to a human reading a comment or document, and making them look up a cross-reference
  to follow every sentence is a real cost. Write the sentence so it reads correctly with the id
  removed, then add the id to pin the claim to its source: "reads bypass the writer gate
  (`D41`)" -- not "per `D41`", "see `D41`", or an id standing alone as the subject of a
  sentence. Equally, do not force an id onto every mention: cite it where exactness matters,
  and let the prose carry the rest.
- **Name it before it spreads.** When a terse label is about to be copied into a second live
  document, that is the moment to name it -- not after it has become load-bearing in five.

## Standing orders on git merge / rebase — ON-GIT-MERGE-OR-REBASE.md

A directory may carry an `ON-GIT-MERGE-OR-REBASE.md` file of **standing orders**: actions
that must be carried out whenever other contributors' commits are integrated into your
working tree for the component it governs. It is located by the **same nearest-ancestor
rule as `DESIGN-NOTES.md`** — the copy in the source-component root, or the nearest one in
any ancestor directory between the file being changed and that root. The filename is
deliberately long and unabbreviated so that a contributor following *either* the git
discipline *or* the design-notes discipline will not miss it.

**When the trigger fires.** The trigger is the *arrival of incoming commits in your working
tree* — via `git merge`, `git rebase`, `git pull`, or a `git fetch` followed by either —
**including conflict-free integrations**. It is *not* the act of running a git command, and
*not* the presence of conflicts: a clean, no-conflict integration can still oblige
follow-up. On every such integration, **before you push or resume your task**, consult the
nearest `ON-GIT-MERGE-OR-REBASE.md` for each component the incoming commits touched
(including the one you are working in) and carry out its orders — **even when those incoming
changes lie entirely outside the scope of what your session set out to do**.

**Why this exists.** Integration pulls in work your task would never otherwise touch, yet
that work can obligate reconciliation of the component's *derived or generated* artifacts.
Example: an incoming commit reshapes test metadata and adds a new test corpus file — that
file's **golden must be regenerated** even though your session changed nothing about that
test. Standing orders record exactly these component-specific post-integration duties so
that every session, human or agent, honors them regardless of its own goal. When you
discover such a recurring duty for a component, add it to that component's
`ON-GIT-MERGE-OR-REBASE.md` (creating the file per the location rule if absent) in the same
change that performs it.

## Agency Review -- always persist the report to `.scratch/`

Whenever an Agency Review (`/agency-review`) run completes in this repository,
**save the full rendered review report to a file** under `.scratch/` before
finishing the turn, in addition to showing it in chat. This is agent-side
behavior -- it is not an `agency.toml` field (the `[review.*]` config surface has
no local-file-output option and rejects unknown keys), so it must be enforced as
a standing rule here.

- **Path / name:** `.scratch/CODE-REVIEW-<YYYY-MM-DD>-<HHMMSS>.md`, using the
  local date and time at which the review completed (24-hour clock, zero-padded,
  no separators in the time component -- e.g.
  `.scratch/CODE-REVIEW-2026-08-20-165459.md`).
- **Contents:** the complete review report -- run metadata (change source, scope,
  commit range or PR id, files/hunks, coverage/partial status, surface), every
  finding verbatim (severity, file, anchor, message, and any suggested
  replacement), the "examined and found sound" summary, and the run/transparency
  notes.
- **Applies to every run** regardless of scope (local working tree, staged,
  unstaged, or commit-range) and regardless of finding count -- write the file
  even when there are zero findings.
- `.scratch/` is git-ignored, so these reports are never committed; create the
  directory if it does not exist.

<!-- tpu-mcp:setup:begin -->
<!-- tpu-mcp:setup:version=6.0.0 -->

## File I/O — use `tpu_*` MCP tools, never PowerShell or shell

This workspace runs the **tpu-mcp** MCP server which exposes encoding-aware
file primitives as first-class tools. Plain `Get-Content` / `Set-Content` /
`Out-File` / `>` / `cat` / `sed` round-trip files through the active code
page and silently corrupt UTF-8, UTF-16, smart quotes, em-dashes, and
box-drawing characters. Use the MCP tools instead — they detect, preserve,
and round-trip the file's native encoding and line endings safely.

**Rule:** when working in any project that has the tpu-mcp server registered,
ALWAYS prefer the `tpu_*` tools over PowerShell or shell file commands.

### Version check (do this first)

Every `tpu_*` response begins with an `x-tpu-mcp-invocation` header line
that includes a `tpu_version` field — the version of the running `tpu-mcp`
binary answering the call. The `<!-- tpu-mcp:setup:version=X.Y.Z -->` HTML
comment on the very first line of this block records the version of `tpu`
that wrote this guidance.

**If the two versions differ, stop and report the mismatch to the user
before performing any file mutation.** Include both versions in the
message and suggest the remedy:

- **Binary older than guidance** — rebuild / reinstall the `tpu-mcp`
  extension so its bundled binary matches this guidance, then retry. This
  is the case that has historically wasted whole sessions: a defect the
  user reads about as "fixed" is still present in the running binary
  because the extension's bundled `tpu-mcp.exe` was not updated.
- **Binary newer than guidance** — re-run `tpu setup --inject
  <path-to-copilot-instructions.md>` to refresh this block against the
  newer binary, then retry. Tool descriptions, response shapes, or
  recommended workflows may have changed.

This check is cheap (one field on one line, checked once per session) and
catches version-drift bugs before they manifest as silent behavioural
differences.

| MCP tool | Use it for |
|---|---|
| `tpu_read_file` | reading text files (UTF-8, UTF-16, Windows-1252, Shift-JIS, …) |
| `tpu_read_head` / `tpu_read_tail` | first/last N lines or bytes |
| `tpu_read_file_binary` | inspecting raw bytes of binary files |
| `tpu_read_file_escaped` | reading text as a single 7-bit-clean escaped line |
| `tpu_create_file` | creating a NEW file — fails if the path already exists |
| `tpu_write_file` | replacing an existing text file's full contents |
| `tpu_append_file` | appending text to an existing file |
| `tpu_replace_in_file` | literal (default) or regex substitution — pass `regex: true` to opt into regex matching; a run that matches nothing is an error; pass `ops: […]` for several substitutions in one atomic write |
| `tpu_edit_file` | targeted insert/delete/splice at known line numbers |
| `tpu_validate_file` | pre-flight assertion that a file is in the expected state |
| `tpu_count_file` | line / word / char / byte / pattern counts, plus `line_ending` and exact `lf_count` / `crlf_count` / `cr_count` |
| `tpu_find` | encoding-aware grep across files and globs (pass `glob` to filter a directory walk, e.g. `path: "DIR", glob: "**/*.ndjson"`) |
| `tpu_copy_file` | copy a file or recursively copy a tree (resilient: per-entry warnings, never aborts mid-walk by default) |
| `tpu_render_file` | populate a file from a `{{TOKEN}}` template |
| `tpu_stat_file` | verify a write actually persisted (mtime / size) |
| `tpu_doctor` | conformance check: scan files/dirs/globs for mojibake, encoding damage, **and line-ending mismatches**; repair with `fix: "peel" \| "eol" \| "all"` |
| `tpu_setup` | (re)write this guidance block into the active `copilot-instructions.md` |

### When to use each

- **Reads** — always use `tpu_read_file`. Never use PowerShell `Get-Content`
  for code review or content inspection.
- **Line ranges must start inside the file** — a `lines` argument (on
  `tpu_read_file` or `tpu_read_file_escaped`) whose *start* is past the last
  line is an **error** that reports the file's real line count; it is not
  empty output. End bounds are still clamped, so `lines: "1-9999"` remains
  the safe way to say "from here to EOF". Re-anchor using the line count in
  the error rather than probing with another guess.
- **New files** — use `tpu_create_file`, not `tpu_write_file`. It fails when
  the path already exists, so a mistaken path is reported instead of
  silently destroying whatever was there. Reach for `tpu_write_file` only
  when you intend to replace the contents of a file you know exists.
- **Edits** — prefer `tpu_replace_in_file` (literal matching by default,
  no escaping needed) over `tpu_edit_file` when the target text is unique,
  because line numbers can shift between reads. Use `tpu_edit_file` when
  you have just read the file and know exact line offsets. Every text
  payload — `content`, `replacement`, an op's `data` — is written
  **verbatim**: backslashes are never collapsed, so no tpu tool needs
  pre-doubled escapes. (`tpu_replace_in_file` accepts an opt-in
  `expand_escapes: true` for callers that deliberately double-escape.)
- **Line-mode `tpu_edit_file` edits are targeted** — an insert / delete /
  splice at line numbers rewrites only the lines it touches. Every other
  line is preserved byte-for-byte, including its original terminator and
  encoding. Only the edited or inserted lines get a freshly synthesised
  terminator, matching the file's detected convention (or an explicit
  `line_ending`). (One exception: appending past an unterminated final line
  first terminates that line, so the appended text cannot weld onto it.)
  Consequently a `line_ending` on `tpu_edit_file` re-ends only the touched
  lines — it does **not** convert the whole file. To normalise every line
  ending, rewrite the file with `tpu_write_file` or run `tpu_replace_in_file`
  with a `line_ending` (both operate on the whole file).
- **Verifying line endings — use `tpu_count_file` or `tpu_doctor`, never a
  shell.** Two different questions, two different tools:
  - *"What is actually in the file?"* → `tpu_count_file`. Its stats always
    include `lf_count`, `crlf_count`, and `cr_count` — positive byte
    evidence that a write landed as intended. `line_ending` is `LF`, `CRLF`,
    `CR`, or **`MIXED`** when more than one convention is present; a mixed
    file is never reported as its dominant convention, because a single
    stray CRLF in an LF-only repo is a file git rejects at commit.
  - *"Is this file committable?"* → `tpu_doctor`. It judges the file against
    the repository's own policy (`.gitattributes` / `core.autocrlf` /
    `core.eol`) and answers with a top-level `verdict` of `"clean"` or
    `"issues"`. `verdict` and `total_issues` describe what the scan *found*,
    so a `fix` run that repaired everything still reports `"issues"`; what is
    left afterwards is `total_unresolved`, plus a per-file `unresolved`. Add
    `quiet: true` for just the verdict and the offending
    paths. This is the conformance check — reach for it before falling back
    to PowerShell `ReadAllBytes` and counting `0x0D`. (From a shell, the
    same report comes from `tpu doctor <path> --message-format=json` as one
    structured NDJSON record; the older `--format=json` still prints a
    standalone pretty document. `tpu doctor` exits 1 when anything is
    unresolved and 0 when nothing is, so a `--fix` run that repairs
    everything it finds succeeds and the command works as a commit gate.)
- **`eol_warning` on a mutating tool means the write left a non-conforming
  file** — `tpu_create_file` / `tpu_write_file` / `tpu_replace_in_file` /
  `tpu_edit_file` / `tpu_append_file` / `tpu_render_file` add an
  `eol_warning` field to the status trailer when the resulting file's line
  endings disagree with git's expectation for that path, or are mixed with no
  policy to judge them by.
  The write still succeeded; on a real write, a plain `"status":"success"`
  without this field is what means "committable". Preview modes
  (`count: true`, `dry_run: true`, `tpu_append_file` with `diff: true`)
  write nothing, so they never carry it. For a replace preview, read
  `line_endings.after` instead; `tpu_append_file`'s preview answers only
  `would_write`, so ask `tpu_count_file` or `tpu_doctor` about its line
  endings.
  Repair with `tpu_doctor` and `fix: "eol"`.
- **Several substitutions to one file — use `ops`, never a shell loop.**
  `tpu_replace_in_file` takes an `ops` array instead of a top-level
  `pattern`/`replacement`; each entry accepts the same fields plus an
  optional `label`. This is the tool for a bulk rename or a mechanical
  refactor, and it is the case that most often tempts an agent into
  PowerShell — don't go there. The ops run **in order against the evolving
  buffer** (a later op sees earlier ops' output) and land as **one** atomic
  write: one `.bak`, one mtime bump, one `content_version` — when the
  resulting bytes differ, which an identity substitution's do not. If any op
  matches
  zero times without its own `allow_no_match: true`, the **whole batch** is
  refused and the file is left untouched, so a batch can never leave a
  half-transformed file. `count: true` and `dry_run: true` are exempt — they
  write nothing, so zero is a legitimate answer and the preview succeeds with
  the tally. That refusal is *unconditional* for a real write:
  unlike the single-op form, a `line_ending` override does **not** exempt it,
  because converting terminators says nothing about whether your patterns
  were right. The response carries the per-op tally as
  `"ops":[{"label":"…","count":N},…]` next to the total `count` — that tally
  *is* the verification, so no follow-up probe is needed. There is no
  changed-region echo in batch mode (a region's line numbers would refer to
  an intermediate buffer); pass `diff: true` for a whole-file old/new diff.
  The CLI takes the identical array: `tpu replace FILE --ops ops.json`
  (or `--ops -` for stdin) parses the same objects with the same code, so a
  batch moves between the two unchanged. Every per-op field (`label`,
  `pattern`, `replacement`, `regex`, `multiline`, `allow_no_match`, the
  `*_format` channels) is **rejected** at the top level alongside `ops`,
  because applying none of them silently is how a batch quietly does the
  wrong thing.
- **Verifying a replace — read the response, don't re-read the file.**
  Every `tpu_replace_in_file` reply (including `count: true` and
  `dry_run: true`) carries `"line_endings"` with a **before and after**
  terminator census: `{"uniformity":"uniform"|"mixed"|"none","dominant":…,
  "line_count":N,"lf":N,"crlf":N,"cr":N}` for each. It costs nothing — the
  census is taken during the decode the substitution already performs.
  - `"normalized": true` means the write collapsed a **mixed** file onto one
    convention. A replace rewrites the *whole* file, so every terminator is
    re-emitted in the target convention even when your substitution had
    nothing to do with line endings. This is the single most common source
    of "why did my diff touch every line" — now it says so.
  - `count: true` also reports `"would_write"` — whether the bytes on disk
    would actually change. Ask it rather than inferring from `count`: a
    `line_ending` override rewrites a file with zero substitutions, and an
    identity substitution changes nothing with a non-zero one.
  - Pass `changed_line_details: true` for `changed_line_details`: one entry
    per differing line with `old_line`/`new_line` (null for a pure
    insertion/deletion) and `old_text`/`new_text`. Positions name real lines
    of the real before/after files, so this works for a batch too. Capped by
    `changed_line_details_max` (default 50), with
    `changed_line_details_truncated: true` when the cap is hit. Asking for it
    and finding nothing gives an empty array, not a missing key. Batch mode
    turns this on by default because it has no changed-region echo — unless
    `diff: true` asked for a whole-file diff instead, and never under
    `count: true`, which performs no substitution and so has nothing to
    image; asking for details there explicitly is an error, not an empty
    answer. (Not to be confused with the integer `changed_lines` already in
    the trailer, which is only the size estimate that gates the echo.)
- **A match is not a write** — the status trailer carries `"wrote"`. An
  identity substitution matches and reports a non-zero `count`, but produces
  byte-identical output, which the write path skips: no `.bak`, no mtime
  bump. The changed-region echo still shows the match (it describes what
  matched, not what changed), so `wrote: false` is what tells you the file is
  untouched.
- **An empty literal pattern is refused** — it would match at every byte
  position and splice the replacement between every character of the file,
  reporting a large and entirely plausible count. Pass `regex: true` if an
  empty pattern is genuinely what you want. Patterns are matched against an
  LF-normalised view and are themselves normalised, so a pattern containing a
  literal CRLF matches a CRLF file — you never need to account for line
  endings in a pattern.
- **A replace that matches nothing is an error** — `tpu_replace_in_file`
  returns `{"status":"error"}` when `pattern` matches zero times, and leaves
  the file completely untouched (mtime preserved, no `.bak`). This is
  deliberate: a silent success on a mis-anchored pattern is
  indistinguishable from a real edit. Re-read the file and re-anchor the
  pattern instead of retrying blind. Pass `allow_no_match: true` only for a
  genuinely idempotent re-run — the response then carries `count: 0` and a
  `warning`. `count: true` and `dry_run: true` are exempt (zero is a
  legitimate answer for an introspection mode), as is a `line_ending`
  override, which rewrites the file even with zero substitutions. (That
  override exemption is single-op only — see the `ops` bullet above.) A real
  write always reports `count`, so no follow-up `count: true` call is needed
  to confirm how many substitutions landed.
- **Writes that should be guarded** — pass `validate: [{ "selector":
  "line-contains:N", "value": "..." }]` to refuse the write if the file is
  not in the expected state.
- **Globs / recursion** — `tpu_find` and `tpu_copy_file` accept glob
  patterns and tolerate inaccessible directories by emitting warning
  records (configurable via the `on_error` argument). To search a directory
  tree with `tpu_find`, pass the directory as `path` and the filename
  pattern as `glob` (e.g. `path: "q:/src/foo/.scratch", glob: "**/*.ndjson"`)
  — this is the `find DIR -name PAT` shape and is the only way to recurse
  into an absolute directory.
- **Dependency-free templating** — `tpu_render_file` substitutes
  `{{NAME}}`-style tokens. Use `\{{` to emit literal braces.

### Escape-sequence hazard (JSON transport)

MCP arguments travel as JSON strings. In JSON, `\n` **is** a real newline —
a literal backslash-n in the file requires `\\n` on the wire. Under-escaping
is easy for an agent to do because it "sees" the target source text, not
the JSON transport, and the damage is invisible: the string is already
decoded to a real newline *before* `tpu_write_file` / `tpu_append_file` /
`tpu_replace_in_file` / `tpu_edit_file` ever runs, so no flag on the tool
call can distinguish "intended literal `\n`" from "intended real newline" —
no server-side option can undo a JSON decode that already happened.

tpu does not add a second layer of its own: every text payload is written
verbatim, so a correctly JSON-escaped string always lands byte-for-byte.
(`tpu_replace_in_file`'s `expand_escapes: true` is the sole exception, and
it is opt-in — leave it off unless you deliberately double-escaped.) The
residual hazard is purely in getting the JSON escaping right.

**The fix**: when a payload (`content`, `pattern`, `replacement`, or an
edit op's `data`) contains backslash escapes, embedded quotes, or anything
not certain to be JSON-escaped correctly, set the matching `*_format`
argument (`content_format`, `pattern_format`, `replacement_format`, or an
op's `data_format`) to `"base64"` and send the exact bytes base64-encoded.
Base64's alphabet has no backslashes, so there is no escaping decision to
get wrong — this makes the whole class of bug impossible rather than just
less likely. `"hex"` works the same way; avoid `"encoded"` for this purpose
since it is itself a backslash-escape codec and re-introduces the hazard.

**Safety net**: `tpu_replace_in_file` also echoes a compact changed-region
preview of every small real write by default (no `diff:true` needed — see
`echo_max_lines`), so a corruption like this is visible immediately in the
same turn instead of requiring a follow-up read. This echo is cheap
regardless of file size (it never clones the whole file); pass `diff:true`
for a full old/new unified diff instead.

### Concurrent edits — don't silently clobber (`content_version` / `if_match`)

Copilot may issue several tool calls against the same file in quick
succession. A blind `tpu_write_file` (or a `tpu_edit_file` at line numbers)
whose payload was computed from an earlier read can silently overwrite an
edit that landed in between — a lost update.

Every read (`tpu_read_file`, `tpu_read_head`, `tpu_read_tail`, `tpu_read_file_escaped`)
reports a `"content_version"` on its invocation-header line (a content digest
that changes whenever the file's bytes change), and every successful write
stamp reports the new `"content_version"`. A read MAY omit the token when the
file changed while it was being read (so it can't be guaranteed to describe
the bytes returned) — treat a missing token as "re-read before relying on a
version".

When you mutate a file based on content you previously read, pass that token
as `if_match` on `tpu_write_file` / `tpu_edit_file` / `tpu_replace_in_file` /
`tpu_append_file`. If the file changed since you read it, the call is
REFUSED with `{"status":"conflict",...}` (surfaced as an MCP error,
`isError: true`) and the file is left unchanged, instead of clobbering the
other edit; then re-read, rebuild your change against the current content,
and retry with the new `content_version`.

Prefer a narrow `tpu_replace_in_file` over a full-file `tpu_write_file` when
you can: a replace operates on the file's current bytes, so it is far less
prone to lost updates in the first place.

### Tool output format

Every tool response uses a **mixed format**: a JSON invocation header,
a content-type-dependent body, and (for most tools) a JSON status trailer.
Not every line is JSON — read tools and `find` return raw content
between the header and trailer.

- **Line 1** — invocation header:
  `{"reason":"x-tpu-mcp-invocation","tool":"tpu_NAME","args":{...}}`
  Large `content`/`replacement`/`template` fields appear as `"<N bytes>"` placeholders.
- **Mutating tools** (write, replace, edit, append) — normal write:
  `{"status":"success","file":"...","mtime_epoch_ms":N,"size":N,"content_version":"..."}`
  (`content_version` is the digest of the just-written file — pass it as
  `if_match` on your next edit of this file; see "Concurrent edits" above).
  A `tpu_replace_in_file` whose `pattern` matched zero times is instead an
  error trailer naming the count, with the file left untouched — see
  "A replace that matches nothing is an error" above.
  Any of the six text-writing tools (`tpu_create_file` / `tpu_write_file` /
  `tpu_replace_in_file` / `tpu_edit_file` / `tpu_append_file` /
  `tpu_render_file`) may also carry `"eol_warning":"..."` — the write landed,
  but the resulting file's line endings do not conform (see the `eol_warning`
  bullet above).
  A `tpu_replace_in_file` batch (`ops`) additionally reports
  `"ops":[{"label":…,"count":N},…]` in every mode — real write, `count:true`,
  and `dry_run:true` alike — and omits the changed-region echo.
  Every `tpu_replace_in_file` reply also carries `"line_endings"`
  (before/after census plus `normalized`), and `"changed_line_details"` when
  asked for — see "Verifying a replace" above.
  Preview modes do not stamp the file and return a reduced trailer:
  `diff:true` adds unified diff lines before the status (full stamp still present for write/replace/edit).
  `dry_run:true` (replace only): optional diff lines, then `{"status":"success","changed":true|false,"would_write":true|false}`
  — the two are the same value; prefer `would_write`, which is the name every
  preview mode uses.
  `count:true` (replace only): `{"status":"success","count":N,"would_write":true|false}`.
  `append diff:true`: diff lines when the text differs, then `{"status":"success","file":"...","changed":true|false,"would_write":true|false}`
  — both are the byte-level answer, so a `line_ending` override that rewrites
  every terminator reports true even though the diff (taken in LF space) is
  empty.
  `tpu_replace_in_file` on a real write additionally reports `"changed_lines":N` in the status —
  the sum, over every match, of `(old span line count) + (new text line count)`; this is a
  cheap per-match total, NOT a deduplicated count of unique file lines, so two matches on the
  same line each contribute their own share and can push N above the file's actual line count —
  and, as long as N is at most `echo_max_lines` (default 5), automatically prepends a
  compact changed-region preview (unified-diff-style hunk headers, new lines only — no
  full-file diff) even without `diff:true`; a larger change instead adds
  `"diff_omitted":true` (pass `diff:true` for a full old/new unified diff regardless of size).
- **Structured tools** (count_file, stat_file, copy_file, render_file,
  setup+target, doctor) — result line
  `{"reason":"x-tpu-mcp-result",...}` followed by `{"status":"success"}`.
- **Read tools** (tpu_read_file, tpu_read_head, tpu_read_tail, tpu_read_file_escaped) — header then raw content; no JSON trailer on success.
  The header line usually carries a `"content_version"` token for this file (see "Concurrent edits" above); pass it as `if_match` when you later edit the file. It may be absent if the file changed mid-read — re-read to get a usable token.
  **Exception** — `tpu_read_file_binary` with a non-empty `hash` arg acts like a structured tool:
  `{"reason":"x-tpu-mcp-result","encoding":"bytes-base64","content":"<base64>","hashes":[...]}` followed by `{"status":"success"}`.
  Without `hash`, `tpu_read_file_binary` returns header + 7-bit-clean escaped bytes (no trailer).
- **Find tool** (find) — header, then matching lines as plain text, then `{"status":"success","warnings":[...]}` trailer.
- **Errors** — `{"status":"error","message":"..."}` as the final line;
  `isError: true` in the MCP wrapper.

### When a file looks corrupted (mojibake)

Symptoms: `Ã©` where `é` should be, `â€"` where `—` should be, `â"€` instead
of `─`, stray `Â ` before numbers, `ð\u009f...` blobs instead of emoji.
This is *mojibake* — text that was decoded in the wrong encoding and then
re-encoded as UTF-8. It is almost always caused by a non-tpu writer round-
tripping the file through the OS code page (PowerShell `Get-Content` /
`Set-Content` / `Out-File` / `>` / `Add-Content`, a misconfigured editor,
a generator that assumed ASCII).

Workflow:

1. **Diagnose**: call `tpu_doctor` with the suspect file (or the
   surrounding directory / glob). It returns a JSON report listing every
   flagged file, its detected encoding, per-pattern match counts, exact
   line/column locations, and whether a one-layer "peel" repair would
   strictly improve the file (`peel_suggested: true`).
2. **Identify the offender**: when a file is corrupted in a git repo, run
   `git log -p -- <file>` (or `git blame -- <file>`) to find the
   introducing commit. The commit reveals which tool wrote the damage so
   you can stop the leak at the source rather than only repairing
   downstream.
3. **Repair (conservative)**: call `tpu_doctor` again with
   `fix: "peel"`. Only files whose peel produces *strictly fewer* mojibake
   matches are rewritten; the prior content is preserved at `<file>.bak`.
   Re-run `tpu_doctor` after the repair to confirm the report is clean.
   When a flagged file's peel is declined (`peel_suggested: false` despite
   having `mojibake_matches`), `peel_declined_reason` explains why — e.g.
   the peel would itself produce invalid UTF-8, or would not reduce (or
   would increase) the match count, typically because other legitimate
   multi-byte UTF-8 text elsewhere in the file would be corrupted by a
   whole-file reverse-decode. That file needs manual repair; don't treat
   the unset `repaired` flag as a tool failure.
4. **Don't paper over it**: if a file legitimately contains mojibake
   digraphs (test fixtures, regex sources, documentation about mojibake),
   add the line `encoding-check: allow-mojibake` (typically inside a
   comment) — `tpu_doctor` and the write-time guard will honour the
   opt-out (it is never counted toward `total_issues` or exit-code
   failures). This is **not** silent, though: if the file would otherwise
   have been flagged, it still appears in `tpu_doctor`'s `files` array with
   `mojibake_marker_suppressed` (and/or `replacement_char_marker_suppressed`)
   set to the count that was hidden, and the top-level
   `total_marker_suppressed` reports how many files that applied to across
   the whole scan. The marker covers mojibake and replacement-character
   diagnostics only — a git line-ending mismatch is a separate concern and
   is still reported for a marked file. A file with the marker but genuinely
   nothing to suppress
   is omitted entirely, same as any other clean file. If you see a nonzero
   `total_marker_suppressed`, don't assume the marker was placed
   correctly — a file that merely *discusses* the marker string in prose
   (rather than opting out real, adjacent corruption) will also suppress
   whatever mojibake happens to be nearby, since the marker is a
   whole-file substring match, not scoped to a region.

The write-time guard in `tpu_write_file` / `tpu_append_file` /
`tpu_replace_in_file` / `tpu_edit_file` already refuses to *introduce* new
mojibake (pre-existing damage passes through). If you genuinely intend to
write curated mojibake fixtures, pass `allow_mojibake: true`.

### Git worktree encoding and line endings

For files in a Git worktree, TPU automatically discovers the nearest repository
and resolves `.gitattributes` with gitoxide. `working-tree-encoding` controls
decoding, strict re-encoding, and BOM policy. `text`/`eol` attributes and
`core.autocrlf` / `core.eol` determine a definite working-tree line ending when
Git provides one.

Discovery and open repository handles are cached per tool operation, so a glob
rooted above multiple repositories opens each worktree at most once. Caches are
refreshed between operations so repository and configuration changes are
observed. `git_root` remains a legacy read-advisory hint; encoding and mutation
policy use nearest-repository discovery.

Policy is resolved independently for each path as it is processed. Multi-file
operations do not snapshot or lock `.gitattributes` for their full duration.
Concurrent attribute edits may therefore cause paths resolved before and after
the edit to use different policies; resolution failures remain per-file errors
rather than silent defaults.

1. **Read**: text tools decode using `working-tree-encoding`;
   `tpu_read_file`, `tpu_read_head`, and `tpu_read_tail` also prefix a `note:`
   when on-disk endings disagree with Git's expectation.
2. **Write**: text mutations strictly re-encode in the declared worktree
   encoding, enforce its BOM rules, and normalise all endings when Git supplies
   a definite convention. An explicit `line_ending` takes precedence.
   **Exception:** line-mode `tpu_edit_file` is *targeted* — it rewrites only the
   lines it touches and preserves every other line's original terminator, so it
   re-ends only edited / inserted / appended lines rather than the whole file
   (see the `tpu_edit_file` bullet above). It still enforces the required BOM.
3. **Report / repair with doctor**: `tpu_doctor` lists mismatches with an
   `eol_mismatch` object, whose `actual` names the *offending* ending rather
   than the dominant one — a mostly-LF file with a few CRLFs is still flagged.
   `fix: "eol"` normalises endings only; `fix: "all"` also peels mojibake.
   Repairs are atomic, retain a `<file>.bak`, and support UTF-16. Each file
   reports `mojibake_repaired`, `eol_repaired`, and their union `any_repaired`,
   so a successful EOL fix is never misread as a no-op from the legacy
   mojibake-only `repaired` field.

### File encoding

When you must fall back to PowerShell, never round-trip non-ASCII files
through `Get-Content` / `Set-Content` — read and write via
`[System.IO.File]::ReadAllBytes` / `WriteAllBytes` and validate with
`tools/check-encoding.ps1` afterwards.
<!-- tpu-mcp:setup:end -->
