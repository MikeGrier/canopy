# DESIGN NOTES -- acadia

Crate-local design notes for the filesystem seam (D55/D56). The shared decision register lives
in `DESIGN-NOTES.md` at the root of the originating repository (not imported here); this file
elaborates the decisions that land in this crate rather than re-deciding them. Names such
as `canopy` and `canopy-core` are crates in that repository.

## D300 -- Anchored Artifact Reads

[read_root](src/read_root.rs) adds `ReadRoot` and its OS implementation `OsReadRoot`
alongside the existing path-oriented `Vfs`. This separate capability is necessary:
whole-file `Vfs::read` cannot bound allocation or bind a series of descendant opens to
one root handle. Existing storage operations retain their specified semantics.
The contract is `DESIGN-NOTES-INSTALLED-BODIES.md`; rationale is `DESIGN-RATIONALE.md`
(`bov-2-verification-mechanisms`). Both are in the originating repository, not imported here.

Every component is opened relative to a held directory handle with no-follow semantics.
Metadata checks use that opened handle, never a preceding path lookup. All symlinks and
Windows reparse points are refused, including those in the absolute root's ancestry.
Only regular files are returned; Unix uses nonblocking open to reject FIFOs without
waiting for a writer. `cap-std` and `cap-fs-ext` implement the handle-relative/no-follow
primitives selected to satisfy this contract on Windows and Unix. Windows may reject
directory renames while handles are held; Unix may permit them, but reads stay anchored.
File content may still change during reading: consumers must hash and retain exact bytes.

The artifact verifier depends only on readers, not on this crate. Its integration test
uses this capability through a closure adapter. Real Windows junction and Linux symlink,
FIFO, hard-link, and replacement tests cover the OS behavior; no metadata-then-open
fallback or platform-specific loss of protection is permitted.

## D107 elaboration -- the fault-injection rule model

> **SUPERSEDED in part, 2026-11-17, by "Fourth review fixes: markers, plan names, recovery order,
> foreign roots and MemFs locks" below.** Selecting a rule runs every matcher, predicates
> included, with nothing locked; only the chosen rule's call count is taken under the lock. The
> rest of this section stands.

[D107](../../DESIGN-NOTES.md) fixes what `acadia` guarantees every consumer for injecting and
observing storage faults. This section is the mechanism: how a rule is written and how a call is
evaluated against it. The implementation is [src/fault.rs](src/fault.rs); the conformance suite
that holds it to this model is [src/tests.rs](src/tests.rs).

### A rule has four independent parts

A rule is a product of four choices, each of which can vary without disturbing the others:

| Part | Question it answers |
|---|---|
| `FaultOp` | which `Vfs` operation is intercepted |
| matcher | which **paths** that operation must be acting on |
| gate + `When` | **whether this call** is elected |
| effect | what happens to the elected call |

Keeping these orthogonal is the whole design. The three decorators D107 retires each fused two
or more of them into hand-written control flow -- a matching rule welded to an armed flag welded
to the failure -- which is why none of them could be reused by the next consumer that needed a
variation on one part.

### Evaluation order, and why it is this order

A rule **applies** to a call when three things hold together: its `FaultOp` is the operation
being performed, its **gate is open**, and its matcher accepts the path. Rules are considered
**in insertion order** and the **first applicable** rule decides the call; later rules are not
consulted for it, so a single rule with a `When` schedule expresses a per-path sequence rather
than needing several rules that would race for the same call.

The schedule is then counted over the calls the rule **applied to** -- not over all filesystem
traffic, and not over calls the op and matcher accepted while the gate was shut. That last part
is the load-bearing one, and it is why the gate is evaluated *with* the match rather than after
it: a closed gate that still counted matches would let setup traffic silently consume a
`When::Once` budget, and the rule would then never fire after the gate opened. Because a closed
rule consumes nothing, "open the gate, then fail exactly once" fails the first matching call
*after* opening, which is the composition the gate exists to provide.

A closed rule likewise **claims** nothing: it does not decide the call, so a later rule matching
the same path still gets its turn. A gate therefore reads as "this rule is not live yet" rather
than as "this rule swallows the call and does nothing", which is the reading that would make a
policy's behaviour depend on the order in which unrelated rules were added.

### Path matching

Paths are compared after **normalization** to their named components under the single implicit
root: a prefix, a root, and `.` are dropped, and `..` pops. Matching therefore never depends on
how a caller spelled an equivalent path.

The matcher vocabulary is exact-equality (the default), file name, file-name prefix,
contains-a-named-component, and a caller-supplied predicate. The first four are declarative and
readable as data, which is the property that makes a policy inspectable; the predicate is the
deliberate escape hatch, and its existence is an admission that the vocabulary will not be
complete. A predicate that could be spelled with one of the first four should be, because a
predicate is opaque to anything that wants to reason about the policy.

**The prefix variant marks a layer boundary, and it is worth knowing why it is spelled this
way.** It exists because a store writes a document through a staging temp, `<document>.tmp.<nonce>`,
so a rule naming the bare document never matches the write. The tempting fix -- a matcher that
takes a document and knows how to find its staged path -- would drag the temp-name convention
down into this crate, where it does not belong: `acadia` sees paths, not documents. "Final
component starts with this string" needs no knowledge of any consumer's layout, so it is the
spelling this layer can own honestly. A consumer that wants a document-aware matcher builds one
on top, in the crate that owns the convention.

A `FaultOp::Rename` rule matches on the operation's **source** path. Renames are how the store
publishes an atomic result, so the interesting fault is "the publish failed", which is named by
where the bytes are coming from.

### Effects, and the one that does not fail

`Fail`, `ShortWrite`, and `Corrupt` change the outcome of the operation. Faults apply only where
they are meaningful -- a `Corrupt` on a write, or a `ShortWrite` on a read, passes through
unchanged -- because the alternative is a rule that silently does nothing for a reason the
author cannot see.

An **observing** rule is different in kind: it leaves the operation's outcome alone and instead
records the call and/or runs a caller-supplied action *while the operation is in flight*. The
store is mid-operation when that action runs, so the action may re-enter the store. This is the
point (it is how a test provokes an interleaving that is otherwise unreachable) and it is also
the hazard, so it is stated in both places rather than left to be discovered.

Re-entrancy is what forces the shape of the interception: selecting a rule takes the policy's
lock, and an action that re-enters this same decorator selects again, so running the action
under that lock would self-deadlock on the first re-entrant call -- the exact case the facility
exists to support. Selection and observation are therefore separate steps, and the action runs
only after the rule state is unlocked. An observing rule also reports **no fault** to the
operation, which is how "observe and proceed unchanged" avoids needing a distinct arm in each
of the `Vfs` methods.

### Determinism is a property of the whole model

There is no runtime randomness anywhere in this crate's fault injection (D56, and the repository
rule that unit tests are reproducible). Every rule is declared up front, insertion order is
stable, the schedule is a counter, and a gate is opened by the test itself -- control the test
already has. A fault-injecting test that fails is reporting a real defect, never a sampled one.

## Standing rule -- a bespoke `Vfs` decorator means this crate is missing something

**If you need a storage fault this surface cannot express, file it against `acadia`. Do not
write your own `Vfs` decorator in your crate.**

This is not a style preference; it is what [D107](../../DESIGN-NOTES.md) was written to settle.
Three consumer crates each independently hand-wrote a decorator -- `StagedRenameFaultVfs` in
`canopy`, `EngineStateWriteFaultVfs` and `ReadHookVfs` in `canopy-core` -- and every one of them spent
most of its length delegating thirteen `Vfs` methods verbatim in order to change the behaviour of
exactly one. Each also re-invented a path-matching rule, and each matched paths in a slightly
different way. That cost was paid three times for one missing capability, and none of the three
could be reused by the next consumer that needed a variation.

When you hit the wall, the response is a request against this crate, because a gap here is a gap
for *every* consumer:

- the fault you need is not in the vocabulary -> extend [`Fault`](src/fault.rs);
- you cannot name the paths you mean -> extend `PathMatcher` (and reach for
  `PathMatcher::predicate` in the meantime -- it is a first-class part of the surface, not a
  workaround);
- you need the fault to start at a moment you choose -> that is `FaultGate`;
- you need to watch, or to act inside, an operation -> that is `Fault::Observe`.

**The one legitimate exception** is a fault that is genuinely about *your own crate's types*
rather than about storage -- a failing `Engine`, a codec that returns malformed bytes, a clock
that jumps. Those are not `Vfs` concerns and no `Vfs`-level facility can reach them; they belong
in the consumer, beside the type they are faulting. The test is simple: if the thing you want to
break is a *filesystem operation*, it belongs here.

A decorator that reappears in a consumer crate should be read as a bug report against this file.

## Review fixes, 2026-11-09 (`RF-8`..`RF-10`)

> **SUPERSEDED in part, 2026-11-09, by "Third review fixes, 2026-11-09" below.** How a
> renamed directory carries its durable contents is restated there: the contents are captured
> at the rename, so they no longer depend on the order the old and new parents are synced in.

- **`flock` contention is `EWOULDBLOCK` and nothing else.** `EACCES` comes from the open
  that precedes the lock, so it is reported as `PermissionDenied` rather than `Locked`: a
  misconfigured root must not look like a busy one.
- **Windows directory fsync is attempted, not skipped.** The directory is opened with
  `FILE_FLAG_BACKUP_SEMANTICS` and write access and flushed with `FlushFileBuffers`, and any
  failure is reported. Win32 does not document what that flush persists, so this is the
  strongest request available rather than a proven guarantee. `OsFs` supports Unix and
  Windows only; any other target fails to compile.
- **`MemFs` models a directory's own name separately from its entries.** Fsyncing a
  directory makes its entries durable, not its name in its parent; a directory whose name
  was never synced is lost on `simulate_crash` with everything in it. The implicit root
  cannot be fsynced, so its direct entries count as named. A renamed directory carries its
  durable contents to its new name when that name is synced, as its inode would.

## Third review fixes, 2026-11-09 (`RV3-4`)

- **A renamed directory's durable contents are captured at the rename.** `MemFs` tracks
  directories by path, not identity, so the rename records the durable subtree the directory
  is leaving behind (or the one it already carried, if it was renamed before). That snapshot
  becomes durable at the new name when the new parent is synced -- replacing an empty
  directory the rename overwrote -- or earlier, as the base a sync at or beneath the new name
  builds on. Syncing the old parent first therefore cannot lose it.
- **A known leniency.** If something at or beneath the new name is synced before the new
  parent is, the carried contents are placed in the durable tree at that moment; if the
  rename replaced an existing empty directory, a crash before the parent sync then shows the
  carried contents at the destination rather than the empty directory. A test that depends on
  that ordering cannot rely on `MemFs` to catch it.
- **What a renamed directory carries is dropped only by an operation that succeeded.** A
  refused `remove_dir` or `remove_dir_all` keeps it, and a sync whose destination cannot be
  created leaves it carried rather than losing it.

## Fourth review fixes, 2026-11-09 (`RV4-6`)

- **A path whose directory was replaced starts from empty.** `MemFs` records a path as
  replaced when its directory is removed or renamed away (and a rename's destination too);
  the next sync naming it begins the durable directory there from empty instead of inheriting
  its predecessor's entries, before any carried snapshot is placed over it.
- **A directory moved out of a renamed one takes its contents with it.** Its durable contents
  exist only inside the renamed ancestor's carried snapshot, so the rename extracts them from
  there, and the ancestor's snapshot no longer holds them.

## Fifth review fixes, 2026-11-09 (`RV5-5`, `RV5-7`)

> **SUPERSEDED in part, 2026-11-09, by "Sixth review fixes" (`RV6-5`, `RV6-6`).** Reclamation
> no longer runs as a whole-filesystem walk after a sync that drops an entry; data is released
> by reference count, and the trigger described in the second bullet missed entries discarded
> by `refresh` and `materialize`.

- **A carried snapshot does not reach past a replacement.** Extracting a directory from a
  renamed ancestor's snapshot is refused if any path between the ancestor and the directory
  was replaced since: the directory there now is new, and the snapshot's copy is its
  predecessor's.
- **Unreachable file data is reclaimed.** After a directory sync that drops or replaces an
  entry, and after `simulate_crash`, live bytes not named by the live tree and durable bytes
  named by neither tree nor any carried snapshot are dropped, so memory follows the current
  filesystem rather than its history.

## Sixth review fixes, 2026-11-09 (`RV6-4`..`RV6-6`)

- **A rename destination's history goes with it.** Renaming a directory over an (empty)
  directory discards every carried snapshot at or beneath the destination, and every
  `replaced` mark strictly beneath it, before the source's own state is installed -- even when
  the source carries nothing. Otherwise a sync would materialize the replaced directory's
  snapshot and a crash would resurrect its files inside the replacement.
- **File data is reference counted.** `Inner::refs` counts, per inode, its entries in the live
  tree, the durable tree and the carried snapshots. Every operation that discards an entry
  releases it -- `reconcile_children`, `refresh` and `materialize` during a sync, a rename over
  a file, removal, and dropping carried snapshots -- and a file's durable bytes go with its
  last reference. Moving a snapshot between `carried` and the durable tree changes no count.
  Reclamation therefore costs an operation only what it discarded; only `simulate_crash`,
  which replaces the whole live tree, recounts from scratch. Live bytes are dropped whenever
  the live tree loses a file, including a file displaced by a rename.
- **The counts are audited in tests.** `MemFs::audit_refs` (test-only) recounts from scratch
  and asserts the incremental counts and both data maps agree with it; a test-only walk
  counter bounds the cost of an overwrite.

## Seventh review fixes, 2026-11-10 (`RV7-3`, `RV7-4`)

> **SUPERSEDED in part, 2026-11-10, by "Eighth review fixes" (`RV8-2`..`RV8-4`).** The second
> bullet anchors the carried snapshot at the first durable file on the path, resets a moved
> directory's snapshot, and records no unnamed directories inside it. Read the eighth-round
> section before acting on it.

- **Live bytes go with the last live name.** A crash can leave two names for one inode (a
  rename made durable in its destination directory but not its source), so `Inner::live_refs`
  counts live-tree entries per inode and a removal, a rename over a file, or a recursive
  removal drops the live bytes only when the count reaches zero.
- **A directory standing where the durable tree has a file syncs into a carried snapshot.**
  Until its parent's sync names it, the new directory's contents are held in `carried` under
  the path where the file is, exactly like a renamed directory's; the parent's sync
  materializes them over the file, and a crash before then drops them and keeps the file.
  Directories synced beneath it, replaced paths, and carried snapshots below it join that
  snapshot.

## Eighth review fixes, 2026-11-10 (`RV8-2`..`RV8-5`)

- **A carried sync anchors at the deepest file on the path.** `carried_anchor` walks the
  durable tree and, below the first durable file, the snapshots carried over it; the snapshot
  a sync updates is the one at the deepest prefix holding a file in either. A directory that
  replaced a file inside a carried snapshot therefore gets its own snapshot, and is placed over
  that file when its parent syncs, instead of failing on it.
- **A carried sync never drops state.** `sync_into_carried` puts the anchor's snapshot back
  whatever the outcome, and a nested snapshot leaves `carried` only once its place in the
  anchor's snapshot exists.
- **The anchor's replacement mark does not reset its snapshot.** A rename sets the snapshot
  and the mark together and a removal drops both, so a snapshot carried at the anchor is
  always newer than the mark; the mark is cleared without emptying it.
- **Directories created inside a snapshot are unnamed until their parent syncs**, exactly as
  in the durable tree, so a crash drops a directory whose own parent was never synced even
  when an ancestor's sync materialized the snapshot holding it.
- **`OsFs::read_at` refuses a directory before looking at the range.** Unix opens a directory
  for reading, so an empty or past-the-end read would otherwise succeed on one; it now reports
  `IsADirectory`, as `MemFs` does.

## MemFs directory sync costs what changed, 2026-11-10

A `MemFs` directory sync reconciles only the entries whose live state may differ from the
durable one, so its cost follows what changed since that directory's last sync, not the
directory's size. Reconciling every entry made a store that syncs a partition root after
creating each shard quadratic in the number of shards: the content-store scale tests spent
most of their time inside `MemFs::fsync`, not in the store.

- **The invariant.** For every live directory, its durable directory differs from it only in
  the names recorded for it in `Inner::dirty`, or the record is "all" and nothing is assumed.
  A directory with no record matches its durable directory exactly. Recording a name that did
  not change costs a no-op reconcile; missing one loses that change on a crash. So the rule is
  to record conservatively: every operation that changes a live directory's entries (create,
  write or append of a new file, remove, rename on both sides) records the name in its parent.
- **Wholesale replacement records "all".** A durable directory that is created, reset by a
  replacement mark, or replaced by a materialized carried snapshot no longer differs from its
  live directory by any recorded set, so it and (for a snapshot) every directory beneath it are
  marked "all". A directory a sync gives a new, empty durable copy is marked "all" too.
- **Records are dropped only by the sync that satisfies them**, after it has succeeded, and by
  a crash, after which live equals durable. Records under a removed or renamed directory are
  discarded; both paths of a directory rename are replacement-marked, so their next sync
  starts from empty and reconciles every entry regardless.
- **Carried syncs do not consume records.** A sync into a carried snapshot leaves the durable
  tree untouched, and the snapshot's materialization marks its subtree "all".
- **The full reconcile stays as the oracle.** `MemFs::with_full_directory_sync` (test only)
  ignores the records and reconciles every entry. A seeded differential test replays identical
  random operation sequences, crashes included, against both and requires identical results,
  identical crash survivors, and consistent reference counts; a test-only counter of examined
  entries pins the cost bound itself. Removing the record a rename makes in its destination
  parent fails the differential test, so it detects under-recording rather than only
  agreeing with itself.

## MemFs fork, 2026-11-10

`MemFs::fork` returns an independent filesystem holding a copy of the original's whole state:
both trees, both data maps, and the bookkeeping that decides what a crash keeps (unnamed
directories, carried snapshots, replacement marks, change records, reference counts). A fork
therefore survives a crash exactly as its original would have at the moment of forking, and
neither ever observes the other's later changes. Locks are deliberately not copied: a lock
belongs to its holder rather than to the stored tree, the same reason a crash does not
release one. Its purpose is fixtures: a store populated once can be handed to every test as a
private copy instead of being rebuilt per test.

## Locks on a file or a range of one, taken without waiting, 2026-11-12

> **SUPERSEDED in part, 2026-12-26, by "Whole-file locking is the public contract" below.**
> Public lock operations no longer accept or model byte ranges. Platform implementations may
> use a byte range internally only to realize the whole-file contract.

> **SUPERSEDED in part, 2026-11-18, by "Three failures, two events: a panic, a process ending, a
> host restart" below.** A `MemFs` crash is a host restart: it ends every process view from before
> it, releasing their locks, failing their waits and refusing their later operations. An abandoned
> view's later operations are refused too. Read that decision before acting on the crash and
> abandonment bullets here.

> **SUPERSEDED in part, 2026-11-17, by "Fourth review fixes: markers, plan names, recovery order,
> foreign roots and MemFs locks" below.** A `MemFs` lock belongs to the file it was taken on, not
> to the name: it follows the file through a rename, and a lock on a file that a crash erased does
> not block a file made later at that name. The rest of this decision stands.

