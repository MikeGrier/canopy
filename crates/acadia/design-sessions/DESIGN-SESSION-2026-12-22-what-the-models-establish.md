# Design session 2026-12-22 -- What acadia's TLA+ models establish

A gut check requested by the engineer: is the TLA+ work reaching its core value, or has it become a
large effort that does not use the tool for its intended purpose? Scoped to acadia; canopy is
deliberately left for later because its surface is too large to evaluate in one pass. No decision
ids resulted yet. The open questions are `TG-1`..`TG-5` in [CHECKLIST.md](../CHECKLIST.md).

## The engineer's framing

Acadia should be describable by axioms, lemmas, theorems and identities about two things: the
surface acadia projects for canopy to build on, and whether acadia's implementations conform to
that surface. Published uses of TLA+/TLC establish invariants in small state spaces; it is not
clear that acadia's models do that, or that it can be done here.

## TLA+ in the vocabulary of proof

- **A state** assigns a value to every variable. **A behaviour** is an infinite sequence of states.
  **An action** is a formula over a state and its successor (unprimed and primed variables), i.e.
  a relation on pairs of states. The "temporal logic of actions" is a logic whose formulas are true
  or false of behaviours.
- **A specification is one formula**: `Init /\ [][Next]_vars /\ Fairness`. `[]` is "always";
  `[Next]_vars` admits a step that is a `Next` step or leaves `vars` unchanged. That allowance for
  stuttering is what lets a coarse spec describe a fine-grained system: steps the coarse spec
  cannot see are stutters to it.
- **Properties are formulas too.** Safety is `[]Inv`, violated by a finite prefix. Liveness uses
  `<>` ("eventually") or `~>` ("leads to"), and needs fairness assumptions to hold.
- **The theorems have one shape: implication.** `Spec => []Inv` (invariance), `Spec => Live`
  (liveness), and `Impl => Abstract` under a refinement mapping (substitution of the abstract
  variables by expressions over the concrete ones). The last is "the implementation conforms to the
  interface" stated as logical implication, which is exactly the engineer's second question.
- **Mapping to the engineer's vocabulary.** `Init`/`Next` are definitions, not axioms; the axioms are
  the `ASSUME`s and whatever the environment is taken to do (what the OS guarantees). Theorems are
  the implications above. Lemmas are inductive invariants (`Inv /\ Next => Inv'`), the device every
  real invariance proof rests on. A refinement mapping plays the role of an identity relating two
  levels.
- **TLC decides, it does not prove.** It enumerates every reachable state of one finite instance
  (fixed constants) and decides the theorem for that instance. Confidence beyond the instance is the
  small-scope hypothesis: most defects appear in small instances. A proof for every instance needs
  TLAPS, or an inductive invariant whose inductiveness is checked (Apalache can check that for
  bounded types).
- **"Small spaces" in practice** means: the most abstract spec that states the guarantee, constants
  of two or three, an exhaustive closure in seconds, and decomposition into levels related by
  refinement instead of one model that carries every mechanism.

## What acadia's models establish today

Read from the configurations' `INVARIANTS`, `PROPERTIES` and `POSTCONDITION` lines.

| Model | Role | What its configurations check |
|---|---|---|
| [BoundedLock.tla](../spec/BoundedLock.tla) | contract; its header says mechanism is "deliberately absent" | safety: `CompatibleHolders`, `TimedOutHoldsNothing`, `StrayHasARequest`, `StrayRequiresPendingAcquisition`; liveness: `EveryBoundedWaitEnds`, `AStrayHoldEnds` |
| [WaiterQueue.tla](../spec/WaiterQueue.tla) | mechanism of the Unix implementation | its own invariants, liveness, and `BoundedLockRefined` (an `INSTANCE BoundedLock` refinement) |
| [BoundedLockTrace.tla](../spec/BoundedLockTrace.tla), [WaiterQueueTrace.tla](../spec/WaiterQueueTrace.tla) | trace validation | `TraceAccepted`: a recorded execution is a behaviour of the model |
| [MemFsDurability.tla](../spec/MemFsDurability.tla) | mechanism of `MemFs` (carried snapshots, replaced marks) | typing (`LiveAndDurableTyped`, `DataTyped`, `CountersTyped`) and `TreeShape` only |
| [MemFsScenarios.tla](../spec/MemFsScenarios.tla) | fixed action sequences | `ScenarioExpected`: one expected outcome per scenario, plus witnesses |
| [MemFsDurabilityTrace.tla](../spec/MemFsDurabilityTrace.tla) | trace validation | `TraceAccepted` |

## Findings

- **Locks are grounded, in the full sense.** There is a contract with stated safety and liveness
  theorems; a mechanism model checked to refine it; and code whose recorded executions are checked
  to be behaviours of the models, on Windows, Linux and `MemFs`. Contract, refinement, conformance:
  every link of the chain exists. Its limits are the honest ones: refinement is decided for small
  instances, and conformance holds for the executions the tests make.
- **Durability is not grounded in that sense.** There is no durability contract: no module states
  what a crash may and may not leave, and no theorem a consumer can rely on. `MemFsDurability`
  describes how `MemFs` works, including its own bookkeeping, and its exhaustive check asserts only
  that values are well-typed and the tree is well-formed. `MemFsScenarios` asserts outcomes of
  fixed sequences: each is a unit test written in TLA+ and quantifies over one behaviour, not all.
  The trace validation added in M3 checks that `MemFs` behaves like a model of `MemFs`. For
  durability, TLA+ has been used as an executable oracle, not as a logic.
