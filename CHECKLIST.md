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

- [x] **TLC-1** -- Report numbered pair, configuration, side and elapsed progress from the SharedPublication reduced/raw closure driver, deterministically balance boundary, milestone and item pairs across labelled machines, and verify an exact TLC jar plus a matching JDK-major and model/tool fingerprint before running while preserving TLC outcomes.

- [ ] **TLC-2** -- Persist each distributed SharedPublication closure shard as a uniquely named JSON result in a common tracked repository directory, including assigned pairs, pair outcomes, progress state, and the model/tool fingerprints needed for later aggregation.
  Each worker commits only `tlc-results/shared-publication-pairs/shard-NN-of-MM.json` for its assigned
  shard. Aggregate by first requiring exactly one manifest for every shard number from `1` through
  `MM`; then verify every manifest has the same `schemaVersion`, `shardCount`, `tier`, `closure`,
  `filter`, `modelFingerprint`, `tlcSha256`, and `jdkMajor`. Confirm the combined `assignedPairs`
  count equals each manifest's `totalPairs`, every pair name occurs exactly once, and every
  `completedResults` entry belongs to that shard's assignments. The run is complete only when all
  manifests have `status = passed`, `checked` equals the assignment count, `mismatched = 0`,
  `deferred = 0`, and `notRun = 0`; for every completed pair, require `matched = true` and equal
  reduced/raw outcomes. Preserve the committed shard manifests as the execution record.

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
