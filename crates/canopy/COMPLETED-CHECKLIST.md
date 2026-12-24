# canopy COMPLETED CHECKLIST

Append-only archive of completed work items from [CHECKLIST.md](CHECKLIST.md).

## <a id="double-fault-halts"></a>M15 -- A double fault halts the store and the model

### <a id="double-fault-halts-the-model"></a>M15-1 -- The formal models halt at a double fault. *(completed 2026-12-12)*

Coordination and SharedPublication now have a derived `healthy` condition over a terminal
`"halted"` process state. A failed pre-prepare rollback, rollback collection failure, and recovery
unit failure release exclusion and ownership and halt every process; no later action is enabled.
The previously unreachable prepare-failure witness is reachable again. The terminal state is
carried through the quotient view and generated pair, replay specs, action split, configuration
generators, and both model's probe surfaces.

### <a id="healthy-marker"></a>M15-2 -- Store uses a healthy marker as its durable double-fault record. *(completed 2026-12-12)*

Format 10 genesis durably creates the 0-byte root file `.healthy` before `.store`. Every
transactional path checks it after taking writer exclusion and returns `StoreError::DoubleFaulted`
when absent. A rollback that cannot be proven clean and a failed recovery unit remove and sync it;
the operation's original error still returns. If deletion fails, the in-memory refusal remains.
Successful `recover` or `resolve` work recreates it durably. Focused `FaultyFs` tests cover rollback
failure, recovery-unit failure, manual removal, deletion failure, recovery, and the genesis file.

### <a id="double-fault-halt-replayed"></a>M15-3 -- The halt is replayed and probed. *(completed 2026-12-12)*

The Store replay projection compares `.healthy` on the four dedicated double-fault witness
corpora, and the replay action checkpoint handles the terminal transition. Four mutants fail when a
double-fault action leaves the store healthy. All 141 Coordination probes, all 3 SharedPublication
probes, 129 conformance tests, the item-tier TLC configurations, quotient obligations, and the full
canopy test suite pass.

## Moved 2026-08-22 -- LOCK-1: the store-exclusivity decision

### <a id="lock-1"></a>LOCK-1 -- Recorded `D116`: a store root has exactly one writer, enforced by an OS advisory lock taken through the `Vfs` seam. *(completed 2026-08-22 13:10:13 -04:00)*

The decision and its full reasoning live in
[DESIGN-NOTES.md](../../DESIGN-NOTES.md) `D116`, with the canopy-local elaboration in
[DESIGN-NOTES.md](DESIGN-NOTES.md) under the transaction-preconditions heading.

Two things worth retaining that are not the decision itself:

The item was written expecting the `Vfs` question to stay open, and it was closed during the
discussion instead. The argument that decided it was not about tidiness: canopy performs
**all** of its I/O through the `Vfs`, so a lock placed outside the seam would be invisible to
fault injection, and the unacquirable-lock branch is exactly the one no test reaches by
accident. That is why `LOCK-2` carries an explicit obligation to give `FaultyFs` a matching
`FaultOp` -- shipping the seam without it would forfeit the reason the seam was chosen.

A correction was folded in along the way. gaffer's `spill_lock` had been described earlier in
the discussion as a weaker version of this lock whose posture merely needed hardening. It is
not: it is an anti-deletion interlock (a Windows share-mode handle that makes `remove_dir_all`
fail while an engine is live), it attempts no writer exclusion, it is a no-op on POSIX, and it
bypasses the `Vfs`. There was nothing there to promote.

## Moved 2026-08-22 -- LOCK-2: the lock operation on the Vfs seam

### <a id="lock-2"></a>LOCK-2 -- Added `Vfs::lock_exclusive` (defaulted to `Unsupported`), the `VfsLock` guard, `VfsErrorKind::Locked`, `OsFs`/`MemFs` implementations, and `FaultOp::LockExclusive`. *(completed 2026-08-22 13:35:00 -04:00)*

Shape of what landed, beyond `D116`'s statement of it:

`VfsLock` is a **method-less** trait. A lock's entire behaviour is its lifetime, and there is
deliberately no `release()` -- an owner that must remember to call one is an owner that can
forget, and the case the lock exists for is the owner that runs no cleanup at all because its
process died.

`OsFs` needs no advisory-lock call on Windows: `share_mode(0)` makes the exclusion *be* the
open, so acquisition cannot race. POSIX needs a second `flock` step, which is why the two
implementations do not look alike. Both open with `truncate(false)` -- the handle is wanted
for its exclusivity alone, and the bytes belong to whoever holds it.

`MemFs`'s registry lives **outside** `Inner`, so `simulate_crash` does not disturb it: that
call models losing unfsync'd storage, not losing the process, and a lock is a property of its
holder rather than of the tree.

Two tests were written specifically to stop the design from silently decaying rather than to
cover a code path. `an_unacquirable_lock_is_injectable` is the witness for *why* the lock went
into the seam at all -- if that stops being possible, the argument for the design is gone.
`the_decorator_forwards_locking_to_its_backend` guards the trap that the defaulted
`Unsupported` creates: a wrapper that forgets to forward silently makes a capable backend
unlockable, and nothing else would notice.

A gap was found and queued rather than papered over: the POSIX branch has never been
compiled, because the pinned toolchain refuses `rustup target add` and no in-repo pipeline
builds Unix. See `LOCK-6`.

## Moved 2026-08-22 -- LOCK-3: the store takes its root's lock

### <a id="lock-3"></a>LOCK-3 -- `Store::init`/`open` take the root lock and hold it for the handle's life; contention is the named `StoreError::RootInUse`. *(completed 2026-08-22 14:10:00 -04:00)*

Two things the item did not anticipate, both worth keeping.

**"Release on `Store` drop" is really "on the last clone's drop".** `Store` is
`#[derive(Clone)]` and `WriteMonitor` owns a clone, so the clones are *one* writer rather
than several. The guard is therefore an `Arc<dyn VfsLock>`; re-acquiring per clone would
deadlock the store against itself. There is no `Drop` impl -- dropping the `Arc` is the
release.

**The two entry points lock at different moments, and the difference is load-bearing.**
`init` locks after its shape checks but before the first write, because two concurrent
`init`s can both pass the emptiness scan -- the lock, not the scan, is what stops the loser.
`open` locks after validation, which is read-only, so a directory that turns out not to be a
store never has a lock file dropped into it; `recover()` then runs under the lock, since it
replays the log and writes.

**The test fallout was the interesting part.** 18 tests failed, every one of them reopening
a store while still holding the first handle. None of them were modelling a restart, and
none could have caught a recovery path that depended on state the old handle still held. The
fix was to make the release explicit rather than to weaken the lock -- and in the CHAOS
harness, to make it *unforgettable*: `Chaos::reopen` now consumes the previous handle
(`impl Into<Option<Store>>`), so the type system enforces at 22 call sites what a `drop`
would have relied on someone remembering. `None` is reserved for the two sites that reopen
after a *failed* open, which returned no handle to release.

One test now deliberately keeps a second store open across a reopen: bilbo's
`two_engine_local_stores_are_wholly_independent` holds `first` while restarting `second`,
because a different root is a different lock -- which is exactly the independence it exists
to assert.

## Moved 2026-08-22 -- LOCK-4 and LOCK-6: the lock is tested, on both platforms

### <a id="lock-4"></a>LOCK-4 -- 9 unit tests over `MemFs` plus 5 cross-process tests over `OsFs`, including a holder killed outright so only the kernel can release its lock. *(completed 2026-08-22 14:35:00 -04:00)*

The cross-process half needed a real `[[bin]]` (`canopy-lock-holder`), because the property
under test is what the **operating system** does when a lock's owner dies having run no
destructor. A thread cannot witness that, and only a `[[bin]]` gets a `CARGO_BIN_EXE_*` path
for an integration test to spawn. The fixture opens the root, prints one `locked` line, and
blocks forever; the parent kills it with `TerminateProcess`/`SIGKILL`, so nothing in the
child releases anything.

`a_killed_holder_releases_the_root` asserts `RootInUse` **before** killing, so a pass can
never mean "the child never acquired anything" -- the failure mode that would have made the
whole suite decorative.

**Revert-probe.** `lock_root` was temporarily pointed at a per-process, per-call unique path,
which is a faithful simulation of no locking at all. 3 of 5 cross-process tests and 3 of 9
unit tests failed. The ones that still passed are the negative controls -- different roots do
not exclude each other, a released root is writable again -- which *should* pass either way,
so the signature is correct rather than merely green.

The unit tests also pin two things the item did not ask for but that the implementation made
possible to get wrong: a `Store` clone keeps the root held (releasing on the first drop would
hand the root away while a `WriteMonitor` still used it), and a refused `open` drops no lock
file into a directory that turned out not to be a store.

### <a id="lock-6"></a>LOCK-6 -- The whole `canopy` and `acadia` suites, including every lock test, execute and pass on Linux as well as Windows. *(completed 2026-08-22 14:35:00 -04:00)*

Closed by running `LOCK-4`'s suite under WSL2: 245 unit + 5 cross-process canopy tests and 55
acadia tests pass on a real Linux kernel, so the POSIX `flock` path is exercised rather
than merely compiled -- including the killed-holder case, where `SIGKILL` leaves the release
entirely to the kernel.

Two notes worth keeping. `flock` was the right primitive and not only for release-on-death:
its locks attach to the *open file description*, so same-process contention genuinely fails,
where `fcntl` record locks are per-process and would have made those tests pass while the
exclusion was fictional. And the earlier claim that this was blocked was simply wrong --
`rustup` is not this workspace's toolchain manager, `msrustup` is.

## Moved 2026-08-22 -- LOCK-5: the guarantee is stated, and the handoff corrected

### <a id="lock-5"></a>LOCK-5 -- Stated the one-writer guarantee in [DESIGN-NOTES.md](DESIGN-NOTES.md) as something consumers may rely on, and queued the corrected gaffer handoff. *(completed 2026-08-22 14:55:00 -04:00)*

The consumer-facing section says what the guarantee *is* and, as importantly, what it is not:
released by the last handle rather than the first, released when the owning process dies by any
means, never a lease or a queue (acquisition fails rather than waits), and scoped to the
filesystem handed in -- so a green `MemFs` test is not evidence about processes. It also states
that the `.lock` file is **not a signal**: it outlives the lock, is never reaped, and is wrong to
read in either direction.

**A correction was needed, and it matters.** This item's own handoff text -- written twice, in
`LOCK-5` and in the `PLANS.md` row -- said gaffer should "retire its bespoke `spill_lock` in
favour of the store's guarantee". That is wrong on two counts. `spill_lock` is an
**anti-deletion** interlock (a Windows share-mode handle that makes `remove_dir_all` fail while an
engine is live), not writer exclusion; and gaffer's spill root is **not a canopy store**, so `D116`
does not reach it and cannot be adopted in its place. Following the handoff as written would have
removed a working guard and replaced it with a guarantee that does not apply.

What `D116` actually gave gaffer is the *primitive* -- `Vfs::lock_exclusive`, now proven on both
platforms -- which unblocks the genuinely outstanding debt: the POSIX counterpart to the
Windows-only interlock, which gaffer's DESIGN-NOTES called "a separate, later decision" and which
no checklist had ever queued. That is now
[CHECKLIST-engine-operability.md](../../CHECKLIST-engine-operability.md) `EO-15`, in a new `EO-M4`
milestone rather than the parked section, since nothing blocks it. It is deliberately framed to
allow the honest answer that POSIX cannot offer the property at all -- delete-on-last-close means
an advisory lock only helps against deleters coded to check it -- rather than forcing an
implementation that would imply a guarantee it could not keep.

## Moved 2026-09-01 -- BM-M1: mutation regression coverage

### <a id="bm-m11"></a>BM-M1.1 -- Added focused unit tests for all observable regressions reported by the latest `canopy` mutation run, including API formatting and sources, lifecycle shutdown, quorum and recovery boundaries, durability sequencing, and genesis validation; reran the package mutation suite and classified the survivors. *(completed 2026-09-01 17:22:12 -04:00)*

The initial run reported 58 missed mutants. The expanded suite reduced a full 349-mutant rerun to
two missed arithmetic mutations in `group_by_transaction`; a focused follow-up test covering a
transaction first seen through `prepare` then caught both. The final targeted verification tested
all five mutants in that function: four were caught and one was unviable. The package's 282 unit
tests pass, and `cargo clippy --package canopy --all-targets` is clean.

## Moved 2026-09-02 -- BG-1: the `NodePath` value type

### <a id="bg-1"></a>BG-1 -- Add a `NodePath` value type: an ordered sequence of validated components, with accessors for its components, its parent, and its last component. *(completed 2026-09-02 21:19:16 -04:00)*

The addressing primitive for the hierarchical namespace `D222` restores. Landed in
[name.rs](src/name.rs), additive: nothing uses it yet, and `BG-2` keys the store on it.

**Bounds settled with the maintainer during implementation**, each with a distinct job: a component
is 64 characters, a path is at most 16 components deep, and the rendered path is at most 512
characters. The last is the one a per-component limit alone would miss -- the on-disk path is the
store root plus a partition plus this path plus a document name, and the classic Windows limit is 260
for the whole thing, which canopy cannot check because it never sees the store root. The component
limit is sized so a SHA-256 rendered as hex fits **exactly** (bag-end's longest minted identifier, the
`D4` idempotency key); a test pins that so the limit is not lowered without meeting it.

**`DocumentName::MAX_LEN` and `NodeName::MAX_LEN` were narrowed from 255 to 64 to match**, per the
maintainer's "one consistent limit for every name canopy validates". `NodeName`'s narrowing was not
cosmetic: `From<NodeName> for NodePath` is the bridge that lets `BG-2` key the store on paths without
moving every caller in the same change, and it is infallible only while the two limits agree -- at
255 a legal name could be an illegal component and the conversion would have panicked. A test asserts
the agreement rather than trusting it. `Nonce::MAX_LEN` follows `NodeName`'s and narrows with it.

**Refusals are per-component and carry the component's index**, so a caller learns *which* tier is
wrong rather than only that the path is. `.` and `..` are rejected as their own `RelativeComponent`
error even though the character rule already excludes them: a caller who writes `../SIBLING` has
assumed traversal exists, and "invalid character '.'" would send them hunting a quoting bug instead.

`Ord` is component-wise, so sorting groups siblings under their parent and orders parents before
children -- what makes an enumeration's output stable and walk-order-independent. `contains` is
likewise component-wise rather than a string prefix test, so `TICKETS` is not an ancestor of
`TICKETSX`; both are pinned by tests.

31 tests in [src/tests/node_path.rs](src/tests/node_path.rs). One found a real defect in its own
first draft: the total-length test built 32 components and tripped the depth limit instead, so it was
rewritten to sit at exactly `MAX_LEN` within the depth limit and assert that one more character is
refused -- which pins the boundary rather than merely staying under it. 313 canopy lib tests and all
integration suites pass; `cargo fmt --check` and `cargo clippy --all-targets` clean across the
workspace.

## Moved 2026-09-02 -- BG-2: the store keyed on paths, sharding retired

### <a id="bg-2"></a>BG-2 -- Key the store on `NodePath` and retire sharding. *(completed 2026-09-02 21:57:56 -04:00)*

The namespace `D40`/`D54` specified, twelve decisions late. Paths now map to one directory per
component (`p{i}/<c1>/.../<cn>/<document>`); `ShardDepth`, the `.shire` marker's `shard_depth`
field, `NodeName::relative_path` and `NodeName::shard_key` are gone. canopy no longer derives
structure from names -- it stores the structure it is given.

**`GENESIS_FORMAT_VERSION` moves to 2**, and a v1 store is refused rather than reinterpreted: its
directories carry a synthesized shard tier this build would read as an ordinary path component, so
every node would appear one level deeper than it is. A test pins that refusal specifically rather
than leaving it to the generic version check.

**The one-namespace rule is enforced before staging**, so a refusal costs no fsync and creates no
directory. Two named errors -- `NameIsChildNode` (a document cannot take a name a child node holds)
and `PathIsDocument` (a path cannot descend through a document). The `Vfs` would fail both anyway,
but as generic I/O errors; naming the conflict is the point, since a caller who has collided with
the other namespace has made a modelling mistake rather than hit a disk problem. `PathIsDocument`
reports the **shallowest** offending prefix, because a deeper report would name a directory that
only failed because of this one.

**Enumeration became a real recursive walk**, which is what the whole change was for: `PWQ-6`'s
rebuild needs to list a prefix's contents without traversing every ticket in the store. The walk
carries a component stack rather than rebuilding a path per directory, descends into directories
and records files -- so an entry's *kind* decides which namespace it belongs to and the traversal
never guesses -- and skips a file at the partition root, which has no node path to belong to.

**Transitional API shape:** the public entry points take `impl Into<NodePath>` so a caller holding
either a `NodeName` or a `NodePath` compiles unchanged, which is what kept the workspace green
without migrating every caller in this item. `BG-4` narrows them to `&NodePath` once `NodeName` is
gone. Three `From` impls make it work: `NodeName`, `&NodeName`, and `&NodePath`.

**Callers that had to move with the types, because nothing else compiles:** the commit log now
records a swap's target as a path string (with a round-trip test for a nested one); the quorum
reader, repair queue, scrub and in-flight records key on paths; and in `bilbo`, the watch registry
is keyed on `NodePath`, `QueryCursor` holds paths, and `TicketId` gained `node_path()` -- one
component today, so the ledger's on-disk layout is unchanged, but moving tickets under a real prefix
later is now a change to that one function rather than to every call site.

**Three existing tests failed and were right to.** Two pinned the `<shard>/<node>` layout, and one
fed `a/b` to the commit log as its example of an invalid node name -- which is now a *valid*
two-component path. That last one is the clearest single illustration of what changed, and its
replacement says so in a comment.

14 new tests in [src/tests/hierarchy.rs](src/tests/hierarchy.rs) covering nesting, sibling paths
whose names prefix one another (`TICKETS` vs `TICKETSX`, the trap a string-prefix layout would fall
into), both collision directions, that a refused write leaves nothing behind, and enumeration over a
tree. 291 canopy lib tests and every integration suite pass; the full workspace builds and tests
clean, `cargo fmt --check` and `cargo clippy --all-targets` clean.

One unrelated flake was seen once during a `--workspace` run and did not reproduce in seven
subsequent runs; recorded in [UNRESOLVED-TEST-FAILURES.md](../../UNRESOLVED-TEST-FAILURES.md)
rather than dismissed.

## Moved 2026-09-02 -- BG-3: the child listing primitive

### <a id="bg-3"></a>BG-3 -- Add a child listing primitive: given a path, return its immediate children, distinguishing documents from child nodes. *(completed 2026-09-02 22:05:00 -04:00)*

`Store::list_children` reads one directory per partition rather than walking the store, so it costs
`O(children)`. This is the primitive `D221` originally asked for as a node-scoped document listing
(`BG-1` in its first framing); with a real hierarchy it needs no special case, because listing a
path's children is simply what a hierarchical store does.

**Documents and child nodes are two separate lists, not one tagged list.** A caller almost always
wants one or the other -- a collection's members, or the tiers beneath a prefix -- and folding them
together would make every caller re-split them. Keeping them apart also puts the one-namespace rule
in the type: a name appears in exactly one of the two, never both. Documents are leaf names
(`DocumentName`); child nodes are **full paths**, so a caller can descend without reassembling
anything.

**An absent path lists empty rather than erroring.** A node is not a durable object in its own right
-- nothing creates one but a write beneath it -- so "no children" and "no such node" are the same
fact, and distinguishing them would be inventing state the store does not keep. This is also what
`BG-6`'s node removal will need to mean by "empty".

Semantics match `list_documents` exactly, deliberately: the union across partitions, sorted output,
dotfiles and malformed entries skipped, presence only. A test asserts the agreement directly --
whatever the full traversal reports at a path must be exactly what the child listing reports as that
path's documents -- so the two primitives cannot drift.

8 tests added to [src/tests/hierarchy.rs](src/tests/hierarchy.rs) (22 in that file now), including
that a listing does not reach into sibling prefixes, that it unions a document in one partition with
a child node in another, and that dotfiles and foreign entries are skipped. Full workspace builds and
tests clean; `cargo fmt --check` and `cargo clippy --all-targets` clean.

## Moved 2026-09-02 -- BG-4: `NodeName` removed, callers on paths (closes BG-M1)

### <a id="bg-4"></a>BG-4 -- Remove `NodeName` and `ShardDepth` from the public surface and migrate every caller to `NodePath`. *(completed 2026-09-02 22:19:24 -04:00)*

`NodeName`, `NodeNameError` and the last of `ShardDepth` are gone; `NodePath` is the only way to
address a node. `From<&NodePath> for NodePath` survives the two `NodeName` conversions it sat beside,
because it is what lets the store's `impl Into<NodePath>` signatures accept a borrow.

**A mechanical conversion, as planned:** each reserved name became a one-component path, so no
collection's on-disk layout moved. The migration funnelled through one helper per module --
`TicketId::node_path`, `singletons::node_name`, `local_node`, `idempotency_node`,
`pending_work_node`, and `gaffer`'s `node_for` -- which is why a type used in ~40 places took a
handful of edits. `TicketId::node_name` was **replaced** rather than kept beside `node_path`, since
carrying two spellings of one address is exactly the drift this item exists to end. Adopting real
prefixes stays per-collection work; `PWQ-5.1` is the first.

