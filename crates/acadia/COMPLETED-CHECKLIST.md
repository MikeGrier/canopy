# COMPLETED CHECKLIST -- acadia

Append-only archive of completed items from [CHECKLIST.md](CHECKLIST.md).

## Moved 2026-11-10 -- MemFs directory sync cost

### <a id="mf-1"></a>MF-1 -- Make a `MemFs` directory sync cost what changed rather than the directory's size. *(completed 2026-11-10 19:36:32 -05:00)*

A directory sync reconciled every entry, so a store syncing a partition root after each new
shard was quadratic in the shard count; profiling the content-store scale tests put most of
their time in `MemFs::fsync`. Each directory now records the names changed since its last
sync and a sync reconciles only those, or everything after a wholesale replacement. The
design and its oracle are recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md) "MemFs directory
sync costs what changed". A revert-probe that dropped the record a rename makes in its
destination parent failed the differential test against the full-reconcile oracle.

### <a id="mf-2"></a>MF-2 -- Add `MemFs::fork`, an independent copy of a filesystem's whole state, so a fixture is built once. *(completed 2026-11-10)*

Tests that need the same expensive populated store each built their own; a fork copies the
live and durable trees and every piece of pending bookkeeping, so a crash of the fork behaves
exactly as a crash of the original would have, and the two never affect each other. Locks are
not copied, because they belong to their holders. Recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md)
"MemFs fork".

## Moved 2026-11-12 -- Non-blocking primitives for canopy's coordination layer (M1 of [CHECKLIST.md](CHECKLIST.md))

### <a id="ac-1"></a>AC-1 -- Add `Vfs::try_lock`, `Vfs::publish_new` and `MemFs` simulated processes with abandonment, over every backend. *(completed 2026-11-12 21:51:42 -05:00)*

The decisions are in [DESIGN-NOTES.md](DESIGN-NOTES.md) "Locks on a file or a range of one, taken
without waiting" and "Publishing a file only where nothing is". `try_lock` takes `LockFileEx`
locks on Windows and open-file-description locks on Linux, one handle per guard, and refuses a
conflict at once; `MemFs` keeps a lock table per filesystem, refuses reads and writes inside a
locked span as Windows does, and gives each simulated process its own view, whose `abandon`
releases its locks without its guards. `publish_new` stages, syncs and hard-links on `OsFs`, and
publishes durable bytes under a not-yet-durable name in one step on `MemFs`. `FaultyFs` forwards
both and can fail either. The `vfs-lock-holder` fixture in `canopy-lock-holder` checks real
processes killed outright, on Windows and on Linux under WSL. Running that suite on Linux showed
that a lock released only by closing its handle outlives the guard while a concurrently forked
child holds the description, so `OsFs` releases its Unix locks explicitly, `lock_exclusive`'s
included.

### <a id="ac-3"></a>AC-3 -- Add `Signal`, a sealed level with raise, lower and a bounded wait: a manual-reset event on Windows, an `eventfd` on Linux, a condition variable elsewhere. *(completed 2026-11-12 22:07:20 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "A signal is a level, one per platform behind
a sealed trait". `EventSignal` implements `AsHandle` and `EventFdSignal` implements `AsFd`;
`CondvarSignal` exists on every target and is `PlatformSignal` where neither does. The same tests
run over `CondvarSignal` and the platform's signal on Windows and on Linux under WSL, and a test on
each platform waits on the native object with `WaitForSingleObject` or `poll`. A revert-probe that
made the event auto-reset failed exactly the tests that depend on it being a level.

## Moved 2026-11-12 -- Blocking exclusion for canopy's coordination layer (M2 of [CHECKLIST.md](CHECKLIST.md))

### <a id="ac-2"></a>AC-2 -- Add `Vfs::lock`, the waiting form of `try_lock`, over every backend, woken by a release or a holder's death. *(completed 2026-11-12 22:14:11 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "A lock may be waited for, without a bound".
It landed ahead of canopy's MP-7, which the checklist had placed before it but on which it does not
depend. `OsFs` waits in the kernel's lock call, `MemFs` on a condition variable that every release
and abandonment wakes, and `FaultyFs` can fail it before any wait. The unit tests cover a waiter let
in by a dropped guard, every shared waiter let in by one release, a waiter for free bytes never
waiting, and a simulated death letting a waiter in while an unrelated death does not; the
cross-process suite has waiters woken by a killed holder, for a file and for a range, and a waiting
process let in when this one lets go, on Windows and on Linux under WSL. Removing the wake from
`MemFs`'s abandonment failed the simulated-death test.

## Moved 2026-11-13 -- Waiting on a signal without a thread of the caller's own (M3 of [CHECKLIST.md](CHECKLIST.md))

### <a id="ac-4"></a>AC-4 -- Add `Signal::watch`, which runs a callback on a thread pool each time the signal is found raised, on acadia's own registration of the object. *(completed 2026-11-13 12:57:30 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md) "A signal is watched on a thread pool, by
acadia, on its own object". Windows uses a `windows-threadpool-sys` `ThreadpoolWait` on a
wait-only duplicate of the event, re-armed after each callback; Linux a process-wide `epoll`
service with one-shot registrations; `CondvarSignal` a thread per watch. The tests run over
`CondvarSignal` and the platform's signal on Windows and on Linux under WSL: a raise runs the
callback, a lowered signal does not, a signal raised before the watch runs it, a callback leaving
the signal raised runs again, runs never overlap, many raises from many threads lead to a run that
finds them all, a drop waits for a running callback, a dropped watch is not run, a watch dropped by
its own callback returns and is not run again, and many watches of many signals each run. Removing
the Windows re-arm failed the run-again and no-overlap tests; skipping the condition-variable
watch's join failed the drop-waits test.

## Moved 2026-11-15 -- Stepping the shared implementation for conformance replay (M4 of [CHECKLIST.md](CHECKLIST.md))

### <a id="ac-5"></a>AC-5 -- A test-support step hook in the shared coordination implementation, with the step vocabulary and interface agreed with the engineer. *(completed 2026-11-15 18:07:11 -05:00)*

`SharedFactory::with_hook` gives participants that announce each step changing the shared words
before it acts, and `inspect` reads the words without a lock. Tests drive a hooked participant
through a new state's recovery, a clean release, settled, nested and unresolved operations, a
holder found dead and a host restart, and check each announcement's order and that the words a hook
reads at each are those from before the step. Writing them showed that a dead holder's record
outlives it only while another participant keeps the words' epoch. Decision:
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-shared-implementation-announces-its-steps-to-a-test-support-hook-2026-11-15).

## Moved 2026-11-17 -- MemFs durability reference model

### <a id="m13-1"></a>M13-1 -- `MemFs` has an independent durability reference model, replay bridge, controls and probes. *(completed 2026-11-17 12:39:51 -05:00)*

[MemFsDurability.tla](spec/MemFsDurability.tla) models live and durable names, inode-tagged files,
separate live and durable bytes, directory-carried snapshots, rename, sync, removal and crash over a
bounded path topology. [MemFsScenarios.tla](spec/MemFsScenarios.tla) reaches the four historical
regressions named by the work item: one inode under two names after one parent sync, a directory
replacing a durable file, a moved directory carried over a replacement, and an unnamed nested
directory lost by crash. The controls break file-data sync, name sync, carried refresh and crash
rollback; each is caught by `ScenarioExpected`, and the probe corpus reports every mutant caught.

[mem_model.rs](src/tests/mem_model.rs) replays the corresponding VFS actions through `MemFs`, audits
reference counts after every step and checks the crash projection; a test-only inode hook proves the
two surviving names identify one inode. The same bridge covers ordinary create/write/fsync, lost
unsynced names, directory-name boundaries, removal and full durability cases. The design and its
rationale are recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md) "MemFs durability reference and
replay" and [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "A finite path model carries the durability
facts MemFs must preserve".

## Moved 2026-11-17 -- Recursive removal in the MemFs durability reference

### <a id="m14-1"></a>M14-1 -- The MemFs durability reference models recursive directory removal, with scenarios, controls, probes and replay. *(completed 2026-11-17 15:01:39 -05:00)*

[MemFsDurability.tla](spec/MemFsDurability.tla) gains `RemoveTree` for `remove_dir_all`, and both
removals now drop carried snapshots at or beneath the removed path, as `MemFs` does.
[MemFsScenarios.tla](spec/MemFsScenarios.tla) witnesses an unsynced recursive removal undone by a
crash, a synced one surviving it, and a moved directory recreated empty after a recursive or an
empty-directory removal. Four controls and probes break the snapshot drop on each removal, leave
descendants behind, and make removal durable without a sync; each is caught.
[mem_model.rs](src/tests/mem_model.rs) replays the four scenarios through `MemFs`. A revert-probe
that skipped `drop_carried_under` in `remove_dir`, and then in `remove_dir_all`, failed the
matching recreate replay each time, so the replay pins the snapshot drop on both paths. Decision:
[DESIGN-NOTES.md](DESIGN-NOTES.md) "MemFs directory removal in the durability reference".

## Moved 2026-11-17 -- Fixes from the 2026-11-17 acadia review

### <a id="m15-1"></a>M15-1 -- `OsFs::publish_new` skips a staging name a crashed process left behind instead of failing. *(completed 2026-11-17 16:13:31 -05:00)*

`publish_new` stages through `publish_staged`, which tries up to `STAGING_ATTEMPTS` names, skips a
taken one without removing it, and fails as `Other` -- never `AlreadyExists` -- if every name is
taken. Unit tests beside `os.rs` pre-create the colliding sibling, exhaust every name, and check
that a taken target is still refused after a skipped staging name. Decision:
[DESIGN-NOTES.md](DESIGN-NOTES.md) "Review fixes: stale staging names and abandonment during a
change".

### <a id="m15-2"></a>M15-2 -- An abandoned file-based participant changes no record once `abandon` returns. *(completed 2026-11-17 16:13:31 -05:00)*

`FileCoordination::publishing` holds the table of holds across each change to a record --
`replace_whole`, the fence, the ownership record, registry entries and the reservation -- and
refuses once the participant is abandoned; a release whose bookkeeping races an abandonment
reports nothing. Two tests pause a change in flight and abandon the participant from another
thread: one shows the abandonment waits and refuses every later change, the other races a real
acquisition and checks the state left is one a death could leave. A revert-probe that released the
table before the change failed both. canopy's shared-publication replay abandoned a store while
its call was parked inside a change, which now waits forever; its process end fails the parked call
first, as the coordination replay already did. Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md)
"Review fixes: stale staging names and abandonment during a change".

### <a id="m15-3"></a>M15-3 -- The coordination tests' atomics use acquire and release orderings rather than `SeqCst`. *(completed 2026-11-17 16:13:31 -05:00)*

## Moved 2026-11-17 -- Fixes from the second 2026-11-17 acadia review

Decision for every item below: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Second review fixes: lock-free
sampling, MemFs naming and lock checks".

### <a id="m16-1"></a>M16-1 -- A file-based sample takes no lock, so it never waits for its own participant's change in progress. *(completed 2026-11-17 17:12:24 -05:00)*

The abandoned flag is an atomic beside the table of holds, written only under the table. A test
parks a change and samples the same participant; a revert-probe taking the table in `alive()` made
the sample wait and the test fail.

### <a id="m16-2"></a>M16-2 -- File-based creation stops when its participant is abandoned while an artifact is made. *(completed 2026-11-17 17:12:24 -05:00)*

`create` checks liveness before and after each `make`. A test whose maker abandons the participant
checks that creation stops after that artifact and is resumed by the next participant; removing
the checks made it fail.

### <a id="m16-3"></a>M16-3 -- `MemFs` keeps a moved directory's durable descendants when the descendant and then the parent are synced. *(completed 2026-11-17 17:12:24 -05:00)*

A directory sync marks a path unnamed only when the durable tree lacks it after the snapshots above
it are materialized. Scenario `moved-descendant-sync` and replay
`mem_model_moved_directory_keeps_its_durable_descendant` pin it; the replay failed against the
previous `mem.rs`.

### <a id="m16-4"></a>M16-4 -- `MemFs` does not let a directory rename name a descendant the moved directory never named. *(completed 2026-11-17 17:12:24 -05:00)*

A rename carries the unnamed marks beneath the moved directory to its new path. Scenario
`moved-unnamed-child` and replay `mem_model_moved_directory_does_not_name_its_unnamed_child` pin
it; the replay failed against the previous `mem.rs`.

### <a id="m16-5"></a>M16-5 -- `MemFs` checks locks atomically with the operation they guard. *(completed 2026-11-17 17:12:24 -05:00)*

`Holds` keeps the lock table guard until the operation's change is made. A test-only hook pauses
a write just after its check while another process takes a shared lock; the test shows the lock
waits for the write and its bytes do not change. Releasing the table across the hook made it fail.

### <a id="m16-6"></a>M16-6 -- The shared implementation's in-process model is keyed as `MemFs` resolves a path. *(completed 2026-11-17 17:12:24 -05:00)*

`model_root` applies `..` and drops prefixes and `.`. Tests cover the spellings and two
participants opened through aliased paths sharing one state.

### <a id="m16-7"></a>M16-7 -- Linux `wait_native` reports a hung-up or failed descriptor as an error. *(completed 2026-11-17 17:12:24 -05:00)*

Readable data is reported first; otherwise `POLLNVAL`, `POLLERR` and `POLLHUP` are errors, as
`wait_native_any` reports them. A Linux test on a pipe whose writer closed checks both, run under
WSL through the `canopy-wsl` bridge.

## Moved 2026-11-17 -- Splitting `mem.rs`

### <a id="m17-1"></a>M17-1 -- [mem.rs](src/mem.rs) is split: its `Vfs` implementation moves to [vfs.rs](src/mem/vfs.rs). *(completed 2026-11-17 17:31:00 -05:00)*

`impl Vfs for MemFs`, with the `Resolved` enum only it uses, moved whole into the child module
`mem::vfs` in split commit `9086f92`. The fracture is the filesystem's operation surface against
the two-tree model it operates on: the operations only call the parent's private types, fields and
bookkeeping helpers, which a child module can see, so the cut needed no visibility change. The
durable-tree helpers named as the first candidate were rejected because the parent calls them,
which would have needed widening. `cargo fmt` was a no-op on the moved code, and `git blame -w
-C1 -C1` attributes only the provenance header of [vfs.rs](src/mem/vfs.rs) to the split.

## Moved 2026-11-17 -- Fixes from the third 2026-11-17 acadia review

Decision for every item below: [DESIGN-NOTES.md](DESIGN-NOTES.md) "MemFs marks travel with what
they describe; empty lock ranges; the poller retires outside its lock".

### <a id="m18-1"></a>M18-1 -- A `MemFs` directory sync drops stale unnamed marks, so a file synced where an unnamed directory stood survives a crash. *(completed 2026-11-17 19:33:25 -05:00)*

A sync keeps marks only beneath children that are live directories, and a sync that replaces a
durable directory drops the marks beneath it. Scenario `file-over-unnamed-dir` and replay
`mem_model_a_file_synced_where_an_unnamed_directory_stood_survives` pin it; the replay failed
against the committed `mem.rs`.

### <a id="m18-2"></a>M18-2 -- A moved `MemFs` directory's unnamed marks travel with its carried snapshot and apply when it is materialized. *(completed 2026-11-17 19:33:25 -05:00)*

Scenarios `rename-over-stale-mark` and `rename-keeps-old-dst`, with replays
`mem_model_a_renamed_directory_drops_its_stale_marks_when_named` and
`mem_model_a_renamed_directory_keeps_its_old_contents_until_named`, pin it. Both replays failed
against the committed code; the second shows that copying the marks to the destination at rename
time, as `M16-4` did, loses the destination's durable contents on a crash before the parent sync.

### <a id="m18-3"></a>M18-3 -- An empty byte range overlaps no `MemFs` lock. *(completed 2026-11-17 19:33:25 -05:00)*

Zero-length reads, reads at end of file, empty appends and same-length truncations under another
process's exclusive lock succeed; the test failed when `overlaps` admitted an empty range.

### <a id="m18-4"></a>M18-4 -- A `MemFs` rename of a path onto itself resolves the source first. *(completed 2026-11-17 19:33:25 -05:00)*

A missing source and a missing parent fail as on `OsFs`, and an existing path still renames onto
itself; the conformance test runs against both filesystems.

### <a id="m18-5"></a>M18-5 -- The file poller drops retired registrations after releasing its state. *(completed 2026-11-17 19:33:25 -05:00)*

A test registration whose drop withdraws another notice reaches the poller's retirement; with the
retirement inside the lock the poller deadlocked and the test hung.

## Moved 2026-11-17 -- An identical creator finds the store it asked for

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "An identical creator finds the store it asked for".

### <a id="m19-1"></a>M19-1 -- `Creation::create` returns `Created::Existing` when it finds the marker under its own implementation's reservation for its inputs. *(completed 2026-11-17 21:26:02 -05:00)*

Both implementations decide it at either reading and make the marker durable before returning.
Revert-probes pin both halves in both implementations: reporting the old refusal failed exactly the
tests of an identical creator after a finished, a racing, a waited-for and an unsynced creation, and
skipping the marker's sync failed only the tests whose crash after finding the store would lose an
unsynced marker. Canopy's `Creation` replay still holds the code to the corpus exported before
canopy's M15-1, so it fails on the traces in which an identical creator ends at a finished store
until canopy's M15-2 re-exports it.

## Moved 2026-11-17 -- A creation's own publication leftovers do not occupy its root

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "A creation's own publication leftovers are its
artifacts'".

### <a id="m20-1"></a>M20-1 -- `Creation::create` reads an artifact's `publish_new` staging sibling as that artifact. *(completed 2026-11-17 21:55:24 -05:00)*

`PUBLISHING_INFIX` and `is_publication_staging_of` name the convention in the `Vfs` contract, and
`OsFs` builds its staging names from them. A revert-probe that stopped both implementations
recognizing the sibling failed exactly the two tests of a creation resumed beside a leftover, while
a leftover with no reservation, or beside no artifact, still occupies the root.

## Moved 2026-11-17 -- A published file can be replaced at once on Windows

