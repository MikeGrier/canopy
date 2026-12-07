---
description: 'Rules for repository documents: 7-bit ASCII planning and design docs, clickable cross-references, CHECKLIST hygiene (milestones, stubs, archive anchors, permalinks), design notes and sessions, timelines, and keeping derived information out. Load whenever a markdown document is written or edited, and when planning work into a checklist.'
applyTo: '**/*.md'
---

# Repository documents

## 7-bit ASCII only in Copilot-maintained planning and design docs

Every Copilot-maintained planning and design document **must contain only 7-bit
clean ASCII** (every byte in `0x00`-`0x7F`; no code point above `U+007F`). This
governs:

- checklist files: `CHECKLIST.md`, `CHECKLIST-<feature>.md`,
  `COMPLETED-CHECKLIST.md`;
- plan indexes: `PLANS.md`, `COMPLETED-PLANS.md`;
- design docs: `DESIGN-NOTES.md`, `DESIGN-NOTES-*.md`, `DESIGN-RATIONALE.md`,
  `DESIGN-INSTRUCTIONS.md`, any other `DESIGN-*.md`, and every file under a
  `design-sessions/` directory;
- the test-tracking siblings `UNRESOLVED-TEST-FAILURES.md` /
  `RESOLVED-TEST-FAILURES.md`.

Why: non-ASCII punctuation in these files has repeatedly been round-tripped
through the wrong code page by some tool and corrupted into multi-layer mojibake
that is expensive to detect and repair. 7-bit ASCII round-trips cleanly through
every editor, code page, and shell, so this class of damage cannot recur.

Write ASCII spellings instead of the non-ASCII characters that tend to appear in
prose (described by name + code point so this rule file stays ASCII too):

- em dash (U+2014) / en dash (U+2013)  ->  `--`, or a single `-`
- right arrow (U+2192)  ->  `->`  ;  left arrow (U+2190)  ->  `<-`
- set membership (U+2208)  ->  the word `in`
- multiplication sign (U+00D7)  ->  `x` or `*`
- curly quotes (U+201C/U+201D/U+2018/U+2019)  ->  straight `"` / `'`
- horizontal ellipsis (U+2026)  ->  `...`
- non-breaking space (U+00A0)  ->  a normal space (U+0020)
- any other code point above U+007F  ->  its ASCII equivalent or a short word.

Apply this to the content you author or edit in these files going forward.

## Markdown cross-references must be clickable links

Every time a project document (CHECKLIST.md, COMPLETED-CHECKLIST.md, PLANS.md,
COMPLETED-PLANS.md, DESIGN-NOTES.md, DESIGN-RATIONALE.md, COMPONENT.md, README.md,
design-session files, or any other repository markdown file) **mentions another
markdown document by name, that mention MUST be written as a clickable markdown
link with a relative path** — never as bare text and never as an inline-code
filename. This lets a reader Ctrl+Click (Cmd+Click) the reference in VS Code to
open the target document.

Rules:
- **Relative paths only**, resolved from the directory of the *referencing*
  file. A sibling document in the same directory is `[NAME.md](NAME.md)`; a
  document in another crate is `[NAME.md](../<other-crate>/NAME.md)`. Do **not**
  use absolute paths, `file://` URIs, or workspace-root-relative paths unless a
  relative path is impossible.
- **The link text is normally just the document's file name** (e.g.
  `[DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md)`), so the reader still sees
  which file is meant. Any qualifier that disambiguates *which* copy (e.g.
  "acadia's", "this crate's") stays as prose **outside** the link.
- **Verify the target exists** before writing the link, so links are never
  broken on creation. Links also break *later*, when the target is deleted or
  renamed -- see "Retiring a file: repoint live references, leave historical
  ones alone" under CHECKLIST file hygiene for which references to repair and
  which to leave as history.
- **When a reference points at a specific decision ID or heading**, keep the ID
  as inline code *after* the link (e.g.
  `[DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) → `D300``). Linking to the
  heading anchor (`...DESIGN-NOTES.md#d300----anchored-artifact-reads`) is encouraged when the anchor
  slug is known to be correct, but linking to the file is always acceptable.
- **A reference to a checklist item never uses its live position** (`M13-2`), which is
  renumbered whenever the plan changes -- see "Item positions renumber; links to an item never use
  a live position" under CHECKLIST file hygiene.
- **This applies to references to non-markdown repository files too** (source
  files, `Cargo.toml`, JSON grafts) whenever the intent is "go look at this
  file" — make them relative-path links as well. Inline code without a link is
  reserved for symbols, identifiers, and snippets, not for file references the
  reader is expected to open.
- When **editing or adding to an existing document**, convert any bare or
  inline-code markdown-document references you touch into links as part of the
  edit; do not leave new non-linked cross-references behind.

## CHECKLIST file hygiene

CHECKLIST files are **action-only**: they contain pending, in-progress, and recently
completed (`[x]`) items awaiting migration to `COMPLETED-CHECKLIST.md`. Completed items
must be moved to `COMPLETED-CHECKLIST.md` when a group is fully done (see below), with one
exception: a **large** completed item is moved *immediately* and replaced in place by a
one-line **stub-with-link** (see "Completed-item stubs (move-with-link)" below). Apart from
those single-sentence stubs, never leave historical records, prose summaries, rationale, or
context in a CHECKLIST file.

