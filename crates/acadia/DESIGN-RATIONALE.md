# acadia design rationale

## Discovery inspection

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Recovery discovery lends a
read-only inspection". A caller that reads records after discovery returns cannot know whether
a writer acquired exclusion between those reads. A callback inside the probe preserves the
existing observation boundary without changing ownership, generations or recovery state.
Exposing a bookkeeping-bearing writer hold for diagnostics would instead alter the state being
diagnosed. The inspection is skipped wherever no free probe exists.

## Alternate process factory

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Test support supplies a distinct
file coordination implementation". A process test needs a real second factory to demonstrate
implementation admission, not an injected mismatch error or a hand-forged reservation. The
existing alternate implementation supplies that independent identity and creation exclusion.
Keeping it behind test support leaves the canonical factory's specification unchanged.

## Incremental tier conversion

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Incremental upgrade conversion
retains the admission gate". A native blocking conversion cannot cancel between acquisitions.
An owned polling conversion keeps partial holds explicit and lets dropping it cancel promptly.
Retaining the gate in the result lets the consumer make its schema admission visible before readers
can attach. The blocking API's automatic reader reopening is a distinct contract, and its native
wait path is preserved rather than emulated by polling.

## Shared state epochs

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Shared coordination state belongs to
a live epoch". A global page-file mapping on Windows can require a privilege unavailable to an
ordinary process; a session-local name would silently isolate writers in different sessions.
An unnamed file-backed mapping makes the root's own file identify the same object without either
condition. Because the file survives mapping closure, shared liveness supplies the independent
proof of whether trusted state still has participants rather than inferring it from stored bytes.

Setup must remain held while the exclusive liveness probe becomes a participant's shared hold.
Releasing it between those events lets another initializer reset words that the first participant
is already using. Initialization failures cannot publish trust, and a later inactive retry sets a
recovery fence regardless of how much header data the failed attempt left behind. The boot record
is durable identity evidence rather than a durable copy of the shared counters.

The in-memory model exercises the same lock and epoch rules while replacing a native mapping with
owned atomic storage. The real-process check is still needed: modeled abandonment cannot establish
that the OS releases liveness when the last process dies without a destructor. This duplication
isolates the shared implementation while keeping the established file-based path stable.

## Shared writer evidence

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Shared writer holds preserve recovery
evidence". A hold has to retain its participant independently of the borrow it was acquired through,
because dropping that borrow's owner cannot end a live operation. A participant-owned resource
table makes simulated abandonment release those locks without running a clean release's metadata
updates. The next acquirer, not the dead holder, records the recovery fence.

Nested unresolved work cannot become settled solely because its outer caller reports a settled
ending. The file path's early nested return and its attempt to clear ownership after failed fence
publication both lost the evidence that other participants need. Focused controls reproduce those
failures before their repairs; the shared implementation preserves the same owned guarantee.
Retaining ownership when the filesystem cannot publish a fence trades an unnecessary recovery for
never silently admitting ordinary work over an unresolved operation.

Acquire/release RMWs on the ownership word make the handoff explicit, while an acquire/release
opening count transition orders the effect that follows. No sequentially consistent operation or
assumption about how an OS lock happens to drain a CPU's buffers is needed. Counter exhaustion is
checked before effects because discovering that a closing raise cannot be represented after data
has changed would manufacture an avoidable unresolved operation.

## Shared admission membership

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Shared admission and registry retain
one resource lifetime". The trait bounds couple the planned admission and registry items:
attachments and upgrades are registrants, so an independently exposed tier handle with a dummy
registration result would assert a contract it cannot satisfy. Combining the work preserves the
owned interfaces and their failure semantics rather than treating the temporary missing half as
permission to narrow either feature.

Registry metadata belongs in the mapped state, but payload size belongs to the caller. Fresh
immutable payload files retain that arbitrary byte contract without a fixed-slot size ceiling;
the claim lock makes changing the reference and declared tiers one inspection boundary. Liveness
must begin before publishing the token or a listing could attribute a new participant's lock to
an old record. Failed updates keep the old reference, and failed first registration still marks
diagnostics incomplete because its caller can legitimately retain attachment.

Persistent epoch ordinals distinguish tokens across state recreation, while a newly minted local
model instance distinguishes copied files from the live source's atomic words. An independent
in-memory filesystem can have the same boot counter and copied instance bytes, so neither alone
is a namespace boundary. Cleanup belongs only after proving exclusive liveness: removing an old
payload under a live reader would turn maintenance into a registration failure.

## Shared whole contract

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Shared count sampling and
notifications expose the whole contract". A facet implementation cannot serve the storage engine
until its factory also satisfies creation and admission identity. Lazy initialization preserves
the nonmutating open contract, while separate creation exclusion and atomic reservation publication
arbitrate with other implementations instead of letting incompatible backends coordinate one root.

Acquire/release count RMWs state both sides of the reader's bracket without relying on syscall
side effects or sequentially consistent fences. A polling implementation meets the owned notice
contract when registrations have bounded independent backoff and no thread of their own. Keeping
its own poller isolates the shared path while the file implementation retains its native Windows
notification behavior. A callback is only a hint; native process checks pair it with a changed
mapped count so a deadline alone cannot manufacture publication evidence.

Cold epochs need non-reused generations because a consumer's cached generation must not silently
match a recreated one. Durable range reservation moves that cost to initialization and rare range
renewal, rather than fsyncing each writer handoff. Malformed reservation identity is a refusal
because inventing a new low counter would reuse values whose consumers can still remember.

The common failed-update control applies to each implementation's public registry contract. The
file path's torn in-place record made its live entry unreadable after a failure, where the shared
path retained its old immutable payload. Atomic replacement under the original claim lock repairs
the specified guarantee at the owning layer; no caller workaround or backend consolidation is needed.

## Coordination cost comparison

The canonical finding is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Coordination cost and independent
backends". Measuring raw sampling and handoff isolates the mechanism removed by mapped state;
measuring document transactions alone would let journal and filesystem syncs obscure that cost.
Alternating backend order reduces a fixed warm-cache/order advantage, while checking every
generation and count raise prevents a fast but incomplete loop from being reported as efficient.

Native Linux source, artifacts and benchmark data belong to the native checkout because a kernel
running over a Windows-backed mount is not an ext4 storage comparison. The explicit bridge root
override supplies that checkout without changing the mounted-workspace default or the current
Windows worktree. Replicated closed loops compare the mechanism under those operating conditions;
they do not bound stationary tails or justify a fairness change.

Keeping both implementations is the completed speculative path's deliberate disposition, not an
unreviewed permanent duplication. The file-based platform and its Windows notification path remain
independent baselines, while the shared path retains a distinct identity and conservative epoch
loss/recovery behavior. Mixed-implementation process refusal prevents the consumer from accidentally
coordinating one root with two mechanisms that need not exclude each other.

## Sealed native wait capabilities

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Sealed native wait capabilities on
both platforms". I/O safety keeps a borrowed descriptor open but does not prevent safe code from
reading or writing it. Linux cannot narrow an eventfd duplicate to wait-only kernel rights, so
matching Windows' unsafe profile requires an owned opaque type rather than returning BorrowedFd
from a safe accessor. Even Debug must hide the numeric identity because RawFd is an integer.

Safe waits and a sealed epoll-service watch perform their own internal borrow, while custom
integration uses an explicit unsafe extraction with the no-mutation contract. The duplicate's
lifetime is independent of the original owner, and clones share its ownership. Existing unsealed
owner APIs remain available: sealing the consumer's view does not collapse the platform layer or
pretend it protects against a caller that already owns an unsealed alias.

## The shared implementation's step hook

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "The shared implementation announces
its steps to a test-support hook". canopy's replay could not see the shared implementation's steps
any other way: they change atomic words and make no filesystem call. A hook through which each
step announces itself, compiled only with `test-support`, was chosen over bridging only the
file-based implementation, which would leave the shared one held to no model, and over running
each coordination call whole, which would hide every interleaving within a call. A factory of
hooked participants beside the ordinary one keeps `SharedFactory` a unit value that can be copied,
as its callers use it. The reading of the words takes no lock so that it changes nothing the
replay compares, and in particular holds no liveness, which would keep an epoch alive that the
model lets end.

## A finite path model carries the durability facts MemFs must preserve

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "MemFs durability reference and
replay". The prior differential oracle compared optimized delta directory sync with full
reconciliation, but both paths shared the same in-memory durable-tree bookkeeping. It therefore
could not independently say that a carried directory, an unnamed nested directory or a crash after
one parent sync produced the intended result.

The reference keeps names and bytes as separate facts and assigns file inodes explicitly. That
small abstraction is the mechanism needed by every named defect: a durable name can survive with
empty file data, a rename can leave the same inode under two names, and a directory snapshot can
outlive its path in a live tree. Modeling the whole MemFs implementation as nested Rust maps would
turn the TLA+ file into an implementation copy and make a shared mistake harder to see.

A carried snapshot is retained as flat path-indexed data because the contract question is which
durable entries survive each sync and crash. The scripted scenarios are witnesses for the four
historical failures, while the smaller unrestricted model explores create, write, remove, sync,
rename and crash combinations around the file-alias shape. Controls break one durability promise at
a time, and the Rust bridge checks the same final projections against MemFs while auditing inode
reference counts after every replay step.

## Directory removal belongs in the durability reference

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "MemFs directory removal in the
durability reference". The reference's first form had only an empty-directory removal, and that
action left carried snapshots in place, while `MemFs` drops them on both removals. Recursive
removal was covered by `MemFs` unit tests and by the differential oracle against full directory
reconciliation, but both of those share `MemFs`'s own bookkeeping, so neither could say
independently that a directory recreated after removal starts empty.

Modeling recursive removal as repeated empty-directory removals was rejected: it would hide the
single-step contract that `remove_dir_all` provides and would need a deeper step bound to reach the
same states. The scenarios recreate a directory that arrived by a move because a move is what
leaves a carried snapshot at that path; a directory created in place has none, and its
recreation could not tell whether removal drops snapshots.

## Abandonment waits for a change in progress rather than racing it

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Review fixes: stale staging names
and abandonment during a change". A code review found that `FileCoordination::abandon` released the
participant's locks while one of its operations could still be writing records, so a simulated
death could keep writing after another participant took exclusion -- a state no real crash
produces. Checking liveness before each write was rejected: the check and the write would still
race the abandonment. Holding the table of holds across each individual change, as the shared
implementation holds its guard, closes the window at the cost that an abandonment waits for a
change already running; a replay harness that parks such a change now fails it before abandoning.

Removing a stale staging sibling in `publish_new` was rejected for retrying under a fresh name:
the process id in the name identifies a process only within one process-id namespace, and two
namespaces sharing a filesystem could have a live publisher behind the same name.

## Lock-free sampling beside a serialized abandonment, and MemFs naming fixes

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Second review fixes: lock-free
sampling, MemFs naming and lock checks". A second code review found that serializing abandonment on
the table of holds made `alive()` -- and so every sample -- wait for a change in progress on the
same participant, breaking the sampling contract. Moving the flag out of the table into an atomic
that is written only under the table keeps both properties: checks that must be serialized with
an abandonment read it under the table, and checks that must not wait read it without.

The two MemFs naming defects were found by tracing against `MemFsDurability.tla` and reproduced
before fixing; the model already expressed both shapes, but no scenario or replay exercised them.
Each is now a scenario with a witness and a replay. The MemFs lock-check fix keeps the table for
the operation's duration rather than re-checking after the change, because a check after the
change could only report a violation, not prevent one.

## Unnamed marks carried with a snapshot rather than copied at rename

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "MemFs marks travel with what they
describe; empty lock ranges; the poller retires outside its lock". The second review's fix copied a
moved directory's marks to the destination path when the rename happened. A third review found that
this applies them too early: the destination's durable directory still holds its old contents until
the parent is synced, and a copied mark naming one of those entries unnamed deletes it on a crash
before that sync. A replay of exactly that crash failed against the copying code. Keeping the marks
beside the carried snapshot and adopting them only when the snapshot replaces the durable directory
makes the marks describe the same tree the durable directory does at every step.

A sync that keeps marks only beneath live directories was preferred over clearing marks when a
path is overwritten, because every operation that can put a file where a directory stood would
have to remember to clear them, while the sync that names the new entry already walks the children.

## Finding the store is a success of create

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "An identical creator finds the store
it asked for". Refusing an identical creator with `AlreadyCreated` made every caller that wants a
store to exist treat that error as success, and made the answer depend on timing: a creator that
looked while another was still building got a resume and then the refusal, one that looked a
moment later got the refusal directly. A distinct success outcome lets the caller tell whether it
made the store, which a caller that seeds a new store needs, without either of those costs.

Returning `Existing` from the first reading without waiting for the creation exclusion was chosen
over always waiting. Waiting would serialize every creator behind a slow creation that has already
finished for all a reader of the root can tell, and the marker's being last, with each artifact
durable before the next, is what makes the store complete; the sync of the marker is what protects
a caller from a creator that died before making it durable.

## Recognizing a publication's leftovers

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A creation's own publication leftovers
are its artifacts'". Canopy chose, with the engineer, a strict root for creation -- nothing but
creation's own entries -- over letting the caller name entries to ignore, which would have added a
predicate to `CreationPlan` and an exception to the model's notion of foreign content. The strict
rule leaves one gap: the staging sibling a crash can leave beside an artifact. Removing leftovers
before reading the root was rejected because the reading is what decides whether the root may be
touched at all; recognizing them as the artifact's keeps the reading read-only.

## Moving rather than linking a publication on Windows

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A publication is a move on Windows".
Canopy's cross-process creation tests failed in about half of runs once its marker was published
with `publish_new`: the next agent stamp could not rename over it. The engineer's first suspicion
was an open without `FILE_SHARE_DELETE`; none of ours lacks it, and a reproduction with `std::fs`
alone showed the hard link, with its staging name removed, as the trigger. Retrying the replacing
rename was rejected: it would put an unbounded wait into every replacement of a published file to
paper over the publication's shape. The hard link stays on Unix, where the link and unlink are what a
no-replace rename would be and nothing outside the process blocks them;
`renameat2` with `RENAME_NOREPLACE` is the alternative if that changes, and is not portable to
every filesystem a root may live on.

## The fourth 2026-11-17 review

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Fourth review fixes: markers, plan
names, recovery order, foreign roots and MemFs locks". The review was run by a second model over the
whole crate, and the engineer asked for each finding to be verified before it was fixed, with those
that did not verify recorded rather than changed.

- **The marker's publication moved into coordination** rather than tightening the maker's contract
  to require atomic visibility. A maker that must make its own marker atomic must know to use
  `publish_new`, and the contract's reading of a staging sibling as its artifact already belongs to
  coordination; giving the marker its own method lets coordination own both, and a maker cannot get
  it wrong. Waiting for the creation exclusion before trusting a marker was rejected because the
  writer of a torn marker may have died, which no wait repairs.