### <a id="m21-1"></a>M21-1 -- On Windows `publish_new` moves its staged file into place without replacing, so a rename can replace what it published at once. *(completed 2026-11-17 22:33:07 -05:00)*

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A publication is a move on Windows". `OsFs`
gives the staged file its name with `MoveFileExW` and no replace flag; Unix keeps the hard link.
`publish_new`'s contract now promises the published file has one name. Two `os` tests were added:
publishing and at once replacing a file by a rename, and a directory at the name refusing the
publication without leaving a staging sibling. Revert-probe: with the hard link, the replace test
failed on this host. Canopy's cross-process creation tests, which had failed in about half of runs,
passed 20 looped runs, and the `os` tests pass under WSL.

## Moved 2026-11-17 -- Fixes from the fourth 2026-11-17 acadia review

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Fourth review fixes: markers, plan names, recovery
order, foreign roots and MemFs locks", which also records the findings that did not hold. Each fix
was shown by a failing test, or for the MemFs reference model by a control its probe catches,
before it was made, except where noted.

### <a id="m22-1"></a>M22-1 -- `When::OnCall(u32::MAX)` fires once, not on every later matching call. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m22-2"></a>M22-2 -- A `PathMatcher::Predicate` runs outside the rules mutex, so it may use the decorator it is installed in. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m22-3"></a>M22-3 -- `MemFs::truncate` to a length no buffer can hold is refused without a panic. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m22-4"></a>M22-4 -- `OsFs::metadata` reports a directory's length as zero, as `Metadata::len` specifies. *(completed 2026-11-17 23:47:13 -05:00)*

The failing assertion was seen under WSL, where a directory's native size is not zero.

### <a id="m22-5"></a>M22-5 -- On Unix, `publish_new` does not report success while the staging name survives. *(completed 2026-11-17 23:47:13 -05:00)*

No test: an unlink that fails after a successful link cannot be provoked portably. The contract now
states that a failure other than `AlreadyExists` may leave the file published whole.

### <a id="m23-1"></a>M23-1 -- A creation plan is refused when an artifact is a staging name of another, or names another artifact or a reserved name by a case variant or a non-UTF-8 spelling. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m23-2"></a>M23-2 -- A creator finds a marker only once it is complete: the marker is made atomically, which the creation contract requires of its maker. *(completed 2026-11-17 23:47:13 -05:00)*

`ArtifactMaker::marker` returns the marker's bytes and coordination publishes them; canopy's
genesis maker and its conformance maker moved to it in the same change.

### <a id="m24-1"></a>M24-1 -- Ending a modification when none is open changes nothing, fence included. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m24-2"></a>M24-2 -- A recovery that fails part way never leaves a settled sample beside untrusted state. *(completed 2026-11-17 23:47:13 -05:00)*

A first fix that published the count last, after setting the fence and vouching the boot record,
broke canopy's `Coordination` and `SharedPublication` replays, because the model publishes count and
trust in one step and sets no fence in recovery. The kept fix makes the file implementation's
vouched count record vouch for the state. A revert-probe that read trust from the boot record alone
failed the cut-short test on a root never vouched for; the same test on a root already vouched for
did not, so the test starts from a never-vouched root whose holder died.

### <a id="m24-3"></a>M24-3 -- Discovery never reports a writer that appeared while it looked as dead. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m24-4"></a>M24-4 -- An abandoned upgrade conversion stops reporting that it holds the gate. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m24-5"></a>M24-5 -- File registry tokens are never reused within a process. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m25-1"></a>M25-1 -- The shared state directory's name is durable before any identity is issued from it. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m25-2"></a>M25-2 -- The shared-state epoch survives a write cut short. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m25-3"></a>M25-3 -- An abandoned shared participant publishes no reservation once `abandon` returns. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m25-4"></a>M25-4 -- No participant takes writer exclusion on a root reserved for another implementation. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m25-5"></a>M25-5 -- The sampling contract states that a participant's first use of the state initializes it, which can wait for another participant's initialization and never for a writer. *(completed 2026-11-17 23:47:13 -05:00)*

A documentation change to the contract; no behavior changed.

### <a id="m26-1"></a>M26-1 -- `MemFs` range locks follow the file, not the name. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m26-2"></a>M26-2 -- A `MemFs` rename between two names of one file changes nothing. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m26-3"></a>M26-3 -- `MemFsDurability.tla` does not restore the children of a removed and recreated directory. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m27-1"></a>M27-1 -- A burst of due notifications costs linear work under the process-wide mutex. *(completed 2026-11-17 23:47:13 -05:00)*

No test: the change is to cost, not behavior; the notification tests cover what it must preserve.

### <a id="m27-2"></a>M27-2 -- Source comments cite design decisions, not work-item ids. *(completed 2026-11-17 23:47:13 -05:00)*

### <a id="m27-3"></a>M27-3 -- The findings that did not hold are recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md). *(completed 2026-11-17 23:47:13 -05:00)*

## Moved 2026-11-18 -- Fixes from the fifth acadia review

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Fifth review fixes: recovery's commit point, restart
repair, foreign roots and the marker under abandonment", which also records what did not hold. Each
fix was shown by a failing test before it was made, except where noted.

### <a id="m28-1"></a>M28-1 -- A shared participant whose state was opened before a foreign reservation appeared takes no writer exclusion on that root. *(completed 2026-11-18 00:51:19 -05:00)*

### <a id="m28-2"></a>M28-2 -- Shared recovery never shows a settled sample beside untrusted state, to a concurrent reader or after a death between its stores. *(completed 2026-11-18 00:51:19 -05:00)*

No test: nothing can pause between two atomic stores without a new step in the hook vocabulary.

### <a id="m28-3"></a>M28-3 -- A first recovery cut short after its count leaves recovery required for the next writer. *(completed 2026-11-18 00:51:19 -05:00)*

The cut-short test now runs on an unfenced fresh root too, where it failed at the boot-record write
after the count. A first fix that skipped removing an absent fence was refused by canopy's
`Coordination` replay, which needs `RecClear` on every recovery; the kept fix fences the hold when
the removal fails.

### <a id="m28-4"></a>M28-4 -- An acquisition cut short while it repairs state from another boot leaves state the next acquisition repairs. *(completed 2026-11-18 00:51:19 -05:00)*

### <a id="m29-1"></a>M29-1 -- A creator abandoned while it publishes the marker publishes none once `abandon` returns. *(completed 2026-11-18 00:51:19 -05:00)*

The test failed for the file implementation; it asserts the paused publication was reached, which
a first version of it did not.

### <a id="m29-2"></a>M29-2 -- Plan names fold by the Unicode simple uppercase mapping, so every simple-case alias is a duplicate. *(completed 2026-11-18 00:51:19 -05:00)*

### <a id="m30-1"></a>M30-1 -- The `Vfs` contract states that `metadata` and `exists` follow symbolic links, as every path operation does, while `read_dir` names a link as `Other`. *(completed 2026-11-18 00:51:19 -05:00)*

The finding asked for link metadata; the contract was clarified instead, and a Unix test pins it.

### <a id="m30-2"></a>M30-2 -- `MemFs` keeps no replacement mark for a path once its absence is durable and nothing carried needs it. *(completed 2026-11-18 00:51:19 -05:00)*

### <a id="m30-3"></a>M30-3 -- A `MemFs` read refused by a lock copies nothing. *(completed 2026-11-18 00:51:19 -05:00)*

No test: a cost-only change.

### <a id="m30-4"></a>M30-4 -- `OsFs::read` and `read_at` on a directory on Windows fail as `IsADirectory`. *(completed 2026-11-18 00:51:19 -05:00)*

### <a id="m30-5"></a>M30-5 -- A Linux range lock past what `off_t` holds is refused rather than truncated. *(completed 2026-11-18 00:51:19 -05:00)*

No test: no supported target has an `off_t` narrower than `LockSpan`'s bound.

### <a id="m31-1"></a>M31-1 -- The notification tests' counters use acquire and release orderings. *(completed 2026-11-18 00:51:19 -05:00)*

### <a id="m31-2"></a>M31-2 -- The fifth review's findings that did not hold, and the decisions it changed, are recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md). *(completed 2026-11-18 00:51:19 -05:00)*

## Moved 2026-11-18 -- Fixes from the sixth acadia review

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Sixth review fixes: an unidentified boot, inspection
under abandonment, the reported fence, joining an ending epoch", which also records what did not
hold. Each fix was shown by a failing test before it was made.

### <a id="m32-1"></a>M32-1 -- File recovery on a filesystem that cannot identify its boot fails and changes nothing. *(completed 2026-11-18 03:34:53 -05:00)*

### <a id="m32-2"></a>M32-2 -- Abandonment never releases writer exclusion while a discovery inspection runs. *(completed 2026-11-18 03:34:53 -05:00)*

The test failed for the file implementation; a first version of it never reached the inspection,
because discovery on a root with no state directory has no probe to lend.

### <a id="m32-3"></a>M32-3 -- A recovery whose fence removal fails is seen as requiring recovery by every participant at once: does not hold, recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md). *(completed 2026-11-18 03:34:53 -05:00)*

### <a id="m32-4"></a>M32-4 -- Shared discovery reports the fence as set only when it is set. *(completed 2026-11-18 03:34:53 -05:00)*

### <a id="m33-1"></a>M33-1 -- A participant joining a live shared epoch keeps the epoch it observed, or decides again. *(completed 2026-11-18 03:34:53 -05:00)*

Reproduced over `MemFs` only; the native case was judged not to hold.

### <a id="m33-2"></a>M33-2 -- An abandoned shared participant records no incomplete membership once `abandon` returns. *(completed 2026-11-18 03:34:53 -05:00)*

### <a id="m34-1"></a>M34-1 -- `MemFs` drops replacement marks for durably absent children of a carried directory. *(completed 2026-11-18 03:34:53 -05:00)*

### <a id="m34-2"></a>M34-2 -- `OsFs::read_at` returns an error, never panics, for a range no buffer can hold. *(completed 2026-11-18 03:34:53 -05:00)*

Reproduced on a 64-bit target under WSL with a sparse 8 TiB file, which aborted the process.

### <a id="m34-3"></a>M34-3 -- `OsFs::remove_file` on a directory fails as `IsADirectory` on Windows. *(completed 2026-11-18 03:34:53 -05:00)*

### <a id="m35-1"></a>M35-1 -- The sixth review's findings that did not hold, and the decisions it changed, are recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md). *(completed 2026-11-18 03:34:53 -05:00)*

## Moved 2026-11-18 -- Fixes from the seventh acadia review

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Seventh review fixes: shared discovery probes, the
fence as reported, opening under abandonment, the notification poller". Each fix was shown by a
failing test before it was made, except the oplock acknowledgement's.

### <a id="m36-1"></a>M36-1 -- One observer's discovery never hides a dead writer from another's. *(completed 2026-11-18 06:30:09 -05:00)*

### <a id="m36-2"></a>M36-2 -- A shared participant that cannot identify its boot reports the fence as it is and never samples a settled count. *(completed 2026-11-18 06:30:09 -05:00)*

### <a id="m37-1"></a>M37-1 -- A shared joiner that cannot find a live epoch's words fails rather than retrying for ever. *(completed 2026-11-18 06:30:09 -05:00)*

### <a id="m37-2"></a>M37-2 -- A shared participant abandoned during its first use changes no durable state once `abandon` returns. *(completed 2026-11-18 06:30:09 -05:00)*

### <a id="m37-3"></a>M37-3 -- A shared notification's registration makes no filesystem call under the poller's mutex. *(completed 2026-11-18 06:30:09 -05:00)*

### <a id="m38-1"></a>M38-1 -- A `MemFs` directory rename never carries a file as the moved directory's snapshot. *(completed 2026-11-18 06:30:09 -05:00)*

### <a id="m38-2"></a>M38-2 -- A live file-registry entry whose record cannot be read is listed as unknown, not an error. *(completed 2026-11-18 06:30:09 -05:00)*

### <a id="m38-3"></a>M38-3 -- A Windows oplock break whose acknowledgement cannot be issued releases the lock rather than holding the writer. *(completed 2026-11-18 06:30:09 -05:00)*

No test provokes the failure; the fix rings the notice and closes the handle, which answers the
break.

### <a id="m39-1"></a>M39-1 -- The seventh review's findings that did not hold, and the decisions it changed, are recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md). *(completed 2026-11-18 06:30:09 -05:00)*

## Moved 2026-11-18 -- Fixes from the eighth acadia review

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Eighth review fixes: a hold from an ended boot, the
recovered count, a missing generation, mutexes free of filesystem calls". Each fix was shown by a
failing test before it was made, except the oplock acknowledgement's.

### <a id="m40-1"></a>M40-1 -- A file hold from before a restart never changes its successor's records. *(completed 2026-11-18 06:56:00 -05:00)*

### <a id="m40-2"></a>M40-2 -- File recovery publishes the visible count rounded up to even. *(completed 2026-11-18 06:56:00 -05:00)*

The shared implementation already did: its epochs start at an odd count.

### <a id="m40-3"></a>M40-3 -- A missing generation record beside a current boot record is refused, not read as zero. *(completed 2026-11-18 06:56:00 -05:00)*

### <a id="m41-1"></a>M41-1 -- No filesystem call is made under a shared participant's mutex. *(completed 2026-11-18 06:56:00 -05:00)*

Scoped to reading the boot; publications made under the hold table stay under it, so that `abandon`
waits for them.

### <a id="m41-2"></a>M41-2 -- A shared first use changes no durable state once `abandon` returns, including its bootstrap. *(completed 2026-11-18 06:56:00 -05:00)*

### <a id="m41-3"></a>M41-3 -- A panic while a poller samples a participant never stops the poller. *(completed 2026-11-18 06:56:00 -05:00)*

### <a id="m42-1"></a>M42-1 -- A Windows oplock acknowledgement that completes with an error releases the lock. *(completed 2026-11-18 06:56:00 -05:00)*

No test provokes the failure; a probe showed a successful acknowledgement completes with status
zero.

### <a id="m42-2"></a>M42-2 -- The safe Windows native wait cannot take ownership of a mutex. *(completed 2026-11-18 06:56:00 -05:00)*

### <a id="m42-3"></a>M42-3 -- The reservation-abandonment test fails when publication is not exercised. *(completed 2026-11-18 06:56:00 -05:00)*

### <a id="m43-1"></a>M43-1 -- The eighth review's findings that did not hold, and the decisions it changed, are recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md). *(completed 2026-11-18 06:56:00 -05:00)*

## Moved 2026-11-18 -- A crash is a host restart in every filesystem

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Three failures, two events: a panic, a process
ending, a host restart".

### <a id="m44-1"></a>M44-1 -- The `Vfs` contract states that a host restart ends every process and that an ended process issues nothing, and `MemFs::abandon` refuses the abandoned view's later operations and fails its lock waits in progress. *(completed 2026-11-18 13:36:02 -05:00)*

### <a id="m44-2"></a>M44-2 -- `MemFs::simulate_crash` ends every process view made before it -- locks released, waits failed, later operations refused -- and canopy's callers take a post-crash view. *(completed 2026-11-18 13:36:02 -05:00)*

The controller that invokes `simulate_crash` receives a fresh process identity before returning;
every other process value keeps its ended identity. A waiter on a lock file lost to the crash and an
old file-registry attachment were both shown unable to act on their successors.

### <a id="m44-3"></a>M44-3 -- The coordination boot checks that defended against a process acting across a simulated restart are removed. *(completed 2026-11-18 13:36:02 -05:00)*

The shared implementation still reads the boot identity as a backend-liveness operation, but no
longer compares it to decide whether a process is alive.

## Moved 2026-11-18 -- A panic ends the participant it unwinds through

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Three failures, two events: a panic, a process
ending, a host restart".

### <a id="m45-1"></a>M45-1 -- Every coordination guard that keeps bookkeeping ends its participant as `abandon` does when dropped while a panic unwinds. *(completed 2026-11-18 14:29:13 -05:00)*

Writer holds, attachments, upgrades, discovery probes and creation holds are exercised through
both file and shared implementations. An old handle is refused, and a fresh participant can
recover or take the root's next work.

### <a id="m45-2"></a>M45-2 -- A participant mutex poisoned by a panic ends the participant and refuses with `Abandoned`; process-wide mutexes recover from poison with their reason at the lock site. *(completed 2026-11-18 14:29:13 -05:00)*

File holds, shared holds and shared initialization each have a poison test. Pollers, the weak model
cache and registration cleanup are process-wide and recover.

### <a id="m45-3"></a>M45-3 -- The workspace's own binaries build with `panic = "abort"` in release. *(completed 2026-11-18 14:29:13 -05:00)*

## Moved 2026-11-18 -- Ninth review: shared opening, generations, MemFs sync and Windows

### <a id="m46-1"></a>M46-1 -- A shared `abandon` never returns while an opening it raced still holds the epoch's liveness lock. *(completed 2026-11-18 14:53:52 -05:00)*

### <a id="m46-2"></a>M46-2 -- A shared generation reservation missing or behind the mapped limit at renewal is refused, not restarted at zero. *(completed 2026-11-18 14:53:52 -05:00)*

### <a id="m46-3"></a>M46-3 -- A `MemFs` directory sync across a carried snapshot never fails after changing durable state. *(completed 2026-11-18 14:53:52 -05:00)*

A revert-probe restored the previous anchor rule and made the exact rename/retype sync fail with
`NotADirectory`; restoring the carried-ancestor anchor made it pass.

### <a id="m46-4"></a>M46-4 -- `wait_native` on Windows accepts only events a wait does not reset. *(completed 2026-11-18 14:53:52 -05:00)*

### <a id="m46-5"></a>M46-5 -- A failed oplock acknowledgement rings only after the handle is closed, even when no thread can be started at teardown. *(completed 2026-11-18 14:53:52 -05:00)*

One process-wide cleanup worker is established before native registration. If it cannot start,
registration falls back to the poller instead of granting an oplock it cannot release safely.

## Moved 2026-11-18 -- Ninth review: creation, fault injection and tests

### <a id="m47-1"></a>M47-1 -- An artifact name with an embedded NUL is refused before the root is reserved. *(completed 2026-11-18 15:21:00 -05:00)*

The invalid-plan matrix reaches the NUL case through both coordination implementations and over
both MemFs and OsFs; the root remains empty. A revert-probe without the guard failed the case.

### <a id="m47-2"></a>M47-2 -- `FaultyFs::read_at` never returns more than the range asked for. *(completed 2026-11-18 15:21:00 -05:00)*

