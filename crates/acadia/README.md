# acadia

A specified filesystem contract, with a real backend, an in-memory backend that
models durability, and a deterministic fault injector.

acadia defines `Vfs`, the complete set of filesystem operations a storage engine
needs, and owns its semantics instead of inheriting whatever `std::fs` does on a
given platform. Code written against `Arc<dyn Vfs>` can run on disk in production
and fully in memory, with scripted failures, in tests. It is the filesystem layer
under [`canopy`](https://crates.io/crates/canopy).

## The contract

- **UTF-8 logical components.** Every normal component of a VFS path is valid UTF-8;
  directory entries are returned as `String`. A non-UTF-8 input component or native directory
  entry is refused as `InvalidInput`, never lossy-converted. Physical roots remain backend
  configuration, and Acadia intentionally does not impose Canopy's narrower name grammar.
- **Path-oriented and object-safe.** Every operation names a path and returns an
  owned result, so a `Vfs` works as `Arc<dyn Vfs>` and can be shared across threads.
- **Errors are values.** Every fallible operation returns `VfsResult<T>`. Failures
  are reported as a `VfsError` with a crate-owned `VfsErrorKind` (for example
  `NotFound`), never as a panic.
- **Durability is explicit.** `write`, `append`, and `truncate` change contents but
  promise nothing about durability; bytes are durable only once `fsync` returns.
- **Rename is atomic, not durable.** `rename` replaces the destination atomically.
  The destination parent must be `fsync`'d to make the new name durable; a
  cross-directory move also requires the source parent to be synced to make the old
  name's removal durable.
- **Exclusive locks are owned.** `lock_exclusive` returns a guard whose lifetime is
  the lock. Process death releases it once no inherited Unix open-description remains;
  callers that fork must close or `exec` away descriptors inherited by the child.
- **Range locks never wait.** `try_lock` takes a shared or exclusive lock on a whole
  file or a byte range, refuses a conflict at once with `Locked`, and is released when
  its guard drops or its process dies. Every guard is its own holder. Keep data out of
  locked ranges: Windows refuses reads and writes inside them, and `MemFs` does too.
  `lock` takes the same locks and waits instead, until a release or a holder's death
  lets it in.
- **Publication is all or nothing.** `publish_new` creates a file only where nothing
  is, never visibly incomplete, and complete or absent after a power loss.

`signal` additionally provides `Signal`, a level that is raised, lowered and waited on:
a manual-reset `win-sync-sys` `Event` on Windows (`AsHandle`, and `event` for a
thread-pool wait), an `eventfd` on Linux (`AsFd`), and a
mutex and condition variable elsewhere and in tests. `PlatformSignal` names the
platform's own, and `wait_native` waits on a borrowed event or descriptor with the
platform's own wait, without lowering it.

## Backends

| Type | Purpose |
|---|---|
| `OsFs` | Passthrough to the operating system; it maps `std::io::Error` onto `VfsErrorKind`. |
| `MemFs` | A complete in-memory filesystem with separate *live* and *durable* states. `fsync` of a file makes its bytes durable; `fsync` of a directory makes its entries durable. `simulate_crash` ends this process view and discards everything not yet durable; `simulate_restart` also returns a distinct successor view. `another_process` gives a second simulated process over the same tree, and `abandon` releases a process's locks as its death would. |
| `FaultyFs<V>` | Wraps any backend and applies a `FaultPolicy`: fail an operation, tear a write, corrupt a read, or observe a call, on chosen paths at chosen moments. No randomness -- every fault fires on a declared schedule. |

`MemFs::new()` is case-sensitive. `MemFs::new_case_insensitive()` instead compares names with
Windows' locale-independent UTF-16 code-unit uppercasing while retaining each entry's spelling.
A rename that changes only case updates that spelling in place; an unsynced spelling reverts to
the durable spelling on a crash. The mode is fixed for process views, forks and restarts.

`read_root` additionally provides `ReadRoot`/`OsReadRoot`, read access anchored to a
directory handle for paths that come from untrusted input.

## Model trace validation

The opt-in `model-trace` feature adds `MemFs::trace_locks()`. The sink is shared by that
filesystem's simulated process views; it records BoundedLock events in memory and can write
them as NDJSON with `LockTrace::write_to`. `cargo test -p acadia --features model-trace`
checks recorded executions against [BoundedLockTrace.tla](spec/BoundedLockTrace.tla) with
the pinned TLC. It reports a skip when Java or the jar is absent; set `ACADIA_REQUIRE_TLC=1`
to fail instead. The jar digest is shared with the PowerShell tooling in
[tlc-toolchain.json](../../tools/lib/tlc-toolchain.json). Rejected traces and their TLC logs
are retained under `target/acadia-model-traces/`. `ACADIA_TLC_JAVA` and `ACADIA_TLC_JAR` can
override discovery; an existing jar must still match the pin.
Feature-enabled unit tests record `MemFs` locks automatically and validate them when their last
view or guard ends. A range is checked in each maximal overlap it participates in; disjoint
exclusive holders remain separate model resources. Integers above TLC's signed 32-bit JSON
limit are recorded as decimal strings and deserialize back to their original values.

With `model-trace`, every `MemFs` also records durability from construction, even if its caller
never requests the sink. `MemFs::trace_durability()` returns that history, including mutations
before the call. Forks get independent histories with their initial state copied; process views
and restarts share a sink. A trace explicitly validated by acadia's test helper is not validated
again on drop. Empty traces do not start TLC.

Canopy's tests enable this feature in their dev dependency. By default each test process prints
its seed and samples 1% of its non-empty durability traces; `ACADIA_DURABILITY_SEED` sets the
`u64` seed (decimal or `0x` hex), and `ACADIA_DURABILITY_SAMPLE` sets a percentage from `0` to
`100` (`none`/`off` or `all`/`full` also work). `ACADIA_DURABILITY_SAMPLE_SIZE` and
`ACADIA_DURABILITY_SAMPLE_SEED` are aliases. Selection is stable for named test threads and
each filesystem's ordinal in that thread; a fixed seed reproduces it across runs. `0` records
but does not validate. `all` requires TLC; it is the milestone gate:

```powershell
$env:ACADIA_DURABILITY_SAMPLE = 'all'
$env:ACADIA_REQUIRE_TLC = '1'
cargo test -p canopy --features model-trace
```

Each selected, non-empty trace reports its event count and validation time. Four traces can be
validated concurrently by default; `ACADIA_DURABILITY_JOBS` sets the positive limit. Automatic
traces up to eight events use the DFS/BFS pair; longer ones use
BFS alone, whose postcondition checks that every event was consumed. Explicit validation retains
both searches. Progress reports completed, active and queued validations and their rate; set
`ACADIA_DURABILITY_PROGRESS` to a directory to also publish per-process JSON snapshots there.
Rejected traces and TLC logs stay under `target/acadia-model-traces/`.

The public durability contract has a separate [VfsDurabilityTrace.tla](spec/VfsDurabilityTrace.tla)
adapter. Its NDJSON header is `{"event":"Metadata","model":"VfsDurability","paths":[...],
"parents":[...],"moves":[...],"staging":[...]}`; each parent entry names `path` and `parent`
(`0` is the implicit root); `moves` and `staging` may be omitted when empty. Events use the
contract's action names. `Write` and `PublishNew`
carry `value`; `AppendFile` carries `suffix` and its resulting `value`; `Truncate` carries `len`
and its resulting `value`; `Copy` carries `from`, `to` and optionally `value`. Values are
lowercase hex (`00` is the contract's zero token). A `Move` names `from` and `to`, and includes
`pairs` when a directory move needs them. `Rename` names one existing `path`: a spelling-only
rename leaves its model identity and state unchanged, and it is not a configured move. Optional `live` and `durable` observations contain
`path`, `kind`, and, for known file bytes, `value`; they never use inode identities. The Rust
TLC runner dispatches this format separately from legacy `MemFsDurability` metadata.

`OsFs::trace_durability(root)` opts in to this format for one scope. The root may be absent or
already exist; an existing regular-file/directory tree is recorded as an `initial` baseline, not
as evidence of earlier fsyncs. The sink is shared by all `OsFs` values for that root and is
released when its callers drop it. Failed operations and operations crossing separate scopes are
not recorded. Traced appends and truncates materialize their resulting bytes so the contract can
check them; this opt-in cost is not paid by ordinary `OsFs` operations. For an external
crash boundary, `VfsDurabilityTrace::crash()` records `Crash`; after remounting,
`VfsDurabilityTrace::observe(&paths)` records `Observe` with the live kinds and known bytes of
regular files and directories, including absent paths. The observation does not claim those
bytes were synced.

Run native Windows or Linux durability traces with
`cargo test -p acadia --features model-trace --test model_trace vfs_durability::osfs_native_trace vfs_durability::osfs_rejects_a_changed_value`.
Set `ACADIA_REQUIRE_TLC=1` to require the pinned TLC instead of skipping validation when it is
unavailable. The tests exercise public mutations, syncs and publication, and an existing scope
as a baseline. The rejection control changes an append's resulting value in a real OsFs trace;
TLC must reject it. These are operation traces, not crash tests.

On Linux, `OsFs::trace_locks(path)` opt-in records native range-lock acquisitions, releases,
and bounded worker transitions on that path. Keep the returned sink while guards or workers
are observed. The Unix worker emits `TakeStray` and `ReleaseStray` when it observes a kernel
grant after all callers expired and releases it for no caller. A bounded guard emits `Release`
when it is dropped. These traces can be sent to Windows through the same handoff below.

On Windows, `OsFs::trace_locks(path)` records native range-lock calls too. A bounded
overlapped wait emits `Cancel` when `CancelIoEx` is observed, followed by `Expire` when
cancellation wins or `Grant` when completion wins. `Cancel` is a stuttering implementation
detail in the BoundedLock trace spec; it does not change the model's state.

`OsFs::trace_waiter_queue(path, mode, span)` separately records the Unix queue mechanism against
[WaiterQueueTrace.tla](spec/WaiterQueueTrace.tla): requests, worker start and kernel grant, claims,
deadline arrival and expiry, unclaimed release and guard release. It records queue and due
snapshots under the queue mutex and preserves deadline ordering as six 21-bit chunks.

`RecordLog::trace()` records public operations on either backend; `RecordLog::open_with_trace`
continues a sink after reopening. An externally written tail observed as torn emits `TornTail`
once, with the known records; the trace models an indeterminate suffix, not the raw bytes.
Failed `RecordLog::append` calls already record their own interrupted append and do not emit a
duplicate event. The OsFs trace tests run with
`cargo test -p acadia --all-features --test model_trace record_log_osfs`; set
`ACADIA_REQUIRE_TLC=1` to require the pinned TLC.

For WSL, run [check-acadia-model-traces-wsl.ps1](../../tools/check-acadia-model-traces-wsl.ps1)
from Windows. It records an explicit witness and an automatic `MemFs` unit-test trace under WSL,
then runs the Rust tests on Windows to replay the recorded traces with the pinned TLC. It also
records two OsFs durability traces and a separate rejection control under WSL, runs the native
Windows durability tests, and checks that Windows accepts the WSL traces and rejects the control.
The recordings are shared through `.scratch/`; pass `-Keep` to retain them after success, and set
`ACADIA_REQUIRE_WSL=1` to fail rather than skip when WSL is unavailable. For manual handoff, set
`ACADIA_TLC_RECORD_DIR` to a shared directory on WSL and run
`cargo test -p acadia --features model-trace --test model_trace vfs_durability::osfs_wsl_handoff`;
set `ACADIA_TLC_REPLAY_DIR` to that directory on Windows and run the same Rust test with
`ACADIA_REQUIRE_TLC=1`. The accepted traces are in `durability/` and the rejection control is in
`durability/controls/`. For other Linux recordings, these variables also hand off lock and queue
traces; a missing local TLC records rather than silently discarding evidence.

### Linux crash suite

Run [run-acadia-crash-suite.ps1](../../tools/run-acadia-crash-suite.ps1) from Windows:

```powershell
pwsh tools/run-acadia-crash-suite.ps1
pwsh tools/run-acadia-crash-suite.ps1 -Sample 8 -Seed 1 -Keep
pwsh tools/run-acadia-crash-suite.ps1 -Filesystem xfs -Scenario record-open-cuts-torn -Keep
```

The driver builds [crash_suite.rs](tests/crash_suite.rs) under WSL, runs it as root (`wsl -u root`),
and replays every recording with the pinned Windows TLC. The guest needs `dmsetup`, `losetup`,
`mount`, `umount`, `mkfs.ext4`, `mkfs.xfs` (Ubuntu: `xfsprogs`), and the `dm-flakey` module. Each
boundary uses a fresh 384 MiB sparse loop image in `/var/tmp`; the suite never reboots WSL or
uses the host-mounted `/mnt` as its target filesystem. It suspends without freezing or flushing,
switches to `drop_writes`, unmounts, removes the mapper and remounts the loop device. The driver
retains failed runs; `-Keep` also retains successful evidence under `.scratch/acadia-crash/`.

The default selects every boundary on ext4 and XFS, including before the first operation. The
scenarios cover each named theorem in [VfsDurability.tla](spec/VfsDurability.tla) and
[RecordLog.tla](spec/RecordLog.tla). `-Sample N` selects N distinct boundaries over the chosen
filesystems with a reproducible seed (default `1`); `-Sample 0` is the full run. `-Scenario`
selects one scenario, and `-Parallel` controls Windows TLC replay (default `4`). The manifest
records the kernel, seed, sample, total boundaries, producer elapsed milliseconds and each trace's
scenario, boundary and operation; replay checks the named safety properties as well as trace
acceptance. The driver prints producer elapsed time; use `-Keep` to retain the manifest and
traces for diagnosis.

For crash states inside an operation, run the same driver with `-Prefixes`:

```powershell
pwsh tools/run-acadia-crash-suite.ps1 -Prefixes -Keep
pwsh tools/run-acadia-crash-suite.ps1 -Prefixes -Filesystem xfs -Scenario page-append -Keep
```

This mode records every `dm-log-writes` entry after filesystem setup and replays each prefix into
a fresh loop image on ext4 and XFS. It also replays each sector prefix of data writes overlapping
the page-spanning record's physical extents. The record-log scenario starts with a synced record
ending one byte before a 4096-byte page boundary, then appends a second record across it. The
manifest records raw file lengths and whether recovery observed a torn final record; the named
contracts are checked with Windows TLC. The page-spanning run observed only the synced prefix or
the complete second record on ext4 and XFS, not a torn state; that finding is not a guarantee
that other kernels or devices cannot produce one.

The stock WSL kernel does not build `dm-log-writes`. The driver loads it automatically when
missing; to build it explicitly, run [build-dm-log-writes.sh](../../tools/build-dm-log-writes.sh)
as root in WSL: `bash tools/build-dm-log-writes.sh --load`. It fetches the exact Microsoft kernel
tag for `uname -r`, verifies the pinned commit for the current kernel, builds from `/proc/config.gz`
with the matching GCC major version, and caches the source and module under
`/var/tmp/acadia-dm-log-writes/<release>/`. It needs Git, make, GCC and its plugin headers, flex,
bison, libelf headers, pahole, and module tools (Ubuntu: `git build-essential gcc-13 gcc-13-plugin-dev
flex bison libelf-dev pahole kmod`). WSL's module directory is rebuilt on a guest restart, so
`--load` installs and loads from the persistent cache again. Set `ACADIA_KERNEL_COMMIT` to pin a
future tag explicitly; the script prints the fetched commit. `ACADIA_KERNEL_JOBS` controls build
parallelism (default `4`). The module is built externally from upstream source, not vendored.
The build may report BTF generation skipped because WSL does not ship `vmlinux`; it preserves the
running kernel's BTF module-layout option, so the module struct still matches.

### Inductive proof harness

Run the finite arbitrary-state harnesses and exact action-obligation checks with:

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityProof.tla -Tier item -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogProof.tla -Tier item -FailFast
```

[VfsDurabilityProof.tla](spec/VfsDurabilityProof.tla) and [RecordLogProof.tla](spec/RecordLogProof.tla)
separate initiation from one-step consecution over arbitrary states. Their controls must violate the
baseline invariant; their obligations configurations check the extracted action consequents beside
the named client properties on the exact models. The record-log baseline omits frame append to keep
its domain small; the framing proof adds frame values and stronger invariants. The Vfs three-path
obligations configuration is milestone-tier; run it explicitly with
`pwsh tools/run-tlc.ps1 -Spec crates/acadia/spec/VfsDurabilityProof.tla -Config crates/acadia/spec/VfsDurabilityProof-Obligations.cfg`.

The truncate proof calibrates that harness with a local arbitrary domain: one file at a time,
known and torn values, and all cuts from zero through extension. Its mutant retains the tail after
a strict interior cut; its witnesses require zero, boundary, interior and extension cases.

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityTruncateProof.tla -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityTruncateCheck.tla -FailFast
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/VfsDurabilityTruncateApalache.tla -Command check -Init TruncateArbitraryInit -Next TruncateProofNext -Invariant TruncateProofInvariant -Length 1 -Config crates/acadia/spec/VfsDurabilityTruncateApalache-Three.cfg -HeapGB 4
```

The synced-file proof checks settled live data, durable data and parent names separately. Its
arbitrary domain includes a child whose parent name is not durable, and the existing
`file-sync-skips-data` control must violate both the invariant and the named theorem.

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilitySyncProof.tla -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilitySyncCheck.tla -FailFast
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/VfsDurabilitySyncApalache.tla -Command check -Init SyncArbitraryInit -Next SyncApalacheNext -Invariant SyncInvariant -Length 1 -Config crates/acadia/spec/VfsDurabilitySyncApalache.cfg -HeapGB 4
```

The publication proof separates a surviving target name from independent staging leftovers. It
checks the existing `publish-skips-data` control and explicitly witnesses the new name, the old
durable name, and a staging sibling surviving while the target is absent.

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityPublicationProof.tla -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityPublicationCheck.tla -FailFast
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/VfsDurabilityPublicationApalache.tla -Command check -Init PublicationStagingInit -Next PublicationCrashNext -Invariant PublicationProofInvariant -Length 1 -Config crates/acadia/spec/VfsDurabilityPublicationApalache-Staging.cfg -HeapGB 4
```

The append proof checks the synced prefix and the bound on an indeterminate tail. It includes known,
partial and torn crash outcomes, a synced torn prefix, and the existing `append-loses-prefix`
control. The arbitrary domain checks the full exact next relation; Apalache uses a targeted append
driver and explicit crash states.

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityAppendProof.tla -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityAppendCheck.tla -FailFast
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/VfsDurabilityAppendApalache.tla -Command check -Init AppendArbitraryInit -Next AppendFileStep -Invariant AppendProofInvariant -Length 1 -Config crates/acadia/spec/VfsDurabilityAppendApalache-Three.cfg -HeapGB 4
```

The rename proof checks ordinary file moves, directory-root pairs and descendant pairs separately.
It also checks that an empty append preserves `rename-write`, file sync settles it to `rename`, and
parent sync installs the recorded data. The existing destination-mixing control must fail.

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityRenameProof.tla -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityRenameInteraction.tla -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityRenameCheck.tla -FailFast
```

The record-log framing proof distinguishes complete frames, every proper prefix, a failing final
checksum, a failing middle checksum and a legacy frame. It checks `TornTailRecognized` on the exact
recursive parser; the finite Apalache projection checks the same framing lemma and its checksum
control. Trace configurations supply encoded record histories as `Seq(Str)` and a token primitive;
exhaustive configurations leave token evaluation disabled.

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogFramingProof.tla -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogApalacheCheck.tla -FailFast
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/RecordLog.tla -Command typecheck -HeapGB 4
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/RecordLogApalache.tla -Command check -Init Init -Next ApalacheStep -Invariant FramingLemma -Length 0 -Config crates/acadia/spec/RecordLogApalache-Framing.cfg -HeapGB 4
```

The crash-prefix proof checks acknowledged records, attempted history and the durable prefix across
arbitrary states. It separately checks the Vfs append theorem and post-crash framing, and witnesses
synced-only, complete-unacknowledged and torn crash outcomes. The `append-without-sync` control
must violate both the invariant and the named theorem.

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogCrashProof.tla -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogCrashCheck.tla -FailFast
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/RecordLogCrashApalache.tla -Command check -Init ProofLaterInit -Next ProofCrashStep -Invariant ProofInvariant -Length 1 -Config crates/acadia/spec/RecordLogCrashApalache-Crash.cfg -HeapGB 4
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/RecordLogCrashApalache.tla -Command check -Init BoundedArbitraryInit -Next ProofSyncStep -Invariant BoundedSyncInvariant -Length 1 -Config crates/acadia/spec/RecordLogCrashApalache-BoundedArbitrary.cfg -HeapGB 4
```

### Proof scale sweep

Run [run-acadia-proof-scale.ps1](../../tools/run-acadia-proof-scale.ps1) to generate and check
the proof projections at increasing sizes. The Vfs levels use 3 paths/3 bytes, 5 paths/8 bytes,
and 8 paths/16 bytes; record-log levels use 1, 2 and 3 records (11, 22 and 33 bytes). The
interaction case checks all four steps. The sweep retains each case's exact TLC comparison and
can also run the existing negative controls and baseline comparisons.

```powershell
pwsh tools/run-acadia-proof-scale.ps1 -Mode scale -Levels '1,2,3' -TlcScale
pwsh tools/run-acadia-proof-scale.ps1 -Mode tlc -TlcTimeoutSeconds 600
pwsh tools/run-acadia-proof-scale.ps1 -Mode tlcscale -Levels 3 -Filter 'sync,append'
pwsh tools/run-acadia-proof-scale.ps1 -Mode scale -Levels 3 -Filter 'framing,crash' -TlcScale
```

`-List` prints the cases, `-FailFast` stops on the first failure, and `-Report` selects the JSON
report path. Generated configurations and per-case logs stay under `.scratch/acadia-proof-scale/`.
Apalache timeouts and TLC timeouts are recorded as such, never as passes; higher levels for that
case are skipped after a timeout so the remaining projections can still run.

### Bounded-lock proof

[BoundedLock.tla](spec/BoundedLock.tla) is finite and typed, so
[BoundedLockProof.tla](spec/BoundedLockProof.tla) uses that exact model directly in Apalache.
The arbitrary TLC domain has three processes, two bounded; the scale configurations use eight
and sixteen processes, with four and eight bounded. The proof checks holder compatibility,
timeout action consequents, and the spent owner versus pending acquisition of a stray hold.
The negative controls must fail.

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/BoundedLockProof.tla -Tier item -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/BoundedLockProofCheck.tla -FailFast
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/BoundedLockProof.tla -Command check -Init ProofArbitraryInit -Next ProofNext -Invariant ProofInvariant -Length 1 -Config crates/acadia/spec/BoundedLockProof-Scale.cfg -HeapGB 4
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/BoundedLockProof.tla -Command check -Init ProofArbitraryInit -Next ProofNext -Invariant ProofInvariant -Length 1 -Config crates/acadia/spec/BoundedLockProof-Scale-16.cfg -HeapGB 4
```

The broad scale configurations are evidence-tier for TLC; use Apalache for those sizes. The
fixed timeout and negative-control configurations remain item-tier and are checked by TLC too.

### TLAPS proofs

[run-tlaps.ps1](../../tools/run-tlaps.ps1) runs the pinned TLAPS release under WSL Ubuntu with
`--strict`; any unproved obligation fails the command. It verifies the pinned commit before running
and can restore the verified asset with `-Install`. The proof modules are listed in
[tlaps-toolchain.json](../../tools/lib/tlaps-toolchain.json).
An open proof stays in the default strict run, so the gate fails until it is finished; what the
modules prove is in [DESIGN-NOTES.md](DESIGN-NOTES.md#tlaps-proof-gate-and-supported-recursion).

```powershell
pwsh tools/run-tlaps.ps1 -List
pwsh tools/run-tlaps.ps1
pwsh tools/check-run-tlaps.ps1
```

## Example

```rust
use std::path::Path;

use acadia::{Fault, FaultOp, FaultPolicy, FaultyFs, MemFs, Vfs, VfsErrorKind, When};

let fs = MemFs::new();
let dir = Path::new("/data");
let file = dir.join("record");
fs.create_dir_all(dir).unwrap();
fs.fsync(dir).unwrap(); // make the directory itself durable

// Written but not yet durable: a crash loses it. The old view is ended.
fs.write(&file, b"v1").unwrap();
let fs = fs.simulate_restart();
assert!(!fs.exists(&file).unwrap());

// Durable once the file and its directory entry are fsync'd.
fs.write(&file, b"v1").unwrap();
fs.fsync(&file).unwrap();
fs.fsync(dir).unwrap();
let fs = fs.simulate_restart();
assert_eq!(fs.read(&file).unwrap(), b"v1");

// Scripted fault: the first fsync of `record` fails.
let policy = FaultPolicy::new().inject(
    FaultOp::Fsync,
    &file,
    Fault::Fail(VfsErrorKind::Other),
    When::Once,
);
let faulty = FaultyFs::new(fs, policy);
assert!(faulty.fsync(&file).is_err());
assert!(faulty.fsync(&file).is_ok());
```

Faults can also target paths by pattern (`FaultPolicy::inject_matching` with a
`PathMatcher`) and be held back until the test opens a `FaultGate`
(`FaultPolicy::inject_gated`), so setup runs clean and only the operation under test
fails.

## Coordination Implementations

`coord::file::FileFactory` and `coord::shared::SharedFactory` implement the same creation,
admission, ownership, recovery, count and notification contract. Choose a factory explicitly
through the storage engine's coordination option; a root's reservation records its implementation
identity, and opening through a different implementation is refused rather than silently sharing
incompatible locks. The file-based backend remains the default and an independently supported
baseline.

The shared implementation uses aligned atomic words in an unnamed file-backed mapping on local
Windows/Linux filesystems, and owned atomic storage with the same epoch rules for MemFs. Per-
participant liveness proves whether an epoch can still be trusted; last-participant loss or an
unrecognized boot requires explicit recovery. Writer holds and attachment/registry resources
retain that epoch independently of the original participant borrow. Count sampling takes no
writer lock, and one shared-backend poller per process provides bounded one-shot notices.

The state and recovery contracts are in [DESIGN-NOTES.md](DESIGN-NOTES.md), with rationale in
[DESIGN-RATIONALE.md](DESIGN-RATIONALE.md). Native process and raw coordination benchmarks are
described in [README.md](../canopy-lock-holder/README.md#coordination-implementation-comparison).

## Sealed Native Waits

`EventSignal::sealed_wait_only` on Windows and `EventFdSignal::sealed_wait_only` on Linux lend
owned wait capabilities whose raw targets cannot be extracted by safe code. Clones retain the
same kernel object, waits preserve its level, and Debug hides its identity. Windows uses
acadia's `SealedWaitOnlyEvent`, constructible only from `EventSignal`, so its manual-reset mode is
part of the type's provenance; Linux uses `SealedWaitOnlyFd`, with `wait`, `watch` and opaque `wait_object`
targets for `wait_native_any`. Custom Linux integration requires unsafe `as_waitable_fd` and must
never read, write or otherwise mutate the signal through that descriptor or a duplicate.
The existing unsealed owner APIs remain available as separate lower-layer capabilities.

## Platform notes

On Unix, `OsFs::lock_exclusive` uses `flock`; on Windows the exclusion comes from the
file's share mode.

## Minimum supported Rust version

Rust 1.98.

## License

MIT

### Apalache durability projections

[VfsDurabilityApalache.tla](spec/VfsDurabilityApalache.tla) and
[RecordLogApalache.tla](spec/RecordLogApalache.tla) are separate finite projections; the exact
contracts remain the TLC oracle. The Vfs projection supplies an ancestor closure and zero padding,
and enumerates crash choices over a finite node domain. The record-log projection bounds framing and
parsing to three records and uses the explicit frame and legacy line lengths. Its Apalache action
check drives `Open` separately from the full next relation, which TLC cross-checks against the exact
model. The Vfs TLC comparison checks the full next relation for one and two paths; three-path
configurations compare non-crash actions and per-path crash choices. The record projection's full
next relation is not an Apalache gate: inlining its Vfs crash choices exhausted the checker heap
in the frame-valued configuration.

```powershell
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/VfsDurabilityApalacheCheck.tla -FailFast
pwsh tools/run-tlc-all.ps1 -Spec crates/acadia/spec/RecordLogApalacheCheck.tla -FailFast
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/VfsDurabilityApalache.tla -Command typecheck -HeapGB 4
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/VfsDurabilityApalache.tla -Command check -Init Init -Next Next -Invariant TypeOK -Length 1 -Config crates/acadia/spec/VfsDurabilityApalache.cfg -HeapGB 4
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/RecordLogApalache.tla -Command typecheck -HeapGB 4
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/RecordLogApalache.tla -Command check -Init Init -Next ApalacheStep -Invariant BoundedInvariant -Length 1 -Config crates/acadia/spec/RecordLogApalache.cfg -HeapGB 4
pwsh tools/run-apalache.ps1 -Spec crates/acadia/spec/RecordLogApalache.tla -Command check -Init Init -Next ApalacheStep -Invariant FramingInvariant -Length 0 -Config crates/acadia/spec/RecordLogApalache.cfg -HeapGB 4
```

The `-Control` configurations are negative controls: use the corresponding `BoundedMutant` and
expect Apalache exit `12`. The exact record-log typing gaps remain separate work; the projection
is typed and checked independently.