- **The oracle use was not wasted.** It found and pinned real defects in `MemFs` (two durable names
  for one inode, a moved directory losing its contents, a recreated directory inheriting old
  contents). But the result is "`MemFs` matches a second description of `MemFs`", not "`MemFs`
  provides what canopy needs".
- **The durability surface acadia projects is unwritten.** `OsFs` and `MemFs` are meant to satisfy
  one contract, and canopy's publication models currently restate their own fsync and crash
  assumptions rather than consume one. Nothing checks that canopy's assumptions are what acadia
  guarantees. (Noted only as the seam; canopy is out of scope for this session.)
- **The M3R findings are symptoms of this.** Modelling `metadata` (`MR-3`), the publication
  question (`MR-4`) and the weak extended configuration (`MR-5`) all arise from modelling the
  implementation rather than the contract.

## A shape that would ground durability (proposed, not decided)

1. **A durability contract module** with no mechanism: a live tree, what is durable, and a crash
   that may leave any state the contract permits. It is nondeterministic where real filesystems
   are (an unsynced rename may or may not persist), so `MemFs`'s deterministic choices are one
   permitted resolution. Its theorems name what a consumer relies on, for example: a synced file
   under synced names survives a crash with its synced bytes; a rename leaves the old or the new
   destination, never a mixture; a crash never invents contents that were never written. Checked
   exhaustively at two or three paths.
2. **`MemFs` conforms by refinement or by trace.** Either `MemFsDurability` is checked to refine the
   contract (keeping it as the mechanism model), or `MemFs`'s recorded traces are validated against
   the contract directly and the mechanism model is kept only as an oracle. Both give a theorem
   about `MemFs` that the scenario tests do not.
3. **`OsFs`'s conformance is an explicit axiom.** It cannot be model-checked: it rests on what the
   OS documents and on crash tests. Writing it as an assumption, with its evidence named, makes the
   boundary between what is proved and what is assumed visible.
4. **Proofs beyond small scope only where cheap.** For the small contract modules, an inductive
   invariant checked by Apalache, or a TLAPS proof, would make a theorem hold for every instance.
   Worth doing only for the properties canopy depends on most.

## Open questions

Reflected as `TG-1`..`TG-5` in [CHECKLIST.md](../CHECKLIST.md).

1. Does acadia state a durability contract module with named theorems as its surface? (`TG-1`)
2. Under that contract, what is `MemFsDurability` for: a mechanism model checked to refine the
   contract, or retired in favour of validating `MemFs` traces against the contract? (`TG-2`)
3. How is `OsFs`'s conformance stated: an `ASSUME` with named evidence, or something stronger?
   (`TG-3`)
4. Which acadia theorems, locks included, warrant proof for every instance rather than TLC's
   decision for one? (`TG-4`)
5. Should canopy's models consume acadia's contracts rather than restate them? Cross-component and
   deferred with the rest of canopy. (`TG-5`)

## Decided, 2026-12-22