Replacement corruption is bounded to the length the undecorated range read returned, including
zero-length, short, truncated and past-EOF reads. A revert-probe returned the full replacement for a
zero-length read and failed the test.

### <a id="m47-3"></a>M47-3 -- The marker-abandonment test fails when publication is not exercised. *(completed 2026-11-18 15:21:00 -05:00)*

The test synchronizes the abandonment thread, joins it, and unconditionally asserts the guarded
ordering, a permitted creation outcome and the marker state. A revert-probe that bypassed the file
publication guard made the assertion fail because `abandon` returned in the publication callback.

## Moved 2026-11-18 -- Ninth review records

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Ninth review fixes: restart as process end,
handoff, reservations, carried sync, event and oplock capabilities" and
"Three failures, two events: a panic, a process ending, a host restart". Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "The ninth review, 2026-11-18".

### <a id="m48-1"></a>M48-1 -- The ninth review's findings that did not hold, and the decisions it changed, are recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md). *(completed 2026-11-18 15:28:47 -05:00)*

All ten findings held. Findings 1 and 2 were fixed at the Vfs process boundary in M44, findings 3 to
7 in M46, and findings 8 to 10 in M47; the record states which ninth-review fixes supersede parts of
the eighth review.

## Moved 2026-11-18 -- Tenth review: recovery, participant boundaries and platform capabilities

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Tenth review fixes: interrupted renewal,
participant boundaries and platform capabilities". Rationale is in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "The tenth review, 2026-11-18".

### <a id="m49-1"></a>M49-1 -- Interrupted generation renewal resumes an exact one-block-ahead durable reservation. *(completed 2026-11-18 17:25:01 -05:00)*

Missing, behind and arbitrary mismatched reservations remain malformed.

### <a id="m49-2"></a>M49-2 -- Poisoning shared liveness ends acquisition without a recursive hold-table lock. *(completed 2026-11-18 17:25:01 -05:00)*

### <a id="m49-3"></a>M49-3 -- A panic through a shared-state guard ends creation on the public participant too. *(completed 2026-11-18 17:25:01 -05:00)*

### <a id="m49-4"></a>M49-4 -- Windows oplock teardown transfers one registration to one cleanup owner. *(completed 2026-11-18 17:25:01 -05:00)*

Concurrent notice withdrawal and channel failure cannot split the timer, I/O, ring and cleanup
sender between callers.

### <a id="m49-5"></a>M49-5 -- Sealed Windows waits accept only acadia's manual-reset event capability. *(completed 2026-11-18 17:25:01 -05:00)*

### <a id="m49-6"></a>M49-6 -- The callback panic contract states the behavior of unwind and abort strategies. *(completed 2026-11-18 17:25:01 -05:00)*

### <a id="m49-7"></a>M49-7 -- MemFs crash identity storage uses an ended prefix and a bounded current-boot abandon set. *(completed 2026-11-18 17:25:01 -05:00)*

## Moved 2026-11-18 -- Eleventh review: immutable process views and unwind-safe native boundaries

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Eleventh review fixes: immutable process views and
unwind-safe native boundaries". Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md)
"The eleventh review, 2026-11-18".

### <a id="m50-1"></a>M50-1 -- MemFs crash simulation leaves every existing process view ended and returns a distinct successor. *(completed 2026-11-18 20:06:49 -05:00)*

### <a id="m50-2"></a>M50-2 -- Shared-state panic cleanup releases the public participant's in-progress creation lock. *(completed 2026-11-18 20:06:49 -05:00)*

### <a id="m50-3"></a>M50-3 -- File-registry listing claims are unwind guards. *(completed 2026-11-18 20:06:49 -05:00)*

### <a id="m50-4"></a>M50-4 -- Windows oplock ring withdrawal drops user code outside the registration mutex. *(completed 2026-11-18 20:06:49 -05:00)*

### <a id="m50-5"></a>M50-5 -- Native oplock callbacks contain sample panics and restore callback scope. *(completed 2026-11-18 20:06:49 -05:00)*

### <a id="m50-6"></a>M50-6 -- Acadia's public sealed Windows event makes a sealed thread-pool wait. *(completed 2026-11-18 20:06:49 -05:00)*

### <a id="m50-7"></a>M50-7 -- FaultyFs read_at copies replacement bytes only through the undecorated result bound. *(completed 2026-11-18 20:06:49 -05:00)*

### <a id="m50-8"></a>M50-8 -- Crash and abandonment lock tests prove the waiter entered the conflicting wait. *(completed 2026-11-18 20:06:49 -05:00)*

### <a id="m50-9"></a>M50-9 -- Interrupted generation renewal adopts the saturated final limit. *(completed 2026-11-18 20:06:49 -05:00)*

## Moved 2026-11-18 -- Eleventh review follow-up: teardown ownership and unwind containment

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Eleventh review follow-up: teardown ownership and
unwind containment". Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "The eleventh
review follow-up, 2026-11-18".

### <a id="m51-1"></a>M51-1 -- Oplock teardown transfers native resources before discarded ring destruction. *(completed 2026-11-18 20:48:32 -05:00)*

### <a id="m51-2"></a>M51-2 -- File registry claim guards cover registration, update and unregistration. *(completed 2026-11-18 20:48:32 -05:00)*

### <a id="m51-3"></a>M51-3 -- Both process-wide notification pollers contain destructor panic. *(completed 2026-11-18 20:48:32 -05:00)*

### <a id="m51-4"></a>M51-4 -- Shared model liveness is released before its discoverable words disappear. *(completed 2026-11-18 20:48:32 -05:00)*

### <a id="m51-5"></a>M51-5 -- Native registration-time sample panic preserves a poller ring. *(completed 2026-11-18 20:48:32 -05:00)*

### <a id="m51-6"></a>M51-6 -- Windows notification tests prove native callback and withdrawal paths. *(completed 2026-11-18 20:48:32 -05:00)*

### <a id="m51-7"></a>M51-7 -- Wait-entry assertion failure releases its blocker before scope join. *(completed 2026-11-18 20:48:32 -05:00)*

### <a id="m51-8"></a>M51-8 -- The re-entrant predicate test retains no strong fixture cycle. *(completed 2026-11-18 20:48:32 -05:00)*

## Moved 2026-11-18 -- Final eleventh review: temporary ownership and layer precedence

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Final eleventh review fixes: temporary ownership and
layer precedence". Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "The final
eleventh review follow-up, 2026-11-18".

### <a id="m52-1"></a>M52-1 -- Temporary participant owners in both notification pollers are destroyed with per-value panic containment. *(completed 2026-11-18 21:23:34 -05:00)*

### <a id="m52-2"></a>M52-2 -- Shared coordination lock values are removed from participant mutexes before their destructors run. *(completed 2026-11-18 21:23:34 -05:00)*

### <a id="m52-3"></a>M52-3 -- FaultyFs checks ended-process precedence before fault selection and observer execution. *(completed 2026-11-18 21:23:34 -05:00)*

### <a id="m52-4"></a>M52-4 -- Every non-callback oplock withdrawal releases native I/O before destroying the withdrawn ring. *(completed 2026-11-18 21:23:34 -05:00)*

### <a id="m52-5"></a>M52-5 -- A one-shot native registration sample failure rings exactly once instead of waiting for its deadline. *(completed 2026-11-18 21:23:34 -05:00)*

## Moved 2026-11-18 -- Final review: asynchronous delivery, cleanup and restart ordering

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Final review fixes: asynchronous delivery,
complete cleanup and restart ordering". Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md)
"The final review follow-up, 2026-11-18".

### <a id="m53-1"></a>M53-1 -- A failed native registration sample rings only on an implementation thread, after native I/O is released. *(completed 2026-11-18 22:06:27 -05:00)*

### <a id="m53-2"></a>M53-2 -- Shared abandonment removes the liveness lock before its destructor can call back. *(completed 2026-11-18 22:06:27 -05:00)*

### <a id="m53-3"></a>M53-3 -- Shared abandonment attempts every cleanup category and contains lock-destructor panics. *(completed 2026-11-18 22:06:27 -05:00)*

### <a id="m53-4"></a>M53-4 -- Poller containment includes destruction of a panic payload, so one ring cannot stop a worker. *(completed 2026-11-18 22:06:27 -05:00)*

### <a id="m53-5"></a>M53-5 -- Raw MemFs operations apply ended-process precedence before invalid-input or unsupported results. *(completed 2026-11-18 22:06:27 -05:00)*

### <a id="m53-6"></a>M53-6 -- Fault restart state cannot duplicate a one-shot rule or run fault effects after the old process ends. *(completed 2026-11-18 22:06:27 -05:00)*

### <a id="m53-7"></a>M53-7 -- Lock wait timeout tests release their blocker before an assertion can join the scoped waiter. *(completed 2026-11-18 22:06:27 -05:00)*

## Moved 2026-11-18 -- Teardown availability and restart commit ordering

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Teardown availability and restart commit
ordering". Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "Teardown availability and
restart commit ordering, 2026-11-18".

### <a id="m54-1"></a>M54-1 -- File-participant unwind cleanup contains each detached lock destructor before notifying watchers. *(completed 2026-11-18 22:24:36 -05:00)*

### <a id="m54-2"></a>M54-2 -- Unwind destruction never depends on spawning a cleanup thread after panic. *(completed 2026-11-18 22:24:36 -05:00)*

### <a id="m54-3"></a>M54-3 -- Fault counter commitment and process-end transition use one ordering with restart. *(completed 2026-11-18 22:24:36 -05:00)*

### <a id="m54-4"></a>M54-4 -- The shared-abandonment regression observes every lock destructor, so a no-op cleanup fails. *(completed 2026-11-18 22:24:36 -05:00)*

## Moved 2026-11-19 -- Merge review: ordinary release and native hints

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Merge review fixes: ordinary release and native
notification hints". Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "The merge review
follow-up, 2026-11-19".

### <a id="m55-1"></a>M55-1 -- Every ordinary participant lock release contains a destructor panic and abandons the participant without stranding sibling locks. *(completed 2026-11-19 07:23:17 -05:00)*

### <a id="m55-2"></a>M55-2 -- Native Windows early hints do not make the deadline-only conformance test flaky. *(completed 2026-11-19 07:23:17 -05:00)*

## Moved 2026-11-19 -- Full review: admission liveness and worker teardown

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Full review fixes: admission liveness and
worker-owned capture destruction". Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md)
"The full review follow-up, 2026-11-19".

### <a id="m56-1"></a>M56-1 -- Admission and upgrade transitions refuse success after any released lock destructor abandons the participant. *(completed 2026-11-19 07:53:37 -05:00)*

### <a id="m56-2"></a>M56-2 -- Linux self-withdrawal cannot strand the epoll service when callback-capture destruction panics. *(completed 2026-11-19 07:53:37 -05:00)*

## Moved 2026-11-19 -- Corrected full review: implementation and contract alignment

Decision: [DESIGN-NOTES.md](DESIGN-NOTES.md) "Corrected full review fixes: durability, cleanup
and contract alignment". Rationale is in [DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "The corrected
full-review follow-up, 2026-11-19".

### <a id="m57-1"></a>M57-1 -- MemFs fsync of a direct implicit-root file makes its name and bytes durable. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-2"></a>M57-2 -- Shared sampling uses the current boot-liveness result and samples odd when identity becomes unavailable. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-3"></a>M57-3 -- File registration never returns a token after claim release abandons the participant. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-4"></a>M57-4 -- Unregister cleanup contains acquisition and destructor panics and releases all participant-owned locks. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-5"></a>M57-5 -- OsFs read_at rejects ranges above a bounded allocation ceiling before reserving or filling memory. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-6"></a>M57-6 -- File hold and upgrade operations return Abandoned before unrelated local-state errors. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-7"></a>M57-7 -- The Canopy recorder forwards process-liveness and commit hooks. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-8"></a>M57-8 -- Admission tests exercise the public transition whose own gate release abandons. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-9"></a>M57-9 -- CountNotification distinguishes an exact trigger from a permitted early platform hint. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-10"></a>M57-10 -- Rename docs require syncing each parent changed by a cross-directory move. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-11"></a>M57-11 -- Unix lock docs state the inherited-descriptor fork boundary. *(completed 2026-11-19 09:08:23 -05:00)*

### <a id="m57-12"></a>M57-12 -- Signal::lower's public ordering contract matches Windows ResetEvent semantics. *(completed 2026-11-19 09:08:23 -05:00)*

## Moved 2026-11-19 -- M58: Coordination and VFS review

- [x] <a id="ar-1"></a>**AR-1** -- Concurrent abandonment waits for guard destruction on both coordination backends.
- [x] <a id="ar-2"></a>**AR-2** -- Dead file participants reject attach and acquire without reading the reservation.
- [x] <a id="ar-3"></a>**AR-3** -- Memory process commits reject invalid paths before invoking the callback.
- [x] <a id="ar-4"></a>**AR-4** -- An exact fault matcher requires both paths to normalize successfully.
- [x] <a id="ar-5"></a>**AR-5** -- The first-use abandonment test observes the setup lock attempt while another process holds the lock.

## Moved 2026-11-19 -- M59: Coordination, publication and durability review

- [x] <a id="mr-1"></a>**MR-1** -- Native notice withdrawal detaches resources without waiting for a running deadline callback.
- [x] <a id="mr-2"></a>**MR-2** -- Abandonment waits for ordinary guard retirement through destruction on both coordination backends.
- [x] <a id="mr-3"></a>**MR-3** -- Creation checks the portable marker staging budget before reserving the root.
- [x] <a id="mr-4"></a>**MR-4** -- The rename model and MemFs bridge check source inode survival after replacing a durable file, syncing both parents and crashing.

## Moved 2026-11-20 -- Extended component storage

### <a id="name-1"></a>NAME-1 -- Specify exact logical identity and the v1 component storage format. *(completed 2026-11-20 00:09:28 UTC-05:00)*