Checklists for work more than 2-3 items long should be organized into milestones.
Milestones should generally be sized to about 5 work items (suggestion, not a rule) and
should end with integration tests when possible.

At the end of every milestone, the following steps are **implicit** and must NOT be written
as checklist items:

1. **Build the default workspace (no warnings), both debug and release.**
   Fix **all** warnings that appear, even those unrelated to the milestone's
   changes. This is an ordinary (incremental) build — do **not** discard build
   artifacts first; we no longer force a clean rebuild to re-emit warnings. The
   exact commands depend on the language toolchain — see the language-specific
   instructions for the mapping (for Rust this is `cargo check --all-targets` and
   `cargo check --all-targets --release`; the Rust pre-commit gate is stated inline in
   this file).

   **Scope = the default workspace, NOT every member.** "The default workspace" is the
   set of crates the build tool selects when given no explicit package/scope flag (for
   Cargo: the `default-members` list). This workspace currently declares no
   `default-members`, so the default set is every member. If a member is ever excluded
   from the default set because it is expensive to build (for example, a crate with a
   large codegen build script), that exclusion is intentional and must be respected.

   **Do NOT broaden the scope to all members.** For Cargo specifically: run plain
   `cargo check --all-targets` (which honors `default-members`). **Never add
   `--workspace`** (nor enumerate every package with repeated `-p`) for a
   milestone-boundary build — doing so overrides `default-members`, drags in the
   intentionally-excluded slow crates, and has previously caused builds to appear to
   hang. `--all-targets` (tests/examples/benches) is fine and expected; `--workspace`
   (all members) is not.
2. **Test only the in-scope crate / source-component**, not the whole default workspace. For a
   milestone that changed a TLA+ spec this includes its probes (see "TLA+ / TLC" in
   [tla.instructions.md](tla.instructions.md)).
3. **Build the in-scope crate's documentation, and resolve every broken link it reports.**
   For Rust this is `cargo doc -p <crate> --no-deps`, and the gate is specifically rustdoc's
   **`unresolved link`** class: a doc comment naming an item that does not resolve.

   **Why this is a gate and not tidiness.** A link like ``[`Store::write_document`]`` is a claim
   that the API exists. When the item is deleted, the claim becomes false and the doc starts
   lying -- but **`cargo check` and `cargo clippy` say nothing about it**, so it survives every
   other gate in this list. That is not hypothetical: retiring the partition tree left the canopy
   crate docs advertising two deleted methods and a deleted error variant, and they were found
   only because someone happened to run `cargo doc` by hand while editing the same comment.

   **Scoped to the crate you are working in, deliberately.** Other crates carry unresolved links
   today, so a repository-wide form of this gate would fail on work that has nothing to do with
   them. Scoping it to the in-scope crate -- the same scope rule step 2 already uses for tests --
   means the debt is cleared by whoever is already in that code, and never blocks unrelated work.

   **Not gated (yet):** rustdoc's other classes -- `redundant explicit link target`, and public
   documentation linking to a private item. Both are worth fixing when you see them; neither makes
   a document assert something untrue, which is what earns a gate. **Generated code is exempt**,
   as everywhere else in these instructions: a `.proto` comment rendered into Rust can trip
   rustdoc's HTML lint, and the fix belongs in the `.proto` if anywhere.
4. **Sync with origin**: `git fetch`, then rebase the current branch onto the updated
   upstream tip (`git rebase <upstream>`, no flag) or merge it (`git merge --no-edit`),
   resolving any conflicts, then push.
   Pushing is permitted at milestone boundaries without further confirmation; outside
   milestone boundaries, follow the standard "ask before pushing" rule.

These are standard procedure, not work items. Checklists contain only substantive work.

Work items in a milestone must be self-contained and all work items must be in dependency order.

### Blank line between multi-line items

**Separate multi-line checklist items with a blank line** so the division between one item and the
next is visible at a glance. A *multi-line item* is any `- [ ]` / `- [x]` whose body wraps onto
continuation lines or carries a nested sub-list — the "big work items" (a milestone's real
deliverables, an item with a `**Gap:**` / `**Target:**`-style body, a done-note, a decision
write-up). Two such items run together with no separator make it hard to see where one ends and the
next begins.

- **Required between** adjacent multi-line items (and between a milestone's last item and the next
  `## ` milestone heading).
- **Not required between** consecutive **single-line** items — a compact run of one-liners may stay
  dense (a blank line there is optional, never wrong).
- **Never within** an item — its own continuation lines stay contiguous; the blank line goes only
  *between* items.

```
- [ ] **ITEM-A** — a short one-liner.
- [ ] **ITEM-B** — another one-liner.

- [ ] **ITEM-C** — a big item whose body wraps onto continuation lines
  with **Gap:** / **Target:** prose.

- [ ] **ITEM-D** — the next big item, clearly divided from ITEM-C by the blank line above.
```

Repository-wide standard for all `CHECKLIST` / `COMPLETED-CHECKLIST` files. Apply it to items you
create or edit from now on; there is **no** obligation to reflow existing checklists.