- **`TG-1`: yes.** Acadia's durability surface is a contract module with named theorems,
  recorded in [DESIGN-NOTES.md](../DESIGN-NOTES.md#acadia-states-a-durability-contract).
- **"A crash never invents contents" is an assumption, not a theorem.** The engineer: true of
  modern secure filesystems, not of older ones, and no system today allows that information leak;
  it is a footnote, not something to code around.
- **Raised in reply, not decided (`TG-6`).** Stale data and zeros are different outcomes. Stale
  data is the leak the footnote rules out. A region written but not synced reading back as zeros
  after a crash leaks nothing, and is plausibly still a real outcome on current filesystems with
  delayed allocation or metadata-only journaling (an appended file whose new length survives but
  whose data does not). Whether the contract permits zeros in unsynced regions changes what canopy
  may assume about a torn file, so it is a contract question in its own right.

## Length and contents are separately durable, 2026-12-22

- **The engineer, on `TG-6`:** length and contents are orthogonal. NTFS logs metadata
  transactionally but not file data, so (the engineer believes) recovery can leave a file whose
  length exceeds the data actually written, and reads of that region return zeros, not the written
  data.
- **In reply.** This matches NTFS's valid data length: reads between it and end of file return
  zeros, and the lazy writer advances it only after the data is written, which is what keeps stale
  data out. A logged size extension can therefore survive a crash that the data and the valid data
  length do not. The same separation appears under delayed allocation elsewhere.
- **Consequence for the contract.** A file's durable state is not one snapshot. Length and contents
  must be separate durable components, and a crash on an unsynced extension may leave the old
  length, or the new length with the extension reading as zeros, written data, or a mixture of the
  two. Contents inside the previously durable extent are a different question: an unsynced
  overwrite there may leave old bytes, new bytes, or a mixture, and how finely it may tear is open.
- **Consequence for `MemFs`.** `MemFs` carries whole snapshots, so it never produces zeros or a torn
  file. That is a permitted resolution, so it can still conform, but canopy's tests against `MemFs`
  only ever see the kindest crash outcome, and its handling of zeros and tears goes untested. Whether
  `MemFs` must be able to produce every outcome the contract permits is open.

Reflected as `TG-6`, `TG-7` and `TG-8` in [CHECKLIST.md](../CHECKLIST.md).

## Can the contract stay at whole-file granularity? 2026-12-22

- **The engineer:** canopy deliberately designs no sub-file actions, to avoid exactly the length,
  zeros and tearing questions; can acadia's contract keep the same level of abstraction?
- **What canopy's production code does** (read from `crates/canopy/src`, tests excluded):
  - every `write` goes to a fresh temporary file (blob, genesis, namespace, repair) that is then
    published by rename, so no durable file is ever overwritten in place;
  - three files are append-only logs, each appended and fsynced one record at a time: the commit
    log (`commit_log.rs`, where a `prepare`'s fsync is the commit point of `D53`), the
    directory-sync debt record (`store.rs`) and the publication record (`store/publication.rs`).
    Each recovers by keeping the records up to the last newline and cutting the torn tail.
- **Whole-file suffices for the first class.** The contract can say nothing finer than: a file
  changed since its last sync has indeterminate contents after a crash, one abstract value. Zeros,
  tears and length/data mismatches all collapse into it, and the in-place overwrite question
  (`TG-7`) leaves the contract, because canopy never relies on an unsynced file.
- **The logs are a sub-file dependency canopy already has.** Their recovery relies on the synced
  records surviving an unsynced append, and on the unsynced tail being recognisable as torn. Under
  the whole-file rule an append after a sync would make the entire log indeterminate, which would
  lose committed transactions; so the contract cannot be purely whole-file.
- **Proposed level for appends: records, not bytes.** Model an append-only file as a sequence of
  appended chunks; a crash leaves the synced chunks, then a prefix of the later chunks, the last of
  which may be torn. No length, sector or zero appears in the model. The byte-level fact that
  makes a torn chunk recognisable is stated beside the no-stale-data footnote as an assumption:
  after a crash an unsynced append reads as a prefix of the appended bytes, possibly followed by
  zeros, never as later bytes without the earlier ones.
- **Why that assumption matters, unverified.** If a filesystem could persist a later page of an
  append without an earlier one, a log could read as zeros followed by a newline-terminated
  fragment. Canopy's reader would take the fragment as a complete line and report corruption
  (`D56`) instead of a torn tail, and the store would not open. NTFS's single valid-data-length
  watermark and ext4's ordered data mode both suggest in-order persistence, but this has not been
  checked against documentation or a crash test.

Reflected as `TG-6`, `TG-7` and `TG-9` in [CHECKLIST.md](../CHECKLIST.md).

## Records at run time, 2026-12-22

- **Decided:** whole-file granularity with record logs (`TG-6`, `TG-7`), recorded in
  [DESIGN-NOTES.md](../DESIGN-NOTES.md#the-durability-contract-is-whole-file-except-record-logs).
- **The engineer:** how would these records be organised and recognised in the runtime code?
- **Today.** Acadia has no notion of a record. Canopy's three logs each implement the protocol by
  hand: compact JSON plus `\n`, `Vfs::append`, `fsync`, an `fsync` of the parent when the file is
  new, recognition by the last newline, and cut or clear by `truncate` plus `fsync`. The copies
  differ: the commit log cuts a torn tail before appending, the directory-sync debt cuts only after
  a failed append, the publication record never cuts and clears the whole file once settled. The
  contract would speak of records while the code and its traces speak of bytes.
- **Proposed: acadia owns a record log.** A type over `Vfs` with `open` (read, cut a torn tail
  durably, make the name durable), `append` (frame, append, `fsync`, durable on `Ok`), `records`
  and `clear`. Its operations are the contract's record actions and its trace events, and each
  consumer supplies only the payload encoding.
- **Recognition by framing with a checksum, not by newline alone.** Each record carries its length
  and a checksum. A record whose header is incomplete or zero, whose length overruns the file, or
  whose checksum fails as the final record is the torn tail; a failing record with complete records
  after it is corruption and is reported (`D56`). A zero-filled region and the out-of-order case of
  `TG-9` both fail the check and read as torn, so `TG-9`'s assumption is no longer needed. Two
  candidate framings: length-prefixed binary (general; payloads may contain anything), or a text
  line `<checksum> <payload>\n` (keeps the logs readable; payloads must not contain a newline,
  which compact JSON never does).
- **Cost.** Three on-disk formats change. The commit log is empty at quiescence and the other two
  are emptied once settled, so a store can be migrated when it opens quiescent; a non-empty old log
  needs the old reader once.

Reflected as `TG-10` in [CHECKLIST.md](../CHECKLIST.md).

## The three logs' formats today, 2026-12-22

- **Commit log** ([commit_log.rs](../../canopy/src/commit_log.rs)): one compact JSON object per
  line, `{"type":"begin"|"prepare"|"end",...}`. `begin` carries `txn` and optional `targets`;
  `prepare` carries `txn`, `swaps` (node, document, hex `digest`, optional `expected`,
  `expect_absent`, `remove`) and optional `remove_nodes`; `end` carries `txn`. One record per
  append. Digests are hex because, in canopy's words, the log is one "a human is expected to read
  during an incident".
- **Directory-sync debt** (`.dir-sync-debt`, [store.rs](../../canopy/src/store.rs)): not JSON.
  Plain relative paths below the store root, one per line. One append carries every directory an
  operation is about to create, so one durable append is several lines, and a torn append leaves
  some of its lines readable as complete.
- **Publication record** (`.publication`, [publication.rs](../../canopy/src/store/publication.rs)):
  one compact JSON object per line, `{"node","document","digest","nonce"}`, kept to at most one
  record because each settle clears it.

For `TG-10`: the readability argument favours text framing, and the directory-sync debt shows the
record must be the unit of an append, not the line.

## Text record logs, decided, 2026-12-22

- **The engineer:** use the text format; the logging rate does not justify a denser one; the text
  is UTF-8, which is dense enough. Recorded in
  [DESIGN-NOTES.md](../DESIGN-NOTES.md#acadia-owns-a-text-record-log) (`TG-10`).
- **Settled with it:** one append is one record; a payload must be UTF-8 without a newline; a
  failing final line is torn, a failing earlier line is corruption; a log without a leading
  checksum predates the format. Still open: the checksum algorithm (`RL-1`, proposed CRC-32C) and
  canopy's migration of a non-empty old-format log (canopy's `G-5`).

- **Checksum, decided:** CRC-32C, so that it is not mistaken for a security measure (the
  engineer). Recorded in [DESIGN-NOTES.md](../DESIGN-NOTES.md#acadia-owns-a-text-record-log).

## Does keeping MemFsDurability validate MemFs against the contract? 2026-12-22

- **The engineer, on `TG-2` option (a):** does keeping the mechanism model inherently imply that
  `MemFs`'s traces are validated against the contract?
- **In reply.** Logically yes, by transitivity: a trace that is a behaviour of `MemFsDurability`,
  under a refinement mapping that `MemFsDurability` satisfies, is a behaviour of the contract. In
  practice only as far as the refinement check reaches: TLC decides it for the small instances it
  is run on, while traces come from larger ones (deeper paths, more inodes, longer runs) and from
  the extended relation and trace-derived topologies. So the implication holds for a trace only if
  refinement holds at that trace's instance, which is unchecked unless proved for every instance
  (`TG-4`).
- **Closing the gap cheaply.** The trace configuration can check the refinement property itself
  (the contract `INSTANCE`d under the mapping, as `WaiterQueue` checks `BoundedLockRefined`), so
  every validated trace is also checked against the contract at its own instance. One pipeline,
  one mapping, no second trace consumer.

- **`TG-2`, decided: both.** `MemFsDurability` stays as the mechanism model, refines the contract,
  and the refinement is checked in the exhaustive and the trace configurations (the engineer:
  "we keep it and we'll check it against the contract also"). Recorded in
  [DESIGN-NOTES.md](../DESIGN-NOTES.md#memfsdurability-refines-the-durability-contract); the work
  is `DC-2`.

## OsFs: assumed, and verified how? 2026-12-22

- **The engineer, on `TG-3`:** `OsFs` is assumed to conform, but it is "trust but verify". Does it
  add significant abstractions over the OS primitives, enough to warrant a formal mocking layer
  below it (mocking, then mocking of the mocking)? Or is this a case for directed testing?
- **What `OsFs` adds** (read from [os.rs](../src/os.rs) and [copy.rs](../src/os/copy.rs)):
  - *Thin:* `write`, `append`, `truncate`, `rename`, `create_dir*`, `remove_*`, `read_dir` and
    `metadata` are one `std::fs` call each, after path validation and error-kind mapping.
  - *Composite, with its own crash windows:* `publish_new` stages a sibling under a
    process-unique name, writes and syncs it, then gives it the name without replacing (a hard link
    and unlink on Unix, `MoveFileExW` without replacement on Windows); a crash can leave the staging
    sibling. `copy_file` is acadia's own chunked or offloaded copy.
  - *The weak point:* syncing a directory. On Unix it is `fsync` of the directory. On Windows it is
    `FlushFileBuffers` on a handle opened with backup semantics, and Win32 does not document what
    that persists; the code says so. The contract's "synced name" rests on it.
  - Locks are already modeled and traced.
- **In reply: no mocking layer below `OsFs`.** A mock of the OS can only encode what we already
  assume about the OS, so it cannot test the assumption, and the composites are too small to need
  a model of their own. Verification splits by what is being trusted:
  1. *What `OsFs` asks of the OS.* Record `OsFs`'s durability operations as traces and validate them
     against the contract, as its locks already are. This checks the order and choice of OS calls
     (for example that `publish_new` syncs before it names), not what the OS does on a crash.
  2. *`OsFs`'s own composites.* Directed tests of `publish_new` (taken staging names, failure after
     staging, the leftover sibling) and of `copy_file`.
  3. *What the OS does on a crash.* The assumption itself, verifiable only by real crash tests: a
     small directed suite, one scenario per contract theorem, run on a real filesystem that is cut
     off mid-run. On Linux a block-level write log (`dm-log-writes`) can replay every persisted
     prefix systematically; on Windows a virtual disk detached abruptly is the nearest equivalent.
     The Windows directory sync is the first thing it should establish.

Reflected in `TG-3` in [CHECKLIST.md](../CHECKLIST.md).

- **`TG-3`, decided.** The engineer: `OsFs` is assumed to conform, "trust but verify"; no mocking
  layer below it; directed testing. Then: is a crash test within our control, is a container
  enough, or is mounting always privileged? **In reply:** a container shares the host kernel, may
  mount only filesystems marked safe for user namespaces (none of the targets), cannot use loop or
  device-mapper devices, and when it dies the page cache survives, so it cannot simulate a crash at
  all. A virtual machine the harness owns can: it is root in its guest and can crash it. Recorded
  in [DESIGN-NOTES.md](../DESIGN-NOTES.md#osfs-is-assumed-and-verified-by-directed-tests); the
  crash suite is the gated `OV-3`, blocked on VM infrastructure.

- **The engineer: can a rude termination of WSL do this?** Probed on this machine, without
  crashing anything: WSL 3.1.0, kernel 6.18 WSL2; root filesystem ext4 on a virtual disk; loop
  devices and device-mapper built in, XFS built in, Btrfs a module; `dm-log-writes` not built;
  the sysrq mask allows reboot, and `/proc/sysrq-trigger` is available to root (`wsl -u root`);
  dirty pages expire after 30 s, so unsynced writes are still in the page cache for a crash to
  lose. **In reply:** yes for Linux, with limits. Only the guest crashes, so what it has handed
  to its virtual disk survives on the host: the test catches a missing sync, not a device that
  reorders or drops unflushed writes. Prefix replay needs a kernel with `dm-log-writes`. The
  WSL VM is shared by every distribution, so a crash test stops them all. It says nothing about
  NTFS. The crash suite is split: `OV-3` (Linux under WSL2, actionable) and the gated `OV-4`.

## WSL crash probe, 2026-12-22

Run at the engineer's request, 20 trials on this machine (WSL 3.1.0, kernel 6.18, the guest's ext4
root). Each trial, as root in the guest: write and fully sync a log (`r1`) and a file (`old`);
then **B**, a new file synced with its directory; **C**, a new file synced without its directory;
then unsynced, **A**, a new file, **D**, an append to the log (`r2`), and **E**, an unsynced
temporary renamed over the synced file; then an immediate reboot through `/proc/sysrq-trigger`,
well inside the 5 s journal commit interval and the 30 s dirty-page expiry.

- Every trial crashed the kernel: the boot id changed and ext4 reported journal recovery.
- Every trial gave the same result: B and C survived with their data; A was absent; the log read
  `r1` only, with no partial or zero-filled tail; the target read `old` and the temporary was gone.
- C surviving without its directory sync is ext4's behaviour (its `fsync` commits the journal
  transaction that holds the new name), not something the contract may promise; the contract
  requires the directory sync, and ext4 resolving it more kindly is a permitted outcome.
- **What the sample shows, and what it does not.** The harness is reliable: the crash is real,
  repeatable and quick (about 15 s per trial including the restart). But a crash at one fixed
  point gives one outcome, so 20 trials covered one state 20 times. Torn tails, zero-filled
  extensions and partially persisted renames need crash points spread across the journal commit
  and writeback windows (immediately, before and after 5 s, after 30 s), or under load. `OV-3`
  must vary the crash point; repetition alone adds no coverage.

The script is kept as `.scratch/crashprobe.sh` (not committed); its trial results are as above.

- **The engineer:** the probe settles the concern that prompted it, that even an immediate crash
  could not reliably lose unsynced state; delay variation is for later (`OV-3`). **In reply, one
  distinction kept:** what the probe showed reliably is a *lost* tail (the unsynced append gone,
  the log cut back exactly to its synced records), not a *torn* one (a partial final record). The
  first exercises the contract's "synced records survive, later ones may be lost"; the second, the
  record log's recognition of a partial or zero-filled final line, was not produced and needs the
  delay variation.

- **The engineer:** a torn log may need a very large number of attempts, but by something akin to
  the intermediate value theorem we can assume a crash point exists at which the log is torn.
  **In reply:** bisection on the crash delay is the right search, but the theorem needs
  continuity, and the outcome is discrete: lost at an early crash, whole at a late one, and torn
  only if a state between them exists. For a record within one block on ext4 in ordered mode, it
  likely does not: the data block is written before the journal commits the new size, and the size
  moves in one step, so the outcome jumps from lost to whole. A torn record needs an append whose
  persistence is not atomic: one spanning a page boundary, written back part at a time, with the
  size following the written part. Timing is also noisy, so a bisection over delays needs repeated
  probes at each point. The exact form of the search is `OV-4`'s block-level replay, which
  enumerates every prefix of what reached the device instead of sampling crash times. And the
  record log's handling of a torn line does not depend on the OS producing one: it is tested by
  construction, writing torn and zero-filled tails directly, which is `TG-8`'s question for
  `MemFs`.

## Proof, model checking and testing: which fits which, 2026-12-22

- **The engineer, on `TG-4`:** universality is the mental model for proof, testing excessively the
  model for exercising code; how is the gap bridged, and which properties fit which?
- **In reply: there are two quantifiers.** A property of a protocol holds *for every instance*
  (every number of processes, paths, depths, records) and *for every behaviour of that instance*
  (every interleaving and crash point). Testing samples both. TLC covers the second exhaustively
  for one small instance: it is a proof for that instance. A proof covers both. Concurrency and
  crash bugs live mostly in the second quantifier, which is why exhaustive checking at small scope
  catches most of them and where testing is weakest.
- **The question for each property:** is there a reason it could hold at three and fail at
  thirty? If it is local (about one file, one pair of processes) and the processes or paths are
  interchangeable, small scope is strong evidence. If it rests on an induction over size (tree
  depth, log length, queue depth), small scope can miss the case that breaks it, and a proof earns
  its cost.
- **The bridge is the inductive invariant**, the lemma: `Init => Inv`, `Inv /\ Next => Inv'`,
  `Inv => Safety`. It is the skeleton every invariance proof stands on, and it can be checked
  mechanically before it is proved: TLC checks it from every state satisfying `Inv` (not only the
  reachable ones), Apalache symbolically for much larger instances, and TLAPS proves it for all.
  Writing the lemma is most of the work, and each step up the ladder reuses it.
- **Refinement carries universality down the layers.** A theorem proved of a contract holds for
  every implementation that refines it; each refinement is checked exhaustively at small scope;
  each implementation is tested against its model by traces. Proof at the top, exhaustive checking
  in the middle, heavy testing at the bottom, each answering a different quantifier.
- **Proposed fit for acadia:**
  - *Prove:* the durability contract's safety theorems and the record log's prefix property.
    They are small, stable, what canopy builds on, and they rest on induction over tree depth and
    log length. First as inductive invariants checked by TLC and Apalache, then by TLAPS.
  - *Inductive invariant, checked but not proved:* `BoundedLock`'s safety properties. They are
    local and pairwise, already have extensive evidence, and an invariant makes them checkable at
    much larger instances cheaply.
  - *Exhaustive checking at small scope only:* the refinements (`WaiterQueue` to `BoundedLock`,
    `MemFsDurability` to the contract) and all liveness. Mechanism models change with the code, so
    proofs of them would be rewritten often, and liveness proofs are expensive in TLAPS.
  - *Test heavily:* trace validation, the crash suite, directed tests. They are the only link
    from any of the above to the running code.

Reflected in `TG-4` in [CHECKLIST.md](../CHECKLIST.md).

## Counters and allocated identities in the models, 2026-12-22

- **The engineer:** canopy's sequence numbers in its logs caused state explosions that were hard
  to collapse by identities; does acadia have any, and can they be avoided?
- **Read from the specs:**
  - [BoundedLock.tla](../spec/BoundedLock.tla): none. Its state is per-process control and modes.
  - [WaiterQueue.tla](../spec/WaiterQueue.tla): none growing. `DeadlineRank` is a constant. Its
    five `saw...` history flags exist only for witnesses and can multiply the reachable states by
    up to 2^5; a lesser cousin, not worth changing while the model is tractable.
  - [MemFsDurability.tla](../spec/MemFsDurability.tla): **two.** `steps` counts actions up to
    `MaxSteps`, so two states that differ only in how many actions led to them are distinct and
    never merge; it exists to make the space finite. `nextInode` allocates inode numbers
    monotonically, so the same tree reached by creating files in a different order, or after a
    removal, carries different inode numbers and is a different state. That is the canopy pattern:
    an identity that only ever grows, with nothing to collapse equivalent states.
  - The trace specs' event index `l` is inherent to trace validation and only linear.
- **For the contract (`DC-1`), avoid both by construction.** It needs no inode identities: its
  state is per path (absent, a directory, or a file with a value from a small finite set; durably,
  also indeterminate), so equivalent trees are equal states. It needs no step counter: a finite
  set of paths and values makes the reachable graph finite on its own, which also makes liveness
  checkable. The record log's length is the one size that grows; it is an instance bound (a
  maximum length), not a counter, and it is exactly what `TG-4`'s proof covers beyond the bound.
- **For `MemFsDurability`, before `DC-2` leans on it:** allocate the smallest free inode instead
  of the next one, clearing a freed inode's data, so equivalent trees converge (or make inodes
  model values under a `SYMMETRY`); and drop `steps` from the exhaustive relation, bounding by the
  finite domains instead, while the scenario modules, which are single sequences, keep their own
  step counter. The refinement mapping drops inode numbers entirely.

Reflected in `DC-1` and `MR-8` in [CHECKLIST.md](../CHECKLIST.md).

- **Measured, at the engineer's request.** The five `saw...` flags only ever turn from false to
  true, so 2^5 is an upper bound, not the cost. `WaiterQueue.cfg`'s instance (exclusive mode,
  two local waiters), invariants only, TLC 1.8.0: 27,634 distinct states with the flags, 7,724
  with a `VIEW` that ignores them, so they multiply the state space by about 3.6 at this size.
  The absolute cost is seconds, so nothing is queued. If larger instances make it matter, the
  remedy is to keep the flags out of the model the invariants and refinement are checked on: a
  witness-only module that extends `WaiterQueue` with them as history variables.