The [storage format](DESIGN-NOTES.md#extended-component-storage-format-v1) defines direct and
hashed spellings, per-parent ownership records and the ordering between a binding and its child.

### <a id="name-2"></a>NAME-2 -- Implement durable, per-parent component name resolution above the VFS. *(completed 2026-11-20 00:19:51 UTC-05:00)*

[ComponentDirectory](src/names.rs) holds the parent's lock through resolution and child access.
It records exact UTF-8 bytes before child publication, rejects unowned paths and inconsistent
bindings, and flushes child removal before forgetting its owner. [Resolver tests](src/names/tests.rs)
exercise a second native process, interrupted sidecar publication and restart on either side
of durable child removal.

### <a id="name-3"></a>NAME-3 -- Use exact logical names for managed creation, resumption and confirmation. *(completed 2026-11-20 01:08:18 UTC-05:00)*

Both coordinators select the [managed protocol](src/coord/creation/managed.rs) explicitly.
The [contract tests](src/tests/coord/creation.rs) interrupt publication before a long Unicode
marker, resume through a new participant, and list and read distinct case and normalization
variants by their original names. Competing creators find one published layout; a managed
probe of a raw store refuses without adding resolver metadata.

### <a id="name-r1"></a>NAME-R1 -- Claim CSV ownership before replacing any stage. *(completed 2026-11-20 01:25:20 UTC-05:00)*

[ComponentDirectory](src/names.rs) publishes and flushes a header-only CSV before it may
write or replace `.names.stage`. An existing stage in an unowned directory is refused
unchanged.

### <a id="name-r2"></a>NAME-R2 -- Release managed resolver locks on abandonment. *(completed 2026-11-20 01:35:33 UTC-05:00)*

Both coordinators own the resolver lock through their participant hold table and run metadata
operations through the same abandonment fence. The creator guard is released while a paused
maker is still on the stack, and subsequent resolver work refuses the abandoned participant.

### <a id="name-r3"></a>NAME-R3 -- Refuse mismatched managed reservations before resolver admission. *(completed 2026-11-20 01:38:39 UTC-05:00)*

Managed preflight compares reservation identity and input bytes before acquiring the resolver
lock. A rejected managed attempt leaves a reservation-only raw directory byte-for-byte as it
was, so the original raw creator can resume.

### <a id="name-r4"></a>NAME-R4 -- Flush repeated removal before reporting absence. *(completed 2026-11-20 01:43:08 UTC-05:00)*

An unbound retry flushes its parent before returning `false`. The fault test fails the CSV's
final parent sync, fails the retry flush in a second process view, then proves the deletion and
empty binding table survive a crash only after a durable acknowledgment.

### <a id="name-r5"></a>NAME-R5 -- Require raw artifact names to round-trip on Win32. *(completed 2026-11-20 01:46:50 UTC-05:00)*

Raw creation and confirmation reject Win32-normalized endings, DOS device basenames, stream
syntax, control bytes and reserved punctuation before a reservation is persisted. Managed
logical names accept the same text and round-trip through their resolved physical spelling.

### <a id="name-r6"></a>NAME-R6 -- Recover CSV publication staging siblings. *(completed 2026-11-20 10:16:33 UTC-05:00)*

A compatible reservation permits only regular files that exactly match the CSV target's
publication-staging grammar. Recovery succeeds whether the CSV is absent or present; the
same sibling remains occupied without a compatible reservation.

### <a id="name-r7"></a>NAME-R7 -- Fence abandoned makers off final artifact paths. *(completed 2026-11-20 10:22:38 UTC-05:00)*

Managed makers receive unique attempt-private siblings. The participant renames a completed
artifact into its binding only while live, and existing published children are reused on
resumption. A stale callback may finish its private sibling but cannot overwrite its replacement.

### <a id="name-r8"></a>NAME-R8 -- Prevalidate managed control entries without writes. *(completed 2026-11-20 10:25:56 UTC-05:00)*

Managed creation validates the existing CSV, fixed stage and lock entry before acquiring a
resolver lock. A same-input raw layout with ordinary CSV payload is rejected without adding
metadata, and the raw creator resumes.

### <a id="name-r9"></a>NAME-R9 -- Acquire resolver locks without following links. *(completed 2026-11-20 10:32:25 UTC-05:00)*

Native lock opens use no-follow semantics for their final component and verify the acquired
handle is a regular file. Unix does not follow symlinks; Windows opens reparse points as the
entry itself and refuses non-files without touching their targets.

### <a id="name-r10"></a>NAME-R10 -- Flush visible CSV ownership before fixed-stage reuse. *(completed 2026-11-20 10:36:00 UTC-05:00)*

An existing CSV entry is parent-fsynced before any fixed-stage removal or write. A retry fault
therefore leaves only the header visible, and a crash still cannot preserve unowned stage data.

### <a id="name-r11"></a>NAME-R11 -- Complete raw Win32 device and length validation. *(completed 2026-11-20 10:39:26 UTC-05:00)*

Raw components reject the six superscript Win32 device basenames and exceed no more than 255
UTF-8 bytes; markers retain their tighter publication-staging budget. Managed logical names
remain unrestricted and round-trip those spellings.

### <a id="name-r12"></a>NAME-R12 -- Atomically claim private managed-attempt directories. *(completed 2026-11-20 11:23:31 UTC-05:00)*

Managed artifacts are made in a short directory atomically created by the claimant. Equal
sequence values across PID namespaces compete on directory creation, so one claimant receives
a private `artifact` leaf and the other advances without observing a shared writable path.

### <a id="name-r13"></a>NAME-R13 -- Contain maker publication staging in the attempt directory. *(completed 2026-11-20 11:25:12 UTC-05:00)*

A maker receives the short `artifact` leaf inside its claim. Nested `publish_new` staging stays
inside that directory, abandoned attempts do not occupy the root, and direct 212-byte logical
names resume successfully without exceeding the native component limit.

### <a id="name-r14"></a>NAME-R14 -- Refuse non-file/non-directory staged entries. *(completed 2026-11-20 11:29:59 UTC-05:00)*

Managed placement reads the exact attempt-directory entry without following it. Only a regular
file or directory can be renamed to the final binding; a symlink or other entry fails before the
marker is published.

### <a id="name-r15"></a>NAME-R15 -- Validate all visible root entries before creating the resolver lock. *(completed 2026-11-20 11:34:28 UTC-05:00)*

Managed preflight decodes the CSV and validates every root entry against registered physical
names, owned attempt directories and permitted control publications. Unregistered raw children
are refused before `.names.lock` can be added, and validation repeats under the held lock.

### <a id="name-r16"></a>NAME-R16 -- Reject space-padded raw DOS device stems. *(completed 2026-11-20 11:37:48 UTC-05:00)*

Raw DOS device comparison trims trailing ASCII spaces only from the pre-extension stem. Mixed-
case ASCII and superscript device names remain refused, while the original spelling is preserved
for managed logical-name hashing and lookup.

### <a id="name-r17"></a>NAME-R17 -- Require durable managed ownership before control reuse. *(completed 2026-11-20 12:46:55 UTC-05:00)*

A durable `.names.owner` record with versioned bytes distinguishes managed control metadata
from raw files. A map or fixed stage without it is refused unchanged.

### <a id="name-r18"></a>NAME-R18 -- Pin OS-backed resolver roots before use. *(completed 2026-11-20 12:46:55 UTC-05:00)*

Participant factories and [ComponentDirectory](src/names.rs) resolve relative OS roots once.
Locks, reservations, CSV operations and resolved children retain the same absolute root.

### <a id="name-r19"></a>NAME-R19 -- Make managed confirmation lock read-only. *(completed 2026-11-20 12:46:55 UTC-05:00)*

Confirmation validates ownership and the CSV without mutation, then waits on an existing
`.names.lock`; an absent lock remains absent and raw confirmation remains resumable.

### <a id="name-r20"></a>NAME-R20 -- Check completed markers before plan whitelists. *(completed 2026-11-20 12:46:55 UTC-05:00)*

An owned completed marker returns `Created::Existing` before registered-name comparison.
Later logical children therefore do not invalidate an identical creation retry.

### <a id="name-r21"></a>NAME-R21 -- Remove attempts after returned maker errors. *(completed 2026-11-20 12:46:55 UTC-05:00)*

Once a maker returns an error, its claimed attempt directory is removed and the parent synced.
Crash-left attempts are not reclaimed while a writer may still be alive.

## Moved 2026-11-20 -- Extended name mapping boundary

### <a id="name-b1"></a>NAME-B1 -- Introduce an opaque physical component type and a versioned mapping codec. *(completed 2026-11-20 14:45:42 UTC-05:00)*

The selected durable owner metadata chooses one internal mapping trait implementation. Physical
spellings travel as an opaque type, and existing v1 owner, CSV and digest bytes remain unchanged.

### <a id="name-b2"></a>NAME-B2 -- Extract CSV persistence and control-file handling into a name-map store. *(completed 2026-11-20 14:45:42 UTC-05:00)*

The component directory owns one internal store for ownership publication, CSV load, encode,
stage, rename and durability. Coordination receives no raw physical-to-logical map.

### <a id="name-b3"></a>NAME-B3 -- Move managed-plan classification and attempt naming behind the component directory. *(completed 2026-11-20 14:45:42 UTC-05:00)*

Managed preflight, plan validation, root confirmation, staging classification and artifact-attempt
claiming are semantic directory operations. Creation orchestration uses logical names and carries no
physical registry.

### <a id="name-b4"></a>NAME-B4 -- Keep mapped-name resolution crate-private. *(completed 2026-11-20 14:45:42 UTC-05:00)*

The names module, component directory, physical-name type, codec and map store are unavailable to
external callers. Public `Creation` documentation exposes logical planning and ownership semantics,
not resolver access or physical control names.

### <a id="name-b5"></a>NAME-B5 -- Record the versioned mapping boundary and store separation. *(completed 2026-11-20 14:45:42 UTC-05:00)*

The canonical design records the internal resolver boundary and supersedes the earlier public
component-directory direction; the rationale records why physical spelling and storage protocol
must remain version-selected implementation details.

## Moved 2026-12-03 -- Bounded lock waits

### <a id="m60-1"></a>M60-1 -- Record the bounded wait's contract and per-backend mechanisms. *(completed 2026-12-03 15:46:29 -05:00)*

The canonical contract, platform decisions and reduction boundary are recorded in
[DESIGN-NOTES.md](DESIGN-NOTES.md) "A bounded lock wait is a separate acquisition mode". The
rejected alternatives and their tradeoffs are recorded in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md) "A bounded wait and its Unix waiter set".

### <a id="m60-2"></a>M60-2 -- Add `Vfs::lock_until` and bounded `MemFs` waits. *(completed 2026-12-03 16:03:20 -05:00)*

`Vfs::lock_until` takes an absolute deadline and returns `VfsErrorKind::TimedOut`; a no-capability
backend keeps the trait's `Unsupported` default. `MemFs` uses a timed condition-variable wait,
granting a free lock, returning `TimedOut` under contention and preserving `ProcessEnded` when a
process view ends. `FaultyFs` exposes `FaultOp::LockUntil` and forwards the call, while canopy's
conformance recorder forwards and records it. Revert-probing the `MemFs` path with its deadline
ignored hung the run-out test until the test guard stopped it.

### <a id="m60-3"></a>M60-3 -- Model bounded lock waiting with an opaque public contract and a reducing Unix waiter mechanism. *(completed 2026-12-03 17:05:05 -05:00)*

[BoundedLock.tla](spec/BoundedLock.tla) states the public shared/exclusive lock contract: unordered
grant, release, timeout holding nothing, death and bounded-wait progress. [WaiterQueue.tla](spec/WaiterQueue.tla)
models deadline-ordered expiry, one uninterruptible worker wait, the grant slot and unordered
claims; its refinement mapping hides the worker and slot behind `BoundedLock`. Main shared and
exclusive configurations check the reduction and safety and progress properties, controls fail
for double claim/release, timeout while holding and an exposed slot, and witnesses reach expiry
with a waiting worker, an unclaimed release, the claim/deadline race and two waiters sharing one
thread. Every configured property carries an audience tag.

### <a id="m60-4"></a>M60-4 -- Implement bounded Windows `OsFs` waits with overlapped `LockFileEx`. *(completed 2026-12-03 18:04:14 -05:00)*

`OsFs::lock_until` opens its lock file for overlapped I/O, submits `LockFileEx`, waits on its event,
and at the deadline calls `CancelIoEx` and observes the terminal overlapped result before dropping
the state. A successful result wins the race with cancellation and is kept; `ERROR_OPERATION_ABORTED`
is reported as `TimedOut`. Guards taken on that path wait for an overlapped `UnlockFileEx` before
closing. A probe established that `CancelIoEx` cancels a pending lock request on Windows. Tests
cover free and contended ranges, shared and exclusive overlap, a caller that releases before the
deadline, the grant/cancel race, immediate succession after guard release and a holder killed in
another process. Revert-probing the path as an unbounded wait hung the run-out test until the test
guard stopped it.

### <a id="m60-5"></a>M60-5 -- Implement bounded Unix `OsFs` waits with one worker per lock queue. *(completed 2026-12-03 18:56:35 -05:00)*

`OsFs::lock_until` now keeps a process-local queue per path spelling, mode and span. Callers only
join and wait; one worker performs the uninterruptible kernel lock, publishes its guard in a claim
slot and either hands it to the first scheduled claimant or releases it when every waiter is gone.
Timeout removal is ordered by deadline while claims remain unordered. The queue state is shared
with loom's checks of claim versus expiry, competing claims, claim versus release and release-once;
the production protocol's tests are separate from the Unix integration tests. WSL cases cover free
and contended locks, elapsed deadlines, the grant/deadline race, one worker surviving a timed-out
waiter, separate byte-range queues, an unclaimed grant and a holder killed in another process.
Revert-probing a deadline-free kernel wait hung the run-out test, and a protocol that recorded a
release after a claim failed loom. The WSL cargo bridge now forwards `RUSTFLAGS` and
`CARGO_ENCODED_RUSTFLAGS`, with focused bridge tests, so loom's cfg-restricted tests can run through
the same cargo toolchain selector as the other Linux checks.

### <a id="m60-6"></a>M60-6 -- Wire bounded waits through coordination. *(completed 2026-12-03 19:25:45 -05:00)*

`Waiting::Until(Instant)` reaches `Vfs::lock_until` in the file and shared coordination
implementations, and `VfsErrorKind::TimedOut` becomes `CoordError::TimedOut`; `WouldWait` stays
reserved for `Waiting::Never`. The same absolute deadline is passed through each lock of an
acquisition. A timeout after the first admission lock releases its intermediate holds; an upgrade
timeout leaves the participant detached. Contract and process cases cover all coordination
factories and backends for timeout, grant after release, and a holder in another process.

## Moved 2026-12-09 -- A copy that shares no storage

### <a id="vfs-copy-contract"></a><a id="m61-1"></a>M61-1 -- `Vfs::copy_file` and its contract, with the chunked copy as every backend's default and `FaultyFs` forwarding it. *(completed 2026-12-09 21:37:23 -05:00)*

`Vfs::copy_file(from, to)` copies the whole file, creating or replacing `to`, and returns the bytes
copied. It writes the destination as new data and never asks the filesystem to share the source's
storage; it is durable only once `to` and its parent are synced; a failure leaves `to` as garbage,
and a missing or directory source fails before `to` is touched. The default implementation reads
the first chunk before it writes, then appends 1 MiB chunks read with `read_at`, so `MemFs` copies
with no code of its own and follows its crash model. `FaultyFs` forwards it explicitly as
`FaultOp::CopyFile`, matched on the destination: `Fail` writes nothing, `ShortWrite` leaves a
prefix and reports `WriteZero`, and `Corrupt` writes altered bytes and reports success, which is
the fault a trusted copy needs modelled. canopy's conformance recorder forwards it too. The tests
in [copy.rs](src/tests/copy.rs) run on both backends: chunk boundaries, replacement, the three
refusals, a copy lost to a crash until it and its name are synced, each fault, and a decorator
forwarding to the wrapped backend's own copy rather than inheriting the default. The decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-copy-shares-no-storage).

### <a id="osfs-copy-offload"></a><a id="m61-2"></a>M61-2 -- `OsFs` offloads the copy where the platform guarantees no sharing. *(completed 2026-12-09 21:37:23 -05:00)*