`Vfs::try_lock` takes a shared or exclusive lock on a whole file or a byte range of one, fails at
once with `Locked` on a conflict, and is released when its guard drops or its process dies. It
is the primitive canopy's file-based coordination builds its admission gate, attachment tiers
and registry on[^ac-1] ([canopy's DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "Several processes
may open one store").

- **Every guard is its own holder.** `OsFs` opens a handle per lock and locks through it:
  `LockFileEx` on Windows, open-file-description locks on Linux. Both conflict between two
  handles of one process exactly as between two processes, which is what lets a test contend
  for a lock on one thread, and what lets one process hold several roles. Process-associated
  `fcntl` locks are never used: any close of the file by the process releases all of them.
  Another Unix gets `flock` for a whole file and `Unsupported` for a range, since it has no
  per-description range lock.
- **A range is bounded by what Linux can name.** It is at least one byte and ends at or before
  `LockSpan::MAX_END` (`i64::MAX`), so one range means the same on every platform. A whole-file
  lock is `[0, u64::MAX)` and overlaps every range.
- **A locked span holds no data.** Windows locks are mandatory: an exclusive lock refuses every
  other handle's read and every lock refuses another handle's write, and every seam operation
  opens its own handle, so the holder is refused too. Linux locks are advisory. The contract
  therefore keeps data out of every locked span, and the primitive allows a range anywhere,
  including past the end of the file, so a lock can sit beside the data it guards. `OsFs`
  reports a refused read or write as `Locked`.
- **`MemFs` refuses as Windows does**, so a caller that reads or writes a locked span fails on
  every platform's test run, not only on Windows. A read is checked against exclusive holds over
  the bytes it returns; a write, an append or a truncation against every hold over the bytes it
  changes.
- **A file is locked through `try_lock` or `lock_exclusive`, never both.** On Windows
  `lock_exclusive`'s share mode refuses every other handle, on Linux its `flock` is independent
  of open-file-description locks, so the two would exclude each other on one platform and not
  the other. `MemFs` treats `lock_exclusive` as an exclusive whole-file hold, the stricter
  reading, and creates its file without truncating it, as `OsFs` does.
- **A Unix lock is released explicitly before its handle closes.** A child forked by another
  thread holds a duplicate of the description until it closes or execs, and `flock` and
  open-file-description locks last as long as the description. A forked child can therefore
  retain a lock across the parent's death; callers that fork a process holding `VfsLock` must
  arrange for inherited descriptions to close or be replaced by exec before relying on death to
  release them. Normal guard drop explicitly unlocks, so it does not depend on that window. A Linux run of the cross-process root-lock suite
  once saw a holder refused a root whose only other holder had already dropped its guard, which
  this window explains. On Windows, `UnlockFileEx` before the close makes the release prompt,
  where a closed handle's locks go only when the system gets to them.
- **A simulated process dies by abandonment.** A `MemFs` value is one process's view:
  `MemFs::another_process` gives a second over the same tree and lock table, and
  `MemFs::abandon` releases every lock that process holds at once, without its guards running,
  as the OS does for a dead process. Guards still in hand stay inert, since every hold has an
  id that is never reused. A crash (`simulate_crash`) loses storage and keeps locks; abandonment
  loses locks and keeps storage. Real deaths are checked by `canopy-lock-holder`'s
  `vfs-lock-holder` fixture, killed outright on both platforms.

## Whole-file locking is the public contract, 2026-12-26

`Vfs::try_lock` and `Vfs::lock` take a path and a `LockMode`. They lock the whole file,
creating the file without truncating it, and never expose a byte span. This is the boundary
the coordination model consumes: writer exclusion, the admission gate, attachment tiers and
registry resources are distinct logical lock files, not ranges inside one shared lock file.
The model therefore states grant and conflict behavior without naming any platform primitive.

- **Platform mechanics stay below `Vfs`.** Windows realizes the whole-file operation with
  `LockFileEx`; Linux uses an open-file-description lock whose range extends to the end of the
  file; other Unix targets use `flock`. These mechanisms are implementation details chosen to
  satisfy independent guards, process-death release, and shared/exclusive compatibility. A
  consumer can replace neither the meaning of a whole-file lock nor the lock mode with
  incidental behavior of the primitive.
- **Sub-file locking is private when it is needed at all.** A backend may choose a byte range
  to encode a whole-file hold. A backend-internal operation such as log addition may use
  sub-file locking for efficiency, but it is not exposed by `Vfs`, is not a coordination
  resource, and is not represented in the coordination model.
- **Every wait observes current grantability.** On Unix targets without open-file-description
  locks, blocking `flock` waiters do not consistently wake every compatible shared waiter
  after one release. `lock` polls non-blocking `flock` acquisition there, while
  `try_lock` returns `Locked` at once. Linux and Windows retain their blocking platform
  primitives.
- **Mandatory data exclusion remains platform-specific.** The contract promises holder
  compatibility, not that every platform refuses ordinary I/O while a lock is held. Windows
  and `MemFs` refuse reads and writes that mandatory whole-file locking excludes; Unix
  `flock` and Linux open-file-description locks are advisory.

## Publishing a file only where nothing is, 2026-11-12

> **SUPERSEDED in part, 2026-11-17, by "A publication is a move on Windows".** On Windows `OsFs`
> no longer hard-links the staged file: it moves it into place without replacing, and the sibling
> is removed only when the move fails. The Unix bullet below still holds.

`Vfs::publish_new` creates a file holding exactly the given bytes if nothing is at the path, and
fails with `AlreadyExists` otherwise. The file is never visible incomplete, and a power loss
leaves it complete or absent; its name is durable once the parent is synced. canopy's creation
reservation needs exactly this ([canopy's DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "Creating
a store root, modelled in `Creation.tla`")[^ac-1].

- **`OsFs` stages, syncs and hard-links.** The bytes are written to a fresh sibling named
  `<name>.publishing.<pid>-<n>`, synced, and linked to the path; the sibling is removed whether
  the link succeeds or not. A link fails where anything has the name, which is the exclusivity
  a replacing rename lacks, and it names an inode whose bytes are already durable, which a file
  created at the path and then written cannot promise. A crash can leave a staging sibling; it
  means nothing and may be removed. The filesystem must support hard links, which NTFS, ReFS
  and the Linux filesystems a store root lives on do.
- **`MemFs` publishes in one step** to the state `OsFs` reaches before its sibling is removed:
  the bytes durable, the name not, so a crash before the parent's sync loses the file and a
  crash after keeps all of it.

[^ac-1]: `AC-1` in [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md#ac-1) [completed 2026-11-12; `f63b76f`]

## A signal is a level, one per platform behind a sealed trait, 2026-11-12

`Signal` is the one platform primitive of canopy's ring ([canopy's
DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "The ring: a portable protocol over one platform
primitive, behind a contract spec")[^ac-3]: raise, lower and a bounded wait, all on a level.

- **A level, so redundant calls are free of meaning.** Raising a raised signal and lowering a
  lowered one change nothing and report nothing, and a wait returns at once on a raised signal
  without lowering it. The doorbell protocol above relies on exactly that and on nothing else,
  so it is argued once for every implementation.
- **One implementation per platform.** `EventSignal` is a Windows manual-reset event, held as
  a `win-sync-sys` `Event`, the safe event of
  [MikeGrier/windows-threadpool-sys](https://github.com/MikeGrier/windows-threadpool-sys), so
  acadia makes no event call of its own. An
  auto-reset event would be an edge: it lowers itself for the one waiter it releases, so a
  second waiter, or a second look, misses the raise. `EventFdSignal` is a Linux `eventfd`,
  non-blocking and not in semaphore mode: readable while its counter is not zero, raised by a
  write of one, lowered by a read, which takes the whole counter, so two raises and one lower
  leave it lowered. A counter too full to take another write is raised already, and an empty
  one has nothing to read, so both report nothing. `CondvarSignal`, a mutex and condition
  variable, is `PlatformSignal` everywhere else and exists on every target, for tests and for
  a checker of the Rust memory model, which cannot run a kernel object.
- **Sealed, and fallible.** The trait is sealed so the protocol is argued against these three
  and no other. Creating, raising, lowering and waiting return `io::Result`, since the kernel
  calls can fail, though a valid object's calls do not in practice.
- **A wait never reports `false` early.** The platform waits take whole milliseconds, so the
  remaining time is rounded up and the wait repeated until the deadline has passed, which also
  covers a timeout too long for the platform to name and an interrupted `poll`.
- **The native object is the standard library's trait.** `EventSignal` implements `AsHandle`
  and `EventFdSignal` implements `AsFd`, so a caller waits on one with the platform's own wait
  and portable code never names a platform type. `EventSignal::event` also lends the `Event`
  itself, which a `windows-threadpool-sys` thread-pool wait takes without `unsafe`, because an
  `Event` is known to be an event and never a mutex. Tests wait with `win-sync-sys`'s
  `wait_for_single_object` and with `poll` and see the level `Signal::wait` sees. A
  revert-probe that made the event auto-reset
  failed the tests that a raise stays raised through waits, wakes every waiter, and is seen by
  the platform's wait without being consumed.

[^ac-3]: `AC-3` in [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md#ac-3) [completed 2026-11-12; `f63b76f`]

## `EventSignal` lends a handle that can only wait, 2026-11-13

`EventSignal::wait_only` returns a new handle to the event carrying `SYNCHRONIZE` access alone --
`win-sync-sys`'s `WaitOnlyEvent`, made by `Event::duplicate_wait_only` -- so the kernel refuses a
set or a reset through it. That access is not what protects the level: code holding a handle to
the event can reach the event whatever that handle's access, and `WaitOnlyEvent` lends its handle
through `AsHandle`. The protection is the line between safe and `unsafe`, so a crate that must keep
a signal's level its own, as canopy's doorbell does, lends the wait-only handle only through an
`unsafe` accessor whose contract forbids changing the level ([canopy's
DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "The doorbell's signal is sealed"). `windows-threadpool-sys`
takes a `WaitOnlyEvent` without further `unsafe` from 0.4.1, for the reason it takes an `Event`: a
`WaitOnlyEvent` can only be made from an `Event`, so it is known to be an event and never a mutex.
acadia re-exports the type on Windows, so a crate that lends it on names it without depending on
`win-sync-sys`. The handle is its own, so it keeps the event open after the signal is dropped, and
a wait through it sees the level `Signal::wait` sees.

## A lock may be waited for, without a bound, 2026-11-12

> **SUPERSEDED in part, 2026-12-03, by "A bounded lock wait is a separate acquisition mode"
> below.** `Vfs::lock` still waits without a bound; `Vfs::lock_until` now owns the bounded form,
> so the no-bound bullet below applies only to `lock`.

`Vfs::lock` takes the same locks as `Vfs::try_lock` and waits while another holder's lock
conflicts, for canopy's writer exclusion, which waits rather than refusing ([canopy's
DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "Writer exclusion and its ownership record, modelled in
`Coordination.tla`")[^ac-2].

- **Both modes and every span.** The writer exclusion needs an exclusive lock, but the waiting
  form of `try_lock` costs nothing more in any mode, so it takes the same arguments and the two
  never differ in what they lock. A waiter for bytes nobody holds is granted at once.
- **Woken by any release that lets it in, in no order.** `OsFs` waits in the kernel --
  `LockFileEx` without `LOCKFILE_FAIL_IMMEDIATELY` on Windows, `F_OFD_SETLKW` on Linux, `flock`
  without `LOCK_NB` elsewhere -- so a dropped guard or a dead holder wakes it, and an interrupted
  wait on Unix resumes. `MemFs` waits on a condition variable that every release and every
  abandonment wakes. Neither promises an order among waiters, which the coordination contract
  does not ask for ([canopy's DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "The contract promises
  no order among waiters at any point of conflict").
- **No bound and no cancellation.** A kernel lock wait can be bounded or cancelled only with
  machinery the platforms do not share (an overlapped handle and `CancelIoEx` on Windows, a
  signal on Linux), and the writer exclusion's contract waits without a bound. A thread holding a
  conflicting guard waits for ever, as two processes would. A bounded or cancellable wait is not
  scheduled; it is added when a consumer's contract needs one.
- **No backend has an inherent method named `lock`.** An inherent method shadows a trait method
  of the same name at every call site, so one would stop a caller holding that backend from
  calling `Vfs::lock` on it by method syntax; the backends' own state locks are `MemFs::tree` and
  `FaultyFs::rule_state`.
- **Tested across processes.** `vfs-lock-holder` takes the waiting form on request; the suite has
  a waiter woken by a killed holder, for a whole file and for a range, and a waiting process let in
  when this one lets go, on Windows and on Linux under WSL. Removing the wake from `MemFs`'s
  abandonment fails the test of a waiter let in by a simulated death.

[^ac-2]: `AC-2` in [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md#ac-2) [completed 2026-11-12; `f63b76f`]

## The platform's own wait on a borrowed signal, 2026-11-12

> **SUPERSEDED in part, 2026-11-18, by "Eighth review fixes: a hold from an ended boot, the
> recovered count, a missing generation, mutexes free of filesystem calls" below.** On Windows
> `wait_native` takes an event through the sealed `NativeEvent`, never a borrowed handle of any kind:
> a wait on a mutex would take it. The Linux form is unchanged.

`wait_native` waits on a borrowed event (`BorrowedHandle`, Windows, through `win-sync-sys`'s
`wait_for_single_object`) or descriptor (`BorrowedFd`, Linux, through `poll`) with the platform's
own wait, for at most a bound, and reports whether it was raised; it lowers nothing. It is what
`EventSignal::wait` and `EventFdSignal::wait` are, taken out so that a
caller holding only the native object a type lends through `AsHandle` or `AsFd` -- canopy's
doorbell, over the platform's signal -- can wait on it without a system call or `unsafe` of its own
([canopy's DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "The doorbell in code,
`canopy::ring::Doorbell`")[^rg-2]. It keeps the signal's rule that a wait never reports `false`
before its bound has passed.

[^rg-2]: `RG-2` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#rg-2)
    [completed 2026-11-12; `f63b76f`]

## A signal is watched on a thread pool, by acadia, on its own object, 2026-11-13

`Signal::watch` runs a callback on a thread pool each time the signal is found raised, until the
`Watch` it returns is dropped[^ac-4]. It is how a crate that keeps a signal sealed -- canopy's
doorbell ([canopy's DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "The doorbell's signal is
sealed") -- waits without a thread of its own and without lending the platform object: acadia
registers the object, and the callback is handed nothing.

- **A level, as the signal is.** A callback that returns with the signal still raised is run
  again at once. So a consumer lowers the signal first and then looks for the work, and a raise
  that lands after the look runs it again; a raise is never lost between two runs.
- **One run at a time, per watch.** Each platform re-arms only after the callback returns: the
  Windows thread-pool wait from inside its callback, after the caller's code; the Linux `epoll`
  registration is one-shot and modified back in after the run; the condition-variable watch is a
  single thread. The callback never receives the pool's activation, so it cannot re-arm early and
  overlap itself.
- **Where the threads come from.** On Windows, the process's default thread pool, through a
  `windows-threadpool-sys` `ThreadpoolWait` on a wait-only duplicate of the event. On Linux, a
  process-wide service acadia starts on the first watch: one `epoll` set and up to four threads,
  each registration holding a duplicate of the `eventfd` under a token that is never reused. For
  `CondvarSignal`, a thread per watch, since a condition variable has no pool to join; it shares
  the signal's state through an `Arc`.
- **Dropping waits for a run in progress, except its own.** A drop marks the watch stopped, so it
  is not run again, and then waits for a running callback to return. Dropped from inside its own
  callback it cannot wait for itself: the condition-variable watch skips the join, the `epoll`
  watch waits only for another thread's run, and the Windows wait is closed on a thread started
  for it once the run returns, since closing it from its own callback would wait for itself.
- **A panicking callback aborts the process.** The Windows pool's callback is entered through an
  `extern "system"` trampoline, where a panic aborts; every platform does the same, so a callback
  cannot behave differently by platform. A failed `epoll` wait or re-arm aborts too: acadia owns
  both descriptors, and the failure would otherwise leave a watch silently stopped, which no caller
  could detect.

Revert-probes: not re-arming the Windows wait failed the tests that a callback leaving the signal
raised runs again and that runs never overlap, and a condition-variable watch that did not join on
drop failed the test that a drop waits for a running callback.

[^ac-4]: `AC-4` in [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md#ac-4) [completed 2026-11-13; `191fbf2`]

## A signal's synchronization edges, 2026-11-13

`Signal` promises that a successful `wait` observes a prior `raise` with the synchronization
needed to order the raiser's preceding memory before the waiter's following work. `lower` promises
only that the signal is reset before it returns; it is not an independent acquire or release edge
on every platform. A protocol that needs one uses an explicit atomic in its own state, as canopy's
doorbell does ([canopy's DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "The doorbell's orderings,
checked by loom")[^rg-2-2].

- **Windows, `EventSignal`.** Microsoft's documentation of the Win32 synchronization functions
  ([Synchronization and Multiprocessor
  Issues](https://learn.microsoft.com/en-us/windows/win32/sync/synchronization-and-multiprocessor-issues),
  "Memory Ordering") lists the functions that signal synchronization objects, and the wait
  functions, among those that use the barriers needed to order memory around them: `SetEvent`,
  behind `raise`, and `WaitForSingleObject`, behind `wait`. `ResetEvent`, behind `lower`, is not
  named. The doorbell needs no barrier of `lower`'s own, only that its effect on the event is done
  before the call returns, which `ResetEvent` states; the release of the caller's next atomic then
  orders it, since the release orders everything the thread did before it, the call included.
- **Linux, `EventFdSignal`.** A write to or read from an `eventfd` changes its counter under the
  `eventfd`'s own lock, before the system call returns, and a `poll` reads it under the same lock;
  the kernel's lock release and acquire order those accesses with one another, and the caller's
  atomics before and after the call order them with the caller's program as above.
- **`CondvarSignal` and `LoomSignal`.** The level is a `bool` under a mutex, so every operation is
  a lock acquire and release, inside the Rust memory model.

What this does not cover is the thread's program order across the call itself, which the contract
takes as given: a system call is part of the calling thread's execution, and a thread that is moved
between processors mid-call is moved through the scheduler's own barriers. A probe of the platform
would be a data point for an ambiguity here, not a proof of the contract, so none is scheduled.

[^rg-2-2]: `RG-2.2` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#rg-22)
    [completed 2026-11-13; `d01bc42`]

## The coordination interface is acadia's, as a layer of its own above `Vfs`, 2026-11-13

The coordination interface of canopy's several-process design -- the contract for writer exclusion,
the fence and generation, the admission gate, the registry of attached handles, the modification
count and its notification, and creation exclusion ([canopy's
DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "Several processes may open one store", "The
coordination contract") -- lives in this crate, with its implementations and its conformance
suite[^m6-1].

- **A layer, not part of the seam.** The interface is the module `acadia::coord` and the modules
  beneath it, apart from `Vfs`, its backends and `Signal`. It depends on them; none of them depends
  on it, which review holds rather than the compiler. A consumer of the seam
  alone -- a storage engine's data path -- names nothing of coordination, which is the relation the
  contract has to `Vfs`: it decides who may act on a root and when, and the data operations stay
  `Vfs` calls.
- **It names no type of canopy's.** This crate is a dependency of canopy and cannot name what
  canopy defines, so the interface speaks in its own types -- an implementation identity, a nonce, a
  generation, a count -- and carries what only canopy can interpret as bytes the caller supplies.
  The creation reservation records every creation input (the genesis configuration, the agent, the
  schemas) as one such byte string, and an interrupted creation is resumed only when a resumer's
  bytes are identical. Canopy encodes them canonically, so identity of inputs is identity of bytes.
- **What canopy decides stays canopy's.** Admission by schema is canopy's check, made after the
  interface grants the shared tiers, as the contract orders it; the interface provides the tiers
  and the gate and knows no schema. A registry entry's contents -- the agent, the schemas spoken,
  how to find the process -- are a payload canopy supplies and a listing returns; the interface
  owns the entry's slot, its token and its liveness. A notification runs a callback the caller
  registers, so canopy rings its own doorbell and lends the interface nothing of it. The agent's
  version stamp and canopy's other durable records are written through `Vfs`, not through the
  interface, which provides only the generation that tells a handle its caches of them are stale.
- **Every implementation lives here.** The file-based one is built from `Vfs` primitives and so runs
  over `OsFs`, `MemFs` and `FaultyFs`; the shared-memory one is built from OS facilities `Vfs` does
  not model, as `Signal` already is, and carries the `unsafe` that needs, kept in modules of its own.
- **The conformance suite lives here,** since it is what states the contract, and every
  implementation, including the second one tests use, runs it. Its cross-process helpers are this
  crate's own test binary run again, so they depend on nothing but this crate (see "The
  coordination interface, defined").
- **The crate's description and documentation change with it:** the seam is one layer of the crate
  and coordination is the other.

[^m6-1]: `M6-1` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m6-1)
    [completed 2026-11-13; `d7daade`]

## The coordination interface, defined, 2026-11-13

> **SUPERSEDED in part, 2026-12-03, by "A bounded lock wait is a separate acquisition mode"
> below.** `Waiting::Until` now offers a caller-owned deadline; the paragraph below about not
> offering to give up a wait applies to `Waiting::Wait`, not to `Waiting::Until`.

`acadia::coord` states every part of the contract as a trait of its own, with each operation's
contract on it[^m6-1]:

- **One trait per part, joined into `Coordination` when implemented.** `Creation`,
  `RestartRecognition`, `ModificationCount`, `WriterExclusion`, `Admission` with `Attachment` and
  `Upgrade`, `Registry`, and `CountNotification`. `Coordination` itself names a participant's
  implementation and abandons it; a part becomes a supertrait of `Coordination` in the change that
  gives every implementation that part, so the interface a caller holds as `dyn Coordination` never
  carries an operation that is not built, and no implementation carries a stub.
- **What only the holder may do is reachable only through its hold.** Raising the count,
  completing recovery and releasing exclusion are methods of the `ExclusionHold` that acquiring
  returns; converting for an upgrade is a method of the `Attachment` it consumes; a registration
  lives inside the attachment or upgrade it describes, so dropping either removes the entry before
  releasing the tiers, in the order the registry's contract requires, without the caller arranging
  it. Holds are `'static` boxed trait objects, so a participant can be held as `dyn Coordination`.
- **Every acquisition says whether it may wait.** `Waiting::Wait` waits as the contract states,
  without bound or order; `Waiting::Never` refuses with `WouldWait` and holds nothing. Work that must
  not hold a thread tries, and is woken to try again by a notification or its deadline. Giving up a
  wait is not offered, because `Vfs::lock` cannot be cancelled; the non-waiting form is what an
  engine that holds no thread uses instead.
- **A participant is the unit of death.** Each participant keeps every lock it takes in a table of
  its own. `Coordination::abandon` empties the table without any bookkeeping -- a record stays, an
  entry is left uncleared -- which is what the operating system does for a dead process, and makes
  every later operation of the participant fail with `Abandoned`. Two participants in one process
  are as separate as two processes, since every `Vfs` lock guard is its own holder.
- **The file-based layout.** Beneath the root, the reservation (`.coord-reservation`), the
  creation exclusion's lock file, and the state directory `.coord`; in it, data files for the boot
  identity, the count, the ownership record, the fence, the generation, one file per registry
  entry and the registry's overflow record, and lock files for exclusion, the gate, the tiers (a
  byte each) and the registry (a claim byte and a liveness byte per entry). Every name beneath the
  root begins with `RESERVED_PREFIX`, `.coord`, in every implementation, so a creator's reading of
  the root knows them for coordination's own; no artifact of creation's may begin with it. A lock
  file holds no data and a data file is never locked, because what a read or write does to a byte
  another holder has locked is the platform's (`Vfs::try_lock`).
- **The second implementation** is the file-based one with another identity and another creation
  lock file. Two implementations need only those two differences to exercise the cases between
  them: their creation exclusions do not exclude each other, and the reservation is what decides.
- **Cross-process helpers are the test binary itself.** A cross-process case runs the same test
  binary again on one ignored test, telling it through its environment what to hold, and reads
  the line it writes once it holds it. The helpers live beside the cases and depend on nothing but
  this crate, which `canopy-lock-holder` could not offer, since it depends on canopy. The cases run
  on Windows and, under WSL, on Linux.

## Creating a root through the file-based implementation, 2026-11-13

> **SUPERSEDED in part, 2026-11-17, by "Fourth review fixes: markers, plan names, recovery order,
> foreign roots and MemFs locks" below.** The maker does not make the marker: it returns the
> marker's bytes, and coordination publishes them with `Vfs::publish_new` and syncs the root. The
> rest of this decision stands.

The file-based implementation builds `Creation` as canopy's creation design states it ([canopy's
DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "Creating a store root, modelled in
`Creation.tla`")[^m6-2], with these choices of its own:

- **The reading under the exclusion decides.** A creator reads the root, waits for its creation
  exclusion, and reads it again; what the second reading finds is what it does, and a resumer whose
  reservation's nonce differs between the two readings is refused. The first reading only spares a
  root that is plainly not to be created in from taking the lock.
- **An artifact with no reservation occupies the root.** The reservation is durable before any
  artifact exists, so no creation leaves an artifact without one, and something bearing an
  artifact's name with no reservation is someone else's.
- **The reservation is published with `Vfs::publish_new`**, which leaves it complete or absent
  across a power loss, and its directory entry is made durable before the first artifact. A
  publication that finds a reservation already there refuses the creation: only another
  implementation, whose creation exclusion does not exclude this one's, can have put it there.
- **The reservation is kept** after creation, as the record of which implementation coordinates the
  root. Its encoding -- magic, version, identity, nonce, inputs -- is versioned by its own byte, and
  anything that is not exactly what the encoder writes reads as malformed.
- **An opener takes the creation exclusion shared**, as the contract states, so openers do not
  exclude each other and an open that meets a creation in progress waits for it. Canopy's notes
  record that the model finds this wait unnecessary for safety; it is kept because the contract
  states it, at the cost of an open waiting for a creation that is slow.
- **An open syncs the marker and the root before relying on it** (`UNSYNCED-MARKER`): the maker
  syncs each artifact, the implementation syncs the root after each, and an open repeats both for
  the marker. A crash after an open has done so keeps the marker; the conformance case that omits
  the open shows the same crash losing it.

Revert-probes: reading the root once instead of again under the exclusion, publishing the
reservation with a plain write, and opening without syncing the marker each failed the cases built
for them -- the resumer that waited, the intruder that appeared during the wait, the creator whose
reservation was published second, the simultaneous creators, and the marker made durable by an
open.

[^m6-2]: `M6-2` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m6-2)
    [completed 2026-11-13; `d7daade`]

## A host restart is recognised from the boot identity the filesystem reports, 2026-11-13

> **SUPERSEDED in part, 2026-11-18, by "Fifth review fixes: recovery's commit point, restart
> repair, foreign roots and the marker under abandonment" below.** A completed recovery vouches
> for the state through the count record alone; the file implementation never records the boot
> vouched. Read the banner below as well.

> **SUPERSEDED in part, 2026-11-17, by "Fourth review fixes: markers, plan names, recovery order,
> foreign roots and MemFs locks" below.** The file implementation's state is also trusted when
> the count record is vouched and from this boot, whatever the boot record says: the vouched count
> is recovery's commit point. The rest of this decision stands.

The coordination state is trusted only within the boot it was made in, and only once a completed
recovery has vouched for it (canopy's DESIGN-NOTES.md, "Several processes may open one store",
Survival)[^m6-3].

- **The boot identity is a `Vfs` operation.** `Vfs::boot_identity` names the current boot of the
  host the filesystem lives on, so a restart follows the backend: `OsFs` reports the operating
  system's, and `MemFs` counts its simulated crashes, since `simulate_crash` is its power loss and
  so its restart. The coordination is built from `Vfs` primitives, and this is the one it needed
  that the seam did not have. `FaultyFs` forwards it and can fail it (`FaultOp::BootIdentity`,
  matched against the empty path). The default, and `OsFs` on a platform with no identity, is
  `Unsupported`, which the coordination reads as state it cannot vouch for, never as trusted.
- **Linux: `/proc/sys/kernel/random/boot_id`**, which the kernel generates at each boot.
  **Windows: the `BootId` field of `KUSER_SHARED_DATA`**, the boot sequence number the kernel
  advances at each boot and shares, read-only, with every user-mode process at a fixed address;
  `windows-sys` gives the layout, and the read is one volatile load. Both stay the same across a
  sleep or hibernation, which preserves the state, and change across a boot, which loses it. On
  Windows the number is a counter kept in the system's registry, so restoring an older copy of the
  registry could repeat one: that is the one way the identity could fail to change across a boot,
  and it is accepted.
- **The boot record**, in the state directory, holds the boot identity the state was made in and
  whether a recovery has vouched for it since. State is trusted only when the record names this
  boot and is vouched; otherwise it is untrusted because the host restarted, because the state was
  made and no recovery has completed on it (or was never made), or because the filesystem cannot
  identify a boot or the record cannot be read.
- **The record is replaced whole and never synced.** It is written to a fresh staged file and
  renamed over itself, so a reader sees one record or the other. A restart is the only thing that
  could lose an unsynced write, and a restart makes the record untrusted whatever it says.
- **Reading the standing changes nothing.** The record is written only under writer exclusion --
  remade untrusted by the acquisition that finds it from another boot, and vouched by a completed
  recovery -- so the two writers are serialized and a slow remaker cannot undo a vouching. A
  record that belongs to a boot is never deleted: a later record carries its boot identity instead,
  so nothing written in this boot needs clearing after the next.

A revert-probe that ignored the boot identity in the record failed the case of a vouched record
surviving a crash.

[^m6-3]: `M6-3` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m6-3)
    [completed 2026-11-13; `d7daade`]

## The modification count is one record, carrying its boot and its standing, 2026-11-13

The file-based implementation publishes the modification count as canopy's design states it (canopy's
DESIGN-NOTES.md, "The modification count, the generation and reads, modelled in
`Coordination.tla`")[^m6-4], with these choices of its own:

- **The record carries what a sample needs, so a sample is one read.** It holds the value, the boot
  it was published in and whether a recovery has vouched for the state. A sample reads it once and
  reports the value, made odd unless the record is vouched and from this boot; a missing or
  unreadable record samples odd. Reading the boot record beside it would assemble a sample from two
  separately published parts, which the contract forbids.
- **Published whole, never synced.** A fresh file staged beside the record is renamed over it, so a
  sampler sees the previous record or the new one, and a publisher killed before its rename leaves
  the previous one. A staged file a failed publication leaves is removed when it can be. A restart is
  the only thing an unsynced publication could lose, and a restart makes the record untrusted, so
  odd, whatever it holds. Windows and Linux both let the record be replaced while a reader has it
  open, and that reader reads the record it opened.
- **Nothing caches a sample**, so none is stale; the cost is a read per sample, which the poller of
  the notification (`CountNotification`) bounds.
- **Raising belongs to the hold.** The outermost modification raises an even count to odd before the
  caller's first effect and remembers the value, closing it one higher on a settled end; nested
  modifications publish nothing. A count already odd -- a dead holder's, or untrusted -- is left
  odd through the modification, so only a completed recovery lowers it. A failed opening
  publication opens no modification and changes nothing; a failed closing publication, and an
  unresolved end, set the fence and leave the count odd. The holder's own operations are built here
  and reached only through `ExclusionHold`, which writer exclusion supplies.
- **The orderings the model assumes are the operating system's.** A raise is a rename that has
  returned before the holder's next effect is made, and a sample is a read made in the sampler's own
  order; both rest on one host's filesystem showing every process a completed rename at once, which
  the local filesystems the design is limited to provide.

Revert-probes: a sample that ignored the standing failed the cases of a count never published, one
no recovery vouched for, a record that is not one, and a sample after a restart; a failed closing
publication that set no fence failed its case.

[^m6-4]: `M6-4` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m6-4)
    [completed 2026-11-13; `d7daade`]

## Writer exclusion is one lock file, held whole, in the participant's table of holds, 2026-11-13

The file-based implementation's writer exclusion is an exclusive `Vfs::lock` on the whole of the
state's exclusion lock file[^m6-5]:

- **Every guard is its own holder**, so it excludes another participant in this process exactly as
  it excludes one in another process, and the contract's "every thread of every process" is the
  lock's own property rather than an in-process gate laid over it. It waits without promising an
  order among waiters, and the operating system releases it when its holder's process dies.
- **Not re-entrant.** A participant that holds it and asks again waits for itself, or is refused
  with `WouldWait`; canopy acquires it once, in its outermost write.
- **A hold outlives the borrow it was taken through.** A participant's table of holds is shared by
  every handle on it, so a hold carries a handle of its own and can be held as `'static`, as
  `Box<dyn ExclusionHold>` must be; abandoning the participant releases the lock even while the
  hold is still in hand, and dropping that hold afterwards releases nothing another holder has.
- **The hold's bookkeeping is the next layer.** The ownership record, the fence, the generation and
  raising the count all happen under this lock, in the `ExclusionHold` built over it, which is what
  joins `WriterExclusion` to `Coordination`; the lock and its release are what this layer
  guarantees, and its cases are run on the lock directly.

A revert-probe that kept the lock after its hold was dropped left the waiting cases waiting until
the harness's own timeout ended the run.

[^m6-5]: `M6-5` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m6-5)
    [completed 2026-11-13; `d7daade`]

## The hold of writer exclusion keeps its bookkeeping in files replaced whole, 2026-11-13

> **SUPERSEDED in part, 2026-11-18, by "Three failures, two events: a panic, a process ending, a
> host restart" below.** A hold dropped while a panic unwinds is not released: it ends its
> participant as `abandon` does and does no bookkeeping, so its record stays as a process that
> ended leaves it.

> **SUPERSEDED in part, 2026-11-18, by "Eighth review fixes: a hold from an ended boot, the
> recovered count, a missing generation, mutexes free of filesystem calls" below.** A missing
> generation is refused within a boot as an unreadable one is, and a hold over `MemFs` from a boot a
> simulated restart ended does no bookkeeping, as an abandoned one does not. The rest stands.

> **SUPERSEDED in part, 2026-11-18, by "Fifth review fixes: recovery's commit point, restart
> repair, foreign roots and the marker under abandonment" below.** Acquiring remakes the boot
> record after it writes the advanced generation, not before reading it. `complete_recovery`
> publishes the vouched even count and removes the fence; it does not record the boot vouched.
> The rest of this decision stands.

The file-based implementation's `ExclusionHold` keeps the ownership record, the fence, the
generation and the boot record under the exclusion lock, as canopy's design states them (canopy's
DESIGN-NOTES.md, "Writer exclusion and its ownership record, modelled in `Coordination.tla`")[^m6-6],
and joins `WriterExclusion` to `Coordination`:

- **Acquiring, in order:** take the lock; if an ownership record is there, its holder died, so set
  the fence; read the trust, and remake the boot record untrusted if it is missing, unreadable or
  from another boot; read the generation and write it advanced; write this holder's record last. A
  death or failure at any step before the last leaves the previous record for the next acquirer,
  and the lock is released. The fence is a file whose existence is the fence; the record, the
  generation and the boot record are replaced whole, and none is synced.
- **Releasing:** remove the record while the lock is held, then drop the lock, whether by `release`
  or by dropping the hold. A removal that fails still drops the lock and is reported by `release`;
  the record left behind costs the next acquirer a recovery, never correctness. An abandoned
  participant's hold does no bookkeeping: the record stays, as a death leaves it.
- **An unreadable generation is refused within a boot and read as zero across one.** Within a boot
  the generation is replaced whole, so an unreadable one means something else wrote it, and
  acquisition is refused rather than issue a generation a participant may remember. A power loss
  can leave an unsynced file empty, and no participant from before the restart remembers anything,
  so the acquisition that finds the state from another boot reads an unreadable generation as zero.
- **What recovery being required refuses.** An ordinary modification is refused while what the
  acquisition found requires recovery, or once this hold has set the fence itself by an unresolved
  end or a failed closing publication. A recovery modification is not refused.
  `complete_recovery`, refused while a modification is open, publishes a vouched even count, records
  the boot vouched and removes the fence, after which the hold's ordinary modifications are allowed.
  A death part-way through it leaves this holder's record, so the next acquirer sets the fence
  again.

Revert-probes: dropping the lock before removing the record made a live holder reported dead in the
case of two holders releasing and acquiring in turn, and an acquirer that did not set the fence
failed the case of the fence outliving the finder's clean release, with the other death cases.

[^m6-6]: `M6-6` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m6-6)
    [completed 2026-11-13; `d7daade`]

## The admission gate and the tiers are locks in two files, held in the participant's table of holds, 2026-11-13

The file-based implementation's admission gate is a lock on the whole of the state's gate lock
file, and its reader and writer tiers are a byte each of its tiers lock file, all taken with
`Vfs::lock` and kept in the participant's table of holds, as writer exclusion's lock is[^m6-7]:

- **Ordinary admission** takes the gate shared, then the reader tier shared, releases the gate,
  then takes the writer tier shared for a writer. A step refused or failed releases what the
  attachment had taken, so nothing is held. An attachment holds the gate only while it attaches.
- **An upgrade** releases its shared tiers first, so it never waits for the gate while holding a
  tier, then takes the gate exclusive, the reader tier exclusive when the upgrade is unsafe for
  readers, and the writer tier exclusive, in that order. A reader-safe upgrade releases the gate
  once it holds the writer tier, so readers attach and new writers wait on the writer tier; an
  unsafe one keeps the gate until it is dropped, so arrivals wait at the gate, holding nothing,
  rather than inside it holding the gate shared. A refused or failed upgrade leaves the participant
  detached.
- **The reader tier before the writer tier is what makes the order deadlock-free.** A writer that
  passed the gate before the upgrader holds the reader tier shared and may be waiting for the
  writer tier; an upgrader that took the writer tier first would wait for that writer's reader tier
  while the writer waited for its writer tier.
- **A death releases every lock**, the gate included, since the operating system releases a dead
  process's locks; abandoning the participant does the same in this process.
- **The registry entry goes first.** An attachment's or an upgrade's registry entry is released
  before its tiers, at a drop and at the upgrade's conversion alike.

Revert-probes: taking the writer tier before the reader tier left the case of a writer waiting
inside the gate and an unsafe upgrader deadlocked until the case's own wait ran out; keeping the
gate after the reader tier was taken failed the case of the gate being free after attachment and
the safe upgrade's case; keeping the gate after a safe upgrade, or releasing it after an unsafe
one, failed the case that only the unsafe upgrade keeps it; and an upgrade that kept its shared
tiers waited on itself.

[^m6-7]: `M6-7` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m6-7)
    [completed 2026-11-13; `d7daade`]

## The registry is a pair of lock bytes and a record file per entry, every lock taken as a try, 2026-11-13

The file-based implementation's registry, as canopy's design states it (canopy's DESIGN-NOTES.md,
"The registry of attached handles, modelled in `Coordination.tla`")[^m6-8], joining `Registry` to
`Coordination` and `Registrant` to `Attachment` and `Upgrade`:

- **An entry is two bytes of the registry lock file and one record file.** The first byte is the
  claim lock, the second the liveness lock; the record holds the token, the tiers and the caller's
  payload, and is read and written only under the claim lock. There are 64 entries.
- **Registering** tries each entry's claim lock, then its liveness lock exclusively, moving on from
  an entry where either is held; writes the record; and lets go of the claim lock, keeping the
  liveness lock for as long as the registration lasts. Registering again rewrites the record under
  the claim lock with the same token, and is refused with `WouldWait` while a listing has it, the
  record keeping its previous payload.
- **Leaving** claims the entry if it can and removes the record, then releases the liveness lock.
  An owner that finds the claim lock held releases only the liveness lock, which is what makes the
  entry dead. It happens before the tiers are released, at a drop and at an upgrade's conversion;
  an upgrade registers afresh once it holds its tiers, with a new token.
- **Listing** claims each entry, probes its liveness lock shared, and reads the record only when
  the probe is refused. An entry it cannot claim, or a held entry whose record cannot be read, is
  counted unknown. It takes no tier and needs no attachment.
- **The overflow record names the boot it was written in.** A participant that finds every entry
  held writes it, replacing it whole, and a listing reports that it may be incomplete while the
  record names this boot -- or cannot be read, or the boot cannot be identified. A host restart
  therefore discards it without anyone removing it.
- **A token is this process's identifier, the time its first token was made, and a count**, so two
  registrations in one process differ by the count and two processes by their identifier or, when
  an identifier is reused, by the time.

Revert-probes: a listing that did not claim the entry it inspected reported a dead token live
beside a reuser's liveness lock, in the paused reuser's case, the case of a listing run while a
reuser writes its token, and the churning case; a registrant that let go of the claim lock before
writing its token failed the case of the listing run during that write; leaving the registry after
the tiers failed the case that an entry is cleared while its tiers are held; an upgrade that kept
its entry through the conversion failed the conversion's case; and a listing that ignored the
overflow record failed both overflow cases.

[^m6-8]: `M6-8` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m6-8)
    [completed 2026-11-13; `d7daade`]

## One poller per process samples the count for every registration, each with its own backoff, 2026-11-13

The file-based implementation's `CountNotification`, as canopy's design states it (canopy's
DESIGN-NOTES.md, "A change to the coordination state is delivered as a notification")[^m6-9],
joining `CountNotification` to `Coordination`:

- **One poller thread per process**, started by the first registration and kept for the life of
  the process, serves every registration on every root. It waits without a timeout, and samples
  nothing, while no registration is outstanding.
- **Each registration has a backoff of its own**: sampled at once when it arrives, then after 1 ms,
  doubling to 32 ms. A shared backoff would let every new registration make all the others sample
  faster, which in a busy process means never backing off. The ceiling is set against a write
  holding the count odd for tens of milliseconds.
- **Registrations through one participant that are due together are sampled once.**
- **A registration rings once and is gone**, when its count differs from what it sampled, when its
  deadline passes, when its count cannot be sampled, or when its platform notification is an early
  hint. The caller always samples again; an unrelated native hint is therefore safe when the count
  is unchanged. A dropped notice withdraws a registration that has not yet been taken to ring.
- **Rings run on the poller's thread, outside its lock, each under `catch_unwind`**, so a ring that
  panics costs its own registration and not the poller every other registration in the process
  depends on.
- **The poller's waits are condition-variable waits with a timeout.** They are not among the timer
  entry points the workspace's lint governs, and they are the poller's purpose rather than a delay.

Revert-probes: a fixed interval with no backoff exceeded the sample bound; a ring decided without
the count failed every case that rings on a change; a withdrawal that did nothing rang a dropped
notice; a registration kept after it rang went on sampling, which the case of no sampling after a
ring caught once it held its notice past the ring; and a ring run without `catch_unwind` killed the
poller and failed the panicking ring's case.

[^m6-9]: `M6-9` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m6-9)
    [completed 2026-11-13; `d7daade`]

## A root that already holds artifacts is reserved without creating any, 2026-11-13

`Creation::reserve` records an implementation's reservation for a root that already exists and holds
what the caller's own format put there[^m7-2]. A store migrated from before the coordination layer is
the case: it has a marker and trees, and the root has to name the implementation that coordinates it
from then on.

- **It is the reservation step of `create`, and no more.** It reads the root, takes the creation
  exclusion, reads again, and publishes the reservation or resumes the one that is there, and it makes
  no artifact and does not look at what the root holds. The code is shared with `create`, so the two
  cannot disagree about what a reservation is or when one is refused.
- **What it answers.** `Created::Created` when it made the reservation, `Created::Resumed` when this
  implementation's reservation for the same inputs is already there, `CoordError::Reserved` for any
  other implementation or other inputs. A retry with the same inputs is therefore idempotent, which is
  what lets a caller whose migration was cut short finish it.
- **The model is not extended.** `reserve` is the reservation publish step of `Creation.tla` and
  nothing else of it, so the properties the model checks for that step cover it. What a caller must
  establish for the artifacts it adds around the reservation is the caller's design, not the model's.

Revert-probes: reserving without the second reading under the exclusion, without the sync of the
root, without comparing the inputs, and with an overwriting publish each failed the cases built for
them; the first needed the case where a reserver that waited resumes the reservation the holder made.

[^m7-2]: `M7-2` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m7-2) [completed 2026-11-14; `87a52e7`]

## Whether recovery is required is observed with the writer lock tried, 2026-11-14

> **SUPERSEDED in part, 2026-11-18, by "Seventh review fixes: shared discovery probes, the fence as
> reported, opening under abandonment, the notification poller" below.** The probe takes the writer
> lock shared, which excludes every writer and no other probe, so one discovery never reads another's
> probe as a live holder. The rest of this decision stands.

`RecoveryDiscovery::discover_recovery` reports whether recovery is required and why, for any
participant, as canopy's recovery design states it ([canopy's
DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "Recovery and its discovery, modelled in
`Coordination.tla`")[^m7-4].

- **The observation is made consistent by the lock.** The participant tries writer exclusion without
  waiting. A lock it gets means no holder is alive, so the fence, the ownership record and the boot
  record are read while it holds the lock, with no acquirer able to come between the readings, and a
  record found is a dead holder's. A lock that is held means a holder is alive, whose record is its
  transaction, so only the fence and the boot record are read; a holder that finishes a recovery
  while they are read can make the answer stale in the direction of reporting work that has just been
  finished, never of missing work that is there.
- **It is a probe, not a hold.** It drops the lock without the bookkeeping of a release: it sets no
  fence, replaces no record and advances no generation, so the next acquirer is told exactly what it
  would have been told had nobody asked. Asking leaves the lock file as the one thing it may create,
  and a root with no state directory has had no holder, so it is not probed at all.
- **A participant that holds exclusion is a live holder to itself.** Its own try fails as another's
  would, so its record is not reported and its fence and restart state are.
- **What is reported.** The fence, why the state cannot be vouched for, and whether a holder died; the
  fence is set by an acquirer that finds a record or by an unresolved ending, never by a discovery.

Revert-probes: reporting a record whatever the lock says, not reading the fence, clearing the fence it
finds and not reading the restart state each failed the cases built for them.

[^m7-4]: `M7-4` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m7-4) [completed 2026-11-14; `87a52e7`]

## A count notification on Windows is a lock the system breaks, 2026-11-14

On Windows over the operating system's own filesystem, the file-based implementation's
`CountNotification` is a lock the system breaks when a writer renames a fresh count over the one
published, as canopy's design states it (canopy's DESIGN-NOTES.md, "A change to the coordination state
is delivered as a notification")[^m7-7]. A registration holds no thread and samples nothing while it
waits: the break is an I/O completion and the deadline a timer, both on the thread pool.

- **The lock is a read-and-handle-caching oplock**, requested with `FSCTL_REQUEST_OPLOCK` on a handle
  opened for overlapped I/O that shares read, write and delete, and bound to the pool's I/O. A read
  oplock alone is not broken by a rename over the file, which was measured; the handle-caching one is,
  from read-and-handle to read.
- **The break holds the renaming writer until it is answered.** The holder answers it in the
  completion, with the same control acknowledging at level none, which completes at once and lets the
  rename go on. A holder that does not answer -- a process whose pool cannot run callbacks, such as one
  stopped in a debugger -- delays the writer's publication until it closes the handle or the system's
  break timeout passes. This is the price of being notified and not polling, and it contradicts the
  property that a reader never stands between a writer and its publication, so
  `FileFactory::polled` makes a factory's participants take the poller alone.
- **The break comes before the rename finishes**, so a registration whose lock broke samples again on
  pool timers, from 250 microseconds and doubling, up to six samples and no later than its deadline,
  and rings once the count differs or the samples are spent. A break can also be caused by access
  outside this process; that ring is an allowed early hint, and the caller's resample is what keeps
  it from changing correctness.
- **The lock must be on the published file.** After it is granted the file it is held on is compared
  with the one now at the count's path, and the count is sampled again; if either differs, the
  registration goes to the poller, because a rename between the open and the grant would leave a lock
  nothing breaks.
- **The poller takes the registration, unchanged, wherever this form cannot be made**: the factory
  polls, the filesystem is not the system's, the count has no file yet (the first publication renames
  into a name nothing holds, which breaks nothing), the lock is not granted, the deadline has passed,
  or the count has moved.
- **An abandonment rings the registrations it leaves**, since nothing breaks for a participant whose
  own operations are refused and the caller must meet the refusal; the participant keeps a weak list of
  them for it.
- **A notice dropped from inside its own ring releases its lock and timer on a thread of its own**,
  because releasing them waits for their callbacks, and the ring is one.
- **The lock is outside the seam.** It is made on the system's own file, as `Vfs::open_output` is, so a
  `FaultyFs` rule does not reach it; the seam says whether it applies with `Vfs::is_os_filesystem`.

Which form a store uses is the caller's, by the factory it gives canopy's `StoreOptions`; nothing
further is scheduled.

[^m7-7]: `M7-7` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m7-7) [completed 2026-11-14; `87a52e7`]

## A failed first registration records possible incompleteness, 2026-11-14

Registration is best-effort, so a failure before an entry is obtained can leave an attached
participant absent from the registry. The file implementation attempts to record overflow for
that failure as it does for a full registry, and returns the original registration error. A
failed update of an existing entry leaves that entry's payload and membership intact and does not
mark overflow merely because the update failed. The marker remains until the host restarts.

Recording overflow is itself fallible: a filesystem that refuses both writes cannot communicate
the missing membership to an independent listing. The attachment remains valid and the original
error remains available to its caller. Tests inject failures during directory creation, claim
and liveness locking, and payload writing while checking both retained tiers and incompleteness.
This behavior supports store attachment[^m8-2]; it changes neither admission nor registry lock order.

[^m8-2]: `M8-2` in [canopy's COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m8-2) [completed 2026-11-14; `87a52e7`]

## Recovery discovery lends a read-only inspection, 2026-11-14

> **SUPERSEDED in part, 2026-11-18, by "Three failures, two events: a panic, a process ending, a
> host restart" below.** An inspection that unwinds ends the participant, which releases the probe.

> **SUPERSEDED in part, 2026-11-18, by "Sixth review fixes: an unidentified boot, inspection
> under abandonment, the reported fence, joining an ending epoch" below.** An abandonment of the
> participant waits for an inspection in progress, so the inspection must not call into its own
> participant. The rest of this decision stands.

`RecoveryDiscovery::discover_recovery_with` invokes its inspection only when its probe holds
free writer exclusion, before releasing that probe. The inspection may read caller-owned
recovery records but must not mutate or acquire exclusion. Held exclusion skips inspection;
without a state directory there is no probe to lend, so it skips inspection there too.
Ordinary discovery uses an empty inspection and retains its existing result and no-mutation
contract. An inspection that unwinds releases the probe through its guard.

This lets canopy report its root work list in the same observation that establishes no live
writer owns it. No owner record is written and no generation is advanced by the probe.
The turn-taking implementation is tracked in canopy's [CHECKLIST.md](../canopy/CHECKLIST.md).
Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#discovery-inspection).

## Test support supplies a distinct file coordination implementation, 2026-11-14

The opt-in `test-support` feature makes `FileFactory::alternate` available to process fixtures.
That factory has its own implementation identity and creation exclusion, while preserving the
file coordination contract and layout of its other state. `FileFactory::new` retains its canonical
identity and layout. A root reserved through one factory cannot be attached through the other.

This is a test capability, not an identity override on the canonical factory. The process-level
refusal is exercised by the writer fixture; the work is tracked in canopy's
[CHECKLIST.md](../canopy/CHECKLIST.md). Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#alternate-process-factory).

## Incremental upgrade conversion retains the admission gate, 2026-11-14

`Attachment::begin_conversion` unregisters and releases shared tiers, then returns a conversion
whose gate and tier polls never wait for a lock. Granted holds remain owned until the conversion
finishes or is dropped; a failed poll releases them. The selected safety judgment cannot change
after tier acquisition begins. A completed conversion transfers those holds to an upgrade while
retaining its gate, and `Upgrade::admit_readers` releases it only for reader-safe upgrades.

The blocking `Attachment::upgrade` and the incremental path remain separate specified primitives:
the blocking baseline uses native waits and reopens safe readers before returning; the incremental
path lets its consumer publish admission before explicitly reopening them. Both are retained for
those distinct contracts, not consolidated into polling or retuned for one consumer. This supports
canopy's schema conversion[^m9-4]; rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#incremental-tier-conversion).

[^m9-4]: `M9-4` in canopy's [COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m9-4) [completed 2026-11-14; `bb46904`]

## Shared coordination state belongs to a live epoch, 2026-11-14

The shared-memory path is separate from the file-based coordination backend. Its state is a fixed
layout of aligned atomic words in an unnamed file-backed mapping, with `memmap2` providing the
native mapping because that facility matches the owned shared-access and lifetime contract. The
mapping's file has a name reserved to coordination; callers never truncate or remove it while an
epoch has participants. Separate setup and liveness lock files keep data outside locked spans.

An initializer holds setup exclusively, probes liveness exclusively and retains that probe while
it creates or recreates state. It clears trust and ownership, sets the recovery fence and publishes
the ready format only after the shared words are initialized. It records the host boot durably,
then exchanges the exclusive liveness probe for its own shared liveness while retaining setup.
Concurrent openers therefore cannot see an initialization gap as a live trusted epoch. Native
file-backed state deliberately survives mapping closure, but absence of any liveness holder makes
its prior trust unusable. A damaged inactive instance or mapping is recreated untrusted; a damaged
live instance or mapping is refused without destructive repair.

The boot record, a missing last participant, incomplete initialization and an unknown state format
are independent reasons to require recovery. An unknown boot is never vouched for. Abandonment
releases only that participant's liveness and refuses its later operations; ownership and shared
records remain for recovery. An in-flight diagnostic keeps liveness serialized with abandonment,
so a recreated mapping cannot undercut a read through its previous participant.

MemFs uses shared atomic words keyed by the instance identity and modeled boot. Its word storage
is retained only by participants, and a recreated epoch is fenced just as a native one is. Tests
separate last-participant exit, host restart, injected initialization failure and loss of the last
real OS process. The ordinary file backend remains independently selectable.
This state foundation is recorded in canopy's
[COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m10-1). Rationale
is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#shared-state-epochs).

## Shared writer holds preserve recovery evidence, 2026-11-14

A shared writer holds the specified VFS exclusion lock and retains its participant's mapping and
liveness. Its resource table releases every owned lock on abandonment without clearing ownership;
dropping the original participant does not release resources an outstanding hold still owns. The
owner is a nonzero acquisition-generation token. Acquisition and release meet on that one word
with acquire/release RMWs, so a new acquirer observes the predecessor's publication without
depending on incidental OS-lock or code-generator ordering. Abandoned ownership fences the root
before the record is replaced. Generation and hold identities advance without wraparound.

The opening count raise is an acquire/release RMW before any effect, and nested work raises only
once. **UNRESOLVED-MODIFICATION-EVIDENCE** means that an unresolved inner ending fences every
participant and preserves odd parity for the whole logical modification; a settled outer ending
cannot erase it. An open modification's dropped hold preserves recovery evidence. Ordinary work
is refused behind the fence, and only completed recovery publishes a trusted even count and
clears the fence. Count or nesting exhaustion is an explicit `CoordError::Exhausted`, not a reused
generation or count; an opening is refused if its closing raise cannot be represented.

The same evidence rule belongs to the established file path. If its fence publication fails, a
release leaves ownership in place rather than erasing the only record that requires recovery.
Its native-wait and file-publication mechanisms remain separate from the shared implementation;
these are correctness repairs to the specified contract, not a new discipline or consolidation.

Discovery's free-exclusion probe is owned by RAII and advances no root generation or record,
including when the inspection panics. A nonchanging owner RMW supplies the same observation
ordering as acquisition. A live holder is not reported dead. The virtual filesystem's changed
boot rejects old holds before any later effect; explicit abandonment remains the separate modeled
process-death action. Native mapped words use a mutable pointer captured before sharing, and
that mapping's fixed lifetime bounds every atomic reference. Invalid shared headers cannot be
vouched for merely by completing a count transition.

This work is the writer/fence/generation part of the shared-memory milestone[^m10-2]. Rationale is
in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#shared-writer-evidence).

[^m10-2]: `M10-2` in canopy's [COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m10-2) [completed 2026-11-14; `e0500f8`]

## Shared admission and registry retain one resource lifetime, 2026-11-15

Admission holds the gate shared, then the reader tier shared, releases the gate and takes the
writer tier shared for write access. Each tier is a distinct OS-lock file, owned by the same
participant resource table as writer exclusion, so death releases every held tier independently
of mapped bookkeeping. A conversion unregisters and releases its shared tiers before acquiring
the gate exclusively. The native blocking conversion remains distinct from incremental polling;
polling retains partial acquisitions and cancellation drops them without reacquiring attachment.
Safe polling keeps reader admission closed until its consumer explicitly admits readers; unsafe
conversion retains the gate and reader exclusion through completion. A changed safety choice is
refused and releases the partial holds.

Registration belongs to those same attachment/upgrade handles. Mapped slots carry the token,
declared tiers and immutable payload reference; arbitrary opaque payload bytes live in fresh
files, so no fixed buffer silently narrows the contract. Every registration and inspection holds
an entry's nonblocking claim lock, and its registrant retains exclusive liveness from before
publishing the slot until unregistering. A listing proves liveness under that claim, counts
claimed/unreadable slots unknown and takes no attachment tier. Updates publish a new payload
before changing its reference, retain their token, and leave the previous payload intact on
failure. Unregistration removes the entry before releasing tiers; an abandoned registrant neither
updates nor erases a reuser's slot. Stale mapped tokens refuse updates.

The persistent epoch ordinal and checked registry sequence prevent reuse of a token on that
root across last-participant exit. The model's in-process instance is minted again only when
exclusive liveness proves a fresh epoch, so copied files in an independent filesystem cannot
alias live word storage. Exhausted or malformed epoch identity is refused rather than reusing
an earlier registration identity. Registry capacity exhaustion leaves an attachment unregistered
and marks membership incomplete; a failed first registration also attempts that mark without
replacing its own error. The incomplete mark survives epoch recreation until a recognized host
restart. Only an initializer with exclusive liveness removes dead-epoch payload artifacts.

Admission and registry are one work item because `Attachment` and `Upgrade` both require real
`Registrant` behavior. Neither interface is implemented by a placeholder while its other half
waits. Native process tests retain a registered reader while an unsafe conversion waits, then
kill it and require both tier release and refusal to report its old record as live. The coupled
work is tracked by canopy's shared-memory milestone[^m10-3], with rationale in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#shared-admission-membership).

[^m10-3]: `M10-3` in canopy's [COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m10-3) [completed 2026-11-15; `e0500f8`]

## Shared count sampling and notifications expose the whole contract, 2026-11-15

`SharedFactory` makes a lazy participant whose construction changes no root data or coordination
state. First use checks any creation reservation's implementation identity before initializing
the shared epoch. Its separate creation exclusion and stable `acadia-shared-v1` identity use the
owned reservation wire format: opaque canonical inputs, creation nonce and implementation. Root
creation reads before and after exclusion, resumes only identical inputs and publishes the marker
last; confirmation refuses foreign reservations before relying on shared state. Creation locks
belong to the participant's abandonment table, and callbacks cannot finish a later artifact after
abandonment. Initialization never makes abandonment wait behind a blocked initializer.

Sampling is one acquire/release RMW on the mapped count, with no writer lock, syscall or composite
record on the native fast path. Its release ordering retains the read-before-sample bracket and
its acquire ordering retains the sample-before-read bracket; only an exclusion holder changes the
count's value. Untrusted epochs begin odd and only completed recovery admits a trusted even count.
The virtual backend additionally rejects a modeled old boot, because its old process objects can
still exist in the test after the model's power loss.

One shared-backend poller per process samples outstanding registrations, with independent bounded
backoff and a wait while none are outstanding. It rings once for changed count, deadline or failed
sampling, withdraws registrations on notice drop and contains callback panics. Callbacks and retired
registrations are dropped outside the poller mutex. No registrant dedicates a thread; default file
notifications and their Windows oplock path remain independent implementations of the same contract.
Real process tests require a child publication to change the parent's mapped sample and ring its
notice, rather than treating a timer ring as evidence of publication.

Generation ranges are reserved durably at epoch creation and renewed only when a live writer
exhausts its current reservation. The ordinary acquisition remains atomic mapped bookkeeping,
but cold epochs begin beyond every previously reserved generation. The bounded range record is
atomically replaced, checked with its complement and never reused after malformed identity or
exhaustion. This preserves the generation contract across loss of the last participant rather
than making a consumer infer cache identity from the current implementation's trust behavior.

Public-interface conformance runs the same creation, count, ownership, admission, registry and
notification cases against canonical file, alternate file and shared implementations over MemFs,
OsFs and FaultyFs. **ATOMIC-REGISTRY-PAYLOAD-UPDATE** means that a failed replacement preserves the
prior live payload and token. A torn-write control exposed the file path's in-place update; its
source repair publishes a fresh record by atomic rename under the existing claim lock, without
changing its registry lock discipline or replacing the file baseline. This whole-contract
completion is the count/factory work[^m10-5]; rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#shared-whole-contract).

[^m10-5]: `M10-5` in canopy's [COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m10-5) [completed 2026-11-15; `e0500f8`]

## Coordination cost and independent backends, 2026-11-15

The raw public-contract comparison measures sample batches and closed writer loops in four real
processes, alternating backend order across replications. The measured sampling interval excludes
warm-up and the handoff interval excludes process setup; it includes acquisition, ownership and
generation bookkeeping, modification opening/closing and release, but no document work. Each
completed turn is checked against its acquisition generation and modification count, so a timing
report cannot silently omit a turn or count raise. The Windows run uses the Windows filesystem;
the Linux run builds and executes from the native ext4 checkout with data and artifacts there,
not through the Windows-backed mount.

The shared backend reduces sampling cost by eliminating the per-sample file open/read and reduces
raw writer handoff cost by keeping ownership, generation and count transitions in mapped words.
Both platform comparisons observe that reduction without a lost generation, completed turn or
count raise. This finding is about the coordination mechanism, not end-to-end transaction latency:
the store's journal and document syncs remain their own costs. Finite closed loops cannot establish
a stationary tail or a fairness promise, and exclusion remains unordered in both implementations.

Store-level process checks exercise interleaved logged/unlogged writes, snapshot visibility, death
at each durable writer boundary and interrupted schema migration resumed by a target process.
Canonical file and shared processes refuse each other's roots before changing their reservation;
their admission identity is part of correctness, not an optional benchmark setting. The common
strict deadline-only multi-registration control uses the polled primitive, because default Windows
oplocks can deliver permitted early hints. Default notifications remain covered as hints whose
consumer samples again rather than inferring the changed condition from callback time alone.

The speculative path's merge-or-delete decision is **retain both implementations independently**:
the file backend remains the specified default baseline, and the shared factory is explicit opt-in
with its own root identity and epoch semantics. Its common contract and native process checks prove
the separate path without authorizing a collapse of the established one. The benchmark and public
process evidence are the final shared-memory milestone work[^m10-6]; commands and raw report schema
are in [README.md](../canopy-lock-holder/README.md#coordination-implementation-comparison), and
rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#coordination-cost-comparison).

[^m10-6]: `M10-6` in canopy's [COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#m10-6) [completed 2026-11-15; `e0500f8`]

## Sealed native wait capabilities on both platforms, 2026-11-15

The signal owner can lend a native wait capability that safe code cannot use to change its level.
Windows lends acadia's owned `SealedWaitOnlyEvent`, whose only safe constructor is
`EventSignal::sealed_wait_only` and therefore records manual-reset provenance; Linux lends
acadia's owned `SealedWaitOnlyFd`, a duplicate eventfd retained through clones. Neither sealed value offers safe
borrowed/raw-handle or descriptor extraction, ownership conversion, or an I/O interface. Debug
output exposes no numeric target identity. Opaque mixed-wait objects retain that same boundary.
The owner and any previously retained unsealed alias remain able to control the signal.

The safety profile is the type boundary, not platform access rights. Linux eventfd duplicates have
no wait-only kernel access mode: reading drains the level and writing raises it. Only the explicit
unsafe `as_waitable_fd` borrow can expose that descriptor, with a contract forbidding I/O, close,
flag changes and exposure of derived duplicates to mutating code. Windows' published unsafe
borrow applies the corresponding wait-only restriction to handles. Safe single/mixed waits observe
readiness without consuming the signal. Linux's sealed watch registers with the existing epoll
service and never lends a descriptor to its callback; Windows sealed thread-pool activations
expose rearming but no safe handle route.

Unsealed signal APIs remain distinct lower-layer capabilities: EventSignal's event/handle and
wait-only APIs, EventFdSignal's AsFd and Signal control operations are retained. Sealing a lent
value is not a reason to remove the owner's platform surface. The doorbell keeps the mutable
owner private and only lends sealed capabilities safely. Compile-fail tests pin extraction routes,
while kernel tests pin level preservation, mixed readiness, clone lifetime and service callbacks.
This is the native-wait capability work[^g-2], with rationale in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#sealed-native-wait-capabilities).

[^g-2]: `G-2` in canopy's [COMPLETED-CHECKLIST.md](../canopy/COMPLETED-CHECKLIST.md#g-2) [completed 2026-11-15]

## The shared implementation announces its steps to a test-support hook, 2026-11-15

canopy's conformance replay holds each process before each step of the coordination model and
compares the contract's state after it ([canopy's DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md)
"The contract's writer actions in the code"). The file-based implementation's steps are
filesystem calls, which the replay sees through its `Vfs`; the shared implementation's change
shared words, which it does not. So, with the `test-support` feature, the shared implementation
announces each such step before it acts[^ac-5]:

- **`SharedFactory::with_hook(hook)`** makes participants that call `StepHook::before` with a
  `SharedStep` before each step that changes the words, named for the model step it begins:
  setting the fence on acquiring, replacing the ownership record, reading and publishing the
  opening raise, reading and publishing the closing raise, the fence an unresolved operation sets,
  publishing the recovered count, clearing the fence, and clearing the record on release. A nested
  operation announces nothing, as it changes nothing. A hook may hold a step for as long as it
  likes. The announcements compile to nothing without the feature, and a factory without a hook
  is the ordinary one.
- **`inspect(vfs, root)`** reads the trust, fence, owner, generation and count words as one
  reading finds them, taking no lock and changing nothing, and finds none while no participant of
  the current boot has made them. On `MemFs` it finds the in-process words a participant of the
  same boot made; over the operating system's filesystem it reads the mapped file.
- **An epoch ends with its last participant.** A participant that dies or detaches while no other
  is attached ends the words' epoch, and the next participant begins an untrusted, fenced one. A
  dead holder's record therefore outlives it only while another participant keeps the epoch, which
  the replay must take into account wherever every process of a trace has ended.

[^ac-5]: `AC-5` in [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md#ac-5) [completed 2026-11-15; `dfcd5be`]

## MemFs durability reference and replay, 2026-11-17

- **The reference separates live names, durable names and file data.**
  [MemFsDurability.tla](spec/MemFsDurability.tla) assigns every path an absent, directory or
  inode-tagged file node in both live and durable trees. File fsync advances data for one inode;
  directory fsync advances direct names and any carried directory subtree, not file contents.
  Crash replaces live names and readable bytes with the durable projection.
- **Carried directory state is part of the contract.** A directory moved after its contents became
  durable retains a snapshot at the destination even if the old parent is synced first. A directory
  standing where the durable path still names a file stores synced contents in a carried snapshot
  until its parent names the directory. Nested carried contents survive only when the relevant
  parent snapshot is refreshed; the root snapshot keeps descendants that no direct child sync owns.
- **Rename may leave two durable file names for one inode.** File rename is atomic in the live
  tree but directory durability is independent. A cross-directory move requires the destination
  parent to be synced to name the new entry and the source parent to be synced to remove the old
  one. Syncing the destination parent before the source parent leaves both names after a crash,
  both referring to the same inode. The reference does not
  require deduplication or directory-sync ordering across parents.
- **Unnamed descendants are lost precisely at the unsynced link.** Syncing a directory's own
  contents does not name that directory in its parent. A crash therefore retains an explicitly
  named ancestor while dropping descendants whose containing directory name was not synced.
- **The model is checked through a replay bridge.**
  [mem_model.rs](src/tests/mem_model.rs) drives MemFs through the same named actions and audits inode
  references after every step. It checks the four historical defect shapes and normal file, name,
  directory, rename and removal traces. Scenario witnesses prove the expected states are reachable;
  controls and probes make file-data, name, carried-snapshot and crash errors fail
  `ScenarioExpected`.

## MemFs directory removal in the durability reference, 2026-11-17

- **Removing a directory changes only the live tree and the carried snapshots.**
  [MemFsDurability.tla](spec/MemFsDurability.tla) models `remove_dir` as `RemoveEmptyDir` and
  `remove_dir_all` as `RemoveTree`. Both leave the durable tree to the parent's next directory sync:
  a crash before that sync restores the whole removed subtree, and a crash after it loses the whole
  subtree. `RemoveTree` empties every live path beneath the removed directory in one step, so the
  live tree never names a child of a missing directory.
- **Removal discards the carried snapshots at or beneath the removed path.** A snapshot carried by a
  directory that was moved, or that stands where the durable tree still names a file, describes
  that directory's contents. Once the directory is removed the snapshot describes nothing, and a
  directory created later at the same path must start empty rather than adopt it. This holds for
  an empty-directory removal too, because the snapshot outlives the live entries it was taken from.
  `MemFs` does the same through `drop_carried_under`.
- **Scenarios, controls and replay cover each rule.** [MemFsScenarios.tla](spec/MemFsScenarios.tla)
  witnesses an unsynced recursive removal undone by a crash, a synced one surviving it, and a
  moved directory recreated empty after either kind of removal. Controls that keep the carried
  snapshot, leave descendants behind or make the removal durable without a sync each fail, and the
  probe corpus catches each one. [mem_model.rs](src/tests/mem_model.rs) replays the four scenarios
  through `MemFs`.

## Review fixes: stale staging names and abandonment during a change, 2026-11-17

- **A publication's staging name being taken never fails it.** `OsFs::publish_new` stages under
  `<name>.publishing.<process id>-<counter>`, so a sibling can be left by a crashed process whose
  id this one reuses, with its counter restarted. A taken staging name is skipped for a fresh
  one, a bounded number of times, and is never removed: in another process-id namespace it may
  belong to a live publisher. Running out of names fails as `Other`, never `AlreadyExists`, which
  is the answer that the target itself is taken.
- **An abandoned file-based participant changes nothing after `abandon` returns.** Every change
  the file-based implementation makes to a record goes through `FileCoordination::publishing`,
  which holds the participant's table of holds for its duration and refuses once the participant
  is abandoned; `abandon` takes the same table. An abandonment therefore waits for a change in
  progress and, once it returns, no further change lands, as for a dead process whose locks may
  already be another participant's. A release whose bookkeeping races an abandonment reports
  nothing, as a death does. The shared implementation's held-resource guard gives the same
  property. A test harness that parks a call inside a change must make that call fail before it
  abandons the participant, or the abandonment waits for it forever.

## Second review fixes: lock-free sampling, MemFs naming and lock checks, 2026-11-17

> **SUPERSEDED in part, 2026-11-17, by "MemFs marks travel with what they describe; empty lock
> ranges; the poller retires outside its lock" below.** A rename does not copy the moved
> directory's unnamed marks to the new path; they travel with its carried snapshot and apply when
> it is materialized. The rest of this decision stands.

- **A file-based sample takes no lock.** The abandoned flag sits beside the table of holds as an
  atomic, set only while the table is held. `alive()` reads it without the table, so a sample --
  promised to take no lock and wait for no writer -- never waits for a change its own participant
  has in progress; `publishing`, `take_lock` and `abandon` read or set it under the table, which
  keeps an abandonment serialized with every change.
- **File-based creation checks liveness around each artifact**, as the shared implementation does,
  so a creation whose participant is abandoned while an artifact is made stops there.
- **MemFs names a moved directory's descendants by its snapshot.** A directory sync marks a path as
  having no durable name only when the durable tree lacks it after the carried snapshots above it
  are materialized, so syncing a descendant of a moved directory and then its parent keeps what the
  move carried. A rename carries the unnamed marks beneath the moved directory to the new path, so
  a descendant never named by syncing the moved directory stays unnamed after the move. Both are
  `MemFsDurability.tla` behaviors, pinned by scenarios and replays.
- **MemFs checks locks atomically with the change they guard.** An operation keeps the lock table
  from its check of the holds until its change to the tree is made; the table is always taken
  before the tree, as taking a lock already did. A lock taken while an operation is checked waits
  for that operation, so a holder never sees its locked bytes change.
- **The shared implementation's in-process model is keyed as MemFs resolves a path** (`..`
  applied, prefixes and `.` dropped), so every spelling that reaches one MemFs directory shares one
  model.
- **Linux `wait_native` reports a dead descriptor.** Readable data is reported first; otherwise an
  invalid, failed or hung-up descriptor is an error, as `wait_native_any` reports it, rather than a
  poll that returns at once until the deadline.

## MemFs marks travel with what they describe; empty lock ranges; the poller retires outside its lock, 2026-11-17

- **An unnamed mark belongs to the directory content it describes.** A rename that carries a moved
  directory's snapshot carries the marks beneath it with the snapshot, keyed by the destination
  path, and they apply only when the snapshot is materialized by a sync. Until then the
  destination's own marks stand, so its old durable contents survive a crash before the parent
  sync, as `MemFsDurability.tla` requires. A sync that replaces a durable directory -- refreshing
  it or materializing a snapshot over it -- drops the marks beneath it before the carried ones are
  adopted, so a mark never outlives the directory it was taken in.
- **A directory sync keeps marks only beneath children that are live directories.** A path whose
  name now holds a file, or nothing, has no descendants for a mark to protect, and a stale mark
  there would drop a file synced in its place.
- **An empty byte range overlaps no lock.** An operation that touches no bytes -- a zero-length or
  end-of-file read, an empty append, a truncation to the same length -- is never refused by
  another process's lock.
- **A rename of a path onto itself resolves its source**, so a missing source or parent fails as
  it does on `OsFs`.
- **The file poller retires registrations outside its lock.** Retired registrations are taken out
  of the state under the lock and dropped, with their rings run, after it is released, because a
  registration's drop may withdraw another notice and take the same lock.

## An identical creator finds the store it asked for, 2026-11-17

`Creation::create`, in both implementations, ends with `Created::Existing` when it finds the marker
under a reservation that names its implementation and records the plan's inputs, at its first
reading or under the creation exclusion. This is canopy's decision ([canopy's
DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "Store creation is idempotent"), and
[Creation.tla](../canopy/spec/Creation.tla) is the model it follows.

- **The marker is made durable before `Existing` is returned**, with its directory entry, as
  `confirm_created` makes it: the marker's creator may have died between making it and making it
  durable, and a caller that goes on to use the store must not lose it to a crash.
- **At the first reading it returns without taking the creation exclusion.** The marker is the
  last artifact and every one before it is durable when it is made, so the store is complete;
  syncing the marker is idempotent whoever holds the exclusion. The model finds no property that
  needs the wait, as it found for an opener.
- **Any other marker is still `AlreadyCreated`**: a reservation of another implementation or
  other inputs, or none, means the root is another store.
- **`reserve` is unchanged.** It reads no artifact and so no marker; a caller that makes its store
  itself decides what a finished one means.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "Finding the store is a success of
create".

## A creation's own publication leftovers are its artifacts', 2026-11-17

`Creation::create`, in both implementations, reads a sibling that `Vfs::publish_new` stages an
artifact in -- the artifact's name, `PUBLISHING_INFIX` and a non-empty suffix,
`is_publication_staging_of` -- as that artifact. A crash during an artifact's publication can leave
one, and `publish_new` gives it no meaning, so it must not make the root read as holding something
creation does not make: that would leave a reservation no later call could finish. Like an
artifact, such a leftover with no reservation still occupies the root, since no creation leaves an
artifact before its reservation.

- **The convention is named once, in the `Vfs` contract**, and `OsFs` builds its staging names
  from it; a test holds every name `OsFs` tries to the recognizer.
- **The model is unchanged.** [Creation.tla](../canopy/spec/Creation.tla) makes an artifact in one
  step that exists or does not; a staging sibling is how a publication reaches that step, which
  the model abstracts away, not something under the root that creation does not make.
- This is what lets canopy publish its marker with `publish_new` while requiring a root that holds
  nothing but creation's own entries (canopy's [DESIGN-NOTES.md](../canopy/DESIGN-NOTES.md) "Store
  creation is idempotent").

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "Recognizing a publication's
leftovers".

## A publication is a move on Windows, 2026-11-17

On Windows `OsFs::publish_new` stages and syncs the bytes as before, then gives the staged file
the target's name with `MoveFileExW` and no `MOVEFILE_REPLACE_EXISTING`. That move fails where
anything has the name, a file or a directory, so the exclusivity of `publish_new` holds, and the
file it publishes has one name. The staging sibling is removed only when the move fails. On Unix
the staged file is still hard-linked and its staging name removed.

- **Why not a hard link on Windows.** A file published as a link whose staging name is then removed
  could not be replaced by a rename for up to about a second, refused with `Access is denied`. The
  holder is outside the process -- reproduced with `std::fs` alone, with nothing of ours holding the
  file -- and is taken to be a scanner of new files; a file made by a rename was never refused. The
  `Vfs` contract therefore promises that a published file can be replaced by a `rename` as soon as
  `publish_new` returns: canopy publishes its marker with `publish_new` and its agent stamps
  replace it.
- **Every open stays at `std`'s default share mode**, which includes `FILE_SHARE_DELETE`, so
  unlink and rename behave as on Unix wherever the process alone holds a file. The exception is
  deliberate: a lock file opened by `open_exclusive` shares nothing, because there the share mode
  is the exclusion.
- A test publishes and immediately replaces a file forty times; with the hard link it failed on
  this host, with the move it has not.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "Moving rather than linking a
publication on Windows".

## Fourth review fixes: markers, plan names, recovery order, foreign roots and MemFs locks, 2026-11-17

> **SUPERSEDED in part, 2026-11-18, by "Fifth review fixes: recovery's commit point, restart
> repair, foreign roots and the marker under abandonment" below.** The file implementation's
> recovery does not record the boot vouched after the count; the shared implementation stores
> `Vouched` before its count; a shared participant checks the reservation on every acquisition
> and attachment, not only at first use; and the marker is published under the guard that
> serializes abandonment. The rest of this decision stands.

A fourth review of the crate, made on 2026-11-17, raised twenty-three findings. Each one that held
was shown by a failing test, or by a model control that a probe catches, before it was fixed; the
work is milestones M22 to M27 in [CHECKLIST.md](CHECKLIST.md). Those that did not hold, or held
only in part, are recorded at the end of this decision.

Creation:

- **Coordination publishes the marker; the maker supplies its bytes.** `ArtifactMaker::marker`
  makes whatever the marker vouches for and returns the marker's bytes, and `make` is never called
  for the marker. Coordination publishes them with `Vfs::publish_new` and syncs the root, in both
  implementations. The marker is therefore complete or absent, which `Created::Existing` and
  `confirm_created` rely on: a maker's own write and sync made it durable but not atomic, and a
  write cut short left a prefix that the next creator found and synced as a finished store.
  Canopy's genesis maker vouches for the store in `marker` and returns the marker's bytes.
- **A plan's names are compared as a filesystem may compare them.** Two names are the same artifact
  when they are equal after Unicode simple uppercase folding, or ASCII folding for a name that is
  not UTF-8, so a plan is portable to a root on a case-insensitive filesystem. A plan is refused
  when an artifact begins with `RESERVED_PREFIX` in any case, checked on the name's bytes so a
  non-UTF-8 suffix does not hide it; when two artifacts fold equal; or when an artifact is a
  publication staging name of another, which a creator would read as that other artifact. A root's
  reading still recognizes coordination's own entries by their exact bytes, since that is how
  coordination spells them.
- **A shared participant abandoned during `reserve` publishes no reservation.** The reservation is
  published under the mutex that serializes `abandon` with creation holds, after checking that the
  hold is still in the table and the participant is alive, as the file implementation's record
  changes are.

Writer exclusion and recovery:

- **The vouched count is recovery's commit point.** [Coordination.tla](../canopy/spec/Coordination.tla)
  makes the state trusted and settled in one step, `RecCount`, and then clears the fence. The file
  implementation publishes the vouched even count, records the boot vouched, then removes the
  fence, and its `trust()` reports the state vouched when the count record is vouched and from this
  boot, whatever the boot record says. A recovery cut short before the count changes nothing a
  reader sees; one cut short after it leaves the state trusted and settled and the fence set, so
  recovery is still required, as the model's state is between `RecCount` and `RecClear`. A sample
  therefore never reads settled beside state that is not trusted. The shared implementation's
  count is a compare-and-swap that changes nothing when it fails, and nothing after it can fail
  before the fence is cleared, so its order is unchanged.
- **Ending a modification that is not open changes nothing.** `NoModificationOpen` is returned
  before the hold's state is touched, so it fences nothing.
- **Discovery on a root with no state directory reports that observation alone.** No holder has
  existed, so there is nothing to probe and no dead holder: it returns at once, untrusted, with no
  fence and no holder that died. Reading the owner afterwards could find a first writer that
  appeared in between and report it dead.
- **No participant uses a root reserved for another implementation.** The file implementation
  checks the reservation's implementation when it takes writer exclusion and when it attaches, as
  the shared one does at first use; an unreserved root is allowed, for the creation path.
  `SharedState::open`, which skips that check, is crate-private.

Identities and durability of the shared state:

- **File registry tokens are never reused within a process.** The count in a token is advanced by
  a checked read-modify-write, and running out is `Exhausted`.
- **The shared state directory's name is durable before any identity is issued from it.** Opening
  always syncs the root after ensuring `.coord-shared` exists, so a retry after an opener that died
  before syncing does not rely on an entry a power loss could remove.
- **The epoch record is replaced whole.** It is written to a staging file, synced, renamed into
  place and the directory synced, so a write cut short leaves the previous epoch, never a torn one
  that every later participant would refuse.
- **A first sample may initialize the shared state.** The sampling contract states the exception:
  a participant's first use initializes the state it samples, which can wait for another
  participant's initialization, never for a writer. Every later sample is one atomic operation.

Notification and fault injection:

- **A burst of due notifications costs linear work under the poller's mutex.** Both pollers turn
  the ringing and quiet identifiers into sets before taking the mutex.
- **Matchers run with nothing locked.** A predicate may use the decorator it is installed in; only
  the chosen rule's call count is taken under the lock.
- **`When::OnCall(k)` fires on call `k` only**, including `u32::MAX`; the call count saturates, so a
  call past the last countable one is no call `k` names.

The backends:

- **`MemFs::truncate` to a length no buffer can hold is refused** with `InvalidInput`, and the file
  is unchanged.
- **`OsFs::metadata` reports a directory's length as zero**, as `Metadata::len` specifies.
- **On Unix, `publish_new` fails if the staging name cannot be removed**, since the file would
  otherwise have two names. The contract states that a failure other than `AlreadyExists` may leave
  the file published whole, as a crash after its publication would.
- **A `MemFs` lock belongs to the file it was taken on.** Holds are keyed by the file's identity,
  so a lock follows its file through a rename, and two names of one file share its locks. A lock on
  a file that a crash erased no longer blocks a file made later at that name.
- **A `MemFs` rename between two names of one file changes nothing**, as POSIX `rename` specifies.
  A crash can leave two durable names for one inode (see "MemFs durability reference and replay").
- **The durability reference marks a removed directory's path replaced.**
  [MemFsDurability.tla](spec/MemFsDurability.tla) gives a directory recreated where one was removed
  no base in the durable tree, so a sync of its parent followed by a crash does not restore the
  removed directory's children. The scenario `remove-tree-recreate-in-place` witnesses it, the
  control `removal-keeps-the-path` and its probe fail without it, and
  [mem_model.rs](src/tests/mem_model.rs) replays it through `MemFs`.

### Findings that did not hold, or held only in part

- **Relaxed counters.** The staging-name counters of `publish_new` and of the file implementation's
  records, and the count in a registry token, only hand out distinct values. Every ordering gives a read-modify-write on one location a total order,
  which is all uniqueness needs, and none of them publishes other memory. The acquire-release
  convention is for atomics that order other data, so `Relaxed` stays.
- **Liveness in `begin_conversion` and `admit_readers`.** The review reported success paths without
  a liveness check. `begin_conversion` releases the attachment's locks and returns a conversion
  whose first poll checks liveness before reporting any lock held. `admit_readers` only releases the
  gate, which an abandonment has already released, so success reports nothing false. The cached
  answers of `gate` and `tiers` did need the check, and have it.
- **A first sample can wait.** The review read it as a broken promise. Initializing eagerly was
  rejected, because a shared participant then touches the root before it refuses a reservation of
  another implementation; the contract instead states the first-use exception above.
- **A partial marker.** The review proposed that coordination wait for the creation exclusion
  before trusting a marker. The defect was in the maker's contract, which promised durability but
  not atomicity, so the fix moved the marker's publication into coordination and left the reading
  unchanged.
- **MemFs locks across a crash.** A test asserted that a crash keeps a lock on a name whose file
  the crash erased. That followed from keying locks by name, so the test was restated: a lock on a
  file that survives the crash is kept, and one on a file the crash erased blocks nothing.
- **An atomic no-replace rename on Unix.** The review suggested one for `publish_new`. It is not
  portable to every filesystem a root may live on (see "A publication is a move on Windows"), so the
  link stays and a failure to remove the staging name fails the publication.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The fourth 2026-11-17 review".

## Fifth review fixes: recovery's commit point, restart repair, foreign roots and the marker under abandonment, 2026-11-18

> **SUPERSEDED in part, 2026-12-26, by "Whole-file locking is the public contract".** The
> `LockSpan` range-bound finding below no longer applies to the public or modeled contract;
> platform-private range mechanics cannot create a range-input surface.

> **Corrected in part, 2026-11-19:** The final-link rule below applies to `metadata` and
> `exists`, not every path operation. A listing describes the link entry; on Unix `rename`
> and `remove_file` act on the final entry without following the link.

A fifth review of the crate, made on 2026-11-18, raised ten findings and two suspicions, five of
them against fixes of the fourth. Each one that held was shown by a failing test before it was
fixed, except where noted; the work is milestones M28 to M31 in [CHECKLIST.md](CHECKLIST.md). What
did not hold, or held in part, is recorded at the end.

Writer exclusion and recovery:

- **Recovery is two steps, as [Coordination.tla](../canopy/spec/Coordination.tla)'s `RecCount`
  and `RecClear` are.** The file implementation publishes the vouched even count, which makes the
  state trusted and settled together, then removes the fence. It does not record the boot vouched:
  a step after the count that could fail on a root with no fence would leave trusted, unfenced
  state behind an error that says recovery is still required. A failure to remove the fence marks
  the hold fenced, so its release leaves the fence.
- **The shared implementation stores `Vouched` before its count.** A sample that reads the even
  count synchronizes with its compare-and-swap and so sees the state vouched; a death between the
  two leaves vouched state with an odd count, which the contract allows and which the dead
  holder's ownership still fences. A failed compare-and-swap restores the previous `Vouched`.
- **An acquisition repairs state from another boot resumably.** It reads the generation, writes it
  advanced, and only then remakes the boot record for this boot. Until the generation is readable
  the record from another boot is what lets the next acquisition read an unreadable generation as
  zero; remade before it, an acquisition cut short would leave every later one refusing the
  generation as malformed for the rest of the boot.
- **A shared participant reads the reservation on every acquisition and attachment**, as the file
  participant does, so one that used a root before another implementation reserved it is refused
  after.

Creation:

- **The marker is published under the guard that serializes abandonment.** `make_artifacts` takes
  the publication from its implementation: the file implementation publishes through `publishing`,
  which `abandon` waits for, and the shared one under the creation table `abandon` clears, with the
  creation's hold still in it. No marker is published once `abandon` has returned, as no
  reservation is.
- **Plan names fold by the Unicode simple uppercase mapping.** `char::to_uppercase` is the full
  mapping; where it is several characters the simple mapping is the character itself, except for
  the Greek letters with ypogegrammeni, which map to their titlecase letters. `simple_uppercase`
  supplies those, so every pair a case-insensitive filesystem compares equal is a duplicate.

The backends:

- **`metadata` and `exists` follow symbolic links; `read_dir` does not.** The `Vfs` contract
  states it: every path operation resolves a link, so a store root that is a link to a directory is
  a directory, while a listing names entries without resolving them and reports a link as
  `FileType::Other`. A Unix test pins both.
- **`OsFs::read` and `read_at` of a directory fail as `IsADirectory` on Windows**, where opening a
  directory as a file is refused with access denied; the contract names the kind, and the
  conformance case no longer accepts `PermissionDenied`.
- **A Linux range lock converts its offsets checked.** `LockSpan` bounds a range to `i64::MAX`,
  which a 64-bit `off_t` holds; a platform with a narrower one refuses the lock rather than locking
  other bytes.
- **`MemFs` drops a replacement mark once the path's absence is durable.** A directory sync that
  makes a child durably absent removes the marks at and beneath it, unless a carried snapshot is
  there, so creating and removing names does not accumulate marks.
- **A `MemFs` read refused by a lock copies nothing.**

### Findings that did not hold, or held only in part

- **`metadata` should describe a link itself.** The review read the entry taxonomy as requiring
  it. Canopy's `Store::init` asks `metadata` whether a root is a directory, and a root reached
  through a link must be one, so the contract was made explicit instead of changed.
- **Swapping the shared stores only reverses the discrepancy.** It reverses it to vouched state
  with an odd count, which the sampling contract permits: an odd count is never mistaken for a
  settled one.
- **A shared participant can still be granted exclusion on a root another implementation reserves
  while it holds exclusion.** Implementations share no lock by design (see "Creating a root
  through the file-based implementation"), so no check made by one can serialize with another's
  reservation. A root's implementation is settled by its reservation before operational use:
  canopy confirms creation before it acquires. Checking on every call closes the case the review
  found, a participant that used the root before the reservation existed.
- **No deterministic test pauses between the shared recovery's two stores.** The step hook's
  vocabulary has no step there, and adding one is a change to an interface agreed with the
  engineer; the order is argued above instead.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The fifth review, 2026-11-18".

## Sixth review fixes: an unidentified boot, inspection under abandonment, the reported fence, joining an ending epoch, 2026-11-18

A sixth review of the crate, made on 2026-11-18, raised eight findings and one suspicion. Each one
that held was shown by a failing test before it was fixed; the work is milestones M32 to M35 in
[CHECKLIST.md](CHECKLIST.md). What did not hold, or held in part, is recorded at the end.

Recovery and discovery:

- **A vouched count names its boot.** The file implementation refuses to publish a vouched count
  where the filesystem cannot identify a boot, as it refuses to record the boot vouched, so a
  recovery there fails, changes nothing and leaves ordinary work refused. A count published
  without a boot could never be read back as vouched, so a recovery that published one would
  report success over state no participant trusts. The shared implementation refuses the same
  case before it changes anything.
- **An abandonment waits for a discovery inspection in progress.** Both implementations run the
  inspection under the guard `abandon` takes -- the file implementation's table of holds through
  `publishing`, the shared one's hold table with the probe still in it -- so the probe is not
  released, and no writer acquires, while the inspection runs. The inspection must therefore not
  call into its own participant, which the contract states.
- **Discovery reports the fence as it is.** The shared implementation reported a fence wherever
  the count was odd; `RecoveryNeed::fenced` says whether the fence is set, and a holder that died
  mid-modification is reported through `holder_died`, which already makes recovery required.
  A contract case holds both implementations to it.

Shared state:

- **A participant joining an epoch that ends while it joins decides again.** Over `MemFs` the
  epoch's words live only as long as a participant does, so a joiner that finds them gone after
  its liveness probe saw a participant opens again from the start, now as the first. A native
  joiner holds the setup lock from its probe to its join, so no initializer runs between them and
  it joins the words the last participant left, as it would had it joined just before that one
  left.
- **An abandoned participant records no incomplete membership.** The best-effort record a failed
  first registration leaves is published under the hold table `abandon` clears, and only while
  the participant is alive.

The backends:

- **`MemFs` drops replacement marks inside a carried directory too.** A sync into a carried
  snapshot prunes the marks for children it made absent there, as a sync of the durable tree does.
- **`OsFs::read_at` reserves its buffer fallibly**, so a range larger than memory can hold is
  `StorageFull` rather than an abort.
- **`OsFs::remove_file` of a directory fails as `IsADirectory` on Windows**, which refuses it with
  access denied; the conformance case asserts the kind.

### Findings that did not hold, or held only in part

- **A failed fence removal leaves discovery and the recovering hold disagreeing.** On a root with
  no fence, a recovery whose fence removal then fails leaves state that is trusted and settled,
  with no fence, while its writer still holds exclusion. That is the state
  [Coordination.tla](../canopy/spec/Coordination.tla) is in between `RecCount` and `RecClear` when
  no fence was set, and discovery reports what the model reports there: no recovery required,
  since the writer is live. The hold refuses its own ordinary work, and its release sets the
  fence, so the failure is never lost. Skipping the removal of an absent fence, which the review
  proposed, is the change canopy's replay refused on 2026-11-18.
- **Joining a native epoch whose last participant leaves.** As above: the setup lock serializes
  the join with any initializer, so the joiner continues the epoch rather than finding a gap in it.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The sixth review, 2026-11-18".

## Seventh review fixes: shared discovery probes, the fence as reported, opening under abandonment, the notification poller, 2026-11-18

> **SUPERSEDED in part, 2026-11-18, by "Eighth review fixes: a hold from an ended boot, the
> recovered count, a missing generation, mutexes free of filesystem calls" below.** An opening also
> holds the participant mutex while it makes the state directory and the setup lock, before its
> wait, so nothing an opening does reaches the disk once `abandon` has returned. The rest stands.

A seventh review of the crate, made on 2026-11-18, raised seven findings and one suspicion. Each
one that held was shown by a failing test before it was fixed, except where noted; the work is
milestones M36 to M39 in [CHECKLIST.md](CHECKLIST.md).

Discovery and trust:

- **A discovery probe takes the writer lock shared.** Writers take it exclusively, so a probe that
  gets it still shows no writer is alive and still keeps one from acquiring while the observation
  and its inspection run; two probes no longer exclude each other, so one discovery in progress never
  makes another report a dead holder as a live one. In both implementations.
- **The fence reported is the fence word.** `RecoveryNeed::fenced` and `Acquired::fenced` in the
  shared implementation read the fence word itself; `StateSnapshot::fenced` stays the diagnostic
  that also counts untrusted state, and it is what refuses ordinary work.
- **A shared participant that cannot identify its boot samples odd.** It can vouch for nothing, so
  its sample is the count with its low bit set; the sample is still one atomic read-modify-write.

Opening the shared state:

- **A joiner that cannot find a live epoch's words fails.** Over `MemFs` the words are found by the
  boot and instance; a joiner whose lookup misses probes the liveness lock again, under the setup
  lock it still holds, and opens again only if no participant remains. A live epoch whose words it
  cannot find is an error, never a reason to retry or to initialize over it.
- **An abandonment waits for an opening's durable work, never for its wait.** An opening takes a
  participant mutex once it holds the setup lock, checks there that its participant is not
  abandoned, and keeps the mutex until it returns; `abandon` sets its flag and then takes the
  mutex. So an abandonment does not wait behind an opening blocked on another participant's setup,
  and once it returns that opening changes nothing on disk.
- **Registering a shared notification makes no filesystem call under the poller's mutex.** The full
  liveness check, which on a backend other than the operating system's reads the boot identity, is
  made before the mutex is taken; under it, only the abandonment flag is read. A filesystem whose
  operation drops a notice therefore cannot stop the poller.

`MemFs` and the file registry:

- **A rename never carries a file as a moved directory's snapshot.** A directory made where a moved
  ancestor's snapshot still holds a file is a new directory; moving it on carries nothing from that
  snapshot.
- **A live registry entry whose record cannot be read is unknown.** Once an entry's liveness lock is
  refused, any failure to read its record counts it unknown, as a record that does not decode does;
  failures to take or probe the locks still fail the listing.
- **A Windows oplock break whose acknowledgement cannot be issued rings and releases its lock.**
  Closing the handle answers the break as acknowledging it does, so the renaming writer is not held
  until the caller drops its notice. No test provokes the failure, which needs the system to refuse a
  control on a handle it has just completed.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The seventh review, 2026-11-18".

## Eighth review fixes: a hold from an ended boot, the recovered count, a missing generation, mutexes free of filesystem calls, 2026-11-18

> **SUPERSEDED in part, 2026-11-18, by "Ninth review fixes: restart as process end, handoff,
> reservations, carried sync, event and oplock capabilities" below.** `wait_native` takes only a
> manual-reset `EventSignal` capability, not arbitrary event handles, and oplock cleanup has a
> process-wide worker before native registration; if that worker cannot start, registration uses the
> poller rather than granting a lock it cannot close safely.

> **SUPERSEDED in part, 2026-11-18, by "Three failures, two events: a panic, a process ending, a
> host restart" below.** Every filesystem ends the processes a restart ends, so a hold from before
> a restart cannot act after it; the boot check bound to a file hold, and the shared participant's
> boot check over a filesystem that is not the operating system's, are removed.

An eighth review of the crate, made on 2026-11-18, raised nine findings, two of them against fixes
of the seventh. Each was shown by a failing test before it was fixed, except where noted; the work
is milestones M40 to M43 in [CHECKLIST.md](CHECKLIST.md).

File coordination:

- **A file hold is bound to the boot it was taken in.** Over a filesystem that is not the operating
  system's, a restart is simulated and does not end the process that held the lock, and a lock file
  whose name the restart lost can be made again and taken by a successor while the old hold keeps
  the old file. Every step of the hold therefore checks that the boot is still the one it was taken
  in, and refuses as abandoned when it is not: its release drops its lock and does nothing else.
  The check is skipped over the operating system's filesystem, where a restart ends the process.
- **Recovery rounds the count a sampler sees, not the one stored.** An untrusted record samples
  odd whatever it holds, so a never-published count samples `1`; rounding the stored `0` would
  publish `0`, below a sample already taken. The vouched count is the sampled value rounded up to
  even, as `RecoveredCount` in [CoordinationOperations.tla](../canopy/spec/CoordinationOperations.tla)
  rounds `Visible`.
- **A missing generation beside this boot's record is refused**, as an unreadable one is: within
  a boot nothing loses it, so its absence cannot show which generation is next. It is read as zero
  only when the boot record is being remade or the boot cannot be identified.

Shared coordination:

- **No filesystem call is made under a shared participant's mutexes to read the boot.** The boot
  is read before the hold table or the liveness slot is taken, and under them only the abandonment
  flag is read; a filesystem whose boot read calls back into the participant no longer stops it.
  The publications made under the hold table stay under it: that is what makes `abandon` wait for a
  change in progress, and a filesystem that calls back into the participant from one of those is not
  supported.
- **An opening's bootstrap is gated against abandonment too.** It makes the state directory and the
  setup lock file under the participant's opening mutex, then waits for the setup lock, which opens
  the file without making it, and takes the mutex again once the wait ends.
- **A panic while a poller samples a participant is that sample failing.** Both pollers contain it
  and ring the registration, as for any failed sample, and go on serving the others.

Windows and tests:

- **An oplock acknowledgement that fails in either way closes the handle before the ring runs.**
  Closing the handle is the other answer to a break; an acknowledgement refused at once and one
  that completes with an error are both answered so, and the ring runs only after the handle is
  closed, so a ring that waits for the renaming writer cannot hold it. A successful acknowledgement
  completes with status zero, which was observed before the error completion was given meaning. No
  test provokes either failure.
- **`wait_native` on Windows takes a `NativeEvent`.** It is sealed to `Event`, `WaitOnlyEvent` and
  `EventSignal`; a wait on a mutex or a semaphore would take it, which a wait that only observes
  must not. A `compile_fail` example holds the bound.
- **The reservation-abandonment test asserts unconditionally**: that the publication was reached,
  and that `abandon` did not return while it was under way. A revert-probe that published the
  reservation without the guard failed it.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The eighth review, 2026-11-18".

## Three failures, two events: a panic, a process ending, a host restart, 2026-11-18

> **SUPERSEDED in part, 2026-11-18, by "Eleventh review fixes: immutable process views and
> unwind-safe native boundaries" below.** A crash cannot change the identity of an existing
> `MemFs` view. `simulate_restart` returns the distinct successor view; `simulate_crash` ends the
> caller and returns no replacement.

> **SUPERSEDED in part, 2026-11-18, by "Tenth review fixes: abort-strategy notification callbacks"
> below.** `catch_unwind` isolates a callback only in an unwinding binary. The workspace release
> profile uses `panic = "abort"`, so a callback panic in a release binary ends the process and no
> later notification is promised there.

Three failures are told apart, and each is mapped onto one of the two events every formal model
already has: `Terminate(p)`, one process ending, and `Crash`, the host restarting, which ends every
process and releases every lock ([CoordinationBehavior.tla](../canopy/spec/CoordinationBehavior.tla)
`CrashLeavesNoLiveProcess`). No model gains an event; the filesystems and the coordination are made
to behave as the models already say. The decision was reached in
[DESIGN-SESSION-2026-11-18-crash-kinds.md](design-sessions/DESIGN-SESSION-2026-11-18-crash-kinds.md).

- **A host restart ends every process.** Unsynced storage is lost, the boot identity changes, every
  lock is released, a lock wait in progress never completes, and nothing a process from before the
  restart issues takes effect after it. The `Vfs` contract states this for every backend. `OsFs`
  has it from the operating system. `MemFs::simulate_crash` implements it: every process view made
  before the crash is ended -- its locks released, its waits failed, its later operations refused --
  and only views made after the crash act. A crash that loses storage while processes keep running
  is not a state any host reaches, so `MemFs` does not offer one.
- **A process that has ended issues nothing.** The `Vfs` contract states it; `MemFs::abandon`
  implements it by refusing the abandoned view's later operations as well as releasing its locks.
- **A panic that unwinds through a coordination participant ends that participant**, as `abandon`
  does: its locks are released, its records stay as they stand, and it refuses every later
  operation. A guard that keeps bookkeeping (a writer hold, a creation hold, a registry entry, an
  admission or upgrade hold, a discovery probe) checks `std::thread::panicking()` when dropped and,
  if it is, ends the participant instead of releasing cleanly. A participant mutex that a panic
  poisoned ends the participant and refuses with `Abandoned`; a process-wide mutex -- a poller's,
  the shared-state model table -- protects scheduling rather than a participant's state, recovers
  from poison, and says so where it is taken. This is the same for `panic = "unwind"` and `"abort"`,
  so the library is correct under either strategy, and an in-process test can show it.
- **Code acadia does not own is run under `catch_unwind`** wherever acadia runs it on a thread of
  its own, as rings, samples and watch callbacks already are.
- **The workspace's own binaries build with `panic = "abort"`** in release, where a panic is then a
  process ending in fact. A library cannot choose its consumers' strategy and does not try to.
- **The coordination depends on the contract, not on boot checks.** Once every backend ends the
  processes a restart ends, the boot check bound to a file hold and the shared participant's boot
  check over a filesystem that is not the operating system's are removed.

The storage model, [MemFsDurability.tla](spec/MemFsDurability.tla), models no processes or locks,
and its `Crash` is unchanged. The work is milestones M44 and M45 in [CHECKLIST.md](CHECKLIST.md).

## Ninth review fixes: restart as process end, handoff, reservations, carried sync, event and oplock capabilities, 2026-11-18

> **SUPERSEDED in part, 2026-11-18, by "Eleventh review fixes: immutable process views and
> unwind-safe native boundaries" below.** The process view invoking a crash is ended permanently;
> the fresh identity is carried by `simulate_restart`'s returned value rather than substituted
> into an existing value.

A ninth review of the crate, made on 2026-11-18, raised ten findings. All ten held. They are split
across three implementation milestones because the first two exposed the shared crash/process
contract, the next five concern coordination and platform boundaries, and the last three concern
creation, fault injection and a regression test. The crash and panic decision is
"Three failures, two events: a panic, a process ending, a host restart" above.

Restart and stale capabilities (M44):

- **A restart ends every `MemFs` process view.** `simulate_crash` releases every lock, wakes every
  wait with `ProcessEnded`, ends every pre-restart view and gives the controller a fresh process
  identity. A view that has ended refuses every later operation. A wait across a crash therefore
  cannot take exclusion on an inode whose name was lost, and an old registry attachment cannot
  update or remove a successor's entry. The fix is at the filesystem contract, not a boot check in
  each coordination path.
- **The boot comparisons in coordination are gone.** File holds no longer carry the boot they were
  taken in, and shared liveness no longer compares a modeled boot to the epoch. A backend liveness
  observation still reaches the VFS, but the VFS is what ends its process views.

Shared state and boundaries (M46):

- **Opening publishes the `SharedState` before the final opening guard leaves.** `abandon` cannot
  return after liveness was acquired but before the participant knows about the state. It still
  never waits for an opening blocked on another participant's setup lock.
- **A generation renewal requires the reservation it is renewing.** A missing record or one whose
  limit differs from the mapped limit is malformed. Only a first reservation may use zero for an
  absent record, so renewal cannot issue an old generation.
- **A sync follows a carried ancestor even when the durable ancestor is absent.** The carried
  directory is the anchor, so syncing a directory below it cannot materialize a stale file it
  replaced and then fail halfway.
- **`wait_native` takes only a manual-reset `EventSignal` capability.** An auto-reset event or a
  borrowed wait-only handle cannot enter its safe API, because waiting on one can consume the
  level. A `compile_fail` example pins that bound.
- **Oplock teardown has a process-wide worker before native registration.** If the worker cannot
  start, registration falls back to polling. A failed acknowledgement submits handle and ring
  teardown to that worker, which closes the thread-pool I/O object before it invokes the ring; no
  callback-time thread spawn can fail after the oplock is granted.

Creation and fault injection (M47):

- **A NUL in an artifact name is an invalid plan.** It is refused before reservation, publication or
  any native pathname call.
- **A replacement corruption of `read_at` is bounded to the undecorated read's length.** A
  zero-length or past-EOF read remains empty, and a one-byte read remains one byte; whole-file
  `read` corruption keeps its existing unrestricted replacement rule.
- **The marker-abandonment test is synchronized unconditionally.** It joins the abandonment
  worker, requires the publication hook to run, asserts that `abandon` could not return while the
  publication was under its guard, and checks the permitted creation outcome and final marker.

All ten findings held. No finding is recorded as "did not hold". Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The ninth review, 2026-11-18".

## Tenth review fixes: interrupted renewal, participant boundaries and platform capabilities, 2026-11-18

A tenth review of the crate, made on 2026-11-18, raised seven findings. All seven held and are
addressed by M49 in [CHECKLIST.md](CHECKLIST.md).

- **An interrupted generation renewal resumes an exact one-block-ahead reservation.** If the
  durable reservation is the mapped limit plus one block, renewal first syncs the directory and
  adopts that limit. Missing, behind and all other mismatched reservations remain malformed, so
  the recovery path cannot reissue a generation.
- **Participant poison recovery never recursively takes a participant mutex already held.** A
  shared acquisition reads boot identity and snapshots liveness before taking the hold table;
  after poison ends the participant, the abandoned result returns without a second `holds` lock.
- **A shared participant owns abandonment once.** The public participant and every clone of its
  shared state use one atomic flag, so a panic unwinding through a writer, registry, admission or
  creation guard refuses both shared-state and creation operations afterward.
- **A Windows oplock registration has one teardown owner.** Its timer, I/O, ring and cleanup
  sender move under one registration mutex. Notice withdrawal, callback teardown and channel
  failure cannot divide those resources between two callers; native registration failure preserves
  the ring for the poller.
- **A sealed Windows wait capability carries manual-reset provenance.** acadia's public sealed
  event wrapper can be constructed only from `EventSignal`, whose backing event is manual reset;
  reset-mode-blind capabilities from the Windows dependency are refused.
- **A notification callback is contained only when its binary unwinds.** acadia runs callback and
  sample closures through `catch_unwind`, so an unwind-strategy binary survives the panic and may
  deliver later notifications. The workspace release profile uses `panic = "abort"`; there the
  same panic ends the process before containment can run, and the public contract promises no
  later delivery. A library does not override or reinterpret its consumer's panic strategy.
- **`MemFs` crash invalidation is a process-identity prefix.** One cutoff ends every identity from
  every earlier boot without retaining one entry per historical process. Only explicitly
  abandoned identities from the current boot occupy the per-view ended set, and the next crash
  subsumes and clears that set.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The tenth review, 2026-11-18".

## Eleventh review fixes: immutable process views and unwind-safe native boundaries, 2026-11-18

An eleventh review of the crate, made on 2026-11-18, raised nine findings. All nine held and are
recorded as M50 in [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md).

- **A `MemFs` process identity is immutable.** `simulate_crash` ends the caller and discards
  nondurable storage; `simulate_restart` performs that crash and returns a distinct fresh process
  value. `FaultyFs<MemFs>` provides the corresponding policy-preserving successor decorator, so
  callers reopen their higher-level objects through a new view rather than reusing a stale one.
- **State-side abandonment reaches participant-owned creation.** `SharedState` holds a weak route
  to the public participant's creation table. A writer, registry, admission or creation guard
  abandoned through shared state therefore clears an in-progress creation lock even while its
  artifact maker is paused elsewhere.
- **Registry claim locks are unwind guards.** A listing panic ends the file participant and releases
  every hold owned by it; an ordinary return drops only the current claim. No numeric claim can be
  stranded by escaping inspection code.
- **Oplock callback destruction is outside registration ownership.** Notice withdrawal extracts a
  pending ring under the mutex and drops it after unlocking, so a ring destructor may abandon the
  participant and notify its watcher without recursively taking the registration mutex.
- **Native callback context is panic-restoring and sample-failing.** The Windows thread-pool scope
  restores its thread-local callback marker through RAII, contains an escaping callback unwind and
  treats a panicking sample as a failed sample, so its registration rings and later native
  registrations remain usable.
- **A public sealed event can make a sealed thread-pool wait.**
  `SealedWaitOnlyEvent::threadpool_wait` transfers its known manual-reset target into
  `SealedThreadpoolWait` without exposing a raw or reset-mode-blind handle. The test exercises the
  same public constructor a consumer uses.
- **Fault selection and range replacement are borrowed.** `FaultyFs` borrows the selected rule;
  `read_at` copies at most the undecorated result length from replacement bytes and performs no
  full-policy or full-replacement clone for that operation.
- **A lock-wait test proves entry into the wait.** The crash and process-abandonment tests receive a
  positive signal from the conflicting-lock loop while it still owns the lock table, then end the
  process. A removed post-wake check cannot pass by racing a late-starting worker.
- **Interrupted final renewal uses the same saturated next limit as publication.** A durable
  `u64::MAX` reservation is the exact successor of every mapped limit close enough that one more
  block saturates; missing, behind and unrelated values remain malformed.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The eleventh review, 2026-11-18".

## Eleventh review follow-up: teardown ownership and unwind containment, 2026-11-18

A follow-up review of the M50 work raised eight findings. All eight held and are recorded as M51 in
[COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md).

- **Windows callback teardown transfers discarded rings with native resources.** A callback thread
  sends one cleanup object carrying the timer, I/O, and a ring marked either run or discard before
  any user destructor executes. If the worker channel is gone, a separate cleanup thread owns that
  object. Destructor panic is contained after the native callback has no self-wait left to perform.
- **Every file-registry claim is an RAII value.** Registration update, first registration,
  unregistration and listing all keep the same claim guard through VFS/publication work. A panic
  ends that participant and releases the claim; an ordinary return releases it directly.
- **Process-wide pollers discard participant state one item at a time under panic containment.**
  Retired registrations and sampled participant clones may own arbitrary VFS destructors; none can
  unwind the file or shared poller worker and strand its running state.
- **Shared model liveness drops before model words.** `SharedState` declares the live lock owner
  before `words`, so the last ordinary drop releases liveness only after its shared model remains
  discoverable through the field-owning phase and before an opener can observe both conditions as a
  stranded live epoch.
- **Native registration-time samples have the settling sample's failure rule.** A sample panic or
  error at initial oplock registration makes native registration fail closed and returns the ring to
  the poller, rather than unwinding out of `notify`.
- **Windows review tests prove the native source.** The panic observer records that its callback did
  not run on `acadia-coord-poller`, and the withdrawal case asserts the count is not polled after
  registration before teardown begins.
- **Wait-entry failure cleanup releases its blocker before scope join.** The holder is an option;
  missing the positive entry signal releases the lock and then panics, so a regression fails the
  assertion rather than hanging the scoped thread harness.
- **The fault-predicate test uses a weak fixture route.** Its policy can reach the decorator during
  a call, but no strong self-reference survives the worker or test scope.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The eleventh review follow-up,
2026-11-18".

## Final eleventh review fixes: temporary ownership and layer precedence, 2026-11-18

A final M50/M51 review raised five findings. All five held.

- **A process-wide notification worker owns no VFS destruction path without containment.**
  Retired registrations and every temporary participant clone are discarded one value at a time
  under `catch_unwind`. Ordinary sampling return and deadline-expired early exits use the same
  rule, so a VFS destructor cannot end the worker while leaving its running flag set.
- **Participant lock maps are detached from their mutex before destruction.** Shared release,
  public-participant abandonment and shared-state abandonment remove or take owned lock values
  under the mutex, release that guard, then destroy the values. A `VfsLock` destructor may call
  back into the same participant without recursively taking the map mutex.
- **A decorator does not run after an ended wrapped process.** `Vfs::check_process` is the
  backend liveness hook with a no-op default. `MemFs` implements the ended-process refusal;
  `FaultyFs` forwards the check before matching a rule or running an observer. A successor
  process uses the same retained policy because it is a new decorated process view.
- **Oplock withdrawal releases native ownership before user ownership.** Every stopping path
  closes or transfers the timer and I/O before discarding a ring capture. Callback-thread cleanup
  owns the complete bundle off the callback; ordinary teardown performs the same ordering in
  place. Neither path lets a publisher in ring destruction wait on its own still-held oplock.
- **An initial native sample failure is a notification, not a registration failure.** Failure to
  install native registration returns the ring to the poller. After registration succeeds, a
  changed, unavailable or panicking validation sample releases native resources and runs the ring
  exactly once, including a one-shot failure with a count that would otherwise remain unchanged
  until the deadline.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The final eleventh review
follow-up, 2026-11-18".

## Final review fixes: asynchronous delivery, complete cleanup and restart ordering, 2026-11-18

A final GPT-6.2 Astra review of the M50-M52 work raised seven findings. All seven held.

- **Every native notification ring runs off the registering caller.** A failed initial validation
  sample transfers the timer, I/O and ring to the cleanup worker. The worker releases native
  ownership before running user code, while ordinary withdrawal retains its native-first in-place
  cleanup.
- **Shared abandonment owns no live value while its mutex is held.** Creation locks, ordinary
  holds and the liveness lock are all detached before any arbitrary destructor runs. Destruction
  continues category by category under containment, including on an already-unwinding thread;
  cleanup never depends on starting another thread.
- **Caught panic payloads are not destroyed on a process-wide worker.** `catch_contained` and
  `run_contained` forget hostile payloads after catching them, so a payload whose own `Drop`
  panics cannot escape the containment boundary. Both pollers and native callback/ring paths use
  this boundary.
- **Ended-process precedence belongs to the raw backend.** `MemFs` checks process identity before
  path and range validation, and trait defaults such as `open_output` ask the backend before
  returning `Unsupported`. A decorator therefore preserves one error ordering rather than
  creating it.
- **A fault policy's deterministic counters are shared by restarted process views.** Selection
  checks the wrapped process before and after matchers run, and an ended view does not consume a
  `When` schedule. A predicate paused across restart cannot apply the old fault or duplicate the
  successor's one-shot fault.
- **Timeout assertions in scoped concurrency tests cannot strand their own waiter.** A missing
  crash or abandonment wake releases the conflicting blocker before the assertion unwinds and
  joins the scope.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The final review follow-up,
2026-11-18".

## Teardown availability and restart commit ordering, 2026-11-18

A final GPT-6.2 Astra review of the M50-M53 work raised four findings. All four held.

- **Every participant path uses per-value contained destruction.** File and shared participant
  abandonment detach their lock maps before cleanup, then discard each `VfsLock` through the same
  panic-payload-safe boundary. The file registry can therefore unwind through abandonment
  without a second lock-destructor panic escaping the process.
- **Unwind cleanup needs no late resource.** `coord::discard` catches each value's destructor on
  the current thread, even while another panic is unwinding. It neither creates a thread nor leaks
  ordinary lock values when thread creation would be unavailable; hostile panic payloads alone
  are forgotten after their first unwind is caught.
- **A fault schedule commits under the wrapped process's restart ordering.** `Vfs::commit_process`
  is the object-safe point for state changes that must occur with one process-liveness decision.
  `MemFs` holds its lock-table mutex while the commit runs, so process end is ordered wholly
  before or after `FaultyFs` consumes a `When` count. Matchers remain outside this critical
  section, and observers run after the committed fault decision.
- **Cleanup regressions observe attempts, not only map contents.** The shared-abandonment test's
  creation, hold and liveness fixtures each publish a destructor count before panicking. A no-op
  cleanup or a map-emptying leak fails even when the test later scrubs retained fixture values.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "Teardown availability and restart
commit ordering".

## Merge review fixes: ordinary release and native notification hints, 2026-11-19

A MAI Code 2 review of the full `origin/main` merge surface raised two findings. Both held.

- **Every owned lock release is a participant event.** File and shared participants expose one
  ordinary release path: remove the lock from the participant table, destroy it under the
  containment boundary, and abandon the participant if that destructor panics. Multi-lock
  owners continue their remaining releases, while participant abandonment has already detached
  every sibling value. A destructor that is the first panic therefore cannot leave a live
  participant retaining stale exclusion.
- **Deadline-only tests and native hints assert different guarantees.** The polled factory is
  used when the test means to prove that an unchanged count cannot ring before a deadline.
  Default native Windows notification is allowed to deliver an early hint; that path proves the
  result is safe by resampling the unchanged count. A caller's correctness depends on the
  resample, not on the native event's source.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The merge review follow-up,
2026-11-19".

## Full review fixes: admission liveness and worker-owned capture destruction, 2026-11-19

A full GPT-6.2 Astra review raised two findings. Both held.

- **Admission transitions observe abandonment caused by gate release.** File and shared
  attachment construction, conversion, safe upgrade and reader admission check participant
  liveness after a temporary gate or old tier is released. A contained lock-destructor panic
  may abandon the participant; it can never leave behind an attachment or upgrade that claims
  to hold tiers which the participant already released.
- **Linux epoll workers own final entry destruction through containment.** When a callback
  self-withdraws, the last service-owned `Arc<Entry>` is discarded one value at a time through
  the same panic containment used for other arbitrary user state. Callback captures can panic
  while being destroyed without ending the epoll worker or leaving `Service::workers` claiming a
  worker that died. A later watch on the same service remains deliverable.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The full review follow-up,
2026-11-19".

## Corrected full review fixes: durability, cleanup and contract alignment, 2026-11-19

The corrected full-review report raised twelve items. Eight required code or integration changes
and four aligned public documentation with behavior the code and its protocols already permit.

- **MemFs fsync names direct root files.** A file directly beneath the implicit root has no parent
  directory the caller can sync, so fsyncing the file makes both its bytes and that already-named
  root entry durable. Nested files still require their containing directory to publish the name.
- **Shared sampling uses the current boot observation.** The count is forced odd when the boot read
  for that sample is unavailable or differs from the opened epoch; trust captured at open cannot
  outlive a later inability to identify the boot.
- **Registry cleanup precedes registration success.** Claim-drop abandonment is observed before a
  token is returned, and unregister contains claim-acquisition/publication/destructor panics while
  it still releases the entry's liveness lock and the attachment's remaining tiers.
- **Large OsFs reads fail before large reservation.** `read_at` refuses an owned result larger than
  256 MiB with `StorageFull`, so host overcommit policy cannot turn one call into an allocation
  kill. Larger reads are made in bounded chunks.
- **Abandonment precedes local capability errors.** File hold and upgrade operations check
  participant liveness before recovery, nesting or admission-state errors, matching the public
  participant contract.
- **Process hooks survive replay decoration and public admission is exercised.** Canopy's Recorder
  forwards `check_process` and `commit_process`; admission regressions inject destructor failure
  into the gate acquired by the same public attach call rather than testing a helper in isolation.
- **Notification docs name hints, rename docs name every affected parent.** Early native hints are
  permitted and require resampling; cross-directory moves sync the destination parent for the new
  name and the source parent for removal of the old one.
- **Platform contract limits are stated at the public API.** Unix lock process-death release is
  qualified by inherited open descriptions after fork. `Signal::lower` guarantees reset
  completion but no independent Windows acquire/release edge; protocols use their own atomics for
  that synchronization.

Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md), "The corrected full-review follow-up,
2026-11-19".

## UTF-8 logical path components, 2026-11-19

Acadia's public logical component surfaces are UTF-8 `str`/`String` values. Every normal component
of a `Path` passed through `Vfs` must be valid UTF-8 and contain no NUL. A backend reports
`InvalidInput` when an input path violates that rule, before fault matching or any other decorator
behavior is applied. Directory entries are returned as `String`; a native directory entry that
cannot be represented is a refusal of the listing, not a lossy conversion.

Physical roots and prefixes remain backend locators because the OS backend must receive an
operating-system path and the caller owns where that root lives. The locator does not relax the
contract for normal components. Acadia does not adopt Canopy's narrower lowercase ASCII grammar:
it owns the portable UTF-8 boundary, while a dependent may impose an additional grammar before
calling Acadia.

The contract separates storage mechanics from name policy. A future Acadia name policy may encode or
map arbitrary UTF-8 components, but the mapping would be an explicit higher layer with authoritative
metadata, recovery and collision rules; `OsFs` and `MemFs` do not implement one implicitly. The
current `Vfs` and creation contracts preserve caller component spelling after validation.

## Creation marker size includes staging headroom

Creation rejects a marker exceeding `CreationPlan::MAX_MARKER_BYTES` before reservation on every
backend. The UTF-8 byte budget leaves room in a 255-byte component for the full publication
suffix, independent of the current process id and sequence number. This limit applies to the
marker, not to the other artifact names.

## Extended component identity

Two logical components name the same sibling if and only if their UTF-8 byte sequences are
equal. For valid UTF-8 this is also equality of Unicode scalar sequences. The storage-name
hash takes those exact bytes. Neither lookup nor hashing folds case or normalizes Unicode.
Distinct spellings may coexist under one parent even when the backing filesystem would treat
them as one name. The CSV mapping preserves each original spelling; equality of storage
hashes alone never establishes equality of logical names.

## Extended component storage format v1

This is the persistent contract for a directory managed by the extended-name resolver, not
the grammar of native VFS paths. Supply one logical component as valid UTF-8 data, before
path parsing. Empty input, dot components, separators, NUL and noncharacters are data too.
Apply the following rules independently to each sibling; insertion order and host OS do not
affect its physical spelling.

1. Use the original spelling directly only for 1 through 212 bytes matching the entire ASCII
  expression `[a-z0-9_-]+`, or for the literal `.store`. Exclude the DOS device names `con`,
  `prn`, `aux`, `nul`, `com0` through `com9`, and `lpt0` through `lpt9` from the direct set.
  The length ceiling leaves room for target-prefixed publication staging. `.store` is a
  direct marker, not resolver metadata. All other dotted names are encoded, not rejected.
2. Otherwise use `.acadia-h1-` followed by all 64 lowercase hexadecimal digits of SHA-256
  over the exact component bytes. No length, delimiter, salt, BOM or terminator is added.
  For example, `abc` stays `abc`; the empty component becomes
  `.acadia-h1-e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`.
  The literal logical name of that generated file is itself encoded. Never use a collision
  suffix: two different logical byte strings claiming one physical name are an error.
3. Reserve the entire physical `.acadia-` prefix for the resolver digest namespace and the
  exact resolver control names `.names.owner`, `.names.csv`, `.names.lock` and `.names.stage`.
  No caller gets a direct spelling in these namespaces or in the `.coord` or dotted staging
  namespaces.
  A pre-existing host alias (including a differently cased directory entry) is not proof
  that a target belongs to the caller. Never overwrite or adopt an unowned alias.

**Sidecar bytes.** Each managed parent stores its own regular file `.names.csv`.
Version 1 is ASCII without BOM, comma-delimited, LF after every record including the last,
no quoting, whitespace padding or blank records. Its exact first line is
`acadia_names_v1,logical_utf8_hex`. Each subsequent row is `physical,logical_utf8_hex`:
the actual physical component, then two lowercase hex digits per original UTF-8 byte in
order (zero digits for empty). Hex makes NUL, CR, LF, commas and quotes round-trip without
CSV parser dialect assumptions. Include exactly one binding per registered logical name,
direct names included. Sort rows by increasing unsigned physical ASCII bytes. For example,
the complete contents for a directory containing just the logical name `abc` are:

```csv
acadia_names_v1,logical_utf8_hex
abc,616263
```

**Ownership and recovery.** A managed parent first publishes `.names.owner` as the exact
bytes `acadia_names_owner_v1\n` and makes its directory entry durable. A map or fixed stage
without that owner is unowned even when the CSV is syntactically valid. Absence of the sidecar
means no registered bindings, not a license to infer logical names from disk. A header alone
is a valid empty map once ownership exists. Unsupported headers, malformed rows, invalid
UTF-8, duplicate or out-of-order keys, and any spelling that does not recompute from its
recorded bytes fail closed. Never reconstruct the CSV by scanning hashes. Existing raw layouts
require an explicit adoption or migration decision; opening a directory through the resolver
does not silently convert it.

Serialize binding changes per parent across processes. Publish a complete replacement CSV
atomically and durably before publishing its new child. A binding without a child reserves
the spelling for the same logical bytes; it is not a successful lookup or listing entry.
An interrupted create may resume that binding. For removal, durably remove the child before
releasing the binding. Uncommitted stages are not authoritative. Metadata and raw VFS
internals are never returned as logical children. Readers must observe consistent binding
and child ownership; a hash or native case-insensitive match alone is insufficient.

## Explicit selection of managed creation

> **SUPERSEDED in part, 2026-11-20, by "Mapped name resolution is internal to Acadia".** The
> sentence below that directs callers to look up and list through `ComponentDirectory` is no
> longer part of the public contract.

The caller selects the namespace contract: `create_managed` and `confirm_managed_created`
use exact logical names and the per-parent mapping, while `create` and `confirm_created`
use raw artifact names. A [managed maker](src/coord/creation/managed.rs) receives the logical
name for dispatch and an absent `artifact` leaf inside an attempt directory that coordination
atomically claims. Claiming is exclusive across PID namespaces and the short name leaves room
for a maker's own publication staging. Coordination accepts only an exact file or directory
entry at that leaf and places it at the resolved final path while its participant is live; a
stale maker may only finish its private attempt. A maker error is followed by removal and a
parent sync of that claim; a process death leaves the attempt for retry recognition because no
owner can prove its writer has stopped. Look up and list managed children through
[ComponentDirectory](src/names.rs). An OS-backed root is resolved to an absolute path once and
all later resolver operations retain it. The coordination reservation remains common to both
APIs; it identifies the coordinating implementation, not a naming mode. Raw names use a portable
Win32-safe component grammar, including the full byte ceiling and reserved device spellings,
with space-padded DOS stems classified by their trimmed stem. Managed names accept arbitrary
valid UTF-8 because native paths receive only resolver-owned physical spellings. Control
entries, a present CSV, and every existing root child are validated without writes before the
participant lock is acquired. Completed managed creation is found from its owned marker before
an incomplete-creation plan whitelist is applied. Confirmation validates ownership read-only
and acquires `.names.lock` without creating it. A visible CSV entry is parent-synced before its
fixed stage is reused. Native resolver locks open the final entry without following links or
reparse points. A caller must consistently select the same namespace contract for its root.

## Mapped name resolution is internal to Acadia, 2026-11-20

The public `Creation` contract accepts logical managed artifact names through a creation plan,
passes a logical name and an attempt-private path to its maker, and confirms a logical marker.
It does not expose name-map lookup, listing, physical paths, ownership metadata, control entries,
or mapping rules. The names module, component directory, physical-name type, version codec and
name-map store remain crate-private implementation details. Coordination uses the resolver only
after acquiring its own exclusion and returns no mapping capability to the caller.

A durable owner record selects the versioned codec before its CSV is decoded or changed. CSV
encoding and control-file publication belong to the selected name-map store, while component
directory operations answer only semantic questions needed by creation. A future mapping version
or store revision therefore changes this internal boundary rather than Acadia's public `Creation`
API. Physical control and staging names are resolver-owned storage protocol, not members of the
mapped logical namespace and not names a public caller may adopt.

## A bounded lock wait is a separate acquisition mode, 2026-12-03

> **SUPERSEDED in part, 2026-12-10, by "A timed-out wait's request may hold the lock for no
> caller"** ([below](#a-timed-out-request-may-hold-for-no-caller)). Two claims below overstate
> what Unix gives: that a wait that runs out "fails without leaving a hold", and that a worker's
> empty grant acquire and release are stutters of the public contract. A timed-out call holds
> nothing, but its kernel request can still hold the lock briefly for no caller, which other
> acquisitions can meet; the contract and `BoundedLock.tla` now state that hold. Read that
> decision before relying on either claim.

The bounded form is a new operation, not a change to the existing unbounded one. `Vfs::lock`
and `Waiting::Wait` still wait without a bound, with no cancellation and no promised order.
`Vfs::lock_until` takes an absolute `Instant`, and `Waiting::Until` passes that same point in time
through every lock of one coordination acquisition. A wait that runs out returns
`VfsErrorKind::TimedOut` at the filesystem seam and `CoordError::TimedOut` at the coordination
seam. `Waiting::Never` continues to return `WouldWait`. These errors say what happened without
making an upper layer infer it from the clock, which preemption makes unreliable. A passed
deadline may still coincide with an immediately available lock on a backend; otherwise it fails
without leaving a hold.

`WriterExclusion::acquire`, `Admission::attach` and `Attachment::upgrade` are the acquisitions
that accept `Waiting`; creation retains its direct unbounded wait. One deadline therefore covers
all locks an `attach` or `upgrade` takes. A failure releases every lock already taken by that
operation. An `upgrade` consumes and releases its attachment before waiting, so a timeout leaves
the participant detached, exactly as a `WouldWait` does. `TimedOut` carries no stronger promise
than the rest of `CoordError`: a refusal changes nothing except what the operation's contract
already gives up on failure.

Windows uses `LockFileEx` on a handle opened with `FILE_FLAG_OVERLAPPED`. The bounded caller waits
for the `OVERLAPPED` event, cancels the pending operation with `CancelIoEx` at the deadline, and
waits for the request to finish before dropping its state. A request that finishes successfully
won the race with cancellation and is kept. The guard waits for `UnlockFileEx` on that handle.
M60's probe establishes that a pending file-lock request is cancellable; if it is not, this part
of the decision returns to the engineer before an implementation is built on it.

On Linux and the other Unix targets, one uninterruptible kernel wait is shared by all bounded
waiters for the same lock in one process. The process keeps one waiter set per path spelling,
mode and span, ordered only by deadline for expiry. That ordering never chooses a grant.
Waiters join and remove themselves independently of the thread, which continues its kernel wait.
Once the thread acquires the lock, it publishes one grant and wakes every waiter. Whichever waiter
runs first claims it; there is no selected waiter and no promised order. A claim that wins the
race with its deadline keeps the guard. If every waiter expires before a claim, the thread
releases the grant at once and ends. If more waiters remain, it opens another description it
owns and waits again. The kernel keeps the thread in the ordinary waiter order; the thread never polls
or makes an additional acquisition attempt. Unbounded and never-waiting calls do not join the
set. This is an implementation of the VFS contract, not part of that contract: files, handles
and the filesystem namespace are only how native locks are named and transferred.

A bounded waiter whose participant is abandoned still waits until a grant or its deadline; the
existing post-acquisition liveness check drops a late grant. `MemFs` implements the same public
behavior with a timed condition-variable wait, including `ProcessEnded` when its process view
ends. `OsFs` has no process view. `FaultyFs` and canopy's `Recorder` forward `lock_until`
explicitly, as they do the other lock operations; acadia's capability-free `Bare` test backend
retains the trait's `Unsupported` default.

`BoundedLock.tla` is the public bounded-wait contract. `WaiterQueue.tla` models the Unix mechanism
and refines that contract, so the queue, worker and claim slot do not leak into canopy's
coordination or acquisition models. The model's grant step is visible; a worker's empty grant
acquire and release are stutters. The Rust synchronization is additionally checked with loom.
The alternatives and their tradeoffs are in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "A
bounded wait and its Unix waiter set".

## <a id="a-copy-shares-no-storage"></a>A copy shares no storage with its source, 2026-12-09

`Vfs::copy_file(from, to)` copies the whole contents of the file at `from` into the file at `to`,
creating `to` if absent and replacing its contents if present, and returns how many bytes it
copied. Like `write`, its result is durable only after `to` is fsynced, and a new name only after
its parent is; `from` is unchanged. A failed copy may leave `to` holding nothing or any prefix of
the source, so a caller treats a failed destination as garbage.

**The destination's data is written as new data**, as `write` would write it: the copy never asks
the filesystem to share the source's storage -- no reflink, no block clone, no server-side copy
that may clone. A caller copies a file to have a second copy that survives damage to the first;
storage the two share is one copy (engineer, 2026-12-09). This rules out the faster platform calls
that may share blocks without saying so, with no flag to refuse it: Linux `copy_file_range`
reflinks on Btrfs and XFS, and Windows copy operations block-clone on ReFS and Dev Drive volumes
from Windows 11 24H2 and Windows Server 2025. It also rules out Rust's `std::fs::copy` and
`std::io::copy` between files, which use `copy_file_range` on Linux and clone files on macOS.

**`OsFs` offloads the copy only where the platform guarantees no sharing**, and otherwise copies in
bounded chunks through its own buffer:

- On Linux, `sendfile` moves the bytes inside the kernel as ordinary writes; it never remaps the
  source's extents.
- On Windows, `CopyFile2` with `COPY_FILE_NO_OFFLOAD`, only when the destination's volume is local
  and its file system does not report `FILE_SUPPORTS_BLOCK_REFCOUNTING`. Such a volume cannot
  share blocks between files; ODX is refused because an array may implement it by sharing, and a
  remote volume is refused because a server-side copy may clone on the server.
- Elsewhere, and on any volume that fails those tests, the chunked copy.

**The copy is trusted** (engineer, 2026-12-09): it is not read back. A copy that silently went wrong
is found the way any damaged file is, by the digest check of a read or a scrub above this seam.

**Every backend copies.** The default implementation is the chunked copy over the backend's own
`read_at`, `write` and `append`, so `MemFs` and any backend without a native copy follow the
contract with no code of their own. A decorator forwards it explicitly, for the reason given at
`lock_exclusive`: inheriting the default would turn a wrapped backend's offload back into a chunked
copy. `FaultyFs` intercepts it as `FaultOp::CopyFile`, matched on the destination, the file the
copy writes: `Fail` writes nothing, `ShortWrite` leaves a prefix of the source and reports
`WriteZero`, and `Corrupt` writes the source's bytes altered, modelling a copy that went wrong
without saying so.

The work is [vfs-copy-contract](COMPLETED-CHECKLIST.md#vfs-copy-contract) and
[osfs-copy-offload](COMPLETED-CHECKLIST.md#osfs-copy-offload). Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-copy-that-shares-no-storage).

## <a id="a-timed-out-request-may-hold-for-no-caller"></a>A timed-out wait's request may hold the lock for no caller, 2026-12-10

A bounded acquisition that times out returns `TimedOut` holding nothing: the caller has no guard
and leaves the waiter set. Its request may outlive the call. On Unix one kernel wait serves all of
a process's bounded waiters on a lock, and no Unix lock wait can be stopped without a signal handler
or a helper process, both rejected for this design
([DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-bounded-wait-and-its-unix-waiter-set)). When the
last waiter leaves, that wait stays queued; if the kernel then grants it, the lock is held for no
caller until the worker sees that no waiter is left and releases it, at once. Any other acquisition -- in this process or another, waiting or not -- may meet that brief
hold, as it may meet any holder: a `Waiting::Never` call is refused with `WouldWait`, and a waiting
call waits a little longer. A bounded waiter that joins before the release may take the grant over
instead. Windows cancels its request before it returns `TimedOut`, so it leaves no such hold;
`MemFs` waits on a condition variable and has none either (engineer, 2026-12-10).

This is the public contract, so a caller and a test may rely only on it. A timed-out call is not
followed by a guaranteed-free lock: a caller that must get in afterwards waits, and the hold is
always released, so a call that waits is let in once the holder is gone. What is never permitted
is a refusal with no hold at all: a stray hold is still a hold, compatible with the others by mode.

[BoundedLock.tla](spec/BoundedLock.tla) states this as the *stray hold*: a hold made by a bounded
request for no caller, taken only while a bounded call of that mode has asked, compatible with
every other hold, ended by a bounded waiter's grant taking it over or by its release. It adds a
call that will not wait, refused only when its mode conflicts with some hold, a stray one included.
The client property `AStrayHoldEnds` says a stray hold with no bounded waiter left to take it over
is released. [WaiterQueue.tla](spec/WaiterQueue.tla) projects the worker's pending grant onto the
stray hold and refines the contract. Its witness `Witness_ANonWaitingCallMeetsAnUnclaimedGrant`
reaches a non-waiting call refused by that grant after a timeout while no caller holds the lock,
the sequence the Linux test failure found. Its controls show the checks can fail: hiding the
grant from the projection fails the refinement at that refusal, and a worker that keeps an
unclaimed grant fails `AStrayHoldEnds`.

The tests that asked for an immediate `Waiting::Never` grant after a timeout -- the coordination
contract case and the cross-process case -- instead let in a `Waiting::Wait` call within a bound.
An unbounded call joins no waiter set, so it cannot take the stray hold over; it shows that the
hold ends, not that a waiter adopted it. The Unix-only test that the worker releases an unclaimed
grant, and the Windows test that a cancelled request holds nothing, keep their stronger platform
assertions. The work is the timed-out-wait item[^unix-timed-out-wait-holds-nothing]. Rationale is
in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-stray-hold-in-the-public-contract).

[^unix-timed-out-wait-holds-nothing]: [unix-timed-out-wait-holds-nothing](COMPLETED-CHECKLIST.md#unix-timed-out-wait-holds-nothing)
    [completed 2026-12-10]

## <a id="executions-are-checked-against-the-models"></a>Executions are checked against the models they implement, 2026-12-21

> **SUPERSEDED in part, 2026-12-22, by "MemFsDurability traces use TLC" below.** The checker question
> for MemFsDurability is resolved; the rest stands.

Acadia's implementations record what they do as events, and TLC checks each recorded execution
against the model that implementation follows: some behaviour of the model must match the whole
recording. The recording is the lasting part. It binds the code to the model whichever checker
reads it, and it is what a rejection is diagnosed against. BoundedLock over `MemFs`'s locks comes
first; `OsFs`'s locks and the Unix waiter queue, `MemFs`'s durability, and Creation and Coordination
follow in [CHECKLIST.md](CHECKLIST.md).

**Where an event is recorded.** At the point where its transition takes effect, under the lock that
orders it, with the identity the model gives it. An event recorded outside that lock yields a log
that is wrong in a way no check of the log can detect. For `MemFs`'s locks that is inside the lock
table's mutex, and each acquisition is a fresh model process, because BoundedLock's processes end
when their acquisition ends. Events are kept in memory and written out afterwards; no filesystem
call is made under the mutex. A sink is attached to one instance, never set globally, because tests
run in parallel.

**What it costs when off.** Recording is compiled only with the `model-trace` feature, which is
separate from `test-support`; without it no recording code is built. Canopy's tests may enable it to
make their executions recordable.

**The format is ours.** NDJSON, one object per event: `event` names the model action; the action's
arguments follow under the names the trace spec reads; model variables the implementation can
observe may follow, as whole values; `source` names the recorder and `seq` is its own increasing
counter, so recordings made separately can be merged afterwards. Values are those `Json.tla`
decodes: strings, integers, booleans, arrays (sequences, turned into sets by the trace spec where
the model needs a set) and objects (records). Recording a change instead of a whole value comes with
the first model whose state is too large to record whole, MemFsDurability. How recorders in
different processes agree on one order is decided with the Coordination trace.

**The checker is TLC**, the repository's pinned `tla2tools.jar`. A trace spec extends its model
unchanged where it can, reads the log with `ndJsonDeserialize`, lets each step take the action the
next event names, and accepts the trace only if some behaviour consumed every event (the
postcondition `TLCGet("stats").diameter - 1 = Len(Trace)`). Acceptance shows that a matching
behaviour exists, so the less a trace records the more it accepts: every trace spec has a control
trace it must reject. The models stay untyped for Apalache; whether TLC remains the checker is
reconsidered for MemFsDurability, whose unlogged values TLC must enumerate.

**Validation runs in `cargo test`.** A test validates each recorded trace with TLC. It finds the jar
where the repository's TLC tools do and checks it against the same pinned digest, which has one
source both read; a jar with another digest fails the test, since its verdicts are not the pinned
TLC's. Without a JDK or the jar the test reports that it skipped, and `ACADIA_REQUIRE_TLC=1` turns
that skip into a failure for a machine expected to validate. A rejected trace is kept under the
target directory and its path printed (engineer, 2026-12-21). The work is the trace-validation
milestones[^tv-1]. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#recorded-executions-and-their-checker).

[^tv-1]: `TV-1` in [COMPLETED-CHECKLIST.md](COMPLETED-CHECKLIST.md#tv-1) [completed 2026-12-21]

## <a id="lock-traces-project-ranges-and-check-long-executions"></a>Lock traces project ranges and check long executions, 2026-12-21

Feature-enabled unit tests attach a recorder to every `MemFs` and validate it when its last view
or guard ends. Empty traces are not sent to TLC. A file's recorded ranges are projected into every
maximal overlap of spans: one BoundedLock resource per elementary interval, with a strict subset
omitted when another interval covers it. A broad acquisition can occur in several projections;
disjoint exclusive holders never appear together. A broad refusal is kept in a projection only if
a conflicting holder there justifies it, unless no holder anywhere justified it, in which case it
is retained so the model rejects it.

TLC's JSON reader accepts signed 32-bit integer numbers only. The trace format keeps smaller
integers as numbers and encodes larger `u64` values as decimal strings; deserialization accepts
both and restores the exact value. The model's process identities remain distinct if a counter
crosses that boundary.

TLC's depth-first mode starts at depth two and repeats the search at each depth, and it does not
evaluate postconditions. It checks a prefix of at most 32 events for completion; breadth-first TLC
always checks the complete trace with `TraceAccepted`. A later rejection is allowed after a
complete prefix, but an exhausted prefix with an accepted full trace is an error. The runner
retains the prefix, full trace and both logs when it rejects. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#range-projections-and-long-traces).

## <a id="wsl-recordings-are-replayed-on-the-windows-host"></a>WSL recordings are replayed on the Windows host, 2026-12-21

The same Rust integration test records a BoundedLock witness under WSL and replays the recorded
directory on Windows. The producer writes NDJSON and a host manifest; the Windows replay requires
the pinned TLC and checks every NDJSON file, not just the witness. Feature-enabled unit tests
without a local TLC can also persist their partitioned traces when `ACADIA_TLC_RECORD_DIR` names
a shared directory; `ACADIA_TLC_REPLAY_DIR` selects that directory on the validating host.
Recordings are never overwritten, and a missing or rejected trace is an explicit failure on the
replay host. The handoff is implemented by
[check-acadia-model-traces-wsl.ps1](../../tools/check-acadia-model-traces-wsl.ps1).

## <a id="linux-worker-traces-its-bounded-locks"></a>Linux worker traces its bounded locks, 2026-12-21

With `model-trace`, Linux `OsFs::trace_locks(path)` registers a per-path sink in the process.
Immediate and unbounded range-lock calls record their requests, grants, refusals and releases;
the bounded waiter's queue records requests, expiry and a grant only when a caller claims it.
The worker records `TakeStray` when it observes a kernel grant with no waiter left and
`ReleaseStray` after it drops it. The expired bounded acquisition remains the owner in the trace
so BoundedLock can explain the stray hold. A later claimant records `Grant` and its guard
records `Release`; a stray it adopted is not separately released. The sink is kept alive by
the caller, an outstanding range guard or a waiter queue, and native event ordering is protected
by the path's trace mutex. The OS path is the resource identity; the recorder's file field is
zero because the path sink already distinguishes resources. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#linux-bounded-lock-traces).

## <a id="waiter-queue-processes-are-configuration"></a>WaiterQueue processes are configuration, 2026-12-22

[WaiterQueue.tla](spec/WaiterQueue.tla) takes `Local`, `Other`, `Worker` and `Asker` as constants;
the three individual roles are distinct and do not belong to `Local`. `DeadlineRank` is a
configured function from `Local` to distinct natural numbers, so the deadline order does not
depend on process identities being numeric or comparable. The existing exhaustive checks retain
the numbered identities and identity ranks; a named configuration checks a rank opposite lexical
order. Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#waiter-queue-process-identities).

## <a id="waiter-queue-events-are-a-separate-trace"></a>WaiterQueue events are a separate trace, 2026-12-22

Linux `OsFs::trace_waiter_queue(path, mode, span)` records the queue's own actions under its
mutex, separately from BoundedLock's native trace. It captures request, worker start, kernel grant,
claim, expiry and release, and snapshots the queue and due set. Deadlines are encoded as six
21-bit chunks (three for elapsed nanoseconds, three for the waiter tie-break) so TLC can compare
them without its JSON 32-bit boundary; the trace spec derives unique ranks from those keys.
The external holder and asker are idle in this queue-only trace; their public transitions belong
to BoundedLock's native trace. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#waiter-queue-trace-events).

## <a id="windows-overlapped-cancellation-is-observed"></a>Windows overlapped cancellation is observed, 2026-12-22

Windows `OsFs` records native range-lock calls on a registered path. Bounded `lock_until`
records `Request` after opening the handle, `Grant` when `LockFileEx` completes synchronously,
its event is signalled, or `GetOverlappedResult` reports completion after cancellation raced it.
It records `Cancel` when `CancelIoEx` returns, with `Submitted`, `NotFound` or `Failed`, and
`Expire` only when completion reports `ERROR_OPERATION_ABORTED`. The model treats `Cancel` as
stuttering while the bounded process waits; it may precede either expiry or a winning grant.
The native range guard releases under the trace mutex and records `Release` afterward.
Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#windows-overlapped-cancellation).

## <a id="memfsdurability-traces-use-tlc"></a>MemFsDurability traces use TLC, 2026-12-22

TLC remains the checker for `MemFs` durability executions. The unchanged exhaustive model is the
source of the transition relation; the trace consumer may specialize its paths, topology, moves
and bound from the log without changing the model's behavior. The recorder logs content values at
writes that change file data, so a trace does not require enumerating file contents. Inode tags
are assigned by the model's `nextInode` counter and are determined when each file creation is
logged. The comparison and its typed window projection are recorded in
[DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md#memfsdurability-checker-spike-2026-12-22);
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#memfsdurability-checker-choice) records the alternatives.

## <a id="memfsdurability-trace-topology"></a>MemFsDurability trace topology, 2026-12-22

> **SUPERSEDED in part, 2026-12-22, by "MemFsDurability has finite domains, not counters" below.**
> The action count is no longer the model's step bound or its inode domain; recorded inode IDs
> and a finite allocator domain are distinct.

[MemFsDurability.tla](spec/MemFsDurability.tla) takes `ParentTable` and `Moves` as model constants.
Its existing exhaustive and scenario configurations use `DefaultParentTable` and `DefaultMoves`;
trace configurations derive them from the first NDJSON record. Paths are positive integer identities,
not the fixed 1 through 14; parent tables are exact on those paths, and ancestor traversal works at
arbitrary depth. The action count is the model step bound and inode allocation bound.
[MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla) converts header paths and move pairs from
JSON sequences to model sets and optionally checks recorded live/durable nodes and data after an
action. The checked fixtures cover an arbitrary deep rename, recursive removal, an empty trace and
controls for an absent sync and a move missing from the header. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#memfsdurability-trace-topology-choice).

## <a id="memfs-durability-events-and-coverage-gaps"></a>MemFs durability events and coverage gaps, 2026-12-22

> **SUPERSEDED in part, 2026-12-22, by "MemFsDurability covers the recorded gaps" below.** The
> listed operations are modeled; unknown operations still remain explicit gaps.

> **SUPERSEDED in part, 2026-12-22, by "MemFs copy is one tree transition" below.** The copy
> no longer suppresses nested implementation writes, and its event is recorded at its transition.

> **SUPERSEDED in part, 2026-12-22, by "Durability traces omit ordinary reads" below.** Direct
> metadata calls are not recorded automatically; explicit observations remain supported.

`MemFs::trace_durability` starts on an untouched filesystem and returns a sink shared by its
process views and crash successor; a fork copies the history into a separate sink. Mutations are
recorded under the tree mutex at their transition, with model path identities and lowercase-hex
contents. Directory renames log each live descendant's source/destination pair; crash logs only
paths or surviving inode data that changed. `create_dir_all` is recorded as the sequence of
missing directory creations. Reads and existence checks do not change durability state; direct
`metadata` calls are explicit coverage gaps. The raw trace also records `append`, `copy_file`,
`publish_new`, `truncate`, and the implicit-root file-sync behavior as gaps. Copy suppresses its
nested implementation writes on that thread so it remains one operation in the log. The Rust
checker dispatches the header's model, and the replay and selected durability tests validate raw
recordings. Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#memfs-durability-trace-gaps).

## <a id="memfsdurability-covers-recorded-gaps"></a>MemFsDurability covers the recorded gaps, 2026-12-22

> **SUPERSEDED in part, 2026-12-22, by "Durability traces omit ordinary reads" below.** Metadata
> remains an explicit trace observation, not an exhaustive action or an automatic read event.

[MemFsDurability.tla](spec/MemFsDurability.tla) now describes append (including creation), truncate
with zero growth, copy to a distinct inode, publication with durable bytes but a live-only name,
metadata as an observation, and syncing a file directly under the implicit root. The extended
relation is separate from the original exhaustive relation, so the old state count is unchanged.
Rust recordings use lowercase hex; append concatenates it, and truncate operates on byte pairs.
A copy to a second name of the same inode is refused without mutation. The trace consumer dispatches
these actions and keeps an unknown `Gap` event as a rejection, not as filtered input. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#memfsdurability-gap-growth).

## <a id="durability-traces-omit-ordinary-reads"></a>Durability traces omit ordinary reads, 2026-12-22

`MemFs::metadata` and `Vfs::exists` do not emit durability events or register read-only paths.
They observe live state but change no durability state; recording every call would let read traffic
grow the trace and its topology without adding mutation evidence. The trace format retains an
explicit `Metadata` event for a deliberately supplied observation: the checker requires its
`kind` to equal the model's live node kind (`file`, `dir`, or `absent`). It is not part of the
exhaustive action relation. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#explicit-durability-observations-only).

## <a id="memfsdurability-has-finite-domains-not-counters"></a>MemFsDurability has finite domains, not counters, 2026-12-22

> **SUPERSEDED in part, 2026-12-22, by "Extended durability scenarios compose" below.** The
> extended three-path configuration is now the milestone check; the two-path configuration is
> retained as the item-tier check.

[MemFsDurability.tla](spec/MemFsDurability.tla) has no state counter for steps or inode allocation.
The exhaustive relation takes the smallest inode not referenced by the live tree, durable tree or
carried snapshots; data is reclaimed when its last such reference goes away, so an ID can be reused.
`MaxInodes` sizes that finite domain separately from values and paths. Only
[MemFsScenarios.tla](spec/MemFsScenarios.tla) owns a step counter for sequencing fixed scenarios;
[MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla) owns its event index. A trace may name
the raw Rust inode for a creation, which need not be the smallest free ID; the model checks that
it is free, while an unobserved creation takes the smallest one. The trace inode domain includes
every observed ID as well as the event-count fallback for unobserved allocations.

The larger five-path configuration keeps a checker-only depth bound matching its old step bound;
the three-path configuration closes without one. The extended two-path configuration closes
without one as well. Removing the model counter exposed a flat-state bug: syncing a root file over
a durable directory must also clear all durable descendants. The recorder reports those absent
descendants at the sync transition.

## <a id="extended-durability-scenarios-compose"></a>Extended durability scenarios compose, 2026-12-22

The extended exhaustive [configuration](spec/MemFsDurability-Extended.cfg) uses a root and two
sibling paths, with moves in both directions, and closes at milestone tier. The two-path
[item-tier configuration](spec/MemFsDurability-Item.cfg) retains a quick full closure.
[MemFsScenarios.tla](spec/MemFsScenarios.tla) fixes five compositions: append and
crash, truncate shrink/zero-growth and crash, copy then rename over the copy, publication then
removal and crash, and root-file sync after recursive removal. The copy scenario distinguishes
the copied inode from its source and checks the durable name without durable data. The publication
scenario distinguishes bytes that are durable immediately from a name that is not. Each scenario
has a control that breaks only its rule and a probe that must catch it.

Trace value domains include values observed in `liveData` and `durableData`, not just action
arguments. An empty file named durably without synced data is observable after a crash even when
no action in the recording ever wrote an empty value.

## <a id="memfs-copy-is-one-tree-transition"></a>MemFs copy is one tree transition, 2026-12-22

`MemFs::copy_file` copies the source bytes and replaces the destination under one tree-mutex
acquisition, then records the single `CopyFile` event before releasing it. It retains an existing
destination inode and allocates one only for a new name. Source and destination lock checks are
held together through the transition, so another mutation cannot reorder the destination write
and its event. The copy never records nested `write` or `append` actions.

## <a id="acadia-states-a-durability-contract"></a>Acadia states a durability contract, 2026-12-22

Acadia's durability surface is a TLA+ contract module with no mechanism: a live tree, what is
durable, and a crash that may leave any state the contract permits. It is nondeterministic where
filesystems are, so a backend's deterministic choice is one permitted resolution. Its theorems are
what a consumer may rely on, among them that a synced file under synced names survives a crash with
its synced bytes, and that a rename leaves the old or the new destination, never a mixture. Each
permission the contract grants, such as losing an unsynced change, is shown reachable by a witness.
It is checked exhaustively at two or three paths. Implementations are held to this contract, not
to one another; how `MemFs` and `OsFs` are held to it is still open.

The contract takes as an assumption, not a checked property, that a crash never exposes bytes that
were never written to the file: no stale data from freed blocks or other files. Every filesystem
acadia targets guarantees this, because exposing such bytes is an information leak; acadia does not
detect or defend against its violation. Whether a crash may leave an unsynced region reading as
zeros, which is not such a leak, is undecided.

The session that led here is
[DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-durability-contract-not-a-second-description).

## <a id="the-durability-contract-is-whole-file-except-record-logs"></a>The durability contract is whole-file, except record logs, 2026-12-22

The durability contract's unit is the whole file. A file changed since its last sync has
indeterminate contents after a crash: one abstract value, into which zeros, tears and a length that
disagrees with the data all collapse. The contract makes no promise about an unsynced in-place
overwrite; consumers publish new contents through a fresh file and a rename. The one exception is
an append, which keeps the synced bytes
([An unsynced append keeps the synced bytes](#an-unsynced-append-keeps-the-synced-bytes)); the
record log's guarantee, that a crash leaves the synced records, then a prefix of the later ones,
the last of which may be torn and is recognisable as torn, is built on it
([The record log is a layer over the Vfs contract](#the-record-log-is-a-layer-over-the-vfs-contract)).
The session is
[DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#whole-file-granularity-with-record-logs).

## <a id="acadia-owns-a-text-record-log"></a>Acadia owns a text record log, 2026-12-22

Acadia provides a record log over `Vfs`, and its operations are the durability contract's record
actions. `append` frames one record, appends it and syncs the file, and is durable when it returns
`Ok`; the file's name is made durable when the log creates it. `open` reads the log and durably
cuts a torn tail; `records` returns the complete records; `clear` empties the log durably.
Consumers supply only payloads. One append is one record, whatever the payload contains.

The file is UTF-8 text, one record per line: `<checksum> <payload>\n`, where the checksum is a
fixed-width lowercase hexadecimal checksum of the payload's bytes, and the payload is valid UTF-8
containing no newline. `append` refuses a payload that breaks either rule. On read, a final line
that lacks its newline, is not UTF-8, or fails its checksum is the torn tail; a failing line with
complete lines after it is corruption and is reported, never skipped. Zero-filled or out-of-order
remnants of an interrupted append therefore read as torn, and the contract needs no assumption
about the order in which a filesystem persists an append. A log whose first line does not begin
with a checksum is in a format that predates this one.

The checksum is CRC-32C (Castagnoli), written as eight lowercase hexadecimal digits. It detects
torn and damaged records; it is not a cryptographic digest and must not be read as one. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-text-record-log).

## <a id="memfsdurability-refines-the-durability-contract"></a>MemFsDurability refines the durability contract, 2026-12-22

[MemFsDurability.tla](spec/MemFsDurability.tla) stays as the mechanism model of `MemFs`, and is
held to the durability contract by a refinement mapping from its state, bookkeeping included, to
the contract's abstract durable state. The refinement is checked in two places. Its exhaustive
configurations check it at small scope, which covers every interleaving of `MemFs`'s design there.
The trace configurations check it along each recorded `MemFs` execution at that execution's own
size, so a trace is validated against both the mechanism model and the contract in one run. This is
the structure the lock models already have (`WaiterQueue` checking `BoundedLockRefined`). Rationale
is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#keep-the-mechanism-model-and-refine).

## <a id="osfs-is-assumed-and-verified-by-directed-tests"></a>OsFs is assumed to conform, and verified by directed tests, 2026-12-22

`OsFs`'s conformance to the durability contract is an assumption stated in the contract, not a
checked property, because what it rests on is the operating system's behaviour on a crash. There
is no model or mock below `OsFs`: a mock of the OS can only encode what is already assumed about
it. The assumption is verified three ways, each covering what the others cannot. `OsFs`'s
durability operations are recorded and validated against the contract, which checks the calls it
makes and their order. Its composites (`publish_new`, `copy_file`) have directed tests. And a small
directed crash suite runs each contract theorem against a real filesystem whose kernel loses its
unwritten state mid-run, the Windows directory sync first, because Win32 does not document what
flushing a directory handle persists.

A crash here means the kernel's page cache is lost, not that a process or container dies; killing
a process or a container leaves the kernel, and everything it has accepted, intact. The crash
suite therefore runs inside a virtual machine that acadia's harness owns: inside its own guest it
is root, so it can mount filesystems, use a block-level write log and force an immediate reboot,
none of which an unprivileged container may do. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#why-a-vm-not-a-container).

For Linux that virtual machine is WSL2's: its kernel is lost by an immediate reboot from
`/proc/sysrq-trigger` as root, or by `wsl --shutdown`, and the run is checked on a target filesystem
inside the guest (its ext4 root, or ext4 or XFS on a loop device), never on `/mnt`, which is the
host's NTFS and survives the guest. Such a crash loses the guest's page cache but not what the
guest has already handed to its virtual disk, because the host holding that disk does not crash;
it catches a missing sync, not a missing flush ordering at the device. Replaying persisted prefixes
needs `dm-log-writes`, which the stock WSL kernel does not build. It is the WSL instance shared by
every distribution on the machine, so a crash test stops all of them. WSL tells nothing about
NTFS or Windows; the Windows half needs a Windows guest.

The Linux crash suite does not reboot WSL. It runs each scenario on a target filesystem made on a
loop device beneath a `dm-flakey` target, and crashes at a chosen point in the scenario's own
sequence of operations by switching the target to drop every later write (suspending it without
freezing or flushing the filesystem first), then remounts the loop device and checks what
survives. The crash point is an operation boundary, not a moment in time, so it is reproducible,
and every boundary of a scenario can be tried in turn. Crash states inside one operation, such as a
torn append, come from replaying each prefix of a `dm-log-writes` log into a fresh image; WSL's
kernel does not build that target but loads unsigned modules, so it is built for the running
kernel. Both stand in for a device that persists writes in the order it receives them; a device
that reorders writes between flushes is not covered. Running the suite needs root in the guest,
not a reboot.

## <a id="what-acadia-proves-and-what-it-checks"></a>What acadia proves and what it checks, 2026-12-22

Acadia's assurance is layered by the two quantifiers a protocol property carries: every instance
(any number of processes, paths, depths, records) and every behaviour of one instance (every
interleaving and crash point). The durability contract's safety theorems and the record log's
prefix property are proved for every instance: each gets an inductive invariant, checked first by
TLC from every state satisfying it and by Apalache at larger instances, then proved with TLAPS.
`BoundedLock`'s safety properties get inductive invariants that are checked the same way but not
proved. Refinements (`WaiterQueue` to `BoundedLock`, `MemFsDurability` to the durability contract)
and every liveness property are checked exhaustively at small scope only. The link to running code
is testing: trace validation, directed tests and the crash suite. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#proof-where-size-matters).

## <a id="memfs-produces-every-permitted-crash-outcome"></a>MemFs produces every permitted crash outcome, 2026-12-22

`MemFs` can produce any crash outcome the durability contract permits, not only the one in which
every unsynced change is lost: an unsynced change that survives in whole or in part, a torn append,
an extension of zeros, a file whose synced name survives with empty contents. The caller selects
the outcome; nothing is sampled at random. A crash takes a policy (lose every unsynced change, keep
every one, tear unsynced appends at a given point), per-path rules in the fault-injection model
(`D107`) select outcomes for named paths, and for small scenarios an iterator yields every permitted
outcome so a test can run recovery against each. Indeterminate contents resolve only to the synced
bytes, the live bytes, a prefix of an unsynced append, zeros, or nothing; never to bytes that were
not written to the file. The current behaviour, losing every unsynced change, remains the default.
[MemFsDurability.tla](spec/MemFsDurability.tla) models the choice, so the refinement to the
contract checks that every policy stays within it. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#an-adversarial-memfs-within-the-contract).

## <a id="an-unsynced-append-keeps-the-synced-bytes"></a>An unsynced append keeps the synced bytes, 2026-12-22

The `Vfs` durability contract, `spec/VfsDurability.tla`, treats an append
differently from every other change. After a crash, a file whose only changes since its last sync
are appends holds its synced bytes unchanged, followed by an indeterminate tail no longer than the
bytes appended; any other unsynced change leaves the whole file indeterminate. The tail is
indeterminate in the same sense as a whole file is: never bytes that were not written to the file.
The guarantee rests on a filesystem rewriting the partly filled final block of the synced bytes with
those same bytes, which sector-atomic writes make safe. It is the one place the contract looks
inside a file, and it is what lets a record log be built on `Vfs::append` and `fsync`. Rationale is
in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-contract-in-two-layers).

## <a id="publication-is-one-contract-action"></a>Publication is one contract action, 2026-12-22

`publish_new` is a single action of the `Vfs` durability contract: the published file's bytes are
durable when it returns, and its name is live but not durable until its directory is synced. A
crash may also leave files whose names carry acadia's staging infix (`PUBLISHING_INFIX`, recognised
by `is_publication_staging_of`), holding bytes some publication wrote; the contract requires nothing
else of them, and consumers ignore them. That is how `OsFs`'s staged publication (stage, sync,
place without replacing) conforms without the contract modeling its steps or hard links, and how
`MemFs`'s single-step publication refines the same action. `OsFs` records a publication as one
event, at its placement.

## <a id="the-record-log-is-a-layer-over-the-vfs-contract"></a>The record log is a layer over the Vfs contract, 2026-12-22

The record log's contract is its own module, `spec/RecordLog.tla`, which `INSTANCE`s
`spec/VfsDurability.tla` and describes the log's operations in terms of the
`Vfs` actions it performs: an append is a framed line appended and synced, opening cuts a torn
tail, clearing truncates and syncs. Its theorem, that after a crash the log reads as its synced
records followed by a prefix of the later ones with at most a final torn record recognised as torn,
is derived from the `Vfs` contract's append guarantee and the checksum rule, not assumed. That
derivation is the lemma proved under
[What acadia proves and what it checks](#what-acadia-proves-and-what-it-checks). Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-contract-in-two-layers).

## <a id="trace-validation-samples-during-development"></a>Trace validation samples during development and runs in full at milestone end, 2026-12-22

Validating `MemFs` durability traces from every test run, and running the Linux crash suite at
every operation boundary of every scenario, cost more than ordinary development can pay on every
build. During development each runs a seeded random subset; at a milestone's end, before its
commit, each runs in full. The engineer approved the random sampling, which unit tests otherwise
may not use: the seed is printed with every run and can be set, so any failure a subset finds is
reproduced exactly, and the size of the subset is a setting. The crash suite takes the same shape
if measuring its cost shows a full run is too slow for development; if it is cheap enough, it runs
in full every time. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#sampled-validation-with-a-full-run-at-the-milestone).

## <a id="automatic-durability-traces-sample-per-test-process"></a>Automatic durability traces sample per test process, 2026-12-28

With `model-trace`, each [MemFs](src/mem.rs) records from construction; a caller may request its
sink after mutations without losing earlier evidence. Process views and restarts share the sink;
forks carry an independent copy of the history. The [automatic driver](src/mem/auto_trace.rs)
selects by a seeded hash of the named test thread and the ordinal of each filesystem in that
thread. Each process prints its seed once and samples 1% by default; `0` records without
validation, and `all` requires TLC and validates every non-empty trace. A trace explicitly
validated by acadia's test helper is marked so drop does not validate it again. Empty traces do
not start TLC. Four automatic validations may run concurrently by default; `ACADIA_DURABILITY_JOBS`
sets a positive limit. Each process reports completed, active and queued validations and their
rate, and can publish that state to a configured progress directory. Canopy enables the feature in its
dev dependency so ordinary canopy tests contribute
evidence without wiring individual tests. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#automatic-durability-traces-sample-per-test-process).

The replay runner keeps its DFS/BFS cross-check for explicit validation and automatic traces
with at most eight events. Longer automatic traces use BFS alone: its postcondition checks that
the cursor consumed the entire trace, while DFS iterative deepening repeats the prefix at every
depth and makes large traces disproportionately expensive.

## <a id="trace-tables-are-built-once-per-tlc-run"></a>Trace tables are built once per TLC run, 2026-12-29

A trace configuration substitutes definitions for the model's constants (`Paths <- TracePaths`,
`ParentTable <- TraceParents`). TLC re-evaluates such a substituted definition at every reference
unless its `tlc2.tool.impl.SpecProcessor.aggressiveConstantCaching` property is set, so a model
that reads one parent rebuilds the whole parent table over every path in the header. Every TLC
launch therefore sets it: the PowerShell tools through `Get-TlcJvmArguments` in
[Tlc.ps1](../../tools/lib/Tlc.ps1), and the Rust trace validator in
[lock_trace_validation.rs](src/tests/lock_trace_validation.rs). Caching reuses the value TLC already
computes at startup; it differs only for a substituted definition that is itself nondeterministic,
and none is.

`TraceParents` in [MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla) and
[VfsDurabilityTrace.tla](spec/VfsDurabilityTrace.tla) sorts the header's parent entries once with
TLC's native `SortSeq` and finds each path's entry by binary search, so the header's path
identities may be any increasing set rather than a dense range. The sorted entries are bound in a
LET inside `TraceParents`, because TLC evaluates the substituted definitions before it caches the
trace module's own definitions. One assumption checks the header's shape in a single pass: the
sorted entries strictly increase by path, are as many as the paths, and name only those paths.

With both, the M3E public-contract projection of a 7,138-path header, which had spent four hours
without reaching its initial state, checked 25, 50 and 100 events in 42, 44 and 45 seconds; about
36 seconds of each is startup. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#trace-tables-are-built-once-per-tlc-run).

## <a id="the-contract-computes-path-relations-per-use"></a>The contract computes path relations per use, 2026-12-29

[VfsDurability.tla](spec/VfsDurability.tla) defines `Children(p)`, `Ancestors(p)` and `Below(root)`
as expressions evaluated where they are used, not as tables over every path. TLC caches a
zero-arity definition built over the constants only in a module it does not reach through an
`INSTANCE` that substitutes variables, and [MemFsDurability.tla](spec/MemFsDurability.tla) checks
each action against the contract through exactly such an instance; there a table is rebuilt at
every reference, so one directory sync on a 7,138-path header rebuilt N x N tables for longer than
a worker's time limit. Per use, `Ancestors` follows actual parents, a handful of steps.

Whether one path lies in another's subtree is `Under(q, root)`, which walks `q`'s own ancestors.
TLC answers membership in a set comprehension by enumerating the whole set, so `q \in Below(root)`
costs a walk for every path; each per-path test is therefore stated with `Under`, and `Below` is
kept for the places that enumerate a subtree. For the same reason a directory sync decides, for
each path, whether one of that path's ancestors is an entry of the synced directory whose durable
descendants the sync discards (`SyncHides`), rather than searching the directory's children for
every path. Both forms are equivalent to the set forms because the parent relation is acyclic,
which the contract assumes.

The contract's theorems are re-proved by TLAPS over these definitions; the contract's meaning is
unchanged, and the finite Apalache projection keeps its own tabulated ancestors. With them, the
M3E public-contract projection of 100 events on the 7,138-path header checks in about ten seconds
and starts in a few, where the tabulated contract needed about three quarters of a minute.
Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-contract-computes-path-relations-per-use).

## <a id="carried-snapshots-are-sparse"></a>Carried snapshots are sparse, 2026-12-29

`carried` in [MemFsDurability.tla](spec/MemFsDurability.tla) is in-flight durable state: MemFs
tracks directories by path, so a renamed directory's durable subtree is held at its new name
until a sync places it, or a removal drops it. The model encodes it as the Rust `MemFs` does,
sparsely. A snapshot is a function over exactly the paths it records with a node other than
`Absent`, and `carried` is a function over exactly the paths that carry a non-empty snapshot.
`SnapshotAt` and `CarriedAt` read them with `Absent` and the empty snapshot as defaults, and
`Recorded` and `Carrying` build them, dropping what would be empty.

The encoding is canonical, which TLC needs: it identifies states by their values, so two
encodings of one state would be two states. `CarriedSparse`, part of `TypeOK`, checks it. The
encoding is a renaming of states, not a change to the model: every MemFs configuration keeps its
outcome, and its distinct-state count wherever that count does not depend on how TLC's workers
are scheduled. A state's `carried` now grows with the directories renamed and not yet synced,
and their subtrees, rather than with Paths x Paths; on the 7,138-path M3E header the full
25,709-event MemFs trace checks end to end in about two hours.

The rest of the per-path state keeps one entry per header path. It can be restated as the
namespace on entry plus a compacted overlay, one entry per path that differs from its base value
and none for a path returned to it; an append-only log of changes would not do, since its size
follows the history rather than the working set and two histories of one namespace would be two
states. That is worth doing once a header makes one entry per path cost more than the working
set, which is when SR-2 in [CHECKLIST.md](CHECKLIST.md) is taken up. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#carried-snapshots-are-sparse).

## <a id="the-full-durability-run-checks-long-traces-outside-the-tests"></a>The full durability run checks long traces outside the tests, 2026-12-29

> **SUPERSEDED in part, 2026-12-30, by
> [A full-run check that will not stop is killed](#a-full-run-check-that-will-not-stop-is-killed).**
> A stop does not always end at a checkpoint: a check still running a grace period after the
> request is killed. A trace longer than 32,767 events has no checkpoints, so it neither stops at
> one nor resumes. Read that decision before relying on the stop and resume described below.

The full run of [automatic durability traces](#automatic-durability-traces-sample-per-test-process)
is [run-mr2-durability.ps1](../../tools/run-mr2-durability.ps1). It runs the test suite with every
trace selected and `ACADIA_DURABILITY_EXPORT` naming a directory. A trace short enough for the DFS
cross-check is checked when its filesystem is dropped, as without the setting; a longer one, whose
automatic check is BFS alone, is written to the directory instead, beside the TLC configuration the
automatic check would use, which the Rust runner generates in both cases. The script then checks
each written trace with [run-tlc-resumable.ps1](../../tools/run-tlc-resumable.ps1): one TLC worker,
the same JVM settings, checkpoints, longest traces first, a fixed number at a time.

Checking outside the test process is what makes the run resumable. A trace exists only in its
test's memory, so a check run at drop cannot survive an interruption, and the longest traces take
hours. Written to disk, a trace is fixed: a ledger records each trace that passed, keyed by a
digest of the trace with its recorder's name blanked and by a digest of the TLC jar and every spec
module, and an interrupted check resumes from its last completed checkpoint. A marker file stops
the run at the checks' next checkpoints. The evidence is the same check: the same model,
configuration and search, with BFS's postcondition requiring every event to be consumed.
Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-full-durability-run-checks-long-traces-outside-the-tests).

## <a id="a-full-run-check-that-will-not-stop-is-killed"></a>A full-run check that will not stop is killed, 2026-12-30

TLC stops a check at a checkpoint, and it takes checkpoints only between states. A check computing
one state's successors for hours never reaches one, so a stop request cannot be honoured by
waiting. [run-mr2-durability.ps1](../../tools/run-mr2-durability.ps1) therefore kills any check
still running `-StopGraceMinutes` after a stop is requested, two checkpoint intervals by default,
and records it as stopped; it resumes from its last completed checkpoint. With
`-CheckTimeoutMinutes`, a check that runs longer than that in one invocation is killed and recorded
under `timeouts`, and later invocations queue it after every trace that has not timed out. A
timeout is not a failure: the trace is neither accepted nor rejected and stays pending, so the run
cannot finish with it outstanding.

TLC writes a state's level to disk as a 16-bit number, so writing a checkpoint fails with
`TLC_TRACE_TOO_LONG` once a behaviour passes 32,767 states, although the in-memory search has no
such limit. A trace whose behaviour is longer than that is checked with checkpoints off: it is the
same check, but it cannot stop at a checkpoint or resume, and a stop or a timeout loses its
progress. Splitting such a trace so that each part starts from the state the previous part ends in
would restore resumption, at the cost of the runner carrying TLC states between parts. Rationale is
in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-full-run-check-that-will-not-stop-is-killed).

## <a id="memfs-value-decoding-is-not-deeply-recursive"></a>MemFs value decoding is not deeply recursive, 2026-12-29

`Bytes` in [MemFsDurability.tla](spec/MemFsDurability.tla) maps a recorded hex string to its
tokens as a function over token positions, as `VfsDurabilityTrace` does, and `Zeros` and
`OutcomeZeros` build a zero fill by halving. TLC spends many Java stack frames on each recursive
call, and recorded values run to hundreds of bytes, so a definition that recursed once per byte
overflowed the stack on ordinary canopy traces. The definitions are unchanged in meaning; every
MemFs configuration keeps its outcome and, where it does not depend on worker scheduling, its
distinct-state count.

## <a id="an-append-extends-the-write-it-follows"></a>An append extends the write it directly follows, 2026-12-29

MemFs's durability recorder records an append that directly follows a write, creation or append
of the same file, with no event of any kind between them, by extending that event instead of
adding one: the event's value, live data and, for an append, suffix grow by the new suffix. A
stream of small appends therefore costs recording time and trace space in proportion to the
bytes appended, where one event per append, each carrying the whole file, cost the square.

Nothing between the two can observe the intermediate content, since a read, sync, crash, rename
or any other recorded event ends the extension, and both models reach the same state from
appending `a` then `b` as from appending `a` followed by `b` at once, and from writing `v` then
appending `s` as from writing `v` followed by `s`: the content is the concatenation, a pending
write or append is unchanged by a further append, and only an append that creates the file
allocates its inode or resets its synced data. The recorder keeps the extended file's bytes and
takes the extension only when the implementation's result is exactly those bytes followed by the
suffix, so every event still carries what the file held and the model still checks it. Rationale
is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#an-append-extends-the-write-it-follows).

## <a id="tlc-runs-with-a-64-mib-thread-stack"></a>TLC runs with a 64 MiB thread stack, 2026-12-29

> **SUPERSEDED in part, 2026-12-29.** The reservation is 1 GiB (`-Xss1g`), address space committed only as the stack grows, and it is a
> stopgap, not the answer: recursion TLC evaluates must have depth logarithmic in its input or
> bounded by structure such as nesting depth, never linear in paths, events or bytes. Removing the
> linear recursions, after which the default stack suffices, is MR-2.14 in
> [CHECKLIST.md](CHECKLIST.md).

Every TLC launch, through `Get-TlcJvmArguments` in [Tlc.ps1](../../tools/lib/Tlc.ps1) and in the
Rust trace validator, passes `-Xss64m`. TLC evaluates a recursive definition on the Java stack,
many frames per level, and the durability contract's crash outcomes (`CrashStates`) recurse once
per path, so a crash over a namespace of a few dozen paths overflowed the default stack and TLC
stopped without a verdict. Restating `CrashStates` without recursion would change the proved
contract; the stack size changes nothing a proof or a check depends on.

## <a id="a-recorded-crash-outcome-is-checked-without-enumeration"></a>A recorded crash outcome is checked without enumerating the outcomes, 2026-12-29

`CrashOutcomeWith(choice, data)` in [MemFsDurability.tla](spec/MemFsDurability.tla) is MemFs's
selectable crash resolution for one choice of per-path outcomes and one assignment of bytes to
inodes, with the conditions on each stated as predicates over paths and inodes.
`CrashOutcome(choice)` is that relation under an existential over the allowed data, so exhaustive
configurations mean what they did. A trace's `CrashOutcome` event names every path's choice and
records every surviving file's bytes, so [MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla)
takes both from the event and checks them with `CrashOutcomeWith`. Ranging over every function
from paths to choices, and from inodes to values, as the existentials do, is exponential in the
namespace: a recorded outcome over 28 paths never finished.

## <a id="a-step-never-forks-on-a-state-predicate"></a>A step never forks on a state predicate, 2026-12-30

TLC evaluates a step by building successors conjunct by conjunct, and it evaluates `A \/ B` there
as a choice: it continues the rest of the step once with `A` and once with `B`. It does so beneath
`\A` -- which it evaluates as one conjunct per element -- and whether or not either side mentions a
primed variable. A quantified disjunction whose two sides both hold on n elements therefore tries
the rest of the step 2^n times, although every attempt reaches the same successor or none. The
same predicate checked as an invariant is evaluated once, as a Boolean.

So a predicate that a step evaluates never puts `\/` beneath a quantifier. A guard is written
`A => B` and a case split `IF A THEN B ELSE C`: TLC evaluates the antecedent and the condition once
and continues with one branch. A predicate primed as a whole, such as `ContractMatches'`, is
evaluated as a value and does not fork. A disjunction that chooses between genuinely different
successors -- the operations of a next-state relation -- stays a disjunction. The work is MR-2.16
in [CHECKLIST.md](CHECKLIST.md). Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-step-never-forks-on-a-state-predicate).

## <a id="a-steps-per-path-work-is-constant"></a>A step's per-path work is constant, 2026-12-31

> **SUPERSEDED in part, 2026-12-31, by
> [A primed aggregate is bound as a value](#a-primed-aggregate-is-bound-as-a-value).** The
> statement below that TLC evaluates an operator argument once and keeps it for the application
> holds only for an argument that mentions no primed variable; `Keep(data, used)`, whose argument
> names the successor's inodes, was re-evaluated at every use. Read that decision before relying
> on an operator argument to hold an aggregate.

A step that builds a function over every path evaluates its body once per path, so the body's own
cost multiplies by the namespace: a trace of canopy's content store names more than ten thousand
paths. In [MemFsDurability.tla](spec/MemFsDurability.tla) the body never computes an aggregate --
a subtree's snapshot, the inodes the tree names, a move's pairs searched for one path -- and never
tests every child of a directory. Three forms keep it constant:

- An aggregate a body needs is computed once per step and passed as an operator argument, which
  TLC evaluates once and keeps for the application: `RecoveredData(Nodes(durable))`,
  `OutcomeDataAllowedIn(..., Nodes(selected))`, and `Keep(data, used)` before them.
- A question about a snapshot is answered without building it: `BaseNonEmpty` and `BaseEntry`
  read what a directory sync takes for a child.
- A lookup that depends only on constants is a constant table, built once: `MoveOlds` and
  `MoveSource` for moves. A table works only in a module TLC does not reach through an `INSTANCE`,
  where it is rebuilt at every use (see
  [The contract computes path relations per use](#the-contract-computes-path-relations-per-use)),
  so the contract cannot use one.

The child of a synced directory that lies above a path is found by walking that path's few
ancestors (`ChildToward`), not by testing each child. A step still costs the namespace's size,
since it builds functions over every path; making it cost what it changes is TC-3 in
[CHECKLIST.md](CHECKLIST.md). Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-steps-per-path-work-is-constant).

## <a id="traces-that-share-a-history-are-checked-as-one-tree"></a>Traces that share a history are checked as one tree, 2026-12-31

Durability traces whose events agree up to a fork -- a fixture forked per test, a crash outcome
applied to a fork -- are checked in one TLC run as a tree, so their shared history is checked once.
[MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla) consumes an event's successors rather
than the next event: an event's `next` lists them when they are not just the event after it, and
`end` marks the last event of a member trace, whose successor is the end of the trace. A trace
without either field is linear and is checked as before.

A tree has an end per member, so reaching the end of the trace is not acceptance. Each step that
leaves an event for the end prints that event (`EndReached`), and a member is accepted when its
end is printed. A printed line is in TLC's output, which a run resumed from a checkpoint appends
to, whereas TLC does not checkpoint its registers. A family check therefore runs without the
`POSTCONDITION`, and a member whose end was not printed is checked on its own, which reports its
rejection with its own counterexample. A member accepted alone but not in its family is a defect of
the merge, and is reported as an error rather than a rejection.

[family.rs](src/model_trace/family.rs) merges the members as a trie keyed by each event without its
`source`, and merges their headers. A path's number is a member's registration order, so the
shared prefix numbers its paths alike in every member, but after the fork two members can give one
number to different paths. A number that keeps its parent is kept: two branches never share a
state after they diverge, so the same number under the same parent in each is harmless. A number
that a later member puts under another parent is renumbered above every member's numbers, parents
first, in that member's header, moves and events. Without the renumbering the model would place
the path under the other member's parent, and a sync of that parent would make it durable where it
is not. The work is TC-4 in [CHECKLIST.md](CHECKLIST.md). Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#traces-that-share-a-history-are-checked-as-one-tree).

## <a id="the-full-run-checks-families-of-traces"></a>The full run checks families of traces, 2026-12-31

> **SUPERSEDED in part, 2027-01-01, by
> [A full run never waits for a family to fill every slot](#a-full-run-never-waits-for-a-family-to-fill-every-slot).**
> The head-of-queue wait for all a family's workers is superseded. The grouping threshold below
> is supplemented for shorter traces by
> [Short traces share a fixture at a relative threshold](#short-traces-share-a-fixture-at-a-relative-threshold).

[run-mr2-durability.ps1](../../tools/run-mr2-durability.ps1) checks the pending traces of a full
run in families. Two traces are in one family when their configurations agree apart from the trace
file and their first `-FamilyMinShared` events (100 by default) are the same history. Keying a
family on a fixed-length prefix makes membership an equivalence, so every trace is in at most one
family and a family's members share at least that many events. The `acadia-trace-families` binary
groups and merges them with [family.rs](src/model_trace/family.rs), so the supervisor and the tests
merge with one implementation.

A family is one job on one TLC worker per member, up to `-Jobs`, and holds that many of the run's
slots: its branches are independent, and a single worker would serialize them. The job at the head
of the queue waits for its slots rather than letting single traces overtake it, so a family is not
starved. Each member whose end the check prints is recorded in the ledger. A member whose end is
not printed is queued to be checked alone, which reports a rejection against its own trace, and a
trace with a failure on record is never put in a family. A member that a family check completing
without error missed, but that passes alone, is a merge defect: it is recorded and fails the run,
because the tree then claims less than its members. A family is formed from the traces still
pending, and the same members form the same family under the same name, so a stopped family
resumes from its checkpoint and keeps the ends printed before the stop. The work is TC-5 in
[CHECKLIST.md](CHECKLIST.md). Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-full-run-checks-families-of-traces).

## <a id="a-full-run-never-waits-for-a-family-to-fill-every-slot"></a>A full run never waits for a family to fill every slot, 2027-01-01

[run-mr2-durability.ps1](../../tools/run-mr2-durability.ps1) schedules pending checks by the longest
behaviour in each (a family's depth, a single trace's length). It starts a family on as many free
workers as it has members, leaving one slot for a pending single check when possible. It scans past
a head that cannot fit, so shorter work never waits behind it. A checkpoint fixes its worker count:
the family waits for that count, not for its maximum, and other work still passes it. The
scheduler is [Mr2Queue.ps1](../../tools/lib/Mr2Queue.ps1); its no-starvation and checkpoint cases
are [check-mr2-queue.ps1](../../tools/check-mr2-queue.ps1). A fresh family with at least eight
members and depth 1,000 waits for two slots when the run has at least two; a one-worker start of
such a family cannot grow when the other jobs finish.

## <a id="short-traces-share-a-fixture-at-a-relative-threshold"></a>Short traces share a fixture at a relative threshold, 2027-01-01

In [family.rs](src/model_trace/family.rs), a group whose shortest member has fewer than
`FamilyMinShared` events is eligible when the members share at least three quarters of that
shortest length (rounded up) and at least twenty events, or `FamilyMinShared` if it is smaller.
Long members still share the configured number; a group spanning more than twice its shortest
member's length also requires that number, so short traces cannot widen a long fixture on a
generic start. The tree still checks every event of every branch, and a group with an end at a
shared node includes that member. This keeps a short fixture's JVM starts from being paid once
per crash outcome without joining otherwise unrelated short traces. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#short-traces-share-a-fixture-at-a-relative-threshold).

## <a id="long-checks-restart-after-a-sustained-rate-decline"></a>Long checks restart after a sustained rate decline, 2027-01-01

A checkpointable MR-2 check that has run an hour and whose latest three five-minute samples stay
below half of its earlier fifteen-to-thirty-minute window is stopped at its next completed
checkpoint and requeued, once per invocation. The restart uses the same TLC worker count and
preserves the prior printed member ends. A trace above TLC's checkpoint depth limit is never
restarted, and a fresh process cannot inherit the earlier process's rate. The controls are
`-RestartAfterMinutes`, `-RestartRateFraction` and `-RestartSamples`; zero minutes disables it.
The run records the request and the requeue. This is a mitigation for a measured process-age
effect, not a claim that the cause is garbage collection. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#long-checks-restart-after-a-sustained-rate-decline).

## <a id="a-primed-aggregate-is-bound-as-a-value"></a>A primed aggregate is bound as a value, 2026-12-31

TLC evaluates an operator argument lazily. An argument that mentions no primed variable is
evaluated once and kept for the application; one that mentions a primed variable is evaluated
again at every use. MemFs's `Keep(data, used)` receives the inodes a step's successor names --
`Nodes(live')` with the durable inodes of `durable'` and `carried'` -- and tests every inode
against them, so a step recomputed that set once per inode, which is tens of thousands of times
in a long trace. `Keep` therefore binds `used` as the argument of a one-element function, where
it is a bound variable holding its value, and tests the inodes against that. An operator that
uses a primed aggregate once per element binds it the same way; one that reads it once need not.
Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-primed-aggregate-is-bound-as-a-value).

## <a id="the-restated-sync-and-move-stay-a-trace-checking-path"></a>The restated sync and move stay a trace-checking path, 2027-01-01

The contract's own `SyncDir` and `Move` remain its definitions, in the form that builds each
function over every path, and `VfsDurabilityFast`'s restatements remain the path trace checking
takes. The contract's other consumers -- its finite configurations, its proofs and its Apalache
models -- name a handful of paths, where the whole-function form costs nothing and states the
action most plainly; its sync, rename and type theorems unfold that form. Trace checking is the
only consumer that names thousands of paths, and it already takes the restatements, so merging
them into the contract would gain traces nothing and would mean re-proving those theorems against
a form that patches functions. The two forms stay equivalent by `SyncDirFastIsSyncDir` and
`MoveFastIsMove` in the TLAPS registry and by `VfsDurabilityFastCheck` in the TLC sweep, and
nothing is deleted. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-restated-sync-and-move-stay-a-trace-checking-path).

## <a id="traces-check-the-contracts-sync-and-move-through-restatements"></a>Traces check the contract's sync and move through restatements, 2026-12-31

A durability trace steps the contract once per event, and the contract's directory sync and move
build each of their functions over every path, so in a trace naming thousands of paths they cost
the namespace on every such step. The contract is the specification and is TLAPS-proved, so it is
not changed for checking speed. [VfsDurabilityFast.tla](spec/VfsDurabilityFast.tla) extends it
and restates the two actions with the contract's own per-path bodies, evaluated only at the paths
each can change and carried over everywhere else with `@@`, which TLC implements natively:

- A sync of `p` can change `p` itself when it is at the root, `p`'s children, and the durable paths
  below a child whose durable subtree the sync discards. A path below such a child that is already
  absent is left absent either way, so only durable paths are walked, and only when such a child
  exists.
- A move can change only the paths it moves and the paths it places.

[MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla) instantiates the restatements beside
`Vfs` under the same substitutions, and a trace configuration selects them with
`SyncDir <- [VfsDurability] FastSyncDir` and `Move <- [VfsDurability] FastMove`. TLC resolves such
an override only in the root module, which is why the trace module names them. The configurations
acadia's test harness writes, which check every trace a test records, select them; the spec's own
trace configurations check the contract's definitions, and two of them, the main trace and the
move control, are repeated with the restatements, so both paths stay exercised.

A restatement is used because it is equivalent to the action it restates. Its guards are the
contract's, and both forms determine every variable, so agreeing on every step from every state
is equivalence. [VfsDurabilityFastCheck.tla](spec/VfsDurabilityFastCheck.tla) checks that with
TLC from every state of a small domain, and the TLAPS proof is TC-3.2 in
[CHECKLIST.md](CHECKLIST.md). Whether the restatements later replace the contract's own
definitions, or stay a trace-only path, is TC-7. The refinement check `ContractMatches'` runs only
at a crash and is not restated. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#traces-check-the-contracts-sync-and-move-through-restatements).

## <a id="the-vfs-durability-contract-model"></a>The Vfs durability contract model, 2026-12-22

> **SUPERSEDED in part, 2026-12-26, by
> [Staging leftovers are a prior durable state of their name](#staging-leftovers-are-a-prior-durable-state).**
> A rename's target may also recover a staging leftover recorded at it, a directory sync discards
> the staging records of its entries, and a fifth negative control breaks that discard.

[VfsDurability.tla](spec/VfsDurability.tla) owns the public durability contract, independently of
[MemFsDurability.tla](spec/MemFsDurability.tla). State is indexed by path: a live tree, a durable
tree, each file's synced data, whether live and durable names refer to the same object, pending
changes, and possible publication staging data. The last two are finite per-path tags or data, not
operation counters or allocated identities. A crash selects per-path candidates from live or
durable state and filters the result to a well-formed tree. Unknown whole-file data is an abstract
value for indeterminate contents; it never supplies concrete bytes not written to that file.
Append candidates preserve the synced prefix and admit a bounded, indeterminate tail.

A synced file's bytes and names are distinct: syncing a file makes its data durable, syncing its
parent names it, and syncing a root file also names it and discards durable descendants. A rename
carries the source's synced data without allocating an identity. Its target can recover its old
whole value or the source's whole value; when the source has unsynced changes, it can also recover
its last synced data or whole-file indeterminacy, not a mixture of destination and source bytes.
The rename carries an unsynced in-place write's whole-file status across the move; a later append
cannot turn it back into an append-only change. Publication records its data immediately but leaves its name live-only. An old durable name at a
recreated path may reappear after a crash; that is distinct from retaining the new publication's
name, which must carry the publication's exact bytes. The staging candidates are names in the
configured set that share the publication's parent; a crash can materialize one with its bytes.

The [two-path configuration](spec/VfsDurability.cfg) checks the richer data domain, and the
[three-path configuration](spec/VfsDurability-Three.cfg) checks empty and zero data with file
renames in both directions; both are milestone-tier. The [item configuration](spec/VfsDurability-Item.cfg)
checks the smaller two-path domain during ordinary development. [VfsDurabilityWitness.tla](spec/VfsDurabilityWitness.tla) gives
separate witnesses for losing and keeping an unsynced change, a retained append prefix plus a
partial suffix, both rename destinations, a publication name with exact bytes, and a staging
leftover. The composed rename, unsynced overwrite and append scenario separately checks both
reachability and append safety. The four negative controls break file data sync, rename atomicity,
append prefix preservation and publication data sync independently.

## <a id="memfs-durability-refinement-mapping"></a>MemFs durability refinement mapping, 2026-12-22

[MemFsDurability.tla](spec/MemFsDurability.tla) refines [VfsDurability.tla](spec/VfsDurability.tla)
through explicit public actions and a finite abstract history per path. The history is initialized
by the contract and advanced only by the corresponding contract action; inode identities are not
part of it. Live names map directly. Durable names include the effective carried snapshots of
unnamed directories, excluding each snapshot's root marker. Known abstract file data must equal
MemFs's data for that object; unknown whole-file data can resolve to the concrete data, including
MemFs's empty default when no durable bytes exist. Raw model values are hex byte strings (or
single-token test values); each byte is a contract token, with `00` mapped to `0`.

The combined refinement remains a conjunction; its live and durable name/data checks, synced-data
check, same-file identity check and staging check are also named state invariants in each
configuration, so TLC can identify the failing clause. A publication control expects the named
synced-data invariant to fail.

The exhaustive configurations use `QuotientView`: inode labels are ordered by their first live,
durable or carried occurrence at a path, not by their numeric value. Renaming an inode therefore
leaves the view unchanged; distinct inodes still have distinct labels and every alias relation is
preserved. In the three-path topology, swapping its two root children is also an identity when
both are children of the root and every available move has its swapped counterpart. The view is the
set of both orientations, so it needs no arbitrary path ordering. It retains data and abstract
history that can affect future actions. An empty subtree has no live or effective durable name
and no carried snapshot at or below it. There, pending `remove` maps to `none`, and synced history
maps to no data. The same-file flag maps to false unless pending history is `rename` or `publish`,
because `NewName` uses that flag to preserve those tags. A replacement mark is omitted when neither
the durable nor effective durable node is a directory; a carried snapshot takes precedence over the
mark. Rename and publication history stay distinct. Trace configurations omit the view because recorded Rust
path and inode IDs are observations. The `QuotientPreservesIdentity` invariant checks both
orientations: neither merges distinct inodes nor splits one inode.

A directory move carries durable descendants into the destination's unreachable state without
naming the destination itself; syncing its parent can then make them reachable. File renames leave
the replacement bookkeeping unchanged: only directory removals and directory moves mark paths
replaced. The trace records move kind and live observations, not the internal marks, so the model
checks this alignment as an action property and has a control that deliberately marks file moves.
Removing an
unnamed directory drops its carried descendants, including those below an absent ancestor when a
higher named directory is removed. Syncing a root directory names that root. These are public
contract transitions; no MemFs inode, carried snapshot, or replacement set is exposed to a
consumer. Publication maps to one contract publication action, and a negative control that skips
MemFs's durable publication data must violate the refinement.

## <a id="zero-length-append-has-no-torn-tail"></a>Zero-length append has no torn tail, 2026-12-23

A crash after an unsynced append that added no bytes cannot create an indeterminate tail when the
current file's data is known. The contract's known prefix is then the only resolution inside that
append; an unknown tail inherited from an earlier crash can still be carried forward, but with its
existing bound. The synced append prefix is never lost: a selected empty outcome is possible only
when that prefix is empty. The selectable MemFs model makes the concrete inode data an existential
choice, so distinct prefixes and zero-filled tails are checked, not just one representative.
Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#zero-length-append-has-no-torn-tail).

## <a id="memfs-crash-rules-select-at-restart"></a>MemFs crash rules select at restart, 2026-12-23

`CrashPolicy` is a separate effect in `FaultPolicy`: its default and first-matching path rules
are evaluated when `MemFs` restarts, never on a `Vfs` call and never against an operation fault's
schedule. `MemFs::simulate_restart_with` returns an error for an impossible explicit outcome
before ending process views; `FaultyFs::try_simulate_restart` reports the same error for a
configured policy. The ordinary restart remains loss of every unsynced change. The policy can
keep live state, tear an append at an offset from its synced bytes, or select zeros or empty
contents per path. Selected names and bytes become durable for the new boot. The iterator returns
distinct states, not duplicate policies for the same resolution, and is intended for small
fixtures. Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#memfs-crash-rules-select-at-restart).

## <a id="vfs-durability-traces-bind-to-public-actions"></a>Vfs durability traces bind to public actions, 2026-12-23

[VfsDurabilityTrace.tla](spec/VfsDurabilityTrace.tla) replays `VfsDurability` directly. Its
NDJSON header names `VfsDurability`, path identities and parents, optional moves and staging paths;
events use the contract's action names, not MemFs's inode or durable-state bookkeeping. Values
are hex byte strings, with `00` mapped to the contract's zero token. Append and truncate carry
their resulting value; optional live and durable observations name paths and kinds, with known
file bytes when available. Publication is one event at placement. The Rust TLC runner dispatches
this format separately from legacy MemFs metadata. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#vfs-durability-traces-bind-to-public-actions).

## <a id="osfs-durability-traces-are-scoped"></a>OsFs durability traces are scoped, 2026-12-23

`OsFs::trace_durability(root)` opts in to a shared recorder for that scope. Existing regular files
and directories are captured as initial state; this is a fixture baseline, not evidence that an
earlier sync occurred. The sink is released when its callers drop it, and overlapping scopes use
the most specific root. Successful public mutations are recorded in scope order; failed calls and
calls crossing scopes are not events. Publication is recorded at placement, before Unix staging
cleanup, so a cleanup failure cannot hide a placed name. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#osfs-durability-traces-are-scoped).

## <a id="record-log-traces-observe-external-torn-tails"></a>Record-log traces observe external torn tails, 2026-12-24

A record-log read or open that observes a torn tail written outside the recorder emits one
`TornTail` event carrying the known complete records. The trace model treats the suffix as
indeterminate; it does not claim the raw bytes. A failed `RecordLog::append` already records its
interrupted write and emits no duplicate event. This keeps OsFs recovery traces replayable when a
test supplies an external partial or zero-filled tail. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#record-log-traces-observe-external-torn-tails).

## <a id="durability-proof-harnesses-separate-arbitrary-states"></a>Durability proof harnesses separate arbitrary states, 2026-12-24

[VfsDurabilityProof.tla](spec/VfsDurabilityProof.tla) and [RecordLogProof.tla](spec/RecordLogProof.tla)
initialize every state in a finite baseline invariant, check the exact next relation for one step,
and use a separate exact-init configuration to check initiation. A mutant that is enabled only by
an arbitrary state must violate the invariant; the exact model remains the oracle. The record-log
baseline disables frame append to keep its domain small, while its obligations configuration uses
the full frame alphabet. The action consequents are exposed separately from the named temporal
properties; named properties retain their bodies so TLC reports their client names on violations.
Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#durability-proof-harnesses-separate-arbitrary-states).

## <a id="finite-durability-projections-keep-the-exact-models-as-oracles"></a>Finite durability projections keep the exact models as oracles, 2026-12-24

> **SUPERSEDED in part, 2026-12-25, by "Record-log framing is a typed checksum lemma" below.**
> Exact record-log typing is implemented; the recursive parser remains the TLC oracle.

[VfsDurabilityApalache.tla](spec/VfsDurabilityApalache.tla) is a separate finite projection of
[VfsDurability.tla](spec/VfsDurability.tla). Its ancestor table is a supplied fixed-point closure,
its zero padding is supplied, and crash choices are enumerated over a finite node domain. The
projection supports byte lengths through 33; it checks the Vfs action relation without recursive
walks. [VfsDurabilityApalacheCheck.tla](spec/VfsDurabilityApalacheCheck.tla) compares helpers,
crash choices, initialization and the full next relation for one and two paths. Three-path
configurations compare every non-crash action and per-path crash choices against the exact TLC model.

[RecordLogApalache.tla](spec/RecordLogApalache.tla) separately projects framing and parsing for up
to three records. It uses fixed frame and legacy line boundaries, accepts explicitly supplied value
sequences, and exposes a targeted `Open` driver plus a framing invariant for Apalache. The full
next relation remains available and is compared to [RecordLog.tla](spec/RecordLog.tla) by
[RecordLogApalacheCheck.tla](spec/RecordLogApalacheCheck.tla), including frame prefixes and named
fault fixtures. Exact record-log typing remains a separate obligation; trace encoding is outside
this projection. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#finite-durability-projections-keep-the-exact-models-as-oracles).

## <a id="truncate-proof-records-the-requested-cut"></a>Truncate proof records the requested cut, 2026-12-24

[VfsDurabilityTruncateProof.tla](spec/VfsDurabilityTruncateProof.tla) is a local proof harness for
`TruncateKnownPrefix`. It starts from arbitrary known and torn files, at most one per state, and
records the target, requested length, original known prefix and whether a tail was present. The
post-state invariant therefore distinguishes a cut inside the known prefix from extension beyond
it. Zero, boundary, strict interior and torn extension each have a required witness. The mutant
retains the tail after a strict interior cut while preserving the local invariant.

[VfsDurabilityTruncateApalache.tla](spec/VfsDurabilityTruncateApalache.tla) uses the finite Vfs
projection for the same harness; [VfsDurabilityTruncateCheck.tla](spec/VfsDurabilityTruncateCheck.tla)
compares both harnesses under TLC. The largest checked instance has three independent root paths
and byte lengths through three. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#truncate-proof-records-the-requested-cut).

## <a id="synced-file-proof-separates-data-and-parent-names"></a>Synced-file proof separates data and parent names, 2026-12-24

[VfsDurabilitySyncProof.tla](spec/VfsDurabilitySyncProof.tla) gives `SyncedFileSurvives` three
facts: settled live data agrees with the file sync, a settled durable file agrees with that data,
and durable parent names make the settled live and durable file agree. The arbitrary domain selects
one target, its live ancestor directories, independently durable ancestor names, and finite file,
data, pending and sameness choices. It checks the full exact next relation for one step, including
crash, and separately checks the named theorem from model initiation.

[VfsDurabilitySyncApalache.tla](spec/VfsDurabilitySyncApalache.tla) checks the same facts with
finite file and directory sync drivers plus a dedicated crash check;
[VfsDurabilitySyncCheck.tla](spec/VfsDurabilitySyncCheck.tla) compares the harnesses under TLC.
The largest exact arbitrary instance has three paths at depth two; Apalache checks two paths with
distinct A and B values. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#synced-file-proof-separates-data-and-parent-names).

## <a id="publication-proof-separates-target-names-and-staging-leftovers"></a>Publication proof separates target names and staging leftovers, 2026-12-24

[VfsDurabilityPublicationProof.tla](spec/VfsDurabilityPublicationProof.tla) gives
`PublicationBytesDurable` two facts: a pending publication has known live data recorded for crash
selection, and staging paths are never publication targets. Its arbitrary domain selects a target,
old durable data, synced data, pending and sameness choices, and independent staging data. The
recorded crash consequent allows the old durable name to survive but requires a different surviving
file to have the published bytes.

The harness separately witnesses a surviving publication name, the old durable name, a staging
sibling surviving while the target is absent, and publication populating that sibling.
[VfsDurabilityPublicationApalache.tla](spec/VfsDurabilityPublicationApalache.tla) checks the same
facts and crash outcomes; [VfsDurabilityPublicationCheck.tla](spec/VfsDurabilityPublicationCheck.tla)
compares the harnesses under TLC. The largest checked instance has three paths, including a staging
sibling, and distinct A and B values. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#publication-proof-separates-target-names-and-staging-leftovers).

## <a id="append-proof-bounds-the-indeterminate-tail"></a>Append proof bounds the indeterminate tail, 2026-12-24

> **SUPERSEDED in part, 2026-12-26, by
> [Append and rename proofs rest on recorded-sync facts](#append-and-rename-proofs-rest-on-recorded-sync-facts).**
> The append harness's state facts are now the settled data, the pending-append prefix, the rename
> prefix and removed names; durable data comes from the recorded-sync facts, and parent names are
> not among them.

[VfsDurabilityAppendProof.tla](spec/VfsDurabilityAppendProof.tla) gives `AppendKeepsSyncedPrefix`
state facts for the synced prefix, durable data, parent names, and the indeterminate tail bound.
A pending append has a live file and retains its synced prefix even before the name is known to be
the same durable name. Settled states that can enter append must already agree with their recorded
sync data. The crash consequent records the pre-crash live and synced data, so it can bound a torn
result by the current tail limit or, for known live data, by the appended suffix length.

The harness witnesses synced-only, partial, full and torn crash outcomes; the torn witness pins the
bound to two bytes for the known three-byte append case. It also checks a synced torn prefix and the
existing `append-loses-prefix` control. [VfsDurabilityAppendApalache.tla](spec/VfsDurabilityAppendApalache.tla)
uses targeted append and crash drivers; [VfsDurabilityAppendCheck.tla](spec/VfsDurabilityAppendCheck.tla)
compares them to the exact harness. The largest checked instance has three paths at depth two and
byte lengths through three. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#append-proof-bounds-the-indeterminate-tail).

## <a id="rename-proof-preserves-every-move-pair"></a>Rename proof preserves every move pair, 2026-12-25

[VfsDurabilityRenameProof.tla](spec/VfsDurabilityRenameProof.tla) gives `RenameAtomic` state facts
for rename and write markers and checks the whole source node for each configured move pair. It
separates ordinary file moves, directory-root pairs and descendant pairs. The existing
`rename-mixes-destination` control violates the selected-pair consequent when it blends two file
values. [VfsDurabilityRenameApalache.tla](spec/VfsDurabilityRenameApalache.tla) checks the same
root and descendant drivers; [VfsDurabilityRenameCheck.tla](spec/VfsDurabilityRenameCheck.tla)
compares them to the exact harness.

[VfsDurabilityRenameInteraction.tla](spec/VfsDurabilityRenameInteraction.tla) separately checks that
an empty append preserves `rename-write`, file sync settles it to `rename`, parent sync installs the
recorded data, and crash retains it. Its mutant clears the marker on append. The interaction is
also checked by [VfsDurabilityRenameInteractionApalache.tla](spec/VfsDurabilityRenameInteractionApalache.tla)
and compared by [VfsDurabilityRenameInteractionCheck.tla](spec/VfsDurabilityRenameInteractionCheck.tla).
The largest checked move has five paths and a descendant pair. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#rename-proof-preserves-every-move-pair).

## <a id="record-log-framing-is-a-typed-checksum-lemma"></a>Record-log framing is a typed checksum lemma, 2026-12-25

> **SUPERSEDED in part, 2026-12-25, by "TLAPS proof gate and supported recursion" below.**
> The trace adapter decodes index histories; the exact model receives concrete frame byte sequences.

[RecordLog.tla](spec/RecordLog.tla) typechecks with Snowcat. Encoded record histories are
`Seq(Str)`; `Token` is a typed operator constant, `Int => Str`. Exhaustive configurations map it
to `UnusedToken`, which fails if evaluated; [RecordLogTrace.tla](spec/RecordLogTrace.tla) maps it
to `TraceToken` and converts the supplied trace strings into character sequences. The exact
recursive parser remains the TLC oracle; finite Apalache checking uses
[RecordLogApalache.tla](spec/RecordLogApalache.tla).

[RecordLogFramingProof.tla](spec/RecordLogFramingProof.tla) checks complete A/B frames, every
nonempty proper prefix, an invalid final checksum after a complete frame, an invalid middle
checksum, legacy framing and an abstract torn Vfs tail. `checksum-accepts-torn` must violate the
lemma; witnesses separately require a partial frame and an invalid final checksum. The largest
checked instance has two records, with frame and torn-tail combinations through 22 bytes;
[RecordLogApalacheCheck.tla](spec/RecordLogApalacheCheck.tla) compares the exact and finite lemmas.
Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#record-log-framing-is-a-typed-checksum-lemma).

## <a id="record-log-crash-prefix-preserves-acknowledged-history"></a>Record-log crash prefix preserves acknowledged history, 2026-12-25

[RecordLogCrashProof.tla](spec/RecordLogCrashProof.tla) derives `CrashPrefix` from
`AppendKeepsSyncedPrefix` and post-crash framing. The invariant keeps acknowledged and durable
records as prefixes of attempted history, acknowledged records as a prefix of synced records, and
the live parsed prefix inside history. For a pending append, live complete records equal history.
It checks the durable name and file-sync data together and records the pre-crash durable records
for a targeted crash consequent. The `append-without-sync` control must violate the invariant and
the named theorem; witnesses require synced-only, full-unacknowledged and torn outcomes.

[RecordLogCrashApalache.tla](spec/RecordLogCrashApalache.tla) uses a single-root crash driver
that selects a Vfs crash node; [RecordLogCrashCheck.tla](spec/RecordLogCrashCheck.tla) compares
that driver and the proof facts with the exact Vfs crash. Its bounded arbitrary sync selects every
history and proper acknowledged prefix in a smaller fixed-node domain; TLC compares that subset
to the exact arbitrary domain. The largest exact arbitrary instance
has three A records (33 bytes); the distinct A/B arbitrary and bounded crash instances have two
records (22 bytes). Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#record-log-crash-prefix-preserves-acknowledged-history).

## <a id="proof-scale-sweep-retains-exact-oracles"></a>Proof scale sweep retains exact oracles, 2026-12-25

[run-acadia-proof-scale.ps1](../../tools/run-acadia-proof-scale.ps1) generates proof configurations
from fixed levels and runs Apalache plus exact TLC comparisons. The Vfs levels are 3 paths/3 bytes,
5/8 and 8/16; record-log levels are 1, 2 and 3 records (11, 22 and 33 bytes). The scale value is
the unique maximum-length value in each generated Vfs alphabet. The sweep also runs each item's
existing TLC control and baseline comparison separately; a timeout is never a pass.

| Projection | Largest Apalache instance | Largest exact TLC comparison | Boundary |
|---|---|---|---|
| truncate | 8 paths / 16 bytes | 5 paths / 8 bytes | 8/16 exact comparison timed out at 120 seconds |
| sync | 8 / 16 | 8 / 16 | -- |
| publication | 8 / 16, two staging siblings | 8 / 16, two staging siblings | -- |
| append | 8 / 16 | 8 / 16 | -- |
| rename root and descendant | 8 / 16 | 8 / 16 | descendant pair remains 4 to 5 |
| rename interaction | 3 / 3 | 3 / 3 | 5/8 timed out in Apalache (300 seconds) and TLC (120 seconds) |
| framing | 3 records / 33 bytes | 3 / 33 | -- |
| crash | 3 A records / 33 bytes | 3 / 33 | bounded arbitrary sync; distinct A/B crash remains two records |

The interaction reached its final stutter phase in Apalache and five distinct states in TLC at
5/8, but neither completed; higher levels are skipped after a timeout. The truncate comparison
reached 16 distinct states at 8/16 but did not complete. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#proof-scale-sweep-retains-exact-oracles).

## <a id="bounded-lock-safety-is-inductive"></a>Bounded-lock safety is inductive, 2026-12-25

[BoundedLock.tla](spec/BoundedLock.tla) is typed and finite, so
[BoundedLockProof.tla](spec/BoundedLockProof.tla) uses it directly in Apalache rather than a
separate projection. The invariant ties acquisition markers to bounded call states: waiting and
timed-out calls retain evidence, held and finished bounded calls have spent acquisitions, and a
stray hold has a spent owner in the same mode. A new stray transition separately requires a
pending acquisition in that mode. Holder compatibility and timeout safety are checked beside
these facts.

The timeout action records its selected process so a mutant that grants instead of timing out
cannot hide behind the state encoding. Separate controls break compatibility, stray-request
evidence and the pending-acquisition transition. [BoundedLockProofCheck.tla](spec/BoundedLockProofCheck.tla)
compares the harness step to the exact next relation. The exact arbitrary TLC domain has three
processes, two bounded; Apalache checks arbitrary states at eight processes, four bounded, and
sixteen processes, eight bounded. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#bounded-lock-safety-is-inductive).

## <a id="tlaps-proof-gate-and-supported-recursion"></a>TLAPS proof gate and supported recursion, 2026-12-25

[run-tlaps.ps1](../../tools/run-tlaps.ps1) runs the pinned TLAPS 1.6.0-pre commit `b02ff33`
under WSL Ubuntu with `--strict`; it fails on unproved obligations and verifies the binary commit.
[check-run-tlaps.ps1](../../tools/check-run-tlaps.ps1) checks a proved and an intentionally
unproved fixture. The exact Vfs and record-log models use recursive functions rather than
recursive operators so TLAPS can import them; TLC and the finite projections retain the behavior
comparisons. Ancestor sets depend only on constants, so the exact model tabulates them once from a
parent chain it builds as a sequence: TLC does not memoize recursive functions, and a walk per use
costs seconds per step on a fourteen-path trace. Trace index decoding belongs to [RecordLogTrace.tla](spec/RecordLogTrace.tla), while
the exact model accepts concrete frame byte sequences.

[VfsDurabilityTheorems.tla](spec/VfsDurabilityTheorems.tla) proves domain preservation, truncate
action facts and the named truncate theorem. [RecordLogTheorems.tla](spec/RecordLogTheorems.tla)
proves checksum length and abstract-tail facts. [VfsDurabilityTypeTheorems.tla](spec/VfsDurabilityTypeTheorems.tla)
proves the proof typing invariant and the recorded-sync facts hold always. The synced-file,
publication, rename and append theorem modules prove initiation, per-action induction, the crash
consequent, and their theorems from `Spec`. [VfsDurabilityCrashTheorems.tla](spec/VfsDurabilityCrashTheorems.tla)
proves that every crash state is total on `Paths` and takes each path's node from `CrashNodes`; the
recursion is proved once for any node-set operator, because TLAPS applies `WFInductiveDef` only to
a constant-level recursion body, and then instantiated. The same module derives the sync,
publication and rename crash choices and `NodeShape` preservation from that membership, and the
append module derives an append's crash outcomes from it, so `Crash` asserts nothing beyond the
crash states and their tree shape. The rename theorem's move consequent is derived from `Move`
under the move assumptions.
[RecordLogRecursionTheorems.tla](spec/RecordLogRecursionTheorems.tla) proves that the frame history
and the parser's recursive function satisfy their definitions; the parser recurses forward to the
next line, which is well founded by the distance to the end of the bytes. It is kept apart from
`SequenceTheorems`, with which TLAPS cannot apply the natural-number recursion theorem.
[RecordLogParserTheorems.tla](spec/RecordLogParserTheorems.tla) proves that parsing the first `n`
bytes of a history's frames yields the first `n \div 11` records, `ok` at a frame boundary and
`torn` with its cut at the last boundary otherwise, whatever the torn-line policy; the frames are
written as a function of the byte position, so each position names one frame and one token in it.
[RecordLogInstanceTheorems.tla](spec/RecordLogInstanceTheorems.tla) proves that the record log's Vfs
instance meets every assumption of the Vfs model, so the Vfs theorems hold of the log's file.
[RecordLogVfsTheorems.tla](spec/RecordLogVfsTheorems.tla) instantiates the Vfs theorems with the
log's substitutions and proves every record step is a Vfs step or leaves the Vfs state unchanged, so
the Vfs typing, recorded-sync and append invariants hold always and an interrupted append keeps the
synced bytes through a record crash. TLAPS keeps an instance's name on every operator it expands and
uses an instantiated theorem only once the instance's assumptions are proved in its own terms, so the
module first shows each Vfs action the record model uses equals the instantiated theorems' one, and
restates the instance's assumptions under that name.
The strict gate keeps any unproved obligation visible.
Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#tlaps-proof-gate-and-supported-recursion).

## <a id="staging-leftovers-are-a-prior-durable-state"></a>Staging leftovers are a prior durable state of their name, 2026-12-26

A client rename may use a publication's staging name as either endpoint. The staging record at a
path is a file its parent directory may still durably hold, so a crash after an unsynced rename onto
that path may recover it. `RenameAtomic` counts that file among the destination's whole prior
states; a mixture of destination and source is still never a crash outcome. Syncing a directory
commits its entries, so it clears the staging records of its children, and a root-level directory
or file sync clears its own; a move that carries a source's durable entry to a descendant
destination replaces the staging record there too. A staging record therefore implies an absent
durable entry at its path, which is the node-shape fact the proofs use.

`SyncedRenameSurvives` states the guarantee a rename has once it is synced: a renamed name whose
durable entry is the renamed node, under durable parent names, keeps that node through a crash. It
sits beside `RenameAtomic` rather than replacing it, so the existing property keeps its meaning. The
`dir-sync-keeps-staging` control keeps staging records across a directory sync and must violate
it; [VfsDurability-Staging.cfg](spec/VfsDurability-Staging.cfg) checks every contract property
with a staging path and moves, and is milestone-tier. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#staging-leftovers-are-a-prior-durable-state).

## <a id="memfs-case-modes-follow-the-windows-upcase-table"></a>MemFs case modes follow the Windows upcase table, 2026-12-26

`MemFs` has two name modes, chosen when it is constructed and fixed for its lifetime: fully
case-sensitive, and case-preserving but case-insensitive. The second lets tests on any host see
the naming a Windows filesystem gives, including a rename that changes only a name's case. Names
compare by upper-casing each UTF-16 code unit through a table recorded from Windows: the
locale-independent OS table that NTFS's case mapping is built from, not a locale-sensitive upper
casing. The table maps code units, not code points, so a surrogate maps to itself and nothing above U+FFFF is ever
folded. Windows updates the table rarely, and `MemFs` is a testing affordance, so the table is
recorded once and regenerated on demand rather than tracked against later Windows releases. It is
stored in a memory-dense form, since almost every code unit maps to itself. The work is scheduled
in [CHECKLIST.md](CHECKLIST.md) under M3N. `MemFs::new` keeps today's case-sensitive behavior,
and the insensitive mode has its own constructor, so no existing test changes meaning.

## <a id="windows-bmp-upcase-is-recorded-as-non-overlapping-runs"></a>Windows BMP upcase is recorded as non-overlapping runs, 2026-12-28

The checked-in [windows_upcase.rs](src/case/windows_upcase.rs) contains only non-identity BMP
code units. The [generator](../../tools/gen-windows-upcase.ps1) reads invariant `LCMapStringEx`,
checks it against the native single-code-unit `RtlUpcaseUnicodeChar` and ordinal case-insensitive
comparison, and packs consecutive entries with a shared delta and stride into non-overlapping
runs. The [lookup](src/case.rs) finds the last run starting at or before a code unit by binary
search; omitted positions are unchanged. A delta is stored modulo 65536 so it fits in 16 bits;
adding it wraps, including for large backward jumps. Surrogate units are explicitly checked to
stay unchanged. The table is generated only when requested, not compared with future Windows
releases by tests or CI. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#windows-bmp-upcase-is-recorded-as-non-overlapping-runs).

## <a id="memfs-spelling-is-separate-from-its-comparison-key"></a>MemFs spelling is separate from its comparison key, 2026-12-28

The [MemFs name](src/mem/name.rs) stores the spelling separately from its comparison key only when
they differ. Every tree and bookkeeping map compares keys, not spellings; this keeps dirty paths,
carried snapshots and unnamed marks equivalent across caller spellings. A case-only rename updates
the live key's spelling in place and marks its parent for reconciliation. Syncing a parent carries
the live spelling into its durable tree; root file and directory syncs can also do so at the
implicit root. Crash policies compare folded names in this mode; selected outcomes and the
enumeration of distinct crash states retain spelling differences. The default mode still uses
native exact comparison and allocates one name value.

## <a id="spelling-only-renames-are-one-path-in-durability-traces"></a>Spelling-only renames are one path in durability traces, 2026-12-28

The MemFs recorder identifies each path by its comparison key, not the spelling a caller used.
The Windows OsFs recorder folds UTF-16 code units in normal path components and the drive or UNC
prefix with the same table; on Unix its path key remains exact. A spelling-only rename emits
`Rename { path }`: it is an existing path whose state is unchanged, not a configured `Move` with
a self pair (the move assumptions forbid a path being both source and destination).
[MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla) and
[VfsDurabilityTrace.tla](spec/VfsDurabilityTrace.tla) dispatch it to the contract's in-place
rename, so later operations through either spelling use the same model path. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#spelling-only-renames-are-one-path-in-durability-traces).

## <a id="move-descriptions-describe-real-renames"></a>Move descriptions describe real renames, 2026-12-26

A configured move lists its root pair and, for a directory, where each path in the renamed
subtree goes. [VfsDurability.tla](spec/VfsDurability.tla) assumes every move describes a real
rename: it includes the root pair, places each path once, never places a path onto one it moves,
and moves only paths below its source. These are assumptions on the `Moves` constant, not checks in
`Move`: a malformed description stops TLC before any state is explored rather than leaving a rename
that never happens and a property that holds vacuously. A rename of a name onto itself never
reaches `Move`; `Rename` takes it as a step that changes nothing. The implementation never sees a
move description. The durability trace recorders build one by walking the source just before a
rename that then succeeds, which meets all four rules by construction, so a malformed description
in a trace is a recorder defect, and TLC reports it as one. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#move-descriptions-describe-real-renames).

## <a id="the-proofs-type-the-state-with-their-own-invariant"></a>The proofs type the state with their own invariant, 2026-12-26

The durability proofs read the state through `ProofTypes` in
[VfsDurability.tla](spec/VfsDurability.tla), not `TypeOK`: every variable is a function on `Paths`,
every node is absent, a directory, or a file record whose contents are a string sequence no longer
than `MaxLen`, whose tail flag is a boolean and whose tail limit is at most `MaxLen`, and every
pending marker and `same` flag is one of its known values. The bounds are what let an append's torn
tail be bounded by the synced data's. [VfsDurabilityTypeTheorems.tla](spec/VfsDurabilityTypeTheorems.tla)
proves it holds always together with `StagingWhereAbsent`, the fact that a staging file stands only
where the durable tree has no entry; `NodeShape` follows from the two. The proof rests on two named
assumptions about the configuration, `ValuesAreStrings` and `MaxLenBounds`, which TLC evaluates for
every configuration.

`TypeOK` stays TLC's check. It is stronger, since it draws file contents from `Values` and
requires the live tree's shape, and it is not inductive for every `Values`: a torn prefix of one
value need not be a prefix of any value TLC enumerates. `ProofTypes` does not depend on what
`Values` contains, so it is inductive as written. Every Vfs configuration also checks it as an
invariant, so a model change that breaks it is reported by TLC before a proof is attempted.
Strengthening the proofs to `TypeOK` is open to a later need; nothing scheduled requires it.
Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-proofs-type-the-state-with-their-own-invariant).

## <a id="a-carried-durable-entry-keeps-its-sources-identity"></a>A carried durable entry keeps its source's identity, 2026-12-26

When `Move` carries a descendant's durable entry to its new path, the `same` flag there says the
entry is the live node only if it was at the source: `same[old]` is carried with it. `same` states
that the durable entry and the live name refer to one object, and a move changes neither object,
so the flag cannot become true by moving. Setting it whenever an entry is carried let a later file
sync at the new path write a newly published file's bytes into the old file's durable entry, a
recovery no filesystem gives. The rename tree harness checks `RenameCarrySame`, that no move pair
gains the flag; it fails when the source's flag is ignored. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-carried-durable-entry-keeps-its-sources-identity).

## <a id="append-and-rename-proofs-rest-on-recorded-sync-facts"></a>Append and rename proofs rest on recorded-sync facts, 2026-12-26

`RecordedSyncFacts` in [VfsDurability.tla](spec/VfsDurability.tla) relates each path's recorded sync
to its live and durable nodes: a live file with no recorded sync and no pending write has no torn
tail, a durable entry that is the live file holds a torn tail when nothing was recorded, and
otherwise holds exactly the recorded data. They hold always, and with the typing invariant they
give both `SyncedRenameSurvives` and the durable side of `AppendKeepsSyncedPrefix`.

The append harness's invariant in [VfsDurabilityAppendProof.tla](spec/VfsDurabilityAppendProof.tla)
is four per-path facts: settled and published files equal their recorded data, a pending append
or rename keeps the recorded data as a prefix of the live file and within its tail bound, and a
removed name has no live node. A rename carries an unsynced append's prefix relation rather than
equality, so it shares the append fact. An append's crash outcomes are derived from `CrashNodes`,
and `Crash` no longer asserts them.

The append and rename harnesses each check their invariants on the exact model with moves and a
staging path ([VfsDurabilityAppendProof-Moves.cfg](spec/VfsDurabilityAppendProof-Moves.cfg),
[VfsDurabilityRenameProof-Model.cfg](spec/VfsDurabilityRenameProof-Model.cfg)), and their
arbitrary initial states satisfy the recorded-sync facts, so an inductive check starts only from
states the proved invariants allow. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#append-and-rename-proofs-rest-on-recorded-sync-facts).

## <a id="the-record-log-states-its-tokens-and-file-size"></a>The record log states its tokens and file size, 2026-12-27

[RecordLog.tla](spec/RecordLog.tla) assumes what its configuration must satisfy, in terms of the
constants a configuration sets. `PayloadsAreTokens`: every payload is a string and none is the line
terminator, so a frame parses back to its payload. `ConfiguredValuesFitTheLog`: every configured value
sequence is a token sequence no longer than `11 * MaxRecords`, since the log holds at most
`MaxRecords` frames of eleven tokens. Nothing is assumed finite; what the Vfs instance needs is a
longest value, and the file size gives one.

[RecordLogInstanceTheorems.tla](spec/RecordLogInstanceTheorems.tla) derives the instance's
assumptions from these: every value the log can hold is a token sequence within `LogBound`, its
frames or a fault seed, so `MaxLen` exists and bounds them, and the single log path has no ancestors.
`UnreadableLiteralsAreStrings` states that the newline and brace literals are strings. It is a fact
of the language, assumed only because the proof backends cannot read those literals, and TLC checks
it like any other assumption.

`Framed` adds a frame to each earlier value as a union over payloads of single-variable images, the
same set as the two-variable comprehension, because no proof backend in the pinned TLAPS supports a
set comprehension over two bound variables. The assumptions the proofs cite are named. Rationale is
in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-record-log-states-its-tokens-and-file-size).

## <a id="record-log-proofs-rest-on-the-phase-shape"></a>Record-log proofs rest on the phase shape, 2026-12-27

`RecordShape` in [RecordLogCrashProof.tla](spec/RecordLogCrashProof.tla) is the record log's
inductive invariant for the TLAPS proofs. Each phase fixes the log file's live, synced and durable
entries; every file it allows holds a prefix of the attempted history's frames, and the acknowledged
records are a prefix of history no longer than the whole records synced. A ready file's tail is
indeterminate exactly when its limit is non-zero. With the parser's closed form, a read of any such
file reports the history prefix of its whole records and is torn exactly when a record is partial or
the tail is indeterminate, so `TornTailState` follows from the shape.

[RecordLogShapeTheorems.tla](spec/RecordLogShapeTheorems.tla) proves the shape, the phase's range
and the Vfs invariants together inductive over every record action, and `TornTailState` always. A
crash's survivors are read from the Vfs crash nodes at the log's path: with nothing pending the live
file survives, and during an append a frame prefix at least as long as the synced one survives,
possibly with an indeterminate tail.

`CrashInvariant` remains the invariant TLC checks by induction from arbitrary states. It states facts
about parsed reads where the shape states bytes, and it states one fact the shape does not: during an
append, fewer records are acknowledged than attempted. The client properties rest on the shape, so the
proofs do not carry `CrashInvariant`. [RecordLogCrashProof-Shape.cfg](spec/RecordLogCrashProof-Shape.cfg)
checks the shape on the exact model. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#record-log-proofs-rest-on-the-phase-shape).

## <a id="record-log-client-theorems-assume-no-seeded-fault"></a>Record-log client theorems assume no seeded fault, 2026-12-27

[RecordLogClientTheorems.tla](spec/RecordLogClientTheorems.tla) proves `Spec => CrashPrefix`,
`TornTailRecognized`, `OpenCutsTorn`, `OpenNamesFile` and `ClearDurable` for `Fault = "none"`, each
property's step following from the phase shape. The other `Fault` values configure negative controls
and seeded inputs: `append-without-sync` must violate `CrashPrefix`, and the checksum, legacy and
corrupt seeds exercise the reader on input the log never writes. TLC checks those configurations for
the outcomes their headers state; a theorem over every `Fault` would be false by design.

A crash's effect on reads comes from the survivors of the log path's crash nodes. Nothing survives when
nothing was synced, and otherwise a frame prefix no shorter than the synced one survives, so the records
read after a crash extend the durable and acknowledged records and lie within the attempted history.
Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#record-log-client-theorems-assume-no-seeded-fault).

## <a id="a-torn-record-file-is-stated-on-its-frames"></a>A torn record file is stated on its frames, 2026-12-27

`RawTorn` in [RecordLog.tla](spec/RecordLog.tla) says when a file is torn without calling the
reader that `TornTailRecognized` checks: the file has an indeterminate tail, or after some k valid
frames comes one final line that is not a frame and is not a first line without a checksum, which
the reader treats as a legacy file (`TornAfter`). A torn status is therefore an independent claim
about the bytes, and a reader that misclassifies a final line violates the property. Lines before
the final one are frames by construction of the definition, so a file whose earlier line is
corrupt is not torn; the reader reports it corrupt.

[RecordLogApalache.tla](spec/RecordLogApalache.tla) states the same definition with every range
bounded by a constant, and [RecordLogApalacheCheck.tla](spec/RecordLogApalacheCheck.tla) compares
the two on every configured file. The proofs show a read is torn for every torn file the phase
shape allows: whole frames are never torn, because past any k frames either a frame's terminator
comes before the end or what remains is exactly the next frame (`WholeFramesNotTorn` in
[RecordLogParserTheorems.tla](spec/RecordLogParserTheorems.tla)). `ReadWithoutChecksumFault` in
[RecordLogTheorems.tla](spec/RecordLogTheorems.tla) states what a read is without the checksum
fault. Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-torn-record-file-is-stated-on-its-frames).

## <a id="staging-and-carry-rules-have-checks-that-can-fail"></a>Staging and carry rules have checks that can fail, 2026-12-27

Three contract rules are checked in TLC by configurations that reach them.
[VfsDurability-RootStaging.cfg](spec/VfsDurability-RootStaging.cfg) puts two paths at the root, so
a publish leaves a staging file that a rename then lands on, and a root-level sync must clear it.
`RenameTreeStagingInit` in [VfsDurabilityRenameProof.tla](spec/VfsDurabilityRenameProof.tla) starts
the tree harness with a staging leftover at the moved descendant's destination, which the move
must replace ([VfsDurabilityRenameProof-TreeStaging.cfg](spec/VfsDurabilityRenameProof-TreeStaging.cfg)).
The tree configurations check that a carried entry is the live node only if it was at its source.
Each rule has a probe under [spec/probes](spec/probes) that fails when the rule is broken. Rationale
is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#staging-and-carry-rules-have-checks-that-can-fail).