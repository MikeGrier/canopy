# Checklist

## M1 -- Publishing readiness

- [ ] **PUB-1** -- Configure the `RELEASE_PLEASE_TOKEN` and `CARGO_REGISTRY_TOKEN`
  repository secrets.
- [ ] **PUB-2** -- Confirm the `canopy` and `acadia` crate names are available on
  crates.io.
  > **CROSS-COMPONENT PREREQUISITE:** publish only after `canopy`'s public write surface has
  > moved onto `Store`, so the first release does not ship `WriteMonitor` as an API it then
  > removes: component `crates/canopy` -> M2 (`WS-1`..`WS-4`). See
  > [crates/canopy/CHECKLIST.md](crates/canopy/CHECKLIST.md).

## M2 -- Source hygiene

- [ ] **SRC-1** -- Remove work-item ids from the Rust sources. The code imported with
  `canopy` and `acadia` cites the originating repository's checklist items in comments, doc
  comments and test text (`TXN-*`, `BG-*`, `CVS-*`, `LOCK-*`, `ECAT-*`, `VFS-*` and similar),
  which the repository instructions forbid ("Work-item ids never appear in source code").
  Rewrite each citation as prose saying what the code does and why, citing a design decision
  (`Dnnn`) where the reason lives in one; delete it where the surrounding prose already says
  it. Done when `git grep -E '\b[A-Z]+-M?[0-9]+(\.[0-9]+)?\b' -- '*.rs'` finds only
  decision ids, error and protocol names, and literals.
  In the same pass, rewrite comments that narrate a change rather than describe the code
  ("Comments describe the code as it is" in the repository instructions); known instances:
  [name.rs](crates/canopy/src/name.rs) (the module doc on the retired shard tier) and
  [concurrent_read.rs](crates/canopy/tests/concurrent_read.rs) (what a failed settle "used to"
  produce). A grep for *no longer*, *previously*, *used to*, *now* in comments finds
  candidates; most hits describe runtime state and stay.
- [x] **TLC-1** -- Reject stale profile stamps when a fresh run replaces its log.
- [x] **TLC-2** -- Profile and fingerprint the requested publication model in both TLC runners.

## M3 -- Bring the implementation forward from `mikegrier/coord`

The implementation parked on `mikegrier/coord` is imported as a snapshot of that branch's current
state, one crate at a time; its history is not carried. The current state is the branch's last
commit plus its uncommitted worktree, saved as the stash `coord full worktree before
mikegrier/tla-model-first` (`7873d3f`); the stash's tracked and untracked parts both count, and
the later decisions `main`'s documents record are implemented only there. Design and model documents stay as `main`
has them, since `main`'s are the later record. The final item hands off to
[model-to-code conformance](crates/canopy/CHECKLIST.md#model-to-code-conformance).

- [x] **IMP-1** -- Import acadia: the stash's `crates/acadia/src` and test-failure records, `coord`'s README,
  its manifest merged with `main`'s dependency versions, and the workspace release profile's
  `panic = "abort"` that [DESIGN-NOTES.md](crates/acadia/DESIGN-NOTES.md) "Three failures, two
  events" already requires. `main`'s `canopy` and `canopy-lock-holder` must still build and pass
  against it.
- [x] **WFL-INT-1** -- Integrate `main`'s whole-file lock contract into the imported implementation.

## M3+ -- Import canopy from `mikegrier/coord`

Parked: on 2026-12-21 the engineer chose to work on acadia before bringing canopy's implementation
forward. The items graduate to a numbered milestone when that work resumes. Import from the stash
named above, not the last commit: it changes most of canopy.

- [ ] **IMP-2** -- Import canopy's store, transaction, session and recovery code and its tests,
  without the trace corpus.

- [ ] **IMP-3** -- Import `canopy-lock-holder`'s fixtures and contention tools, and
  `tools/cargo-wsl`.

- [ ] **IMP-4** -- Regenerate the trace corpus from `main`'s model and import the replay harness.
  > **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> M21 -> `M21-1`
  > (model-to-code conformance). See [crates/canopy/CHECKLIST.md](crates/canopy/CHECKLIST.md).