### Checked means done — the move-or-spawn rule for deferred work

A checklist item is checked `[x]` **only when its own action is finished**. "Decided to defer,"
"does not apply yet," "no action needed now," or "kept open by a reserved field" is **not**
completion, and must never be recorded by checking the box while leaving the item sitting in a
milestone it does not belong to. Conflating *deferred* with *done* — and leaving post-deliverable
work parked in an early milestone — is the recurring defect this rule exists to stop. Every time
you are about to check, skip, or defer an item, first decide which case you are in:

- **There is still an action to take in *this* milestone** → leave the item **unchecked**. It is
  pending work and stays open until that work is done.
- **There is no action to take in this milestone** → the item does **not** belong here. Do one of:
  1. **Move** the item to the milestone in which it will actually be acted upon (use the `M{n}+` /
     `M∞` notation below when that milestone is not yet numbered), **or**
  2. If a real action *was* completed here that merely **spawns** later follow-up — e.g. a design
     decision recorded in a design milestone that implies later implementation, or an ABI-freeze
     obligation met by reserving a field whose *behavioral* decision is deferred — check the item
     `[x]` for the part that is genuinely done **and create a new work item for the follow-up in
     the correct (later) milestone in the same commit.** Never let the follow-up survive only as
     prose in a design note or a "Tracking" paragraph; that violates *design notes are not a work
     queue*.

The post-condition is mechanical and must hold after you touch any item: **no checklist contains a
checked item whose remaining work is unscheduled, and no milestone contains a no-action item that
belongs to a different milestone.** A deferred item is therefore *always* either moved, or replaced
by a checked-plus-spawned pair — never silently checked in place.

### Milestone naming for future and horizon work

Work is often gated on a deliverable that is not yet a concrete numbered milestone. Do not park it
as an unchecked item in the current milestone (that falsely implies the current milestone is
incomplete), and do not invent a fake number. Use one of two explicit placeholders, both visually
distinct from real milestones (`M1`, `M2.3`, …):

- **`M{n}+`** — read "after milestone *n*" — for work gated on a *specific* deliverable. Example:
  `M1+` = "to be done in some milestone after M1." The `+` names the gating milestone, sorts
  immediately after `M{n}`, and is an explicit **placeholder that graduates** to a real number once
  that later milestone is authored.
- **`M∞`** — read "the horizon" — a single terminal bucket per checklist for genuinely **ungated**
  "someday/maybe" work with no identified predecessor deliverable.

Items in `M{n}+` / `M∞` are **parked, not pending**: they are not open obligations of any current
milestone, and the milestone that unblocks them **pulls them in (graduates them to a numbered ID)**
when it is authored. Rejected alternatives, recorded so they are not re-proposed: `M.Next`
(relative and ambiguous — "next" relative to which milestone? — and two files' `M.Next` mean
different things); `M{n}.5` (implies a *defined* intermediate milestone and collides with the
`RC-1.1` decimal sub-step notation); a bare `Backlog` / `TODO` (loses the gating deliverable and
does not sort with the milestones). `M{n}+` keeps the gate visible and graduates cleanly; `M∞` is
the catch-all when there is no gate.

### Item positions renumber; links to an item never use a live position

A checklist item's position -- `M13-2`, `M13-2.1`, `G-1` -- says which milestone it is in and where
it falls in dependency order. **Renumber open items freely** whenever the plan changes: an item
inserted, reordered, split or merged. Do not leave gaps, keep out-of-order numbers, or add
`(was ...)` notes to protect old citations. **A checked item is never renumbered**, so its position
is frozen the moment it completes. Within one checklist, prose may name a sibling by position
("after M13-2"); renumbering updates those mentions in the same edit.

The hazard is a link from another document to an **open** item, which renumbering silently makes
wrong; renumbering one milestone once forced edits to footnotes in committed design notes for
exactly that reason. The archive anchor needs no naming, so moving items to the archive never does:

- **Archive anchor -- every archived item, derived, never chosen.** The archive heading's anchor is
  the item's frozen position, lowercased with periods removed (`M13-2` -> `m13-2`, `FL-D9.6` ->
  `fl-d96`); if the archive already holds that anchor, append the completion date
  (`m13-2-2026-12-04`). It is stable because the archive is append-only and the position frozen.
- **Permalink -- a mnemonic anchor that survives renumbering.** An HTML anchor placed right after
  the checkbox, `- [ ] <a id="recovery-early-end"></a>**M13-2** -- ...`, or first in a milestone
  heading, `## <a id="recovery-view-proof"></a>M13 -- Prove the recovery view sound`. It is
  **mnemonic, not numeric**: lowercase kebab-case, two to five words naming what the item delivers,
  never a position in disguise (`m13-2`, `m132`), unique among the component's `CHECKLIST*.md` and
  `COMPLETED-CHECKLIST.md`. It never changes and is never reused, survives every renumbering, and
  goes with the item into its stub and its archive heading.
  - **Best practice: give one when you create a milestone or a work item.** That is when its
    purpose is clearest and naming it costs least, and it means a later citation never has to stop
    and name it first. Skip it only for a reason you can state: a sub-step, a one-line item that
    will migrate with its group, or an item expected to be merged into another before anything
    cites it.
  - **Required before another document cites an open item that has none** -- a design note, a
    design session, another checklist, a PLANS file or a cross-component callout.
  - **Not retrofitted.** Milestones and items written before this practice get one only when the
    requirement above applies.