- **Case folding is the policy for every implementation and backend**, not only on Windows roots. A
  plan is data that a caller may carry to a root on another filesystem, and a plan accepted on one
  platform and refused on another would make portability depend on where it was first tested.
  Simple uppercase folding was chosen over full case folding because it maps one character to one,
  as filesystems that fold case do.
- **The vouched count was made recovery's commit point for trust** rather than reordering
  recovery to publish it last. Publishing it last was tried first, setting the fence and vouching
  the boot record before it, and canopy's replay of
  [Coordination.tla](../canopy/spec/Coordination.tla) refused it: the model never sets a fence in
  recovery, and makes the state trusted and settled in the one step that publishes the count. A
  trust read from the count record gives exactly that step. Undoing the count when a later step
  fails was rejected because an undo can fail too.
- **File participants check the reservation's implementation when they take exclusion or attach**,
  rather than requiring every caller to have called `confirm_created`: the contract's promise of one
  writer per root holds only if no capability can be had without the check. The shared low-level
  constructor was made crate-private for the same reason rather than given a check of its own.
- **The first-sample exception was documented** rather than removed by an explicit initialization
  step, which would add a call every user must make before the contract's cheapest operation, and
  rather than by eager initialization, which would make a shared participant touch a root before it
  could refuse a foreign reservation.
- **MemFs locks were keyed by file identity** because native locks belong to the open file, and a
  reference that keys them by name makes a test pass on `MemFs` that fails on the OS after a rename.
  The cost is a change in what a crash does to a lock on an erased file, which now follows the same
  rule: the lock belongs to the file, and the file is gone.

## The fifth review, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Fifth review fixes: recovery's commit
point, restart repair, foreign roots and the marker under abandonment". Five of its findings showed
fixes of the fourth review that were incomplete, each because the fix had been reasoned about from
one starting state: recovery on a root a dead holder had already fenced, a shared participant
checked when it first opened its state, and a marker made atomic without asking who may still
publish it.

- **Recovery lost its boot-record write** rather than gaining a fence of its own. Setting a fence
  at the start of recovery, so that every later step was covered, was tried on 2026-11-17 and
  refused by canopy's replay of the model, which never sets a fence in recovery. The count record
  already carries the trust, so the boot record's vouching added nothing a reader relied on.
- **The restart repair was reordered** rather than given an explicit "repair in progress" record:
  the record from another boot already is that record, provided it outlives the repair.
- **The marker's publication was handed to each implementation** rather than given a liveness
  check before and after, because only the guard `abandon` itself takes can order a publication
  with it.
- **The simple uppercase mapping is supplied by a short table** rather than a dependency. The
  standard library gives only the full mapping, and the characters whose full mapping is several
  characters are a closed set in which only the Greek letters with ypogegrammeni simple-map to
  another character.
- **`metadata` keeps following links**, because the alternative would make a store root reached
  through a link unusable, which no caller has asked for and canopy relies on.

## The sixth review, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Sixth review fixes: an unidentified
boot, inspection under abandonment, the reported fence, joining an ending epoch".

- **An inspection holds off abandonment** rather than being told afterwards that its participant
  died. The review suggested a lease that abandonment drains; the guards the implementations
  already have for changes in progress are that lease, and reusing them keeps one rule: once
  `abandon` returns, the participant does and observes nothing more. Reporting `Abandoned` after
  the inspection was rejected because the caller has already read records no probe protected.
- **A joiner that finds the model's words gone opens again** rather than treating the root as
  damaged or making fresh words as a joiner. Opening again sends it through the one path that
  decides an epoch, and the attempt cannot repeat without bound, since it repeats only when the
  last participant left, after which the next attempt finds none.
- **A vouched count without a boot is refused at its publication** rather than at recovery's
  start, so every path that would publish one meets the same refusal.

## The seventh review, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Seventh review fixes: shared discovery
probes, the fence as reported, opening under abandonment, the notification poller".

- **A shared probe** was preferred over making a contended probe read the record anyway: a writer
  holding the lock and another discovery holding it are only told apart by a lock that one of them
  takes in another mode, and the writer's exclusive lock already is that mode.
- **The fence word was split from the snapshot's `fenced`** rather than changing the snapshot,
  because the snapshot's meaning -- untrusted state counts as fenced -- is what refuses ordinary
  work, and changing it would have moved that refusal.
- **An opening mutex taken after the setup wait** keeps the design's rule that abandonment never
  waits behind a blocked initializer, which a mutex held across the wait would have broken.

## The eighth review, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Eighth review fixes: a hold from an
ended boot, the recovered count, a missing generation, mutexes free of filesystem calls".

- **The boot check on a file hold mirrors the shared participant's**, which already treats a
  participant over a simulated filesystem from an earlier boot as gone. Checking only the
  participant's abandonment flag would have left the simulated restart unable to end a holder.
- **Reading the boot outside the mutexes, not removing the mutexes,** keeps the rule that
  `abandon` waits for a change in progress; only observations, which need no serialization with
  abandonment, moved out.
- **The opening takes its mutex twice rather than across the setup wait**, which would have made
  `abandon` wait behind another participant's setup.
- **`wait_native` was narrowed rather than given a second, event-only function,** because no
  caller in the repository waits on a non-event handle through it, and keeping the wide form would
  have kept the misuse reachable from safe code.

## Three failures, two events, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Three failures, two events: a panic,
a process ending, a host restart"; the discussion is
[DESIGN-SESSION-2026-11-18-crash-kinds.md](design-sessions/DESIGN-SESSION-2026-11-18-crash-kinds.md).

- **A storage-only crash was never chosen.** "A crash loses storage and keeps locks" was a stance
  taken to make progress when `MemFs` gained locks; a day later the boot identity made the same
  crash a host restart. Together they described a host that restarts while its processes keep
  running, and three findings across the eighth and ninth reviews came from that state alone.
- **Boot checks in each coordination path** were the alternative to fixing `MemFs`. Each new path
  would have been another place to forget one, and the checks would have defended code that is
  correct on every real host against a state only the simulation could reach.
- **Keeping the crashing handle alive** would have spared the callers that reuse it, but would have
  left one view able to act across the restart.
- **Aborting in a guard dropped while unwinding** is literally a process ending, but a library would
  end its host application, and no in-process test could show the behaviour.
- **`std::panic::set_hook` and `compile_error!` under `panic = "unwind"`** were rejected: the hook is
  process-wide and not a library's to take, and the test harness needs unwinding.
- **Treating an unwinding drop as a clean release** would be safe only if every caller bracketed all
  of its work under a hold in modifications, which acadia cannot enforce.

## The ninth review, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Ninth review fixes: restart as process
end, handoff, reservations, carried sync, event and oplock capabilities". All ten findings held.

- **The first two findings were fixed at `MemFs`'s process boundary rather than in the file holds and
  registry.** A waiter and an attachment cross a restart only because the filesystem let a pre-restart
  process value act afterwards. Once `Vfs` says a restart ends that process, every consumer gets the
  rule from its backend and no path needs its own boot comparison.
- **The handoff is under the final opening guard rather than before that guard**, because the
  externally visible state is the `OnceLock`, not the local `SharedState` value. Publishing first
  makes abandonment wait for something it can then end.
- **Generation renewal compares the durable reservation with the mapped limit rather than merely
  accepting any well-formed record.** A valid lower value is still stale, and accepting it would
  reuse generations the running epoch has already handed out.
- **The carried-sync fix starts from the view an ancestor will materialize**, rather than adding a
  rollback around the durable mutation. Resolving the anchor first keeps a valid `fsync` from needing
  transactional cleanup.
- **`wait_native` is narrower than `wait_for_single_object`** by design. acadia's public name is an
  observation of a level signal; a consuming native wait remains an explicit capability in another
  layer.
- **Oplock teardown is provisioned before the oplock.** Starting a worker as a reaction to failure
  made failure of the worker itself part of the safety path. The process-wide worker removes that
  branch: if it cannot be provisioned, native registration is not used.
- **Fault replacement is bounded at the decorator boundary**, where the range's actual result length
  is known, rather than by changing whole-file `read` corruption or by making consumers defend
  against a backend that violates their contract.

## The tenth review, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Tenth review fixes: interrupted
renewal, participant boundaries and platform capabilities". All seven findings held.

- **The one-block-ahead generation reservation is recoverable because it is the only non-equal
  value that proves a completed rename.** Recovery repeats the directory sync and adopts it;
  missing, behind and arbitrary values still establish no such publication.
- **Poison handling moves outside the held-table scope rather than weakening abandonment.** A
  poisoned mutex still ends the participant, but the recovery path must not recursively acquire a
  mutex that belongs to the operation it is unwinding.
- **The participant abandonment flag is shared by the public facade and its shared state**, rather
  than copied or mirrored. This keeps creation authority, writer exclusion, registry and
  admission at one process-lifecycle boundary.
- **Teardown resources are transferred as one registration bundle**, so concurrent cancellation and
  callbacks cannot each believe they own part of the cleanup. A native registration that hands the
  callback to the poller preserves the callback rather than withdrawing it.
- **A sealed capability cannot infer Windows reset mode from the handle alone.** The safe wrapper
  therefore records provenance at construction, where `EventSignal` establishes manual reset.
- **Callback isolation follows the consumer's panic strategy.** `catch_unwind` cannot contain an
  abort, and a library must not replace the consumer's process policy with an unimplementable
  promise.
- **A crash-ended prefix represents an invariant of monotonically allocated process identities.**
  It keeps crash cost independent of how many boots preceded this one; a per-identity set is still
  needed only for death within the current boot.

## The eleventh review, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Eleventh review fixes: immutable
process views and unwind-safe native boundaries". All nine findings held.

- **A crash controller cannot change identity in place.** A mutable identity made correctness depend
  on how many `Arc` aliases happened to exist. Returning a distinct successor makes the process
  boundary explicit at the type boundary and leaves every pre-crash capability refused.
- **Fault decorators restart as decorated process views.** A fresh `MemFs` alone would lose the
  policy state that a test or witness uses, so the specialized successor copies the immutable rules
  and deterministic counters before changing only the wrapped process value.
- **Shared-state abandonment owns creation cleanup through a weak edge.** A strong edge from state
  to participant would create a cycle; a weak edge is enough because an active state always has a
  live public participant while it can own creation resources.
- **Panic cleanup lives at the guard that owns the numeric claim.** A local cleanup catch would
  serialize only one operation and still leave another path possible; the guard makes every unwind
  through registry inspection obey one release/abandonment rule.
- **Callback containment is at the native boundary.** The dependency's foreign trampoline cannot
  let user unwinds cross it, so acadia must both catch at its own scope and treat sample failure as
  a notification outcome. Merely catching the ring callback is too late.
- **A thread-pool wait remains a capability operation on the sealed value.** Exposing a raw or
  reset-mode-blind conversion would preserve less information than acadia owns. Consuming the
  sealed value into a sealed dependency target preserves its manual-reset provenance.
- **Bounded range results come from a bounded slice, not a post-allocation truncation.** Borrowing
  the selected rule removes the policy clone, and slicing the replacement before `to_vec` makes
  the result's allocation proportional to the bytes requested by the undecorated read.
- **Concurrency tests synchronize on entry, not elapsed silence.** A timeout can bound failure;
  it cannot prove that a worker crossed the contested branch whose post-wake behavior is under
  test.
- **Retry arithmetic is identical to publication arithmetic.** The retry path recognizes durable
  evidence using the same saturating operation, so the final representable block is not a special
  malformed state.

## The eleventh review follow-up, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Eleventh review follow-up: teardown
ownership and unwind containment". All eight findings held.

- **Cleanup ownership precedes user destruction.** A native callback cannot safely drop or wait on
  its own I/O object; transferring the complete bundle first removes that stack from the callback
  before a destructor can panic.
- **Claim ownership is operation-wide, not list-wide.** Registration, update and unregistration call
  the same user-controlled VFS boundary as listing, so the guard belongs to acquisition rather
  than to one caller.
- **Poller survival includes destructors, not only callbacks and samples.** The participant is an
  arbitrary dependency capability, and its `Drop` is part of the worker's reachable user state.
- **Shared opening avoids an interval with live liveness but no discoverable words.** The owner
  fields are ordered so the last state releases live liveness before its model can disappear to a
  weak-cache lookup.
- **Every native sample failure uses one policy.** Initial validation and settling are the same
  logical decision: a count that cannot be sampled must ring through a fallback path, never unwind
  through the caller or callback.
- **A test of native behavior needs a native-only observation.** A deadline or panic result alone is
  shared with the poller; the count-read absence and thread source distinguish the backend.
- **A synchronization test fails by releasing resources, not by timing out inside a scope.** The
  positive signal remains the proof, while cleanup makes a missing signal diagnostic.
- **A test fixture's reachability edge is weak when it exists only during a call.** This preserves
  re-entrancy while allowing the test to prove destruction rather than retaining it permanently.

## The final eleventh review follow-up, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Final eleventh review fixes:
temporary ownership and layer precedence". All five findings held.

- **Temporary ownership is treated as user code, even on success paths.** Moving destruction to
  a helper used only for retired registrations would have preserved the remaining early-exit
  routes. The per-value discard operation belongs to every worker-owned clone and is applied at
  each ownership transfer, rather than inferred from which branch is currently visible.
- **Destruction is sequenced after lock ownership, not wrapped around it.** Catching a panic would
  not solve a destructor that blocks trying to re-enter the same mutex. Taking values and dropping
  the guard first preserves abandonment's state transition while separating arbitrary destruction
  from participant synchronization.
- **Fault precedence belongs at the wrapped capability boundary.** A loop that replicated
  `ProcessEnded` checks in every faulted method would drift as operations were added. One hook on
  `Vfs` lets `MemFs` own its process identity and makes every decorator ask that owner before
  applying behavior of its own.
- **Native teardown and user teardown are one ordered transaction.** Running a withdrawn ring
  under native ownership relied on the publisher not meeting the registration it is withdrawing.
  Releasing native resources first lets normal and callback teardown share the same safety
  property, with callback work still transferred off its own thread.
- **Post-install sample failure is distinct from install failure.** Treating both as polling
  fallback loses the notification fact when a transient failure occurs before a one-shot fault is
  consumed. Returning to the poller is still correct when no native registration was established;
  once one exists, cleanup followed by one ring preserves the count-sampling contract and cannot
  wait silently until the deadline.

## The final review follow-up, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Final review fixes: asynchronous
delivery, complete cleanup and restart ordering". All seven findings held.

- **A completion result is not permission to run on the caller.** Native validation finishing on
  the registering stack is an installation fact only; the notification contract still owns the
  callback thread. Transferring the complete cleanup object retains one owner and chooses the
  callback environment where both native and user cleanup happen in the required order.
- **Abandonment detaches before it destructs, including during another unwind.** Catching one
  panic is insufficient if the value is still under a mutex. Ownership is first moved to detached
  locals, then each destructor runs inside an independent `catch_unwind` on the current thread.
  Rust contains that nested panic before it can escape the original unwind, so cleanup needs no
  executor startup and no ordinary ownership value is leaked.
- **A hostile panic payload belongs to the failed closure.** Rust's panic machinery owns the
  payload, but its `Drop` is arbitrary user code. Forgetting it after the invocation is caught is
  a bounded leak at a fault boundary and is preferable to letting payload destruction kill a
  process-wide worker or cross a native callback boundary.