- **`TG-4`, decided** as proposed (the engineer: "let's start with your recommendations").
  Recorded in [DESIGN-NOTES.md](../DESIGN-NOTES.md#what-acadia-proves-and-what-it-checks); the work
  is `PV-1`..`PV-3`.

- **`TG-5` moved** to canopy's checklist as `G-6`
  ([CHECKLIST.md](../../canopy/CHECKLIST.md)), to be taken up when canopy's models are
  rationalized (the engineer).

## `TG-8`: MemFs produces every permitted crash outcome, 2026-12-22

- **Correction to "Length and contents are separately durable" above.** It says `MemFs` produces
  "only the kindest crash outcome". It does not: `simulate_crash` discards every change not made
  durable, so unsynced names vanish and a file whose name was synced but whose data was not comes
  back empty. That is one fixed outcome at the losing extreme. What `MemFs` never produces is the
  rest of the contract's permitted set: an unsynced change that survives in whole or in part (an
  unsynced rename persisting without its data), a torn append, a zero-filled extension. Left in
  place above as the record of what was believed.
- **The engineer:** `MemFs` should be able to produce them; is there a problem with that?
- **In reply: no fundamental problem; four constraints.**
  1. *Deterministic and explicit.* Outcomes are selected by the caller, not sampled at random
     (tests must be reproducible): a crash policy passed to the crash, or per-path rules in the
     fault-injection model (`D107`). The current behaviour stays the default, so no existing test
     changes meaning without asking.
  2. *Inside the contract.* Every outcome must be one the contract permits; "indeterminate"
     contents are resolved from a fixed set (the synced bytes, the live bytes, a prefix of an
     unsynced append, an extension of zeros, empty), never stale data. `MemFsDurability` must model
     the choice, and `DC-2`'s refinement then checks the policies stay within the contract, which
     orders this after `DC-1` and `DC-2` and makes `MR-8` more pressing, since a nondeterministic
     crash multiplies the model's states.
  3. *Combinatorics.* With several unsynced changes the outcomes multiply. Named policies cover
     the common needs (lose every unsynced change; keep every one; tear every unsynced append at a
     chosen point), per-path rules cover the targeted ones, and for small scenarios an iterator
     over every permitted outcome lets a test run its recovery against each, a small exhaustive
     check of real code.
  4. *Canopy's tests will see outcomes they never have.* That is the purpose, and it may surface
     real defects; it is canopy's work to adopt the policies in its crash tests.