**A mistake of mine, found and repaired here rather than shipped.** While stripping the shard tests
from `names.rs` during `BG-2`, I truncated the file at the `ShardDepth` section marker -- which also
deleted the `DocumentName` and `Nonce` sections that followed it. 17 valid tests were silently lost
and the suite stayed green, because deleted tests do not fail. They are restored from
`eeb7afe:crates/canopy/src/tests/names.rs`, and only the genuinely obsolete `NodeName` section is
gone (its per-component validation is `node_path.rs`'s now). The lesson worth keeping: a
truncate-at-marker edit deletes everything after the marker, not the section it names.

**Verified against the real risk of a sweeping rename**, which is that a blanket replace compiles
while meaning something different. The whole workspace builds in debug and release, every test
passes, and `cargo clippy --all-targets` is clean -- including one warning it raised on a
`.clone().into()` left by the conversion, which was a genuine redundancy once both sides were paths.

One failure in the full-workspace run was the **already-recorded** green-door flake
([UNRESOLVED-TEST-FAILURES.md](../../UNRESOLVED-TEST-FAILURES.md) line 178,
`remove_engine_emits_a_skipped_event_when_no_file_was_present`), not a regression from this item; a
re-run was clean.

**`BG-M1` is complete.** `canopy` is the hierarchical path store `D40`/`D54` specified: paths in,
one directory per component on disk, one namespace per level, and a child listing that costs what
it lists. `BG-M2` (document and node removal) remains.

## Moved 2026-09-02 -- BG-5: transactional document removal

### <a id="bg-5"></a>BG-5 -- Add document removal as a transactional operation. *(completed 2026-09-02 22:57:14 -04:00)*

`Swap` gained an [`Effect`](src/transaction.rs) -- `Write(body)` or `Remove` -- so a removal is an
ordinary swap-set member. Writes and removals share one type because a transaction must mix them:
`D216` needs a queue entry's removal to commit with whatever else the action changed, which is
`D53`'s whole purpose. Constructors are `Swap::remove` and `Swap::remove_conditional`;
`Swap::body()` became `Option<&DocumentBody>`.

**A removal turned out to be simpler than a write, not harder.** It stages nothing -- there is no
body to place, and the committed document must stay untouched until after the commit point, which
"stage nothing" achieves exactly. Two consequences fall out: a crash before `prepare` needs no
rollback for removals (nothing was staged), and the intent sidecar is unnecessary. That sidecar
exists to disambiguate "temp lost before `prepare` became durable" from "already renamed"; a removal
has no temp, and absent is precisely the state it was asking for however it got there, so there is
no ambiguity to resolve and no `MissingStagedTemp` distinction to make.

**Idempotence is specified, not incidental.** Removing an already-absent document succeeds, because
`D53` recovery rolls a prepared transaction forward by replaying it -- a removal that failed the
second time would turn a crash between `prepare` and `end` into a store that can never finish
recovering. A caller wanting "fail if it is not there" writes `remove_conditional`, whose digest
precondition cannot hold against an absent document and so rejects before the commit point.

**The precondition vocabulary is reused rather than extended**, because the question a removal asks
about current state is exactly the question a write asks. There is deliberately no absence-conditional
removal: "delete it only if it is already gone" is a no-op whenever its precondition holds, so the
API offers no way to write one, and the commit log rejects a record carrying one rather than
replaying a contradiction.

**Two seams beyond the item's letter, each because leaving them would have been silently wrong:**

* `CommitObserver` gained a defaulted `removed(node, document)`. A removal has no body to hand
  `committed`, and skipping the notification would leave an observer reporting a document that no
  longer exists. The default is a no-op so existing observers compile, and its doc says plainly that
  ignoring a removal *is* a choice.
* bilbo's `handle.rs` require-folding assumed the swap it folds onto has a body. Made total across
  all four combinations rather than unwrapped -- a `Digest` require folded onto a removal becomes a
  conditional removal. Nothing in bilbo builds a removal yet (`PWQ-5.1` is first), so this is the
  landmine removed rather than a behaviour change.

`remove_document` was added as the LAY-2 per-partition sibling of `write_document`, since the
transactional path needed the primitive anyway and the layer's shape should stay symmetric.

The commit log's `WireSwap` carries `remove` and an optional `body` as separate fields rather than a
tagged union, so a record written before removals existed still reads: an absent `remove` is a write,
which every existing record is.

23 tests in [src/tests/removal.rs](src/tests/removal.rs) covering the effect vocabulary, all-partition
deletion, idempotence, sibling and node survival, mixed transactions (including that a rejected
precondition anywhere leaves the removal undone), the three precondition outcomes, the full `D53`
crash matrix (prepared rolls forward, unprepared rolls back, half-applied completes), commit-log
round-trip, and the per-partition primitive.

**Verified by revert-probe rather than trusted**: every test passed on the first run, so
`remove_committed` was temporarily neutered to return success without deleting -- 10 of the 23 failed,
confirming the tests bite. 335 canopy lib tests, the full workspace suite, debug and release builds,
`cargo fmt --check` and `cargo clippy --all-targets` all clean.

## Moved 2026-09-02 -- BG-6: transactional node removal (closes BG-M2)

### <a id="bg-6"></a>BG-6 -- Node removal with `rmdir` semantics, as a member of a swap set rather than a standalone operation, refused unless the node is empty *after* the transaction's own effects. *(completed 2026-09-02 23:29:00 -04:00)*

`BG-6` explicitly asked for a decision on whether node removal joins a swap set or stands alone,
and for that decision to be documented rather than assumed. It joins the swap set. The reasoning
and its one genuinely novel consequence are recorded here.

**The driving case decided the shape.** `D216`'s queue must, in one atomic step, remove a pending
entry's last document *and* the node that held it. A standalone `remove_node` cannot express that:
the caller would have to remove the document, then remove the node, and a crash between the two
leaves an empty node behind -- a leak that grows without bound over the queue's lifetime, and one
no reader could distinguish from a node whose entry is mid-write.

**Emptiness is therefore a post-transaction precondition, and that is new.** Every other `D53`
precondition asks about state *before* the transaction: this document holds that digest, that
document is absent. Emptiness cannot, because the driving case makes the node non-empty at the
moment the transaction begins and empty only once its own effects land. Phase 1 therefore computes
the node's contents *as the set will leave them* -- subtracting the documents this set removes at
that node, adding the ones it writes there -- and refuses only if something would still remain.

The addition side of that arithmetic is, today, unreachable: a set that writes at or beneath a node
it removes is refused outright at construction (`SwapSetError::WriteBeneathRemovedNode`) as
contradictory, since neither ordering gives the caller what they asked for. It is kept anyway as a
total accounting rather than an assumption, so the rule stays correct if that construction check is
ever relaxed.

**Soundness rests on `D116`.** A post-transaction check is only sound if nothing can change the
node between the phase-1 check and the phase-4 apply. `D116`'s single writer per store root
guarantees exactly that, which is why this shape is available to `canopy` and would not be to a
multi-writer store.

**The refusal carries what would remain**, split into documents and child nodes
(`RejectedPrecondition::NodeNotEmpty`). "Not empty" alone leaves a caller guessing which of two
quite different mistakes they made -- a sibling document they forgot, or a child node they did not
know existed. Because a node removal names no document, `TransactionOutcome::Rejected.document`
became `Option<String>`; `bilbo`'s require-folding treats a `None` as what it is -- never a
require's target, since a require always names a document -- and falls through to its optimistic
retry.

**The apply is non-recursive by construction, not by intent.** `apply_node_removal` uses
`remove_dir`, which the OS itself refuses on a non-empty directory. Even if the phase-1 check were
somehow wrong, `rm -r` is unreachable rather than merely unrequested. Removing an absent node is
success, for the same reason as `BG-5`: `D53` recovery replays a prepared transaction, so making the
second application an error would make a crash between apply and `end` unrecoverable.

**The commit log had to carry the removals**, or the whole transactional choice would be defeated:
past the commit point the removal is promised, and only the log can keep that promise across a
crash. `WireRecord::Prepare` gained a `remove_nodes: Vec<String>` field, defaulted and omitted when
empty, so a record written before node removals existed still reads as the no-removals transaction
it was.

28 tests in [src/tests/node_removal.rs](src/tests/node_removal.rs) covering the construction rules
(duplicate removal, write at and beneath a removed node, the sibling `RECORDS`-vs-`RECORD` case that
a string-prefix test would get wrong, and the document-removal-at-a-removed-node case that must be
allowed), all-partition removal, the driving last-document-plus-node case, both refusal reasons with
their payloads, idempotence, all-or-nothing across both effect kinds, sibling and parent survival,
re-creation after removal, the full `D53` crash matrix (prepared rolls forward, unprepared rolls
back, half-applied completes), and the commit log's durable shape including that an empty removal
list is not written.

**Verified by revert-probe rather than trusted**: all 28 passed on the first run, so three separate
neuterings were applied in turn -- a no-op `apply_node_removal` (8 failed), an emptiness check that
never refuses (5 failed), and a commit log that drops the removals (4 failed) -- confirming each
limb of the feature is independently pinned. 363 canopy lib tests, the full workspace suite, debug
and release builds, `cargo fmt` and `cargo clippy --all-targets` all clean.

## Moved 2026-11-10 -- Formal model tooling (M0 of [CHECKLIST.md](CHECKLIST.md))

### <a id="fm-01"></a>FM-0.1 -- JDK and pinned tla2tools.jar installed; versions and commands recorded in the repository instructions. *(completed 2026-11-10 08:35:37 -05:00)*

Microsoft Build of OpenJDK 21 via winget; `tla2tools.jar` v1.8.0 at
`%USERPROFILE%\.tla\1.8.0\`, its SHA-256 checked against GitHub's published digest. Recorded
under "TLA+ / TLC" in [copilot-instructions.md](../../.github/copilot-instructions.md). WSL has
no JDK, so TLC runs on the Windows host only.

### <a id="fm-02"></a>FM-0.2 -- `tools/run-tlc.ps1` model-checks a spec and exits non-zero on any violation. *(completed 2026-11-10 08:35:37 -05:00)*

[run-tlc.ps1](../../tools/run-tlc.ps1). Shown to gate both ways on a scratch spec: a violated
invariant exits 12, a holding one exits 0. TLC's generated trace-explorer spec is suppressed so
nothing is written beside a checked-in spec.

## Moved 2026-11-10 -- First spec slice (M1 of [CHECKLIST.md](CHECKLIST.md))

### <a id="fm-11"></a>FM-1.1 -- `spec/PointerPublication.tla` models one document's non-transactional write, collection, crash and reopen per `Vfs` call. *(completed 2026-11-10 08:48:39 -05:00)*

[PointerPublication.tla](spec/PointerPublication.tla) with
[PointerPublication.cfg](spec/PointerPublication.cfg) (three pointer replicas, two blob
replicas, three versions, two writes, one crash). Every filesystem step may fail instead
(`Fail`), a crash may fall between any two steps, and the starting transaction stays journalled
so every reopen re-runs its collection. The configuration checks exhaustively with no violation.

### <a id="fm-12"></a>FM-1.2 -- Safety invariants for the durable and live pointer majorities, shown to bite on the `D1` defect. *(completed 2026-11-10 08:48:39 -05:00)*

`DurablePointerHasBlob` and `LivePointerHasBlob`. With the `RV7-1` sync disabled
([PointerPublication-NoCollectSync.cfg](spec/PointerPublication-NoCollectSync.cfg)) TLC finds
`D1` unaided and with three pointer replicas rather than the one the review used: a write
renames two replicas but fails before the second parent sync, the live majority says the new
version while the durable one says the old, a warm reopen collects the old blob from every
replica, and the durable majority then names nothing.

### <a id="fm-13"></a>FM-1.3 -- The `E1` property, violated by the current protocol as reviewed. *(completed 2026-11-10 08:48:39 -05:00)*

`IdleImpliesSettled`: with no operation in progress the namespace has a majority, a version or
absence. Expressed as an invariant rather than a temporal property because "no writer running"
is a state, so the invariant is the stronger and cheaper form.
[PointerPublication-Settled.cfg](spec/PointerPublication-Settled.cfg) reports it violated with
no crash at all: a write fails after two renames (`[C, C, A]`), the next write reads `C` and
fails after one (`[B, C, A]`). This configuration is the acceptance check for `FM-2`.

## Moved 2026-11-10 -- Deciding the `STRANDED-VOTE` guard (M2 of [CHECKLIST.md](CHECKLIST.md))

### <a id="fm-21"></a>FM-2.1 -- Four candidate guards modelled and checked; resolving before each write and a durable publication record both hold. *(completed 2026-11-10 12:27:58 -05:00)*

The guards are selected by the `Fix` constant in
[PointerPublication.tla](spec/PointerPublication.tla), one configuration each. Resolving only when
the live replicas disagree fails (live unanimity hides a durable split), and a process-memory
fence fails (reopen clears it). The comparison, with costs, is the decision "Guards against
`STRANDED-VOTE`, compared in the model" in [DESIGN-NOTES.md](DESIGN-NOTES.md).

## Moved 2026-11-10 -- Write surface onto `Store` (M2 of [CHECKLIST.md](CHECKLIST.md))

### <a id="ws-1"></a>WS-1 -- `WriteMonitor` inventoried: the writer gate covers everything but the off-latency repair drain, which alone needs a thread. *(completed 2026-11-10 13:13:48 -05:00)*

The capability table and the callers are recorded under "What `WriteMonitor` provides, and what
each part needs" in the decision "The public write surface belongs on `Store`" in
[DESIGN-NOTES.md](DESIGN-NOTES.md).

## Moved 2026-11-10 -- Model several processes (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="odi-1"></a>ODI-1 -- Writers of different versions: schema versions with one-way exclusive upgrades, attachment in the contract, and a diagnostic registry of attached handles. *(completed 2026-11-10 14:56:41 -05:00)*

Decided in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Several processes may open one store"; the three
ends considered and the reasoning are in
[DESIGN-SESSION-2026-11-10-multi-process.md](design-sessions/DESIGN-SESSION-2026-11-10-multi-process.md).

## Moved 2026-11-10 -- Write surface onto `Store`, continued (M2 of [CHECKLIST.md](CHECKLIST.md))

### <a id="ws-2"></a>WS-2 -- The `Store` surface decided: logged, unlogged, read, management and repair verbs, an optimistic `snapshot`, read-only callback views, and a feed of every write. *(completed 2026-11-10 15:10:02 -05:00)*

Recorded under "Choices made for the surface" in the decision "The public write surface belongs
on `Store`" in [DESIGN-NOTES.md](DESIGN-NOTES.md); the discussion that reached it is in
[DESIGN-SESSION-2026-11-10-multi-process.md](design-sessions/DESIGN-SESSION-2026-11-10-multi-process.md).

### <a id="ws-3"></a>WS-3 -- The decided surface added to `Store`: source-drawn nonces under durable claims, logged verbs, read-only callback views, an optimistic `snapshot`, the outermost-holder log reset, the commit feed and a random source behind `random-nonce`. *(completed 2026-11-10 18:05:29 -05:00)*

The verbs are added beside the ones that take a nonce per call, under interim names (`update`,
`apply`, `write_replicated`, `drain_repair_backlog`), because moving the existing callers is
WS-4's work; WS-4 carries the convergence onto the decided names. The claim mechanics, the
outermost-holder reset, and the correction that a captured clone's write lands at once (the
writer gate is re-entrant per thread) are recorded under "Choices made for the surface" in
[DESIGN-NOTES.md](DESIGN-NOTES.md).

Two behaviours reached the existing verbs and their tests, because they are properties of the
store rather than of the new surface: a `begin` whose transaction id the commit log already
holds is refused for every transaction, so seeding helpers that reused one nonce were given
distinct ones and a reserved-name test empties the log before reusing `CON`; and the apply now
reads the log once before `begin`, so a recovery-read fault test targets the second log read.
A forced collision on each nonce-named artifact -- a held claim, a dead claim, blob staging,
namespace staging, a recorded transaction id, a quarantine name -- is refused with the orphan
left byte-for-byte intact.

### <a id="ws-4"></a>WS-4 -- Every caller moved to the `Store` surface: public writes draw claimed nonces from the source, `init`/`open` take `StoreOptions`, the building blocks are crate-private, and `WriteMonitor` is removed. *(completed 2026-11-10 18:29:09 -05:00)*

The decisions this item settled -- removing the monitor rather than hiding it, and keeping the
explicit-nonce verbs only as crate-private test internals -- are recorded under "Choices made
for the surface" in [DESIGN-NOTES.md](DESIGN-NOTES.md), and the monitor's own decision (ECAT-12)
carries a superseding banner.

The monitor's tests were ported to the `Store` verbs in `src/tests/verbs.rs`, behaviour for
behaviour, except three that tested the actor itself: dropping it, its `Debug` and error
types, and the idle-time repair drain, which the decided surface replaces with the explicit
`repair_reported_damage`. Integration tests that must name a nonce -- to place a fault on a
staging path, or to use a reserved device name -- do it through the store's source; the chaos
harness gained a queue-fed source for that.

Two integration tests needed a populated commit log after a successful write, which the
outermost write now empties: one replays two ended transactions and gets its log by making the
truncation fail, and the recovery-read fault test counts the two log reads a clean apply now
makes. The content-store scale tests drive `ingest_blob` and `retain_blobs` directly, so they
moved into the unit tests; where they should live is WS-5's decision.

### <a id="ws-5"></a>WS-5 -- The content-store scale tests stay unit tests at full scale, with a 2 s budget for their module. *(completed 2026-11-10 20:05:06 -05:00)*

They had run far over the 1 s unit-test budget. Two fixes in acadia removed most of the cost:
`MemFs` directory syncs became proportional to what changed[^mf-1], and each test now opens a
`MemFs::fork` of a store populated once per replica count[^mf-2]. A profile of what remained
found it spread across the ingest path with no hotspot, and the engineer accepted the
remaining overrun with a 2 s budget for this module. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "The content-store scale tests are unit tests with a 2 s
budget".

[^mf-1]: `MF-1` in [COMPLETED-CHECKLIST.md](../acadia/COMPLETED-CHECKLIST.md#mf-1)
[^mf-2]: `MF-2` in [COMPLETED-CHECKLIST.md](../acadia/COMPLETED-CHECKLIST.md#mf-2)

## Moved 2026-11-10 -- Model several processes, continued (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="mp-1-1"></a>MP-1.1 -- Processes, death and writer exclusion are modelled in `Coordination.tla`, with the waiting model later steps reuse. *(completed 2026-11-10 20:46:56 -05:00)*

The anchor is hyphenated because `mp-11` is the anchor `MP-11` takes.

[Coordination.tla](spec/Coordination.tla) models processes that attach, request writer
exclusion, write in three phases, release, withdraw, are refused, and die at any step, apart
from a host crash that kills them all and leaves the coordination state untrusted. Writer
exclusion is an OS lock released on death plus an ownership record that survives it; acquiring
is three steps (lock, fence, record), and a holder told that recovery is required writes
nothing. Requests carry their own outcome and there is no queue in the state. Configurations
with two and three processes check the invariants and action properties. Death while the
modification count is being published needs the count and is MP-1.2's.

Why it is believed correct: each rule has a control that reverses it and must fail, and the
three controls fail on the property that guards that rule. Five witness configurations show
that a holder dying before its first effect, mid-write and after its last effect, a restart
alone, and refused, withdrawn and dead requests are all reachable, so no property holds for want
of a state to check. A probe that broke the contract's rules one at a time in scratch copies of
the spec was caught by the intended property each time, including a separate case that only
`UnresolvedWorkIsNeverInvisible` can catch. The scenarios in the design note were each confirmed
as behaviours of the model.

The work found one requirement the contract text left implicit: a clean release must clear the
ownership record before it drops the lock. It is recorded in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Writer exclusion and its ownership record, modelled in
`Coordination.tla`" and queued in MP-5 and MP-8.

### <a id="mp-1-2"></a>MP-1.2 -- The modification count, the fence, the generation and reads modelled in `Coordination.tla`. *(completed 2026-11-10 21:37:03 -05:00)*

[Coordination.tla](spec/Coordination.tla) now brackets each write with the count, published in
two steps so a death or failure between them leaves the previous value; models every way an
operation ends, nested operations, and death at each point of a publication; advances the
generation on each acquisition and ties a holder's cache to it; and has readers in any process
sample, observe a transaction's two swaps in separate steps, sample again and classify with
`Store::undisturbed`. A host crash may roll the count back, and untrusted state reads as odd.

Why it is believed correct: the item's two required controls -- a sample assembled from separate
parts, and a cached sample invalidated late -- each violate the read classification, as do three
more controls for the other rules. Witnesses show each failure path, each death point during a
publication, settled, torn and failed-transaction reads, and caches both kept and reloaded. A
probe broke each new rule in scratch copies of the spec and was caught every time; nine of the
dedicated properties were then checked on their own against the fault meant for them, so none
holds only because a broader property fires first.

The model assumes the contract's ordering rules rather than checking them, since its steps are
sequentially consistent; that and two other implementation requirements are queued in MP-5. The
decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The modification count, the generation and
reads, modelled in `Coordination.tla`".

### <a id="mp-1-3"></a>MP-1.3 -- The admission gate and the attachment tiers modelled in `Coordination.tla`. *(completed 2026-11-10 23:37:55 -05:00)*

[Coordination.tla](spec/Coordination.tla) now has processes attach through the admission gate and
the reader and writer tiers in the contract's order, holding the gate only until they hold the
reader tier, checking the per-layer admission rules under the shared tiers, and being admitted or
refused; upgraders convert by releasing their tiers, taking the gate exclusively, then the tiers
exclusively in order, checking the schemas again, and either giving up or completing. Who holds
what follows from where each process is, so a death releases everything. Waiting handles can give
up, which a constant switches off so that a wait that never ends is a deadlock.

The item took the schema movement as given. The model has one abstract completion step, which
moves a layer to its target and the oldest reader schema with it for an upgrade unsafe for
readers, and records an upgrade in progress if its upgrader dies in the body; the body, intent,
resumable steps and cumulative reader compatibility are MP-2's, and clones and the drain MP-1.4's.

Why it is believed correct: the required control -- an upgrader that waits for the gate while
holding a tier -- deadlocks, as do an upgrade that begins holding writer exclusion and an unsafe
upgrade that takes the writer tier before the reader tier; three further controls break the
gate, the tiers' compatibility and the check's place. Deadlock-free configurations with no
process giving up or dying pass for each mix of upgraders, writers and readers. Witnesses reach
each case of the admission table, each way an upgrade ends and each wait the protocol creates.
A probe that broke each rule in scratch copies of the spec was caught by the intended property
each time, the order property was checked alone against the three deadlock controls, and the two
checks that were not caught were shown to be implied by the gate and the order.

The work found that the contract's upgrade sentence lists the writer tier before the reader tier
and an implementation that follows it deadlocks; the reader tier must come first. It is recorded
in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The admission gate and the attachment tiers, modelled in
`Coordination.tla`" and queued in MP-5.

### <a id="mp-1-4"></a>MP-1.4 -- Clones, leases and the upgrade drain modelled in `Coordination.tla`. *(completed 2026-11-11 02:48:25 -05:00)*

[Coordination.tla](spec/Coordination.tla) now counts the operations in flight on each handle --
its clones' and its own reads and writes -- as leases. An upgrader first drains: it refuses new
operations on every clone and waits for the leases to end while it still holds its tiers, and
only then releases them and asks for the gate. A call made from inside an operation is refused.
A drain can be cancelled, which leaves the handle attached; a conversion cancelled or failing
after the drain, including at the recheck, leaves it detached, from where it attaches again as an
ordinary admission or is dropped. A death ends every lease with its process.

Why it is believed correct: the required control -- an upgrade started from inside an operation,
here a callback during a read -- deadlocks on that read's lease, and four further controls break
the drain's wait, the refusal of new operations, the cancelled drain and the cancelled
conversion. Deadlock-free configurations with no process giving up or dying pass with clones'
operations in flight. Witnesses reach each case, including the call refused from inside a read
and a write and a death ending the leases. A probe that broke each rule in scratch copies of the
spec was caught by the intended property every time; it first found that a property written in
terms of the model's own lease count could not catch a fault in that count, so the two
properties about leases are stated over the raw variables.

The model gives a clone's operation no behaviour but holding a lease, so a wait inside such an
operation is not checked; the model's reason is recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md)
"Clones, leases and the upgrade drain, modelled in `Coordination.tla`". The requirement that
the refusal be decided by the caller's own operation context, not by whether the handle has any
lease, is queued in MP-7.

### <a id="mp-1-5"></a>MP-1.5 -- The registry modelled in `Coordination.tla`. *(completed 2026-11-11 03:35:55 -05:00)*

[Coordination.tla](spec/Coordination.tla) now has a registry of entries, each with a claim lock and
a liveness lock that a death releases. A handle registers after its check and before its attach
returns -- claiming an entry, trying its liveness lock, writing its token, and letting go of the
claim lock last -- or attaches without an entry when every one is held, which the registry
records. It unregisters before it lets go of its tiers, including at an upgrade's conversion, and
updates its entry when it starts or stops draining. Listings run on a thread of their own,
visit the entries in turn under each claim lock, report an entry live only if the liveness probe
was refused, and say whether they may be incomplete. Every acquisition of a registry lock is a
try, a death releases the locks and changes no entry, and a host crash discards the registry.

Why it is believed correct: the required control -- a listing that inspects an entry without
claiming it -- reports a dead handle live, and five further controls break the registrant's
claim ordering, the entry's following of the attachment, claiming before writing, probing before
reuse, and the listing's rule for saying it may be incomplete. A configuration with no giving up
or dying and a registry finds no deadlock. Witnesses reach each way a registrant moves on, an
entry reused after its handle died, both kinds of unregistration, each kind of listing report,
and a death at each point of registering. A probe that broke each rule in scratch copies of the
spec was caught by the intended property every time, and the one mutation that stopped clearing
an entry on unregistration was shown to be invisible to every property.

The work found that the contract's "listings then say they may be incomplete" cannot be carried
by the entries: a listing that infers it from what it sees misses a handle that attached
unregistered, and a claim lock held for a moment can send a registrant on while an entry is free.
The registry needs an overflow record that listings read. It is recorded in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "The registry of attached handles, modelled in
`Coordination.tla`" and queued in MP-5.

### <a id="mp-1-6"></a>MP-1.6 -- The creation reservation modelled in `Creation.tla`. *(completed 2026-11-11 07:27:48 -05:00)*

[Creation.tla](spec/Creation.tla) is a model of its own, because creation ends at a marker that
[Coordination.tla](spec/Coordination.tla) begins with and needs a file's existing and its
being durable as separate facts. Creators and openers use one of two implementations whose
creation exclusions do not exclude each other. A creator reads the root, takes its
implementation's exclusion, reads the root again under it, and publishes the reservation with an
exclusive publish-if-absent or, as a resumer, confirms that the marker is absent, the reservation
unchanged and the root unoccupied. It makes the reservation durable, then each artifact durable
before the next, the marker last, and lets go of the exclusion when the marker is durable. A
resumer compares its inputs with the reservation's. A death changes nothing in the root; a host
crash keeps what is durable and keeps or loses each other file on its own. An opener reads the
root and opens it only through the implementation the reservation names.

Why it is believed correct: the required control -- a reservation published in two writes --
lets another creator read a reservation that is not complete, and the other controls break the
reservation's durability before the artifacts, the durability of each artifact before the next,
the exclusivity of the publication, the exclusion a resumer takes, the resumer's second read of
the root, its comparison of inputs, an open's check of the implementation, an open's making the
marker durable, and the refusal of an occupied root. Configurations with no giving up or dying and
with failures find no deadlock, and witnesses reach each outcome of a creator and an opener, a
resume after a death and after a host crash, and each state a crash can leave. A probe that
broke the resumer's syncing, the crash's keeping of what is durable and the occupied-root checks
in scratch copies of the spec was caught by the intended property every time, and removing the
opener's exclusion was shown to be invisible to every property.

The work found that an opener must make the marker durable before it relies on it, since a
creator that dies between publishing the marker and making it durable leaves it visible and
exposed to a host crash (`UNSYNCED-MARKER`). It is recorded in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Creating a store root, modelled in `Creation.tla`" and
queued in MP-5; the requirement that publish-if-absent leave a complete file or none even when
power is lost is queued in AC-1.

### <a id="mp-2-1"></a>MP-2.1 -- Transactions and the commit log modelled in `Coordination.tla`. *(completed 2026-11-11 08:10:04 -05:00)*

[Coordination.tla](spec/Coordination.tla) has a switch, `Txn`, that makes a write a transaction
over a commit log, staging and the namespace: `begin`, ingest, `prepare` (the commit point), the
two swaps, `end` and the sweep of the staging, with the count bracketing the whole of it. A
failure before `prepare` is rolled back -- the staging swept and the log reset, with nothing
visible in the namespace -- and one at or after it, including the failure of the prepare append
itself, whose record may or may not have been written, sets the fence and leaves the count odd and
the log unresolved. The log is reset only by a holder with nothing in flight, and only a settled
one. With the switch off a write is the abstract operation the earlier items use, and every
earlier configuration is unchanged.

Why it is believed correct: the required controls -- a reset made while a transaction is in
flight, and one made by an acquirer told recovery is required -- each discard a prepared
transaction that only the log lets recovery finish, and four further controls break the commit
point's ordering: a swap before `prepare`, a `prepare` before ingest, an `end` before the swaps,
and a failure after `prepare` handled as a rollback. Witnesses reach each point at which a
transaction can fail, each point at which a holder can die with another process attached and the
next acquirer be told, and a host crash leaving a prepared transaction. A probe that broke each
rule in scratch copies of the spec was caught by the intended property every time. Two
isolated-property runs that expected a control to break a property it was not written for passed,
which showed that property is not what that control breaks.

The model keeps only the log's tail, since transactions are serialised and recovery depends on
nothing earlier; its reasons, and what it leaves to
[PointerPublication.tla](spec/PointerPublication.tla), are in [DESIGN-NOTES.md](DESIGN-NOTES.md)
"A transaction and the commit log, modelled in `Coordination.tla`". Recovery itself is MP-2.2's.

### <a id="mp-2-2"></a>MP-2.2 -- Recovery and its discovery modelled in `Coordination.tla`. *(completed 2026-11-11 09:09:07 -05:00)*

Under the `Txn` switch, [Coordination.tla](spec/Coordination.tla) lets a holder that was told
recovery is required, or whose own transaction failed unresolved, run recovery from the commit
log alone: a prepared transaction is rolled forward through its swaps and its end record, one
that was begun and not prepared is rolled back by sweeping its staging before the log is reset,
the even count and the trusted state are published together, and the fence is cleared last.
Every step is idempotent and takes what it needs from durable state, so a recoverer that stops
between steps, or dies, leaves the rest to the next, which finds the fence, the record or the
untrusted state and starts from the log. Discovery, a call any attached handle can make, reads
the fence, the restart state, the ownership record and whether the lock is held in one step,
reports recovery required for the fence, untrusted state or a record beside a free lock, reports
a live holder's transaction as not requiring it, and changes nothing but its own report. A
bound, `MaxDiscoveries`, keeps discovery out of every configuration that sets it to zero, so
every earlier configuration is unchanged.

Why it is believed correct: the required controls -- discovery that trusts the ownership record
alone, a fence cleared when recovery starts, a trusted count published before the namespace is
whole, and a recovery that rolls a prepared transaction back -- each violate the property that
states the rule, and the first three also show the harm: a live holder's work reported as
abandoned, a stopped recoverer's unresolved work left unmarked so that the next transaction
begins over it, and a read that accepts a half-applied store. Further controls break discovery's
reading of the fence and of the restart state, a discovery that clears the fence it finds, and
trust restored before the swaps. Witnesses reach each recovery path, each step a recoverer can
die after with the next acquirer told, a recovery resumed after an earlier one died, once
between its swaps, a crash that rolled the count back over a prepared transaction, and
discovery finding each signal, a live holder's transaction and a healthy store. A probe that
broke each rule in scratch copies of the spec was caught by the intended property every time.

The model settled what the contract left open: the count and the trust are one publication that
also drops cached samples, the fence is cleared after it and not before, and discovery is one
observation, which an implementation must make consistent. Each is queued in MP-6 and MP-10,
and FM-4.1 now names only what lies beneath the model's staging unit. The design note
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Recovery and its discovery, modelled in `Coordination.tla`"
records four timelines. Recovery of an upgrade's intent is MP-2.3's.

### <a id="mp-2-3"></a>MP-2.3 -- The schema upgrade's body modelled in `Coordination.tla`. *(completed 2026-11-11 11:16:43 -05:00)*

Under a switch, `UpSteps`, [Coordination.tla](spec/Coordination.tla) gives an upgrade a body in
place of its one-step completion. An upgrader that holds its tiers takes writer exclusion last,
and finds it free; it starts only from a store that needs no recovery, so one told that recovery
is required releases and its upgrade is refused. Under exclusion and inside the count's bracket
it records a durable intent naming the layer being upgraded, makes `UpSteps` idempotent migration
steps that are each durable when they end, advances the layer's schema only after the last,
clears the intent, and publishes the closing raise. The body cannot be rolled back: a failure or
a cancellation in it sets the fence and leaves the intent and the count odd, as the death of its
upgrader does. Recovery of an interrupted upgrade is resuming it, before the rest of recovery,
from the intent, the progress and the schema that durable state shows, by a handle that speaks
the target schema; a writer is admitted during an upgrade only if it speaks the target schema, so
a handle that speaks only the source schema never holds exclusion to resume it. A bound,
`MaxUpgrades`, counts upgrade starts apart from write requests, and with `UpSteps` zero every
earlier configuration is unchanged.

Why it is believed correct: the required controls -- a migration step made before the intent, a
schema advanced before the last step, an interrupted upgrade rolled back, and a resumption by a
handle that speaks only the source schema -- each violate the property that states the rule, as
do an upgrader that goes on after being told that recovery is required and a clone that starts
an operation during the body. Witnesses reach the intent recorded, each step, the schema
advancing and an upgrade completing through its body; an upgrader that gives up, is refused or
fails; an upgrader dying before the intent, before its first step, between steps, after its last
step and after the schema advances, each followed by a next acquirer that is told; a recovery
resuming at each of those points, being stopped and dying; and discovery meeting a live
upgrader's body and finding an interrupted upgrade. A probe that broke each rule in scratch
copies of the spec was caught by the intended property every time.

The model settled what the contract left open: an upgrader finds writer exclusion free rather
than waiting for it, because it holds the writer tier exclusively; an upgrade is refused rather
than begun over unresolved work; and an interrupted upgrade is never rolled back, so a store
whose upgrade failed stays recovery-required for every handle that speaks only the source
schema, and only a handle that speaks the target schema can recover it. Each is queued in MP-7
and MP-10. The design note [DESIGN-NOTES.md](DESIGN-NOTES.md) "The schema upgrade's body,
modelled in `Coordination.tla`" records four timelines. Which readers may stay attached through
an upgrade, across layers, is MP-2.4's.

### <a id="mp-2-4"></a>MP-2.4 -- Cumulative reader compatibility modelled in `Coordination.tla`. *(completed 2026-11-11 12:34:26 -05:00)*

A scenario of [Coordination.tla](spec/Coordination.tla) can have more than one layer, each with its
own current schema and oldest admissible reader schema, and each upgrader names the layer it
upgrades and the floor of its upgrade, the oldest reader schema that can read what the upgrade
leaves. The store judges an upgrade against the layer's oldest admissible reader schema and never
against the current one: an upgrade whose floor is at or below it is safe for readers, and any
other takes the reader tier exclusively, which drains every reader before the upgrade begins, and
sets the oldest schema to its target when it completes. The judgment is recorded in the upgrade's
intent with the layer, the floor and the target. The admission rules are applied to every layer of
every attaching handle, and an upgrade of one layer leaves the rules, the oldest schema and the
current schema of every other layer as they were. For each layer the model keeps the data floor,
the highest floor among its completed upgrades, so that a reader that cannot read the data can be
named. Every earlier configuration explores exactly the states it did.

Why it is believed correct: the required control -- an upgrade judged against the current schema
and not against the oldest -- violates the judgment itself, the data floor and a reader's ability
to read the data, in one layer, with a body, and in the second of two layers. Further controls
leave the readers of an unsafe upgrade attached, set the oldest schema of every layer and not only
its own, and apply the admission rules for an upgrade in progress to every layer. Witnesses reach a
reader of an older schema attached through a safe upgrade, a reader two schemas behind through two
in a row, an upgrade that is unsafe against the oldest schema and safe against the current one, an
upgrade of one layer beside handles of another, a writer admitted to resume an interrupted upgrade
of one layer as an ordinary handle of the other, two layers upgraded in turn, and an unsafe upgrade
of the second layer. A probe that broke each rule in scratch copies of the spec was caught by the
intended property every time, once the scenarios started the layers at different schemas: two
probes first survived because both layers' upgrades moved to the same schema, so moving the wrong
layer changed nothing.

The model settled what the decision left open: an upgrade must state the oldest reader schema that
can read what it leaves, and the store, not the upgrade, judges it, because "safe" means nothing
without the oldest schema it is safe against; and an unsafe upgrade sets the oldest schema to its
target, so readers from its floor to its target are refused although they could read, which is the
decision as written and is left alone. The first is queued in MP-7 and the drain of readers is
tested in MP-10. The design note [DESIGN-NOTES.md](DESIGN-NOTES.md) "Cumulative reader
compatibility, modelled in `Coordination.tla`" records two timelines.

### <a id="mp-2"></a>MP-2 -- The part of transactions that processes interact through, recovery, and the schema upgrade's body modelled in `Coordination.tla`. *(completed 2026-11-11 12:34:40 -05:00)*

[Coordination.tla](spec/Coordination.tla) models a transaction over a commit log ([MP-2.1](#mp-2-1)),
recovery and its discovery ([MP-2.2](#mp-2-2)), the schema upgrade's body ([MP-2.3](#mp-2-3)) and
cumulative reader compatibility over several layers ([MP-2.4](#mp-2-4)). Each is behind a switch
or a bound that leaves every earlier configuration exploring exactly the states it did, so the
abstract write and the one-step upgrade remain the cheaper form for configurations that do not
exercise the detail. Whether they are retired once the refined forms are proven is the engineer's
decision, kept open in ODI-3.

## Moved 2026-11-11 -- Model several processes, decided (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="odi-3"></a>ODI-3 -- Both forms of a write and of an upgrade stay in the model for now. *(completed 2026-11-11 15:42:14 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The model clients rely on, and the model the
code is held to"; the options, with what each costs, are in
[DESIGN-SESSION-2026-11-11-checking-cost-and-the-client-model.md](design-sessions/DESIGN-SESSION-2026-11-11-checking-cost-and-the-client-model.md).
It rests on the targeted check of each work item, the tiers and runs scoped to what changed, and
schedules no work of its own.

## Moved 2026-11-11 -- Tooling for the model's checks (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="spec-1"></a>SPEC-1 -- The tools that keep the TLA+ configurations honest are in the repository, and the probe mutants are data beside the spec. *(completed 2026-11-11 17:03:11 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Probe mutants are data in the repository,
matched so that they survive edits to the spec"; the discussion is section 5 of
[DESIGN-SESSION-2026-11-11-checking-cost-and-the-client-model.md](design-sessions/DESIGN-SESSION-2026-11-11-checking-cost-and-the-client-model.md).
What moved, into [tools/](../../tools/):

- the generator of every `spec/Coordination*.cfg`, divided along its tables -- constants, main
  configurations, controls and witnesses -- under
  [tools/gen-coordination-cfgs/](../../tools/gen-coordination-cfgs/), and the generator of every
  `spec/Creation*.cfg`;
- the sweep's self-test, the counterexample summary, the header formatter, and a library of what
  the sweep and the probe runner share;
- [run-probes.ps1](../../tools/run-probes.ps1) and its mutants, from five scratch scripts to data
  under `spec/probes/`. Each mutant was re-expressed until it applied to the current spec and came
  out as recorded under the runner: caught by the property written for its rule, or equivalent
  where it says nothing checks the rule.

The state counts that a scratch script compared by hand did not move: they are derived numbers, and
`SPEC-2` records them with the last green run. Verified by regenerating every configuration, which
changed no file, and by the item-tier sweep of both specs, which found no mismatch.

## Moved 2026-11-11 -- Classifying the model's properties (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="cm-1"></a>CM-1 -- Each property of the models in `spec/` is tagged client or internal, and a client-visible one states its guarantee and the outcome it shows through. *(completed 2026-11-11 18:03:33 -05:00)*

The classification and the outcomes a caller cannot interpret without help are in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Who a property is for". The tag is the first line of a
property's header comment in `Coordination*.tla`, `Creation.tla` and `PointerPublication.tla`, and
[check-audience-tags.ps1](../../tools/check-audience-tags.ps1) fails a spec in which a property
that a configuration names has none, which is how the properties MP-3 and MP-4 write are tagged as
they are written. The edit changed comments only: the modules with their comments removed are
identical to what they were, and a sample of each spec's configurations and the probe corpus came
out as before.

## Moved 2026-11-11 -- Refining the publication model (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="mp-3-1"></a>MP-3.1 -- The `PointerPublication*.cfg` configurations are written from tables. *(completed 2026-11-11 18:25:35 -05:00)*

[gen-pointer-publication-cfgs.ps1](../../tools/gen-pointer-publication-cfgs.ps1) writes every
`spec/PointerPublication*.cfg` as the Coordination and Creation generators write theirs. It
reproduced the seven configurations that had been written by hand byte for byte, and the
item-tier sweep found each at the outcome its header states.

### <a id="mp-3-2"></a>MP-3.2 -- The publication record has live and durable state, and a settle makes it durable before it rolls forward. *(completed 2026-11-11 18:32:44 -05:00)*

The decision and its timeline are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The publication record's
live and durable state, modelled in `PointerPublication.tla`". The record is what a process reads
and what a crash leaves, behind the `RecordDetail` switch, with every fsync able to fail; with the
switch off the configurations that hold explore the states they did. The refinement found that the
guard as designed was unsound: a settle that rolls the replicas forward from a record whose fsync
failed makes the renames durable and not the record, and a crash then strands the vote. The
control that omits the settle's fsync reproduces it, and the corrected guard holds. The control
the item planned, one that ignores a failed clear, does not fail: a stale record is replaced by
the next write before it moves a pointer. The case that does fail needs an operation that moves
pointers without writing a record, which is MP-3.3.

### <a id="mp-3-3"></a>MP-3.3 -- Logged writes on one document, mixed with unlogged writes, and a settle that looks at the durable record. *(completed 2026-11-11 18:44:15 -05:00)*

The decision and its timeline (T25) are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The publication
record's live and durable state, modelled in `PointerPublication.tla`". A transaction's write is
the prepare record, the pointer swaps, the end record and the collection, behind the
`LoggedWrites` switch, with a recovery that rolls a prepared transaction forward; the ended record
a reopen re-runs collection for is state. The failure the item predicted is real: a logged write
that follows a failed clear collects the version the stale durable record names, and a crash
replays the record over the pointers. It is reproduced by the control that makes a settle look
only at the file, and prevented by a settle that fsyncs the record file in every operation. Both
guards hold beside logged writes. A logged write that skips the record guard fails, and one that
skips resolving does not, since its own recovery sets every replica. The cost of the corrected
settle, one fsync per operation, is recorded for FM-2.2.

### <a id="mp-3-4"></a>MP-3.4 -- The operations that settle before they act: checks, collection, repair, scrub and a lost pointer replica are modelled, and a control omits each settle. *(completed 2026-11-11 18:56:35 -05:00)*

The decision and its timeline (T26) are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The publication
record's live and durable state, modelled in `PointerPublication.tla`". The `Maintenance` switch
adds a precondition check, a standalone collection pass, a repair and a scrub, each beginning with
the settle under the record guard, and the loss of a pointer replica of a settled document. The
controls that omit the settle fail for the check, the collection pass, the unlogged write and the
logged write. The item predicted the same for repair and scrub, and it does not hold: each writes
only the vote's version to a replica that has none, so the model finds nothing wrong without the
settle, and whether the implementation settles before them is left to FM-2.2 with that finding.
Both guards hold with every invariant in the refined configurations. A lost replica separates
them without failing a safety property: the resolve guard restores it at the next write, and under
the record guard a publication that then fails part-way leaves no majority until the next settle.
A restart is modelled as recovery; a clean open that settles nothing is a question about many
documents and is carried to MP-4.

### <a id="mp-3"></a>MP-3 -- Refine the model of one document's publication until the choice between the two guards that hold rests on equal evidence. *(completed 2026-11-11 18:56:35 -05:00)*

The record guard's "holds" was provisional because the model wrote and cleared the record
atomically and never mixed logged with unlogged writes, and the resolve guard had never been
checked beside a logged write. Both are now checked with the record's live and durable state,
logged and unlogged writes on one document, and the operations that read or repair a document,
each refinement behind a switch that leaves the earlier configurations exploring the states they
did. The refinement found that the guard as designed was unsound (T24) and that a settle must
fsync the record in every operation (T25), and it recorded what each guard's result is, in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Guards against `STRANDED-VOTE`, compared in the model".
Sub-items: [MP-3.1](#mp-3-1), [MP-3.2](#mp-3-2), [MP-3.3](#mp-3-3), [MP-3.4](#mp-3-4).

## Moved 2026-11-11 -- Composing the publication model with the coordination contract (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="mp-4-1"></a>MP-4.1 -- The composition is a model of its own that extends `Coordination.tla` with documents, so it refines the contract by construction. *(completed 2026-11-11 19:56:33 -05:00)*

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Composing the publication model with the
coordination contract". The engineer first chose to restate the contract and check refinement
from a separate root, with documents only in the composed model and a `Docs` constant of two in
the item tier and three in one milestone configuration. Checking the mapping before building
found four things in `Coordination.tla` that block it. The engineer chose to fix the one that is a
gap in that model, recovery of an unlogged write, as its own item. Starting the model showed that
extending `Coordination.tla` gives refinement by construction with nothing restated, and the
engineer chose that form instead.

### <a id="mp-4-2"></a>MP-4.2 -- `Coordination.tla` recovers an unlogged write behind the `UnloggedRecovery` switch. *(completed 2026-11-11 20:03:23 -05:00)*

Without `Txn` a told holder could only release, so an unlogged write that failed unresolved left
the fence set for good. Under the switch it may recover: it makes a store half applied whole,
forward or back, then ends as a transaction's recovery does. The new main holds every invariant
and property with a death, a crash and a read. The existing controls for publishing the count
before the namespace is whole and for clearing the fence at the start fail with the switch on.
The new witnesses reach a roll forward, a roll back, recovery after a restart that left nothing
half applied, and recovery after a holder's death. The configurations without the switch explore
the states they did, and the one mutant whose text the change moved was re-expressed and caught.

### <a id="mp-4-3"></a>MP-4.3 -- `SharedPublication.tla` composes both guards with the contract over several documents, with two writers, a death and a host crash. *(completed 2026-11-11 20:55:34 -05:00)*

The findings are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Composing the publication model with the
coordination contract", with timeline T27. Both guards hold every per-document invariant, the
client property that the outcome is fixed once recovery has run, and the property that only a
holder of exclusion changes a document, with unlogged and with logged writes. The item planned
one process, but `Coordination` uses each process once, so a single process cannot recover after
its own death or a restart; the configurations have two writers. The guards' work at the start of
a write was left out of the model, and a property checks that a holder who is not told recovery
is required always finds that work with nothing to do, which it does under both guards. The
controls fail as planned: an open that settles, a recovery that skips a document, a recovery that
leaves the documents under either guard, and no guard at all.

### <a id="mp-4-4"></a>MP-4.4 -- Every condition that sets the fence is checked in `SharedPublication.tla`, with three writers, three documents and three requests in the milestone tier. *(completed 2026-11-11 21:28:12 -05:00)*

The findings are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Composing the publication model with the
coordination contract". Under the `Coordination` controls that replace an abandoned ownership
record without the fence, ignore a host restart, or roll a prepared transaction back, a holder
who is not told recovery is required finds a document unsettled. The first needed three
requests: a told holder that releases without recovering still leaves the next acquirer told by
the record itself, and only the acquirer after that relies on the fence. The in-process fence of
`PointerPublication` turned out to be the contract's fence with no guard, which the existing
control already fails. `tools/run-probes.ps1` copies the modules a spec extends and accepts any
specification name, and a probe of the composition's recovery is caught. The milestone
configurations of both guards hold every invariant and property.

### <a id="mp-4-5"></a>MP-4.5 -- Each write chooses its form behind `Coordination`'s `MixedWrites` switch, and the composition mixes logged and unlogged writes across processes. *(completed 2026-11-11 21:47:32 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Composing the publication model with the
coordination contract". The choice is made by the step a write takes from the opened operation,
and the log tells the two apart while the write is between its effects, so no variable was
added. `Coordination`'s mixed main and both guards' mixed composed configurations hold every
invariant and property, a `Coordination` witness reaches an unlogged write after a transaction,
and a composed witness reaches recovery rolling both kinds forward in one behaviour. The
configurations without the switch explore the states they did. Four mutants whose text the
change moved were re-expressed and caught.

### <a id="mp-4-6"></a>MP-4.6 -- A cyclic workload for `Coordination.tla` behind the `Cyclic` switch, and the tools to check liveness. *(completed 2026-11-11 23:44:58 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "What the contract's lack of a fairness
requirement does". Under `Cyclic` a process that exits may attach again, requests, reads,
discoveries and listings are not counted, and the count, the generation and the versions wrap
within `CycleMod` through `Nx`, `Pv`, `Room` and `Tick`; deaths, crashes and upgrades stay
bounded. The liveness module is `CoordinationLiveness.tla`, and its configurations are written by
`tools/gen-coordination-cfgs/Liveness.ps1`, which names each one's specification. The outcome
reader recognises a violated temporal property. Both witnesses are reachable, the cyclic control
in which an upgrader keeps its tiers deadlocks, and every configuration without the switch
explores the states it did. Twelve mutants whose text the counter arithmetic moved were
re-expressed and caught.

### <a id="mp-4-7"></a>MP-4.7 -- The contract's fairness is checked on the cyclic workload: the store makes progress, a writer and an upgrader can each be passed over forever, and the points of conflict are listed. *(completed 2026-11-12 08:09:46 -05:00)*

The findings, the starvation timelines T28 to T30 and the points of conflict are in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "What the contract's lack of a fairness requirement does".
Fairness on a resource alone starved a handle whose shared take was grantable throughout, which
no lock does, so with the engineer `ContractSpec` was made weakly fair on each process's
acquisition, and release and I/O completion strongly fair, since a holder's nested operations
interrupt them. Fairness is stated only for the roles that can take each step, which keeps the
formula within what TLC can expand. The store makes progress, an upgrade holding its tiers and a
driven recovery complete, and dropping any one fairness condition stops the store. A waiting
writer and a waiting upgrader can each be passed over forever. A handle waiting to attach is
served, beside a second writer and beside an upgrader, which the item had expected to fail.

### <a id="mp-4-8"></a>MP-4.8 -- Strong fairness on each acquisition serves a writer and an upgrader beside one handle, not an upgrader beside two whose holds of the gate overlap, and withholding shared admission serves it. *(completed 2026-11-12 11:18:31 -05:00)*

The results are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "What the contract's lack of a fairness
requirement does" and "The acquisition layer is a model of its own". TLC could not expand
`FairSpec`'s formula for three processes in the coordination model, first refusing it and then
running out of memory, so the coordination model's three-process checks use `UpgraderFairSpec`,
the part of `FairSpec` the upgrader's service depends on; there an upgrader beside two readers is
passed over (T30), and in T30's cycle every enabled acquisition is made, so it is passed over
under `FairSpec` too. The upgrader beside one reader and the exclusive-first variant held in the
coordination model after hours each. The acquisition model then established every result in
seconds, the waiting writer under `FairSpec` with three writers among them, and found that
withholding shared admission serves the upgrader under the contract's fairness alone.

### <a id="mp-4-9"></a>MP-4.9 -- The acquisition layer is a model of its own, `spec/Acquisition.tla`, which establishes the service results in seconds under the assumption that every hold ends. *(completed 2026-11-12 11:18:31 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The acquisition layer is a model of its
own". The model has writer exclusion, the gate and the tiers, abstract holds, and no counter to
wrap, so its invariants and liveness are checked together. Its configurations are written by
`tools/gen-acquisition-cfgs.ps1`; every one, the seven fairness controls and three witnesses
included, came out as its header requires, and six probes of its exclusion conditions and of
exclusive-first are caught. The first probe of the writer tier survived in the unsafe scenario,
where a writer cannot reach the writer tier while an upgrader holds it, so it runs in a scenario
with an upgrader safe for readers and a writer, which the reopened gate lets reach it.
`tools/run-tlc-all.ps1` gained `-Parallel` and `tools/run-tlc.ps1` `-HeapGB`, and the sweep an
`evidence` tier that it runs only on demand.

## Moved 2026-11-12 -- Merging the acquisition model into the coordination model (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="mp-4-10"></a>MP-4.10 -- `Coordination.tla` refines `Acquisition.tla` under a mapping, checked as `AcquisitionRefined` in every main configuration. *(completed 2026-11-12 12:19:00 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The coordination model refines the
acquisition model". The item asked for the coordination model's take and release actions to
conjoin the acquisition model's; with the engineer it was decided instead to keep the coordination
model's own steps and check them against the acquisition model's by a refinement property, since
its controls need their own guards and a conjunction would prune a disagreement where a property
reports it. The mapping is in `spec/CoordinationAcquisition.tla`. The acquisition model gained the
ways a wait or a hold ends other than by service, behind `Escapes`, `Refusals` and `Deaths`, and
`CountUpgrades`, all leaving its earlier configurations as they were; its positive results were
checked again with them on, which needed progress restated where a waiter may leave, and found
that with upgrade starts not counted an attaching handle can be passed over forever. Two probes
that break a take or a release only in a way the refinement sees are caught by
`AcquisitionRefined`; the one that gives up while holding the reader tier, run where a process
may die, survived as a death until it was moved to a configuration where none dies. TLC names a violated action property by its location,
so `tools/lib/Tlc.ps1` resolves a location to the definition that holds it, and
`tools/check-run-tlc-all.ps1` copies `Acquisition.tla` beside its copy of the coordination model.

### <a id="mp-4-11"></a>MP-4.11 -- `Coordination.tla` shows every hold ends on bounded configurations under the fairness of a process's own steps, and its cyclic workload and liveness configurations are retired. *(completed 2026-11-12 13:15:05 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Every hold ends, checked in the
coordination model". `spec/CoordinationLiveness.tla` now states `HoldSpec` and the hold-ends
properties -- exclusion released, the gate dropped, an admission, a drain, a detach, an upgrade
holding its tiers and a recovery under way each ending -- checked on five bounded configurations
in the milestone tier, since the liveness pass takes minutes each. Each fairness condition dropped
gives a control that fails the property it guards, the release and the last effect each because a
holder's own loop -- a recovery stopped and restarted, an operation nested again and again --
otherwise keeps the hold. With the engineer it was decided to retire every `Coordination-Live-*`
configuration, the cyclic controls and witnesses, and the `Cyclic` and `CycleMod` constants,
whose findings the acquisition model now carries; the SharedPublication configurations dropped
those constants with them.

### <a id="mp-4"></a>MP-4 -- The model is checked with several processes: publication composed with the coordination contract, and the contract's fairness moved into an acquisition model the coordination model refines. *(completed 2026-11-12 13:15:05 -05:00)*

Its parts are `MP-4.1` to `MP-4.11` above and in the earlier groups of this file. The item's own
text asked for two independent halves, the first composing the coordination contract with
[PointerPublication.tla](spec/PointerPublication.tla) for FM-2.2, the second checking what the
contract's lack of a fairness requirement does and moving those results into a model of the
acquisition layer the coordination model builds on, each refinement behind a switch that leaves
every earlier configuration exploring the states it did.

### <a id="mp-4-12"></a>MP-4.12 -- Nothing nests under a hold in `Coordination.tla`, since nothing outside the store holds exclusion across a call. *(completed 2026-11-12 15:23:25 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "No caller code runs under exclusion but the
commit observer": with a transaction built without exclusion and submitted once, and the rule that
caller code under exclusion never calls into the store, no caller's operation runs inside another.
The nested operation, its control `inner-restores-parity`, its witness, its probe, and the strong
fairness on a write's last effect that only the nesting loop needed are gone from the model, with
the hold-ends control that dropped that fairness. Every Coordination and SharedPublication
configuration in the item tier and every hold-ends configuration came out as its header requires;
without the nesting loop and its fairness condition the hold-ends checks took a third to a fifth of
the time they had, which is what the change was for.

### <a id="odi-7"></a>ODI-7 -- The rule for caller code under exclusion is a step and three controls in `Coordination.tla`, and the commit observer's documentation states it. *(completed 2026-11-12 15:50:00 -05:00)*

The engineer took the rule -- a callback under exclusion waits on nothing, does not call into the
store, returns, and does work bounded in time -- as decided, and asked for it in the model's
precise form, recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md) "No caller code runs under exclusion
but the commit observer". Behind the `Callbacks` switch, off in every earlier configuration, the
store calls back with `Observe` once an operation's effects are done, and
`ACallbackChangesOnlyWhereItsHolderIs` holds in every main configuration. Each clause has a
control that comes out as its header requires: a callback that writes to the store violates that
property, one that waits for exclusion its holder has deadlocks, and one that never returns keeps
its hold forever. The time bound is not the model's, since no step has a duration; it is a
parameter of CQ-1's workload. The store does not check the rule at run time; the commit
observer's documentation states it as a requirement on its author.

### <a id="cq-1-1"></a>CQ-1.1 -- The wait budget, the simulator as a crate of its own, unordered service as a uniform random choice with swept barging, and hold times measured on this machine, agreed with the engineer. *(completed 2026-11-12 16:13:39 -05:00)*

The budget and the measured hold are recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md) "How long the
contract makes a caller wait". The holds were measured with the existing ignored throughput test in
[throughput.rs](tests/throughput.rs).

### <a id="cq-1-2"></a>CQ-1.2 -- `crates/contention-sim` simulates one exclusion under each discipline, a snapshot under writes, and an upgrader behind attachments, checked against the M/G/1 baseline. *(completed 2026-11-12 16:13:39 -05:00)*

The crate is a member of the default workspace. Its unit tests pin the generator, the
distributions' moments, the statistics, the Pollaczek-Khinchine baseline against the simulated
mean, each discipline's ordering property (first-come-first-served passes no waiter over, bounded
bypass passes none over more than its bound), the snapshot approximation and the gate's draw.

### <a id="cq-1-3"></a>CQ-1.3 -- The three workloads ran against the budget; the predictions, workload and method are in DESIGN-NOTES, and the work they imply is queued. *(completed 2026-11-12 16:13:39 -05:00)*

The findings are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "How long the contract makes a caller
wait". The snapshot's spinning retry fails a read whenever a write overlaps it, which spawned
`RD-1` in M5; the findings on bursts and on an upgrade's drain were written into `ODI-2`, which
decides avoidance and fairness from them.

### <a id="cq-1"></a>CQ-1 -- A quantitative model of contention for the three workloads, run against an agreed budget, with its findings recorded. *(completed 2026-11-12 16:13:39 -05:00)*

Its decisions, its simulator and the work it spawned are recorded under its sub-items `CQ-1.1` to `CQ-1.3`
above; the findings are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "How long the contract makes a
caller wait". The simulation answered every question the item asked, so no probabilistic model
checker was raised.

## Moved 2026-11-12 -- Deciding the contract's fairness (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="odi-2"></a>ODI-2 -- The contract promises no order among waiters at any point of conflict; the alternatives were weighed and none was taken. *(completed 2026-11-12 18:54:39 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The contract promises no order among waiters
at any point of conflict". The engineer was offered, for each point of conflict, an avoidance or the
weakest fairness the evidence supported -- bounded bypass on writer exclusion gated on modelling it,
group commit, exclusive-first admission, asking attached handles to let go when an upgrade drains --
and chose none: the burst breach on writer exclusion is accepted, the gate stays unordered, the
drain is a documented wait, and an attaching handle's service is stated to rest on upgrades being
finitely many. No work was spawned; CQ-2's benchmark is what reopens the decision.

### <a id="odi-4"></a>ODI-4 -- A timeline is replayed by TLC from a scenario table, in a form the trace corpus adopts. *(completed 2026-11-12 19:02:10 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "A timeline is replayed by TLC from a
scenario table". The engineer chose the TLC replay now and the trace corpus in M7: the work became
`SPEC-2.2`, and `FM-3.1` was extended to carry the replays into the corpus. SPEC-2 was split into
`SPEC-2.1` to `SPEC-2.3` in the same change, since the replay and the scheduled workflow are each
work of their own beside the impact analysis.

### <a id="spec-2-1"></a>SPEC-2.1 -- `run-tlc-all.ps1` and `run-probes.ps1` select by what changed, from a definition graph of each spec and a git-ignored record of the last run that came out as required. *(completed 2026-11-12 19:22:40 -05:00)*

The analysis is [Impact.ps1](../../tools/lib/Impact.ps1); how the tools use it is in their headers
and in the "TLA+ / TLC" section of the repository's Copilot instructions. Every reference is
resolved by name, the instance of `Acquisition.tla` included -- a reference `Acq(...)!D` reaches
the instanced module's `D` and the instance's own definition -- so SANY's semantic export was not
needed. A subscript (`[][Next]_vars`, `WF_vars(A)`) is read as naming what follows its underscore;
the first form of the analysis missed it, and the check that an edit to `vars` selects every
configuration is what found it. [check-run-tlc-all.ps1](../../tools/check-run-tlc-all.ps1) checks
the selection on a toy spec with a record of its own: nothing selected when nothing changed or only
a comment did, one witness for an edit to that witness, every configuration for an edit to `vars`,
one configuration for an edit to its `.cfg`, a changed distinct-state count reported, and a probe
selected by an edit to a definition its base reaches.

### <a id="spec-2-2"></a>SPEC-2.2 -- Timelines T1 to T27 are replayed by TLC from scenario tables under `spec/timelines/`, each against its own specification so that an edit selects only the replays it touches. *(completed 2026-11-12 19:40:30 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "A timeline is replayed by TLC from a
scenario table"; the generator is [gen-timeline-replays.ps1](../../tools/gen-timeline-replays.ps1)
and [trace-to-scenario.ps1](../../tools/trace-to-scenario.ps1) drafts a table from a
counterexample, since TLC names each action of a trace with its arguments. Every timeline replays
against the current spec, the projected steps of T18 and the steps T13 and T16 say their
configurations do not reach included; T13 needs a crash and T15 a second request, which their
tables add as overrides. T3 needs its reader to attach after the crash, since a crash ends every
attachment in the model and the timeline predates attachment; its table marks that as an omitted
step. SharedPublication's steps are all named `SpNext` in a trace, so T27's actions were read off
its state changes. The first form had one specification for every timeline, so an edit to any
action selected every replay; giving each timeline its own made a scratch edit that disabled
`SetFence` select exactly T1, T2 and T18, each of which then failed at that step.

### <a id="spec-2-3"></a>SPEC-2.3 -- `.github/workflows/tla-sweep.yml` runs the probes and the full sweep weekly, only when what it covers changed since the last green run. *(completed 2026-11-12 19:47:05 -05:00)*

The workflow installs the pinned JDK and `tla2tools.jar`, checks the jar's digest, digests every
file under the spec directory and `tools/` into its cache key, and skips when that key has a green
run on record; a manual dispatch can force a run. It runs on a hosted Windows runner, since the
tools and TLC are run on Windows. Running it is gated on the workflow reaching the default branch,
where GitHub dispatches workflows from, so its verification and the hosted-or-self-hosted decision
were spawned as `SPEC-2.4` in `M3+`, with the engineer's agreement.

### <a id="spec-2"></a>SPEC-2 -- The runs that follow a spec edit are selected by what the edit can affect, timelines are replayed among them, and a scheduled workflow runs the full sweep. *(completed 2026-11-12 19:47:05 -05:00)*

Its parts are `SPEC-2.1` to `SPEC-2.3` above; the decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md)
"Runs that follow a spec edit are selected by what the edit reaches". The item as written:

> Scope the runs that follow a change to what the change can affect, so that once a model's rules
> are authored the standard cost of a spec edit is small. Build in `tools/` an impact analysis over
> a spec's module chain: the definitions each definition refers to (resolved by name where the
> chain has no `INSTANCE`, from SANY's semantic export where it does), the definitions each
> configuration reaches from the names its `.cfg` lists, and the definitions that differ from the
> last green run. A configuration is selected when it reaches a changed definition, when its own
> `.cfg` changed, or when a declaration (`VARIABLES`, `CONSTANTS`, `ASSUME`) changed; a probe is
> selected by the same rule, applied to the configuration it runs on and the definition it
> mutates. A reference by name over-approximates, so a selection is never too small, but it
> cannot see that a new disjunct is dead behind a switch: an edit to a definition every
> configuration reaches -- `Init`, `vars`, `Next` -- selects every configuration. That is accepted
> while a model's rules are being authored and is not the standard; selection narrows as edits
> become local to a property, a scenario or a witness, and it can stand in for a hand-written
> `Verify:` line.
>
> The last green run is recorded per configuration as a digest of what it reaches, its `.cfg`, the
> TLC version and its options, in git-ignored state or a workflow's cache and never in a
> checked-in document. The record also holds each configuration's distinct-state count, so that an
> edit meant to leave earlier configurations exploring exactly the same states -- a switch added
> behind a default that changes nothing -- is checked by comparing counts, which replaces a list
> of counts kept by hand. `run-tlc-all.ps1` takes the selection as an option, and a full run
> ignores the record. A scheduled workflow runs the full sweep and the full probe run -- weekly is
> the proposal -- only when the spec, its configurations, the tools or the pinned TLC changed
> since the last green run; the repository's weekly code-scanning schedule is the pattern, and
> whether a hosted runner finishes the sweep within its time limit decides whether the runner is
> hosted or self-hosted. A timeline's replay is a configuration like any other, so the selection
> covers it.

The instance of `Acquisition.tla` was resolved by name too, so SANY's export was not needed; TLC's
options other than the jar change no outcome, so the digest does not include them.

## Moved 2026-11-12 -- Implementing the `STRANDED-VOTE` guard (M4 of [CHECKLIST.md](CHECKLIST.md))

### <a id="fm-2-2"></a>FM-2.2 -- `STRANDED-VOTE` is guarded by a durable publication record, behind genesis version 6 and a migration from version 5. *(completed 2026-11-12 20:30:51 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "`STRANDED-VOTE` is guarded by a durable
publication record". The engineer chose the record over resolving before each write. An unlogged
write records its pointer durably before renaming any replica and clears it once every replica
names it; every operation that takes the writer gate, and `open`, settles a pending record first,
syncing the file before acting on it. Repair and scrub settle too, by the engineer's choice rather
than for any property the model checks. The format barrier and the migration of a version-5 root,
the first part of MP-6, landed here: `open` refuses a version-5 root with
`StoreError::MigrationRequired`, and `Store::migrate` advances it under the root lock with the
marker read again under the lock. `PointerPublication-Settled.cfg` now checks the protocol as
built; the unguarded counterexample is kept as `PointerPublication-Control-Unguarded.cfg`.

Revert-probes pinned the mechanism: with the settle disabled the `STRANDED-VOTE` sequence and the
reopen and power-loss tests failed, and with the settle's fsync of the record removed the tests
for a clear and for a settle interrupted by a crash failed.

### <a id="fm-2-3"></a>FM-2.3 -- A pointer vote with no majority that nothing was modifying is reported as `StoreError::PointerUnavailable`, not as contention. *(completed 2026-11-12 20:34:41 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "A pointer vote nothing was modifying reports
its disagreement". `read_document` samples the modification count before each pointer vote and
again when the vote finds no majority; when `Store::undisturbed` holds of the two it returns the
vote's error, so a caller's `read_settled` loop stops instead of waiting out a writer that does not
exist. The scatter test that read as contention was split in two: under an open modification it is
still contention, and with nothing modifying it is the error. A revert-probe of the undisturbed check
failed exactly the nothing-modifying test and the lost-replica case (T26), so the classification is
pinned.

## Moved 2026-11-12 -- Readers in other processes (M5 of [CHECKLIST.md](CHECKLIST.md))

### <a id="rg-1"></a>RG-1 -- The doorbell's spec barrier: `DoorbellContract.tla` states what a user observes, and `Doorbell.tla`, the mechanism, is checked by TLC to refine it. *(completed 2026-11-12 22:21:00 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The doorbell's contract and its mechanism,
modelled in `Doorbell.tla`". The configurations are generated by `tools/gen-doorbell-cfgs.ps1`:
the refinement and the contract's two guarantees hold for one, two and three producers; the four
controls named in the item each lose a wake; and three witnesses show a ring skipping its raise,
the consumer waiting with everything taken, and a busy consumer taking again without a system call.
A scratch run in which the consumer lowered and cleared on every pass still lost a wake with the
clear before the reset, which is how the decision states the reason for that order.

### <a id="rg-2"></a>RG-2 -- `canopy::ring::Doorbell` realizes `Doorbell.tla` step by step over acadia's signal, checked against the contract over every interleaving and run from each platform's thread-pool wait. *(completed 2026-11-12 22:33:47 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The doorbell in code,
`canopy::ring::Doorbell`". The doorbell is `src/ring/doorbell.rs`; acadia gained `wait_native`, the
platform's own wait on a borrowed event or descriptor. The tests in `src/tests/ring.rs` explore
every state the doorbell's own steps reach with one, two and three producers and check the
contract's guarantees at every final state; the same search finds the lost wake of each of
`Doorbell.tla`'s four controls, which shows it can fail. Over the platform's signal, the doorbell is
pumped by many producers, waited on with the platform's own wait, and registered with a Windows
thread-pool wait (`windows-threadpool-sys`'s `ThreadpoolWait`) and, on Linux, an `epoll` set a pool thread waits on; all of it ran on Windows and
under WSL. The check of the fences by a checker of the Rust memory model was split out as RG-2.1
(M5+), owned by the engineer.

## Moved 2026-11-13 -- The doorbell's orderings checked by loom (M5+ of [CHECKLIST.md](CHECKLIST.md))

### <a id="rg-21"></a>RG-2.1 -- The doorbell uses acquire and release alone, and loom checks that each of its orderings is needed and that together they lose no wake. *(completed 2026-11-13 14:20:00 -05:00)*

The engineer chose loom and asked for the check to be built, and directed that the doorbell use no
`SeqCst`. The finding and its limits are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The doorbell's
orderings, checked by loom". The doorbell's two sequentially consistent fences were replaced by
making the consumer's `Clear` an `AcqRel` swap, which meets every producer's `Test` on the record.
The checks are `src/tests/ring_loom.rs`, run with `RUSTFLAGS="--cfg canopy_loom"`; under that cfg
the ring's atomics are loom's (`src/ring/sync.rs`) and acadia supplies `LoomSignal`. Loom is first
shown to tell the doorbell's bare shape apart, met by read-modify-writes and by a clear that is a
store; then a `Test` that does not release, a `Clear` that does not acquire, and a `Clear` that is a
store each lose a wake, which loom finds. The ordering of the signal's raise and lower against the
record, which loom cannot show, was spawned as `RG-2.2`.

### <a id="rg-22"></a>RG-2.2 -- acadia's `Signal` promises that each operation is ordered as an acquire-release operation on the level, which carries the doorbell's orderings against its signal. *(completed 2026-11-13 14:50:00 -05:00)*

The engineer took the contract as the obvious one, following from the platforms' documentation,
and asked for it to be written down. It is the `# Ordering` section of `Signal`'s documentation in
`crates/acadia/src/signal.rs`, argued per platform in [acadia's
DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "A signal's operations are ordered as acquire-release
operations": `SetEvent` and the wait functions are documented to order memory around them,
`ResetEvent` only needs its effect done before it returns, an `eventfd`'s counter changes under its
own lock, and the condition-variable signals are a mutex. With it, the consumer's lower happens
before its clear, which a producer's `Test` acquires, which happens before that producer's raise
([DESIGN-NOTES.md](DESIGN-NOTES.md) "The doorbell's orderings, checked by loom"). The ring's queues
(API-3) are checked by loom and rest on the same contract.

### <a id="rg-3"></a>RG-3 -- `Doorbell::watch` runs the consumer's side on the platform's thread pool through acadia's `Signal::watch`, and canopy's tests consume the doorbell through it. *(completed 2026-11-13 15:30:00 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "A consumer watches the doorbell from the
thread pool". `Doorbell::watch(take, failed)` takes `self: &Arc<Self>`, runs a pump that does not
wait over `take` each time the signal is found raised, and hands a failed pump to `failed`;
`canopy::ring` re-exports acadia's `Watch`. The tests take all of several producers' work through a
watch over the condition-variable signal and the platform's signal, and show a dropped watch taking
nothing rung for afterwards while a second watch on the same doorbell takes it; they ran on Windows,
and the Linux path, acadia's `epoll` service, was not run on this machine, whose WSL has no Rust
toolchain. The thread-pool tests that used the `unsafe` accessors were replaced, and canopy's
`windows-threadpool-sys` and Linux `libc` dev-dependencies removed with them.

### <a id="rg-31"></a>RG-3.1 -- canopy's ring tests and acadia's unit tests pass on Linux under WSL, the watch running through acadia's `epoll` service. *(completed 2026-11-13 15:45:00 -05:00)*

Run once the engineer had installed Rust in WSL; rustup installed the pinned 1.98 toolchain on
first use. The run used the Windows registry cache (`CARGO_HOME` on `/mnt/c`, `--offline`) and a
target directory under `/tmp`, as [copilot-instructions.md](../../.github/copilot-instructions.md)
describes.

### <a id="nt-1"></a>NT-1 -- `Coordination.tla` models the notification: a waiter registers, a change notifies it as a weakly fair step of its own, and it samples again before deciding. *(completed 2026-11-13 15:14:41 -05:00)*

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A notification is a step of the coordination
model". Behind the constant `Notifications`, false in every earlier configuration, a waiting
operation's steps run only while its notice is `sample`; `Register` puts it to sleep when it is not
ready, and `Notify`, under weak fairness, wakes it once it is. The invariant `ReadyMatchesTheWaits`
holds the hand-written `Ready` to the guards of the wait steps, so the notifier cannot drift from
what it notifies about. Believed correct because each control fails for the reason it was built to:
`Control-NotificationLost` deadlocks with a waiter whose notice was lost and no process left to
change anything, and `Control-HoldsEnd-NotificationLost` violates `ADrainEnds` with the drainer's
notice lost. The spurious control leaves every property holding, the witness shows a waiter woken by
a real change, and the configurations that predate the switch came out as before.
`Coordination-Notify` is tagged for the milestone tier.

## Correction 2026-11-13 15:17:29 -05:00 -- the completion stamps of RG-2.1, RG-2.2, RG-3 and RG-3.1 are estimates

The stamps on [RG-2.1](#rg-21) (14:20:00), [RG-2.2](#rg-22) (14:50:00), [RG-3](#rg-3) (15:30:00) and
[RG-3.1](#rg-31) (15:45:00) were not read from the clock. The clock was read once before
them, at 2026-11-13 13:41:15 -05:00, and each was written as a round estimate afterwards. They
run ahead of real time: all four items were complete before [NT-1](#nt-1), whose stamp,
15:14:41, was read from the clock. Their true order is the order of the entries above, and each
falls between 13:41:15 and 15:14:41 -05:00. The entries are left as they were written.

## Moved 2026-11-13 -- The coordination interface defined (M6 of [CHECKLIST.md](CHECKLIST.md))

### <a id="m6-1"></a>M6-1 -- Define the coordination interface as `acadia::coord`, with the file-based layout, the conformance harness, a second implementation and abandonment. *(completed 2026-11-13 20:52:22 -05:00)*

The decisions are in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "The coordination
interface is acadia's, as a layer of its own above `Vfs`" and "The coordination interface,
defined". Each part M6-2 to M6-9 implements is a trait in `acadia::coord` with its contract stated
on it, and joins `Coordination` as a supertrait when its item builds it. The file-based
implementation lays out its state beneath the root with every name under the reserved prefix, and
keeps every lock a participant takes in a table that abandonment empties without bookkeeping. The
harness runs each case against both implementations over `MemFs`, `OsFs` and `FaultyFs`, and runs
the cross-process cases by starting the test binary again as a helper, on Windows and on Linux under
WSL. Making abandonment keep its locks failed the three abandonment cases.

### <a id="m6-2"></a>M6-2 -- Creation exclusion and the creation reservation, built in the file-based implementation and joined to `Coordination`. *(completed 2026-11-13 21:13:05 -05:00)*

The decision is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "Creating a root through
the file-based implementation". The conformance cases cover every case the item named --
simultaneous creation through two implementations, a creator suspended before and after publishing
its reservation, an interrupted creation resumed and refused for other inputs and another
implementation, a resumer that waited while its creation finished, a root holding something creation
does not make refused to a creator, to a resumer and to a creator it appeared to while it waited, a
creator that died between making its marker and making it durable followed by an open and a crash,
and a crash at every step -- with both implementations over every backend where the case allows. A
combined revert-probe -- one reading of the root, a plain write for the reservation, an open that
syncs nothing -- failed the cases built for each.

### <a id="m6-3"></a>M6-3 -- Restart recognition from the boot identity the filesystem reports, with untrusted state requiring recovery, joined to `Coordination`. *(completed 2026-11-13 21:21:05 -05:00)*

The decision is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "A host restart is
recognised from the boot identity the filesystem reports". `Vfs::boot_identity` is new: the kernel's
boot id on Linux, `KUSER_SHARED_DATA.BootId` on Windows, a crash count in `MemFs`, forwarded and
faultable by `FaultyFs`. The file-based implementation keeps a boot record in its state directory
and trusts the state only when the record names this boot and a recovery has vouched for it. The
cases cover state never made, made and vouched, a crash that keeps the record and one that loses
it, a filesystem that cannot identify a boot or fails to, an unreadable record, an abandoned
participant, and state vouched for in another process, over both implementations and every
backend, on Windows and Linux. A revert-probe ignoring the recorded boot failed the crash case.

### <a id="m6-4"></a>M6-4 -- The modification count, published whole with its boot and standing, raised by the outermost modification, joined to `Coordination`. *(completed 2026-11-13 21:28:14 -05:00)*

The decision is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "The modification count
is one record, carrying its boot and its standing". The holder's raising is built and reached by
writer exclusion's hold, which M6-5 and M6-6 supply. The cases cover a sample during a publication
suspended at its write and at its rename, a holder killed before its raise is published and one
killed in another process with its count raised, each publication failing, a reader with the record
open while it is replaced, a sample after a restart, a count never published, untrusted or garbled,
nested and unresolved modifications, and an abandoned participant, over both implementations and
every backend, on Windows and Linux. Revert-probes on the standing and on the fence after a failed
close each failed their cases.

### <a id="m6-5"></a>M6-5 -- Writer exclusion in the file-based implementation: one lock file held whole, across every thread of every process, released by a death. *(completed 2026-11-13 21:48:36 -05:00)*

The decision is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "Writer exclusion is one
lock file, held whole, in the participant's table of holds". The item and M6-6 meet at
`ExclusionHold`, whose report of what an acquisition found is M6-6's ownership record, fence and
generation; so this item built the exclusion and its release, and M6-6 builds the hold over it and
joins `WriterExclusion` to `Coordination`. The cases cover refusal without waiting, re-entry, a
dropped hold letting the next in, a waiter let in by a release, many threads holding it alone,
releases overlapping tries, abandonment, a hold outliving its borrow, separate roots, a holder in
another process refusing this one until it is killed, and a waiter in another process let in by
this one's release, over both implementations and every backend, on Windows and Linux. A
revert-probe that kept the lock after its hold was dropped left the waiting cases waiting.

### <a id="m6-6"></a>M6-6 -- The `ExclusionHold` over the exclusion, with the ownership record, the fence, the generation, the boot record and the count's raising kept under it, joining `WriterExclusion` to `Coordination`. *(completed 2026-11-13 21:58:50 -05:00)*

The decision is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "The hold of writer
exclusion keeps its bookkeeping in files replaced whole". The cases cover the first acquisition of
new state, the generation found and advanced with and without another holder between, a clean
release and a dropped hold, a holder that dies in this process and one killed in another, the fence
outliving the clean release of the holder that found a death, a live holder releasing never
reported dead, acquirers failing at each step before their record, a release that cannot clear its
record, the recovery gate on ordinary modifications, a completed recovery, nested raising through
the hold, a restart, an unreadable generation, and the whole hold reached through `dyn
Coordination`, over both implementations and every backend, on Windows and Linux. Revert-probes on
the release order and on setting the fence each failed their cases.

### <a id="m6-7"></a>M6-7 -- The admission gate and the reader and writer tiers, with ordinary attachment and the upgrade taking the gate, then the reader tier when unsafe for readers, then the writer tier, joining `Admission` to `Coordination`. *(completed 2026-11-13 22:15:18 -05:00)*

The decision is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "The admission gate and
the tiers are locks in two files, held in the participant's table of holds". The cases cover
readers and writers attaching together, the gate free after attachment, a reader-safe upgrade
admitting readers and holding off writers, a reader-unsafe upgrade waiting for every reader and
admitting no one, only the unsafe upgrade keeping the gate, a refused upgrade holding nothing, an
upgrade let in by the last reader leaving, two upgraders taking turns, a writer arriving during an
unsafe upgrade waiting at the gate, a writer waiting inside the gate beside an unsafe upgrader
without deadlock, the deaths of an attachment and of an upgrader, and admission reached through
`dyn Coordination`, over both implementations and every backend; and, across processes, a reader
holding off an unsafe upgrade and an unsafe upgrade holding off attachment until each is killed, on
Windows and Linux. Revert-probes on the tier order, on each release of the gate, and on the
upgrade's release of its shared tiers each failed their cases. The overlapping-tries case of
writer exclusion now runs each contender until it has held the lock once, since on Linux a
contender could lose every one of a fixed number of tries.

### <a id="m6-8"></a>M6-8 -- The registry of attached participants: entries claimed and probed as tries, registration and unregistration around the tiers, an upgrade's conversion included, and the overflow record discarded by a host restart, joining `Registry` to `Coordination`. *(completed 2026-11-13 22:29:29 -05:00)*

The decision is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "The registry is a pair of
lock bytes and a record file per entry, every lock taken as a try". The cases cover listing with
tiers and payload, an empty registry, re-registering and an update refused while inspected, a
detached entry cleared, a dead participant's entry never listed and reused after each of several
deaths, a reuser paused between its liveness lock and its token -- by holding its locks, and by a
listing run during the reuser's own write -- a registrant moving on from a claimed entry and from a
live one, an owner unable to claim its entry leaving it dead, an unreadable live record counted
unknown, every entry held attaching unregistered with the overflow kept until a host restart, an
entry cleared while its tiers are held at a drop and at a conversion, the conversion removing the
entry and the upgrade registering anew, a cancelled upgrade, a listing past an upgrade holding the
gate, abandonment, simultaneous listings, a churn of deaths beside a listing, and the registry
reached through `dyn Coordination`, over both implementations and every backend; and, across
processes, an entry listed until its process is killed and then reused, on Windows and Linux.
Revert-probes on the listing's claim, the registrant's claim, the order of leaving, the conversion
and the overflow record each failed their cases.

### <a id="m6-9"></a>M6-9 -- Notification when the count moves or a deadline passes, delivered by a ring the registrant supplies, from one poller per process sampling each registration with its own backoff, joining `CountNotification` to `Coordination`. *(completed 2026-11-13 23:19:41 -05:00)*

The decision is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "One poller per process
samples the count for every registration, each with its own backoff". The cases cover a ring when
the count moves, at once when it already differs, at the deadline and not before, exactly once, never
after the notice is dropped, many registrations on many participants each ringing for its own
reason, no sampling while nothing is outstanding or after a registration has rung and a bounded
number while one is, a ring that panics, an abandoned participant, and notification reached through
`dyn Coordination`, over both implementations and every backend; and, across processes, a count
raised in another process ringing a registration in this one, on Windows and Linux. Revert-probes on
the backoff, the count comparison, withdrawal, removal after ringing and the panic guard each failed
their cases; the removal probe first survived, and the sampling case was extended to catch it.

## Moved 2026-11-13 -- Naming the store (M7 of [CHECKLIST.md](CHECKLIST.md))

### <a id="m7-1"></a>M7-1 -- Rename "Shire" to "store" in code and live documentation, keeping the marker's file name and serialized key until the format advance. *(completed 2026-11-13 23:42:11 -05:00)*

The decision is in [canopy's DESIGN-NOTES.md](DESIGN-NOTES.md) "A store is called a store". The
rename covers `StoreId` and its accessors, `StoreError::EmptyStoreId` and `NotAStore` with their
messages, the docs and comments that called a store root a Shire, komorebi's `store` field and
`open_store` phase, every test root and identity, and the example in
[copilot-instructions.md](../../.github/copilot-instructions.md). The genesis keeps serializing the
identity as `shire_id`, by a serde rename on the one field, so a root written before and after
opens in either build; a case reads the marker back to pin it, and removing the rename failed it
and the cases that open markers carrying the key. The marker's file name is unchanged.

### <a id="m7-2"></a>M7-2 -- Advance the genesis to version 7 as the barrier, migrate a version-6 root to the coordination layer's format, and name the marker `.store` with the identity under `store_id`. *(completed 2026-11-14 00:15:01 -05:00)*

The decision is in [canopy's DESIGN-NOTES.md](DESIGN-NOTES.md) "A root is migrated to the coordination
layer's format"; acadia's `Creation::reserve` is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md)
"A root that already holds artifacts is reserved without creating any". Cases: init records the
implementation before anything else, an interrupted init finished by an identical init and refused to
any other, a root reserved for another creation, a root holding the previous marker, an unmigrated root
refused by `open`, a migration that leaves the new names only and survives a power loss, other versions
unsupported, a directory that is not a store, a held root, an interruption at each of ten durable
steps with and without a power loss (`open` refused while the record exists, the next run finishing
it), a forged record, a record for another implementation, a root reserved by another creation, a
garbage record, the root read again under the lock by `migrate` and by `open`, and two migrations at
once. Revert-probes that each failed their cases: publishing the new marker before the implementation
record, removing the old marker before publishing the new one, not writing the record, accepting any
implementation on resume, not reading again under the lock, `open` ignoring the record, and `init`
reserving after its trees; and acadia's four for `reserve`. Confirming the implementation record on
`open` came with M7-3, which gave `open` a coordination handle.

### <a id="m7-3"></a>M7-3 -- Move the modification count into the coordination state, add a lock-free read-only open, and test both across real processes on Windows and on Linux under WSL. *(completed 2026-11-14 01:03:02 -05:00)*

The decision is in [canopy's DESIGN-NOTES.md](DESIGN-NOTES.md) "The modification count is the
coordination state's". The engineer chose to pull the lock-free read-only open (`Store::open_read_only`,
with `StoreError::ReadOnly`) into this item, because a reader in another process had no handle to
sample through while `open` held the root's lock for the handle's lifetime. Cases, in process: a reader
opening beside a writer and several readers beside one; reads of twelve documents and of a later
version; the count a reader samples equal to the writer's after each of ten writes; odd at every
namespace rename of one write; a snapshot taken inside a write contended and one after it settled; every
write verb refused to a reader with the count, the documents and a pending publication unchanged; an
unresolved transaction read odd by a reader that recovers nothing and settled by the next writer's open;
lost coordination state read odd until a writer vouches for it; the count kept across opens; clones
sharing one count; a directory that is not a store, a root no creation made, and a root not yet
migrated each refused; and an opening and a closing raise that cannot be published. Across processes: a
fixture writer (`canopy-store-writer`) read from another process while paused part-way through a write,
after finishing, after being killed outright, by a successor writer process, by several readers, and
over four successive writers, on Windows and on Linux under WSL. Revert-probes that each failed their
cases: no raise in `begin_modification`, an unresolved end closed as settled, a closing raise that
does not mark the handle, no completed recovery after `open`, no recovery purpose during `open`, no
refusal in `writable`, no confirmation in the read-only open, and no completed recovery after `init`.

### <a id="m7-4"></a>M7-4 -- Make `Store::open` change no store data and report what it found, with discovery, explicit resolving, an incremental resumable recovery run and a convenience that runs to completion. *(completed 2026-11-14 07:51:56 -05:00)*

The decision is in [canopy's DESIGN-NOTES.md](DESIGN-NOTES.md) "Recovery is a run the caller drives";
acadia's `RecoveryDiscovery` is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "Whether
recovery is required is observed with the writer lock tried". The engineer set the shape: leftover
work belongs to a hold of writer exclusion, not to an open handle, so the first opener, the nth
opener and a quiesced store with several handles attached differ only in whether the coordination
state can be vouched for; `Store::open` keeps acquiring exclusion until M9 makes acquisition per
modification, changes no store data, and returns a `RecoveryNeed` beside the handle; *resolve*
(`Store::resolve`) finishes the root's work list -- directory-sync record, publication, commit log
and claims -- and completes the recovery when the state was vouched, and *recover* is the general
case. Cases in acadia, on both implementations and every backend: a root with no state, a vouched
store nobody holds, a live holder's transaction not reported, a dead holder's record reported,
discovery leaving the next acquirer to be told and the generation unadvanced, a fence reported held
and free and not cleared by asking, a recovery in progress reported until it completes, a holder
asking about itself, untrusted state, a host restart, a discovery that finds the lock held not
waiting, an abandoned participant and a failing filesystem. Cases in canopy: opening changing no
store data and requiring recovery, a handle refusing writes and still reading until recovery
completes, a root that needs none, recovery in place after an unresolved transaction, discovery by a
reader and by a writer, a live writer's write never reported as abandoned, lost state reported and
vouched for, an open reporting a failed transaction and resolving making it writable, resolving a
begun transaction back and a prepared one forward, untrusted state and a host restart needing an
explicit recovery, a clean root opening with nothing found, each kind of work left behind reported
on opening without requiring recovery and finished by resolving, a pending publication reported and
resolved, a reader and a writer inside its own operation reporting that they cannot tell, resolving
a store with nothing left changing nothing, resolving untrusted state leaving recovery required, the
phases and totals reported in order, a finished run unchanged by a step, a run stopped at each of ten
points finished by a later run and by resolving after the next open, a run stopped before completion
leaving the fence, a failed step retried, the directory-sync, publication and claims phases, a reader
refused recovery, and clones sharing a recovery. Across processes, on Windows and on Linux under
WSL: a live writer not reported, and a killed writer reported, its successor told on opening that
the holder died and left work, and recovered. Revert-probes that each failed their cases: acadia's
discovery trusting the record whatever the lock says, not reading the fence, clearing the fence, and
ignoring the restart state; canopy's completion skipping the coordination state's recovery, a phase
order that completes before the transactions, a step not marked recovery's, a directory record never
emptied, a refusal never lifted, an open that does not mark the handle, resolving that never
completes a vouched recovery, resolving that completes one nothing vouched for, an open that
resolves, a work list that ignores claims, and resolving that keeps claims. The permission-table
check is queued in M7-5 of [CHECKLIST.md](CHECKLIST.md).

## Moved 2026-11-14 -- M7 permission-table coverage

### <a id="m7-5"></a>M7-5 -- Check the M7 permission table for recovery-required and read-only handles, including repair and scrub verbs. *(completed 2026-11-14 08:02:51 -05:00)*

The recovery-fenced writer case checks that `repair_blob`, `repair_pointer`, `scrub_content`, `repair_reported_damage` and `quiesce` return `StoreError::RecoveryRequired` without changing the store tree or commit log. The read-only write-refusal case covers direct blob and pointer repairs and retains its unchanged-state assertions. Post-migration and post-crash tests call `recover()` before relying on data from the reopened handle. The permission contract is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Several processes may open one store" and "Recovery is a run the caller drives".

### <a id="m7-6"></a>M7-6 -- A snapshot waits on the coordination notification and resamples until a store-option deadline, rather than retrying a fixed number of times after a yield. *(completed 2026-11-14 12:31:30 -05:00)*

`Store::snapshot` samples the count, runs its read only against an even count, and accepts the run only if the count is unchanged afterwards. When a write is in progress it registers a notification on the sampled count and the one deadline, waits for it, and samples again; a notification is a hint, so every wake resamples. `StoreOptions::with_snapshot_timeout` sets the deadline, defaulting to `DEFAULT_SNAPSHOT_TIMEOUT` (one second), which exceeds a write's tail hold. `StoreError::SnapshotContended` reports a deadline that passed, with the number of reads run. A store that needs recovery is still refused at once. Tests cover a snapshot that waits out a held transaction and reads its final state, one held off past a short deadline reporting contention, and a snapshot disturbed by a writer on every read. The decisions are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "How long the contract makes a caller wait" and "A change to the coordination state is delivered as a notification".

### <a id="m7-7"></a>M7-7 -- A Windows count notification notified by the operating system through an oplock on the published count, with the poller kept as the fallback. *(completed 2026-11-14 12:50:28 -05:00)*

A rename over the published count was confirmed to break a read-and-handle-caching oplock on it and not a read oplock; the break holds the renaming writer until the holder acknowledges it. The registration takes the lock on an overlapped handle bound to the thread pool, acknowledges the break in the completion, samples on pool timers until the count differs, and rings; the deadline is a pool timer, so a waiting registration holds no thread and samples nothing. Where the lock is not granted, the filesystem is not the system's, no count file exists yet, or the count moved while registering, the poller takes the registration. `FileFactory::polled` makes a factory poll alone, because a holder that cannot answer a break delays a writer. The conformance suite's notification cases run against both forms, and Windows cases show a break ringing a registration with no reads of the count while it waited and no poller thread, a writer not held up by registrations, no wake lost while a writer publishes without pause, and a notice dropped from its own ring. The decision is in [acadia's DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "A count notification on Windows is a lock the system breaks".

## Moved 2026-11-14 -- Agent metadata and format barrier

### <a id="m8-1"></a>M8-1 -- Add the genesis v8 agent and schema barrier, explicit agent inputs, identity refusal and resumable v6/v7 migration. *(completed 2026-11-14 13:13:57 -05:00)*

`StoreOptions` requires an explicit `Agent`. Creation records its identifier, software version and
description with the current and oldest-reader schemas of both layers in the version-8 marker.
Both open modes refuse a different agent identity and leave recorded metadata unchanged. Creation
reservations bind every agent input; migrations from versions 6 and 7 bind retries to the complete
agent and target marker. A version-7 migration preserves the coordination reservation rather than
trying to reserve the root again with different creation inputs. Tests exercise missing metadata,
reader-floor validation, both source formats, changed-input refusal and migration interruptions
with and without simulated power loss. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Agent metadata is behind the genesis version-8 barrier".

## Moved 2026-11-14 -- Snapshot timer lint conformance

### <a id="timer-lint-1"></a>TIMER-LINT-1 -- Apply the timer lint policy to snapshot waits. *(completed 2026-11-14 13:17:17 -05:00)*

The production notification wait carries the call-local `expect` required by
[clippy.toml](../../clippy.toml), explaining that the snapshot deadline bounds a lost notification.
Snapshot tests use `test_timers::mpsc::recv_timeout`; the production wait and its deadline behavior
are unchanged.

## Moved 2026-11-14 -- Store attachment and schema admission

### <a id="m8-2"></a>M8-2 -- Attach and admit every store handle under shared tiers, with a best-effort registry entry retained through its last clone. *(completed 2026-11-14 14:09:16 -05:00)*

Creation and both open modes retain acadia attachments in clone-shared coordination state. The
marker is reread and each schema layer is checked under the tiers, before registration and writer
exclusion. Writers require the current schema; readers may speak any schema from the reader floor
through current. Refused handles leave no entry or tier hold, and final teardown unregisters before
releasing tiers. Registry payloads contain named encoding tags, the agent, spoken schemas, tiers,
process ID and draining state; ordinary operations do not rewrite them.

Tests exercise admission boundaries on both layers, registration and final-clone lifetime, marker
changes during an admission wait, mandatory attachment failure, registry exhaustion, failed
registration, and unregister-before-release ordering. Acadia's first-registration error path
attempts to mark possible incompleteness without replacing the original error or invalidating
the attachment. The decisions are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Store admission holds
shared tiers for the handle's lifetime" and acadia's [DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md)
"A failed first registration records possible incompleteness".

## Moved 2026-11-14 -- Independent agent-version stamps

### <a id="m8-3"></a>M8-3 -- Stamp the agent version after successful mutations with generation-keyed caching and an independent WriteOutcome stamp result. *(completed 2026-11-14 14:39:43 -05:00)*

Public mutations return `WriteOutcome<T>`, retaining their successful value beside an independent
agent-stamp result. Stamps run under the operation's exclusion, compare the recorded version using
a generation-keyed cache, preserve other marker metadata, and advance the cache only after durable
publication succeeds. A stamp failure does not fail the original mutation or require recovery.
Rejected transactions and no-ops skip stamping; repairs, scrub documents, backlog work, resolving,
recovery units and quiescence include successful maintenance work without extending scrub exclusion.
Implicit settlement of a nonempty publication record is included.

Tests cover successive agent versions, unchanged-version I/O avoidance, failed and rejected writes,
publication failures before and after rename, durable retry, stale-generation reload, preservation
of unrelated metadata, repairs and empty or productive maintenance runs. Existing test callers
consume the new receipts, and the public example distinguishes the operation from its stamp.
The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Successful mutations stamp the agent version
independently".

## Moved 2026-11-14 -- Store management and diagnosis

### <a id="m8-4"></a>M8-4 -- Add fresh store properties, durable description updates, typed attachment listings and a tier-free diagnostic view. *(completed 2026-11-14 15:04:20 -05:00)*

`Store::properties` reads the current marker and reports the agent, schemas, reader floors,
coordination identity and store layout. `set_agent_description` durably changes only the description
before independently stamping the agent version, and preserves retry durability after a visible
rename whose directory sync failed. Read-only and recovery-fenced handles refuse the mutation.

`attached_handles` decodes canopy's registry payload while retaining unknown entries and possible
incompleteness. `DiagnosticView` offers properties, listings and recovery discovery without an agent,
tier hold, registry entry or document access. Tests exercise these calls through writers, readers
and diagnostic views, escaped payloads, unsupported payload versions, registry exhaustion, failures
and a held admission gate. Compile-fail documentation excludes document reads and description
mutation from the diagnostic surface. The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md)
"Store management and diagnosis do not borrow document access".

## Moved 2026-11-14 -- Operation-owned writer exclusion

### <a id="m9-1"></a>M9-1 -- Make writer exclusion operation-owned, with shared fencing, generation-aware durability and guarded discovery. *(completed 2026-11-14 15:34:58 -05:00)*

Writer attachments retain their tiers while outermost operations acquire and release coordination
exclusion. Nested entries share that hold, including guards dropped out of order. The local gate
serializes clones; independent handles and processes take turns through the contract. Acquisitions
refuse shared recovery state before effects, and another handle's recovery lifts refusal.

Found and advanced generations distinguish consecutive own holds from an intervening holder,
invalidating durability knowledge and agent metadata only in the latter case. Stamps remain inside
the operation. Scrub and backlog claims end with their current hold, so an intervening resolver
cannot release a live operation's claim. Recovery steps refresh phase records after another holder
and restart on a changed modification count, preventing a paused completion from clearing a newer
transaction's log.

Opening performs discovery without acquiring exclusion. Acadia's read-only inspection hook keeps
root-work-list reads inside a free-exclusion probe; busy observations leave the work list unknown.
Creation reserves its inputs and rechecks under exclusion; identical concurrent creators return
`AlreadyInitialized` once one has completed. Offline migration alone retains the legacy root lock.

Regression tests exercise alternating writers, shared fences, interleaved recovery, stale completion,
agent-version changes, consecutive-hold cache reuse, scrub claim cleanup, concurrent creation and
probe exclusion. Existing process fixtures explicitly hold coordination exclusion and distinguish
attachment from a live write and from recovery after process death. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Writer exclusion belongs to an operation"; rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#operation-owned-exclusion).

## Moved 2026-11-14 -- Writer and recovery process coverage

### <a id="m9-2"></a>M9-2 -- Exercise writer exclusion, recovery and discovery across Windows and Linux processes. *(completed 2026-11-14 16:23:22 -05:00)*

The command-driven writer fixture interleaves logged and unlogged mutations across attached
processes, checks independent agent stamps, and reports explicit checkpoints before effects,
after one namespace replica has moved and after document effects before exclusion is released.
The death matrix verifies actual replica divergence at the publication and transaction checkpoints,
shared refusal before recovery, and successful convergence driven explicitly by a survivor.

Recovery can be stopped after a unit of every phase and resumed by another process, with two
processes also driving the same run concurrently. A completed recovery's released attachment is
distinguished from unfinished recovery: killing after completion does not manufacture a fence.
Other scenarios cover a failed transaction in a live process, a reset waiting behind another
transaction, a scrub beside another process's resolver, version stamps and registry membership,
same-process OS-backed handles, and refusal through a genuinely distinct coordination factory.
That factory is exposed only through acadia's opt-in test support.

The suite executes on both Windows and Linux kernels. The WSL cargo bridge is an opt-in Rustup
toolchain selected by the cargo MCP tools, preserving the project compiler and separating artifacts.
Its tests cover path conversion, unsupported roots and argument quoting. Damage paths use
validated names so canonicalization cannot be hidden by Windows's case-insensitive filesystem.
The process decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Process tests stop at protocol
boundaries" and [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#process-test-barriers); the WSL workflow is
in [copilot-instructions.md](../../.github/copilot-instructions.md#running-tests-on-linux-via-wsl).

> **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> `M9` -> `M9-3`
> (leases and the upgrade drain). See [CHECKLIST.md](CHECKLIST.md).

## Moved 2026-11-14 -- Attachment leases and the upgrade drain

### <a id="m9-3"></a>M9-3 -- Lease attachment work and add a cancellable, tier-retaining upgrade drain with caller-context refusal. *(completed 2026-11-14 17:04:23 -05:00)*

Attachment-bound operations hold leases across reads, callbacks, writer waits, repairs, management
calls and whole scrub or recovery convenience passes. Caller-driven recovery leases each unit.
Nested calls continue work already admitted, while a drain refuses new work through every clone.
Leases retain the attachment independently of external store-clone lifetime.

`Store::drain_upgrade` returns a guard that retains shared tiers, waits for operations to end,
and cancels on explicit request or drop. Cancellation wakes waiters and leaves the attachment
usable; stale guards cannot cancel a later drain. Caller context spans synchronous operations
across attachments, preventing a callback from waiting for another handle's work blocked by the
caller's own writer hold. Other clones' operations are drained rather than refused as callers.

The existing registry payload records the current draining state without holding operation
admission or agent state across registry I/O. Initial update errors are retained on the guard;
cancellation reports an update failure without undoing operation admission. Recovery-status queries
and observer installation are fallible so a draining attachment can refuse them explicitly.

Regression tests pin work-family refusal before callbacks, nested completion, queued writers,
read and write callback self-refusal, cross-attachment context, cancellation wakeup, guard identity,
retained tiers, registry transitions and failures, stalled registry I/O, and context cleanup on
unwind. The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Attachment operations are leased
and drains are cancellable"; rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#attachment-lease-context).

## Moved 2026-11-14 -- Upgrade conversion and reader compatibility

### <a id="m9-4"></a>M9-4 -- Convert upgrade tiers incrementally, enforce cumulative reader compatibility and restore detached handles through ordinary admission. *(completed 2026-11-14 18:33:06 -05:00)*

After the drain, conversion releases shared attachment before acquiring gate, unsafe reader tier
and writer tier in order. Pending polls wait on no lock, and cancellation releases partial holds.
The source remains detached until ordinary reattachment rechecks every layer and installs new
agent, nonce and access options. The blocking coordination baseline retains its separate native
wait and reader-reopening contract.

Reader safety is judged against the retained oldest reader, not the current schema. A safe upgrade
admits existing and target readers after its atomic marker announcement; unrelated layers retain
ordinary admission. Unsafe conversion drains all readers and sets the completed floor to target.
Schema-only completion preserves other marker fields and independently stamps the performing agent.
Publication, cancellation and recovery preserve the target-reader admission guarantee: once an
announcement is visible it is fenced for explicit recovery, never rolled back beneath target readers.
Migration bodies remain the following work item.

The prepared schema-only guard holds exclusion across finalization while already holding the
writer tier exclusively, and this exception is recorded explicitly. Recovery finishes the schema
descriptor after journal work and claims, before clearing its fence. Properties expose the active
request and the registry records held upgrade tiers best-effort.

Tests exercise source and target readers, consecutive safe upgrades, cumulative unsafe floors,
layer isolation, metadata preservation, changed-source refusal, partial acquisition cancellation,
diagnostic exclusion contention, interrupted announcements, source reattachment, numeric schema
boundaries and independent stamp failure. The decisions are in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Schema-only upgrades convert tiers and publish admission" and
acadia's [DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md) "Incremental upgrade conversion retains the
admission gate"; rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#schema-conversion-and-announcements).

## Moved 2026-11-14 -- Durable caller-driven migration bodies

### <a id="m9-5"></a>M9-5 -- Drive idempotent migration units from durable intent and resume them after journal settlement behind the v9 barrier. *(completed 2026-11-14 19:35:24 -05:00)*

The migration engine declares unit count before intent publication, holds exclusion across calls
under the exclusive writer tier, and exposes a thread-bound unit capability. Units settle journal
work before publishing their durable cursor, report independent stamp failures, and fence failures,
cancellation or panics without losing intent. Finalization refuses unfinished bodies, advances the
schema durably and clears intent only afterwards. Schema-only upgrades retain their separate path.

Intent-aware admission refuses source-only writers even between intent and marker publication.
Recovery exposes the upgrade-body callback after ordinary journal and claim work, and refuses
missing units rather than pretending recovery completed. Cursor reload, refusal restoration and
callback-control checks protect interrupted and competing recoveries. The version-9 marker barrier
excludes earlier recovery code; offline version-8 migration preserves its metadata.

Tests pin interrupted cursors, failed intent and cursor writes, post-schema intent cleanup,
transaction settlement before replay, missing callback refusal, panic cleanup, recursive-control
refusal, recovery-required start and the metadata-preserving barrier migration. The design is in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Caller-driven migration units have durable intent"; rationale is
in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#durable-migration-unit-cursors).

Concrete store-owned Canopy units remain a separate blocked obligation in
[CHECKLIST.md](CHECKLIST.md): the engineer chose to reject undefined transitions until a concrete
schema-change specification exists, rather than invent a migration. That is not recorded as done.

> **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy-lock-holder` -> `M9` ->
> `M9-6` (schema upgrade process coverage). See [CHECKLIST.md](CHECKLIST.md).

## Moved 2026-11-14 -- Schema upgrade process coverage

### <a id="m9-6"></a>M9-6 -- Verify schema upgrade interruption and admission across Windows and Linux processes. *(completed 2026-11-14 19:57:03 -05:00)*

Schema-aware writer fixtures declare source, target, reader floor and units, expose parent-driven
conversion and body checkpoints, and explicitly resume through target-speaking processes. Unit
transactions migrate document batches with stable names and values, so an interrupted cursor is
checked against actual data rather than only metadata progression.

Tests kill upgraders after intent, between units, after the final unit and after schema publication
but before intent removal. Target recovery converges the schema and data, clears intent and permits
a subsequent ordinary write; source-only processes are refused. A post-transaction callback failure
is tested separately from process death, leaving a fence and intent without an abandoned owner.

Other scenarios retain live writer blockers and readers of every admissible schema, identify them
through the registry, and verify killed processes cease being listed. An acknowledged reader gate
attempt remains blocked until unsafe completion, then is refused by the new reader floor. Recovery
required state refuses an upgrader before intent or marker changes. Competing upgraders release
shared tiers and finish or refuse without a tier/gate deadlock.

The suite executes on the Windows and Linux kernels through the native fixture and the opt-in WSL
cargo bridge. Its contract is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Upgrade boundaries are checked
across processes"; rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#upgrade-process-checkpoints), and fixture commands are in
[README.md](../canopy-lock-holder/README.md#upgrade-commands).

## Moved 2026-11-14 -- Bounded multi-process contention comparison

### <a id="m9-7"></a>M9-7 -- Compare contended writes, snapshots, publication and upgrade drains across Windows and Linux with explicit bounded-evidence limits. *(completed 2026-11-14 22:06:02 -05:00)*

The benchmark drives actual logged transactions, cooperative bursts, paired metadata arrival
schedules, armed count notifications and safe/unsafe attachment drains through real processes.
Acquisition generations identify bypass; an injected prepared-transaction failure exercises
explicit recovery independently of rare perturbation sampling. Raw and reduced reports retain
unfinished work, unknown tails and censored waits rather than treating them as successful budgets.

The engineer approved bounded windows with the original workload inputs, not shortened lifetimes
or a claim of equivalent stationary evidence. Windows notification-mode measurements expose
publication and snapshot delay beside readers. The Linux kernel executes the same table over the
Windows-backed WSL mount; its longer holds expose capacity limits, not native-ext4 performance.
Neither platform provides a supported stationary contradiction that would reopen the unordered
baseline. Subsequent native-filesystem work has a separate Linux checkout rather than overwriting
the Windows worktree or relabeling the completed run.

The method and both comparisons are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Bounded process
measurements retain censoring", "Windows finite-window comparison" and "Linux finite-window
comparison"; their rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#bounded-process-evidence).
Commands and input tables are in [README.md](../canopy-lock-holder/README.md#bounded-contention-campaign).

> **CROSS-COMPONENT HANDOFF:** next work is in component `crates/acadia` -> `M10` -> `M10-1`
> (shared-memory coordination state). See [CHECKLIST.md](CHECKLIST.md#m10----a-shared-memory-coordination-implementation).

## Moved 2026-11-14 -- Shared-memory state epochs

### <a id="m10-1"></a>M10-1 -- Create shared-state epochs with explicit trust, liveness, restart recognition and simulated abandonment. *(completed 2026-11-14 23:17:41 -05:00)*

The shared backend's state is an unnamed file-backed mapping whose shared liveness proves whether
an epoch still has participants. Setup remains held through initialization and the transition to
a shared liveness hold. Last-participant loss, changed/unknown boot and inactive corrupt metadata
create an untrusted recovery-fenced epoch; live corrupt metadata is refused without repair.

The MemFs model shares atomic words by immutable instance and simulated boot and distinguishes
abandonment from clean bookkeeping. Deterministic tests exercise initialization failures and
restart independently; a killed real process proves a child retains the trusted epoch after its
parent detaches and the next opener cannot trust state after that last process dies. The state
protocol is in acadia's [DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md#shared-coordination-state-belongs-to-a-live-epoch-2026-11-14),
with rationale in [DESIGN-RATIONALE.md](../acadia/DESIGN-RATIONALE.md#shared-state-epochs).

## Moved 2026-11-14 -- Shared writer ownership and recovery evidence

### <a id="m10-2"></a>M10-2 -- Implement shared writer ownership, recovery fences, checked generations and recovery-evidence-preserving release. *(completed 2026-11-14 23:59:41 -05:00)*

Writer holds retain their participant and its shared epoch independently of the original borrow.
The participant's hold table releases locks on abandonment without clearing ownership. Acquisition
and release use acquire/release RMWs on the ownership word; count openings precede effects through
an acquire/release RMW, nesting raises once, and unresolved inner endings preserve the shared
fence and odd parity until completed recovery. Diagnostic probes release through RAII without
advancing generation, including after a panic. Counter exhaustion is a typed refusal, not a wrap.

Focused controls pin two existing file-path failures: an unresolved inner ending must fence all
participants, and failure to publish that fence must retain ownership as recovery evidence after
release. Those failures reproduce before their source repairs. File and shared mechanisms remain
independent rather than being consolidated. A killed native writer leaves its mapped ownership
and odd count visible to the retained peer and the next recovery, separately from last-process
epoch recreation; modeled reboot invalidates old holds before any subsequent effect.

The contract and the named unresolved-modification evidence guarantee are in acadia's
[DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md#shared-writer-holds-preserve-recovery-evidence-2026-11-14),
with rationale in [DESIGN-RATIONALE.md](../acadia/DESIGN-RATIONALE.md#shared-writer-evidence).

## Moved 2026-11-15 -- Shared admission and registry membership

### <a id="m10-3"></a>M10-3 -- Implement shared admission, conversion and registry with one resource lifetime and explicit incomplete membership, including planned M10-4. *(completed 2026-11-15 01:12:31 -05:00)*

The admission and registry interfaces were implemented together because the attachment/upgrade
trait bounds require real `Registrant` behavior. Ordinary gate/reader/writer order, native blocking
conversion and incremental gate/tier polling remain distinct specified paths. Cancellation and
changed-safety refusal release partial holds; safe incremental conversion opens readers only after
explicit admission, while unsafe conversion retains the gate. Registration drops before tiers.

Mapped registry slots carry stable tokens, declared tiers and immutable references to arbitrary
opaque payload bytes. Claim/liveness probes never wait, failed updates retain their old payload,
claimed or malformed live slots are unknown, and first-registration failure or capacity overflow
marks incomplete membership without invalidating attachment. A persistent epoch ordinal prevents
token reuse after last-participant loss; model instances isolate copied filesystem metadata from
live source words. Dead-epoch payload cleanup runs only under proven exclusive liveness.

Focused tests pin stale-token refusal, entry reuse after abandonment, copied-world isolation and
conversion cancellation. A killed registered native reader releases the tier blocking an unsafe
conversion and ceases being listed live. The contract is in acadia's
[DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md#shared-admission-and-registry-retain-one-resource-lifetime-2026-11-15),
with rationale in [DESIGN-RATIONALE.md](../acadia/DESIGN-RATIONALE.md#shared-admission-membership).

<a id="m10-4"></a>Planned M10-4's registry work is included in the coupled admission and membership
implementation above, not deferred or replaced by a registration placeholder.

## Moved 2026-11-15 -- Shared count notification and public factory

### <a id="m10-5"></a>M10-5 -- Expose the complete lazy shared factory, atomic count sampling and bounded one-shot notifications with common public-contract coverage. *(completed 2026-11-15 01:31:27 -05:00)*

The public factory opens without mutation, checks reservation identity before initializing shared
state, and supplies its own resumable creation and confirmation path. Owned creation locks release
on abandonment, while a callback that abandons its participant cannot publish a later artifact.
Native sampling is one acquire/release count RMW without a writer lock or composite record.
One process-wide shared poller provides independent bounded backoff, one-shot change/deadline/error
callbacks and lifetime cancellation, containing callback panics outside its mutex.

Durably reserved generation ranges prevent reuse after the last participant exits while preserving
mapped ordinary handoff. Common public-interface cases exercise the canonical file, alternate file
and shared implementations over MemFs, OsFs and FaultyFs. A native child publication changes its
parent's mapped count and rings a notice; the checked count, not the ring alone, establishes the
publication. A failed-update control exposed the file registry's torn in-place update and pins its
source repair through atomic replacement under the existing claim lock.

The specification and atomic registry update guarantee are in acadia's
[DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md#shared-count-sampling-and-notifications-expose-the-whole-contract-2026-11-15),
with rationale in [DESIGN-RATIONALE.md](../acadia/DESIGN-RATIONALE.md#shared-whole-contract).

> **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy-lock-holder` -> `M10` ->
> `M10-6` (sampling/handoff comparison and mixed-implementation process checks). See
> [CHECKLIST.md](CHECKLIST.md#m10----a-shared-memory-coordination-implementation).

## Moved 2026-11-15 -- Native coordination cost and mixed implementation checks

### <a id="m10-6"></a>M10-6 -- Compare file/shared reader sampling and writer handoff on Windows and native Linux and verify mixed-implementation process refusal. *(completed 2026-11-15 07:08:59 -05:00)*

The public-contract benchmark measures batched sampling and closed writer loops in real processes,
alternates backend order, preserves raw request/acquisition/release times, and checks every
generation and count raise. Windows and native ext4 comparisons observe cheaper sampling and
handoff with mapped state without treating those finite closed loops as a fairness guarantee or
as end-to-end document transaction latency. Native source, artifact and report placement is explicit
through the opt-in WSL root override; the mounted-workspace default remains available.

Process fixtures keep default file behavior and explicitly select the shared backend for
interleaved logged/unlogged writes, snapshots, death at durable boundaries and target-schema
recovery of interrupted upgrades. Canonical file and shared processes refuse each other's roots
before changing their reservation. The file and shared paths are retained as deliberately
independent supported implementations, not merged after the speculative path's proof.

The cost finding and retain-both decision are in acadia's
[DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md#coordination-cost-and-independent-backends-2026-11-15),
with rationale in [DESIGN-RATIONALE.md](../acadia/DESIGN-RATIONALE.md#coordination-cost-comparison).
Commands and report semantics are in [README.md](../canopy-lock-holder/README.md#coordination-implementation-comparison).

> **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> `M11` -> `M11-1`
> (TLC trace corpus for the conformance harness). See [CHECKLIST.md](CHECKLIST.md#m11----conformance-harness).

## Moved 2026-11-15 -- Matched sealed native wait safety

### <a id="g-2"></a>G-2 -- Lend sealed Windows/Linux native wait capabilities with safe waits and explicitly unsafe raw-target integration. *(completed 2026-11-15 07:36:20 -05:00)*

Windows Doorbell::native_wait_event lends the published family's sealed event and retires the
legacy native_wait_handle API chosen by the engineer. Linux Doorbell::native_wait_fd lends an
owned sealed eventfd with the same safe-code boundary: no safe AsFd/raw-fd/ownership extraction,
opaque mixed poll targets and redacted Debug identity. Its existing native_fd borrow remains
explicitly unsafe for compatible custom integration. Signal owners retain their unsealed APIs;
Linux's lack of wait-only kernel rights is handled by the type seal rather than a claimed mask.

Kernel tests pin level-preserving single/mixed waits, clone lifetime, Windows sealed thread-pool
rearming and Linux sealed epoll-service producer/consumer pumping. Compile-fail doctests reject
safe target extraction and Windows activation handle access. Raw descriptor/handle integration
requires an unsafe no-mutation contract; the recommended Doorbell::watch path remains inside the
sealed protocol. The canonical decisions are in
[DESIGN-NOTES.md](DESIGN-NOTES.md#native-wait-lending-matches-the-sealed-safety-profile-2026-11-15)
and acadia's [DESIGN-NOTES.md](../acadia/DESIGN-NOTES.md#sealed-native-wait-capabilities-on-both-platforms-2026-11-15),
with rationale in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#native-wait-safety-parity).

## Moved 2026-11-15 -- TLC trace corpus

### <a id="m11-1"></a>M11-1 -- Export TLC behaviours as a JSON trace corpus: every timeline's replay, random walks of the protocol as built, and the named defects' counterexamples. *(completed 2026-11-15 10:07:58 -05:00)*

[export-trace-corpus.ps1](../../tools/export-trace-corpus.ps1) writes `tests/traces/<Spec>/` from
TLC: each timeline's replay with its scenario table's step ids, the longest of a seed's random
walks of the configurations [corpus.psd1](spec/corpus.psd1) lists, and the error traces of the
configurations that reproduce `DANGLING-DURABLE` and `STRANDED-VOTE`. A second whole export
rewrote no file, so the corpus is reproduced from the specs, tables and seeds alone. Scenario
tables gained an optional `Departs`, which the replay generator ignores and the exporter carries
into the corpus. The canonical decisions are in
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-trace-corpus-2026-11-15) and
[DESIGN-NOTES.md](DESIGN-NOTES.md#replaying-a-trace-against-the-code-2026-11-15), with rationale in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#trace-corpus).

Executing the item restructured the milestone with the engineer: the replay harness became one
item per spec bridge, and the bite check moved to a trace of the protocol as built, since the
model shows the record guard alone prevents `DANGLING-DURABLE`.

## Moved 2026-11-15 -- PointerPublication replay against the store

### <a id="m11-2"></a>M11-2 -- The replay harness and `PointerPublication`'s bridge: every `PointerPublication` trace replays against `Store` on `MemFs` + `FaultyFs`, with the model refined to the store's commit-log handling. *(completed 2026-11-15 11:11:28 -05:00)*

The harness under `src/tests/conformance/` reads the corpus, routes the store's calls through a
recording `Vfs` over `FaultyFs<MemFs>`, groups them into runs, and compares each run's change of
the document's pointer, blob, record and log state, live and durable, with the trace's next
change. Failures and crashes land at the first call of the model's next step once both sides have
made the same changes. Control traces are accepted only where their `departs` step falls in the
range in which the store left them, and tests altering a trace or its mark confirm the harness
refuses each kind of mismatch.

The first replays found the store handling the commit log in four ways the model did not; the
engineer chose to refine [PointerPublication.tla](spec/PointerPublication.tla), every
configuration still came out as its header requires, and T25 was superseded by T31. Canonical
decisions:
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-publication-model-describes-the-stores-commit-log-2026-11-15)
and [DESIGN-NOTES.md](DESIGN-NOTES.md#the-pointerpublication-replay-2026-11-15), with rationale in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#publication-replay).

## Moved 2026-11-15 -- Creation replay against the coordination contract

### <a id="m11-3"></a>M11-3 -- `Creation`'s bridge and the step scheduler: every `Creation` trace replays against acadia's creation contract through both implementations, with the model refined to the code's decisions. *(completed 2026-11-15 14:37:31 -05:00)*

Each model process is a participant of its own -- the file-based implementation or the shared one
-- in a thread of its own over its own simulated process of one `MemFs`, held before the first
call of each step until the replay lets it take that step. The root's reservation, artifacts and
intruder, live and durable, are compared after every step, and every outcome the model gives a
process is compared with what its call returned. A death abandons the process's locks; a crash
settles the model's choice of survivors before the power goes. The exporter gained a `derived`
header field so each trace carries its scenario's roles, implementations and inputs, and the
corpus gained simulations of every creation scenario.

All four control timelines left the model exactly where their broken rule acts, and are marked so.
The simulations found the code deciding in two places otherwise than the model: a creator's
reading under the exclusion, and an opener's order. With the engineer, a scratch copy of the spec
making the code's decisions was model-checked first and held every property; the engineer then
chose to refine [Creation.tla](spec/Creation.tla), whose configurations, replays and probes all
came out as required, and T32 pins the takeover the refinement admits. Executing the item also
found that `Store::init` does not create through the contract, which is queued as `M12-4`.
Canonical decisions:
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-creation-model-describes-the-coordinations-decisions-2026-11-15)
and [DESIGN-NOTES.md](DESIGN-NOTES.md#the-creation-replay-2026-11-15), with rationale in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#creation-decisions) and
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#creation-replay).

## Moved 2026-11-15 -- The contract's writer actions mapped to the code

### <a id="m11-4"></a>M11-4 -- Map `Coordination`'s writer actions to the code, and agree the step hook with the engineer: the inventory, the hook's interface, the abstract write's binding, and the writer-only corpus. *(completed 2026-11-15 18:00:04 -05:00)*

Each writer action's first call in each implementation is recorded, and the actions that make no
call of their own are taken within the step before them. The engineer chose to bind
`Coordination` to acadia's contract with the replay as the contract's client, approved the shared
implementation's step hook as proposed, and moved escapes to the item that binds eligibility and
upgrades. Two generated configurations, `Coordination-Writers` and `Coordination-WritersTxn`, are
writers alone with a death and a host crash; their simulations keep the walk with the most kinds
of action, an exporter option added because their longest walks repeated one recovery loop. The
inventory found that the shared implementation's count publication cannot fail. Canonical
decision: [DESIGN-NOTES.md](DESIGN-NOTES.md#the-contracts-writer-actions-in-the-code-2026-11-15),
with rationale in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#writer-action-binding).

## Moved 2026-11-15 -- The contract's writer actions bound to the code

### <a id="m11-5"></a>M11-5 -- `Coordination`'s writer actions bound to the code: every writer trace replays against acadia's contract through each implementation whose behaviour it is, with the model refined to the code's recovery and crash. *(completed 2026-11-15 21:08:09 -05:00)*

Each model writer is a thread making the client's calls on a participant of its own, held before
each step's first call or, for the shared implementation, its hook's announcement, while a keeper
participant keeps the shared state alive across deaths. The first replay left the code in two
places: `complete_recovery` publishes the count and clears the fence in one call, and the shared
implementation's state rebuilt after a crash is fenced. A scratch copy of the spec making both
held every item-tier configuration, and the engineer chose to refine `RecStop` and `Crash` in
[Coordination.tla](spec/Coordination.tla). Few of the walks were the shared implementation's
behaviour, so the engineer chose two constants, `PublicationsFail` and `CrashFences`, and a
generated `Coordination-WritersShared` configuration whose walks all are. The bridge's self-tests
alter traces -- a count, a told acquisition, a mark -- and each leaves the trace at the altered
step. Verify: `-Filter 'Coordination-Writers*'`, the `ReplayCoordination` and `SharedPublication`
item tiers. Canonical decision:
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-coordination-writer-replay-2026-11-15), with rationale in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#coordination-writer-replay).

## Moved 2026-11-16 -- Shared publication conformance

### <a id="m11-6"></a>M11-6 -- The SharedPublication Store replay binds document and recovery steps to both coordination implementations. *(completed 2026-11-16 14:17:30 UTC-05:00)*

The bridge infers actions from consecutive model states, pauses independent Store processes
at their I/O or shared-atomic boundaries, and compares document, record, directory-debt and
coordination projections after each step. Concrete traces cover file-backed and shared-backed
coordination, live and recovered collection, partial durable clears, and stale recovery runs.
An altered pointer expectation is rejected at the affected transition; removing the recovery
record sync and bypassing staging cleanup are caught by their named model properties.

The store fails unresolved after an unlogged record append. The model retains rolled-back
transaction targets through collection, attempts reset before count publication and fence clear,
and gives each recovery unit a fresh exclusion hold. The checker uses a documented
over-approximation and state view while concrete traces retain the unreduced state. The
experimental Units models and corpus were merged and removed. The full model sweep remains
the M11 milestone gate; this item uses its focused concurrency, reference, control and witness
configurations.

Canonical decisions are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The SharedPublication Store
replay", "State-space reduction for recovery-unit verification", and "Directory-debt units in
the publication composition", with the reduction argument in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#recovery-quotient-argument). An intermittent creation
test observation unrelated to the changed creation code is recorded in
[UNRESOLVED-TEST-FAILURES.md](UNRESOLVED-TEST-FAILURES.md).

## Moved 2026-11-16 -- Queued client contract

### <a id="m14-0"></a>M14-0 -- The queued client contract, request lifecycle, ambiguity rules and ready-pair scheduling are decided. *(completed 2026-11-16 21:22:21 -05:00)*

The opaque TLA+ boundary owns abstract commands, local request correlation, submission and
completion outcomes, pair lifetime, logical state and recovery state. `started` and pre-start
withdrawal stay internal to the ring; a client sees pair loss as `CompletionUnavailable` and
classifies its effect through the logical and recovery state. Local ready pairs use round-robin
bounded-bypass service; coordination remains unordered below that rule. A fundamental transaction
submit is one-shot, optimistic closure retries are bounded and side-effect-free, and a durable
application token is the mechanism for proving an ambiguous retry.

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md#the-queued-client-contract-is-the-public-model-2026-11-16),
with the alternatives and fairness cost comparison in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-queued-client-contract).

## Moved 2026-11-16 -- Opaque client TLA+ contract

### <a id="m14-1"></a>M14-1 -- The standalone client contract, negative controls and mechanism-free toy dependent are implemented. *(completed 2026-11-16 21:44:32 -05:00)*

[ClientContract.tla](spec/ClientContract.tla) exports only session and pair lifetime, accepted or
refused submission, local request correlation, completion and effect certainty, logical contents
and recovery state. It carries `ClientSpec` and `ClientLiveSpec` separately; request IDs and pair
lifetime bookkeeping are derived from the exported history rather than exposed allocator state.
[ClientContractCheck.tla](spec/ClientContractCheck.tla) owns duplicate-delivery, known-loss,
out-of-order and completion-overfill controls outside the public module.
[ToyClient.tla](spec/ToyClient.tla) substitutes only its logical contents and checks the contract
without importing ring, coordination, publication or filesystem definitions. The configurations
reach both submission refusals, every effect class and the three pair-loss histories, and their
negative controls fail their named client properties.

## Moved 2026-11-16 -- Opaque optimistic transactions

### <a id="m14-2"></a>M14-2 -- Opaque transactions are built outside exclusion and `transform` retries changed reads with a bound. *(completed 2026-11-16 22:13:14 -05:00)*

[transaction.rs](src/transaction.rs) exports an opaque `Transaction`, empty `TransactionOptions`,
and `TransactionBuilder`. A builder reads settled documents without writer exclusion, records a
digest or absence check, and collects writes, removals and node removals; its internal operation
representation remains private. `Store::transact` submits once and returns a committed or rejected
`Commit`; `Store::transform` holds ordinary operation admission, builds on a fresh builder outside
exclusion and retries a changed precondition with bounded attempts and a scheduler yield. Its
closure is documented as rerunnable and side-effect-free. Read, effect, validation, retry-exhaustion
and concurrent lost-update behavior are covered by the transaction and write-surface unit tests.
The public crate documentation describes the builder and optimistic retry path in place of the
old closure-under-exclusion behavior.

## Moved 2026-11-16 -- Ring spec barrier

### <a id="m14-3"></a>M14-3 -- The ring contract, two-doorbell mechanism, round-robin scheduler and controls are modelled. *(completed 2026-11-16 22:54:52 -05:00)*

[RingContract.tla](spec/RingContract.tla) exposes only pair lifetime, local request identity,
accepted or refused submission, completion delivery, and completion unavailability. [Ring.tla](spec/Ring.tla)
models queued pushes, explicit batch notification, completion reservation, one engine consumer,
per-pair FIFO, started versus queued drop behavior, completion publication, and round-robin service
of ready pairs. The submission bell and two completion bells instantiate
[DoorbellContract.tla](spec/DoorbellContract.tla) rather than importing the doorbell mechanism. A
separate fair configuration proves work-taken and waiter-wake properties under explicit drain-or-drop
service assumptions. [RingCheck.tla](spec/RingCheck.tla) keeps overfill, started-entry cancellation,
out-of-order service and lost-wake mutations outside the normal mechanism.

## Moved 2026-11-17 -- In-process sessions and queue pairs

### <a id="m14-4"></a>M14-4 -- Sessions expose asynchronous queue pairs, readiness, bounded waits and parked command execution. *(completed 2026-11-17 00:00:05 -05:00)*

[session.rs](src/ring/session.rs) implements a session-owned ring engine and `Send` but not `Sync`
submission and completion ends. A push reserves completion capacity, batches notify the submission
doorbell, and receives a pair-local `RequestId`; completion delivery carries that identity and is
available through direct take, bounded pump or platform thread-pool watch. Commands cover opaque
transactions, reads, snapshots and enumeration. The engine serves ready pairs round-robin and parks
writes on a modification-count notification when local or cross-process writer exclusion is
unavailable, so an engine worker is not held waiting. Dropping either end closes the pair,
withdraws queued entries, discards unavailable completions and lets already-started work finish.
`Session` read, list, snapshot and transaction helpers submit one command and wait over the same
ring surface. The queue shape and started/drop distinction are held by the M14-3 model's controls
and witnesses; a Loom model checks queue publication through the Doorbell, and the Rust tests cover
backpressure, order, drop, watches, many pairs and no-thread-wait parking.

## Moved 2026-11-17 -- Retire the under-exclusion planning callback

### <a id="m14-5"></a>M14-5 -- The public API no longer exposes `Store::plan_and_apply`. *(completed 2026-11-17 07:11:53 -05:00)*

The under-exclusion caller callback is removed without a compatibility shim. Every in-tree test
or integration scenario now expresses its read-modify-write through opaque `TransactionBuilder`
checks and `Store::transform`, while direct fixed writes remain direct transaction submissions.
Drain admission checks execute through the sanctioned commit observer when they must inspect the
operation's exclusion context. The concurrency race still verifies that paired updates stay atomic
and no increment is lost, and the internal writer-nesting test retains the commit-log settlement
check without exposing an application callback. Current crate and README documentation describe
only the transaction and snapshot surfaces that remain.

## Moved 2026-11-17 -- Decide and implement bounded store primitives

### <a id="m14-6"></a>M14-6 -- Bodies remain opaque and append is the first bounded store-evaluated primitive. *(completed 2026-11-17 07:19:11 -05:00)*

- [x] **M14-6.1** -- Decide the primitive policy from CQ-1 and the opaque-transaction contract.
  Bodies remain unparsed bytes. Numeric `add` and `maximum` operations are not adopted because
  they would make canopy own a width, signedness, byte order and overflow policy. Append is adopted
  as the first format-free primitive; the decision is recorded in
  [DESIGN-NOTES.md](DESIGN-NOTES.md) "Store-evaluated transaction primitives stay byte-oriented"
  and [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "Byte append is the bounded format-free primitive".

- [x] **M14-6.2** -- Add bounded raw-byte append to `TransactionBuilder` without exposing an
  operation enum. The operation treats absence as empty bytes, runs under writer exclusion, and
  materializes an ordinary swap before prepare. The suffix is bounded by `MAX_APPEND_BYTES` and
  the result by `MAX_APPEND_RESULT_BYTES`; rejection precedes the commit point. Tests cover binary
  bytes, absent and existing documents, atomic multi-target use, exact and over-limit boundaries,
  duplicate and node-removal conflicts, stale-check rejection, concurrent no-loss behavior and
  exactly-once observer delivery of the materialized body.

## Moved 2026-11-17 -- Refine the client contract from ring and store outcomes

### <a id="m14-7"></a>M14-7 -- Ring and store outcomes refine one opaque client history. *(completed 2026-11-17 08:01:00 -05:00)*

[ClientComposition.tla](spec/ClientComposition.tla) projects Ring acceptance, local request identity,
per-pair order, ready-pair service, withdrawal and completion availability into
[ClientContract.tla](spec/ClientContract.tla). A projection step uses request state and pair
liveness only; it contains no `started` field and exposes no doorbell or engine cursor. Store
completion supplies definite-applied, definite-no-effect or uncertain outcome data, logical
contents and recovery state. Pair loss first removes availability; a started operation may later
settle and change contents or require recovery without manufacturing a completion, while the client
continues to see only `CompletionUnavailable` and uncertain effect. [ToyClient.tla](spec/ToyClient.tla)
continues to instantiate the public contract unchanged and retains its properties through the
composition projection. Main and fair refinement configurations cover the contract; controls fail
the promised outcome, order, ambiguity and ready-pair service checks; witnesses reach unavailable
completion and uncertain post-loss settlement; mutation probes catch each realization or projection
promise without a surviving mutant.

## Moved 2026-11-17 -- Check Store against the composed client contract

### <a id="m14-8"></a>M14-8 -- Store sessions are checked against the opaque client projection at the API. *(completed 2026-11-17 08:14:22 -05:00)*

[client_contract.rs](src/tests/conformance/client_contract.rs) keeps a test-only oracle containing
only the public pair, request, completion, effect and recovery projection. It deliberately has no
queue, engine, doorbell or started state. Real `Store::session` calls are mapped into that oracle for
normal commits, precondition rejection, local completion-capacity refusal, pair-closed refusal,
pre-start withdrawal, completion during another pair's parked head, started work after pair loss,
continuously ready competing pairs and independent Store attachments over separate `MemFs`
process views. A pre-prepare append fault completes with definite no effect. A post-prepare rename
fault completes as uncertain, remains recovery-required across a simulated crash, and remains
uncertain after recovery even when a later read sees the applied body. The oracle's own control
rejects out-of-order completion and known-effect pair loss, so the bridge fails rather than silently
accepting either projection error.

## Moved 2026-11-17 -- Document the opaque client contract for dependents

### <a id="m14-9"></a>M14-9 -- Dependents have a complete outcome and retry guide for the client contract. *(completed 2026-11-17 11:38:53 -05:00)*

[README.md](README.md) now states the client-visible meaning and required caller action for accepted
and refused submissions, delivered completion, bounded-wait expiry, pair loss, disturbed reads,
snapshots and recovery-required state. Each promise names the corresponding client-model property:
submission coherence and capacity, exactly-once delivery, per-pair order, unknown effect on pair
loss, and recovery only with uncertainty. The guide explains that a timeout or pair loss is not
cancellation, that `RequestId` is pair-local correlation rather than a durable receipt, and that a
later read cannot universally decide whether an arbitrary uncertain operation ran. Applications
that need that distinction carry an idempotency token or equivalent durable evidence in the same
transaction. It also bounds the ready-pair fairness claim: round-robin prevents cross-pair skipping
but makes no wall-clock or global coordination-order promise. The public session, completion and
error rustdoc repeats these rules at the points a dependent consumes them.

## Moved 2026-11-17 -- Idempotent store creation

Decision for every item below: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Store creation is idempotent".

### <a id="m15-1"></a>M15-1 -- `Creation.tla` lets a creator that finds the marker under its own reservation succeed with the store. *(completed 2026-11-17 21:18:19 -05:00)*

A creator that finds the marker under a reservation naming its implementation and inputs, at its
first look or under the exclusion, makes the marker durable as an opener does and ends `existing`;
any other marker still stops it. `ACreatorFindsItsOwnStore` and `AStoreIsFoundOnlyWhereItIs` state
the two sides, and the control `stop-at-the-store`, which restores stopping at every marker, breaks
the first. The two finished-store witnesses now reach `existing`, a new witness reaches a creator
stopping at another implementation's store, and timeline T33 replays the race that motivated the
decision. Re-exporting the trace corpus moved to M15-2, since the replay compares outcomes and the
implementations report an existing store only once acadia's M19-1 lands.

### <a id="m15-2"></a>M15-2 -- The `Creation` trace corpus is re-exported and both implementations follow it, an identical creator ending at an existing store. *(completed 2026-11-17 21:31:35 -05:00)*

The corpus was re-exported from the model M15-1 changed, timeline T33 included; the replay maps
acadia's `Created::Existing` to the model's `existing`. A revert-probe that reported it as the old
refusal left exactly T33 and the two simulations in which an identical creator finds a finished
store, so the corpus pins the outcome rather than only admitting it.

### <a id="m15-3"></a>M15-3 -- A creation's reservation records the store's identity alone; provenance is the marker's. *(completed 2026-11-17 21:35:40 -05:00)*

`Store::init` reserves with a canonical encoding of the store id, genesis format version, replica
counts, shard width and the agent's identifier. An interrupted creation is refused to a creator of
another identity and finished by one differing only in creation time or agent version, description
or schema, whose provenance the marker then records. A migration still binds every agent input.
A revert-probe that put the agent's version in place of its identifier failed both new tests, so
each side of the split is pinned.

### <a id="m15-4"></a>M15-4 -- `Store::init` creates through `Creation::create` and returns the store whether it made it or found it. *(completed 2026-11-17 22:03:06 -05:00)*

The blob tree, the namespace tree and the marker are the creation's artifacts, made idempotently
under a zero nonce; the marker is published with `Vfs::publish_new` after the coordination state is
vouched for, before any handle can attach. The occupancy check made before any exclusion is gone,
a root of the format before migration is still refused, and the root must hold nothing but
creation's own entries. The vouching participant lives until the store attaches its own, which the
shared implementation needs: dropping it first left every shared-implementation store requiring
recovery, as the shared-publication conformance tests showed. The concurrent-creators test, which
had failed intermittently, now requires every creator to succeed and passed 600 racing rounds.

### <a id="m15-5"></a>M15-5 -- `Store::store_nonce` returns the store's nonce, set by its first user under writer exclusion and durable before it is returned. *(completed 2026-11-17 22:07:08 -05:00)*

The record is `.store-nonce`, absent after creation; the value comes from the handle's nonce
source, and a handle without one is refused with `NoNonceSource` while the nonce is unset. The item
named a crate-level accessor; it is public, because the value tells a dependent this store apart
from a later one of its identity at the same path, and a private accessor with no caller would have
been dead code. Revert-probes: without the root sync, the three crash tests failed; without writer
exclusion, the race between four handles failed.

### <a id="m15-6"></a>M15-6 -- Creation is tested at scale, across processes, under the exclusion and through a crash at each step; the intermittent test is replaced and its entry resolved. *(completed 2026-11-17 22:33:07 -05:00)*

In process, [creation.rs](src/tests/creation.rs): eight creators race over twelve rounds, all
succeed and every one's write survives; a fault injected at each fsync, directory creation and
marker publication of creation, then a crash, leaves a root the next identical `init` finishes; a
stray entry or a store of another identity refuses a creator, both before it takes the creation
exclusion and when either appears while it waits for it; creators differing only in agent version
and creation time find the first store unchanged. A crash after the marker leaves a store whose
writers recover first, as any crash does; before the marker, the resuming creator vouches for the
root itself. Across processes, in canopy-lock-holder's `shared_count` suite, six creators under
each implementation, released together and differing only in provenance, all succeed and none
loses another's document, and a creator in another process finds a store made here and keeps its
documents; the fixture's `create` mode drives them. Those tests exposed that on Windows a marker
published through a hard link could not be replaced at once by the next agent stamp, fixed in
acadia (`M21-1`). Revert-probes: making the identical-store path refuse failed the concurrent,
provenance and crash tests and both cross-process tests; deciding under the exclusion from the
reading taken before it failed the under-exclusion test. The replacement for the intermittent test
passed 100 looped runs, and its observation moved to
[RESOLVED-TEST-FAILURES.md](RESOLVED-TEST-FAILURES.md).

## Moved 2026-11-19 -- Lowercase canonical caller names

### <a id="m16-1"></a>M16-1 -- Inventory name canonicalization consumers and record the schema-compatibility decision. *(completed 2026-11-19 13:34:28 -05:00)*

The inventory covers `NodePath`, `DocumentName`, `Nonce`, owner hashes, base32 renderings, blob names,
random nonces, reserved Windows device names, marker schema admission, fixtures, examples and
on-disk tests. Lowercase is a Canopy schema-2 rule. Schema-1 stores are refused; no data migration is
scheduled or attempted.

### <a id="m16-2"></a>M16-2 -- Canonicalize caller-derived node, document and nonce names to lowercase. *(completed 2026-11-19 13:34:28 -05:00)*

Either ASCII case is accepted and folded to lowercase. The character sets, limits, traversal
refusals, reserved device names, collision behavior and case-equivalence behavior are unchanged.

### <a id="m16-3"></a>M16-3 -- Carry lowercase spelling through persisted names and derived identities. *(completed 2026-11-19 13:34:28 -05:00)*

Path hashes, lowercase base32 digests, random nonces, shard names, blob names and `body` extensions
now share the schema-2 spelling. The marker and attachment payload speak Canopy schema 2, so a
schema-1 marker cannot be admitted under the new interpretation. Decoders retain case-insensitive
base32 parsing.

### <a id="m16-4"></a>M16-4 -- Update internal consumers, fixtures, projections and edge cases. *(completed 2026-11-19 13:34:28 -05:00)*

Tests cover mixed-case input, boundaries, reserved names, path hashes, blob parsing, interrupted
writes, direct VFS fixtures, conformance consumers, random nonces and schema-1 refusal.

### <a id="m16-5"></a>M16-5 -- Document and validate lowercase canonicalization on Windows and Linux. *(completed 2026-11-19 13:34:28 -05:00)*

Public API and README wording now state lowercase output. Full Canopy tests, integration tests and
doctests pass on Windows and WSL; workspace Clippy and debug/release checks, rustdoc, formatting and
encoding checks pass.

## Moved 2026-11-19 -- Recovery sync evaluation

### <a id="recovery-fast-gate"></a>RECOVERY-FAST-GATE -- Compare origin's recovery semantics with the saved findings before deciding whether to discard the work. *(completed 2026-11-19 12:27:22 UTC-05:00)*

The fast comparison found no fundamental recovery-model change that obsoletes the saved work.
Between the saved base and the integrated origin, the shared-publication and inherited
coordination model changes were process-termination vocabulary; the state groupings involved
in the conflicts were already present in the saved base. The recovery and publication-settlement
implementations were unchanged. Origin still acquired exclusion when constructing a recovery
run and assigned a unit to publication and claims regardless of whether they had work.

This corrects the sync conversation's initial attribution of the conflicts to new origin state
groupings. It does not validate the saved implementation or establish the claimed stale-claim
defect. The saved claim-state distinction and intervening-holder concern warrant a directed
current-origin reproduction before wider model runs; rerunning the origin rules alone cannot
add the omitted distinction. The conditional reason to discard the work was not met, so the
saved work and unresolved conflicts were retained. Further evaluation remains scheduled in
[CHECKLIST-recovery-sync-evaluation.md](CHECKLIST-recovery-sync-evaluation.md).

### <a id="recovery-claim-probe"></a>RECOVERY-CLAIM-PROBE -- Reproduce a late claim through a real document write against isolated origin and distinguish stale completion from claim-removal failure. *(completed 2026-11-19 12:43:49 UTC-05:00)*

An isolated checkout of origin `6b42627`, with production code unchanged, reproduced recovery
reporting completion while retaining a real document operation's claim. Recovery was paused
at completion; another process view began a document write and was abandoned at the claim's
directory-sync boundary after the claim existed, before opening a modification. Its later
I/O was refused, including claim cleanup, and the modification count remained unchanged.
Resuming the paused recovery left the claim despite reporting completion.

The same interruption before recovery's publication or claims unit released the claim, and
a newly started recovery released the claim the completed stale run had left. These controls
pin the stale-phase behavior rather than a synthetic claim directory or an inability to
remove it. Process termination used acadia's in-memory process-abandonment contract, not an
operating-system process kill. The finding is tracked in
[UNRESOLVED-TEST-FAILURES.md](UNRESOLVED-TEST-FAILURES.md); adapting the regression and the
saved work remains in [CHECKLIST-recovery-sync-evaluation.md](CHECKLIST-recovery-sync-evaluation.md).
No production fix, conflict resolution, or TLC run was part of this diagnostic task.

### <a id="recovery-eval-1"></a>RECOVERY-EVAL-1 -- Preserve and identify the saved work, origin, and every tracked and untracked comparison input. *(completed 2026-11-19 13:19:59 UTC-05:00)*

The integrated origin and current HEAD are `6b42627`; the preserved stash is
`pre-origin-sync-2026-11-19` at `12a2ead5`, based on divergent local tip `cd0a5f0`.
Origin and that base share merge base `b268e26` and have 37 and 12 unique commits,
respectively. The stash index parent equals the base, confirming that its 106 tracked
changes were unstaged; its separate untracked tree retains four additional files.

The tracked inventory is 3 production files, 3 model or replay-rule files, 48
configurations, 2 scenario or corpus inputs, 5 replay-bridge files, 1 recovery unit-test
file, 3 cross-process files, 36 generated traces, 4 planning or design files, and 1
configuration generator. The untracked tree contains the unreduced and reduced left-claim
witness configurations, the generated witness trace, and independent resumable-TLC
tooling. The stash application leaves 39 unresolved paths: 2 design documents, the main
shared-publication model, and 36 generated traces.

The inventory distinguishes semantic authority from downstream generated evidence and
does not use conflict-marked files as input. The full object IDs, category mapping,
overlap, and comparison rules are recorded in
[recovery-eval-1-input-inventory.md](../../.scratch/recovery-eval-1-input-inventory.md).
No conflict was resolved and no saved path was discarded.

### <a id="recovery-eval-2"></a>RECOVERY-EVAL-2 -- Establish the relevant unmodified-origin Rust and focused TLC baseline. *(completed 2026-11-19 13:35:55 UTC-05:00)*

A clean detached checkout of origin established the Rust baseline: the recovery module,
focused stale-recovery replay, and existing stale-restart witness replay behaved as
expected, and the touched crates checked and linted without diagnostics. The current
model and implementation retain count-driven stale-progress restart, but do not model
work-sensitive claims or a late claim created after a paused run passes Claims.

The unreduced and reduced models each matched their selected stale-progress control and
two recovery witnesses under Microsoft OpenJDK 25.0.5.1 and the engineer-updated TLC
`2026.11.06.222357 (d8fb231)`. This differs from the repository's original pinned JDK
21 / TLC 1.8.0 toolchain, so broad milestone conclusions must not assume that pin was
used. The detailed commands, selections, runtime identity, and scope limits are in
[recovery-eval-2-baseline-report.md](../../.scratch/recovery-eval-2-baseline-report.md).
The saved implementation remains unvalidated, and the late-claim finding remains open.

### <a id="recovery-eval-3"></a>RECOVERY-EVAL-3 -- Restate each saved finding as a current-contract claim and assign a falsifier and disposition. *(completed 2026-11-19 15:13:07 -05:00)*

The saved work separates into six claims. Deferring recovery construction's exclusion and
skipping empty publication or claims units are API or resource-efficiency changes. The durable
publication predicate is a safety prerequisite for skipping publication. Claim visibility
across termination, failed transaction, and crash is a conformance hypothesis. Remeasuring
Claims after an intervening holder is a reproduced correctness defect: the paused run can
report completion while retaining a claim when the modification count did not change.

The disposition is to preserve and adapt all six, but test them in that dependency order.
The late-claim correction and durable publication guard are safety-bearing; the no-work and
constructor changes remain conditional on proving equivalent behavior. T27 is still useful as
a scenario, but its old generated trace is not evidence for the new schedule. The claim
reachability witness remains a positive control, while the no-left-claim invariant is the
actual correctness check. The full claim assumptions, affected surfaces, falsifiers, and
ordered EVAL-4 tests are in
[recovery-eval-3-claim-matrix.md](../../.scratch/recovery-eval-3-claim-matrix.md).
No saved implementation was accepted, no conflict was resolved, and no generated evidence
was regenerated by this item.

### <a id="recovery-eval-4"></a>RECOVERY-EVAL-4 -- Test the adapted recovery claims in source, models, replay, and process boundaries. *(completed 2026-11-19 17:23:36 -05:00)*

The adapted production code passed recovery, publication durability, upgrade-body,
replay-fixture, and process recovery checks in an isolated origin worktree. The stale
production claim was no longer reachable by an ordinary writer after no-work phases
were collapsed, but a defensive intervening-holder regression still passed. Bounded
unreduced and reduced TLC mains and the regenerated left-claim witness matched; the
expensive HealthyPublication reference was stopped and is not counted as a pass.
A mutation of late-completion remeasurement survived the selected model checks, so the
saved model witness is not proof of that production rule.

Regenerating all SharedPublication traces exposed a separate replay-bridge defect: the
T27 and claim witness replays passed, but six simulation replays departed, including five
transaction traces where the store advanced across a commit-log boundary before the
model did. That work is spawned as `RECOVERY-REPLAY-BRIDGE` and remains blocking for the
adapted corpus. The complete evidence and limits are in
[recovery-eval-4-results.md](../../.scratch/recovery-eval-4-results.md). No main-worktree
conflict was resolved and the isolated adaptation was not accepted into the branch.

## Moved 2026-11-20 -- Recovery sync conflict resolution

### <a id="recovery-conflict-resolution"></a>RECOVERY-CONFLICT-RESOLUTION -- Resolve the conflicts left by restoring the saved recovery work onto origin, by engineer authorization. *(completed 2026-11-20 14:53:25 -05:00)*

The design note and rationale conflicts were additive, so both sides were kept: origin's
queued-client-contract and termination-vocabulary sections first, then the saved
recovery-hold decision and its rationale. `SharedPublication.tla` kept the saved recovery
model with origin's termination vocabulary, and is byte-identical to the model
`RECOVERY-EVAL-4` validated in its isolated worktree. Configurations, timeline replays, and
the whole SharedPublication trace corpus were regenerated rather than hand-merged, and are
byte-identical to that worktree's artifacts, which is what carries its evidence over to the
branch. Marking the paths resolved accepts no disposition: the regenerated corpus still
carries the replay failures `RECOVERY-REPLAY-BRIDGE` owns, and `RECOVERY-EVAL-5` still
decides what of the saved work is kept. Origin commits newer than `6b42627` were not
integrated.

## Moved 2026-11-20 -- Recovery sync evaluation disposition

### <a id="recovery-eval-5"></a>RECOVERY-EVAL-5 -- Decide the disposition of the saved recovery work. *(completed 2026-11-20 15:29:27 -05:00)*

The engineer dropped the saved recovery work whole: its production changes, the model refinement,
the configurations, timeline T27's replay, the regenerated SharedPublication corpus, the draft
decision and rationale, and its checklist item. Merging it had cost more than producing it, and the
regenerated corpus still failed six replays whose cause had not been separated from the adaptation.
The branch was then brought to origin `b214cb3`. The state just before the drop is kept as the
stash entry `recovery-resolved-before-drop-2026-11-20`, and the saved work as first stashed as
`pre-origin-sync-2026-11-19`.

The finding that does not depend on the dropped work stays open: on unmodified origin, a run paused
after its claims phase reports completion while a claim left by a holder that came between its
holds remains. It is queued as `M11-10` in [CHECKLIST.md](CHECKLIST.md) and recorded in
[UNRESOLVED-TEST-FAILURES.md](UNRESOLVED-TEST-FAILURES.md).

### <a id="recovery-replay-bridge"></a>RECOVERY-REPLAY-BRIDGE -- Isolate the six regenerated SharedPublication replay failures. *(withdrawn 2026-11-20 15:29:27 -05:00)*

Withdrawn, not done: the failures occurred only in the corpus regenerated from the dropped model,
so nothing is left to isolate. Origin's committed corpus replays in full against origin's code, and
re-exporting origin's model with the published TLC 1.8.0 jar reproduces it byte for byte. The
observation moved to [RESOLVED-TEST-FAILURES.md](RESOLVED-TEST-FAILURES.md).

## Moved 2026-11-20 -- Recovery completion after intervening claims

### <a id="m11-10"></a>M11-10 -- Recovery completion rechecks claims after an intervening holder. *(completed 2026-11-20 15:40:17 -05:00)*

A recovery run that has reached upgrade or completion and observes that another holder acquired
exclusion checks the claims directory before continuing. A leftover claim sends the run back to its
claims phase, and the repeated unit is added to progress accounting. A holder that left no claim does
not rewind, so interleaved recovery runs do not chase each other indefinitely.

The regression uses `Store::write_document_replicated` through another `MemFs` process view and
abandons that process after the nonce claim is synced but before the modification count changes. It
checks completion, with publication and claims as controls, and confirms the claim remains before the
paused run resumes. The regression first failed at completion and passed after the change; the full
recovery-run unit module and Clippy pass. The current SharedPublication model has no left-claim
state or witness for this late arrival, so this item establishes the production behavior and leaves
that model extension outside the completed scope.

## Moved 2026-11-20 -- Coordination bridge completion

### <a id="m11-7"></a>M11-7 -- Bound the remaining Coordination bridge actions and classified every control timeline. *(completed 2026-11-20 16:38:43 -05:00)*

The Coordination replay now drives attachment and acquisition withdrawal through `Waiting::Never`,
including the production rollback of a partial attachment; registry registration, concurrent
same-process listing and unregistering; operation leases and cancellable upgrade drains; incremental
upgrade gate and tier conversion; read samples and recovery discovery; and the existing writer and
recovery calls. The process harness keeps attachment, listing and contract calls on their real
simulated process identities, and refuses any non-client-only corpus action that is not bound.

Every writer trace and every non-writer Coordination trace replays through both applicable AcadIA
implementations. The scenario tables now classify all negative controls: the step where correct
code leaves an invalid behavior, or an explicit `null` departure for a rule owned by Store schema
or migration work outside this bridge. T14's early count publication, in particular, departs before
its read can accept torn recovery. The separation keeps each expected departure tied to the layer
that owns the ruled-out behavior instead of treating a Store-only control as a coordination gap.

## Moved 2026-11-20 -- Collection-sync replay bite check

### <a id="m11-8"></a>M11-8 -- Prove that the conformance replay detects removal of collection's namespace sync. *(completed 2026-11-20 19:42:40 -05:00)*

Timeline T32 follows a protocol-as-built repair whose rename succeeds but whose sync fails, then a
collection whose second `CollSync` makes the repaired live pointer durable. The replay harness has a
test-only mutation that reports the selected collection fsync as successful without performing it;
T32 still follows the store normally without the mutation and departs at the durable-changing
`CollSync` action with it. The generated TLC replay reaches the timeline's end, and the exported
trace is part of the ordinary PointerPublication corpus so future bridge edits continue to replay
the scenario.

## Moved 2026-11-22 -- Recovery quotient equivalence gate

### <a id="m11-9"></a>M11-9 -- Establish the recovery quotient through an executable reduced/unreduced pair gate. *(completed 2026-11-22 17:57:48 -05:00)*

`tools/check-shared-publication-pairs.ps1` checks each `SharedPublicationCheck` configuration
against its generated unreduced `SharedPublication` counterpart: both headers must promise the same
outcome, and TLC must reach it from both models. Over the item tier every pair matched -- every
negative control violated the same property in both models, every collection, refusal, completion
and stale-progress witness was reached in both, and every positive configuration passed. The
writer-request eligibility removal was finished first: the `SharedPublication` and
`SharedPublicationCheck` item tiers, `ReplayCoordination`, `ReplaySharedPublication` and the
rewritten `withdraw-wrong-outcome` probe all came out as required.

The unreduced closures of the positive configurations in the generator's `$boundaryClosure` table
were measured to run for days, and are deferred to a frozen boundary as `G-3`
([DESIGN-NOTES.md](DESIGN-NOTES.md) "Unreduced closures wait for a frozen boundary"). The reduced
configurations are the routine sweep surface; the unreduced ones stay runnable in the evidence tier.

## Moved 2026-11-22 -- One-step check of the recovery view

### <a id="m11-11"></a>M11-11 -- Check the soundness of `SharedPublicationCheck`'s `QuotientView` one step at a time. *(completed 2026-11-22 20:32:22 -05:00)*

[QuotientSoundness.tla](spec/QuotientSoundness.tla) runs a product of two copies of the composition
under TLC: the second copy is given a perturbation of each reached state in one thing the view
forgets, and each copy must answer the other's step with one that reaches the same view and the
same step-property values, while every checked state predicate agrees. The second copy and the
configurations are generated by `tools/gen-quotient-soundness.ps1`; the step properties the
configurations check were given named step predicates in
[SharedPublication.tla](spec/SharedPublication.tla) so the product can compare them. The mechanism
choice, TLC over Apalache, is recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md) "The recovery view is
checked one step at a time".

The first run found that the view kept a request's recovery intent after the request had ended,
so a re-attaching process showed the stale flag; the view now keeps it in `InOperationStates`,
where steps read it. The reduced item tier was rerun afterwards with every outcome unchanged. The
one- and two-writer configurations pass, and the control whose view also forgets the fence
deadlocks at the step that reads it.

## Moved 2026-11-22 -- Unnamed blob versions collapsed in the recovery view

### <a id="m11-12"></a>M11-12 -- Collapse unnamed blob versions in `QuotientView`. *(completed 2026-11-22 21:46:11 -05:00)*

[SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla) ranks versions among those the
generation, the prepare, a pointer, a record or the keep set names, and keeps of each blob replica
its named versions by rank and whether it holds any other. The argument extending the recovery
quotient is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#unnamed-blob-versions).
[QuotientSoundness.tla](spec/QuotientSoundness.tla) covers the collapse with a perturbation that
replaces a replica's unnamed versions with others; a scratch mutant whose view kept them verbatim
was caught by that perturbation with the rank perturbations removed. The reduced item tier was
rerun with every outcome unchanged and smaller closures, and every soundness configuration,
two writers included, passes.

## Moved 2026-11-23 -- Multi-document transaction bodies

### <a id="m12-1"></a>M12-1 -- Extend the publication model to multi-document transaction swap sets. *(completed 2026-11-23 03:56:41 -05:00)*

[SharedPublication.tla](spec/SharedPublication.tla) plans every swap's document, version and
precondition before the transaction begins, rejects digest and absence mismatches without a log
append or document mutation, ingests every body, commits the complete ordered prepare set and
iterates that set through live apply, rollback collection and recovery collection. The quotient
ranks both target and expected versions, and the one-step product retains each precondition so
accepted and rejected plans cannot merge. The Store bridge projects the full prepare record,
replays multi-swap commands and binds the new planning/rejection actions; the corpus carries the
accepted and rejected traces, and a focused crash-restart test applies every prepared swap.
The recovery collection witnesses and raw/reduced pair gate agree, and the slow configuration
measurements moved the exhaustive cases to milestone tier.

## Moved 2026-11-25 -- Namespace removal and directory intent

### <a id="m12-2"></a>M12-2 -- Extended publication swap sets with namespace removal, directory creation and torn directory intent recovery. *(completed 2026-11-25 13:26:47 -05:00)*

[SharedPublication.tla](spec/SharedPublication.tla) now models paths and node removal in one
namespace, rejects write/remove and descendant collisions, creates and renames directories, and
repairs the `.dir-sync-debt` intent record after torn appends through the existing directory-debt
phase. [SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla) owns the reduced namespace
and directory view, while [QuotientSoundness.tla](spec/QuotientSoundness.tla) partitions one-step
soundness by namespace region. The soundness scope constrains the first copy to type-valid quotient
states, keeping the perturbed copy free to test state the view forgets without admitting unreachable
counter values.

The Store conformance bridge projects the node and directory work, replays the generated namespace
and directory corpus, and carries witnesses for every collision and recovery path. The raw and
reduced M12 configuration sets, all directory and node-removal quotient soundness regions, the T27
replay, audience tags, the full shared-publication conformance module, and the full in-scope crate
suite provide the completion evidence. Burpy and Condor-1 used the published `mikegrier/coord`
checkpoint so the formal and implementation gates reconciled against one source revision.

## Moved 2026-11-26 -- Direct repair and replica damage

### <a id="m12-3"></a>M12-3 -- Direct repair from bounded external replica damage is modelled and replayed. *(completed 2026-11-26 00:46:59 -05:00)*

[SharedPublication.tla](spec/SharedPublication.tla) models bounded, atomic live and durable loss of
pointer and blob replicas, direct pointer and blob repair under writer exclusion, the odd
modification-count bracket, recovery-required refusal, the pointer re-read, and verified named blob
sources. The repair transition properties distinguish a stale pointer report, an unverified blob
source, missing exclusion and recovery-required repair. [QuotientSoundness.tla](spec/QuotientSoundness.tla)
checks the repair region with the damage counter and named-document view, proving that repair never
makes an unnamed blob version nameable.

The Store conformance bridge removes real MemFs replicas, drives `repair_pointer_as` and
`repair_blob_as` at the model's Store checkpoints, and replays the generated damage and repair
corpus. Raw and reduced repair configurations, their controls and witnesses, the repair soundness
configuration, audience tags and the repair corpus tests complete the item.

## Moved 2026-11-26 -- Scrub snapshot and retry

### <a id="m12-4"></a>M12-4 -- Scrub snapshot, per-document repair, removal races and retry are modelled and replayed. *(completed 2026-11-26 02:29:58 -05:00)*

[SharedPublication.tla](spec/SharedPublication.tla) models a settled listing as a snapshot, then a
fresh writer hold for each listed document. A removal after listing leaves the visit empty rather
than unrepairable, other operations interleave between visits, each visit reuses the direct repair
rules, and a failed visit leaves the remaining list for a fresh retry. The quotient keeps the list
and report state and its soundness check covers repair, failure and concurrent reset transitions.

[Store::scrub_content](src/store/scrub.rs) now skips a stale listed entry only when every pointer
replica is absent, while other `PointerUnavailable` states remain unrepairable. The Store race test
captures the list, removes the document and proves the later visit reports no damage. The
conformance bridge binds list and visit commands to Store with explicit nonces; bounded simulations,
pointer and blob repair witnesses, controls, audience tags and the focused Store replay tests
complete the item.

## Moved 2026-11-26 -- Report-driven repair backlog

### <a id="m12-5"></a>M12-5 -- Bounded read reports, oldest eviction, loss and reverified drain are modelled and replayed. *(completed 2026-11-26 04:22:16 -05:00)*

[SharedPublication.tla](spec/SharedPublication.tla) models report creation at a read that found a
damaged blob, deduplicates identities, evicts the oldest entry at the configured limit, forgets the
process-local queue on close or crash, and drains it under writer exclusion only after a fresh
verified-source check. A failed drain requeues the entry, while a stale or unrepairable identity is
removed without inventing content. The quotient ranks backlog versions and reader samples relative
to their named counters and cells, and its report-read/drain soundness closure keeps the queue and
dropped count exact.

The Store conformance bridge runs reads through the real rotation/report path and drains through
`repair_reported_damage_with`, checking the Store backlog length and dropped count at each model
step. Reduced note, drain, retry, loss, oldest-eviction and positive configurations pass with their
controls and witnesses, and the generated report simulations and counterexample traces replay
against Store. Audience-tag checks and the focused backlog tests complete the item.

## Moved 2026-12-04 -- Live transactions complete and node removal follows its path

### <a id="m13-0"></a>M13-0 -- Live transactions end without recovery, node removal follows its path, and the shared-publication corpus replays against Store. *(completed 2026-12-04 00:39:16 -05:00)*

Merged on 2026-12-03 from two items, the live-transaction fix and the node-removal fix, because
both change actions every transaction configuration reaches and the corpus export and replay that
verify them run over the whole specification.

[SharedPublication.tla](spec/SharedPublication.tla): `TxRen` and `NodeRen` take `FirstEffect` from
`prepared`, and the last `TxSync` and `NodeDone` take `LastEffect` from `writing`, so a transaction
that does not fail ends without recovery (`LIVE-TRANSACTION-NEVER-COMPLETES`). The `nodeRen` effect
in `TxnTargets` clears the shared node directory only for a removal of `NamespaceRoot`
(`NODE-REMOVAL-CLEARS-EVERY-DOCUMENT`). A live rollback collects only the prepared writes, the
targets `begin` names, as `Store` and the design notes already did. Two witnesses were added: a
transaction that ends without recovery, and a removal at an absent document that leaves the other
document's node and pointer live, the latter with a focus constraint. The probe restoring the
path-insensitive effect fails `LivePointersHaveTheirNode`.

`Store`: a failure while collecting what a committed transaction superseded is returned without
fencing; a failed staging sweep stays unresolved, as the contract requires. Recorded in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "A collection failure after a transaction's end is reported
without fencing", which the engineer decided after the node-removal replay found the disagreement.

The replay bridge stops at the next observable call after a skipped ingest, treats a removing
`TxRen` as a pointer removal at the end of a trace, fails a prepare append after it lands when the
model's `PrepareFails` writes the record, fails collection for `CollFails`, and fails the staging
sweep, now a call class of its own, for a failure from `ended`. The prepared-transaction control
runs at the smallest bounds that reach its violation; the same bounds without the mutation pass.
Measuring the control at its former bounds showed the model as fixed explores more states from
depth 41 on; that finding, and coverage's inability to attribute states through the wrapped
next-state relation, are recorded in M13-10 and M13-1.

### <a id="m13-1"></a>M13-1 -- Publication actions are named for TLC coverage, and M13-0's state growth is attributed. *(completed 2026-12-04 18:08:50 -05:00)*

[gen-split-next.ps1](../../tools/gen-split-next.ps1) reads `SpNextCore`'s disjuncts from the
committed specification and writes a scratch wrapper whose named actions carry `SpStepFrame` and
each wrapper's additional condition. It fails rather than drops a disjunct it cannot place. The
wrapper keeps `SharedPublicationCheck-TransactionUnits` at 5,591 generated and 3,267 distinct
states, depth 95, and matches the prepared-transaction control's outcome and one-worker distinct
count.

At the former two-process, two-document, two-write, one-crash, one-termination bounds, the
pre-M13-0 relation reached the control's violation with 40,033,870 generated and 4,514,515 distinct
states at depth 65. Post-M13-0 reached it with 204,402,999 generated and 20,076,331 distinct states
at depth 66; with one process, 4,618,566 generated and 785,628 distinct states at depth 65. The
25.6-times second-process multiplier moved the proved local-step commutation ahead of the view
proof as [the second-process commutation](CHECKLIST.md#second-process-commutation-before-view-proof).
The largest post-M13-0 per-action increases are `SCrash`, `STerminate`,
`SEndEmpty`, `PlanNodeRemoval`, `FinishNodePlan`, `Lock`, `Release` and `Record`.

A scratch fusion of already-durable `CollSync` and empty `CollRem` steps preserved the violation at
depth 65, but reached it after 224,115,327 generated and 21,772,709 distinct states, 8.4 percent
more distinct states than the unfused run. It is retained as an unproved secondary hypothesis,
not a reduction. The generator, the coverage supersession and these findings are recorded in
[DESIGN-NOTES.md](DESIGN-NOTES.md) and [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md).

## Moved 2026-12-04 -- Recovery runs end on empty acquisitions

### <a id="m13-2"></a>M13-2 -- Recovery runs end at the first acquisition that finds nothing left, with bounded step waits. *(completed 2026-12-04 21:29:02 -05:00)*

[Recovery](src/store/recovery.rs) now ends at `begin` and at every step acquisition that finds
neither a coordination recovery requirement nor unresolved root work. `step` and `step_upgrade`
take an optional duration and return `RecoveryStep::Progress` or `RecoveryStep::TimedOut`; a timeout
changes neither the run nor the store. One absolute deadline reaches the clone-local writer queue
and acadia's `Waiting::Until`, including cancellation of a local ticket without stranding the next
waiter. A run paused while another handle completes finishes on its next acquisition.

[SharedPublication.tla](spec/SharedPublication.tla) names that `RecoveryEnd` transition, checks
`ARecoveryWithNothingToDoDoesNotStartAUnit`, and supplies both a witness and a control that continues
past the empty acquisition. The corpus is re-exported, and the bridge distinguishes
`RecoveryEnd`, keeping an already-begun run for its final step rather than starting unrelated work.

Completion evidence: 42 focused recovery tests, 101 shared-publication conformance tests, the raw and
reduced early-end witness/control, all 16 item-tier recovery configurations, audience-tag checks,
format, and Clippy for `canopy` and `canopy-lock-holder`. Acadia M60-6 supplied the bounded
coordination acquisition prerequisite.

### <a id="m13-3"></a>M13-3 -- Apalache v0.63.0 is pinned beside TLC with a checked runner on JDK 25. *(completed 2026-12-04 21:41:40 -05:00)*

[run-apalache.ps1](../../tools/run-apalache.ps1) invokes the official v0.63.0 Windows distribution
from `%USERPROFILE%\.apalache\0.63.0\apalache-0.63.0\`, requires the pinned JDK 25, writes command
output and Apalache run artifacts beneath `.scratch/apalache/`, and propagates Apalache's exit code.
It supports `typecheck` and bounded `check` with an explicit invariant, initialization predicate,
transition predicate and computation length.

[tla.instructions.md](../../.github/instructions/tla.instructions.md) records the official zip URL,
installation command and its SHA-256
`5dcd53dfe118fa5b1433ae74c6b350937c88a01aa2aa4c4cc0f052fe4c63e21d`. The installed archive matched
that digest. A typed smoke specification passed Snowcat typechecking and a held invariant with
exit 0; a deliberately false invariant exited 12 with a counterexample.

### <a id="m13-4"></a>M13-4 -- The publication chain typechecks through Apalache without changing TLC outcomes. *(completed 2026-12-04 22:51:08 -05:00)*

The `Acquisition`, `Coordination` and `SharedPublication` chain now has Snowcat annotations for its
constants, state, scenario records, function maps, tuples and update helpers.
`SharedPublicationCheck` composes separate core type predicates without a duplicate instance and
Apalache 0.63.0 reports that all expressions are typed.

The compatibility inventory found no recursive operators in the chain. It replaced or isolated
TLC-only helpers, Acquisition's parameterized instance, a polymorphic update helper, sequence and
function equality, and ambiguous tuple/sequence scenario constructors. The acquisition scenario
table is a typed `CASE`; Coordination's refinement has a static instance and an explicit local
scenario table; process bounds use a function's `DOMAIN` where appropriate. `CHOOSE` stays where
its result is fixed by a typed domain or correspondence. No checked TLC behaviour changed.

Completion evidence: Apalache typechecked [SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla);
all 40 changed item-tier Acquisition configurations, all 259 item-tier Coordination
configurations and all 69 changed item-tier `SharedPublicationCheck` configurations exited as their
headers required. Milestone and evidence closures remain scheduled for M13-10. The compatibility
inventory and representation decisions are recorded in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#view-soundness-proof).

### <a id="m13-4a"></a>M13-4A -- A waiting process's local work is ordered before holder work when no observable fault remains. *(completed 2026-12-05 06:25:33 -05:00)*

[SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla) keeps `QuotientSpec` unchanged and
adds `SpReducedQuotientSpec`. The reduced relation drains a non-holder's attachment and request
steps before holder-scoped document or replica work. A live crash, termination or damage budget,
lockless repair and the opening-settles control stay on the unreduced relation because another
ordering can be observed. The exact two-model reduction is reusable through
[check-second-process-reduction.ps1](../../tools/check-second-process-reduction.ps1).

Apalache 0.63.0 could typecheck the complete two-copy diamond but exhausted both a 24 GB heap on
one holder action and a 48 GB heap on the aggregate relation while inlining; it did not reach SMT.
The item was decomposed: [SecondProcessCommutation.tla](spec/SecondProcessCommutation.tla)
checks the disjoint local/holder ordering skeleton for publication and transaction shapes, and its
external-observation mutation fails. TLC checks the exact model relation and all 69 item-tier
configurations as the side-by-side oracle. At depth 20 on the stale-recovery control, the frontier
fell from 2,864 to 1,724 distinct states, a 39.8 percent reduction. The same control and every
configuration retained its expected pass, witness or violation.

Completion evidence: the Apalache positive checks held and the mutation exited 12;
[SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla) typechecked; every item-tier reduced
configuration matched; audience tags passed; the TLC and fixed-depth tooling checks passed. The
measurement and verifier boundary are recorded in
[DESIGN-NOTES.md](DESIGN-NOTES.md#waiting-process-local-input-before-holder-work) and
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#view-soundness-proof).

### <a id="m13-5"></a>M13-5 -- The quotient's induction facts are initiation- and consecution-checked at the model's maximum dimensions. *(completed 2026-12-05 09:48:13 -05:00)*

[SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla) now names the assumptions used by
the later quotient obligations as `QuotientInductive`: `QuotientTypeOK`, current-generation
document work, saved recovery counts that do not lead, stored versions that do not lead the
generation, ordinary-request budget accounting and bounded writes. `InductiveQuotientNext`
adjoins that assumption to `QuotientNext`, while a stutter relation isolates initiation.

[QuotientInductive.tla](spec/QuotientInductive.tla) is the Apalache-sized induction skeleton at
the union of the configuration maxima: three processes, three documents and three pointer
replicas. Apalache checks concrete initiation and arbitrary one-step consecution of all six facts.
The generation-leading mutation reaches a stored version beyond the generation and exits 12.

The full 90-variable `SharedPublicationCheck` encoding is retained as an opt-in
`-FullModel` probe in [check-quotient-inductive.ps1](../../tools/check-quotient-inductive.ps1).
Apalache 0.63.0 exhausted 24 GB while inlining the concrete initial state for a single fact, and
the composite exhaustion at the same limit occurred before SMT; that is a verifier boundary, not
a counterexample. The exact full-model facts continue to be checked by the item-tier TLC
configurations, and `SharedPublicationCheck` typechecks with the composed invariant.

Completion evidence: abstract initiation held, arbitrary consecution held, the mutation failed as
required, `SharedPublicationCheck` typechecked, the relevant audience tags passed and the
item-tier full-model outcomes remained recorded.

### <a id="g-3-2026-12-05"></a>G-3 -- Quotient soundness obligations supersede long positive unreduced closures. *(completed 2026-12-05 14:29:22 -05:00)*

The induction, equivariance, irrelevance and recovery-request over-approximation obligations now
cover a safety result through the quotient at the same bounds. Generated positive configurations
carry `Pair closure: proof-covered`; the pair tool continues to compare bounded reduced/raw
outcomes and to confirm reduced violations. `-Closure` is retained only as a diagnostic comparison,
not as the milestone gate. G-3's frozen-boundary requirement to close every positive raw
configuration is therefore resolved.

### <a id="m13-8"></a>M13-8 -- The quotient over-approximation theorem has one proof-backed pair gate. *(completed 2026-12-05 14:29:22 -05:00)*

[QuotientOverApproximation.tla](spec/QuotientOverApproximation.tla) checks all four quotient action
families after erasing a recovery request's consumption of the raw bounded request counter.
Ordinary requests, writes, recovery intent and action-family step facts agree in the original and
quotient representations. A mutation that leaves the recovery request in the raw counter exits 12.

[check-quotient-obligations.ps1](../../tools/check-quotient-obligations.ps1) runs this final layer,
then M13-5 induction, M13-6 renaming and M13-7 irrelevance in one command, including every
mutation/control. The generated proof-backed pair headers, pair tool and
[gen-shared-publication-cfgs.ps1](../../tools/gen-shared-publication-cfgs.ps1) now distinguish
bounded outcome/counterexample confirmation from superseded multi-day positive closures.

Completion evidence: all over-approximation family checks held and the erasure mutant failed; all
prior induction, renaming and irrelevance obligations and mutants ran in the integrated command;
the four exact item-tier soundness configurations passed. Sixteen bounded raw/reduced pairs also
matched before the intentionally optional sweep was stopped at the multi-million-state
`ReportedRepair` positive closure, consistent with the new proof-backed policy.

### <a id="m13-9"></a>M13-9 -- TLC profile mode records action coverage and sampled quotient views without changing the checked outcome. *(completed 2026-12-05 15:09:25 -05:00)*

[run-tlc.ps1](../../tools/run-tlc.ps1) and
[run-tlc-all.ps1](../../tools/run-tlc-all.ps1) accept `-Profile`. Through
[gen-split-next.ps1](../../tools/gen-split-next.ps1), profile mode generates a scratch-only
`SharedPublicationProfile` module and action-split relation. It adds TLC `-coverage` and an
always-true `ProfileSample` invariant that records `TLCGet("stats").distinct`,
`TLCGet("level")` and `QuotientView` every `-ProfileEvery` states. `-ProfileInstruments`
selects `all`, `coverage` or `sampling` for independent cost measurements.

[tlc-profile-summary.ps1](../../tools/tlc-profile-summary.ps1) reads completed or interrupted logs,
writes depth/distinct/queue progress, all 123 latest action-coverage rows and a separate full
sample file. The completed publication-units run was PASS in both forms with 822 distinct states.
A stopped `ReportedRepair` raw log produced a partial summary through depth 70 with no coverage
or terminal outcome required.

On `SharedPublicationCheck-HealthyPublication` at depth 55 with eight workers, all three runs
explored 1,068,127 states. Plain ran at 6,174.3 states/s in 173.00 s; coverage at 6,191.3 states/s
in 172.52 s; sampling every 10,000 states at 6,448.2 states/s in 165.65 s. Coverage differed by
0.3 percent and sampling by 4.4 percent, within the ten-percent throughput budget and smaller
than ordinary run variation. The default `ProfileEvery = 10000` is the starting value for a
multi-million-state closure; runs adjust it so samples remain bounded.

Completion evidence: plain and profiled item runs retained PASS and 822 states; completed and
partial summaries were produced; coverage and sampling costs were measured separately at the same
depth and state count; type, audience, tooling, whitespace and encoding checks passed.

### <a id="m13-6"></a>M13-6 -- Every quotient action family commutes with version, count and transaction-cell renaming. *(completed 2026-12-05 12:26:17 -05:00)*

[QuotientRenaming.tla](spec/QuotientRenaming.tla) gives one explicit paired transition for each
action family: coordination, publication, recovery and transaction. For every family it checks
the view-preserving version translation, the even count translation with saved counts and
samples, and the transaction-cell translation. The paired successor is the explicit same-action
witness; no existential asks the solver to invent one. The invariant compares the renaming
relation, the state facts, the normalized view and the action-family step facts.

The complete 90-variable equality cannot be inlined economically at the established verifier
boundary, so Apalache checks the arithmetic and dependency skeleton at those four families.
The exact full-model perturbation oracle remains
[QuotientSoundness.tla](spec/QuotientSoundness.tla): its item-tier gap, count, cell and mixed
checks compare every existing state and step predicate. A publication action's literal version
comparison and a recovery action's literal count comparison both violate the skeleton and exit 12.

Completion evidence: all 12 family/renaming combinations held; both literal mutations failed;
the four item-tier quotient soundness configurations matched, including the fence control; the
renaming and publication modules typechecked; audience tags and whitespace checks passed.

### <a id="m13-7"></a>M13-7 -- Every non-bijective distinction forgotten by the view has a same-action irrelevance obligation. *(completed 2026-12-05 12:47:57 -05:00)*

[QuotientIrrelevance.tla](spec/QuotientIrrelevance.tla) covers the complete inventory already
represented by [QuotientSoundness.tla](spec/QuotientSoundness.tla): live and durable blob
versions nothing names, stale saved count values, forgotten and older remembered generations,
shared and cached revisions, and request intent, readiness and intervention outside their read
windows. Each is paired with coordination, publication, recovery and transaction actions. The
same action must retain the normalized view and checked state/step facts despite a different
forgotten value.

The exact full-model one-step product remains the oracle for the concrete variable shapes and
predicate list. Its four item-tier configurations passed, including the fence control. The
abstract negative controls make the obligation fail when the view hides the fence or hides request
intent while its waiter reads it; both exited 12.

Completion evidence: all 40 distinction/family obligations held, both controls failed, all four
item-tier soundness configurations matched, the irrelevance module typechecked, and audience,
tooling, whitespace and encoding checks passed.

## Moved 2026-12-06 -- Model defects found estimating the transaction closures

### <a id="closure-blocking-model-defects"></a><a id="m13-10"></a>M13-10 -- The closure estimate's three model defects are fixed, each with a witness or control replayed against Store. *(completed 2026-12-06 16:59:48 -05:00)*

The runs estimating the profiled transaction closures found three defects, each hidden by the one
before it; the decisions are in [DESIGN-NOTES.md](DESIGN-NOTES.md) and the measurements in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#model-defects-found-estimating-the-transaction-closures).

- **`DIRECTORY-INTENT-GROWS-ON-RETRY`.** `Store`'s `record_dir_intent` appends only the directories
  the record does not already name and still flushes the record.
  [SharedPublication.tla](spec/SharedPublication.tla) tracks the replicas whose chain the live and
  durable record name, and the counts' bound is `InitialDirectoryDebt + NPtr`.
- **`STOPPED-CREATION-SKIPS-THE-PARENT-SYNC`.** A write whose node directory is live but not durable
  passes through `dirResync`, which syncs the parent and keeps the record. The replay harness takes
  `Store`'s kept-directory outcome by failing the cleanup removal as well as the parent sync.
- **`COMPLETION-TAIL-TRIPS-THE-NOTHING-TO-DO-CHECK`.** `ARecoveryWithNothingToDoDoesNotStartAUnit`
  is an action property on the step that starts a unit. Its control runs at two writers and one
  document without terminations or crashes.

Completion evidence: [a_retried_directory_creation_records_its_intent_once](src/tests/hierarchy.rs)
fails with three identical record lines without the deduplication and passes with it; the
one-process `HealthyTransactions` (1,845,216 states) and `RecordTxn` (5,223,569 states) close; all
71 item-tier reduced configurations matched; the two new witnesses and the control hold in both
families, the control unreduced at depth 66; the eight directory-creation soundness regions and
the T27 replay pass; Apalache typechecks the chain; the regenerated corpus replays and all 967
`canopy` library tests pass; clippy and the audience tags are clean.

## Moved 2026-12-07 -- Request budget guard

### <a id="request-budget-guard"></a><a id="m13-11"></a>M13-11 -- The ordinary request and write budgets are guarded on the step rather than only constrained on the state. *(completed 2026-12-07 12:56:23 -05:00)*

[SharedPublication.tla](spec/SharedPublication.tla)'s `OperationCounts` admits a step only when
its next write and ordinary-request counts remain within `MaxWrites`. No behaviour inside the bound
changes. The previous state constraint discarded the same successors; the apparent 28.6 percent
state reduction was a sampling artifact because TLC evaluates the sampling invariant on successors
the constraint discards and never stores.

The guard is cheap and neutral: the one-process `HealthyTransactions` closure remains at 1,845,216
distinct states, `RecordTxn` remains at 5,223,569, and every item-tier positive, witness, control and
one-process transaction configuration retained its required outcome. The `HealthyTransactions`
closure generates 4 percent fewer successors because over-budget steps are now refused before their
successors are evaluated.

The two-process `HealthyTransactions` closure with the guard, run for coverage on 2026-12-08, is
also unchanged at 190,489,786 distinct states and generates 13 percent fewer successors
(470,224,894 against 541,475,034).

## Moved 2026-12-08 -- Stateless recovery steps

### <a id="stateless-recovery-steps"></a><a id="m13-12"></a>M13-12 -- A recovery step chooses its unit from durable state alone. *(completed 2026-12-08 19:53:58 -05:00)*

`Recovery` now remembers progress reporting only. Every step acquires exclusion, reads durable
state, selects one directory-debt, publication, transaction, collection, claim, upgrade or
completion unit, performs it, and releases exclusion. A later step reselects from durable state.
An unprepared transaction's rollback appends `end` after sweeping staging, directory debt is one
unit, and collection collects then resets the log before its unit ends.

The model and quotient drop remembered recovery phase, count, directory and intervention state.
The stale controls and witnesses are removed or restated; TLA recovery selects the phase again at
each unit boundary. The PointerPublication lower layer now distinguishes durable data work from a
coordination-only recovery and faults only on concrete maintenance work. `CoordinationOperations`
also requires the releasing process to own the lock, closing the stale-`told` release hole.

Completion evidence: all 961 `canopy` library tests pass, including the 42 recovery tests and 98
shared-publication corpus replays; all 64 SharedPublication item-tier and 41 PointerPublication
item-tier configurations retain their outcomes. The regenerated corpus replays. The one-process
`HealthyTransactions` closure passes at 662,762 distinct states and `RecordTxn` at 1,364,952;
Apalache typechecks the chain, quotient obligations pass, and clippy is clean.

## Moved 2026-12-09 -- A recovery error ends the instance

### <a id="recovery-error-ends-the-instance"></a><a id="m13-13"></a>M13-13 -- An I/O error inside a recovery unit ends the instance cleanly. *(completed 2026-12-09 10:05:20 -05:00)*

A recovery step whose unit fails -- an I/O error or a panic while it holds writer exclusion -- ends
its `Store` instance: a guard declared after the writer guard marks the instance's writer gate
stopped before exclusion is released, the fence stays set, and every handle of the instance
refuses writes, repairs, `resolve` and recovery with `StoreError::InstanceStopped` at the point an
operation enters exclusion. Reads stay served. Being asked for an upgrade unit the caller did not
supply is a refusal of the call and stops nothing; so is a timed-out acquisition. A newly opened
instance recovers. The decision is "An I/O error inside a recovery unit ends the instance" in
[DESIGN-NOTES.md](DESIGN-NOTES.md#an-io-error-inside-a-recovery-unit-ends-the-instance).

[SharedPublication.tla](spec/SharedPublication.tla) gains `RecoveryUnitFails`, taking a holder in
any recovery state to `detached` with the fence set and its handle state forgotten; re-attaching is
a new instance, so neither the quotient view nor the pair generator changed. Under shared
coordination the completion unit's count publication is atomic and infallible, so `SpSharedNext`
takes no failure there. Two witnesses, `Witness_ARecoveryUnitFails` and
`Witness_AnotherInstanceRecoversAfterAUnitFails`, are generated and in the corpus; 25 corpus traces
now contain a failed unit and all replay. The replay bridge fails the paused Store call, checks
the stopped instance's refusal of a recovery step and of exclusion, and drops it; any pointer or
blob repair step after the Store repair call has returned now skips the before/after checks, which
M13-12 did for `PointerRepairSync` alone.

Verifying across processes found that M13-12's side-effect-free construction had left
`RecoveryProgress::phase` a completion placeholder before the first step, so callers that read it
before stepping mislabelled the first unit or withheld an upgrade unit, and two in-crate tests
stepped zero times. `RecoveryProgress::unit_phase` now reports the phase of the unit a step ran
(engineer's choice; DESIGN-NOTES.md "A recovery step reports the unit it ran"), the fixtures offer
an upgrade unit to every step, and the tests step at least once. The resuming fixture reports each
step so the process tests bound each unit rather than the whole resumption, which resolves
canopy-lock-holder's 2026-11-18 timeout; a single upgrader unit can still exceed its deadline
under full-suite load and is recorded in canopy-lock-holder's UNRESOLVED-TEST-FAILURES.md.

Completion evidence: the workspace tests pass, including all 964 `canopy` library tests and the 36
`shared_count` process tests; all 66 SharedPublicationCheck item-tier configurations keep their
outcomes and T27 replays. The one-process closures pass, `HealthyTransactions` at 1,273,077
distinct states and `RecordTxn` at 2,490,626, up from 662,762 and 1,364,952 because the failure is
unbudgeted. Apalache typechecks the chain, quotient obligations pass, and clippy is clean.

## Moved 2026-12-09 -- A depth-bounded TLC run

### <a id="depth-bounded-model-checking"></a><a id="m13-14"></a>M13-14 -- `run-tlc.ps1 -Depth N` bounds a model-checking run, and the results that rested on it are rechecked. *(completed 2026-12-09 14:13:01 -05:00)*

`-Depth N` passed TLC's `-depth`, which only simulation reads, so every breadth-first run given a
depth closed the whole space. [run-tlc.ps1](../../tools/run-tlc.ps1) now writes a module under
`.scratch/tlc/depth/` that extends the specification with `TLCGet("level") <= N` and adds it to a
copy of the configuration as a second `CONSTRAINT`, which TLC conjoins with the configuration's
own; the specification is found through `TLA-Library`. The run stops at TLC's depth N and its
distinct count is that of every state within N. Three behaviours of TLC were found and are pinned
by [check-run-tlc-depth.ps1](../../tools/check-run-tlc-depth.ps1) on a toy grid whose counts are
known in closed form: states at the bound are not deadlocks; TLC checks invariants and action
properties on every successor it generates, those the bound discards included, so a violation one
step past N is reported; and a liveness property on the truncated graph passes when it should
fail, so a bounded run of a configuration that checks one is refused. The same check runs a
`-Profile` configuration at a bound and confirms the stamp records it.

Investigated first, on the one-process `HealthyTransactions` as M13-13 left it: its closure's depth
is set by `MaxWrites` and the step granularity, not by `MaxRequests` -- `MaxWrites` 1, 2 and 3
close at depths 103, 154 and 192, while `MaxRequests` 6 to 27 gives the identical closure, because
recovery requests do not consume it and `WritesBounded` caps ordinary ones at `MaxWrites`. The
deepest path is two transactions over two documents, the second stopped before it applies, then
four recovery acquisitions, three ending the instance on an I/O error and re-attaching. Depth 100
already holds 95 percent of that closure's states.

Both results that rested on `-Depth` were rechecked on the model they were measured on, commit
`87991e8`, and both were whole closures. The second-process reduction's "depth 20" figures, 2,864
and 1,724 distinct states, were the stale-recovery control's closures at depth 201; at depth 20
that model falls from 381 to 323. The M13-9 profiling measurement's "depth 55" was
`HealthyPublication`'s closure, 1,068,127 states at depth 167; its three runs explored the same
closure, so the costs compared stand. Corrections are at the head of
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Waiting process local input before holder work" and at the end
of [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#profiling-long-closures).

Rechecking the reduction on the current model found that
[check-second-process-reduction.ps1](../../tools/check-second-process-reduction.ps1) had measured
it, since stateless recovery steps replaced its configuration, on `UnitMultiWriterPublication`,
whose termination and crash budgets keep the reduction off (`ObservableExternalWorkRemains`): the
two relations were identical at depth 20 and in closure, so the measurement threw. It now measures
on `HealthyPublication`, which has no fault budget, checks that both relations come out the same,
and with `-MeasurementDepth 0` compares closures: 392,655 to 176,324 states, both passing at depth
92. A shallow bound overstates a reordering reduction, because the reordering moves states deeper;
at depth 20 `HealthyTransactions` fell 95.8 percent and at depth 40 69 percent.

## Moved 2026-12-09 -- How content streams beside transactions

### <a id="streaming-write-mechanism"></a><a id="m13-18"></a>M13-18 -- How the store streams content beside transactions is decided: ingest freely, name only in transactions. *(completed 2026-12-09 20:13:56 -05:00)*

The engineer gave the unlogged write's purpose -- streaming content into a store without
conflicting with ongoing transactions -- and the goal: content indexed and replicated best effort
on the way in, a storage quorum when a transaction names it. Reading the store showed the unlogged
write holds the writer gate from before its ingest to the end, as a transaction does, and takes an
in-memory body, so it streamed nothing; staging outside the gate is what streams, and it does not
depend on how a pointer is published. Decided: content is ingested without exclusion into staging,
best effort per replica, named as the store names it now; it stays staged until a transaction names
it, which requires a durable quorum before anything is logged; the unlogged path retires once the
new one is proven, with a format version bump and no upgrade code. The decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#content-ingested-freely-named-by-transactions), the rationale
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#content-ingest-and-transactional-naming), and the work
milestone [content-ingest](CHECKLIST.md#content-ingest). The measurements the item asked for are
scheduled there with the new path, where there is something to measure. The record-guard controls
the defect hunt could not reach retire with the unlogged path rather than being examined, and the
`resolve` guard is retired rather than repaired.

## Moved 2026-12-11 -- Content-ingest fsync and latency measurements

### <a id="content-ingest-measured"></a><a id="m14-3"></a>M14-3 -- Content-ingest fsync and latency measurements are recorded. *(completed 2026-12-11 11:32:12 -05:00)*

The repeatable real-`OsFs` benchmark and the measured single-write, staged, batched and concurrent
results are in [tests/ingest_measurement.rs](tests/ingest_measurement.rs) and
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#content-ingest-and-transactional-naming).

## Moved 2026-12-11 -- Retire unlogged publication

### <a id="unlogged-path-retired"></a><a id="m14-4"></a>M14-4 -- The unlogged publication path is retired in favor of staged ingest and transactional naming. *(completed 2026-12-11 19:47:07 -05:00)*

`write_document_replicated` now stages outside exclusion and submits one transaction. The publication
record, settle, special failure path and recovery phase are deleted; transaction-only models,
configurations, probes, timelines and traces replace the mixed/unlogged surfaces. Genesis format 10
refuses format 9 without migration. The full Canopy suite, item-tier TLC, replay, format, Clippy
and line-ending gates pass; the stale probe check is clean. The full Coordination probe run's
existing outcome drift is recorded in [UNRESOLVED-TEST-FAILURES.md](UNRESOLVED-TEST-FAILURES.md).

## Moved 2026-12-14 -- <a id="fault-free-n-client"></a>M16 -- Several clients are correct without faults

### <a id="storage-fault-budget"></a><a id="m16-1"></a>M16-1 -- The publication composition budgets its storage faults with `MaxStorageFaults`. *(completed 2026-12-13)*

Added `MaxStorageFaults` (`Nat`), `StorageFaultsBudgeted` (`BOOLEAN`), `storageFaults`,
`StorageFaultStep`, `StorageFaultBudget`, `Witness_AStorageFaultIsTaken`, and
`StorageFaultUsesItsBudget` in [SharedPublication.tla](spec/SharedPublication.tla); carried
`storageFaults` through `QuotientView`, `QuotientTypeOK`, `RecoveryRequest`,
`QuotientSoundnessPair.tla`, [gen-shared-publication-cfgs.ps1](../../tools/gen-shared-publication-cfgs.ps1),
[gen-split-next.ps1](../../tools/gen-split-next.ps1), probe `storage-fault-is-not-counted`, and
trace `witness-storage-fault-taken.json`. Verified sequentially: budget 1 violated / budget 0
holds, 4/4 probes caught, `check-quotient-obligations.ps1` passed, 66/66 `SharedPublicationCheck`
item-tier configs matched with zero state-count drift, and 82/82 `shared_publication` replay tests
passed.

### <a id="fault-free-client-configurations"></a><a id="m16-2"></a>M16-2 -- Fault-free multi-client configurations and contention witnesses. *(completed 2026-12-13)*

Added zero-state-variable contention witnesses (`Witness_AWriterWaits`,
`Witness_EachWriterPublishes`, `Witness_AReaderObservesAnotherClientsWrite`) and 11 fault-free
configurations/witnesses across transactions, single-document staged ingest, reader beside writer,
and two writers with reader. Fixed an empty-sequence `Tail(<<>>)` bug in `BacklogState` exposed by
`ReaderBesideWriter`. Verified all 7 item-tier configs/witnesses and all 4 milestone-tier closures
(`TwoWriters-Transactions`, `TwoWriters-SingleDocIngest`, `ReaderBesideWriter`,
`TwoWriters-WithReader`).

### <a id="fault-free-profile"></a><a id="m16-3"></a>M16-3 -- Profile the fault-free one-client and two-client transaction closures. *(completed 2026-12-13)*

Updated [gen-split-next.ps1](../../tools/gen-split-next.ps1) to expand `SpExistingNextCore`,
`SpBlobDamageNextCore`, and `SpIngestNextCore` into individual named actions with the `healthy`
guard and `SpDoubleFault`. Profiled both closures with `-Profile -ProfileInstruments all` and
committed stamped summaries to
[SharedPublicationCheck-FaultFree-OneClient-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-FaultFree-OneClient-Transactions.md)
(2,681 distinct states, depth 63, K=100) and
[SharedPublicationCheck-FaultFree-TwoWriters-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-FaultFree-TwoWriters-Transactions.md)
(7,920,487 distinct states, depth 163, K=100,000).

### <a id="fault-free-attribution"></a><a id="m16-4"></a>M16-4 -- Attribute the fault-free closure's states and queue reduction candidates. *(completed 2026-12-14)*

Recorded full four-dimension attribution (interleaving, composition, residue, counters) from the
coverage tables and 79 two-client samples in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#fault-free-state-attribution). Identified four
model-identity candidates (and no required execution simplifications), confirmed all four with the
engineer, and queued them as M16-5 through M16-8 ahead of the three-client closure.

### <a id="clear-sendempty-residue"></a><a id="m16-5"></a>M16-5 -- Forget inactive planning residue in `QuotientView`. *(completed 2026-12-14)*

Added `PlanningResidueActive == ~(wph = "done" /\ log # "prepared")`, `RelevantPrep`, and
`RelevantRemoveNodes` to `NamedVersions` and `RankedDocuments` in
[SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla), with bidirectional `planResidue`
irrelevance obligations in [QuotientSoundness.tla](spec/QuotientSoundness.tla),
[QuotientIrrelevance.tla](spec/QuotientIrrelevance.tla), and
[check-quotient-irrelevance.ps1](../../tools/check-quotient-irrelevance.ps1). `check-quotient-obligations.ps1`
passed, 73/73 item-tier configs passed, and `TwoWriters-Transactions` dropped from 7,920,487 to
6,027,453 distinct states (-23.9%, 9m 02s).

### <a id="fuse-node-plan"></a><a id="m16-6"></a>M16-6 -- Fuse `PlanNodeRemoval` + `FinishNodePlan` into one local planning step. *(completed 2026-12-14)*

Replaced the two-step `PlanNodeRemoval` + `FinishNodePlan` side-channel loop in
[SharedPublication.tla](spec/SharedPublication.tla) with a single `PlanNodeRemoval(p, path)` over
`PlannedRemovalPaths`, removed the retired `planRemove*` phases, updated
[QuotientSoundness.tla](spec/QuotientSoundness.tla) and [action.rs](src/tests/conformance/shared_publication/action.rs),
and re-exported all 62 `SharedPublication` corpus traces. Verified: `gen-split-next.ps1` clean,
82/82 replay tests passed, `check-quotient-obligations.ps1` passed, 73/73 item-tier configs
passed, 4/4 probes caught, `cargo fmt`/`clippy` clean, and `TwoWriters-Transactions` dropped from
6,027,453 to 4,257,483 distinct states (-29.4%, 8m 12s).

### <a id="reduced-fault-free"></a><a id="m16-7"></a>M16-7 -- Run `SpReducedQuotientSpec` on fault-free multi-client closures. *(completed 2026-12-14)*

Fixed `SpWaitingProcessLocal` conjunct order in
[SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla) (`UNCHANGED <<ingest, blobDamage>>`
before `SpStepFrame`) and enabled `SpReducedQuotientSpec` on all 8 fault-free multi-client
`SharedPublicationCheck` configs in
[gen-shared-publication-cfgs.ps1](../../tools/gen-shared-publication-cfgs.ps1). Verified: 7/7
fault-free item-tier configs/witnesses passed, `check-quotient-obligations.ps1` passed, all 4
milestone-tier closures passed, and `TwoWriters-Transactions` dropped from 4,257,483 to 1,911,255
distinct states (-55.1%, 4m 45s).

### <a id="client-symmetry"></a><a id="m16-8"></a>M16-8 -- Canonicalize identical writers in homogeneous fault-free closures. *(completed 2026-12-14)*

Added `ProcState(p)`, `ProcBag`, and `SymmetricQuotientView` in
[SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla) (folding per-process state, role,
and `lockHolder`/`owner`/`stageOwner` flags into a multiset inside `VIEW` to avoid integer
collisions with `Docs`/`Ptr`/`gen`/`count`), and enabled it on the 6 homogeneous multi-writer
fault-free configs. Verified: 7/7 item-tier configs/witnesses passed, `TwoWriters-Transactions`
dropped from 1,911,255 to 955,931 distinct states (-50.0%; 8.29x cumulative, 2m 50s),
`TwoWriters-WithReader` dropped to 97,424 (-50.0%, 13s), and `TwoWriters-SingleDocIngest` dropped
to 1,766,552 (-50.0%, 8m 09s).

### <a id="three-client-closure"></a><a id="m16-9"></a>M16-9 -- Close the fault-free three-client, three-write transaction composition. *(completed 2026-12-14)*

Added `SharedPublication-FaultFree-ThreeWriters-Transactions` (`Plain3`, `Docs = {1, 2}`,
`MaxWrites = 3`, zero faults, `SpReducedQuotientSpec`, `SymmetricQuotientView`) to
[gen-shared-publication-cfgs.ps1](../../tools/gen-shared-publication-cfgs.ps1) and regenerated
both config families (90 configs each). `SharedPublicationCheck-FaultFree-ThreeWriters-Transactions`
(8 workers, 12 GB heap) closed with 0 violations at 3,256,627 distinct states (13,420,781
generated), depth 171, in 15m 05s. Recorded results in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#fault-free-reductions-and-three-client-closure).

## Moved 2026-12-14 -- <a id="content-ingest"></a>M14 -- Content is ingested freely and named only by transactions

### <a id="content-ingest-model"></a><a id="m14-1"></a>M14-1 -- Model ingest and transactional naming in `SharedPublication.tla`. *(completed 2026-12-10)*

Modeled concurrent unexcluded staging (`StageStart`, `StageWrite`, `StageSync`, `StageCopy`,
`SweepStaging`) and transactional naming with durable quorum check and top-up (`PlanStagedTxn`,
`StageTopUp`, `StageQuorumDone`, `PlaceStaged`) in [SharedPublication.tla](spec/SharedPublication.tla),
with configurations, quorum-skip negative control (`Control-IngestWithoutDurableQuorum`), and
witnesses (`AClientStagesBesideExclusion`, `ATransactionTopsUpStagedContent`,
`ANamingOfSweptStagedContentIsRefused`, `ADamagedIngestIsNamed`/`Repaired`/`Scrubbed`).

### <a id="content-ingest-store"></a><a id="m14-2"></a>M14-2 -- `Store` ingests a stream outside exclusion and names staged content only in transactions. *(completed 2026-12-10)*

Implemented streaming ingest outside writer exclusion using `Vfs::copy_file` for secondary replicas
and quorum top-up, staged-content transaction naming, maintenance staging sweep, replay bridge
bindings and exported traces, and concurrent process test. `M14-3` and `M14-4` are archived above
([m14-3](#m14-3), [m14-4](#m14-4)).

## Moved 2026-12-16 -- <a id="client-misbehaviour"></a>M17 -- Clients that terminate or stall

### <a id="termination-at-every-point"></a><a id="m17-1"></a>M17-1 -- One client termination (`MaxTerminations = 1`) leaves the surviving client correct. *(completed 2026-12-14)*

Added `SIngestTerminate(p)` in [SharedPublication.tla](spec/SharedPublication.tla) (mirroring
`SIngestCrash` so mid-ingest termination releases in-memory `stagePhase`/`stageOwner` while
leaving staged replicas on disk for sweeping), 6 zero-variable termination-point witnesses
(`AClientTerminatesWhileWaiting`, `AHolderTerminatesBeforeBegin`,
`AHolderTerminatesBeforePrepare`, `AHolderTerminatesDuringSwaps`,
`AHolderTerminatesDuringCollection`, `AClientTerminatesMidIngestBesideExclusion`), and 4
one-termination milestone closures (`SymmetricQuotientView` on `Plain2`). Verified: 6/6 witnesses
violated (2-4 s), `ReaderBesideWriter` (138,575 distinct, 11 s), `TwoWriters-WithReader` (249,882,
22 s), `TwoWriters-Transactions` (618,843, 1m 17s), `TwoWriters-SingleDocIngest` (5,396,923,
11m 46s) all `PASS`.

### <a id="two-terminations-during-recovery"></a><a id="m17-2"></a>M17-2 -- Two client terminations (`MaxTerminations = 2`) leave the store recoverable and writable. *(completed 2026-12-14)*

Added `Witness_ARecovererTerminatesDuringRecoveryStep` and 4 two-termination milestone closures.
Verified: witness violated (2 s), `ReaderBesideWriter` (142,386 distinct, 14 s),
`TwoWriters-WithReader` (263,529, 33 s), `TwoWriters-Transactions` (665,140, 2m 03s),
`TwoWriters-SingleDocIngest` (6,121,632, 20m 06s) all `PASS`.

### <a id="stalled-client-policy"></a><a id="m17-3"></a>M17-3 -- Agree and record the stalled-client progress promise. *(completed 2026-12-14)*

Recorded [DESIGN-NOTES.md](DESIGN-NOTES.md#stalled-client-progress-promise) "A stalled client never
traps another client" and [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#stalled-client-progress): no
lock stealing; bounded non-blocking exit across writers (granted or withdrawn), readers (accepted
or rejected), and unexcluded staged ingest.

### <a id="stalled-client"></a><a id="m17-4"></a>M17-4 -- Check the stalled-client progress promise as a liveness property with negative control. *(completed 2026-12-14)*

Added `Quiet(Withdraw(p))`, `Quiet(GiveUp(p))`, `SpStallProgressStep(p)`, `SpStallFairSpec` (weak
fairness for `Procs \ {1}`), and client-audience liveness properties
`AWaitersRequestEndsDespiteStall`, `AReadCompletesDespiteStall`, and
`AnIngestCompletesDespiteStall` in [SharedPublication.tla](spec/SharedPublication.tla). Verified:
audience tags clean (28 checked, 0 problems), `Control-StalledClientWaiterCannotGiveUp` violated
`AWaitersRequestEndsDespiteStall` (3 s), `StalledClient-WritersAndRead` (632,132 distinct, 53 s)
and `StalledClient-Ingest` (3,515,532 distinct, 6m 55s) both `PASS`.

## Moved 2026-12-16 -- <a id="storage-faults"></a>M18 -- Storage faults, one and then two

### <a id="resumable-tlc-and-sampling"></a><a id="m18-1"></a>M18-1 -- Harden `run-tlc-resumable.ps1` and fix the profile sampling wrapper. *(completed 2026-12-14)*

Hardened [run-tlc-resumable.ps1](../../tools/run-tlc-resumable.ps1) with JSON recovery manifests,
incompatible-change refusal (exit 2), and `-Profile` provenance preservation across resumes;
updated [gen-split-next.ps1](../../tools/gen-split-next.ps1) (`ProfileSample` guarded by inlined
`CONSTRAINT` bodies, `ProfileView`, `SplitReducedQuotientSpec`) and
[tlc-profile-summary.ps1](../../tools/tlc-profile-summary.ps1) (strictly one sample per distinct
count, resumed-log completion matching, resume count). Added and passed end-to-end self-test
[check-run-tlc-resumable.ps1](../../tools/check-run-tlc-resumable.ps1).

### <a id="single-storage-fault"></a><a id="m18-2"></a>M18-2 -- One storage fault (`MaxStorageFaults = 1`, `MaxCrashes = 0`). *(completed 2026-12-15)*

Verified one-client baselines (`Transactions` 5,451, `SingleDocIngest` 10,333) and profiled
two-client closures (`SpReducedQuotientSpec`, `SymmetricQuotientView`):
[SharedPublicationCheck-SingleFault-TwoWriters-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-SingleFault-TwoWriters-Transactions.md)
(1,289,384 distinct, depth 128, `PASS`) and
[SharedPublicationCheck-SingleFault-TwoWriters-SingleDocIngest.md](../../tlc-results/profiles/SharedPublicationCheck-SingleFault-TwoWriters-SingleDocIngest.md)
(12,719,893 distinct, depth 120, 1h 59m, `PASS`). Recorded attribution in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#single-storage-fault-attribution).

### <a id="single-host-crash"></a><a id="m18-3"></a>M18-3 -- One host crash (`MaxCrashes = 1`, `MaxStorageFaults = 0`). *(completed 2026-12-15)*

Verified one-client baselines (`Transactions` 3,062, `SingleDocIngest` 7,993) and profiled
two-client closures:
[SharedPublicationCheck-SingleCrash-TwoWriters-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-SingleCrash-TwoWriters-Transactions.md)
(990,099 distinct, depth 129, 15m 55s, `PASS`) and
[SharedPublicationCheck-SingleCrash-TwoWriters-SingleDocIngest.md](../../tlc-results/profiles/SharedPublicationCheck-SingleCrash-TwoWriters-SingleDocIngest.md)
(9,315,003 distinct, depth 121, 1h 55m, `PASS`). Recorded attribution in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#single-host-crash-attribution).

### <a id="double-storage-fault-baselines"></a><a id="m18-4"></a>M18-4 -- Double-fault baselines and narrow two-client handover check (`MaxStorageFaults = 2`). *(completed 2026-12-15)*

Verified `DoubleFault-OneClient-Transactions` (5,880 distinct, 1.08x single-fault, 2 s),
`DoubleFault-OneClient-SingleDocIngest` (11,081, 1.07x single-fault, 3 s), and
`DoubleFault-TwoWriters-OneDoc` (132,712 distinct, depth 100, 28 s) -- all `PASS`.

### <a id="double-storage-fault"></a><a id="m18-5"></a>M18-5 -- Double-fault two-client transaction closure (`MaxStorageFaults = 2`). *(completed 2026-12-15)*

Profiled and closed
[SharedPublicationCheck-DoubleFault-TwoWriters-Transactions.md](../../tlc-results/profiles/SharedPublicationCheck-DoubleFault-TwoWriters-Transactions.md)
at 3,020,394 distinct states (2.34x single-fault, depth 128, 15m 10s, `PASS`) and recorded
attribution in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#double-storage-fault-attribution).

### <a id="double-storage-fault-ingest"></a><a id="m18-6"></a>M18-6 -- Double-fault two-client staged-ingest closure (`MaxStorageFaults = 2`). *(completed 2026-12-15)*

Profiled and closed
[SharedPublicationCheck-DoubleFault-TwoWriters-SingleDocIngest.md](../../tlc-results/profiles/SharedPublicationCheck-DoubleFault-TwoWriters-SingleDocIngest.md)
at 27,678,148 distinct states (2.18x single-fault, depth 120, 1h 57m, `-ProfileInstruments sampling`,
104 unique samples at K=250,000, `PASS`).

### <a id="profiled-transaction-closures"></a><a id="m18-7"></a>M18-7 -- Retire legacy unbudgeted transaction reruns. *(completed 2026-12-15)*

Recorded [DESIGN-NOTES.md](DESIGN-NOTES.md#unbudgeted-transaction-closures-retired): `RecordTxn`
was retired in `M14-4` and `HealthyTransactions` is superseded by M18-2 through M18-6; pre-M14
summaries remain committed as historical baselines.

## Moved 2026-12-16 -- <a id="fault-state-reduction"></a>M19 -- Attribute and reduce the publication composition's fault states

### <a id="publication-state-attribution"></a><a id="m19-1"></a>M19-1 -- Attribute the fault-regime model's size from M18's profiles. *(completed 2026-12-15)*

Analyzed all 377 samples and 4 coverage summaries across M18, recorded the four-dimension
attribution in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#fault-regime-state-attribution), and
queued the two engineer-selected staging-reduction candidates as M19-2 and M19-3.

### <a id="publication-interleaving-reduction"></a><a id="m19-2"></a>M19-2 -- Canonical replica order for `StageCopy` and `StageTopUp` in `SpReducedNext`. *(completed 2026-12-15)*

Added `NonCanonicalStageReplicaStep` to `SpReducedNext` in
[SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla) (and mirrored in
[gen-split-next.ps1](../../tools/gen-split-next.ps1)), keeping unreduced `SpNext` unchanged.
Verified: 14/14 staged-ingest item-tier checks passed, `check-quotient-obligations.ps1` passed,
`FaultFree-TwoWriters-SingleDocIngest` dropped 1,766,552 -> 1,296,855 (-26.6%, 4m 19s), and
`SingleFault-TwoWriters-SingleDocIngest` dropped 12,719,893 -> 9,394,563 (-26.1%, 31m 31s).

### <a id="commute-nonholder-staging"></a><a id="m19-3"></a>M19-3 -- Order non-holder staging steps before holder document transitions in `SpWaitingProcessLocal`. *(completed 2026-12-15)*

Extended `SpWaitingProcessLocal` in [SharedPublicationCheck.tla](spec/SharedPublicationCheck.tla)
with `SpWaitingProcessStagingCore` (`StageWrite`, `StageSync`, undamaged `StageCopy`), made
`SpHolderDocumentTransition` explicitly disjoint from `SpWaitingProcessLocal`, and discharged the
`"staging"` obligation in [SecondProcessCommutation.tla](spec/SecondProcessCommutation.tla) /
[check-second-process-commutation.ps1](../../tools/check-second-process-commutation.ps1). Verified:
commutation gate passed, 14/14 staged-ingest item-tier checks passed,
`check-quotient-obligations.ps1` passed, and `SingleFault-TwoWriters-SingleDocIngest` dropped to
9,386,247 distinct / 32,347,977 generated (-48.3% generated cumulative, 29m 44s).

## Moved 2026-12-17 -- <a id="rollback-failure-fenced"></a>M20 -- A double-faulted store recovers, and says what went wrong

The durable marker distinguishes a double fault from ordinary recovery-required state. The store
and both formal models stop transactional work while it is absent; maintenance can continue, and
only a successful recovery recreates it. The decisions and rationale are in
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-double-fault-stops-transactional-work) and
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#double-faults).

### <a id="double-fault-policy-agreed"></a><a id="m20-1"></a>M20-1 -- The double-fault decision's open points are agreed. *(completed 2026-12-16)*

Transactional paths do not attempt automatic recovery: they return `DoubleFaulted` after checking
for the marker under exclusion. A recovery-unit I/O failure ends that instance and refuses further
work; a newly opened instance may retry `recover` from durable state. A query that can proceed
without exclusion need not be blocked.

### <a id="double-fault-recovery-modeled"></a><a id="m20-2"></a>M20-2 -- The models recover from a double fault. *(completed 2026-12-16)*

Added a durable `healthyMarker` independent of each instance's `"halted"` state; only a completed
recovery recreates it. Other instances can do maintenance, and a failed instance can reopen while
the marker is absent. Recovery, repair and scrub are enabled under that contract; no transactional
action is enabled until recovery completes. Added recovery, reopening, repair, scrub and successful
write witnesses plus a transactional negative control; fixed repair and scrub node-durability guards.
Publication item tier: 94/94 passed; focused coordination checks and four double-fault probes passed.

### <a id="double-fault-recorded"></a><a id="m20-3"></a>M20-3 -- Store says what went wrong and every entry point has its contract. *(completed 2026-12-16)*

Added the append-only `.double-faults` JSON-lines diagnostic log and public `DoubleFaultRecord`,
`Store::double_faults()`, `DiagnosticView::double_faults()` and `DOUBLE_FAULT_LOG_NAME`. Rollback
failure logs the rollback error and prior error; recovery-unit failure logs the recovery error.
Marker deletion precedes the best-effort log write. Classified transactional and maintenance entry
points, with repair and scrub allowed while the marker is absent but still refused for ordinary
unresolved work and stopped instances. Full `cargo test -p canopy`, Clippy and formatting passed.

### <a id="double-fault-recovery-replayed"></a><a id="m20-4"></a>M20-4 -- Recovery from a double fault is replayed against the model. *(completed 2026-12-16)*

Bound recovery and reopening in both replay bridges. Exported distinct failed-prepare traces for an
unreadable journal and a failed staging sweep; each follows another instance through rollback and
marker recreation. A completed recovery unit releases exclusion while preserving recovery intent
for the next request. Full `cargo test -p canopy` passed (945 library tests plus integration and
doc tests); Clippy and formatting passed, as did 27 focused model checks.

### <a id="double-fault-recovery-rechecked"></a><a id="m20-5"></a>M20-5 -- Probes and fault configurations take recovery from a double fault. *(completed 2026-12-17)*

Added six coordination and seven publication mutants; all 13 were caught. Added marker, reopening,
maintenance-enablement and recovery-unit isolation checks to the budgeted double-fault configs.
Both one-client baselines and the narrow two-writer handover passed. Two-writer transactions passed
at 10,095,900 distinct states (depth 165, 27m 35s); staged ingest passed at 85,963,004 distinct
states (depth 154, 5h 36m for the resumed run). The first ingest attempt exhausted Z-drive space;
its completed checkpoint was resumed on C. The generated configurations were verified to match.

## <a id="model-first-conformance-scope"></a>Scope correction 2026-12-20 -- Model-first branch and conformance delivery

The M11 completion entries describe historical exporter and Rust replay-harness work. They do not
assert that those deliverables are present in the model-first branch `mikegrier/tla-model-first`.
That branch contains the exporter and corpus manifest, not `tests/traces/` or
`src/tests/conformance/`. The implementation branch `mikegrier/coord` contains the historical
corpus and harness. The separate implementation stream must bring them forward and prove current
model-to-code conformance; it is queued as [M21-1](CHECKLIST.md#model-to-code-conformance). This
correction qualifies the historical claims without rewriting them.

## Moved 2026-12-20 -- <a id="publication-review-fixes"></a>M20R -- Publication model and tooling review fixes

Fixes from the 2026-12-20 review of the model-first branch. The decisions are recorded in
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-recovery-step-chooses-from-durable-state) (the retired control
and the hosted tiers) and [DESIGN-NOTES.md](DESIGN-NOTES.md#storage-faults-are-budgeted) (a failed
rollback collection detaches).

### <a id="retire-obsolete-recovery-control"></a><a id="m20r-1"></a>M20R-1 -- The obsolete recovery-leaves-the-documents configurations are removed. *(completed 2026-12-20)*

The raw and checked `Control-RecoveryLeavesTheDocumentsRecordUnit` configurations were no longer
generated, named removed constants and a removed witness, and the checked one was milestone-tier,
so the default sweep would have failed TLC with exit 151. Both are deleted, the spec header no
longer lists the retired `PubControl` value, and T27 and the durable-step decision describe the
control as retired. Regenerating both families recreates neither; the current empty-root control
`Control-RecoveryContinuesAfterEmpty` comes out as required.

### <a id="hosted-publication-sweep-tiers"></a><a id="m20r-2"></a>M20R-2 -- Publication closures beyond hosted capacity are evidence. *(completed 2026-12-20)*

The generator tags 23 checked publication closures as `Tier: evidence`: the two- and three-writer
transaction, ingest, termination, fault and crash closures, `HealthyTransactions`, the
three-dimension baselines and `ReportedRepair` among them. Eleven short closures, `Scrub`
included, stay milestone. The hosted sweep selects 109 checked publication configurations; the
110 it selected before `ReportedRepair` moved all passed locally. The workflow header names the
on-demand path.

### <a id="rollback-collection-halt-detaches"></a><a id="m20r-3"></a>M20R-3 -- A failed rollback collection detaches its halted handle. *(completed 2026-12-20)*

`RbCollFails` now turns the holder's attachment off, as the other halting failures do, so a halted
instance can neither keep staging content nor jump from attached to waiting for the gate when it
reopens. `AttachmentMatchesTheProcess` requires a halted process to be detached, and the new
`HaltedInstancesDoNotStage` checks that staging is disabled; both are in the budgeted double-fault
configurations. Two new mutants that restore the old frame are caught, all 13 publication probes
are caught, and Apalache typechecks the chain.

### <a id="deterministic-profile-sampling"></a><a id="m20r-4"></a>M20R-4 -- The resumable profile sampling check is deterministic. *(completed 2026-12-20)*

The sampling part of `check-run-tlc-resumable.ps1` runs one worker, which observes every exact
multiple of the sampling interval; it produced 14 samples. The overlapping-checkpoint part still
runs two workers. The TLA+ sweep workflow now runs this check.

### <a id="profile-finish-duration"></a><a id="m20r-5"></a>M20R-5 -- Profile summaries keep multiword completion durations. *(completed 2026-12-20)*

`tlc-profile-summary.ps1` captures durations such as `01min 58s` and `06h 15min`. The new
`check-tlc-profile-summary.ps1` covers seconds, minutes, hours, the latest of several completions
and an incomplete log, and the workflow runs it. Committed summaries were not regenerated.

## Moved 2026-12-20 -- <a id="full-sweep-findings"></a>M20S -- Full local sweep findings

The first full local run of the sweep workflow's steps, at `bf9c1ca` with TLC 2026.12.16 (rev
`7c00e6c`, re-pinned the same day), took 89 minutes at six configurations at a time. The
timeline, export, profile and quotient gates passed, all 189 probes came out as recorded (175
caught, 14 recorded equivalents), and every spec passed except the two findings below.

### <a id="holds-end-fairness-marker-frame"></a><a id="m20s-1"></a>M20S-1 -- The `HoldsEnd` liveness configurations take each fair step as `Next` takes it. *(completed 2026-12-20)*

All 12 `HoldsEnd` configurations failed with a TLC error: the actions under `FairRelease`,
`FairOwnSteps`, `FairLeases` and `FairNotify` left `healthyMarker'` unconstrained, while `Next`
sets it through `MarkerFrame`. The defect came in with the durable marker
([M20-2](#double-fault-recovery-modeled)); the previous TLC build fails the same way. Each fair
action is now `AsTaken(A) == A /\ MarkerFrame`, which leaves `ENABLED` unchanged because the frame
is always satisfiable. All 16 configurations that reach the fairness definitions -- the 12, and
four `WithoutOwnSteps` controls -- come out as their headers require.

### <a id="quotient-soundness-pairs-evidence"></a><a id="m20s-2"></a>M20S-2 -- The four larger `QuotientSoundness` pairs are evidence. *(completed 2026-12-20)*

The two-writer, repair, scrub and reported-repair pairs had never completed. In this run each was
stopped after 37 minutes at five workers with 0.7 to 2.9 million distinct states and its queue
still growing. They are tagged evidence through `gen-quotient-soundness.ps1`; the quotient gates
select only item-tier pairs and are unaffected. Measuring their closures waits on approval as
[G-4](CHECKLIST.md#quotient-soundness-pair-closures).

### <a id="coordination-state-count-attribution"></a><a id="m20s-3"></a>M20S-3 -- Coordination's state-count changes are attributed to recorded decisions. *(completed 2026-12-20)*

38 Coordination configurations differed from the local record. Re-run on `main` (`65c6dae`) with
the same TLC, all but one matched the record exactly, so the differences are this branch's; the
exception, `NoDeadlock-CumulativeLayerPairBody`, differs from `main` by under 1%. Ten
representative configurations measured at each intermediate commit of the implementation branch
attribute the changes, and the full set falls into four groups by `main`'s `Escapes` and `Txn`:

| `main` setting | branch / main | cause |
|---|---|---|
| `Escapes = FALSE`, `Txn = TRUE` | 0.99 to 1.02 | neither change applies |
| `Escapes = TRUE`, `Txn = TRUE` | 0.33 to 0.59 | eligibility removed |
| `Escapes = FALSE`, `Txn = FALSE` | 6.04 | every write is a transaction |
| `Escapes = TRUE`, `Txn = FALSE` | 0.28 to 3.02 | both, netted by how many writes |

- **Writer-request eligibility removed** (`af7b09a`; [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#writer-request-outcomes)):
  2.4x to 4.4x fewer states wherever `Escapes` allowed `Disqualify`. `RegistryThreeProcs`, which
  makes no writes, shows it alone: 161,009 to 45,277.
- **Every write is a transaction**
  ([DESIGN-NOTES.md](DESIGN-NOTES.md#content-ingested-freely-named-by-transactions)): the
  configurations that ran with `Txn = FALSE` now model begin, ingest, prepare, the swaps, end and
  the sweep; `ThreeProcs` grew 7.8x from the commit before the change.
- **Refinement to the code** (`a67cd8e`) and **stateless recovery** (`87991e8`, `51f4610`): 7% to
  16% more states each in configurations with recovery or transactions.
- **A failed prepare rolls back or commits** ([DESIGN-NOTES.md](DESIGN-NOTES.md#a-double-fault-stops-transactional-work)):
  the begun-and-fenced outcome is now reached only through a double fault, 4% to 14% fewer
  states in transactional configurations without a double-fault control.
- **Terminations renamed** (`e0c0fa8`): no change, as a rename should make.

No change is unexplained. The sweep also reported four item-tier configurations over the 60-second
threshold (68 to 126 seconds), measured beside six other runs, including the four stopped pairs;
none is retagged on that measurement, and the next sweep's slow report decides.

## Moved 2026-12-21 -- <a id="post-sweep-review-fixes"></a>M20T -- Model review fixes after the full sweep

Fixes from the 2026-12-20 review of everything that would merge into `main`, made after the full
local sweep. Afterwards the complete quotient-obligations gate, all 110 hosted-tier
`SharedPublicationCheck` configurations, every `ClientComposition` configuration and all 195
probes across six corpora pass.

### <a id="quotient-view-named-damage"></a><a id="m20t-1"></a>M20T-1 -- The quotient view ranks only named damaged versions. *(completed 2026-12-21)*

`RankedDocuments` ranked every version in `blobDamage`, but `VersionRank` is injective only on
named versions, and collection leaves `blobDamage` as it is. Damage recorded on a collected
version could therefore share a view with damage on the live one, and TLC could merge the two and
hide a repair, a scrub step or a `NamedContentHasAHealthyReplica` violation. The view now ranks
`blobDamage \cap NamedVersions`. The newly forgotten distinction -- damage on a version nothing
names -- is checked by a `garbageDamage` perturbation in
[QuotientSoundness.tla](spec/QuotientSoundness.tla) and registered with the irrelevance gate,
whose `StateFacts` and `StepFacts` now also carry `NamedContentHasAHealthyReplica` and
`PreparedIngestHasDurableQuorumStep`. The new milestone-tier pair
`QuotientSoundness-DamagedIngest` (two staged writes, one damaged copy, one pointer replica, no
faults; 2 minutes 23 seconds at 16 workers) passes, and with the old view it reports `SameView`
violated within 12 seconds, so it reaches damage on a collected version. The item-tier pairs,
the irrelevance gate and 34 damage, repair, scrub, backlog and ingest configurations pass.

### <a id="client-composition-liveness"></a><a id="m20t-2"></a>M20T-2 -- The fair client composition checks liveness under Ring's fairness. *(completed 2026-12-21)*

`ClientComposition-Fair.cfg` checked only the safety property `ClientRefined`, so the fairness of
`CompositionFairSpec` was never evaluated, and its `WF` on `TakeCompletions` left the client
variables unconstrained. It now checks `RunningRequestsFinish`, `ReadyCompletionsAreDelivered`
and `RequiredRecoveryIsServed`. The first run found a real gap: a ready completion went
undelivered because the consumer may wait between takes, so `TakeCompletions` is only
intermittently enabled and weak fairness does not force it. The composition now assumes Ring's own
completion fairness (`Ring!FairSpec`) -- strong fairness on taking a completion and weak fairness
on waking a waiting consumer -- with each step framed by the client variables. Five new mutants
each drop or weaken one fairness condition and are caught.

### <a id="halt-loses-backlog"></a><a id="m20t-3"></a>M20T-3 -- A halted instance loses the in-memory repair backlog. *(completed 2026-12-21)*

`BacklogLost` named a failed recovery unit's `detached` step but not a halt, which every other
check of an ending instance had been updated to include. Any halt now loses the backlog. The new
witness `Witness_AHaltLosesTheBacklog` comes out violated in the raw and checked families, and is
unreachable without the fix. `ReportedRepair` falls from 5,043,057 to 4,382,668 distinct states,
from this change and [M20T-1](#quotient-view-named-damage).

### <a id="halt-clears-staging-in-flight"></a><a id="m20t-4"></a>M20T-4 -- A double fault that ends its instance ends its staging handle. *(completed 2026-12-21)*

`SpDoubleFault` kept the ending instance's `stagePhase`, `stageReplica` and `stageCopyDamaged`,
so a reopened instance could continue the halted one's half-finished staging. An ending double
fault -- a halt, or a failed recovery unit that detaches -- now applies `StagingHandleEnds`, which
`SIngestTerminate` shares; a double fault that continues keeps the handle. `HaltedInstancesDoNotStage`
now also requires a halted instance's staging to be idle, and a mutant that keeps the in-flight
staging is caught. The ingest configurations with storage faults grow 11 to 15%
(`ContentIngest` 106,378 to 120,362); with only this change reverted `ContentIngest` reaches
exactly 106,378 again.

`SharedPublicationCheck-Witness-FaultFreeEachWriterPublishes` was reported over the item-tier
threshold by a second sweep (74 seconds after 68), as [M20S](#full-sweep-findings) said the next
sweep would decide, and is now tagged milestone.

## Moved 2026-12-21 -- <a id="pr19-profile-provenance"></a>M20U -- PR 19 profile provenance

### <a id="profile-requested-model"></a><a id="m20u-1"></a>M20U-1 -- Both profile runners split the requested publication model. *(completed 2026-12-21)*

Both runners pass `SharedPublication.tla` beside the requested spec to the splitter. An alternate
model's copied raw file and split actions are verified for ordinary and resumable profiling.

### <a id="profile-run-stamp"></a><a id="m20u-2"></a>M20U-2 -- Profile stamps are bound to the log's run identifier. *(completed 2026-12-21)*

Each fresh run records a distinct identifier, and resumable checkpoints retain it. The summarizer
ignores and reports stamps without a matching identifier, including stamps from an earlier profile
or unmarked historical logs. The ordinary timed runner copies output incrementally so a live log
can be summarized, and the checkpoint regression confirms that a resume retains the same run.

## Moved 2026-12-23 -- Checksummed store logs

### <a id="g-5"></a>G-5 -- Migrated all three logs to Acadia's checksummed record log. *(completed 2026-12-23 19:45:13 -05:00)*

The commit log, publication record and directory-sync debt now use Acadia's record framing,
append, sync, torn-tail repair and clear. Directory intents are JSON arrays: one record holds all
paths from one append. Genesis v7 fences older readers; v5 and v6 remain migratable. The marker
advances before conversion, and a v7 open resumes any legacy conversion left by an interrupted
migration. Complete legacy lines are preserved; a legacy final partial line is discarded.

Acadia gained shared name-durability and lazy attachment so Canopy retains its one-fsync append
and once-per-open parent-sync behavior. The migration stages a sibling, syncs it, renames it
atomically over the old file and syncs the parent. Tests cover non-empty v6 logs, grouped debt,
interrupted conversion, current-marker resume and checksummed corruption. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#checksummed-record-logs-use-a-format-barrier).

Verify: `cargo test -p canopy`; `cargo test -p acadia --all-features -- record_log` with
`ACADIA_REQUIRE_TLC=1`.

## Moved 2026-12-23 -- G-6 publication reconciliation

### <a id="g-61"></a>G-6.1 -- Reconciled publication behavior: retain unlogged publication on this branch. *(completed 2026-12-23 20:19:00 -05:00)*

The engineer chose to retain the current unlogged `write_document_replicated` implementation
and reconcile the design and models to it. The implementation still writes and settles
`.publication`; genesis v7 is current, and v5/v6 are migratable. The earlier archive records
retirement and format 10, but does not describe this branch; that history is unchanged. The
current decision in [DESIGN-NOTES.md](DESIGN-NOTES.md#g6-retains-unlogged-publication) and its
rationale in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#g6-publication-choice) record the choice.
The current publication tests pass and remain the baseline for the separate G-6 composition.

## Moved 2026-12-23 -- G-6 durability composition

### <a id="g-62"></a>G-6.2 -- Built a separate Canopy composition over three Acadia record-log instances. *(completed 2026-12-23 20:36:52 -05:00)*

[CanopyDurability.tla](spec/CanopyDurability.tla) instances Acadia's [RecordLog.tla](../acadia/spec/RecordLog.tla)
for commit, directory debt and publication with separate paths and state. It models writer
exclusion, begin/prepare/end, publication-before-pointer movement, debt and publication recovery
before commit recovery, and a crash that chooses each log's permitted outcome. The standalone
Acadia log gained a path constant and an explicit sync-existing action; its existing configurations
remain parameterized to their original path. The TLC tools now resolve repository-local sibling
modules for execution, changed-selection impact and probes without copying contracts.
The existing PointerPublication and SharedPublication models remain unchanged baselines.

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/canopy/spec/CanopyDurability.tla -FailFast`;
`pwsh tools/check-run-tlc-all.ps1`.

## Moved 2026-12-23 -- G-6 controls and merge decision

### <a id="g-63"></a>G-6.3 -- Added G-6 controls and witnesses and recorded the decision to keep the baselines separate. *(completed 2026-12-23 20:47:19 -05:00)*

The controls reject an acknowledged commit record with no sync, accepting an indeterminate
publication tail as complete, and moving either a publication or commit pointer before its sync.
Witnesses reach publication, commit and debt recovery, a torn publication tail, a grouped
directory intent and recovery with all three logs pending. The current-branch composition stays
separate from the transaction-only PointerPublication and SharedPublication baselines; their
deterministic crash semantics are not Acadia's. The merge decision is recorded in
[DESIGN-NOTES.md](DESIGN-NOTES.md#g6-durability-composition-keeps-its-baselines).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/canopy/spec/CanopyDurability.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/canopy/spec/PointerPublication.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/canopy/spec/SharedPublicationCheck.tla -Filter '*Witness-ADirectoryIntent*,*Witness-DirectoryDebtUnit*' -FailFast`.

### <a id="g-6"></a>G-6 -- Rationalized Canopy durability against Acadia and kept the transaction-only baselines separate. *(completed 2026-12-23 20:47:19 -05:00)*

The current-branch publication choice is recorded in [G-6.1](#g-61), the separate Acadia-backed
composition in [G-6.2](#g-62), and its controls and merge decision in [G-6.3](#g-63).

## Moved 2026-12-23 -- Crash recovery under selectable MemFs outcomes

### <a id="g-7"></a>G-7 -- Ran crash sweeps under loss and retention and exhausted small record-log recovery outcomes. *(completed 2026-12-23)*

[crash_boundaries.rs](tests/crash_boundaries.rs) sweeps append, rename, removal and fsync faults
over live state and under both loss and retention. Each of commit, publication and directory
debt gets an exhaustive fixture for a small unsynced tail, including every prefix and
zero-filled tail. A separate prepare-frame fixture checks every outcome: only the complete
frame rolls forward; every torn or zero-filled alternative rolls back. The design is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#crash-recovery-checks-retained-and-lost-state).