- **Process precedence is a backend fact before argument precedence.** Raw operations check the
  process first because `FaultyFs` cannot be the first place the contract becomes true. The
  backend performs its ordinary validation afterward, so an ended view is indistinguishable to a
  caller whether it is decorated or not.
- **A restart retains one logical fault schedule, not a copied schedule.** Counters shared by the
  predecessor and successor have one total ordering. A second liveness check after arbitrary
  matching makes the counter consumption the fault operation's linearization point; an old view
  paused before it returns `ProcessEnded` and leaves the successor budget untouched.
- **A concurrency regression must clean up before proving it failed.** Waiting on a condition with
  the blocker still in scope turns a diagnostic timeout into a test deadlock. Error branches
  release that blocker first, while positive entry signals remain the proof that the tested wait
  was reached.

## Teardown availability and restart commit ordering, 2026-11-18

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Teardown availability and restart
commit ordering". All four findings held.

- **A detached map still has to be destroyed value by value.** The file registry's normal
  participant abandonment is entered from a guard's `Drop`, and may already be unwinding. Dropping
  the whole map as one expression couples all values' destructor glue. The contained per-value
  path preserves the participant's original unwind and prevents any one backend destructor from
  skipping the remaining resources.
- **A cleanup dependency discovered during unwind is already too late.** Ordinary lock values
  cannot be forgotten: they are live process-exclusion capabilities. A per-destructor
  `catch_unwind` on the existing thread handles the nested panic without allocating a new
  execution resource, so release availability is independent of thread limits and runtime
  shutdown state.
- **A liveness check is not a commit.** Running it before acquiring the fault counter permits
  restart in the gap. `commit_process` gives the backend the narrow critical section needed to
  validate process identity and consume the scheduled count as one ordered decision, while the
  predicate and observer remain outside it to preserve re-entrancy.
- **A teardown test must observe the side effect it promises.** Empty tables are not evidence
  that destructors ran, because a faulty implementation can leak values while emptying maps.
  Per-category counters prove cleanup was attempted even when each destructor then panics, and
  the test's final scrub exists only to make a failure diagnostic clean.

## The merge review follow-up, 2026-11-19

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Merge review fixes: ordinary
release and native notification hints". Both findings held.

- **Abandonment is selected by destructor failure, not only by a prior unwind.** A `VfsLock`
  destructor can be the operation that starts a panic. Its guard must therefore remove the lock,
  contain destruction, and abandon from that result; checking `thread::panicking` before the
  destructor cannot detect it. Central release helpers keep file and shared participants on the
  same rule and let multi-lock owners continue until every detached value has been attempted.
- **Native hints cannot be tested as poller deadlines.** A Windows oplock is broken by access to
  the native file, not only by the publication this crate performs. The public notification
  contract deliberately makes the notification a hint, so the native test resamples and verifies
  the count did not move. The non-early deadline assertion belongs to the polled path, whose
  only wake sources are its sample result and deadline.

## The full review follow-up, 2026-11-19

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Full review fixes: admission
liveness and worker-owned capture destruction". Both findings held.

- **A release is part of the capability transition.** Removing a gate from a participant table
  and containing its destructor can still abandon that participant. Returning the attachment or
  upgrade before observing that state would publish a capability whose claimed tiers no longer
  exist. Every transition therefore checks liveness after releasing temporary or retiring state,
  while initial acquisition errors and waiting behavior remain unchanged.
- **Callback-return containment ends at callback-owned state destruction.** A Linux worker retains
  the final entry Arc after the callback returns. If self-withdrawal removed the service's other
  references, dropping that Arc destroys user captures on the worker. Containing that final drop
  preserves the service worker; only a panic from the callback body itself follows Signal's
  existing abort policy.

## The corrected full-review follow-up, 2026-11-19

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Corrected full review fixes:
durability, cleanup and contract alignment".

- **Reviewer error and contract drift are different.** An early count hint is explicitly permitted,
  so its appearance in a review as an implementation defect was wrong. The first sentence of the
  public trigger text still implied exact causation; clarifying that sentence prevents the same
  correlation failure without changing the behavior.
- **Implicit-root file sync is a name exception with no caller action.** The model's ordinary
  file-sync rule stores bytes, while directory sync publishes names. The implicit root is special
  because the API refuses syncing it; direct children must therefore be named by their own file
  fsync.
- **A current liveness observation owns its dependent decision.** Reading boot identity and then
  consulting captured opening state splits one question into two different moments. Sampling uses
  the boot read it just made, just as snapshot does.
- **Cleanup outcome is part of registry and admission success.** A contained destructor panic is
  still abandonment. Capability-returning operations must observe it before returning, and
  destructor paths that cannot return errors must continue releasing every remaining owned lock.
- **Allocation policy is part of resource good citizenship.** `read_at` returns one owned buffer;
  reserving a file-sized sparse range through allocator overcommit is not a dependable error path.
  A stated ceiling gives callers a deterministic chunking rule.
- **A public ordering promise must be provable on every platform.** `ResetEvent` guarantees the
  reset but not a general acquire/release RMW for arbitrary consumers. The contract narrows to
  raise/wait synchronization and requires the protocol's own atomic edge where one is needed.

## UTF-8 is Acadia's logical component boundary, 2026-11-19

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "UTF-8 logical path components".
Passing `Path` or `OsStr` values directly through the contract was rejected because Unix can hold
non-UTF-8 bytes and Windows uses WTF-16, so one operation could succeed or fail according to a
backend's native string representation. That variability is implementation detail, not a storage
feature a dependent should depend on.

Changing `Vfs` path arguments themselves into a Canopy-like path type was unnecessary for this
boundary: the locator syntax is owned by the backend and is useful for absolute roots, while every
normal component can be validated identically on entry and represented losslessly as UTF-8. Keeping
`Path` also avoids coupling Acadia to one caller's hierarchy or character grammar. Creation artifact
names and directory-entry results, where Acadia owns the component abstraction directly, therefore
use `str` and `String` without loss.

Validation is performed before fault matching, so a hostile component cannot be hidden behind an
injected I/O result or consume a deterministic fault schedule. A backend must also refuse a native
directory entry it cannot encode rather than silently replace bytes. This preserves one observable
contract on MemFs and OsFs while leaving any shortening, hashing or authoritative per-directory
mapping policy to a deliberate higher layer.

## Creation marker size includes staging headroom

Hashing or truncating a marker's staging name would change how recovery associates an interrupted
publication with its target. A portable limit at plan validation keeps that association intact and
lets the caller correct an oversized marker without leaving a reservation behind.

## Extended component identity

Case folding would merge distinct caller names; normalization would do the same for a
precomposed character and its decomposed spelling. Comparing the original UTF-8 bytes keeps
both distinctions without consulting a Unicode table or the host filesystem. For example,
U+00C9, U+00E9 and the sequence U+0065 U+0301 are three independent sibling names.

## Extended component storage format v1

A deterministic lowercase direct subset keeps ordinary names readable without a first-writer
exception for case variants. Keeping the store marker literal preserves its native spelling;
other dotted names take the encoded path so they cannot impersonate control or staging files.
Full-length SHA-256 bounds the physical length without truncation. It is not a reversible
encoding or proof of ownership. Recording even direct bindings gives listing, collision
detection and interrupted creation one authority. Hex costs space compared with raw CSV text,
but makes every logical byte sequence valid field data for text readers without relying on
their handling of embedded NULs or newlines. Versioning the header lets readers refuse a
format they do not understand before mutating anything.

## Explicit selection of managed creation

An absent CSV cannot distinguish a valid raw store from lost managed metadata. Falling back
to a raw name would let managed confirmation succeed without proof of ownership. Separate
entry points avoid that inference and preserve the raw reservation and migration protocols
without changing their disk format or requiring existing stores to migrate. Raw names must
therefore be spellings Win32 returns unchanged; accepting a trailing dot, reserved device or
stream separator would let reservation, publication and confirmation disagree before any
managed mapper is involved. Managed makers cannot receive final paths because abandonment is
allowed to release their locks before an arbitrary callback returns. Attempt-private siblings
are the only isolation boundary that lets a live replacement finish without trusting stale
code to stop writing. Publication siblings and uncertain CSV entry durability are recovered
by explicit grammar and ordering, never by treating presence as ownership.

## Mapped name resolution is internal to Acadia

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "Mapped name resolution is
internal to Acadia". Exposing `ComponentDirectory` would let callers bind to the current
physical spelling, durable CSV shape or control-entry grammar even when they use only logical
names. That would turn a versioned storage implementation into a public protocol outside the
owner record that selects it. Keeping the resolver crate-private leaves `Creation`'s logical
inputs and marker semantics stable while allowing future codecs and stores to change together.

The maker's attempt-private `artifact` path is an opaque I/O target, not a resolved final name
and not a mapping capability. Its short, controlled lifetime is sufficient for artifact
publication; the final physical path remains inside coordination. Preflight and recovery still
need to recognize resolver control and staging entries, but those questions are answered inside
the component directory so creation orchestration depends on semantics rather than physical-name
classification.

## A bounded wait and its Unix waiter set