- **`TG-8`, decided:** recorded in
  [DESIGN-NOTES.md](../DESIGN-NOTES.md#memfs-produces-every-permitted-crash-outcome); the work is
  `MF-1` and `MF-2` (milestone `M3M`), and canopy's adoption is its `G-7`.

## Linux needs no separate VM, 2026-12-22

- **The engineer:** the Windows crash suite will be planned separately around virtual machines;
  for Linux, do the WSL findings suffice, or must virtual machines be explored too?
- **Probed, without stopping WSL:** the WSL kernel loads modules and does not require them to be
  signed; `dm-flakey`, `dm-delay` and `dm-snapshot` ship as modules; `dm-log-writes` does not.
  A `dm-flakey` probe (`.scratch/flakeyprobe.sh`): ext4 on a loop device beneath a `dm-flakey`
  target, the same cases as the reboot probe, then the target switched to drop every write and the
  loop device remounted. The first run kept every unsynced change, because `dmsetup suspend`
  freezes and flushes the filesystem by default; suspended with `--nolockfs --noflush` (as
  xfstests does), five runs out of five matched the reboot probe exactly (synced survived,
  unsynced lost, no journal replay needed), each in a few seconds.
- **In reply: WSL suffices for Linux.** `dm-flakey` crashes at an operation boundary chosen by
  the test, reproducibly and without a reboot, so the suite can try every boundary of a scenario
  in turn: the intermediate value search made exact over the operation sequence, with none of the
  timing noise. Crash states inside one operation come from `dm-log-writes` prefix replay, which
  needs the module built for the WSL kernel; that is work, not missing infrastructure. Neither
  covers a device that reorders writes between flushes, and both test only WSL's kernel version,
  neither of which a Linux VM would change. `OV-3` now uses `dm-flakey`, `OV-4` is the Linux prefix
  replay, and the Windows suite is the gated `OV-5`.

- **`TG-9`, closed** (the engineer asked whether it depended on the Windows crash suite): it does
  not. `TG-10`'s checksummed framing already removed the need for the assumption it asked about,
  and it should have been closed with that decision. The residual exposure is canopy's current
  newline-framed logs, noted on canopy's `G-5`.

## Review of the milestones for readiness, 2026-12-22

At the engineer's request, every open milestone in [CHECKLIST.md](../CHECKLIST.md) read for whether
it can be implemented as written. Findings, none yet acted on:

- **Order.** `M3R` sits after `M3P` but several of its items are prerequisites of `M3C`: `MR-8`
  (counters) and `MR-1` (copy recorded out of order) must precede `DC-2`, whose trace configurations
  would otherwise check misordered copy events; `MR-6` (splitting [vfs.rs](../src/mem/vfs.rs))
  should precede `MF-2`, which adds to the same file; `MR-7` is housekeeping. `MR-4` is answered by
  `TG-2`: under a refinement, `MemFs`'s atomic publication is legitimate if it refines the
  contract's, so it folds into `DC-1` and `DC-2`. `PV-2` depends on nothing new and can go anywhere.
- **`DC-1` is not yet specifiable; three design questions first.**
  1. *Append at the `Vfs` level.* The record log is built on `Vfs::append` and `fsync`, so its
     guarantee that synced records survive a later unsynced append must follow from something the
     `Vfs` contract says about append. Whole-file indeterminacy would make it impossible. The `Vfs`
     contract needs: an unsynced append leaves the synced bytes intact, followed by an indeterminate
     tail no longer than what was appended. (It rests on a rewritten final block keeping its
     synced bytes, which sector-atomic writes provide.)
  2. *`publish_new` in the contract.* `OsFs` stages a sibling, syncs it and places it; a crash can
     leave the staging sibling. The contract must say whether a leftover staging name (with
     acadia's publishing infix) may appear after a crash, and consumers must then ignore it.
  3. *Where the record log lives in the models.* A separate module layered on the `Vfs` contract
     would make the record log's prefix property a derived theorem: the `Vfs` append guarantee
     plus the record log's checksum rule imply it, which is exactly the lemma `PV-1` should prove.
  Smaller points for `DC-1`: enumerate the operations it covers; take the same path topology
  constants as `MemFsDurability` (`ParentTable`) so `DC-2`'s mapping works for trace-derived
  topologies; write Apalache type annotations from the start rather than in `PV-1`.
- **`RL-1` validates on `OsFs`, but `OsFs` durability tracing is `OV-1`, a later milestone.**
  `RL-1` should validate on `MemFs` only, and `OV-1` cover the record log on `OsFs`.
- **`MF-1`'s list of choices** should be the five resolutions the decision names (synced bytes,
  live bytes, a prefix of an unsynced append, zeros, nothing), not its own shorter list; its
  "do `MR-8` first if needed" is moot once `MR-8` precedes `DC-2`. **`MF-2`** extends the
  fault-injection model with a new kind of effect (an outcome chosen at a crash, not a failure of a
  `Vfs` call); a short design of that extension belongs at the start of the item.
- **`OV-1` must choose the event granularity of `OsFs`'s composites.** The contract has no hard
  link, and `publish_new` on Unix links then unlinks; either it is recorded as the contract's one
  publication event, or the contract has the steps. That follows from question 2.
- **`OV-3` does not say how a surviving state is checked against the contract.** The natural
  oracle is the existing one: record the scenario's operations and the observed post-crash state
  as a trace and let TLC accept or reject it against the contract.
- **`MR-2`'s remedy has a cost to decide**: validating every `MemFs` run in canopy's tests means a
  TLC run per test, about two seconds each across thousands of tests.
- **Ready as written:** `DC-2` (once its prerequisites move), `OV-2`, `OV-4`, `PV-2`, `PV-3`,
  `MR-1`, `MR-3`, `MR-5`, `MR-6`, `MR-7`, `MR-8`. `M4` was not touched by this session and is
  unchanged. The completed "Open design questions" stubs can be removed, their entries being
  archived.

- **Applied, at the engineer's request ("make all your suggested changes including the logging
  layering").** Decided and recorded in [DESIGN-NOTES.md](../DESIGN-NOTES.md):
  [An unsynced append keeps the synced bytes](../DESIGN-NOTES.md#an-unsynced-append-keeps-the-synced-bytes),
  [Publication is one contract action](../DESIGN-NOTES.md#publication-is-one-contract-action) and
  [The record log is a layer over the Vfs contract](../DESIGN-NOTES.md#the-record-log-is-a-layer-over-the-vfs-contract).
  The checklist is restructured in dependency order: `M3R` (prepare the model: `MR-1`, `MR-8`,
  `MR-5`, `MR-3`, `MR-6`) first; `M3C` with `DC-1` revised as above, `DC-2`, a new `DC-3` (the record
  log's contract module) and `RL-1` validating on `MemFs` only; `M3M` with `MF-1` using the five
  resolutions and `MF-2` opening with a design of the new fault-model effect; `M3V` with `OV-1`
  covering the record log on `OsFs` and publication as one event, and `OV-3` checking surviving
  states by trace validation; `M3P`; `MR-2` in its own `M3E` pending the cost decision. `MR-4` is
  archived as answered, `MR-7` done, and the completed open-question and M2 stubs removed.

- **The engineer, on the remaining decisions.** `MR-2`: a seeded random subset during normal
  development to contain the cost, a full run at the end of the milestone before commit; this is
  the explicit approval of random sampling in tests that the repository's rules require, recorded in
  [DESIGN-NOTES.md](../DESIGN-NOTES.md#trace-validation-samples-during-development). `OV-3`: depends
  on time and cost, probably the same shape. `OV-5`: undecided; provisioning a Windows virtual
  machine is non-trivial, since it needs an operating-system disk.

## MR-8: counters removed and finite closures measured, 2026-12-22

The pre-change five-path exhaustive model (five model steps) generated 4,080 states, 1,752
distinct. With no state step counter and smallest-free inode allocation, at the corresponding
checker depth of six states it generated 8,346, 721 distinct. The old extended model (three model
steps) generated 810 states, 262 distinct; at the matching checker depth of four states the new
model generated 1,333, 95 distinct. The new full two-path extended closure generated 43,714,
3,114 distinct; the new full three-path base closure generated 698,635, 70,360 distinct. The
original five-path full closure was stopped after it had reached over a million distinct states
at depth 17, so the original configuration retains a checker-only depth bound and the smaller
configurations establish finite closure. Removing that step bound also exposed root-file fsync
leaving durable descendants of a replaced directory, which the model and Rust trace recorder now
clear explicitly. The reuse control rejects an observed inode 2 when no inode was recorded for
the earlier creation and inode 1 was freed; real Rust traces retain their larger raw IDs.
