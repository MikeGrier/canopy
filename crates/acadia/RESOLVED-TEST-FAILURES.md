# Resolved Test Failures

## Resolved 2026-11-19 07:23:17 -05:00 -- Windows notification deadline assertion treated a permitted early hint as a failure

The Windows `OsFs` oplock path may ring after an unrelated handle breaks the native lock, even while the published modification count remains unchanged. The public notification contract permits an early hint because the caller samples again. The original deadline test asserted the stronger poller-only property on that native path, so a permitted hint failed the suite intermittently.

The deadline-bound assertion now runs over the explicit polled factory. A separate default/native test accepts an early hint only after resampling the unchanged count, preserving the actual product contract while making the suite deterministic.

Original unresolved entry:

> ## `tests::coord::notify::a_registration_rings_when_its_deadline_passes_and_not_before` rang early once, 2026-11-18
>
> Observed once in a run of the `tests::coord` suite on Windows while the eighth review's fixes were made; it passed alone and in two further runs of the same suite. The failure message names a ring before the deadline; which backend and implementation it came from was not captured.
>
> A registration rings early only when its participant's sample differs from the value it registered with, or the sample fails. Nothing moves the count in this case. The suspected cause is the Windows oplock path over `OsFs`: another process opening the count file, such as a scanner, breaks the lock, and the settling samples then ring at their last step. The contract allows a ring the count did not cause, since the caller samples again; if that is the cause, the test's assertion is stronger than the contract on that path. Not yet reproduced or confirmed.

## Resolved 2026-12-10 11:34:50 -05:00 -- A timed-out bounded wait's request may hold the lock briefly on Unix, and the test asked for more than the contract gives

On Unix a timed-out bounded wait's kernel request stays queued, and a grant that reaches it after
every waiter has gone holds the lock for no caller until the worker releases it at once. The test's
immediate `Waiting::Never` call could land in that window. `WaiterQueue.tla` reaches the sequence
(`Witness_ANonWaitingCallMeetsAnUnclaimedGrant`). The engineer chose to state the hold rather than
eliminate it, which Unix cannot do within a deadline: `BoundedLock.tla` and the `Waiting::Until`
and `Vfs::lock_until` docs now describe it (DESIGN-NOTES.md
[A timed-out wait's request may hold the lock for no caller](DESIGN-NOTES.md#a-timed-out-request-may-hold-for-no-caller)).
The test, and the cross-process test with the same shape, now let in a `Waiting::Wait` call within
a bound; each passed 50 runs in a row on Linux.

Original unresolved entry:

> ## 2026-12-09 -- `a_bounded_exclusion_wait_times_out_holding_nothing` fails intermittently on Linux
>
> `tests::coord::exclusion::a_bounded_exclusion_wait_times_out_holding_nothing` panics at
> [exclusion.rs](src/tests/coord/exclusion.rs) line 97, "nothing was retained: WouldWait", on Linux
> through WSL: after a bounded `acquire` times out and the holder releases, an immediate
> `acquire(Waiting::Never)` still finds exclusion held.
>
> - **Not caused by the change under test.** Found while verifying the `Vfs::copy_file` item. Run
>   alone, it failed twice on the working tree with that change, then passed; on a clean worktree at
>   `70be3ff`, without the change, it passed once and then failed. It passes on Windows.
> - **Probable cause, not established.** On Unix a bounded wait shares one kernel lock wait per lock
>   among the process's bounded waiters (DESIGN-NOTES.md "A bounded lock wait is a separate
>   acquisition mode"). A waiter that times out removes itself, but the kernel wait continues, and it
>   can take the lock as soon as the holder releases it, before it sees that no waiter is left and
>   releases it in turn. The test's next non-waiting acquisition can land in that window. If so, the
>   contract that a timed-out acquisition "fails without leaving a hold" holds only eventually on
>   Unix, and either the test or the waiter needs to change.

## Resolved 2026-12-10 14:24:11 -05:00 -- Concurrent name-map openers mistook a newly created map for a native alias

`ComponentDirectory::open` validated control metadata before taking the permanent resolver lock.
Two openers could therefore use directory snapshots from different times while one created
`.names.csv`: the other had an entry set without the map, `exists` found the new exact entry, and
`entry` labelled it a native alias. Control metadata is now validated only after the resolver lock
(or by a caller that already holds it), and `entry` refreshes the directory snapshot when a missing
exact entry is present through `exists`. A still-absent exact entry remains a native-alias refusal.
A unit test creates an exact entry after the first snapshot, and an on-both test keeps control-name
case aliases refused. The formerly intermittent test passed 200 consecutive runs on Linux through
WSL; Acadia's full 688-test unit suite and 7 doctests passed on Windows.

Original unresolved entry:

> ## 2026-12-10 -- `concurrent_openers_preserve_every_row` fails intermittently on Linux
>
> `names::tests::concurrent_openers_preserve_every_row` panics on Linux through WSL: one of the four
> concurrent openers' `ComponentDirectory::open(fs, parent).unwrap()` ([tests.rs](src/names/tests.rs)
> line 136) gets `VfsError { kind: InvalidInput, op: "component_names", path: "/data/.names.csv",
> message: "native alias without an exact directory entry" }`.
>
> - **Not caused by the change under test.** Found by the full Linux run verifying the bounded-wait
>   item. It failed 4 of 100 runs on the working tree and 30 of 200 on a clean worktree at
>   `70be3ff`, without that change. It passes on Windows.
> - **Probable cause, not established.** `entry` in [names.rs](src/names.rs) treats a name that is
>   missing from a directory listing taken earlier, but that `exists` then finds, as a native alias.
>   Another opener creating `.names.csv` between the listing and the check produces the same
>   observation.
>
> Scheduled as [concurrent-name-openers-race](COMPLETED-CHECKLIST.md#concurrent-name-openers-race).

## Resolved 2026-12-21 14:46:20 -05:00 -- The timed-out bounded wait failure returned when acadia was imported from `mikegrier/coord`'s last commit

The failure was the one resolved on 2026-12-10 above. It returned because acadia was first imported
onto `main` from `mikegrier/coord`'s last commit, which predates that resolution; the work of
2026-12-10 was left uncommitted, in the stash `coord full worktree before
mikegrier/tla-model-first`. Importing acadia from that stash restored the corrected coordination
and cross-process tests, which let in a `Waiting::Wait` call within a bound as
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-timed-out-request-may-hold-for-no-caller) specifies.
On Linux (WSL) the coordination test then passed 30 runs in a row and the cross-process test 20.

Original unresolved entry:

> ## `tests::coord::exclusion::a_bounded_exclusion_wait_times_out_holding_nothing` fails intermittently on Linux, 2026-12-21
>
> Observed on WSL2 Ubuntu while importing acadia from `mikegrier/coord` onto `main`; the Linux code
> is byte-identical to that branch's, so the failure predates the import. It failed once in a full
> `cargo test -p acadia` run and 9 of 20 times run alone. It passes on Windows.
>
> Every failure is the final assertion: after a bounded `acquire` times out against a holder and the
> holder drops its exclusion, the waiter's `acquire(Waiting::Never)` returns `WouldWait` rather than
> a grant. The suspected cause is `src/os/unix_wait.rs`: a bounded Unix lock wait is served by an
> `acadia-bounded-lock` worker thread blocked in the kernel, which is still waiting when its caller
> times out, takes the lock once the holder releases, and only then gives it up -- so for a moment
> the lock is held for no caller. Not yet confirmed. Tracked by `BLW-1`.