**A cross-document reference never uses a live position.** It links an open item by its permalink,
with the permalink as the link text (`[recovery-early-end](CHECKLIST.md#recovery-early-end)`), and
an archived item by its permalink if it has one, otherwise by its archive anchor. Completing a
cited item changes only the file part of each link (`CHECKLIST.md` -> `COMPLETED-CHECKLIST.md`),
because the permalink goes with it.

- **Merging items:** the survivor keeps every merged item's permalink
  (`<a id="a"></a><a id="b"></a>**M13-1** -- ...`), so a link to either still resolves.
- **Splitting an item:** the part that keeps the item's intent keeps its permalink.
- **Older records:** archive entries and committed citations written before this rule keep the
  anchors and numbers they were written with. A live citation of an open item by position is
  converted to a permalink when the citing text is next edited, or when a renumbering would
  otherwise make it wrong, which is a plainly wrong fact and so a permitted correction even in a
  committed design note.

### Completed-item stubs (move-with-link)

To keep the active checklist navigable without losing the in-place spine of "what we recently
did," a **large** completed item is relocated to `COMPLETED-CHECKLIST.md` the moment it is done
(rather than waiting for its whole group to finish) and a one-line **stub** is left in its exact
place, in dependency order. "Large" means the item's full text is **longer than 100 characters**
*or* it has sub-items. Short, single-line items are **not** stubbed — they stay checked in place
until their group migrates wholesale, exactly as before.

When a large item completes:

1. **Move** the item into `COMPLETED-CHECKLIST.md`, under the current `## Moved YYYY-MM-DD — …`
   date group, as a `###` heading that **opens with its archive anchor**, preceded by its permalink
   if it has one (see "Item positions renumber; links to an item never use a live position"), then
   repeats the stub's one-sentence summary, then an inline completion stamp:

   `### <a id="m13-2"></a>M13-2 — <same one-sentence summary as the stub>. *(completed YYYY-MM-DD HH:MM:SS UTC±hh:mm)*`

   or, for an item with a permalink,
   `### <a id="recovery-early-end"></a><a id="m13-2"></a>M13-2 — ...`.

   The **HTML anchor — not the heading's auto-generated slug — is the link target**, so the
   descriptive heading text can be arbitrarily long without changing or breaking the anchor. VS
   Code resolves `#m13-2` to the `<a id>`; the markdown `{#id}` attribute syntax does **not** work
   in VS Code's default engine, so always use the HTML anchor. Get the timestamp fresh from
   `Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"`. The verbatim item body
   **may** be reproduced under the heading when it carries reasoning recorded nowhere else, but is
   **not required** when the authoritative text already lives in a DESIGN-NOTES decision or a
   design-session — in that case add a one-line pointer to it instead.
2. **Replace** the item in place with a single-line stub of the form:

   `- [x] **<ID>** — <one-sentence summary>. → [completed YYYY-MM-DD](COMPLETED-CHECKLIST.md#<archive-anchor>)`

   linking the archive anchor. An item with a permalink keeps it on the stub
   (`- [x] <a id="<permalink>"></a>**<ID>** — ...`), so a citation written while the item was open
   still resolves until it is repointed. The stub's summary and the
   heading's summary are written to **match**. Preserve the
   stub's original indentation if the item was nested. The summary is written **once** at move
   time and the archived heading is **immutable thereafter** (the archive is append-only history),
   so neither the summary nor the link target can drift.

**Never** use a line-number fragment (`#L123`) as the link target — list items shift, headings
do not; anchor only to the heading's `<a id>`. When a milestone finally completes, its remaining
stubs migrate (are deleted) with the group as usual: a stub carries no information not already in
the archive, so nothing is lost.

### Sub-step notation

When a checklist step is broken into sub-steps, always use decimal notation: `RC-1.1`, `RC-1.2`,
`RC-1.3`, etc. (or whatever prefix is in use). Never use lettered sub-items (`RC-1a`, `RC-1b`) or
nested bullet lists to represent sub-steps. This applies both to CHECKLIST files and to any inline
step breakdowns described during planning. Sub-step numbers are positions like any other: renumber
them when the breakdown changes, and give a permalink to a sub-step that another document cites
("Item positions renumber; links to an item never use a live position").