> **SUPERSEDED in part, 2026-12-10, by "A stray hold in the public contract"**
> ([below](#a-stray-hold-in-the-public-contract)). The last paragraph says `BoundedLock.tla` states
> only holding, an arbitrary grant, timeout, release and death; it now also states a refusal and
> the stray hold a timed-out request leaves, which the mechanism's grant refines.

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md) "A bounded lock wait is a separate
acquisition mode". The contract has to distinguish a deadline from a never-waiting request.
`WouldWait` means `Waiting::Never`: there was a conflict and no wait was requested. `TimedOut`
means a bounded request ran out. Looking at a wall-clock reading after the call cannot make that
distinction because the caller may be preempted before, during or after the wait. The error must
name the result itself.

The deadline is absolute so one point in time can bound a coordination operation that takes several
locks. A relative duration recalculated at every internal step would extend the operation past the
caller's bound. A timed-out upgrade leaves the caller detached because `upgrade` consumes and
releases its attachment before it begins, which is already the refusal shape of `WouldWait`.

Windows can cancel a pending overlapped lock operation, so a waiter queue there would spend a
thread and duplicate a native capability. `LockFileEx` can finish concurrently with cancellation;
keeping a successful result and returning `TimedOut` only after a completed cancellation is the
only rule that never loses a granted lock. M60-4 establishes the operation's cancellation behavior
before the rest of the Windows implementation depends on it.

No Unix lock wait has a deadline, and the rejected platform-specific alternatives do not preserve
acadia's contract as cleanly as the waiter set:

- Polling a never-waiting lock with a backoff adds kernel calls and lock-table traffic precisely
  while the lock is contended. It also loses every release to a process already queued in the
  kernel, so a bounded waiter can remain starved while work continues.
- A helper process keeps its kernel queue position but creates a process for a short bounded wait.
  It also exposes another process to host management and makes the API's resource cost difficult
  to state.
- A signal can interrupt a waiting syscall only if the library installs process-global handler
  state, ownership which must remain with the host. A private thread does not solve that problem.
- io_uring can wait for and cancel ring requests, but regular files do not expose `fcntl` or
  `flock` locking as an io_uring operation.

A waiter set uses a thread only as one uninterruptible kernel proxy. It does not create an order
among callers. Its deadline order exists only so one timer can retire expired waiters and detect
that nobody can claim a later grant. Choosing a recipient by arrival, by deadline, by a slot
position or at random would make the lock sit unused while that one recipient is unscheduled.
Publishing a grant and waking all bounded waiters lets the first one that runs claim it. That
preserves the ordinary kernel rule of no promised order and avoids the handoff convoy. The rare
thundering-herd cost is limited to this process's waiters on one lock; the kernel still makes only
one lock attempt.

When the last waiter expires, the thread may still be blocked. It cannot be stopped safely on
Unix, so it remains until the kernel grants it. A grant with no live claimant is released at once;
keeping it without a caller would only exclude other processes. This bounded return is therefore
not a cancellation of the thread. It is removal from the caller's waiter set, with a guaranteed
release if the thread is granted after that removal.

The public `BoundedLock.tla` model contains no files, worker threads, queues or slots. It states
only lock holding, an arbitrary grant, timeout, release and death. `WaiterQueue.tla` contains the
Unix mechanism and refines that public contract. A mechanism can then change without forcing
canopy's models to learn it, and a model mismatch is a failed refinement rather than a silently
narrowed state space. Loom checks the Rust synchronization of the same claim-and-expiry protocol;
it complements the formal model rather than replacing it.

## A copy that shares no storage

The decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#a-copy-shares-no-storage) "A copy shares no
storage with its source". The engineer asked for it on 2026-12-09, when canopy's
[content-ingest](../canopy/CHECKLIST.md#content-ingest) design moved the copying of blob replicas
into the transaction's critical section, where a copy that never passes through the process
shortens the time the writer gate is held. Until then every replica was copied in chunks read into
and written from canopy's own memory, because the seam had no copy.

- **Rejected: a copy that may share blocks.** Replicas exist to survive damage to one file; a
  replica sharing its source's blocks does not. Offered as a second kind of copy beside the
  independent one, it was not chosen: the engineer asked for the guarantee, not a choice.
- **Rejected: `copy_file_range`, `std::fs::copy` and `std::io::copy`.** Each may reflink or clone,
  and none can be told not to.
- **Rejected: copy offload by ODX or SMB.** Each moves the copy below the file system, to an array or
  a server that may implement it by sharing, and the caller cannot see whether it did.
- **Rejected: reading a copy back to verify it.** The engineer chose to trust a copy the platform
  guarantees; a read-back costs the read an offload saves, and damage is already caught by the
  digest check of a read or a scrub.
- **Volume tests rather than a file-system name.** A volume that does not report
  `FILE_SUPPORTS_BLOCK_REFCOUNTING` cannot share blocks whatever it is called, and a future file
  system that can will report the flag.

## <a id="a-stray-hold-in-the-public-contract"></a>A stray hold in the public contract

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#a-timed-out-request-may-hold-for-no-caller).
A Unix lock wait cannot be withdrawn without a process-global signal handler or a helper process,
and both stay rejected for the reasons in "A bounded wait and its Unix waiter set". The only other
way to return `TimedOut` with the lock certainly free is to wait for the kernel wait to end, which
has no bound and so breaks the deadline. The hold is therefore real, and the choice was between
stating it and leaving it unstated.

Unstated, the contract promised more than Unix delivers, and the models could not tell: the public
model had no call that does not wait, so nothing in it could be refused by a hold it hid. A test
that relied on the overstated promise failed intermittently on Linux. Stated, it costs callers
nothing they did not already have to handle. Waiters have no order, so another process's waiter
could always take the lock first, and a refusal or a longer wait after a release was always
possible. The contract keeps the property that matters -- every refusal meets some hold, and a
stray hold with nobody left to take it over ends -- and now checks it, with controls showing the
refinement fails when the hold is hidden and the liveness fails when it is kept.

Rejected:

- **Release the grant from the timed-out call.** The call cannot release a grant the kernel has not
  made yet, and it cannot wait for one without giving up its deadline.
- **Let a same-process `Waiting::Never` call take over the worker's grant.** This narrows the
  window only for that one process: other processes still meet the hold, and a non-waiting call
  cannot tell the worker's grant arriving from another holder still holding.
- **Hide the hold under the projection.** That is the state that let the overstated promise go
  unchecked, and the hide-stray control now shows the refinement rejects it.

## <a id="recorded-executions-and-their-checker"></a>Recorded executions and their checker

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#executions-are-checked-against-the-models).
Acadia's models had been checked by TLC, its waiter state machine by loom, and `MemFs` against
scenarios mirrored by hand from a model; no execution of an implementation had been compared with a
model. The engineer asked on 2026-12-21 whether `tla-connect` could close that gap, and the
investigation, its measurements and the prior art are in
[DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md).
The method is the published one (Cirstea, Kuppe, Loillier and Merz; applied at scale to Microsoft's
CCF), and its two lessons shaped the decision: instrumenting is choosing linearization points, lock
operations among them, and it is the cheap part; reading a rejection -- bogus logging, a wrong
mapping, a model stricter than meant, or a bug -- is the expensive one. CCF later replaced its TLA+
checking with Lean and kept its instrumentation unchanged, which is why the recording is treated as
the asset and the checker as its consumer.

Rejected:

- **`tla-connect`.** Its trace validation requires Apalache-typed specs; its record format is flat
  state snapshots with the same keys on every line, typed from the first; its `StateEmitter` writes
  to a file from inside each call, which would be file I/O under the mutex whose order is recorded;
  and its validator omits `--no-deadlock`, so a trace the model cannot follow is reported valid --
  the control trace was. Its model-to-code tools remain usable from tests.
- **Apalache as the checker.** A 30-event lock trace took 118 s against TLC's 0.8 s, and 150 events
  had not finished after 18 minutes: the whole trace is one solver query that grows faster than the
  trace. The `arrays` and `funArrays` encodings were slower and the experimental cvc5 backend did
  not finish. Typing BoundedLock for it needed seven annotations, so typing is not the obstacle;
  where Apalache's symbolic choice could pay is a model with large unlogged values, which is why the
  choice is reconsidered for MemFsDurability.
- **`bbcvc/tla-rs`, a Rust TLA+ checker.** It gave TLC's verdicts and state counts on the spike
  traces without a JVM, but re-evaluates constant definitions at each use (300 events took 125 s
  against TLC's 1.2 s unless the trace is written as a TLA+ literal), lacks a depth-first queue,
  simulation and resumable runs, and is weeks old with one maintainer. The engineer chose TLC.
- **Lean.** A proof holds for every size where TLC checks small ones, but costs a written argument
  that is spent again at each design change; CCF moved to it only after years of TLA+ checking had
  settled its designs, and acadia's and canopy's models are still moving.
- **Validation as a separate tool, run at milestone boundaries.** The engineer chose `cargo test`,
  so a recording is checked whenever the test that makes it runs. TLC's start-up, most of its time
  on a short trace, is not worth engineering around at this scale.
- **Recording under `test-support`.** The engineer chose a feature of its own, so a build can be
  recordable without the rest of the test support, and canopy's tests opt in explicitly.
- **A silent skip without a JDK.** A machine meant to validate would pass by lacking Java; the
  skip is reported, and an environment variable makes it a failure where validation is expected.

## <a id="range-projections-and-long-traces"></a>Range projections and long traces

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#lock-traces-project-ranges-and-check-long-executions).
The first automatic run exposed two mappings that a single-file trace hides. TLC's JSON reader
refused legitimate large offsets, so encoding them as strings preserves the Rust value and leaves
the model free to ignore range metadata. And disjoint exclusive holders can coexist on one file:
grouping every connected range into one BoundedLock resource wrongly rejects their grants when a
later broad refusal bridges them. Projecting into maximal overlapping spans keeps the holders
separate; filtering a broad refusal in a projection without a holder avoids blaming a different
range for a refusal that was justified elsewhere. An unjustified refusal is kept in every
projection so it cannot silently disappear.

The same run showed that depth-first TLC repeats every depth and stalls on coordination stress
traces, while breadth-first TLC follows the complete recorded sequence. The DFS prefix is a
separate search for early mismatches, not a substitute for the full postcondition. A failure after
the prefix is therefore still a genuine trace rejection, and a disagreement in the other
direction is a checker or instrumentation failure.

## <a id="wsl-trace-handoff"></a>WSL trace handoff

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#wsl-recordings-are-replayed-on-the-windows-host).
WSL has the Linux kernel and Rust toolchain but no JDK in this workspace. Skipping validation
there would discard the only evidence a Linux-only test can produce; installing a second JDK
there would duplicate the pinned host toolchain. The recording and replay are therefore separate
invocations of the same Rust test, joined by a shared directory. The producer writes the
implementation's events and host identity, while the Windows host checks every file with the
same TLC runner and digest. The handoff uses the existing MemFs recorder as a transport witness;
instrumenting `OsFs` itself remains separate work.

## <a id="linux-bounded-lock-traces"></a>Linux bounded-lock traces

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#linux-worker-traces-its-bounded-locks).
The bounded waiter queue owns the kernel request, so emitting a grant at the raw syscall while a
waiter remains would invent a grant for a process that may not claim it. The grant is therefore
recorded at the claimant's transition under the queue mutex. A syscall grant seen after every
waiter left is different: it is the public stray hold, recorded at the worker's observation and
released at its drop. Immediate range-lock calls share the path's trace mutex so a refusal while
the stray is held is recorded between `TakeStray` and `ReleaseStray`, rather than before a model
holder can explain it. The explicit sink is per path because `OsFs` itself is stateless; a weak
registry plus callers and guards holding the entry avoids retaining a test's path indefinitely.

## <a id="waiter-queue-process-identities"></a>WaiterQueue process identities

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#waiter-queue-processes-are-configuration).
The original `IsFirst` compared process identities as numbers because the exhaustive model used
1 and 2 as both identities and deadline ranks. Trace validation can supply different identities,
including names, so the rank must be separate. The existing configurations still use the same
identity/rank pairs, preserving their state counts and controls. The named configurations use
`"z"` before `"a"` despite lexical order and check that the first waiter is the configured one.

## <a id="waiter-queue-trace-events"></a>WaiterQueue trace events

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#waiter-queue-events-are-a-separate-trace).
The queue mutex is the point where the local request, worker, deadline and claim state changes.
The public BoundedLock trace already records the holder and the stray it can explain; mixing queue
mechanism actions into it would make a public event correspond to two different model actions.
The separate stream records the queue and due snapshots, so a wrong transition or omission cannot
hide behind a matching action name. Deadlines are relative to the recorder's origin and encoded
in chunks, so their order is exact without depending on TLC's signed 32-bit JSON limit.

## <a id="windows-overlapped-cancellation"></a>Windows overlapped cancellation

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#windows-overlapped-cancellation-is-observed).
Windows cancellation is an attempt, not a guarantee: `CancelIoEx` can report success while
completion still wins, or `ERROR_NOT_FOUND` when completion already won. Recording an expiry at
the cancellation call would therefore lie. The trace records the attempt separately and waits for
`GetOverlappedResult` to decide expiry or grant. The public BoundedLock model has no cancellation
action; its trace spec maps that event to stuttering while the bounded process waits.

## <a id="memfsdurability-checker-choice"></a>MemFsDurability checker choice

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-traces-use-tlc).
The windowed Apalache spike did not solve the unlogged-value cost for free: it used a typed
projection of the exercised transitions, started a checker for each window, and needed matching
boundary states to constrain an unlogged write. The production model failed Apalache typechecking
as written. TLC followed the unchanged model, accepted each representative trace, rejected the
invalid sync and enumerated a 64-value final write in under two seconds. Logging file contents at
writes avoids even that enumeration in normal traces. Retaining TLC also keeps the existing Rust
validation and WSL handoff as the single path for checking recorded executions. The measurements,
model subset, and control are in
[DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md#memfsdurability-checker-spike-2026-12-22).

## <a id="memfsdurability-trace-topology-choice"></a>MemFsDurability trace topology choice

> **SUPERSEDED in part, 2026-12-22, by "Finite domains instead of model counters" below.** The
> trace's event count alone no longer bounds the inode domain.

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-trace-topology).
The exhaustive model's fixed parent table and moves are useful defaults, but their identities and
three-level subtree bound cannot describe arbitrary recorded paths. Keeping them as configured
operators preserves the old exhaustive configurations while letting a trace supply its own finite
topology and move pairs. A recursive walk with a visited set handles deeper paths and rejects a
parent cycle; the explicit parent-domain and unique-entry checks reject malformed headers. The
trace's event count gives a finite inode domain without making a recorder invent a separate bound.

## <a id="memfs-durability-trace-gaps"></a>MemFs durability trace gaps

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-durability-events-and-coverage-gaps).
A recorder must not silently omit an operation outside the model: a gap is kept in raw NDJSON and
reported by name, and an unmodeled action rejects the trace rather than disappearing from it. The
copy gap is one operation, not its default chunked write/append implementation. The implicit-root
file sync is a separate gap: MemFs names a directly rooted file when it syncs it, whereas the
current model's file sync only advances bytes. The engineer chose to grow the model for these gaps;
that work follows in [CHECKLIST.md](CHECKLIST.md).

## <a id="finite-domains-instead-of-model-counters"></a>Finite domains instead of model counters

An action count in the state makes equivalent trees reached at different depths distinct, and a
monotone allocator makes different creation histories distinct. Removing both permits state
merging. The exhaustive model chooses the smallest free inode; recorded raw Rust IDs remain exact
because trace creation actions can supply a free ID explicitly. Reclaiming data is what makes
the freed ID safe to reuse, including data in snapshots. A checker depth bound remains only for
the original larger topology, so its old comparison stays cheap; the smaller finite topologies
close in full and expose defects that the old action-count bound could not reach.

## <a id="memfsdurability-gap-growth"></a>MemFsDurability gap growth

> **SUPERSEDED in part, 2026-12-22, by "Explicit durability observations only" below.** The
> metadata action is no longer automatically recorded from `exists` or from `metadata`.

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#memfsdurability-covers-recorded-gaps).
The engineer chose model growth rather than leaving these operations outside it. The old exhaustive
relation stays separate so its outcome and state count remain a baseline; `ExtendedNext` explores
the new operations in a separate finite configuration. Hex strings are used because TLC supports
string length, concatenation and subsequences, while Rust can serialize arbitrary bytes without
TLC's signed integer JSON limit. Copy must not alias its source, including a second name left by a
crash, so MemFs refuses that case before the default chunked copy can mutate it. Metadata observes
without changing state, including `exists`'s default call through metadata.

## <a id="extended-durability-composition"></a>Extended durability composition

The extended actions were individually described but their interaction with renames, removals and
crashes was not checked by a scenario. The exhaustive relation adds sibling moves to make those
interactions reachable; the two-path full closure stays item-tier so the larger three-path closure
does not slow every change. Each fixed scenario pairs its expected outcome with a fault control
and a probe, so the test is demonstrated to fail when its particular rule is broken. The empty
data observed after copying and naming but not syncing the target showed why trace values must
include observations: otherwise the trace could reject a valid empty file that no action explicitly
wrote.

## <a id="explicit-durability-observations-only"></a>Explicit durability observations only

A read is not a transition of the durability model. Recording every `metadata` and `exists` call
lets ordinary test assertions lengthen a trace and register paths that no mutation touched, without
evidence about mutation ordering. The explicit `Metadata` trace event remains useful when a fixture
deliberately asserts what a path should be: the checker verifies its kind against the live tree,
including `absent`, and rejects a wrong observation. Removing automatic emission preserves that
evidence without paying for incidental reads.

## <a id="a-durability-contract-not-a-second-description"></a>A durability contract, not a second description

The lock models already had the full chain: a contract with safety and liveness theorems
([BoundedLock.tla](spec/BoundedLock.tla)), a mechanism model checked to refine it
([WaiterQueue.tla](spec/WaiterQueue.tla)), and recorded executions checked against both. Durability
had none of the first link. [MemFsDurability.tla](spec/MemFsDurability.tla) describes `MemFs`,
bookkeeping included, and its exhaustive configurations check only typing and tree shape;
[MemFsScenarios.tla](spec/MemFsScenarios.tla) asserts outcomes of fixed sequences. Validating
`MemFs` traces against that model shows `MemFs` agrees with a second description of itself, and
found real defects that way, but states nothing a consumer can rely on. A contract gives the
theorems, and conformance of each implementation becomes an implication rather than agreement
between two implementations.

The no-invented-contents property was first proposed as a theorem. It is an assumption instead
because no filesystem acadia targets exposes stale data after a crash, and the engineer judged it
not worth modelling or defending against; on older filesystems it did not hold, which is why it is
stated at all. Zero-filled regions after a crash are a separate case, left open: they leak nothing,
and some current filesystems may produce them for data that was written but not synced.

## <a id="whole-file-granularity-with-record-logs"></a>Whole-file granularity with record logs

Canopy deliberately designs no sub-file actions, so that length, zero-fill and tearing never reach
its reasoning; the contract keeps the same level. Canopy's production code writes only fresh
temporary files and publishes them by rename, so whole-file indeterminacy costs it nothing. Its
three append-only logs (the commit log, the directory-sync debt record and the publication record)
are the exception: their recovery relies on synced records surviving a later unsynced append, and a
whole-file rule would make a log indeterminate after any append and lose committed transactions.
Modeling records rather than bytes keeps the contract at the level canopy reasons at. Rejected: a
byte-level contract with separately durable length and contents (needed to describe NTFS's valid
data length and in-place tearing, and far more than any consumer relies on).

## <a id="a-text-record-log"></a>A text record log

Canopy's commit log, directory-sync debt record and publication record each implemented append,
sync, name sync, torn-tail recognition and cutting by hand, with differences between the copies,
and recognised a torn tail only by the last newline. Moving the protocol into acadia gives the
contract's record actions one implementation whose operations are also the trace events. A
checksum per line makes recognition independent of how a filesystem persists an interrupted
append, which otherwise had to be assumed and could not be verified. Text rather than a
length-prefixed binary framing: the engineer judged the logging rate too low to justify a denser
format, and canopy's commit log is expected to be read by a person during an incident. UTF-8 is
dense enough. Rejected: length-prefixed binary framing (opaque to a reader, no density need);
newline framing without a checksum (relies on the unverifiable ordering assumption).
CRC-32C rather than a truncated SHA-256, although `sha2` is already a dependency: a cryptographic
hash in a log invites the reading that the records are protected against tampering, which they are
not; a CRC states plainly that it detects accidents only.

## <a id="keep-the-mechanism-model-and-refine"></a>Keep the mechanism model and refine

The alternative was to retire `MemFsDurability` and validate `MemFs` traces against the contract
alone: one model, but evidence only from the executions tests make, and weaker trace checks,
because a nondeterministic contract accepts any permitted crash outcome and would not notice
`MemFs` changing which one it produces. Keeping the deterministic mechanism model keeps those
sharp checks, and its exhaustive refinement check is what makes `MemFs`'s conformance a theorem
about its design rather than about tested executions. Refinement checked only in the exhaustive
configurations would reach traces by transitivity alone, and only at the small instances TLC is
run on, whereas traces come from larger ones; checking the refinement property in the trace
configurations as well closes that gap with the same mapping. The cost accepted is a second model
and a mapping that every change to `MemFs` must keep valid.

## <a id="why-a-vm-not-a-container"></a>Why a VM, not a container

A container shares the host's kernel. Mounting a block filesystem such as ext4 or XFS, attaching a
loop device and creating a device-mapper target all need administrative capability in the host's
initial user namespace; a user namespace may mount only filesystems marked safe for it (tmpfs,
proc, overlay, FUSE), none of which is a target filesystem. A privileged container could do these,
but it is root on the host by another name. More fundamentally, ending a container does not lose
the page cache, so it simulates a process crash, not a power loss. A virtual machine is the
smallest unit whose kernel can be lost: the harness owns the guest, is root inside it, and can
crash it with an immediate reboot (Linux's `sysrq` `b`) or a hard power-off from the host. On a
Linux guest, `dm-log-writes` records every write that reached the block device so each persisted
prefix can be replayed and checked. Rejected: a mock of the OS below `OsFs` (it can only restate
the assumption); containers (no crash, no mount).

## <a id="proof-where-size-matters"></a>Proof where size matters

TLC decides a property for every behaviour of one small instance, which is where concurrency and
crash defects mostly live; a proof adds every instance. That is worth its cost where a property
rests on induction over size, so that a small instance can miss the case that breaks it, and where
the property is stable. The durability contract and the record log are both: their theorems run
over tree depth and log length, they are the surface canopy builds on, and they change rarely.
`BoundedLock`'s safety properties are local and pairwise and already well evidenced, so an
inductive invariant, which lets them be checked cheaply at much larger instances, is enough.
Mechanism models change with the code, so proofs of their refinements would be rewritten often,
and liveness proofs are expensive in TLAPS; small-scope checking suffices for both. The inductive
invariant comes first in every case because it is the lemma a proof stands on and can be checked
mechanically before anyone attempts the proof. Rejected: proving everything (cost and churn);
proving nothing (leaves the size-dependent properties resting on the small-scope hypothesis alone).

## <a id="an-adversarial-memfs-within-the-contract"></a>An adversarial MemFs within the contract

`MemFs` is the filesystem canopy's crash tests run against, and a crash there always lost every
unsynced change: one outcome at the losing extreme. Real filesystems also keep unsynced changes in
part (an unsynced rename persisting without its data is the classic case), and with checksummed
record logs a torn or zero-filled tail is a case recovery must handle. A test double that never
produces those outcomes leaves the recovery code for them unexercised. Selection is explicit
because tests must be reproducible; the default is unchanged so no existing test silently changes
meaning; the outcomes are confined to the contract's permitted set and checked there by the
refinement, so `MemFs` cannot become stricter or looser than the contract it stands in for.
Rejected: random outcome sampling (not reproducible); leaving `MemFs` at one outcome and relying
on the crash suite alone (the crash suite is slow, run on request, and cannot produce a torn record
reliably).

## <a id="the-contract-in-two-layers"></a>The contract in two layers

The record log is built on `Vfs::append` and `fsync`, so its guarantee that synced records survive
a later unsynced append can hold only if the `Vfs` contract says something about appends. A
purely whole-file contract would make the log's guarantee underivable, so the `Vfs` contract keeps
one sub-file rule: an unsynced append leaves the synced bytes and adds an indeterminate tail. With
the record log as a layer over it, the record-level theorem becomes a consequence of that rule and
the checksum, which is a real lemma to prove rather than a second assumption to trust. Rejected:
one module holding both (the record-level property would be stated, not derived); record semantics
in the `Vfs` contract itself (every file would carry record structure it does not have).
Publication is one action because the contract has no hard links and no reason to expose
`OsFs`'s staging steps; the crash window those steps open is covered by allowing leftover staging
names, which acadia already names and recognises. Rejected: modeling stage and place as separate
contract actions (an atomic implementation could not refine two abstract steps with one).

## <a id="sampled-validation-with-a-full-run-at-the-milestone"></a>Sampled validation with a full run at the milestone

Validating every canopy test's `MemFs` trace costs a TLC run per test, about two seconds each across
thousands of tests, and the crash suite multiplies scenarios by operation boundaries. A seeded
subset keeps the evidence flowing during development at a bounded cost, varying which runs are
checked from one build to the next, and the full run at the milestone boundary means nothing
reaches a commit unchecked. Seeding keeps the subset reproducible, which is the property the
repository's rule against random sampling in tests protects. Rejected: validating every run on
every build (too slow for the development loop); a fixed hand-picked subset (checks the same runs
forever, which is the weakness `MR-2` names); validating only at milestones (defects found late,
in bulk).

## <a id="automatic-durability-traces-sample-per-test-process"></a>Automatic durability traces sample per test process

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#automatic-durability-traces-sample-per-test-process).
Recording at construction is necessary because a caller can request the sink after mutations;
starting at that request would silently omit earlier evidence. Sampling at construction makes
selection independent of whether the filesystem later has events. The percentage setting is
deliberately not a process-wide counter: a fixed count selected in completion order would change
with parallel test scheduling, even with the same seed. Named test threads and an ordinal within
each thread instead give a stable key across runs. The 1% default keeps ordinary development
bounded, while `all` is explicit and fails if TLC cannot run. The existing test helper marks
manual validation to prevent a second run on drop, without suppressing other automatic traces.

The first full canopy run exposed the replay cost on traces with roughly a hundred events:
BFS finished in minutes, while DFS remained busy on a prefix because iterative deepening repeats
the prefix at every level. The automatic path keeps both searches for small traces and uses BFS
for longer ones; BFS's postcondition checks that every event was consumed, so this is not a
sample of the trace itself. The explicit checker retains both searches for every trace.

## <a id="trace-tables-are-built-once-per-tlc-run"></a>Trace tables are built once per TLC run

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#trace-tables-are-built-once-per-tlc-run).
Four M3E workers stopped at their four-hour limit without TLC reporting an initial state. A thread
dump showed the single TLC thread in constant processing, sorting a set inside `TraceParents`.
The original definition filtered every parent entry for each path, rebuilding and sorting the
entry set each time; TLC's source then showed that a definition substituted for a constant is
re-evaluated at every reference, so each lookup of one parent rebuilt that whole table.

Alternatives considered:

- Emit headers in dense identity order and index parents directly. Both recorders assign dense
  identities, but hand-written fixtures use sparse ones on purpose; requiring density would have
  rewritten them and tied the models to the recorders' numbering. A native sort and a binary
  search accept any increasing identities at a cost of N log N.
- Wrap the substituted definitions in `TLCEval`. A small probe suggested it cached them, but a
  thread dump of the real model showed `TLCEval` evaluating its argument again at each reference:
  it forces evaluation, it does not cache.
- Precompute the tables outside TLC and share them across workers as a cache. Not needed once
  startup is about half a minute.

Binding the sorted entries in a LET inside `TraceParents` matters independently of caching: TLC
evaluates the substituted definitions before the trace module's own definitions are cached, so a
top-level helper was sorted again at every step of every binary search.

## <a id="the-contract-computes-path-relations-per-use"></a>The contract computes path relations per use

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-contract-computes-path-relations-per-use).
With trace tables cached, MemFs worker `a` reached its initial state in about ten minutes and then
stayed on its first directory sync until its limit. A thread dump showed TLC rebuilding the
contract's tabulated `ChildrenOf`, `AncestorsOf` and `BelowOf` inside the `Vfs` instance: TLC's
constant caching does not reach definitions of a module instantiated with variable substitutions.

Alternatives considered:

- A module-specific override in the trace configuration (`BelowOf <- [VfsDurability] BelowOf`)
  pointing the instance at MemFs's own, identically defined and cached tables. Cheap, but the
  contract side of the refinement check would then read the implementation model's definitions,
  so a defect shared by both would check itself.
- Precompute the tables outside TLC and supply them as constants. It moves the contract's meaning
  into a generator that no proof covers.
- Restate the relations per use (chosen). It keeps each layer's definitions its own; the cost is
  re-proving the contract, whose proofs needed only their definition lists adjusted. One instance
  proof about record-log paths had assumed the earlier chain-based ancestor walk and was rewritten
  for the parent-following walk.

Restating the tables cut MemFs startup from about ten minutes to one. Two further costs then
showed. The first sync still ran for minutes because `SyncDir` searched the synced directory's
children inside its per-path constructor. Binding those children once in a LET did not help: a
thread dump showed TLC evaluating the LET again for every element of the constructor, so the test
is instead made per path, over that path's ancestors. Separately, the public projection slowed
from 45 seconds to 108 at 100 events. A small probe showed why: TLC answered 200 membership tests
against a 20,000-element comprehension with 4,000,000 predicate evaluations, enumerating the set
for each test. Membership tests in `Below` became `Under`. With both, the full 25,709-event public
trace checked in 28 minutes, against 33 with the tabulated contract, while sharing the machine with
a TLAPS run. What remains for MemFs is the
implementation model's own state, recorded separately as a blocked checklist item.

## <a id="carried-snapshots-are-sparse"></a>Carried snapshots are sparse

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#carried-snapshots-are-sparse).
With the contract's relations computed per use, MemFs worker `a` checked about five states a
minute on the 7,138-path header, and thread dumps showed TLC fingerprinting `carried`: every path
mapped to a snapshot over every path, about fifty million entries per state.

The engineer framed the remedy as a log-based store: a base, the namespace on entry, and a log
of changes consulted before it, small for a simulation. `carried` is already such a log in
substance, since it holds only what renames have put in flight; the Rust `MemFs` keeps it as a
map from path to subtree. The model's dense encoding was the outlier.

Alternatives considered:

- Sparse snapshots under a dense `carried`. It removes the quadratic term but keeps one empty
  snapshot per path in every state, for no benefit over a sparse `carried`.
- An append-only change log. Its size follows the trace's history, and TLC would see two
  histories that reach one namespace as different states; a compacted overlay has neither
  problem.
- Restating `live` and `durable` as base plus overlay now. Sound, but they cost one entry per
  path, which the public trace, with state of the same size, checks at hundreds of states a
  minute; the change waits for a header that makes them the cost, as SR-2.

The equivalence was checked by state counts. Every item-tier MemFs configuration that passes
reached the same distinct-state count as before, and the other milestone configurations matched
their recorded counts. Two kinds of count depend on worker scheduling and were compared single-threaded
under both encodings instead, where they agreed exactly: witnesses, which stop at their first
violation, and the three-path quotient, whose `VIEW` merges states that still differ underneath,
so which one is kept depends on which a worker reaches first.

Measured on the 7,138-path header, worker `a`'s 25-event prefix went from about six minutes to
under a minute, most of it startup, and the full 25,709-event trace passed in two hours while
sharing the machine with a milestone sweep.

## <a id="the-full-durability-run-checks-long-traces-outside-the-tests"></a>The full durability run checks long traces outside the tests

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-full-durability-run-checks-long-traces-outside-the-tests).
The engineer asked for the full run to be checkpointed and to report progress. Automatic checks run
when a filesystem is dropped, inside the test, so a reboot during a two-hour check lost it, and with
it every check of the run, since the test suite would run again from the start.