[os/copy.rs](src/os/copy.rs): on Linux `sendfile`, which writes the destination as ordinary data,
falling back when refused before it copies anything; on Windows `CopyFile2` with
`COPY_FILE_NO_OFFLOAD`, only when the destination's parent, opened as a handle so links are
followed, is on a volume that is not remote (`FileRemoteProtocolInfo` refused) and does not report
`FILE_SUPPORTS_BLOCK_REFCOUNTING`; otherwise a chunked copy through its own 1 MiB buffer, never
`std::fs::copy` or `std::io::copy`. A probe on the development host showed the local NTFS
temporary volume taking `CopyFile2`, and the Linux run asserts the `sendfile` path. The tests in
[os/copy/tests.rs](src/os/copy/tests.rs) check the path each volume takes and that both paths
write the source's bytes at every size around the chunk boundary. Verifying on Linux found the
intermittent bounded-wait failure recorded in
[UNRESOLVED-TEST-FAILURES.md](UNRESOLVED-TEST-FAILURES.md) and scheduled as
[unix-timed-out-wait-holds-nothing](COMPLETED-CHECKLIST.md#unix-timed-out-wait-holds-nothing); it fails the
same way without this change.

> **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> [`content-ingest-store`](../canopy/CHECKLIST.md#content-ingest-store) (`Store` ingests a stream outside exclusion and names staged content only in transactions).

## Moved 2026-12-10 -- <a id="unix-bounded-wait-release"></a>A timed-out wait leaves nothing held on Unix

### <a id="unix-timed-out-wait-holds-nothing"></a><a id="m62-1"></a>M62-1 -- A bounded acquisition that times out holds nothing, and the contract states the brief hold its request may still make for no caller. *(completed 2026-12-10 11:34:50 -05:00)*

The model came first. [WaiterQueue.tla](spec/WaiterQueue.tla)'s new witness
`Witness_ANonWaitingCallMeetsAnUnclaimedGrant` reaches the Linux failure's sequence: a bounded
wait times out, the worker's kernel wait is then granted, and a non-waiting call in the same
process is refused while no caller holds the lock. The contract never promised otherwise in the
model, because [BoundedLock.tla](spec/BoundedLock.tla) had no call that does not wait; the prose
contract did ("fails without leaving a hold"). With the engineer the contract was restated rather
than the hold eliminated: `BoundedLock.tla` gains a refusal, allowed only against a conflicting
hold, and the stray hold, which `WaiterQueue.tla` refines by projecting the worker's grant onto it;
`AStrayHoldEnds` is a new client property. Controls `WaiterQueue-Control-HidesStray` (refinement
fails at the refusal) and `WaiterQueue-Control-KeepsUnclaimedGrant` (`AStrayHoldEnds` fails), and
`BoundedLock-Witness-StrayRefusal`, show the checks can fail. `Waiting::Until` and `Vfs::lock_until`
document the hold. The coordination contract test and the cross-process timeout test now let in a
`Waiting::Wait` call within a bound instead of asking for an immediate `Waiting::Never` grant;
each passed 50 runs in a row on Linux. The decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-timed-out-request-may-hold-for-no-caller). The full Linux run
found a further intermittent failure, in concurrent name-map openers, which also fails on
`70be3ff` and is scheduled as
[concurrent-name-openers-race](COMPLETED-CHECKLIST.md#concurrent-name-openers-race).

## Moved 2026-12-10 -- Concurrent name-map openers agree on Linux

### <a id="concurrent-name-openers-race"></a><a id="m63-1"></a>M63-1 -- Concurrent openers never mistake a map another opener created for a native alias. *(completed 2026-12-10 14:24:11 -05:00)*

`ComponentDirectory::open` validated the control files once before taking the permanent resolver
lock and once after. An opener waiting to become authoritative could therefore take a stale
snapshot in the first validation, observe `.names.csv` through `exists` after another opener
created it, and report a native alias. The first metadata validation is now omitted: an opener
validates control metadata only while holding the resolver lock, while the lock-file entry itself
is still checked before the lock call. Independently, `entry` retakes the directory snapshot when a
name absent from its input is present through `exists`; an exact file added since the stale
snapshot is accepted, while a path whose refreshed listing still has no exact entry remains a
native-alias error. Tests pin both the stale-snapshot exact-entry case and refusal of a control-name
case alias. The concurrent-opener test passed 200 consecutive Linux runs through WSL, and the
[resolved failure](RESOLVED-TEST-FAILURES.md) records the original evidence.

## Moved 2026-12-21 -- A timed-out bounded wait on Linux holds nothing a caller can rely on

### <a id="blw-1"></a>BLW-1 -- A bounded exclusion wait that times out on Linux leaves nothing the contract does not allow. *(completed 2026-12-21 14:46:20 -05:00)*

The Linux failure of `tests::coord::exclusion::a_bounded_exclusion_wait_times_out_holding_nothing`
was the case [DESIGN-NOTES.md](DESIGN-NOTES.md#a-timed-out-request-may-hold-for-no-caller) already
decides: the `acadia-bounded-lock` worker's kernel request can take the lock after its caller timed
out and hold it for no caller until it releases it, and the contract permits that brief stray hold.
No code change was needed beyond importing acadia from `mikegrier/coord`'s uncommitted worktree,
whose tests ask for a `Waiting::Wait` call to get in within a bound rather than an immediate
`Waiting::Never` grant. The record is in
[RESOLVED-TEST-FAILURES.md](RESOLVED-TEST-FAILURES.md).

## Moved 2026-12-21 -- Trace validation: the recording contract and its checker

### <a id="tv-1"></a>TV-1 -- The recording contract, its format and the checker (TLC) are decided and recorded. *(completed 2026-12-21 19:20:13 -05:00)*

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#executions-are-checked-against-the-models)
"Executions are checked against the models they implement", and the alternatives it rejected are in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#recorded-executions-and-their-checker). The investigation
and its measurements are in
[DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md).
The engineer chose BoundedLock over `MemFs` first, validation in `cargo test`, a recording feature
of its own, and TLC over Apalache and a Rust checker.

## Moved 2026-12-21 -- MemFs lock event recording

### <a id="tv-2"></a>TV-2 -- `MemFs` lock transitions are recorded at their linearization points behind `model-trace`. *(completed 2026-12-21 19:37:58 -05:00)*

The feature adds [model_trace.rs](src/model_trace.rs) and `MemFs::trace_locks`. Events are recorded
under the lock table's mutex, with fresh acquisition identities, a per-sink sequence and inode/span
information; one sink is shared by process views and a fork starts a separate sink. It records
requests, grants, non-waiting refusals, expiry, release, and process death for held or waiting
acquisitions, including a crash. Starting the sink after acquisitions are active records their
prefix once. Snapshots and NDJSON export do not hold the sink's lock while calling a writer.
The lock implementation is in [locks.rs](src/mem/locks.rs); the recorder tests are in
[lock_trace.rs](src/tests/lock_trace.rs).

## Moved 2026-12-21 -- BoundedLock trace validation

### <a id="tv-3"></a>TV-3 -- The BoundedLock trace spec and Rust TLC runner validate recordings and reject a control. *(completed 2026-12-21 20:03:28 -05:00)*

[BoundedLockTrace.tla](spec/BoundedLockTrace.tla) extends the model unchanged, reads NDJSON and
derives `Procs` and `Bounded`. Its positive and negative configurations and traces are in
[spec/](spec/). The Rust integration target [model_trace.rs](tests/model_trace.rs) checks actual
`MemFs` events, rejects the checked-in control, and keeps rejected traces and both TLC logs under
the target directory. The pinned TLC's depth-first checker does not evaluate postconditions: it
finds the completion witness, then breadth-first TLC evaluates `TraceAccepted`; disagreement is an
error. The common digest is [tlc-toolchain.json](../../tools/lib/tlc-toolchain.json), read by both
[Tlc.ps1](../../tools/lib/Tlc.ps1) and Rust. CI enables the feature, requires TLC on Windows and
compiles the feature with Clippy on both platforms.

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/BoundedLockTrace.tla -Filter 'BoundedLockTrace,BoundedLockTrace-Control' -FailFast`;
`pwsh tools/check-audience-tags.ps1 -Spec crates/acadia/spec/BoundedLockTrace.tla`;
`pwsh tools/check-run-tlc-all.ps1`;
`cargo test -p acadia --features model-trace --locked`.

## Moved 2026-12-21 -- Grounding BoundedLock in MemFs executions

### <a id="tv-4"></a>TV-4 -- Every Acadia test that takes a MemFs lock records and validates its execution. *(completed 2026-12-21 21:20:17 -05:00)*

Feature-enabled unit tests attach a recorder to every `MemFs`; the last view or guard validates
its trace. [lock_trace_execution.rs](src/tests/lock_trace_execution.rs) projects each inode into
maximal overlapping range sets and keeps a broad refusal only where a holder justified it, or
everywhere if none did. Equivalent traces under process renaming share a successful validation;
rejections are never cached. TLC's signed 32-bit JSON limit is handled by decimal strings for
larger values, with exact round-tripping in [model_trace.rs](src/model_trace.rs). The runner
checks a bounded DFS prefix and the full BFS postcondition, in parallel.
[lock_trace_execution_tests.rs](src/tests/lock_trace_execution_tests.rs) neuters the conflict rule
and proves both explicit and automatic validation reject the resulting trace. The model itself
needed no change. The decisions are in
[DESIGN-NOTES.md](DESIGN-NOTES.md#lock-traces-project-ranges-and-check-long-executions).

Verify: `cargo test -p acadia --features model-trace --locked`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/BoundedLockTrace.tla -Filter 'BoundedLockTrace,BoundedLockTrace-Control' -FailFast`.

## Moved 2026-12-21 -- WSL trace handoff

### <a id="ol-1"></a>OL-1 -- WSL recordings are replayed on Windows by the same Rust test. *(completed 2026-12-21 23:42:31 -05:00)*

[check-acadia-model-traces-wsl.ps1](../../tools/check-acadia-model-traces-wsl.ps1) records an
explicit BoundedLock witness and an automatic `MemFs` unit-test trace under WSL, then runs
[model_trace.rs](tests/model_trace.rs) on Windows to replay every NDJSON file with the pinned TLC.
The producer and replay share a fresh directory and a host manifest; the script retains it on
failure and with `-Keep`. `ACADIA_TLC_RECORD_DIR` persists partitioned traces when local TLC is
absent, and `ACADIA_TLC_REPLAY_DIR` selects them on the validating host. Empty directories and
empty or rejected traces are explicit failures. Windows CI runs the handoff when WSL is available.

Verify: `pwsh tools/check-acadia-model-traces-wsl.ps1`;
`cargo test -p acadia --features model-trace --test model_trace --locked`.

## Moved 2026-12-22 -- Linux BoundedLock execution traces

### <a id="ol-2"></a>OL-2 -- Linux OsFs records bounded requests, grants, expiry, releases and stray holds. *(completed 2026-12-22 00:07:37 -05:00)*

`OsFs::trace_locks(path)` registers a per-path sink. [trace.rs](src/os/trace.rs) serializes native
range-lock transitions and guard release; [unix_wait.rs](src/os/unix_wait.rs) records queue requests,
expiry, claims, and the kernel grant observed without a caller (`TakeStray` / `ReleaseStray`).
The event carries the observed stray state and the expired bounded acquisition that explains it.
The Linux integration witness records immediate, bounded and stray traces for Windows replay;
the Unix unit test holds the stray while a native non-waiting call refuses it and checks event
order. The decisions are in [DESIGN-NOTES.md](DESIGN-NOTES.md#linux-worker-traces-its-bounded-locks).

Verify: `pwsh tools/check-acadia-model-traces-wsl.ps1`;
`wsl -d Ubuntu --cd /mnt/z/github/canopy -- bash -lc 'export CARGO_TARGET_DIR=/tmp/canopy-linux; cargo test -p acadia --features model-trace --lib --locked -- tests::waiting_locks::unix::'`.

## Moved 2026-12-22 -- Configurable WaiterQueue process identities

### <a id="ol-3"></a>OL-3 -- WaiterQueue process identities and deadline ranks are configurable. *(completed 2026-12-22 00:19:19 -05:00)*

[WaiterQueue.tla](spec/WaiterQueue.tla) takes `Local`, `Other`, `Worker`, `Asker` and
`DeadlineRank` as constants; it requires distinct roles and distinct ranks. The original
configurations retain the numbered identities and identity ranks. A named configuration and
witness use `"z"` before `"a"` despite lexical order. The existing exclusive and shared closure
counts stay at 27,634 and 14,691, and every control and witness retains its outcome. The
decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md#waiter-queue-processes-are-configuration).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/WaiterQueue.tla -Filter 'WaiterQueue,WaiterQueue-Shared,WaiterQueue-Control-*,WaiterQueue-Witness-*,WaiterQueue-Generalized*' -FailFast`;
`pwsh tools/check-audience-tags.ps1 -Spec crates/acadia/spec/WaiterQueue.tla`.

## Moved 2026-12-22 -- WaiterQueue execution traces

### <a id="ol-4"></a>OL-4 -- WaiterQueue transitions are recorded and validated from Linux tests. *(completed 2026-12-22 00:39:29 -05:00)*

[WaiterQueueTrace.tla](spec/WaiterQueueTrace.tla) extends the model, derives local processes and
deadline ranks from the log, and checks recorded queue, due, worker and disposition snapshots.
Accepted, expiry and two negative controls are checked in. Linux `OsFs::trace_waiter_queue` records
the queue's transitions under its own mutex; native integration traces cover claim, expiry with
an unclaimed grant, and two callers sharing a worker. The WSL handoff replays those traces on
Windows using the same Rust runner. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#waiter-queue-events-are-a-separate-trace).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/WaiterQueueTrace.tla -FailFast`;
`pwsh tools/check-audience-tags.ps1 -Spec crates/acadia/spec/WaiterQueueTrace.tla`;
`pwsh tools/check-acadia-model-traces-wsl.ps1`.

## Moved 2026-12-22 -- Windows overlapped lock trace

### <a id="ol-5"></a>OL-5 -- Windows overlapped waits record grants, expiry and cancellation outcomes. *(completed 2026-12-22 00:45:52 -05:00)*

`OsFs::trace_locks` is available on Windows as well as Linux. The native range guard records
release, and bounded `lock_until` records request, `CancelIoEx`'s outcome, and the eventual grant
or expiry from `GetOverlappedResult`. The BoundedLock trace spec treats cancellation as stuttering;
its checked fixture covers both expiry and a grant winning the cancellation race. Rust tests replay
native Windows traces and pin the grant-winning `ERROR_NOT_FOUND` race. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#windows-overlapped-cancellation-is-observed).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/BoundedLockTrace.tla -Filter 'BoundedLockTrace,BoundedLockTrace-Control,BoundedLockTrace-Cancel' -FailFast`;
`cargo test -p acadia --features model-trace --locked`.

## Moved 2026-12-22 -- MemFsDurability checker choice

### <a id="md-1"></a>MD-1 -- Retain TLC for MemFsDurability and log content values. *(completed 2026-12-22 07:27:02 -05:00)*

The engineer confirmed TLC after comparison with a windowed Apalache spike. The unchanged model
accepted 30, 150 and 300 event traces in TLC and rejected the absent-path control. Apalache's typed
projection used logged boundary states and separate windows; it was substantially slower, and an
unlogged write needed the end boundary to constrain its value. The measurement and checker choice
are in [DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md#memfsdurability-checker-spike-2026-12-22)
and [DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-traces-use-tlc).

## Moved 2026-12-22 -- MemFsDurability trace topology

### <a id="md-2"></a>MD-2 -- Take MemFsDurability topology, moves and bound from the trace. *(completed 2026-12-22 07:37:48 -05:00)*

[MemFsDurability.tla](spec/MemFsDurability.tla) now takes path parents and moves as constants and
walks arbitrary depth; the exhaustive configuration retains its 1,752 distinct states, and all
existing scenario outcomes are unchanged. [MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla)
derives paths, parent table, moves, content domain and step bound from NDJSON metadata and events.
Fixtures cover a deep move at non-default path identities, recursive removal, an empty trace and
controls for an absent file sync and an unlogged move. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-trace-topology).

## Moved 2026-12-22 -- MemFs durability event recording

### <a id="md-3"></a>MD-3 -- Record MemFs durability events and report coverage gaps. *(completed 2026-12-22 08:06:07 -05:00)*

`MemFs::trace_durability` records writes, renames with live descendant pairs, removals, syncs and
crash deltas under the tree mutex. The Rust runner dispatches the durability model, and replay and
selected durability tests validate raw recordings. The sink reports `append`, `copy_file`,
`publish_new`, `metadata`, `truncate`, and implicit-root file sync as gaps; copy suppresses only its
nested implementation calls. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-durability-events-and-coverage-gaps).

## Moved 2026-12-22 -- MemFsDurability coverage growth

### <a id="md-4"></a>MD-4 -- Grow MemFsDurability to cover every recorded gap. *(completed 2026-12-22 08:36:25 -05:00)*

The engineer chose model growth. [MemFsDurability.tla](spec/MemFsDurability.tla) now describes
append, truncate with zero growth, copy to a distinct inode, publication with durable bytes and a
live-only name, metadata observation and root-file sync. The extended relation is separate from the
original exhaustive relation, whose distinct-state count remains unchanged. Rust emits the modeled
actions and refuses copy between two names of the same inode; unknown gaps remain in raw traces and
reject validation. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-covers-recorded-gaps).

## Moved 2026-12-22 -- MemFsDurability over MemFs (M3)

Milestone items: [checker choice](#md-1), [trace topology](#md-2), [event recording](#md-3),
and [model coverage growth](#md-4).

## Moved 2026-12-22 -- Acadia's durability surface is a contract

### <a id="tg-1"></a>TG-1 -- Acadia states a durability contract with named theorems. *(completed 2026-12-22 12:40:58 -05:00)*

Decided in [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
the decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#acadia-states-a-durability-contract). Writing the
contract is `DC-1` in [CHECKLIST.md](CHECKLIST.md).

### <a id="tg-6"></a>TG-6 -- The contract is whole-file, except record logs. *(completed 2026-12-22 12:50:20 -05:00)*

Decided in [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
the decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#the-durability-contract-is-whole-file-except-record-logs).

### <a id="tg-7"></a>TG-7 -- The contract promises nothing about an unsynced in-place overwrite. *(completed 2026-12-22 12:50:20 -05:00)*

Part of the same decision: consumers publish new contents through a fresh file and a rename.

### <a id="tg-10"></a>TG-10 -- Acadia owns a record log, framed as checksummed UTF-8 text lines. *(completed 2026-12-22 12:54:51 -05:00)*

Decided in [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
the decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#acadia-owns-a-text-record-log). The work is
`RL-1` in [CHECKLIST.md](CHECKLIST.md), and canopy's adoption is `G-5` in
[CHECKLIST.md](../canopy/CHECKLIST.md).

### <a id="tg-2"></a>TG-2 -- MemFsDurability stays and refines the contract, checked exhaustively and per trace. *(completed 2026-12-22 13:02:13 -05:00)*

Decided in [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
the decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-refines-the-durability-contract).
The work is `DC-2` in [CHECKLIST.md](CHECKLIST.md).

### <a id="tg-3"></a>TG-3 -- OsFs is assumed to conform, verified by traces, directed tests and a VM crash suite. *(completed 2026-12-22 13:07:34 -05:00)*

Decided in [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
the decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#osfs-is-assumed-and-verified-by-directed-tests).
The work is `OV-1` to `OV-4` and the gated `OV-5` in [CHECKLIST.md](CHECKLIST.md).

### <a id="tg-4"></a>TG-4 -- Prove the contract and record-log safety theorems; check lock invariants; small scope for the rest. *(completed 2026-12-22 13:44:57 -05:00)*

Decided in [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
the decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#what-acadia-proves-and-what-it-checks). The work
is `PV-1`, `PV-2` and `PV-3` in [CHECKLIST.md](CHECKLIST.md).

### <a id="tg-8"></a>TG-8 -- MemFs produces every permitted crash outcome, selected explicitly. *(completed 2026-12-22 13:49:19 -05:00)*

Decided in [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
the decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-produces-every-permitted-crash-outcome).
The work is `MF-1` and `MF-2` in [CHECKLIST.md](CHECKLIST.md), and canopy's adoption is `G-7` in
[CHECKLIST.md](../canopy/CHECKLIST.md).

### <a id="tg-9"></a>TG-9 -- No append-ordering assumption: checksummed records read as torn however persisted. *(completed 2026-12-22 13:57:59 -05:00)*

Answered by the `TG-10` decision,
[DESIGN-NOTES.md](DESIGN-NOTES.md#acadia-owns-a-text-record-log): a final line that is unterminated,
not UTF-8 or fails its CRC-32C is the torn tail, so the contract needs no assumption about the order
in which a filesystem persists an interrupted append, and nothing remains for a crash test to
establish. Canopy's newline-framed logs still rely on that ordering until they move onto the record
log (canopy's `G-5` in [CHECKLIST.md](../canopy/CHECKLIST.md)).

## Moved 2026-12-22 -- M2 archived, and M3 review findings resolved by design

M2 (BoundedLock and WaiterQueue over `OsFs`'s locks) is complete. Its items were archived as each
finished: [`OL-1`](#ol-1), [`OL-2`](#ol-2), [`OL-3`](#ol-3), [`OL-4`](#ol-4), [`OL-5`](#ol-5).

### <a id="mr-7"></a>MR-7 -- M2's items leave the checklist. *(completed 2026-12-22 14:09:42 -05:00)*

The M2 stubs were removed from [CHECKLIST.md](CHECKLIST.md) when it was restructured after
[DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md);
the group above records the milestone.

### <a id="mr-4"></a>MR-4 -- Whether MemFsDurability models MemFs or the contract, answered. *(completed 2026-12-22 14:09:42 -05:00)*

`PublishNew` modeled `MemFs`'s single atomic step rather than the `Vfs` contract. Answered by
[`TG-2`](#tg-2): `MemFsDurability` is the mechanism model of `MemFs` and refines the contract, so
modeling `MemFs`'s own choices is legitimate wherever the mapping holds; and by
[DESIGN-NOTES.md](DESIGN-NOTES.md#publication-is-one-contract-action): publication is one contract
action, which `MemFs`'s single step refines. The work is `DC-1` and `DC-2` in
[CHECKLIST.md](CHECKLIST.md).

## Moved 2026-12-22 -- MemFs copy event ordering

### <a id="mr-1-memfs-copy"></a>MR-1 -- MemFs records the copy event at its single tree transition. *(completed 2026-12-22 14:33:23 -05:00)*

`copy_file` copied in chunks through nested operations and recorded `CopyFile` only after a fresh
tree-mutex acquisition, so a competing mutation could be ordered wrongly in a way no trace check
could detect. The native copy is now one transition under the tree mutex and records its event
before releasing it; source and destination locks are checked together. An existing destination
retains its inode; a new name gets one only at the transition. The superseding decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-copy-is-one-tree-transition).

## Moved 2026-12-22 -- MemFs durability finite domains

### <a id="mr-8"></a>MR-8 -- MemFsDurability uses finite domains and reuses the smallest free inode. *(completed 2026-12-22 15:13:15 -05:00)*

The mechanism model no longer carries `steps` or `nextInode`. Its exhaustive actions take the
smallest inode unreferenced by the live tree, durable tree and carried snapshots; losing the last
reference clears its data. Scenarios alone own their step counter, and trace replay keeps exact
recorded Rust IDs when supplied. The original five-path comparison retains a checker-only depth
bound, while separate three-path and extended two-path configurations close without one. The
closure exposed and fixed root-file sync leaving durable descendants of the replaced directory.
State-count comparisons are recorded in
[DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md).

## Moved 2026-12-22 -- Extended durability compositions

### <a id="mr-5"></a>MR-5 -- Extended durability scenarios, controls and probes compose with renames and crashes. *(completed 2026-12-22 15:33:08 -05:00)*

The exhaustive extended model now includes sibling moves in both directions on a three-path
topology at milestone tier, with a separate two-path full closure for the item tier. Five fixed
scenarios in [MemFsScenarios.tla](spec/MemFsScenarios.tla) check append and crash, truncate and
crash, copy and rename, publication and removal, and root-file sync after recursive removal. Each
has a negative control and a probe. Rust bridge tests run the same operations and check their
intermediate states. Trace replay also accepts empty bytes observed after a durable copy name
without a file sync. See [DESIGN-NOTES.md](DESIGN-NOTES.md#extended-durability-scenarios-compose).

## Moved 2026-12-22 -- Durability traces omit ordinary reads

### <a id="mr-3-durability-reads"></a>MR-3 -- Durability traces omit ordinary metadata and exists reads. *(completed 2026-12-22 15:56:52 -05:00)*

`MemFs::metadata` and `Vfs::exists` no longer emit events or register paths in the durability
trace. Explicit `Metadata` trace events remain supported: the checker validates their reported
kind against the live tree, including `absent`, and rejects wrong observations. The exhaustive
relation no longer generates these read-only actions. See
[DESIGN-NOTES.md](DESIGN-NOTES.md#durability-traces-omit-ordinary-reads).

## Moved 2026-12-22 -- MemFs Vfs rename split

### <a id="mr-6"></a>MR-6 -- Extracted MemFs rename bookkeeping from vfs.rs. *(completed 2026-12-22 16:09:00 -05:00)*

The rename transition and its carried-directory bookkeeping moved into
[rename.rs](src/mem/vfs/rename.rs); the trait method delegates to it without changing behavior.
The split is commit `de048ee`. The remaining [vfs.rs](src/mem/vfs.rs) is below 32 KiB.

## Moved 2026-12-22 -- The abstract Vfs durability contract

### <a id="dc-1"></a>DC-1 -- Wrote the abstract Vfs durability contract with witnesses and negative controls. *(completed 2026-12-22 18:47:16 -05:00)*

[VfsDurability.tla](spec/VfsDurability.tla) models live and durable names, per-path synced data,
whole-file indeterminacy, and append-only prefix preservation without a step counter or inode
identities. It covers writes, appends, truncates, copies, renames, file and directory creation and
removal, syncs and publication. The no-stale-data condition is an explicit assumption. The named
properties cover synced file survival, rename atomicity, append prefix preservation and publication
bytes. [VfsDurabilityWitness.tla](spec/VfsDurabilityWitness.tla) exposes each permission, including
both rename outcomes and publication staging leftovers; separate controls break each named safety
rule. The composed rename, unsynced overwrite and append scenario checks both reachability and
safety, including that an append cannot erase the whole-file status carried by a rename. The
abstract state and its distinction between old durable names and new publication objects are
recorded in [DESIGN-NOTES.md](DESIGN-NOTES.md#the-vfs-durability-contract-model).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurability.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityWitness.tla -FailFast`;
`pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/VfsDurability.tla -Command typecheck`;
`pwsh tools/check-audience-tags.ps1 -Spec crates/acadia/spec/VfsDurability.tla`.

## Moved 2026-12-23 -- MemFs durability refinement closure

### <a id="dc-2"></a>DC-2 -- MemFsDurability refines the durability contract, including the fresh extended closure. *(completed 2026-12-23 16:26:26 -05:00)*

The fresh unbounded [MemFsDurability-Extended.cfg](spec/MemFsDurability-Extended.cfg) closure
completed without violations on the current model. The run used 8 workers, a 24 GB heap and 8 GB
of off-heap fingerprints, with 30-minute checkpoints; its run identifier was
`26-12-23-14-59-08.885`. The original bounded, item and finite closures, paired quotient checks,
trace configurations, and publication and file-move controls had also passed.

The refinement mapping from [MemFsDurability.tla](spec/MemFsDurability.tla) to the durability
contract is checked as a property in both the original and extended exhaustive relations and in
every `MemFsDurabilityTrace` configuration. The mapping drops inode numbers, maps `MemFs`'s
single-step publication to the contract's single publication action, and names the individual
mapping clauses as TLC invariants. The exhaustive quotient identifies symmetric sibling paths only
when their topology and available moves admit the swap. At empty subtrees it maps pending removal
to no pending action and stale synced data to no data; it clears same-file history unless pending
history is rename or publication. It drops replacement marks when no durable directory can consult
them. Trace replay retains recorded IDs. The paired transition check in
[MemFsDurabilityQuotient.tla](spec/MemFsDurabilityQuotient.tla) checks these facts across paired
transitions. File renames leave directory replacement bookkeeping unchanged, matching `MemFs`;
the file-move control rejects a file rename that marks either path replaced. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-refines-the-durability-contract).

## Moved 2026-12-23 -- Record log contract

### <a id="dc-3"></a>DC-3 -- Wrote and exhaustively checked the record log contract and its controls. *(completed 2026-12-23 17:08:41 -05:00)*

[RecordLog.tla](spec/RecordLog.tla) instances [VfsDurability.tla](spec/VfsDurability.tla).
It models `open`, `append`, `records` and `clear` over Vfs actions; opening names a missing file
durably, and an append and its sync are separate transitions so a crash can interrupt them. The
crash-prefix theorem checks the Vfs synced data and the acknowledged calls against the records
recovered and the history of attempts; it also requires a final torn record to be recognised.
The parser uses exact CRC-32C values for the finite payload alphabet and distinguishes a final
torn line, a failing non-final line and legacy input. The only size parameter is the maximum record
count, exhaustively checked at two and three records. Controls omit append sync and accept
a zero-filled checksum; witnesses cover kept and lost appends, concrete and abstract torn tails,
cutting after synced records, clearing, legacy input and corruption. The Vfs truncate rule now
resolves an indeterminate tail when the cut ends within its known prefix; `TruncateKnownPrefix`
checks that rule in the Vfs contract.

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLog.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurability.tla -FailFast`;
`pwsh tools/check-audience-tags.ps1 -Spec crates/acadia/spec/RecordLog.tla`.

## Moved 2026-12-23 -- Record log implementation

### <a id="rl-1"></a>RL-1 -- Implemented and traced acadia's checksummed record log. *(completed 2026-12-23 18:50:02 -05:00)*

[record_log.rs](src/record_log.rs) provides `open`, `append`, `records` and `clear` over `Vfs`.
It frames UTF-8 payloads as eight lowercase CRC-32C hex digits, a space, payload and newline;
empty payloads are valid, and invalid UTF-8 or a newline is refused. Opening repairs a final torn
line durably, reports corruption when a failing line has a complete line after it, and recognises
pre-checksum input. An append syncs its frame before returning; opening a missing file syncs its
data and name. A failed partial append is repaired before a later append.

[RecordLogTrace.tla](spec/RecordLogTrace.tla) replays public operations and their Vfs boundaries
against [RecordLog.tla](spec/RecordLog.tla). The recorder shares across restart and maps distinct
payloads to finite identities; the Rust runner supplies only the histories that trace can reach.
The checked-in trace and a wrong-frame control are in [RecordLogTrace.cfg](spec/RecordLogTrace.cfg)
and [RecordLogTrace-Control.cfg](spec/RecordLogTrace-Control.cfg). MemFs integration tests replay
successful operations, failed sync and torn-append recovery, and reject a changed frame.
The feature-enabled full suite also exposed unrelated directory-only MemFs crash trace rejections;
they are recorded in [UNRESOLVED-TEST-FAILURES.md](UNRESOLVED-TEST-FAILURES.md).

Verify: `cargo test -p acadia`; `cargo test -p acadia --all-features -- record_log` with
`ACADIA_REQUIRE_TLC=1`; `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogTrace.tla -FailFast`.

> **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> `Gated` -> `G-5`
> (adopt acadia's record log for canopy's three logs). See [CHECKLIST.md](../canopy/CHECKLIST.md).

## Moved 2026-12-23 -- Selectable MemFs crash outcomes

### <a id="mf-1-outcomes"></a>MF-1 -- Modeled selectable crash outcomes and checked their contract refinement. *(completed 2026-12-23)*

[MemFsDurabilityOutcomes.tla](spec/MemFsDurabilityOutcomes.tla) selects each path's loss or
retention, and each inode's concrete resolution, independently of the fixed default crash.
[MemFsCrashOutcomes.tla](spec/MemFsCrashOutcomes.tla) defines synced bytes, live bytes, append
prefixes, zeros and empty data; an append never drops a known nonempty synced prefix. Every
permitted concrete resolution is enumerated, including shared inode names. The separate
configurations check both two-path choices and witnesses for each non-default outcome.
[VfsDurability.tla](spec/VfsDurability.tla) distinguishes an empty known append from an existing
unknown tail, so a zero-length append cannot invent indeterminate bytes.

### <a id="mf-2-outcomes"></a>MF-2 -- Implemented crash policies, path rules, an exhaustive iterator and trace validation. *(completed 2026-12-23)*

[crash.rs](src/mem/crash.rs) exposes `CrashPolicy` and `CrashOutcome`: default loss, live
retention, append tears at a byte offset, zeros and empty contents. `FaultPolicy` configures
crash-time rules without consuming operation fault schedules; explicit impossible outcomes are
refused before ending process views. The iterator applies each combination to the same mechanism
and deduplicates resulting names and bytes. [MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla)
replays selected choices and offsets, while old crash events retain their fixed default shape.
Tests cover each policy, named paths, independent combinations, process endings and record-log
recovery over torn and zero-filled tails.

> **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> `Gated` -> `G-7`
> (run canopy's crash tests under the new outcomes). See [CHECKLIST.md](../canopy/CHECKLIST.md).

## Moved 2026-12-23 -- Completed Acadia durability milestones

### <a id="m3r"></a>M3R -- Preparing the MemFs durability model

The completed items and their verification are archived individually:

- [x] [MR-1](#mr-1-memfs-copy) -- MemFs records the copy event at its single tree transition.
- [x] [MR-8](#mr-8) -- MemFsDurability uses finite domains and reuses the smallest free inode.
- [x] [MR-5](#mr-5) -- Extended durability scenarios, controls and probes compose with renames and crashes.
- [x] [MR-3](#mr-3-durability-reads) -- Durability traces omit ordinary metadata and exists reads.
- [x] [MR-6](#mr-6) -- Extracted MemFs rename bookkeeping from [vfs.rs](src/mem/vfs.rs).

### <a id="m3c"></a>M3C -- The durability contract

The completed items and their verification are archived individually:

- [x] [DC-1](#dc-1) -- Wrote the abstract Vfs durability contract with witnesses and negative controls.
- [x] [DC-2](#dc-2) -- MemFsDurability refines the durability contract, including the fresh extended closure.
- [x] [DC-3](#dc-3) -- Wrote and exhaustively checked the record log contract and its controls.
- [x] [RL-1](#rl-1) -- Implemented and traced acadia's checksummed record log.

> **CROSS-COMPONENT HANDOFF:** next work is in component `crates/canopy` -> `Gated` -> `G-5`
> (adopt acadia's record log for canopy's three logs). See [CHECKLIST.md](../canopy/CHECKLIST.md).

## Moved 2026-12-23 -- Direct Vfs durability trace replay

### <a id="ov-11"></a>OV-1.1 -- Added direct Vfs durability trace replay and Rust dispatch. *(completed 2026-12-23 23:20:56 -05:00)*

[VfsDurabilityTrace.tla](spec/VfsDurabilityTrace.tla) replays public contract actions without MemFs
inode or durable-state bookkeeping. It accepts checked-in traces and rejects wrong data and wrong
operation order; an empty trace is also checked. The Rust TLC runner dispatches explicit
`VfsDurability` metadata separately from legacy `MemFsDurability` metadata. The shared schema is
documented in [README.md](README.md#model-trace-validation) and
[DESIGN-NOTES.md](DESIGN-NOTES.md#vfs-durability-traces-bind-to-public-actions).

## Moved 2026-12-23 -- Scoped OsFs durability instrumentation

### <a id="ov-12"></a>OV-1.2 -- Instrumented OsFs durability operations and publication placement. *(completed 2026-12-23 23:59:09 -05:00)*

[durability_trace.rs](src/os/durability_trace.rs) records writes, appends, truncates, renames with
move pairs, recursive creation and removal, copies, file and directory syncs, and publication as
one event at placement. Scopes are opt-in and shared by OsFs values; an existing regular tree is
captured as initial state, not as evidence of earlier syncs. The direct trace adapter accepts that
optional baseline. Rust tests assert emitted actions, ordering, scope release, failures and
publication behavior without waiting for TLC. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#osfs-durability-traces-are-scoped).

## Moved 2026-12-24 -- Record-log operations on OsFs

### <a id="ov-13"></a>OV-1.3 -- Validated record-log operations and torn-tail recovery on OsFs. *(completed 2026-12-24 00:22:00 -05:00)*

[model_trace.rs](tests/model_trace.rs) records and validates OsFs open, append and sync, records,
clear, reopen, failed sync, failed short append and recovery from external torn tails. It also
requires rejection of a changed frame. [RecordLogTrace.tla](spec/RecordLogTrace.tla) represents an
externally observed torn suffix without claiming its raw bytes, and its checked-in fixture verifies
that recovery. The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-traces-observe-external-torn-tails).

## Moved 2026-12-24 -- End-to-end OsFs durability traces

### <a id="ov-14"></a>OV-1.4 -- Ran and validated OsFs durability traces on native Windows and WSL Linux. *(completed 2026-12-24 00:35:53 -05:00)*

[vfs_durability.rs](tests/model_trace/vfs_durability.rs) runs a real OsFs operation trace and an
existing-tree baseline through [VfsDurabilityTrace.tla](spec/VfsDurabilityTrace.tla), the direct
adapter for [DC-1](#dc-1). The Rust runner accepts both native Windows traces and the Linux traces
recorded under WSL, and rejects a control made by changing the resulting value of an append in a
real OsFs recording. The WSL handoff and native commands are in [README.md](README.md#model-trace-validation)
and [check-acadia-model-traces-wsl.ps1](../../tools/check-acadia-model-traces-wsl.ps1). This item
depends on [OV-1.1](#ov-11) and [OV-1.2](#ov-12), not on [OV-1.3](#ov-13).

## Moved 2026-12-24 -- Directed OsFs composite tests

### <a id="ov-2"></a>OV-2 -- Directed OsFs publication and copy failure tests. *(completed 2026-12-24 08:12:38 -05:00)*

[tests.rs](src/os/tests.rs) checks that a publication failing after staging removes only its own
sibling, and that Unix cleanup failure after placement leaves a whole target and a hard-linked
staging sibling; retrying cleanup can remove the sibling without hiding the original failure. The
trace still records placement in that case. [copy tests](src/os/copy/tests.rs) exercise the
chunked fallback, public refusals without destination changes, and Linux sendfile interruption,
unsupported calls before progress, and failure after a prefix. The private seams pass through the
same production paths; no public API changed. The tests ran on native Windows and Linux under WSL.

## Moved 2026-12-24 -- WSL dm-flakey crash suite

### <a id="ov-3"></a>OV-3 -- Implemented and ran the WSL dm-flakey crash suite. *(completed 2026-12-24 11:46:32 -05:00)*

[crash_suite.rs](tests/crash_suite.rs) runs a scenario per named theorem in
[VfsDurability.tla](spec/VfsDurability.tla) and [RecordLog.tla](spec/RecordLog.tla), at every
boundary on fresh ext4 and XFS loop images. [linux.rs](tests/crash_suite/linux.rs) switches
`dm-flakey` to drop writes without freezing or flushing, unmounts, removes the mapper and remounts
the loop device; [run-acadia-crash-suite.ps1](../../tools/run-acadia-crash-suite.ps1) runs it as
root in WSL and replays the recorded operations and surviving states on Windows TLC, including the
named safety properties. The driver supports reproducible seeded samples, a single scenario, and
retained evidence. The full run on 2026-12-24 took 47,977 ms to produce the evidence and 92.70 s
to replay it, excluding compilation; the manifest records producer elapsed time per run.

## Moved 2026-12-24 -- dm-log-writes prefix replay

### <a id="ov-4"></a>OV-4 -- Implemented dm-log-writes prefix replay and the WSL module build. *(completed 2026-12-24 14:26:34 -05:00)*

[build-dm-log-writes.sh](../../tools/build-dm-log-writes.sh) fetches the exact Microsoft kernel tag,
builds and loads the external module, and preserves the running kernel's symbol versions and module
layout. [log_writes.rs](tests/crash_suite/log_writes.rs) parses and replays the target's log into
fresh images; [prefix_producer.rs](tests/crash_suite/prefix_producer.rs) records every scenario and
replays each entry prefix, plus sector prefixes for the page-spanning record's data extents.
[run-acadia-crash-suite.ps1](../../tools/run-acadia-crash-suite.ps1) runs it as root and checks the
Vfs and record-log contracts with Windows TLC. The page-spanning append on ext4 and XFS exposed
only the synced prefix or the complete second record in this run; no torn state was observed there.
The general scenarios separately exercised externally supplied torn tails.

## Moved 2026-12-24 -- M3V: Verifying OsFs against the durability contract

Milestone items: [OV-1.1](#ov-11), [OV-1.2](#ov-12), [OV-1.3](#ov-13), [OV-1.4](#ov-14),
[OV-2](#ov-2), [OV-3](#ov-3), and [OV-4](#ov-4).

## Moved 2026-12-24 -- Arbitrary-state durability proof harnesses

### <a id="pv-11"></a>PV-1.1 -- Added finite arbitrary-state TLC harnesses and action consequents. *(completed 2026-12-24 16:29:51 -05:00)*

[VfsDurabilityProof.tla](spec/VfsDurabilityProof.tla) and [RecordLogProof.tla](spec/RecordLogProof.tla)
initialize every state in finite baseline domains, check one exact transition separately from
initiation, and require a mutant enabled only by an arbitrary state to violate the invariant. The
exact specs expose action and state consequents without changing their named temporal properties;
obligations configurations check both forms together. The record-log baseline excludes frame append
to bound its domain; later proof items add frame values. The Vfs three-path obligations configuration
is milestone-tier, while the two-path item configuration stays fast. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#durability-proof-harnesses-separate-arbitrary-states).

## Moved 2026-12-24 -- Finite Apalache durability projections

### <a id="pv-12"></a>PV-1.2 -- Added finite Apalache projections and exact TLC cross-checks. *(completed 2026-12-24 20:34:35 -05:00)*

[VfsDurabilityApalache.tla](spec/VfsDurabilityApalache.tla) supplies an ancestor closure and zero
padding and enumerates crash choices without recursion. [RecordLogApalache.tla](spec/RecordLogApalache.tla)
projects up to three records and uses fixed frame and legacy boundaries. The exact models remain
unchanged; their recursive behavior and the full record next relation remain the TLC oracle.
[VfsDurabilityApalacheCheck.tla](spec/VfsDurabilityApalacheCheck.tla) and
[RecordLogApalacheCheck.tla](spec/RecordLogApalacheCheck.tla) compare finite helpers and action
relations, with separate negative controls. The largest TLC comparisons exercised three Vfs paths
(depth two, moves and staging) and three records with one payload; Apalache checked one Vfs path
and one record, with a separate framing check. The full record next relation is not an Apalache
gate: inlining its Vfs crash choices exhausted the checker heap in a frame-valued configuration.
The exact record-log typing gaps remain scheduled separately. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#finite-durability-projections-keep-the-exact-models-as-oracles).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityApalacheCheck.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogApalacheCheck.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityApalache.tla -Filter '*Control*' -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogApalache.tla -Filter '*Control*' -FailFast`.

## Moved 2026-12-24 -- Truncate proof harness and tail-retaining mutant

### <a id="pv-13"></a>PV-1.3 -- Prove-checked `TruncateKnownPrefix` with arbitrary torn states and a tail-retaining mutant. *(completed 2026-12-24 21:29:09 -05:00)*

[VfsDurabilityTruncateProof.tla](spec/VfsDurabilityTruncateProof.tla) checks initiation, arbitrary
known and torn states, and one-step consecution for every cut from zero through extension. It
records the requested cut and original known prefix, so the post-state theorem can distinguish a
strict interior cut from a valid extension. The mutant retains the tail on an interior cut while
preserving the local invariant; the theorem rejects it. Separate witnesses require zero, known
boundary, strict interior and torn-extension cases. The exact named temporal property is checked
from model initiation. [VfsDurabilityTruncateApalache.tla](spec/VfsDurabilityTruncateApalache.tla)
checks the same harness at three independent root paths and byte lengths through three;
[VfsDurabilityTruncateCheck.tla](spec/VfsDurabilityTruncateCheck.tla) cross-checks the harnesses.
The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md#truncate-proof-records-the-requested-cut).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityTruncateProof.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityTruncateCheck.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityTruncateApalache.tla -FailFast`.

## Moved 2026-12-24 -- Synced-file invariant and parent-name facts

### <a id="pv-14"></a>PV-1.4 -- Added the synced-file invariant, parent/data facts and skipped-data controls. *(completed 2026-12-24 22:04:07 -05:00)*

[VfsDurabilitySyncProof.tla](spec/VfsDurabilitySyncProof.tla) separates settled live data, durable
file data and durable parent names. Its finite arbitrary domain selects one target, live ancestor
directories, independently durable ancestor names, and finite file, data, pending and sameness
choices. It checks initiation and one exact next step, including crash, plus the named theorem from
model initiation. The existing `file-sync-skips-data` control violates both the invariant and the
named theorem; witnesses cover root and nested sync, a settled child without a durable parent name,
and parent sync installing child data and name together.

[VfsDurabilitySyncApalache.tla](spec/VfsDurabilitySyncApalache.tla) checks the facts with file and
directory sync drivers plus a dedicated crash check; [VfsDurabilitySyncCheck.tla](spec/VfsDurabilitySyncCheck.tla)
compares the harnesses. The largest exact arbitrary instance has three paths at depth two; Apalache
checks two paths with distinct A and B values. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#synced-file-proof-separates-data-and-parent-names).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilitySyncProof.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilitySyncCheck.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilitySyncApalache.tla -FailFast`.

## Moved 2026-12-24 -- Publication invariant and staging-leftover distinction

### <a id="pv-15"></a>PV-1.5 -- Added the publication invariant, skipped-data control and staging-leftover distinction. *(completed 2026-12-24 22:35:35 -05:00)*

[VfsDurabilityPublicationProof.tla](spec/VfsDurabilityPublicationProof.tla) checks initiation,
arbitrary one-step consecution and the named publication theorem. A pending publication must have
known live data recorded for crash selection, and staging paths cannot themselves be publication
targets. The recorded crash consequent permits the old durable name but requires any different
surviving target to have the published bytes. Separate witnesses require the new name, the old
name, a staging sibling surviving while the target is absent, and publication populating that sibling.
The existing `publish-skips-data` control violates both the invariant and the named theorem.

[VfsDurabilityPublicationApalache.tla](spec/VfsDurabilityPublicationApalache.tla) checks the same
facts and crash outcomes; [VfsDurabilityPublicationCheck.tla](spec/VfsDurabilityPublicationCheck.tla)
compares the harnesses under TLC. The largest checked instance has three paths, including a staging
sibling, and distinct A and B values. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#publication-proof-separates-target-names-and-staging-leftovers).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityPublicationProof.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityPublicationCheck.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityPublicationApalache.tla -FailFast`.

## Moved 2026-12-24 -- Append synced-prefix and tail-bound proof

### <a id="pv-16"></a>PV-1.6 -- Added append prefix and tail-bound invariants with the skipped-prefix control. *(completed 2026-12-24 23:04:44 -05:00)*

[VfsDurabilityAppendProof.tla](spec/VfsDurabilityAppendProof.tla) checks initiation, arbitrary
one-step consecution and the named theorem. It records the pre-crash live and synced data so the
post-state consequent can bound a torn result by the current tail limit or the known suffix length.
The invariant also requires pending appends to retain a live file and synced prefix, and requires
states that can enter append to have stable synced and durable data. The existing
`append-loses-prefix` control violates both the named theorem and the recorded crash consequent.

Witnesses require synced-only, partial, full and torn crash outcomes; the torn witness pins the
bound to two bytes in the three-byte known case. A synced torn prefix is checked separately.
[VfsDurabilityAppendApalache.tla](spec/VfsDurabilityAppendApalache.tla) checks targeted append and
crash drivers; [VfsDurabilityAppendCheck.tla](spec/VfsDurabilityAppendCheck.tla) compares them to
the exact harness. The largest checked instance has three paths at depth two and byte lengths
through three. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#append-proof-bounds-the-indeterminate-tail).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityAppendProof.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityAppendCheck.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityAppendApalache.tla -FailFast`.

## Moved 2026-12-25 -- Rename pair and rename-write interaction proofs

### <a id="pv-17"></a>PV-1.7 -- Added rename pair and rename-write interaction proofs with the mixing control. *(completed 2026-12-25 00:03:57 -05:00)*

[VfsDurabilityRenameProof.tla](spec/VfsDurabilityRenameProof.tla) checks ordinary file moves,
directory-root pairs and descendant pairs separately. It records the selected source and destination
and requires the whole source node at the destination plus source removal. The existing
`rename-mixes-destination` control violates the selected-pair consequent and the named theorem.
[VfsDurabilityRenameApalache.tla](spec/VfsDurabilityRenameApalache.tla) checks the same root and
descendant drivers; [VfsDurabilityRenameCheck.tla](spec/VfsDurabilityRenameCheck.tla) compares them.

[VfsDurabilityRenameInteraction.tla](spec/VfsDurabilityRenameInteraction.tla) separately checks that
an empty append preserves `rename-write`, file sync settles it to `rename`, parent sync installs the
recorded data, and crash retains it. Its marker-clearing mutant fails. The Apalache interaction
checks all four steps and the mutant; [VfsDurabilityRenameInteractionCheck.tla](spec/VfsDurabilityRenameInteractionCheck.tla)
compares the sequence. The largest move has five paths and a descendant pair. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#rename-proof-preserves-every-move-pair).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityRenameProof.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityRenameInteraction.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityRenameCheck.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityRenameInteractionCheck.tla -FailFast`.

## Moved 2026-12-25 -- Exact record-log typing and framing lemma

### <a id="pv-18"></a>PV-1.8 -- Finished exact record-log typing and added the framing/checksum lemma. *(completed 2026-12-25 01:15:47 -05:00)*

[RecordLog.tla](spec/RecordLog.tla) typechecks with Snowcat; encoded histories are `Seq(Str)` and
`Token` is a typed operator constant. [RecordLogTrace.tla](spec/RecordLogTrace.tla) converts trace
strings to character sequences and retains arbitrary P-index token encoding; exhaustive configs
disable token evaluation. [RecordLogFramingProof.tla](spec/RecordLogFramingProof.tla) checks
complete frames, proper prefixes, final and middle checksum failures, legacy framing and an
abstract torn tail. The `checksum-accepts-torn` control fails, and distinct witnesses require a
partial frame and an invalid final checksum. The largest checked instance has two records and
22 bytes; [RecordLogApalache.tla](spec/RecordLogApalache.tla) checks the finite lemma and control,
and [RecordLogApalacheCheck.tla](spec/RecordLogApalacheCheck.tla) compares the exact and finite
lemmas. The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-framing-is-a-typed-checksum-lemma).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogFramingProof.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogApalacheCheck.tla -FailFast`;
`pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/RecordLog.tla -Command typecheck -HeapGB 4`.

## Moved 2026-12-25 -- Record-log crash-prefix induction

### <a id="pv-19"></a>PV-1.9 -- Added the crash-prefix invariant and append-without-sync controls. *(completed 2026-12-25 10:58:42 -05:00)*

[RecordLogCrashProof.tla](spec/RecordLogCrashProof.tla) checks acknowledged records, durable
records and attempted history across arbitrary states. It derives `CrashPrefix` from the Vfs
append theorem and post-crash framing, and keeps raw synced-prefix and tail-bound facts for states
that can enter append. The `append-without-sync` control fails both the invariant and named
theorem; witnesses require synced-only, full-unacknowledged and torn crash outcomes.
[RecordLogCrashApalache.tla](spec/RecordLogCrashApalache.tla) supplies the bounded driver and
[RecordLogCrashCheck.tla](spec/RecordLogCrashCheck.tla) compares it with the exact Vfs crash.
The largest exact arbitrary instance has three A records (33 bytes); distinct A/B arbitrary and
bounded crash instances have two records (22 bytes). The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-crash-prefix-preserves-acknowledged-history).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogCrashProof.tla -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogCrashCheck.tla -FailFast`.

## Moved 2026-12-25 -- Durability proof scale sweep

### <a id="pv-1"></a>PV-1 -- Checked inductive invariants and proof projections for the durability theorems. *(completed 2026-12-25 12:28:39 -05:00)*

The completed sub-items are [PV-1.1](#pv-11), [PV-1.2](#pv-12), [PV-1.3](#pv-13),
[PV-1.4](#pv-14), [PV-1.5](#pv-15), [PV-1.6](#pv-16), [PV-1.7](#pv-17), [PV-1.8](#pv-18),
[PV-1.9](#pv-19) and [PV-1.10](#pv-110). The exact contracts remain the TLC oracles; TLAPS
proofs are a separate obligation.

### <a id="pv-110"></a>PV-1.10 -- Added and ran the proof scale sweep with TLC boundaries and controls. *(completed 2026-12-25 12:28:39 -05:00)*

[run-acadia-proof-scale.ps1](../../tools/run-acadia-proof-scale.ps1) generates Vfs and record-log
scale configurations, runs Apalache and exact TLC comparisons, and separately runs every existing
TLC control and baseline comparison. Vfs levels use 3 paths/3 bytes, 5/8 and 8/16; record-log
levels use 1, 2 and 3 records (11, 22 and 33 bytes). Sync, publication, append and root/descendant
rename pass at 8/16 in both checkers; publication includes two staging siblings. Framing and crash
pass at three records in both. Truncate passes Apalache at 8/16, while its exact comparison times
out at 120 seconds there and passes at 5/8. The rename interaction passes at 3/3; both checkers
time out at 5/8, and higher levels are skipped after that boundary. The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#proof-scale-sweep-retains-exact-oracles).

Verify: `pwsh tools/run-acadia-proof-scale.ps1 -Mode scale -Levels '1,2,3' -TlcScale`;
`pwsh tools/run-acadia-proof-scale.ps1 -Mode tlc -TlcTimeoutSeconds 600`.

## Moved 2026-12-25 -- Bounded-lock safety induction

### <a id="pv-2"></a>PV-2 -- Added inductive bounded-lock safety invariants and negative controls. *(completed 2026-12-25 14:03:25 -05:00)*

[BoundedLock.tla](spec/BoundedLock.tla) is typed and used directly by
[BoundedLockProof.tla](spec/BoundedLockProof.tla) in TLC and Apalache. The invariant ties acquisition
markers to call states, requires a spent stray owner in the same mode, and records pending evidence
before a new stray hold. The timeout action records its selected process so a grant mutant cannot
hide behind the state encoding. Separate controls violate holder compatibility, timeout action
evidence, stray-request evidence and the pending-acquisition transition.
[BoundedLockProofCheck.tla](spec/BoundedLockProofCheck.tla) compares the harness step to exact
`Next`. TLC checks arbitrary states at three processes (two bounded); Apalache checks arbitrary
states at eight and sixteen processes (four and eight bounded), and all four negative controls.
The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md#bounded-lock-safety-is-inductive).

Verify: `pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/BoundedLockProof.tla -Tier item -FailFast`;
`pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/BoundedLockProofCheck.tla -FailFast`;
`pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/BoundedLockProof.tla -Command check -Init ProofArbitraryInit -Next ProofNext -Invariant ProofInvariant -Length 1 -Config crates/acadia/spec/BoundedLockProof-Scale-16.cfg -HeapGB 4`.

## Moved 2026-12-26 -- Staging leftovers and synced renames

### <a id="pv-333"></a>PV-3.3.3 -- Let client renames use staging names, cleared staging on a parent sync and added `SyncedRenameSurvives`. *(completed 2026-12-26 12:23:53 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#staging-leftovers-are-a-prior-durable-state).

### <a id="pv-331"></a>PV-3.3.1 -- Proved every crash state total on Paths with each node from CrashNodes, and removed those asserted conjuncts. *(completed 2026-12-26 16:17:19 -05:00)*

The recursion lemma is proved generically in
[VfsDurabilityCrashTheorems.tla](spec/VfsDurabilityCrashTheorems.tla); the decision text is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#tlaps-proof-gate-and-supported-recursion).

### <a id="pv-332"></a>PV-3.3.2 -- Derived the sync, publication and rename crash choices and NodeShape preservation, and removed those asserted conjuncts. *(completed 2026-12-26 16:32:56 -05:00)*

The lemmas are in [VfsDurabilityCrashTheorems.tla](spec/VfsDurabilityCrashTheorems.tla); the append
choice's derivation moved into PV-3.3.6 because its tail bound needs sequence typing.

### <a id="pv-334"></a>PV-3.3.4 -- Assumed moves describe real renames and derived RenameMoveStep from Move, removing its asserted conjunct. *(completed 2026-12-26 20:05:18 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#move-descriptions-describe-real-renames).

### <a id="pv-335"></a>PV-3.3.5 -- Proved the proof typing invariant and NodeShape always, and proved the synced-file and publication theorems from Spec. *(completed 2026-12-26 20:42:18 -05:00)*

The typing invariant replaces `TypeOK` as a proof hypothesis; the decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-proofs-type-the-state-with-their-own-invariant).

### <a id="pv-336"></a>PV-3.3.6 -- Proved rename and append induction, derived the append crash outcomes and removed their asserted conjunct, and proved the rename and append theorems from Spec. *(completed 2026-12-26 23:15:21 -05:00)*

Checking the append invariant against moves found a defect in it and one in the model; the
decisions are
[DESIGN-NOTES.md](DESIGN-NOTES.md#append-and-rename-proofs-rest-on-recorded-sync-facts) and
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-carried-durable-entry-keeps-its-sources-identity).

### <a id="pv-33"></a>PV-3.3 -- Proved the synced-file, publication, rename and append theorems from Spec for every instance, with nothing asserted in Crash or Move. *(completed 2026-12-26 23:15:21 -05:00)*

Delivered by PV-3.3.1 through PV-3.3.6 above; the proof modules are listed in
[DESIGN-NOTES.md](DESIGN-NOTES.md#tlaps-proof-gate-and-supported-recursion).

### <a id="pv-341"></a>PV-3.4.1 -- Proved the parser's closed form: the first n bytes of a history's frames parse to its first n div 11 records, ok at a frame boundary and torn otherwise. *(completed 2026-12-26 23:58:53 -05:00)*

The proofs are in [RecordLogRecursionTheorems.tla](spec/RecordLogRecursionTheorems.tla) and
[RecordLogParserTheorems.tla](spec/RecordLogParserTheorems.tla); the decision text is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#tlaps-proof-gate-and-supported-recursion).

## Moved 2026-12-27 -- Record log configuration assumptions

### <a id="pv-342"></a>PV-3.4.2 -- Assumed payload tokens and a file-size bound on configured values, and proved the record log's Vfs instance meets every Vfs assumption. *(completed 2026-12-27 09:55:34 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-record-log-states-its-tokens-and-file-size); the proofs are in
[RecordLogInstanceTheorems.tla](spec/RecordLogInstanceTheorems.tla).

### <a id="pv-343"></a>PV-3.4.3 -- Proved every record step is a Vfs step or leaves the Vfs state unchanged, and carried the Vfs invariants and the append crash fact to the record log. *(completed 2026-12-27 12:19:24 -05:00)*

The proofs are in [RecordLogVfsTheorems.tla](spec/RecordLogVfsTheorems.tla); the approach is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#tlaps-proof-gate-and-supported-recursion).

### <a id="pv-344"></a>PV-3.4.4 -- Proved the record log's phase shape inductive over every record action, and `TornTailState` always. *(completed 2026-12-27 13:36:04 -05:00)*

The proofs are in [RecordLogShapeTheorems.tla](spec/RecordLogShapeTheorems.tla); the shape is the proof's
crash invariant in place of `CrashInvariant`, which TLC still checks, per
[DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-proofs-rest-on-the-phase-shape).

### <a id="pv-345"></a>PV-3.4.5 -- Proved `CrashPrefix`, `TornTailRecognized`, `OpenCutsTorn`, `OpenNamesFile` and `ClearDurable` from `Spec` with no seeded fault. *(completed 2026-12-27 14:31:21 -05:00)*

The proofs are in [RecordLogClientTheorems.tla](spec/RecordLogClientTheorems.tla); the decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-client-theorems-assume-no-seeded-fault).

### <a id="pv-34"></a>PV-3.4 -- Proved the record log's framing, its Vfs instance and its client theorems, crash prefix included, from `Spec`. *(completed 2026-12-27 14:31:21 -05:00)*

Delivered by PV-3.4.1 through PV-3.4.5 above. The induction rests on the phase shape rather than
`CrashInvariant`, per [DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-proofs-rest-on-the-phase-shape).

### <a id="pv-3"></a>PV-3 -- Proved the durability and record-log theorems with TLAPS for every instance, behind a strict proof gate. *(completed 2026-12-27 14:31:21 -05:00)*

Delivered by PV-3.1 through PV-3.4; the gate and the proof modules are described in
[DESIGN-NOTES.md](DESIGN-NOTES.md#tlaps-proof-gate-and-supported-recursion).

## Moved 2026-12-27 -- M3P inductive invariants and proofs complete

### <a id="pv-31"></a>PV-3.1 -- Installed pinned TLAPS in WSL and added a strict proof gate with pass/fail fixtures. *(archived 2026-12-27 with M3P)*

The gate is [tools/run-tlaps.ps1](../../tools/run-tlaps.ps1); the decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#tlaps-proof-gate-and-supported-recursion).

### <a id="pv-32"></a>PV-3.2 -- Proved Vfs domain and action facts, named truncate safety, and record checksum/tail facts. *(archived 2026-12-27 with M3P)*

The record tail fact it proved was later replaced, when `RawTorn` was stated on frames, per
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-torn-record-file-is-stated-on-its-frames).

## Moved 2026-12-28 -- MemFs case modes

### <a id="cn-1"></a>CN-1 -- Recorded the Windows BMP upcase table and added its Windows-only generator and lookup. *(completed 2026-12-28 02:38:17 -05:00)*

The lookup is [case.rs](src/case.rs); the packed runs are in
[windows_upcase.rs](src/case/windows_upcase.rs), generated by
[gen-windows-upcase.ps1](../../tools/gen-windows-upcase.ps1). The source and packing are recorded
in [DESIGN-NOTES.md](DESIGN-NOTES.md#windows-bmp-upcase-is-recorded-as-non-overlapping-runs).

### <a id="cn-2"></a>CN-2 -- Added the fixed case-insensitive MemFs mode, spelling-preserving lookups and in-place renames, and durable spelling recovery. *(completed 2026-12-28 02:57:31 -05:00)*

The constructor is `MemFs::new_case_insensitive`; the default remains sensitive. Names retain
their spelling separately from their comparison key, including in the durable tree and snapshots.
Coverage is in [mem_case.rs](src/tests/mem_case.rs).

### <a id="cn-3"></a>CN-3 -- Identified durability-trace paths by backend case comparison and replayed spelling-only renames in place on MemFs and Windows OsFs. *(completed 2026-12-28 03:10:43 -05:00)*

Both trace formats record `Rename` for one existing model path; it is not a configured move.
The MemFs and Windows OsFs tests replay it and later operations under both spellings against TLC.
The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#spelling-only-renames-are-one-path-in-durability-traces).

## Moved 2026-12-29 -- M3E trace checking at full scale

### <a id="mr-25"></a>MR-2.5 -- Built trace tables once per TLC run: constant caching on every launch, a sorted parent search, one-pass header checks. *(completed 2026-12-29 14:14:45 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#trace-tables-are-built-once-per-tlc-run).

### <a id="mr-26"></a>MR-2.6 -- Computed the durability contract's path relations per use, so TLC no longer rebuilds them inside MemFs's contract instance. *(completed 2026-12-29 16:16:02 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-contract-computes-path-relations-per-use).

### <a id="mr-27"></a>MR-2.7 -- Encoded MemFs's carried snapshots sparsely, so a state grows with the snapshots in flight rather than Paths x Paths. *(completed 2026-12-29 19:07:36 -05:00)*

The decision is in [DESIGN-NOTES.md](DESIGN-NOTES.md#carried-snapshots-are-sparse). The
encoding is a renaming of states: every MemFs configuration kept its outcome, and its distinct-state
count where that count does not depend on worker scheduling. With it, the full 25,709-event MemFs
trace on the 7,138-path header checks end to end, which it could not before.

### <a id="mr-28"></a>MR-2.8 -- Exported long automatic traces and checked them in a resumable, checkpointed run, [run-mr2-durability.ps1](../../tools/run-mr2-durability.ps1). *(completed 2026-12-29 20:23:13 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-full-durability-run-checks-long-traces-outside-the-tests).
A run over `canopy_m3` stopped its three long checks at their checkpoints on the marker and
resumed them from those checkpoints on the next invocation.

### <a id="mr-29"></a>MR-2.9 -- Decoded MemFs values and zero fills without per-byte recursion, which overflowed TLC's stack. *(completed 2026-12-29 20:23:13 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-value-decoding-is-not-deeply-recursive).

### <a id="mr-211"></a>MR-2.11 -- Recorded adjacent appends to one file as one event and shrank the dribbled-ingest test to a 4,099-byte body. *(completed 2026-12-29 21:44:31 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#an-append-extends-the-write-it-follows). The dribbled-ingest test
now records 85 events with every trace selected and its trace passes the MemFs model.

## Moved 2026-12-30 -- M3E full-run supervision

### <a id="mr-215"></a>MR-2.15 -- Killed full-run checks that outlast a stop or a check timeout, and checked traces past TLC's checkpoint level limit without checkpoints. *(completed 2026-12-30 10:48:21 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-full-run-check-that-will-not-stop-is-killed).

### <a id="mr-216"></a>MR-2.16 -- Rewrote the predicates a step evaluates under a quantifier so TLC does not fork on them. *(completed 2026-12-30 16:22:22 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-step-never-forks-on-a-state-predicate). `CrashOutcomeWith`'s
per-path data check and the per-pair parent check in `Move`, in MemFs and in the contract, are
written as implications. The audit found no other disjunction under a quantifier that a step
evaluates as part of the step: the rest sit in `IF` conditions, set and function constructors,
`CHOOSE` bodies, invariants and temporal properties, all evaluated as values. `SyncedMatches` was
on the list of known cases but is reached only inside `ContractMatches'`, which TLC evaluates as a
value; a revert probe confirmed it does not fork, so it is unchanged. The regression test
`a_crash_outcome_over_many_directories_is_checked_without_forking` stalls when the old
`CrashOutcomeWith` check is restored, and the canopy crash-boundary trace whose step stalled for
hours now reaches its crash outcome in seconds, where MR-2.17's missing event rejects it.

### <a id="mr-217"></a>MR-2.17 -- Recorded the creation of a lock's file in MemFs's durability trace. *(completed 2026-12-30 16:46:08 -05:00)*

`create_if_absent` in [locks.rs](src/mem/locks.rs) records a `CreateFile` with empty contents, as
`write` does for a new file. The test `opening_a_lock_records_the_creation_of_its_file` fails
without it and, with it, has TLC accept a trace in which a lock's file is created, its parent is
synced and a crash keeps it. The canopy crash-boundary trace that a missing creation made TLC
reject is the case it covers: a store's lock file is its first file, and its crash outcome named
it with no recorded creation. With this and MR-2.16, canopy's four `*_then_keeping_unsynced_changes_*`
crash-boundary tests, run with every trace selected and TLC required, have every trace accepted,
each in seconds; before, their crash steps did not finish.

### <a id="mr-218"></a>MR-2.18 -- Recorded every kept file's bytes in a crash outcome, a file without durable bytes as empty. *(completed 2026-12-30 21:29:56 -05:00)*

A policy that loses everything is resolved as the default crash, which keeps only synced bytes, but
is still recorded as a crash outcome, so a kept file that was never synced was recorded with no
data. `crash_after` in [durability_trace.rs](src/mem/durability_trace.rs) now records the bytes of
every file in the outcome's tree, reading a missing entry as empty. The test
`a_crash_outcome_records_a_kept_file_without_durable_bytes_as_empty` fails without it. Canopy's
two record-log tail tests, whose four traces the full run rejected, have every trace accepted with
every trace selected and TLC required.

## Moved 2026-12-31 -- M3F trace checking that costs what a step does

### <a id="tc-1"></a>TC-1 -- Read a directory sync's per-child base snapshot without building it. *(completed 2026-12-31 13:40:08 -05:00)*

`BaseNonEmpty` and `BaseEntry` in [MemFsDurability.tla](spec/MemFsDurability.tla) answer what
`BaseForChild` built a whole subtree snapshot to answer; a durable subtree is never empty, since it
names the child itself, and its entry at a path is the durable entry there. A sync consulted the
base for every path below each child, so it cost the square of the subtree. The milestone
closures `MemFsDurability-Finite`, `MemFsDurabilityOutcomes`, `MemFsDurabilityOutcomes-Names` and
single-worker `MemFsDurabilityQuotient-Three` keep their recorded distinct-state counts, every
affected item-tier configuration keeps its outcome, and `MemFsDurability.cfg` keeps its count on
one worker (its count varies between multi-worker runs, before and after). On the first 2,000 events
of the longest canopy trace the check fell from 20 min 11 s to 15 min 45 s: the quadratic cost sat
in a few early syncs of large directories, and per-path work over the whole namespace remains.

### <a id="tc-2"></a>TC-2 -- Made MemFs's per-path work in a step constant. *(completed 2026-12-31 14:07:29 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-steps-per-path-work-is-constant). A directory sync finds the
child above each path by that path's ancestors (`ChildToward`); the default crash, the recorded
crash outcome and the move take their namespace aggregates as operator arguments or constant
tables. The first 2,000 events of the longest canopy trace check in 5 min 47 s, from 15 min 45 s
after TC-1 and 20 min 11 s before it. The milestone closures keep their recorded distinct-state
counts and every affected item-tier configuration keeps its outcome. The contract's own move still
searches a move's pairs for each path, which costs the namespace times the pairs of a directory
move; it is in TC-3's scope, since changing it changes TLAPS-proved definitions and the contract,
reached through an `INSTANCE`, cannot use a constant table.

### <a id="tc-4"></a>TC-4 -- Checked a family of traces that share a history in one TLC run, as a tree. *(completed 2026-12-31 14:21:44 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#traces-that-share-a-history-are-checked-as-one-tree).
[MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla) consumes an event's successors (`next`,
`end`) and prints each member end it reaches; [family.rs](src/model_trace/family.rs) merges members
as a trie and renumbers a later member's path whose parent conflicts; the test harness's
`validate_durability_family` checks a tree without the postcondition, and checks any member whose
end was not printed on its own. Revert probes: without the end print the family checks reach no
end; without renumbering the family misses an end its member reaches alone. The linear
`MemFsDurabilityTrace` configurations keep their outcomes.

### <a id="tc-5"></a>TC-5 -- Validated exported traces by family in the full durability run. *(completed 2026-12-31 14:35:19 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-full-run-checks-families-of-traces).
[run-mr2-durability.ps1](../../tools/run-mr2-durability.ps1) groups pending traces that share
`-FamilyMinShared` leading events (100 by default) through the new `acadia-trace-families` binary
over [family.rs](src/model_trace/family.rs)'s `group` and `merge`, checks each family as one job on a
worker per member up to `-Jobs`, records each member whose end was printed, re-checks the others
alone, and reports a member missed by a completed family that passes alone as a merge defect.
Exercised on a hand-built run directory: a two-member family and a lone trace passed; a
three-member family with one tampered member accepted the other two and rejected the tampered one
when checked alone; a probe that dropped one printed end produced the merge-defect report; and a
family stopped at a checkpoint resumed and accepted both members, one of whose ends was printed
before the stop.

### <a id="tc-31"></a>TC-3.1 -- Checked traces against fast restatements of the contract's directory sync and move. *(completed 2026-12-31 15:46:42 -05:00)*

The decision and its measurements are in
[DESIGN-NOTES.md](DESIGN-NOTES.md#traces-check-the-contracts-sync-and-move-through-restatements).
[VfsDurabilityFast.tla](spec/VfsDurabilityFast.tla) restates `SyncDir` and `Move` over the paths
each can change; [MemFsDurabilityTrace.tla](spec/MemFsDurabilityTrace.tla) instantiates it beside
`Vfs`; the configurations acadia's test harness writes override the two actions with it, and the
spec's main trace and move control have fast variants. The four
[VfsDurabilityFastCheck.tla](spec/VfsDurabilityFastCheck.tla) configurations come out as required,
and revert probes -- no walk below a hiding child, a move that leaves its placed paths out -- each
fail the agreement property they target. Every `MemFsDurabilityTrace` configuration and acadia's
durability tests come out as before.

### <a id="tc-32"></a>TC-3.2 -- Proved with TLAPS that the fast directory sync and move are the contract's. *(completed 2026-12-31 16:12:20 -05:00)*

[VfsDurabilityFastTheorems.tla](spec/VfsDurabilityFastTheorems.tla) proves, under `VfsDomains`
(which `DomainsAlways` shows every behaviour keeps), `SyncDirFastIsSyncDir` and `MoveFastIsMove`:
each restatement holds of exactly the steps its contract action holds of. The proof shows each
patched function equal to the contract's construction by the per-path fact that outside the
patched set the body returns the current entry. The sync's case needed a hiding child to be one
of the synced directory's children, which rests on two contract assumptions now named,
`PathsPositive` and `ParentTableDomain`; no definition changed. The module is in the TLAPS
registry, and the whole registry proves in strict mode. Emptying the hidden set in the
restatement, as a revert probe, leaves one obligation unproved.

### <a id="tc-33"></a>TC-3.3 -- Built MemFs's table of subtrees down its table of children. *(completed 2026-12-31 17:41:10 -05:00)*

`BelowOf` in [MemFsDurability.tla](spec/MemFsDurability.tla) is built by `BelowRec`, a root and
its children's subtrees, rather than by testing every path's ancestors for each root. The longest
canopy trace's startup goes from 7:05 to 5:54 and the head window's from 2:25 to 1:20
([DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#where-a-long-traces-steps-spend-their-time)). The
milestone closures keep their recorded distinct-state counts -- `MemFsDurability-Finite`,
`MemFsDurabilityOutcomes`, `MemFsDurabilityOutcomes-Names`, single-worker
`MemFsDurabilityQuotient-Three` -- and every `MemFsDurabilityTrace` configuration comes out as
before. `DirectChildrenOf` stays a scan of every path for each parent: no general form is faster
without an order on the paths, and a substituted header-built table is not cached by TLC.

### <a id="tc-34"></a>TC-3.4 -- Made MemFs's inode collection read the successor's inodes once per step rather than once per inode. *(completed 2026-12-31 22:09:39 -05:00)*

The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-primed-aggregate-is-bound-as-a-value), which supersedes in
part [A step's per-path work is constant](DESIGN-NOTES.md#a-steps-per-path-work-is-constant).
Ablation from a checkpoint at event 29,060 of the longest canopy trace showed the cost was not
`Keep`'s function over every inode but TLC re-evaluating its primed `used` argument for each
inode; `Keep` now binds it as a value, and that checkpoint steps at about 233 a minute against
about 113. The item's second part, confining MemFs's directory sync to the paths it can change,
was built and measured at the same checkpoint and gained nothing measurable, so it is not kept
([DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#a-primed-aggregate-is-bound-as-a-value)). The
milestone closures keep their recorded distinct-state counts, every `MemFsDurabilityTrace`
configuration comes out as before, and acadia's durability tests pass. The trap is recorded
beside the other TLC cost rules in
[tla.instructions.md](../../.github/instructions/tla.instructions.md).

### <a id="tc-6"></a>TC-6 -- Ran the full durability run on canopy's suite and recorded its cost beside the 39-hour baseline. *(completed 2027-01-01 14:00:38 -05:00)*

The run and its measurements are recorded in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#the-full-durability-run-after-the-restatements-and-families),
as a dated observation rather than in the families decision, since a committed decision is not
edited. All 926 traces passed, with no timeout and no merge defect, in 4 hours 12 minutes on six
jobs, reserving 15.1 hours of worker time against the baseline's 39 of single-worker time. The
largest family and the longest trace, run one after the other, set the wall time; scheduling them
side by side is TC-8, and a slowdown with the age of a long check's process, seen while measuring
TC-3.4, is TC-9. The first attempt at this run failed in collection on a progress file Windows
would not let be replaced, fixed in `da94607` before the run that is recorded.

### <a id="tc-7"></a>TC-7 -- Decided that the restated sync and move stay a trace-checking path beside the contract's own. *(completed 2027-01-01 14:17:52 -05:00)*

The decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-restated-sync-and-move-stay-a-trace-checking-path): the
contract keeps its whole-function `SyncDir` and `Move`, trace checking keeps taking
`VfsDurabilityFast`'s restatements, and the TLAPS proof and the TLC agreement check keep the two
equivalent. Nothing is deleted.

## <a id="m3f"></a>Moved 2027-01-01 -- M3F trace checking that costs what a step does

### <a id="tc-8"></a>TC-8 -- Scheduled full runs without waiting for a family to fill every slot. *(completed 2027-01-01 17:16:27 -05:00)*

The queue orders by longest behaviour, starts families on available slots, leaves one for pending
single work when possible and scans past a head that cannot fit. A checkpoint fixes its workers;
a fresh deep family with eight or more members waits for two slots when the run has them, so it
does not get stuck on one after larger work ends. The scheduler and its regression cases are
[Mr2Queue.ps1](../../tools/lib/Mr2Queue.ps1) and
[check-mr2-queue.ps1](../../tools/check-mr2-queue.ps1). The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-full-run-never-waits-for-a-family-to-fill-every-slot).

### <a id="tc-9"></a>TC-9 -- Restarted long checks after a sustained rate decline from a completed checkpoint. *(completed 2027-01-01 17:16:27 -05:00)*

The prior comparison at event 29,060 showed a fresh process stepping about twice as fast at the
same events; the cause was not identified. The supervisor compares a current ten-minute window
with the prior fifteen-to-thirty-minute one, requests one checkpoint restart per invocation when
three spaced samples stay below half, and preserves checkpoint workers and printed ends. The
final run did not need a restart. The helper and its cases are in
[Mr2Progress.ps1](../../tools/lib/Mr2Progress.ps1) and
[check-mr2-queue.ps1](../../tools/check-mr2-queue.ps1). The decision is in
[DESIGN-NOTES.md](DESIGN-NOTES.md#long-checks-restart-after-a-sustained-rate-decline).

### <a id="tc-10"></a>TC-10 -- Grouped short traces that share a fixture at a relative threshold. *(completed 2027-01-01 17:16:27 -05:00)*

[family.rs](src/model_trace/family.rs) groups short traces when they share at least three quarters
of their shortest member and at least twenty events (or the configured threshold if smaller).
Groups spanning more than twice the shortest member still require the fixed threshold, so short
traces cannot widen a long fixture on a generic prefix. The 352 prepare-tail traces formed one
5,372-event family and passed in 161 seconds. The final run is recorded in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md#m3f-final-durability-run).