When a group of related items is fully complete:
1. Move the completed group to `COMPLETED-CHECKLIST.md` in the same directory.
2. Prefix the moved block with a heading: `## Moved YYYY-MM-DD — <brief description of what was done>`.
   Every moved item gets its archive anchor, and keeps its permalink if it has one ("Item
   positions renumber; links to an item never use a live position"), so a citation can link to the
   item itself rather than to the file.
3. `COMPLETED-CHECKLIST.md` is **append-only**; always add new groups at the bottom.
4. Leave only the remaining pending or in-progress items in the source `CHECKLIST.md`.

Named feature files (`CHECKLIST-<feature>.md`) should be **deleted entirely** once all items are
complete. Move their content to `COMPLETED-CHECKLIST.md` in the same directory before deleting.

### Retiring a file: repoint live references, leave historical ones alone

Deleting a file breaks every link that pointed at it. **In the same commit that retires a
checklist, repoint the references to it** -- otherwise they rot silently and nobody notices,
because nothing in the build checks a markdown link. Six retired checklists in this repository
accumulated broken links exactly this way before anyone looked.

References split into two populations, and the split is what makes this cheap:

- **Live references are repaired.** Anything outside the archive: `DESIGN-NOTES.md` at every
  level, `PLANS.md`, other `CHECKLIST` files, `README.md`, `FOUNDATIONS.md`, **and rustdoc
  links in `.rs` sources** -- doc-comment links rot the same way and additionally render broken
  in generated docs, so grep the source, not just the markdown. Where the target goes, and
  whether the link *text* changes with it, depends on why the file went away -- see the two
  cases below.
- **Historical references are left exactly as they are.** `COMPLETED-CHECKLIST.md`,
  `COMPLETED-PLANS.md`, and `design-sessions/` record the paths as they stood when each entry
  was written. A link there that no longer resolves is the record being faithful, not the record
  rotting. Do **not** edit them -- that is what append-only means here, and it is why retiring a
  file needs no tombstone or redirect stub to protect the archive.

**Retired because complete, or folded in while still open?** The two read differently, and
using the wrong one produces a link that is either false or misleading:

- **Retired because complete.** The items are in `COMPLETED-CHECKLIST.md` and the prose
  referring to them is *historical* ("delivered in X", "scheduled by X"). Retarget to the
  archive and **keep the link text naming the retired file**, so the sentence still says what
  was true when it was written.
- **Folded into another checklist while still open.** The items moved to a live file and the
  prose is *present tense* ("tracked in X", "that work is X", "the counting is X's"). Here
  link text naming a deleted file is not history, it is a false statement pointing a reader at
  a file that does not exist -- so **text and target both become the new file**. State the
  fold-in in the destination file's header, and mark the source `(retired)` there as inline
  code rather than a link.

**The same split governs renames**, not just deletions: update every live reference to the new
path and leave the archive pointing at the old one.

Record the retired file in `COMPLETED-PLANS.md` as plain text marked `(retired)` -- not as a
link, since the target no longer exists.

**No automated link checker exists in this repository yet**, so verify every link you add
or repoint by hand. A wrong relative depth (`../../` from `crates/<c>/src/` reaches
`crates/`, not the repository root) is as broken as a missing file and is the easiest way to
introduce one, by copying a link between files at different depths. Where an example link is
illustrative rather than navigable, write it as inline code.

## Design note files

Any directory in the repository may have a DESIGN-NOTES.md file.

The DESIGN-NOTES.md file should record design decisions about the code in that directory and its children.

If a decision should be recorded, it should be recorded in a DESIGN-NOTES.md file. The DESIGN-NOTES.md
file to use is either the DESIGN-NOTES.md file in the source-component directory which should be created
if it does not already exist, or if there is an already existing DESIGN-NOTES.md file in any ancestor
directory between the file being changed and the source-component root, use that one instead.

### What to include

The design note files should include anything that a future developer should or may want to know about the
code to help them "get up to speed" or diagnose interesting or bad behaviors.

### What not to include

Like with code comments, don't include super obvious things.

Example: A query processor design note must describe its intent and unique approach in a paragraph, not provide a comprehensive tutorial on the underlying technology or theory. It may include links to external resources for further reading, but should not attempt to teach the reader about query processing in general.

### Three-tier design documentation

Source-components with substantial design history should separate current decisions from
historical rationale using three tiers:

- **Tier 1: `DESIGN-NOTES.md`** — Current canonical decisions. Contains decision indexes,
  compact detail sections stating what was decided and why. Every paragraph must answer
  "what is the decision?" or "what constraint forced this choice?" — not "what else did
  we consider?" Content that answers the latter belongs in Tier 2.

- **Tier 2: `DESIGN-RATIONALE.md`** — Historical record of how decisions were reached.
  Alternatives considered, prior art, design session summaries, evolutionary reasoning.
  Cross-referenced by decision ID from Tier 1. This file is consulted for "why" questions,
  not for forward implementation work.

- **Tier 3: `design-sessions/DESIGN-SESSION-<date>-<topic>.md`** — Raw design session
  transcripts, dated by session. Reference material, not routinely loaded. Stored in a
  `design-sessions/` subdirectory under the source-component root.

When recording a new decision, write to both Tier 1 and Tier 2 in the same commit.
**Never treat Tier 2 or Tier 3 as authoritative for current decisions.** If there is a
conflict, Tier 1 wins.

A source-component may have a `DESIGN-INSTRUCTIONS.md` file specifying additional design
rules — including how these tiers are used — for that component and everything below it.
When working in a directory, locate and follow the nearest `DESIGN-INSTRUCTIONS.md` in
that directory or any ancestor up to the source-component root. These directives are
binding for all work under that directory.

Not all source-components need all three tiers. Small components may have only DESIGN-NOTES.md.

### Design session files

When a design conversation produces extended discussion, exploration, or working-through of a
topic — beyond what fits in a Tier 2 rationale section — capture it as a design session file.

**When to create a session file:**
- The conversation explores a topic in depth over multiple exchanges
- The discussion covers alternatives, trade-offs, or implications that would be valuable
  context for a future reader trying to understand the design landscape
- The topic warrants a standalone record beyond the decision summary in DESIGN-RATIONALE.md

**Naming:** `DESIGN-SESSION-<YYYY-MM-DD>-<topic-slug>.md` (e.g.,
`DESIGN-SESSION-2026-04-06-task-floating.md`)

**Location:** `design-sessions/` subdirectory under the source-component root. Create the
directory if it does not exist. This prevents session files from accumulating in the
component's top-level directory.

**An open question in a session file must be reflected in a CHECKLIST.md.** A design session may
record open questions -- that is often the most valuable part of it -- but a session file is Tier 3
reference material that nobody is obligated to read, so a question living only there is orphaned by
construction. Every open question must therefore have a counterpart in a committed checklist: an
`ODI-n` item when it blocks definition, an ordinary work item when the work is describable and only
the answer is missing. The session keeps the full reasoning; the checklist carries the obligation.
Cross-reference the two so each can be found from the other, and when a question is answered, say so
in both places.

This is the "design notes are not a work queue" rule applied to sessions, and it is the case that
fails most quietly: a session's *decisions* usually graduate into DESIGN-NOTES.md, while its
*questions* sit in a numbered list that reads like a plan and schedules nothing.

**Content:** The session file should be a faithful record of the design discussion — the
reasoning, alternatives, and conclusions as they unfolded. It does not need to be polished
prose, but should be readable by a future developer. Include a brief summary at the top
noting which decisions (D-numbers) resulted from the session.

### Timelines in design documents

A **timeline** is a strict step-by-step account of one scenario: what happened, at which entity, in
what order. Write one whenever a scenario spans more than one process or more than one store,
because prose blurs exactly the thing that matters -- *which* component acted, and *whose* state
changed.

**Every timeline is laid bare, and is NEVER expressed as a delta of another one.** Writing
"identical to T1 through step 11, then ..." is forbidden however much duplication it saves. The
entire purpose of a timeline is that a reader sees the whole scenario in front of them without
reconstructing it from somewhere else; a delta makes the reader do the assembly, and a reader who
assembles it wrong gets an account that is plausible and false. **Duplication between timelines is
expected and is not debt.**

**One row per event, in order**, in a table with these columns:

| column | content |
|---|---|
| step | the ordinal **and** the step's stable id, both in this one column for density |
| actor | the entity the event happens *at* |
| event | what happened |
| durable effect | which store or file changed, or `--` when nothing did |

**`EXTERNAL` is a reserved actor**, for forces outside the system: a person killing a process, an OS
service manager starting one, a machine rebooting, a timer expiring. Naming these explicitly is most
of a timeline's value, because they are the events prose otherwise assumes away.

**The durable-effect column is not optional.** Naming which store changed is what keeps a
multi-store scenario honest, and it is the column that catches one component's state being mistaken
for another's.

**Every step carries a short stable id beside its number:**

- **2-5 characters**, a mnemonic component plus an optional trailing numeric component, **no
  separator** -- `SUB`, `ORD2`, `KILL`, `RCON`, `END2`.
- **The absence of a number is meaningful.** An unnumbered id is the only occurrence of that event
  in its timeline; `ORD1`/`ORD2` mark a repeat.
- **The same event takes the same id in every timeline it appears in.** That is what makes the ids
  worth having at all.
- Step **numbers are positional** and shift when a step is inserted; step **ids are stable** and are
  what every reference cites.

**Cross-timeline references use `T<n>.<ID>`** -- for example `T3.DROP` -- so a reference names both
the scenario and the step, and survives renumbering on either side. Cross-references are encouraged
in the surrounding commentary; they may **never** stand in for a step inside a timeline.

**State each timeline's evidentiary status**, using the same markers as the surrounding document:
`[verified]` (read out of the code), `[recorded]` (rests on a committed decision), `[projected]`
(derived from verified mechanics but never observed). **A projected timeline must never be allowed
to read like an observed one.**

### Design notes are a record of thought in time

**A design note records what was decided, and what was understood, at the moment it was
written.** That is its whole value. `DESIGN-NOTES.md`, `DESIGN-RATIONALE.md`, and every file
under `design-sessions/` are therefore **immutable once committed**, and the lifecycle below
is how they stay current *without* being rewritten.

**The only edits permitted to a committed design point** are corrections of a typo, a
grammatical error, or a plainly wrong fact (a misspelled symbol, a wrong file path, an
inverted "before/after"). Never update a design point because the design changed, because
better wording occurs to you, or because it reads as out of date. Not being current is not a
defect in a record of what was thought at the time — it is the record working.

#### 1. Superseding a design point — the banner goes at the TOP

When a decision is overtaken, **do not edit its body and do not append the correction to the
end.** Add a superseding banner as the **first thing inside the design topic**, immediately
after its heading and before its original text:

```
### D142 -- Both boundaries are rings

> **SUPERSEDED in part, 2026-09-21, by `D287`.** The dispatch-failure taxonomy below is
> two-way; it is three-way. Read `D287` before acting on anything in this decision.

<the original text, untouched>
```

**Position is the whole point, and it is not a style preference.** A reader -- or an agent
loading this file -- acts on a decision the moment it is read. A correction discovered at
the end arrives after the decision has already been applied, and a long decision may mean
it is never reached at all. Putting it first means the warning cannot be missed and its
application can be anticipated. This is a deliberate exception to the chronological
append-at-the-end form used by the observation logs (see "A recorded observation is never
revised" below): a log is read start-to-finish so its newest entry belongs last, while a
decision is jumped to and acted on, so its newest qualification belongs first.

State in the banner **what** is superseded (all of it, or a named part), **when**, and **by
which** decision id. A partial supersede must say which part, or the reader must diff two
decisions to find out.

#### 2. Retiring a design point — when the corrections outgrow it

**The trigger is volumetric: when the accumulated superseding banners and qualifications
exceed the design point they qualify, the design point is retired.** A decision that is
mostly caveats no longer communicates a decision, and each further banner makes it worse.

To retire it:

1. **Move the entire original text**, with all of its accumulated banners, to
   `DESIGN-NOTES-AGED-OUT.md` (Tier 2 and Tier 3 content moves to the aged-out file
   alongside its component's notes). Record the date of the move in `YYYY/MM/DD` format on
   the moved section. The moved text is not edited on the way out.
2. **Leave a broken-heart note in its place** -- a one-line tombstone, so the id never
   becomes a dangling reference and a reader arriving at the old location is routed rather
   than stranded. Use the ASCII marker `</3` (the design docs are 7-bit ASCII; the words
   matter more than the glyph):

   ```
   ### D142 -- Both boundaries are rings

   `</3` **Retired 2026/09/21.** Moved to
   [DESIGN-NOTES-AGED-OUT.md](DESIGN-NOTES-AGED-OUT.md). Replaced by
   [DESIGN-NOTES.md](DESIGN-NOTES.md) `D287`.
   ```

   The tombstone carries exactly two pointers: **where the old text went**, and **what
   replaces it**. If nothing replaces it, say that instead -- "Not replaced; the constraint
   it addressed no longer exists."
3. **Write the replacement as a new decision with a new id.** Never reuse the retired id.

#### 3. The replacement explains the design -- it never narrates the history

**Write the new decision as though it were the first one ever written on the topic.** State
what the design is and what constraint forced it. Do **not** write "instead of `D142`'s
two-way split, we now use three", "previously we thought...", "this replaces...", or any
other comparison to what came before.

Every design point stands as itself, in its own moment. A reader needs to understand the
system, not to be walked through the project's autobiography; a decision written as a diff
against a decision they have not read is strictly harder to act on. The history is not lost
by this -- it is preserved exactly where it belongs, in the immutable record and the
aged-out file, which is *why* that content is immutable in the first place. Carrying the
narrative forward into each successor duplicates the archive into the live document and
guarantees the live document decays.

The **tombstone** may name the predecessor, and the aged-out file's dated heading may name
the successor. That is the full extent of forward and backward linkage; it belongs in those
two places and nowhere else.

## Derived information does not belong in checked-in documents

**Do not write derived information into a repository document.** Derived information is
anything a tool recomputes on demand and that is true only of one moment: test counts and
pass/fail tallies ("3293 of 3294 passed", "431 run, 1 skipped"), timings, file sizes, line
counts, coverage percentages, benchmark throughput, warning counts, "clippy clean",
dependency versions, the number of call sites of a symbol.

It looks like diligence and is the opposite. Its costs are real and its value is close to
zero:

- **It has no lasting value.** A reader a year later cannot act on "3,294 tests passed". The
  suite is a different size, on different hardware, and the number answers no question they
  have. The build is the authority on whether the build passes, and it is always current.
- **It causes churn.** Every unrelated change invalidates it, so either every change must
  also edit the prose (pure noise in every diff), or -- far more often -- nobody does, and
  the document now states something false with all the authority of a committed file.
- **It invites misinterpretation.** A stale count reads as a claim. The next contributor
  measures, gets a different number, and burns time reconciling a difference that never
  meant anything. Worse, a number that *looks* like a baseline gets treated as one.

**Record findings, not measurements.** The test of whether something belongs is not "is it
true?" but **"will this still be worth reading when the numbers have all changed?"** A
finding is a durable statement about how the system behaves:

| Do not write | Write instead |
|---|---|
| "3,293 of 3,294 tests pass" | nothing -- the suite reports this |
| "`canopy` 431 passed, 1 skipped" | nothing |
| "clippy clean; `cargo fmt` no-op" | nothing -- these are gates, not findings |
| "failed 4 of 4 in isolation, 12% of runs before" | "reproduces deterministically in isolation; previously intermittent" |
| "the split traces 5,267 of 5,669 lines (93%)" | keep -- a one-time measurement that justified a documented technique (see the split-provenance section of [code.instructions.md](code.instructions.md)) |

Two narrow exceptions, both of which are findings that merely happen to be numeric:

1. **A measurement that *is* the finding**, where the number is the point and is not
   expected to be re-measured: a benchmark that settled a design decision, a reproduction
   rate that established a defect was real, a before/after that justified a technique. Write
   it in the decision or the test-failure record that rests on it.
2. **A dated observation of a defect or a behavior**, in a file whose purpose is to record
   observations: `UNRESOLVED-TEST-FAILURES.md`, `RESOLVED-TEST-FAILURES.md`,
   `design-sessions/`. A number there is scoped by its date and describes a specific thing
   that was seen, so it cannot go stale.

   This exception is about *what the number describes*, not which file it is in. It does
   **not** cover a routine gate tally that happens to be written in an append-only file.
   **A completed-item record says what was built and why it is believed correct -- never
   that the suite passed.** "Verification: 3,293 of 3,294 passed; clippy clean" in a
   `COMPLETED-CHECKLIST.md` entry is the canonical violation of this rule, not an instance
   of this exception. If a test result is worth archiving, what makes it worth archiving is
   a *finding* ("this item's revert-probe failed exactly the four bracket-dependent tests,
   so the mechanism is pinned rather than the outcome"), and that sentence needs no counts.

### Write the dependency, not the census -- prefer claims that cannot silently go false

The same hazard appears in prose that contains no numbers at all. **"`scrub_content` has no
caller outside its own tests"** is a census of the repository taken on one day. It is true
when written, it becomes false the moment somebody wires the scrub up, and **nothing about
wiring the scrub up prompts anyone to revisit the document that said so.** The reader a year
later cannot tell whether they are looking at a live warning or a stale one, and the document
is now asserting something false with the full authority of a committed file.

Write the **coupling** instead of the **count**: *"this depends on the scrub being driven, so
its convergence inherits whatever drives the scrub."* That carries the identical warning --
the reader still learns the work is parked behind something that may not be happening -- but
it stays true whether the scrub has one caller, none, or a hundred, because a dependency is a
property of the design rather than a snapshot of the tree.

The test to apply before writing a claim into a planning or design document:

> **If someone fixed this tomorrow, would anything make me come back and correct this
> sentence?** If not, the sentence must be one that their fix does not falsify.

| Do not write | Write instead |
|---|---|
| "nothing calls `X`" | "this depends on `X` being driven / having a caller" |
| "`Y` is not wired up yet" | "this is gated on `Y` being wired up" |
| "there is no scheduler for `Z`" | "this assumes `Z` runs on a known cadence, which it does not own" |
| "only the tests exercise this path" | "this path's behaviour under load is unestablished" |

The exceptions are the same as for derived information, and for the same reason: a **dated
observation** in a file whose purpose is to record observations (`UNRESOLVED-TEST-FAILURES.md`,
`design-sessions/`, a `## Moved <date>` archive entry) is scoped by its date and so cannot go
stale -- it describes what was seen then, not what is true now. It is the **undated, present-
tense** census in a live document that this rule forbids.

### A recorded observation is never revised -- only superseded

This is the second half of the same rule, and it governs every append-only document above.

**Once an observation is committed, do not edit it, reword it, correct it, or delete it.**
It is a record of what was believed at a point in time, and its value *is* that it is fixed.
Rewriting history to match present understanding destroys the only evidence of how the
understanding changed -- which is usually the most valuable thing in the file.

When you learn something that contradicts a recorded observation, **append a new dated
entry** that supersedes it, and say plainly what it supersedes and why:

**In a chronological log the supersede goes at the end; in a design decision it goes at the
top.** These files are read differently. A log is read start-to-finish, so its newest entry
belongs last. A decision is jumped to and acted on immediately, so a correction found at the
end arrives too late -- see "Superseding a design point -- the banner goes at the TOP" under
"Design note files" above. The rule against *revising* is identical in both cases; only the
placement differs.

```
- **Update, 2026-09-21 -- the contention diagnosis above is superseded for this failure.**
  It fit every observation, and so does a narrow race whose window widens under load.
  Left in place above as the record of what was believed, not as a current explanation.
```

Superseding is not the same as revising: the old text stays, intact and wrong, with a
pointer forward. A reader then sees both the belief and its correction, which is what makes
the file worth keeping.

Corollaries:

- **Never `git commit --amend` a documentation fix into a commit whose record is already
  written**, and never edit a `COMPLETED-CHECKLIST.md` or `COMPLETED-PLANS.md` entry after
  the fact. If an archived entry is wrong, append a correction under a new dated heading.
- **The only legitimate edits to an append-only file are appends**, plus the specific
  migrations these instructions already define (moving a resolved failure from
  `UNRESOLVED-TEST-FAILURES.md` to `RESOLVED-TEST-FAILURES.md`, moving a completed group
  into `COMPLETED-CHECKLIST.md`).
- **Fix a typo only before the commit that introduces it.** After that it is history.
- This does **not** apply to *live* documents -- `CHECKLIST.md`, `PLANS.md` and `README.md`
  are meant to state the current position and are edited freely as it changes.
- **`DESIGN-NOTES.md` is not such a document, despite being Tier 1.** It is *current* in the
  sense that its decisions are the ones in force, but each decision is still a record of
  thought in time and is immutable once committed. It is kept current by superseding and
  retiring decisions, never by editing them -- see "Design notes are a record of thought in
  time" above. Tier 1 wins over Tiers 2 and 3 on what is *in force*; that is not a licence
  to rewrite it.