Alternatives considered:

- Checkpoint inside the Rust runner: keep the check at drop, give TLC a persistent state directory
  per trace and recover it on the next run. A concurrent test can record a different trace on each
  run, so a resumed check might not match its checkpoint, and the resumable runner's manifest and
  checkpoint validation would have to be rebuilt in Rust.
- Export every trace, short ones too, and check all of them in the script. The short ones keep the
  DFS cross-check the Rust runner gives them, which the script would have to reimplement; they are
  cheap, so they stay in process.

Writing the configuration from the Rust runner rather than the script keeps one source for what is
checked. A smoke run found that MemFs's recursive `Bytes` overflowed TLC's stack on a 124-event
canopy trace, before and after the sparse encoding alike, so the in-process check had the same
defect; that is the decision
[MemFs value decoding is not deeply recursive](DESIGN-NOTES.md#memfs-value-decoding-is-not-deeply-recursive).
A run over `canopy_m3`'s four stress traces exported them in seconds, passed the shortest, stopped
the three long ones at their checkpoints when the marker appeared, and resumed them from those
checkpoints on the next invocation.

## <a id="a-full-run-check-that-will-not-stop-is-killed"></a>A full-run check that will not stop is killed

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-full-run-check-that-will-not-stop-is-killed).
The first full run, over 924 exported canopy traces with six checks at a time and a ten-hour limit,
passed 40 traces. Six crash-boundary traces of 313 to 324 events each spent hours on a single
state's successors, in the contract's crash enumeration that MR-2.13 in [CHECKLIST.md](CHECKLIST.md)
removes, and held every slot; the other 877 traces never started. When the time limit passed, the
script set the checks' stop markers and waited for checkpoints that never came. Once those checks
were killed by hand it still did not finish: its loop ran while traces were queued, and a stopped
run starts none. Killed checks were also recorded as failures, though nothing was rejected.

The run's one real error was a 36,272-event blob-scale trace, which failed with
`TLC_TRACE_TOO_LONG` at its first checkpoint past depth 32,767 after about nine hours. TLC keeps a
state's level as an `int` in memory but writes it as a short (`TLCState.write`), so only a
checkpoint, which writes the queue, reaches the limit. The message names 65,536 states, but the
check that raises it compares against `Short.MAX_VALUE`.

Alternatives considered:

- Kill at the time limit itself. A check a few minutes from its checkpoint would lose up to a
  checkpoint interval of work; the grace period lets ordinary checks stop cleanly.
- Treat a timeout as a failure. A failure says the trace could not be checked, and the run exits
  with 1; a timeout says only that it was not checked yet, and folding the two together would hide
  a real failure among slow traces.
- Skip crash-heavy traces by name until the crash enumeration is fixed. A timeout reaches the same
  traces by what they cost, needs no list to maintain, and still checks them last.
- Split long traces now. The parts would have to start from TLC states the runner saves and
  reloads, which is new machinery for one trace; checking it without checkpoints costs only
  resumption.

## <a id="an-append-extends-the-write-it-follows"></a>An append extends the write it directly follows

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#an-append-extends-the-write-it-follows).
The first full canopy run stalled in a blob test that streamed 200,000 bytes through 7-byte reads,
one append each: every recorded append hex-encoded the whole file twice, so recording was
quadratic in time and memory, and the trace would have carried tens of thousands of distinct
values for the model to check. The engineer asked whether the model could eliminate intermediate
states that are superseded, and judged that this degenerate case proved nothing about durability;
the test now streams 4,099 bytes, and the recorder extends adjacent appends so a stream of any
size stays linear.

Alternatives considered:

- Buffer canopy's ingest into larger appends. It changes canopy's I/O to suit the recorder, and
  any other caller with many small appends would hit the same cost.
- Describe an append by its suffix alone in the trace and the models. A larger change to the
  trace format and both models, and large values would still reach the model elsewhere.
- Exempt data-heavy tests from recording. It narrows "every MemFs" and hides the next such test.
- Drop the events of a file created and removed between syncs. Unlike extending an append, that
  changes the model's state, not only the number of steps: the contract still records the
  removal as pending. It needs its own argument, against the quotient that already treats such a
  path as untouched.

Concatenating the recorded hex alone would have made the model's check of each extended event
vacuous, since the value would be built from the trace rather than read from the file; keeping
the file's bytes and comparing them keeps it real at the cost of one comparison per append.

## <a id="tlc-runs-with-a-64-mib-thread-stack"></a>TLC runs with a 64 MiB thread stack

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#tlc-runs-with-a-64-mib-thread-stack).
A sampled in-process check of a canopy crash-boundary trace, 285 events over 74 paths, stopped at
its `Crash` event with a Java `StackOverflowError`, so the test failed with no verdict. The same
trace overflowed under the model as it stood before the day's changes, earlier, in the recursive
`Bytes`; with `-Xss64m` it passed in two seconds. The M3E workers had set an 8 MiB stack through
`JAVA_TOOL_OPTIONS` for the same reason; the shared JVM arguments replace that, so every launch has
the same stack.

Alternative considered: restate `CrashStates` without recursion. It is part of the contract that
TLAPS proves, and the bridge proofs name it; the stack size changes no definition.

## <a id="a-recorded-crash-outcome-is-checked-without-enumeration"></a>A recorded crash outcome is checked without enumerating the outcomes

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-recorded-crash-outcome-is-checked-without-enumeration).
A canopy crash-boundary trace of 84 events over 28 paths stopped at its `CrashOutcome` event for
more than ten minutes: the trace step ranged over every function from paths to choices to find
the one the event named, and MemFs's outcome ranged over every function from inodes to values.
The predicates restate exactly the sets' conditions, so a recorded outcome is accepted under the
same terms. Taking the data from the event relies on the recorder writing every surviving file's
bytes; a file it omitted would be checked as holding none and rejected, not silently accepted.

With this change the same step still does not finish, for a reason on the contract's side, which
MR-2.13 in [CHECKLIST.md](CHECKLIST.md) records.

## <a id="a-step-never-forks-on-a-state-predicate"></a>A step never forks on a state predicate

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-step-never-forks-on-a-state-predicate).
The first full durability run lost its slots to canopy crash-boundary traces that reached a
`CrashOutcome` event within seconds and then made no progress for hours. That stall had been
attributed to the contract's crash enumeration. Measured at one of them, a recorded outcome over
74 paths: only 6 paths had more than one crash candidate, so `CrashStates` held 64 states, and
every part of the step -- the crash states, the recorded choice and data, each data-options check
-- evaluated in about a second when TLC evaluated it as an invariant. The same conjuncts run as the
step, with a timestamp printed between them, passed the first two and then repeated the next two
without end: TLC was re-entering the step after `CrashOutcomeWith`'s per-path check
`selected[p].kind # "file" \/ OutcomeDataOptions(...) # {}`, whose two sides both hold at each of
the 50 paths that are not files. A Java stack sample of a stalled check, deep in operator
application and recursive function bodies, fit either explanation; the timed step did not.

Alternatives considered:

- Raise the timeout, or kill stalled checks sooner. Either stops a slot from being held, but
  neither lets the trace be checked; 2^50 attempts do not finish.
- Keep the disjunction and add a cheap guard in front of it. The fork happens at the `\/`, after
  any guard, so a guard only helps when it is false.
- Rewrite only the two known definitions. Any quantified disjunction a step reaches forks the same
  way, and the next one would show up only as another stall, so the rule covers all of them.

The 28-path stall recorded in
[A recorded crash outcome is checked without enumerating the outcomes](#a-recorded-crash-outcome-is-checked-without-enumeration)
was measured before this was understood; how much of it was enumeration and how much forking was
not established.

The regression test, a crash outcome over 41 synced paths that are not files, finishes in seconds.
Restoring the old `CrashOutcomeWith` check makes it stall. Restoring an equivalent five-way
disjunction under `\A p` in `SyncedMatches`, which a step reaches only inside `ContractMatches'`,
does not: TLC evaluates a predicate primed as a whole as a value, so `SyncedMatches` was left as it
was. The same test with its 40 directories left unsynced does not finish either, but for the
contract's crash enumeration: each such directory may or may not survive, so `CrashStates` holds
2^40 states. That is the case MR-2.13 measures.

## <a id="a-steps-per-path-work-is-constant"></a>A step's per-path work is constant

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-steps-per-path-work-is-constant).
The full durability run over canopy's suite took 39 hours of single-worker TLC time, 35 of them in
twelve traces of 20,000 to 36,000 events whose headers name 8,000 to 13,660 paths. On the first
2,000 events of the longest, TLC managed about 130 steps a minute. Java stack samples put the time
in expression evaluation -- context lookups, lazy operator arguments, sorted-set membership -- and
only a few percent in fingerprinting states, so the cost was in what a step evaluates, not in what
it stores. TLC's coverage counts on 400 events then named the expressions: `Recorded`, building a
child's present subtree, ran 4.4 billion times, because a directory sync consulted each child's
base snapshot for every path below the child; and the sync's other per-path tests each tried every
child of the synced directory.

Measured on the same 2,000 events: 20 min 11 s before, 15 min 45 s once the base was read without
being built (the quadratic cost sat in a few early syncs of large directories), and 5 min 47 s once
each path found its child by its own ancestors and the crash and move bodies took their aggregates
as arguments. The milestone closures `MemFsDurability-Finite`, `MemFsDurabilityOutcomes`,
`MemFsDurabilityOutcomes-Names` and single-worker `MemFsDurabilityQuotient-Three` keep their
recorded distinct-state counts after each change, which is the check that the restatements are
equivalent.

Alternatives considered:

- A `LET` in the step to bind an aggregate once. TLC appeared to re-evaluate a `LET` inside a
  function constructor per element when this was measured during MR-2, and an operator argument is
  documented to be evaluated once, so the argument form is the one relied on.
- Change the representation first (TC-3). The superlinear terms would have survived it, since they
  are in what a body computes, not in how the state is stored.

`OutcomeDataOptions`, the set of values allowed at one inode, is gone: `CrashOutcomeWith` tested
that set non-empty for every kept file, which `OutcomeDataAllowed` already implies, since a
recorded value in the set makes it non-empty.

## <a id="traces-that-share-a-history-are-checked-as-one-tree"></a>Traces that share a history are checked as one tree

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#traces-that-share-a-history-are-checked-as-one-tree).
Of the twelve traces that took 35 of the full run's 39 hours, eight are `blob::scale` tests that
fork one fixture, so their first 20,331 events are identical and were checked eight times. TLC's
breadth-first search over a tree checks a shared event once and continues each branch from the
state it reaches, which no change to a step's cost can do.

Alternatives considered:

- Accept a member by setting a TLC register at its end and testing the registers in the
  postcondition. TLC does not checkpoint registers, so a family resumed after a stop would forget
  the ends it reached before; a long family is exactly the check that is stopped and resumed.
- Check the shared prefix once, checkpoint, and resume each member from the checkpoint. A
  checkpoint belongs to the run that wrote it, and each member is a different `Trace` constant.
- Number paths across forks in the recorder, so members never disagree. That couples a fork's
  recorder to its siblings' for the sake of one consumer; renumbering at the merge keeps the
  recorder per filesystem.
- Refuse a family whose headers disagree and check its members alone. That gives up the saving
  whenever branches create different paths, which forked tests usually do.

The renumbering was shown necessary rather than assumed: a revert probe that kept a conflicting
number made the family miss a member's end that the member reaches alone. In the test fixture the
right branch creates `/g/e`, numbered like the left branch's `/d/left`, then syncs `/d` and loses
`/g/e` to a crash. Merged without renumbering, the model reads the sync as making `/g/e` durable
and rejects its loss. Only a sync of the wrong parent exposes the defect: a sync of the real
parent leaves the misplaced path non-durable in the model, which merely loosens the check, since a
non-durable entry may also survive a crash.

## <a id="the-full-run-checks-families-of-traces"></a>The full run checks families of traces

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-full-run-checks-families-of-traces).
Grouping the 926 traces of the last full run measured what a family threshold buys. At 1,000
shared events, three families of twelve traces form, and the eight `blob::scale` traces' 191,423
events become a tree of 47,933. At 100, 30 families of 331 traces form, and their 320,514 events
become 108,266. The smaller families are traces of a few hundred events that fork one store
fixture; the events they save are cheap, but each member saved is also a JVM start and a parse of
the model, which is most of a short check's cost. Lowering the threshold to 50 groups 725 traces
but saves only an eighth more events, so 100 is the default.

A stop and resume were exercised on a two-member family: one member's end was printed before the
check stopped at a checkpoint, the check resumed from it, and both members were accepted from the
combined output. Dropping one printed end as the output was read, as a probe, made the supervisor
re-check that member alone and report a merge defect when it passed.

Alternatives considered:

- Group by the longest prefix each trace shares with any other, from a trie over every trace. Such
  groups are not an equivalence -- a shares much with b and b with c, while a shares little with
  c -- and the merge already exploits every shared prefix within a group, so a fixed-length key
  gives up nothing a group could use.
- One worker per family, so a family takes one slot like a trace. The branches after a fork are
  independent work, and the eight `blob::scale` branches would then run one after another.
- Start single traces in the slots a waiting family needs. A long queue of short traces would keep
  the slots busy, and the family, which is longest and queued first, would start last.

## <a id="traces-check-the-contracts-sync-and-move-through-restatements"></a>Traces check the contract's sync and move through restatements

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#traces-check-the-contracts-sync-and-move-through-restatements).
Measured by ablation on the first 2,000 events of the longest canopy trace, one TLC worker:

| model | time |
|---|---|
| as it stands | 5:58 |
| every contract action replaced by "contract unchanged" | 3:33 |
| only the contract's directory sync and move replaced so | 3:30 |
| restated sync and move, every path below a hiding child walked | 5:39 |
| restated sync and move, only durable paths walked | 4:15 |
| restated sync and move, nothing below a hiding child walked (unsound bound) | 4:04 |
| `MaxLen` evaluated once instead of per use | 5:50 |

So the contract's whole cost was its sync and move, and most of what remained after restating
them was the walk below a child the sync hides: a child absent from the live tree hides its
subtree, and a trace's header names every path its test will ever use, so nearly every directory
has an absent child. TLC's coverage report had predicted a ninefold saving from the first
restatement; the clock showed five per cent, since its cost counts values built rather than time.
Ablation is the measure relied on.

Alternatives considered:

- Change the contract's own sync and move. That changes TLAPS-proved definitions and every proof
  that unfolds them, before the restatement has shown its worth; a separate path proved
  equivalent leaves the proved contract untouched, and TC-7 decides later whether to merge it.
- Write the restatements in the trace module, over MemFs's projections. Their equivalence would
  then be a statement about MemFs, not about the contract; a second instance of a module that
  extends the contract keeps the proof obligation in the contract's own terms.
- Define the restatements in the contract's module and override from there. TLC refuses: an
  override's replacement must be defined in the root module, which is why the trace module
  defines `FastSyncDir` and `FastMove`.
- Tables of children and descendants passed into the restatement as constants, so a sync finds
  the paths below a child without a scan. Their equivalence needs an induction over the ancestor
  walk; the durable-only walk already comes within a few per cent of skipping the walk entirely.
- Evaluate `MaxLen` once. TLC re-evaluates it at every use through the instance, but the
  measurement shows that is not where the time goes.

## <a id="where-a-long-traces-steps-spend-their-time"></a>Where a long trace's steps spend their time, 2026-12-31

An observation recorded for the MemFs restatements that follow
[DESIGN-NOTES.md](DESIGN-NOTES.md#traces-check-the-contracts-sync-and-move-through-restatements).
The first 2,000 events of the longest canopy trace understate what a long trace costs, in two
ways. Of that window's 4:15 with the restated contract, 2:25 was startup -- building the trace
module's and MemFs's constant tables over 13,660 paths -- and the steps took 1:50. And a long
trace's inodes number at least its events, so MemFs's per-inode work is 18 times larger in the
whole trace than in the window.

The longest trace's startup took 7:05, of which MemFs's table of subtrees, built by scanning
every path for each root, cost about a minute, and its table of children another; the rest is the
trace module reading and scanning the trace. Resuming a checkpoint taken at event 10,672 under
three variants measured where a step's time goes there:

| model | steps per minute |
|---|---|
| as committed, restated contract | about 285 |
| contract's sync and move replaced by "contract unchanged" | about 315 |
| MemFs's `Keep` returning its data, which also skips the `Nodes` scans that feed it | about 530 |

So by the middle of a long trace the restated contract is a tenth of a step, and MemFs's inode
collection nearly half. Over the same 20 minutes the restated contract reached event 6,969 of the
trace and the contract as written 4,506.

Two attempts measured and not kept: indexing the trace's events in place of building the set of
them (`ToSet(Trace)`) took the head window's startup from 2:25 to 6:39 unless the trace is first
bound in a `LET`, and then gained nothing measurable; and substituting a children table built from
the trace header for MemFs's `DirectChildrenOf` by a configuration override saved its minute only
while nothing referenced it per path, since TLC re-evaluates a definition substituted for another
definition at every reference, unlike one substituted for a declared constant.

## <a id="a-primed-aggregate-is-bound-as-a-value"></a>A primed aggregate is bound as a value

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-primed-aggregate-is-bound-as-a-value).
The observation above measured its variants in the middle of the longest trace. Resumed from a
checkpoint at event 29,060 of 36,273, the variants that isolate MemFs's inode collection ran:

| model | steps per minute |
|---|---|
| as committed | about 113 |
| contract's sync and move replaced by "contract unchanged" | about 118 |
| `Keep` returning its data | about 265 |
| `Keep` building its function over every inode without testing `used` | about 260 |
| `Nodes` over snapshots dropped | as committed |
| `Nodes` as a set of inodes rather than a union of singletons | as committed |
| `Keep` as `[i \in Inodes \ used \|-> None] @@ data` | about 55 |
| `Keep` with `used` bound as a function argument | about 233 |

Building the function over every inode cost nothing measurable, and neither did the form of
`Nodes`; the cost was in testing `used`, which went away only when `used` was read once as a
value. That is a set recomputed per inode, not a set that is slow to build. The `@@` form, which
also reads `used` once, was slower still: merging a patch over most of the inodes into a function
over all of them costs far more than the contract's restatements, whose patches are a few paths.

The same runs resumed at 29,060 under every variant stepped at about 113 a minute as committed,
where the long-running check that wrote the checkpoint had been taking 40 to 60 over those
events. A long check that has run for hours is slower than a fresh one resumed from its
checkpoint; this was not investigated further.

Alternatives considered:

- Change how file data is stored, keeping only inodes that hold data, so `Keep` does not build a
  function over every inode. The measurement shows that function is not where the time goes.
- Bind `used` in a `LET`. A `LET` is evaluated lazily by the same mechanism, so it was not relied
  on; a bound variable of a function constructor holds a value.
- Confine MemFs's directory sync to the paths it can change -- the synced directory, its children,
  the durable paths below it and the paths its children's snapshots name -- instead of walking
  every path's ancestors. With `Keep` binding `used`, the same checkpoint stepped at about 226 a
  minute with that restriction against about 233 without it, so the walk is not kept.

## <a id="the-restated-sync-and-move-stay-a-trace-checking-path"></a>The restated sync and move stay a trace-checking path

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-restated-sync-and-move-stay-a-trace-checking-path).
Three outcomes were open once the restatements were proved. Deleting them gives back what they
measured: steps nearly twice as fast over the first 2,000 events of the longest trace, and 6,969
events against 4,506 in twenty minutes from a cold start. Merging them into the contract gains
trace checking nothing further, since it already takes them; late in the longest trace the
restated contract is about a twentieth of a step, which is what remains for any change to the
contract to win there. Keeping both costs one module and two override lines in a trace
configuration, with the equivalence held by a proof and a TLC check rather than by care.

## <a id="the-full-durability-run-after-the-restatements-and-families"></a>The full durability run after the restatements and families, 2027-01-01

An observation of the run that TC-6 in [CHECKLIST.md](CHECKLIST.md) calls for, at commit
`da94607`, six jobs, families of traces sharing 100 events. Its baseline is the run before M3F:
39 hours of single-worker TLC time, 35 of them in twelve traces of 20,000 to 36,000 events.

Collection took 100 seconds and exported 926 traces; 32 short ones were checked in the test
processes. All 926 passed, with no timeout and no merge defect. 31 families held 333 of the traces,
whose 320,745 events became trees of 108,392. The run took 4 hours 12 minutes. The time it
reserved -- each single trace's check, and each family's check times the workers it held -- was
15.1 hours: 4.5 for 593 single traces and 10.7 for the families, whose 2.0 hours ran on up to six
workers each. A family's reserved time overstates what it used, since its shared history is one
chain of states that a single worker follows while the others wait.

Two checks set the wall time. The eight `blob::scale` traces, one family of 191,451 member events,
took 5,888 seconds holding all six slots, since the queue's head waits for its slots; and the
longest trace, 36,273 events, took 8,249 seconds and started only once those slots were free.
Together they are 3.9 of the 4.2 hours, while the other 916 traces fit beside the second.

## <a id="short-traces-share-a-fixture-at-a-relative-threshold"></a>Short traces share a fixture at a relative threshold

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#short-traces-share-a-fixture-at-a-relative-threshold).
The 352 traces of `every_outcome_of_a_small_prepare_tail_rolls_back_or_forward_as_its_frame_requires`
have a common prefix of seventy events; most are eighty-five events, and the longest is 124.
The old fixed threshold of 100 excluded them, so each paid a separate JVM start. The relative
threshold makes them a single family of 5,372 events with depth 124. Twenty is the minimum: a
generic first few events must not join unrelated tests. The threshold is a quarter of the shortest
member's length below its end, so a member whose whole history is another's prefix is included.
The first full run also exposed a group spanning 265 traces: short ones shared only a generic
start with a 8,978-event fixture, so they widened it to 50,486 events and 11,597 paths. The group
was stopped before its first checkpoint and regrouped with the ratio guard; a group spanning more
than twice its shortest member's length must share the configured threshold instead. The pending
265 then formed 31 families covering 129 members and 136 single checks.

## <a id="long-checks-restart-after-a-sustained-rate-decline"></a>Long checks restart after a sustained rate decline

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#long-checks-restart-after-a-sustained-rate-decline).
The 36,273-event trace's process that wrote the checkpoint at 29,060 was taking 40 to 60 steps a
minute; fresh processes resumed at that same checkpoint took about 113 before the inode fix and
233 with it. The event range and the configuration were the same in that comparison; the process
age was not. The cause was not identified, so the run does not infer garbage collection. It
instead compares a current ten-minute window with a prior fifteen-to-thirty-minute window and
requests a checkpoint stop only when the decline is sustained. A single slow event or a decline
that is already in the earlier window cannot cause it; a fresh process reads only its own rates.

## <a id="m3f-final-durability-run"></a>M3F final durability run, 2027-01-01

The fresh collection ran 647 tests and exported 925 traces (32 short traces checked in process);
the 36,273-event five-replica scale test had been removed because its property was covered by the
smaller replica-by-replica read test. All 925 passed, with no failures, timeouts, merge defects or
automatic restarts. The first invocation passed 660 and ran 6,977 seconds; it stopped an obsolete
265-member family before its first checkpoint because its generic prefix widened a 8,978-event
fixture to 50,486 events. The final grouping split those pending members, and the second invocation
passed the remaining 265 in 293 seconds. The two invocations took 7,270 seconds (2 hours 1 minute
10 seconds) in total; the 39-hour single-worker baseline and the 4-hour-12-minute prior full run
are recorded in [the earlier run observation](#the-full-durability-run-after-the-restatements-and-families).
The eight `blob::scale` traces ran together in 6,103 seconds on five workers, beside a single
24,710-event trace on the sixth. The 352 short prepare-tail traces ran as one family in 161
seconds; the earlier run checked them individually in 2,867 seconds. The ledger records 753
family members across 51 distinct families over the two invocations.

## <a id="the-abstract-durability-state"></a>The abstract durability state

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#the-vfs-durability-contract-model).
An inode identity would make two equivalent abstract trees distinct and would require a counter or
allocation budget unrelated to the public contract. The `same` relation is enough to tell whether
a durable name belongs to the live object; `synced` holds what a file sync made durable, even when
its name has not yet been synced. Keeping those facts separate also makes publication and rename
expressible without exposing `MemFs`'s inode bookkeeping or `OsFs`'s hard links and staging steps.

The rename theorem must distinguish whole-file indeterminacy from a blend. An unsynced source may
leave its old synced data (including empty data) or abstract unknown data at its new name; mixing
the old destination's bytes with the source's bytes is a different outcome and is forbidden. The
rename control makes that mixture concrete so its property must reject it, not merely reject an
unrepresentable value. Likewise, an old durable name that reappears after an unsynced removal is
not evidence that a new publication lost its data: the publication guarantee applies when its own
name is retained, not when a previous object reappears there.

## <a id="refinement-history-and-effective-durable-names"></a>Refinement history and effective durable names

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-durability-refinement-mapping).
The mechanism does not retain an operation tag for an unsynced write versus an append, and the
contract must distinguish them. The refinement therefore keeps finite abstract state, advanced
by the same action as the concrete transition, rather than inferring a tag from data values.
The mapping separately checks every live and effective durable name and every known data value;
unknown whole-file contents are permitted to resolve to MemFs's concrete outcome. Carried
snapshots are effective durable descendants while their own root marker is not a name. A move
must retain that state at the destination, while removal must drop it if an ancestor is unnamed.
Otherwise a concrete action could silently disappear from the abstract relation, or an abstract
name could survive a removal the mechanism has already discarded.

The inode quotient alone still distinguishes states reached in opposite orders at the two root
children. Those children are interchangeable only when their parent relation and available moves
are unchanged by swapping them; in particular the larger topology does not assume symmetry for
its unidirectional move. The exhaustive view keeps both orientations as a set rather than choosing
one, so equivalent states have the same key without depending on raw inode order. Every path-indexed
component is swapped together, including carried snapshots and abstract history; trace replay keeps
its recorded IDs.

A file created and removed without naming or syncing it leaves the same live and durable trees as
before creation, but the contract's `remove` tag remains. At an empty subtree that tag is inert:
creation resets it, a crash has no live or durable file to consult it, and a parent sync clears it.
The view maps only that tag to `none`, and only when no live or effective durable name or carried
snapshot remains at or below the path. It does not erase `rename` or `publish`: `NewName` explicitly
preserves them. The paired model lets one copy normalize the tag and checks that every concrete
action remains enabled with the same abstract outputs in both copies.

The same empty-subtree guard also makes synced data inert: no live or durable file can consult it,
and creation resets it. The same-file flag is inert there unless pending history is `rename` or
`publish`, because `NewName` preserves those tags only when the flag is false. Replacement marks
have a different guard: they are inert when neither the durable nor effective durable node is a
directory. A carried snapshot takes precedence, so a mark can stay inert after a directory is
recreated and its own snapshot appears. The paired model normalizes each field and compares
concrete and contract actions, so a future dependency must fail the paired check rather than
silently changing the quotient.

Rust records replacement marks only for directory removals and directory moves. A file move changes
live names and inode references but not directory replacement history. The trace captures the move's
kind and live observations, not the mark itself, so the model's action property guards the alignment
directly; a mutation that marks file moves must violate it.

## <a id="zero-length-append-has-no-torn-tail"></a>Zero-length append has no torn tail

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#zero-length-append-has-no-torn-tail).
The selectable crash model exposed a zero-length append that created an abstract torn tail with
zero bound. That let a subsequent truncate treat known bytes as if they were indeterminate, and
gave the concrete model an empty outcome that did not preserve a known synced prefix. A known
empty append has no suffix to tear; a previous indeterminate tail is distinct and remains
bounded by its existing limit. The data relation must enumerate each permitted concrete value
rather than choosing an arbitrary member of the intersection for shared inode names.

## <a id="memfs-crash-rules-select-at-restart"></a>MemFs crash rules select at restart

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-crash-rules-select-at-restart).
Crash effects cannot be another `FaultOp`: the fault schedule would consume calls before a crash,
and a failed operation cannot describe a surviving name or a partly persisted append. The policy
therefore lives beside operation rules and is applied while the process table and tree are held.
An explicit live descendant needs its ancestors to be reachable, so those live ancestors are
retained without changing the default for their other children. A named alias cannot give an
inode two different contents; explicit rules take precedence over defaults, and incompatible
explicit selections are refused. The iterator resolves each combination against the same
mechanism and deduplicates by resulting names and bytes.

## <a id="vfs-durability-traces-bind-to-public-actions"></a>Vfs durability traces bind to public actions

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#vfs-durability-traces-bind-to-public-actions).
The existing MemFs trace adapter refines the contract through inode identities and mechanism
bookkeeping that OsFs does not own. A separate direct adapter lets OsFs instrumentation and the
contract checker proceed independently against a shared action schema. It also keeps the old
MemFs trace format and dispatch unchanged. Explicit append and truncate results keep the finite
contract alphabet proportional to recorded data without reconstructing OsFs implementation state.

## <a id="osfs-durability-traces-are-scoped"></a>OsFs durability traces are scoped

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#osfs-durability-traces-are-scoped).
OsFs values are stateless, so the opt-in sink must be shared by a path scope rather than stored on
one value. A scope can already exist in a test; recording its tree as an explicit baseline keeps
later operations replayable without inventing prior calls. The order mutex serializes only traced
operations in that scope, so the event sequence is the order the filesystem calls took. Publication
is recorded at the native placement rather than after staging cleanup because a cleanup failure
must not erase evidence that the target name exists.

## <a id="record-log-traces-observe-external-torn-tails"></a>Record-log traces observe external torn tails

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-traces-observe-external-torn-tails).
The record-log model can replay a failed public append because that call records the frame it
attempted. An OsFs test can also write a raw external suffix without passing through that call;
its raw bytes are not the record log's operation and cannot be promoted to a complete record.
Recording the observation once, together with known prior records, lets the contract model an
indeterminate suffix and validate the subsequent cut and sync without inventing bytes.

## <a id="durability-proof-harnesses-separate-arbitrary-states"></a>Durability proof harnesses separate arbitrary states

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#durability-proof-harnesses-separate-arbitrary-states).
Reachable-state checking alone can miss a proof invariant that is too weak outside the current
closure. The harness therefore starts from every state in a finite baseline domain, checks one
exact transition, and has a mutant that fires only from a state not produced by the exact init.
A separate obligations configuration checks the named properties and their extracted consequents
together on the exact model. The record-log baseline excludes frame append only to bound the
initial domain; later induction items must use configurations that include frames and their prefixes.

## <a id="finite-durability-projections-keep-the-exact-models-as-oracles"></a>Finite durability projections keep the exact models as oracles

> **SUPERSEDED in part, 2026-12-25, by "Record-log framing is a typed checksum lemma" below.**
> Exact record-log typing is implemented; the recursive parser remains the TLC oracle.

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#finite-durability-projections-keep-the-exact-models-as-oracles).
Apalache rejects recursive walks, padding and crash enumeration in the Vfs contract; the exact
record-log model also has recursive framing and parser helpers and unresolved typing gaps. Separate
finite projections keep those exact contracts unchanged while making bounded checking possible.
The Vfs projection can check its full next relation. The record projection's full next relation
inlines the Vfs crash domain and exhausted the checker heap in a frame-valued configuration, so
its Apalache driver targets open and its framing check is state-independent; TLC still compares
the full next relation and parser to the exact model. The fixed record boundaries are valid for
the proof alphabet and named fault fixtures; trace encoding remains with the exact model.

## <a id="truncate-proof-records-the-requested-cut"></a>Truncate proof records the requested cut

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#truncate-proof-records-the-requested-cut).
A state-only invariant cannot distinguish a tail retained by an invalid interior cut from a tail
legitimately preserved by extension beyond the known prefix. Recording the request and original
prefix in the harness makes that distinction explicit without adding history to the exact Vfs
contract. The mutant can then preserve every unrelated field and remain in the local state domain
while failing only the post-state theorem. The independent-root three-path configuration exercises
path selection and unchanged siblings without making directory topology part of this local fact.

## <a id="synced-file-proof-separates-data-and-parent-names"></a>Synced-file proof separates data and parent names

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#synced-file-proof-separates-data-and-parent-names).
A file sync records data, while parent directory syncs determine whether that name is durable.
Keeping those facts separate lets the arbitrary harness include a settled child whose parent name
is not durable without claiming that the parent name survived. The data facts are still required:
when pending is settled and synced data exists, live data must match it; when the durable file is
also the same name, its data must match it. The existing skipped-data control violates those facts
and the named theorem, while a parent-sync witness shows a child receiving its recorded data and
name together.

## <a id="publication-proof-separates-target-names-and-staging-leftovers"></a>Publication proof separates target names and staging leftovers

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#publication-proof-separates-target-names-and-staging-leftovers).
Publication records complete bytes for crash selection, but a staging sibling is a separate name
that may survive independently. Treating every surviving file as the publication target would
conflate those outcomes. The proof therefore forbids pending publication at staging paths and
records the target and its old durable node before a crash. A surviving target equal to the old
node is permitted; a different surviving target must have the published bytes. The skipped-data
control fails the state fact at publication and the named theorem when the new name survives.

## <a id="append-proof-bounds-the-indeterminate-tail"></a>Append proof bounds the indeterminate tail

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#append-proof-bounds-the-indeterminate-tail).
A pending append may coexist with a durable name that is not yet marked the same, so checking only
that settled state would miss a parent sync that makes it eligible. The invariant therefore requires
the synced prefix whenever an append is pending, and stable live/durable data in states that can
enter append. A synced torn tail must not exceed the live tail bound; otherwise a crash could select
that old data and violate the bound. The skipped-prefix control selects an empty unknown tail, so it
fails the prefix fact while leaving the state facts intact.

## <a id="rename-proof-preserves-every-move-pair"></a>Rename proof preserves every move pair

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#rename-proof-preserves-every-move-pair).
The named rename theorem checks the root destination, but a directory move also carries descendant
pairs whose source nodes must be copied whole. Recording the selected pair in the proof harness
makes that obligation explicit without changing the exact contract. The marker interaction is
separate: an empty append must not erase the write that preceded rename, because file sync and
parent sync settle that marker and its data in distinct steps. The mixing control and marker mutant
fail independently, so neither can hide behind the other.

## <a id="record-log-framing-is-a-typed-checksum-lemma"></a>Record-log framing is a typed checksum lemma

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-framing-is-a-typed-checksum-lemma).
TLC accepts string length and slicing but not element access, while Snowcat does not accept string
length or concatenation as sequence operations. Exact byte histories therefore use `Seq(Str)`,
and trace-only decimal encoding remains in the adapter. Keeping the token as an operator constant
allows exhaustive configurations to reject accidental token evaluation without supplying a fake
payload alphabet. The finite projection fixes frame boundaries and expands the recursive parse
into bounded steps; its framing lemma is compared to the exact parser rather than substituted for
it. The checksum control must reject a bad final checksum without misclassifying an invalid middle
line as a recoverable torn tail.

## <a id="record-log-crash-prefix-preserves-acknowledged-history"></a>Record-log crash prefix preserves acknowledged history

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-crash-prefix-preserves-acknowledged-history).
Acknowledgement is a call's return, not evidence that an interrupted append was absent. The proof
therefore separates acknowledged history from attempts and from the file-sync data. The Vfs append
theorem preserves that data's known prefix, while the framing fact determines whether an
indeterminate suffix is a complete record or a torn tail. Keeping the pre-crash durable records
in the targeted harness makes the post-state consequent checkable without treating the temporal
property as a state invariant. The record-log fault can acknowledge an append without syncing it,
so it must fail independently of the Vfs append theorem. The arbitrary domain also retains the Vfs
raw synced-prefix and tail-bound facts in states that can enter append; otherwise a synced torn
tail could violate the Vfs theorem even though its parsed records look like a valid prefix.

## <a id="proof-scale-sweep-retains-exact-oracles"></a>Proof scale sweep retains exact oracles

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#proof-scale-sweep-retains-exact-oracles).
The proof projections are useful at sizes the exact models do not enumerate cheaply, but their
largest bounded checks are not substitutes for exact comparisons. The sweep therefore keeps each
item's negative TLC control and baseline comparison, and generates a separate exact comparison at
each scale. A timeout is a boundary, not a failed theorem or a pass; it stops escalation for that
case so other projections still run. The truncate comparison's action-equivalence search grows
despite a small distinct-state set, and the rename interaction's global crash enumeration grows
with unrelated paths. The targeted root and descendant rename checks remain separate, and the
record framing scale uses explicit fixed frames so the checker does not spend its budget solving
the scale-history representation itself.

## <a id="bounded-lock-safety-is-inductive"></a>Bounded-lock safety is inductive

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#bounded-lock-safety-is-inductive).
`Held` is derived from a process's control state, so `TimedOutHoldsNothing` alone cannot
distinguish a timeout action that returned from one that incorrectly granted. The proof therefore
records the selected timeout and checks its post-state separately. Stray ownership and pending
acquisition are also distinct: a spent owner can remain after timeout or death, while a new stray
hold must originate in a pending request. The controls break those facts independently, including
a mutant that retains a spent owner but has no pending acquisition. The exact model is finite and
typed, so Apalache can check it directly; the cross-check only needs to ensure the proof harness
adds bookkeeping without changing the next relation.

## <a id="tlaps-proof-gate-and-supported-recursion"></a>TLAPS proof gate and supported recursion

The canonical decision is [DESIGN-NOTES.md](DESIGN-NOTES.md#tlaps-proof-gate-and-supported-recursion).
TLAPS 1.6.0-pre cannot import a module containing recursive operator declarations: its parser
fails before proof checking. Recursive function definitions are supported, so the exact Vfs
ancestor, zero-padding and crash-state helpers and the record parser use them instead. Trace
index decoding is adapter-only; the exact model accepts concrete frame values and still expands
their prefixes. The strict gate deliberately includes remaining quantified obligations rather
than hiding them from the default run. The synced-file induction is split by action: file sync
has target and unaffected-path facts, directory sync has separate live and durable facts, and the
remaining actions are checked individually. The crash consequents first read per-kind crash
choices that `Crash` asserted, so no backend had to expand the recursive crash-state set. TLC over
the actions without them found every assertion held and the state graph unchanged at three paths
with a staging path and moves, and at two paths with the full value alphabet; that is evidence at
small scope, not proof. The sync, publication and rename choices are now derived from proved
`CrashNodes` membership; the append choice waits on sequence typing.

The record parser is proved on frame prefixes rather than on arbitrary bytes because every log
file the record model reaches is a prefix of its attempted history's frames, possibly with an
abstract torn tail; the theorem the crash proof needs is what a prefix parses to, and the general
parser's behaviour on other bytes (legacy and corrupt input) is checked by TLC's framing lemma.

## <a id="staging-leftovers-are-a-prior-durable-state"></a>Staging leftovers are a prior durable state of their name

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#staging-leftovers-are-a-prior-durable-state). TLC found two
counterexamples once renames could use staging names. In the first, a publication leaves a staging
record at a sibling, the tree is removed and recreated, a directory is renamed onto the staging
name, and a crash recovers the staging file there. That outcome matches a real filesystem: the
parent directory was never synced, so its durable entries can still hold the temporary file under
that name. It violated `RenameAtomic` only because the model keeps the file in a separate staging
record rather than in the destination's durable entry. In the second, the same rename followed by a
sync of the parent still let a crash recover the staging file, which no filesystem allows; only a
crash ever cleared staging records.

Rejected: forbidding staging names as move endpoints. It made the first counterexample unreachable
and covered only the root pair, not paths moved within a renamed directory, and the engineer chose
to let client renames use those names. Rejected: folding the staging file into the durable entry.
A durable entry holds one node, while a staging record is an additional possibility beside an
absent durable entry. The descendant case follows the model's existing treatment of a moved
directory, which already lets a carried durable entry replace the destination's. The post-sync
guarantee is a new property named after `SyncedFileSurvives`, so `RenameAtomic` keeps its name and
its no-mixture meaning.

## <a id="memfs-case-modes-follow-the-windows-upcase-table"></a>MemFs case modes follow the Windows upcase table

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#memfs-case-modes-follow-the-windows-upcase-table). The question
arose from a rename that changes only a name's case: on NTFS that is a rename of one name in
place, while a case-sensitive `MemFs` and the exact-spelling `OsFs` trace treat it as a move
between two names. A `MemFs` that can behave either way lets tests on Linux reproduce what a
Windows host does. The mode is fixed at construction because changing it later could make names
that already coexist compare equal. The comparison follows the per-code-unit Windows table rather
than Unicode case folding, because the point is to reproduce the Windows behavior, not a
linguistic notion of case; Unicode folding would also fold characters above U+FFFF, which Windows
names never fold. Recording the table once, instead of tracking it across Windows releases, is
acceptable because `MemFs` is a testing affordance.

## <a id="windows-bmp-upcase-is-recorded-as-non-overlapping-runs"></a>Windows BMP upcase is recorded as non-overlapping runs

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#windows-bmp-upcase-is-recorded-as-non-overlapping-runs). The
invariant locale and native one-code-unit mapping are independent sources, and ordinal comparison
checks the pairs without assuming which spelling is canonical. The comparison is one code unit
at a time so that a Unicode expansion cannot masquerade as a Windows name fold. The runs were
deliberately kept disjoint: an overlapping stride could save another field but would require
scanning earlier runs, so it would make a binary-search lookup incorrect.

## <a id="spelling-only-renames-are-one-path-in-durability-traces"></a>Spelling-only renames are one path in durability traces

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#spelling-only-renames-are-one-path-in-durability-traces). The
recorder previously skipped an exact same-spelling rename but could emit a move between two
spellings that the backend compared equal. Emitting a self-pair move would violate the
contract's move assumptions; omitting the action would miss a successful rename and would not
prove the model accepts it. A distinct `Rename` action names the one path and lets the trace
dispatch to the contract's existing in-place behavior.

## <a id="move-descriptions-describe-real-renames"></a>Move descriptions describe real renames

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#move-descriptions-describe-real-renames). The rename proofs need
the root pair, a unique source for each placed path, and no path both moved and placed: without
them `Move` can blank its own destination or choose an arbitrary source. Rejected: making `Move`
check the rules. A malformed description would then make its move impossible, so every property
holds of it vacuously; in a trace the event could not be replayed, and TLC would report the
implementation as diverging from the contract when the fault is the recorder's. A rename in place
stays idempotent because `Rename` handles it before `Move`; putting it through `Move` as a self
pair would make `Move` delete the name and would need an identity case in every part of it.

## <a id="the-proofs-type-the-state-with-their-own-invariant"></a>The proofs type the state with their own invariant

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-proofs-type-the-state-with-their-own-invariant). The proofs
had taken `TypeOK` as a hypothesis of each induction step without proving it held, and TLC found a
state where it does not: with a `Values` set that is not closed under prefixes, a crash can leave a
torn file whose known prefix lies outside every enumerated prefix set. Two ways to repair it were
considered. Making `TypeOK` itself inductive would need either an assumption that `Values` is
prefix-closed, which constrains every configuration and trace, or a wider torn-file set that TLC
would then have to enumerate. The smaller invariant asks only what the proofs read, so it needs no
assumption about which values exist, only that they are string sequences of bounded length.
It was chosen first because it suffices for the synced-file and publication theorems and can be
widened later if a proof needs `TypeOK`'s content facts. The staging fact sits beside it because
`NodeShape` is otherwise exactly what the typing gives, so proving the two together leaves
`NodeShape` with no induction of its own.

## <a id="a-carried-durable-entry-keeps-its-sources-identity"></a>A carried durable entry keeps its source's identity

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-carried-durable-entry-keeps-its-sources-identity). TLC found
it while checking the append invariant against directory moves, which no harness had combined
before: a directory sync left an old durable file at a path, the file was removed and a new one
published there, and moving the directory set the carried path's flag although the durable entry
was the old file. Only five-path configurations with directory moves reach it, and their full state
space is too large for a routine tier, so the guard is an action property in the rename tree
harness, whose arbitrary initial states already include a carried entry whose flag is false.

## <a id="append-and-rename-proofs-rest-on-recorded-sync-facts"></a>Append and rename proofs rest on recorded-sync facts

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#append-and-rename-proofs-rest-on-recorded-sync-facts). The
earlier append invariant had been checked only with no moves and no staging paths. Under moves its
settled-data fact failed: a published file with an unsynced append, once renamed, is pending
`rename` with live bytes that extend its recorded data rather than equal it. Its durable-data and
stable-data facts duplicated what the recorded-sync facts state for every path, and its parent-name
fact is not needed by the theorem. Reducing it to the facts the crash consequent and the append
action need left an invariant that is local to one path. The recorded-sync facts sit in the
contract model because both the rename and append proofs need them, and those harnesses declare
different variables, so neither proof module can extend the other. Deleting the asserted append
choice once it was derived makes `Crash` more permissive, so the proved theorem is the stronger
one; TLC reached the same verdicts on every configuration after the deletion.

## <a id="the-record-log-states-its-tokens-and-file-size"></a>The record log states its tokens and file size

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#the-record-log-states-its-tokens-and-file-size). Two ways to make
the Vfs theorems apply to the log's file were weighed. Assuming the derived facts about the
instance's value set directly would have been short, and TLC would have checked it, but it ties every
configuration to one derived set and leaves the proof resting on a property of how that set happens
to be built. Stating what the configured constants satisfy, and deriving the rest, keeps the
assumptions about inputs and makes the derivation part of the proof. A first version assumed the
configured sets finite; finiteness is more than the instance needs, and the log's file-size limit
already bounds every value, so the assumption is that bound. The payload set need not be finite at
all: a frame is eleven tokens whatever its payload.

## <a id="record-log-proofs-rest-on-the-phase-shape"></a>Record-log proofs rest on the phase shape

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-proofs-rest-on-the-phase-shape). Proving
`CrashInvariant` itself was the first candidate, since TLC already checks it inductively. Its conjuncts
are about what reads report, so every action proof would pass each of them through the parser. The
shape states the bytes instead, and the parser's closed form is applied once, where a read is taken.
Stating which phase allows which file also makes each action's proof a case of one phase, and the
crash case a walk over the Vfs crash nodes at one path. The shape's limit fact (a tail is
indeterminate exactly when its limit is non-zero) is what lets an open that reads `ok` conclude the
synced data is exactly the frames of the records it read.

## <a id="record-log-client-theorems-assume-no-seeded-fault"></a>Record-log client theorems assume no seeded fault

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#record-log-client-theorems-assume-no-seeded-fault). The faults are
constants of one specification rather than separate specifications, so a theorem names the
configuration it covers. Restricting the theorems to `Fault = "none"` states exactly the behaviors the
implementation can produce; the seeded configurations exist to show the properties can fail, and their
outcomes are checked by TLC rather than proved.

## <a id="a-torn-record-file-is-stated-on-its-frames"></a>A torn record file is stated on its frames

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#a-torn-record-file-is-stated-on-its-frames). `RawTorn` had been
defined as what the non-accepting reader reports, so without a seeded fault `TornTailRecognized`
compared the reader with itself except for an indeterminate tail; it had force only in the checksum
control, where reads accept torn lines. A probe that made the parser read an unterminated final
line as complete survived every property. The PV-3.4.1 closed form already fixed the parser's
answer on frame prefixes, but only in the proofs; restating `RawTorn` on frames gives TLC a check
that can fail, at the cost of re-proving that every file the shape allows is classified correctly.
Defining it as "the final line is not a frame" alone was rejected because it calls a legacy first
line and a file with an earlier corrupt line torn, which the reader rightly reports otherwise.
`TornTailFact`, which followed from the old definition, no longer holds and was nowhere cited.

## <a id="staging-and-carry-rules-have-checks-that-can-fail"></a>Staging and carry rules have checks that can fail

The canonical decision is
[DESIGN-NOTES.md](DESIGN-NOTES.md#staging-and-carry-rules-have-checks-that-can-fail). The milestone's
probes found that no TLC configuration reached two staging rules, because every staging path sat
below a directory and every harness started with no staging, and that the carry rule was checked
only by a harness the probe tool could not mutate across. The TLAPS proofs need all three rules, but
a proof is not a check a milestone reruns per change. A three-path root configuration was tried
first and its state space did not finish in minutes; two root paths reach the same rule in
seconds.