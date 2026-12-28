// Copyright (c) Michael Grier.

//! The in-memory mock [`Vfs`] backend (D55).
//!
//! [`MemFs`] is a complete filesystem held in memory: a tree of directories and
//! named files that lets store logic run disk-free and deterministically. It
//! satisfies the same [`Vfs`] contract as the real backend ([`OsFs`](crate::os::OsFs)),
//! byte-for-byte, so a store exercised against it behaves as it would on disk.
//!
//! # Durability is modeled, not faked
//!
//! The mock's reason to exist beyond a plain hash map is that it models the one
//! property the store's crash-safety depends on: **the split between what has
//! been written and what is durable** (D55). It keeps two states:
//!
//! - a **live** tree -- what reads observe, updated by every mutation; and
//! - a **durable** tree -- what would survive a power loss, advanced only by
//!   [`fsync`](Vfs::fsync).
//!
//! [`fsync`](Vfs::fsync) of a *file* makes that file's current bytes durable.
//! [`fsync`](Vfs::fsync) of a *directory* makes that directory's set of entries
//! (the names created, removed, or renamed within it) durable, but not the
//! contents of the files those names point at -- exactly the real
//! data-vs-metadata distinction. Nor does it make the directory's *own* name
//! durable: that takes an fsync of its parent, so a directory created under a
//! parent that is never fsync'd is lost on a crash with everything in it. (The
//! implicit root cannot be fsync'd; its direct entries count as named.) [`MemFs::simulate_crash`] discards everything
//! not yet durable, reverting live to durable, so tests can assert what a
//! recovering store would find after a crash at any point.
//! [`MemFs::simulate_restart_with`] can instead select which unsynced changes survive.
//!
//! Files carry a stable inode identity, so a [`rename`](Vfs::rename) moves the
//! name while the durable bytes stay attached to the data: the store's
//! stage-file / `fsync` / rename / `fsync`-dir protocol therefore recovers
//! correctly in the model, and a crash *between* those steps loses exactly what
//! it would lose on a real disk.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Component, Path};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use crate::{
    DirEntry, FileType, LockMode, Metadata, Vfs, VfsError, VfsErrorKind, VfsLock, VfsResult,
    validate_path_components,
};

mod copy;
mod crash;
#[cfg(feature = "model-trace")]
mod durability_trace;
mod durable;
mod locks;
mod name;
mod vfs;

use crate::case::CaseMode;
pub use crash::{CrashOutcome, CrashPolicy};
use locks::{Access, LockShared};
use name::{Name, live_names, set_spelling};

/// A node in the filesystem tree: a file (by inode id) or a directory.
#[derive(Debug, Clone)]
enum Node {
    /// A regular file; the `u64` is its inode id, keying its bytes in the
    /// live/durable data maps.
    File(u64),
    /// A directory: its entries, ordered by name for deterministic listing.
    Dir(BTreeMap<Name, Node>),
}

/// The two-state store behind a [`MemFs`].
#[derive(Debug, Default, Clone)]
struct Inner {
    /// The visible tree: what reads observe.
    live: BTreeMap<Name, Node>,
    /// The persisted tree: what a crash would leave behind.
    durable: BTreeMap<Name, Node>,
    /// Live file contents by inode id.
    live_data: HashMap<u64, Vec<u8>>,
    /// Durable (fsync'd) file contents by inode id.
    durable_data: HashMap<u64, Vec<u8>>,
    /// The most recent unsynced mutation per inode; an append after a whole-file change
    /// remains whole-file indeterminate, while consecutive appends share their synced base.
    pending: HashMap<u64, crash::Pending>,
    /// Directories present in `durable` only because their own contents were
    /// fsync'd: their *name* in the parent has not been made durable yet, so a
    /// crash loses them. A parent's fsync clears the mark.
    unnamed: HashSet<Vec<Name>>,
    /// Live directories renamed since their new name was last made durable, mapped to the
    /// durable contents they carried away from their old name, captured at the rename.
    /// Directories are tracked by path, not identity, so this is what lets a renamed
    /// directory keep its durable contents whatever order its old and new parents are synced
    /// in, as the inode would on a real filesystem.
    carried: HashMap<Vec<Name>, Node>,
    /// The [`unnamed`](Inner::unnamed) marks each carried snapshot holds, relative to the
    /// snapshot's path. They apply when the snapshot is materialized and not before: until then
    /// the marks at that path belong to whatever the durable tree still holds there.
    carried_unnamed: HashMap<Vec<Name>, Vec<Vec<Name>>>,
    /// Paths whose live directory is no longer the one the durable tree holds there -- it was
    /// removed or renamed away, and anything now at the path is a new directory. The next sync
    /// that names the path starts it from empty rather than from the old durable contents.
    replaced: HashSet<Vec<Name>>,
    /// How many places name each inode: entries in the live tree, the durable tree, and the
    /// carried snapshots. A file's durable bytes are dropped when its count reaches zero, so
    /// reclaiming the data an operation made unreachable costs that operation only what it
    /// discarded, never a walk of the whole filesystem.
    refs: HashMap<u64, usize>,
    /// How many live-tree entries name each inode. A crash can leave two names for one file
    /// (a rename made durable in its destination but not its source), so live bytes go only
    /// with the last live name.
    live_refs: HashMap<u64, usize>,
    /// The names in each directory whose live entry may differ from its durable one, so a
    /// directory sync costs what changed rather than the size of the directory. `None` means
    /// the durable directory was created, reset or replaced wholesale and every entry must be
    /// reconciled; a directory with no record has no changes. Recording a name that did not
    /// change only costs a no-op reconcile, while missing one would lose it on a crash -- so
    /// every operation that changes a live directory's entries records here.
    dirty: HashMap<Vec<Name>, Option<HashSet<Name>>>,
    /// Reconcile every entry on every directory sync, as an oracle for the change tracking.
    #[cfg(test)]
    full_directory_sync: bool,
    /// How many entries directory syncs have examined, so a test can see what a sync cost.
    #[cfg(test)]
    examined_entries: usize,
    /// Next inode id to hand out.
    next_inode: u64,
    /// How many simulated crashes there have been, which is the boot this filesystem is in.
    boots: u64,
    #[cfg(feature = "model-trace")]
    durability: Option<crate::model_trace::DurabilityTrace>,
}

/// An in-memory [`Vfs`] that models write-vs-durable ordering.
///
/// See the [module documentation](self) for the durability model. Cheap to
/// share as `Arc<dyn Vfs>`; all state is behind a single lock, so operations are
/// serialized and deterministic.
///
/// A `MemFs` value is one simulated process's view of its filesystem:
/// [`another_process`](MemFs::another_process) gives a second process over the same tree, and
/// [`abandon`](MemFs::abandon) is a process's death.
#[derive(Debug, Default)]
pub struct MemFs {
    inner: Arc<Mutex<Inner>>,
    mode: CaseMode,
    /// The locks held in this filesystem, by every process over it.
    ///
    /// Held outside [`Inner`] deliberately: a lock is a property of its *holder*,
    /// not of the stored tree. A crash clears every hold while resetting the tree,
    /// and `Arc` lets a released guard observe that without borrowing this view.
    locks: Arc<LockShared>,
    /// The simulated process this view belongs to, whose locks [`abandon`](MemFs::abandon)
    /// releases. A crash gives the controller that invoked it a fresh identity.
    process: AtomicU64,
}

impl MemFs {
    /// Creates an empty in-memory filesystem.
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Starts or returns the model-trace sink shared by this filesystem's process views.
    ///
    /// A fork has its own sink. Starting after locks are already active records their current
    /// state as a prefix; waiting requests and held guards can then be followed normally.
    #[cfg(feature = "model-trace")]
    pub fn trace_locks(&self) -> crate::model_trace::LockTrace {
        self.table().trace_locks()
    }

    /// Starts a durability recorder on an untouched filesystem, or returns its existing sink.
    ///
    /// The sink is shared by process views and survives a simulated restart. A fork starts
    /// independently. A filesystem with prior mutations cannot be reconstructed from an empty
    /// model state, so it is refused rather than emitting an incomplete trace.
    #[cfg(feature = "model-trace")]
    pub fn trace_durability(&self) -> VfsResult<crate::model_trace::DurabilityTrace> {
        let mut inner = self.tree();
        if let Some(trace) = &inner.durability {
            return Ok(trace.clone());
        }
        if !inner.live.is_empty()
            || !inner.durable.is_empty()
            || !inner.live_data.is_empty()
            || !inner.durable_data.is_empty()
            || !inner.carried.is_empty()
            || !inner.replaced.is_empty()
            || !inner.unnamed.is_empty()
            || inner.next_inode != 0
        {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "trace_durability",
                Path::new(""),
                "durability tracing must start on an untouched filesystem",
            ));
        }
        let trace = crate::model_trace::DurabilityTrace::new();
        inner.durability = Some(trace.clone());
        Ok(trace)
    }

    /// A filesystem whose directory syncs reconcile every entry, ignoring the change tracking.
    #[cfg(test)]
    pub(crate) fn with_full_directory_sync() -> Self {
        let fs = Self::default();
        fs.tree().full_directory_sync = true;
        fs
    }

    /// How many entries directory syncs have examined so far.
    #[cfg(test)]
    pub(crate) fn examined_entries(&self) -> usize {
        self.tree().examined_entries
    }

    /// How many paths are marked replaced, so a test can see the marks do not accumulate.
    #[cfg(test)]
    pub(crate) fn replaced_marks(&self) -> usize {
        self.tree().replaced.len()
    }

    #[cfg(test)]
    pub(crate) fn ended_process_bookkeeping(&self) -> (Option<u64>, usize) {
        let table = self.table();
        (table.ended_through, table.ended.len())
    }

    /// An independent filesystem starting from this one's whole state, what is durable and
    /// what is not yet alike, so an expensive fixture can be built once and copied per test.
    ///
    /// Locks are not copied: a lock belongs to its holder, not to the stored tree.
    #[must_use]
    pub fn fork(&self) -> Self {
        let inner = self.tree().clone();
        #[cfg(feature = "model-trace")]
        let inner = Inner {
            durability: inner
                .durability
                .as_ref()
                .map(crate::model_trace::DurabilityTrace::fork),
            ..inner
        };
        Self {
            inner: Arc::new(Mutex::new(inner)),
            mode: self.mode,
            locks: Arc::default(),
            process: AtomicU64::new(0),
        }
    }

    /// Discards every change that has not been made durable by an
    /// [`fsync`](Vfs::fsync), reverting the live tree to the durable tree.
    ///
    /// This is the crash / power-loss simulation the recovery-stress harness drives. Every
    /// process view ends: its locks are released, its waits fail, and its later operations are
    /// refused. This view stays ended; use [`simulate_restart`](Self::simulate_restart) when the
    /// caller needs the fresh process view. Reads through that view observe exactly what a store
    /// recovering from a crash would find -- fsync'd names, with each surviving file's last
    /// fsync'd bytes (or empty, if its data was never fsync'd).
    /// Use [`simulate_restart_with`](Self::simulate_restart_with) for other crash outcomes.
    pub fn simulate_crash(&self) {
        drop(self.simulate_restart());
    }

    /// Ends every process view with the selected crash policy, without returning a successor.
    /// An invalid explicit outcome leaves the filesystem and its process views untouched.
    pub fn simulate_crash_with(&self, policy: &CrashPolicy) -> VfsResult<()> {
        self.simulate_restart_with(policy).map(drop)
    }

    /// Simulates the same crash as [`simulate_crash`](Self::simulate_crash) and returns its fresh
    /// process view. The view on which this method was called remains ended.
    pub fn simulate_restart(&self) -> MemFs {
        self.restart(None)
            .expect("default crash has no invalid rules")
    }

    /// Restarts with a selected crash policy. Invalid explicit outcomes leave the filesystem
    /// and its process views untouched. The caller's view ends on a successful restart.
    pub fn simulate_restart_with(&self, policy: &CrashPolicy) -> VfsResult<MemFs> {
        self.restart(Some(policy))
    }

    /// Enumerates each distinct crash state a small fixture permits, deterministically.
    /// The iterator is finite; its work grows with the combinations of independent paths and
    /// append lengths. The returned policies can be applied to forks of this filesystem.
    pub fn crash_outcomes(&self) -> impl Iterator<Item = CrashPolicy> + use<> {
        let guard = self.tree();
        crash::outcomes(&guard, self.mode).into_iter()
    }

    fn restart(&self, policy: Option<&CrashPolicy>) -> VfsResult<MemFs> {
        let mut table = self.table();
        let last_process = table.last_process;
        let next_process = last_process
            .checked_add(1)
            .expect("simulated process identity exhausted");
        let mut guard = self.tree();
        let inner = &mut *guard;
        let selected = policy
            .filter(|policy| !policy.is_loss())
            .map(|policy| crash::resolve(inner, policy, self.mode))
            .transpose()?;
        #[cfg(feature = "model-trace")]
        let choices = policy.map(|policy| {
            let mut choices = crash::choices(inner, policy, self.mode);
            if let Some(trace) = &inner.durability {
                for (path, _) in trace.registered_paths() {
                    let names = name::from_native(&path, self.mode);
                    if !choices.iter().any(|(known, _)| known == &names) {
                        let outcome = if policy.outcome_for_mode(
                            path.iter().collect::<std::path::PathBuf>(),
                            self.mode,
                        ) == CrashOutcome::Keep
                        {
                            CrashOutcome::Keep
                        } else {
                            CrashOutcome::Lose
                        };
                        choices.push((names, outcome));
                    }
                }
            }
            choices
        });
        table.ended_through = Some(last_process);
        table.ended.clear();
        #[cfg(feature = "model-trace")]
        table.trace_end_processes(None);
        table.holds.clear();
        table.last_process = next_process;
        #[cfg(feature = "model-trace")]
        let before = inner
            .durability
            .as_ref()
            .map(|trace| durability_trace::crash_before(trace, &inner.live, &inner.live_data));
        let mut unnamed: Vec<Vec<Name>> = inner.unnamed.drain().collect();
        unnamed.sort();
        for parts in unnamed {
            if let Some((name, parents)) = parts.split_last()
                && let Ok(dir) = dir_of_mut(&mut inner.durable, parents, "crash", Path::new(""))
            {
                dir.remove(name);
            }
        }
        inner.carried.clear();
        inner.carried_unnamed.clear();
        inner.replaced.clear();
        inner.dirty.clear();
        inner.boots += 1;
        inner.pending.clear();
        if let Some(selected) = selected {
            inner.live = selected.tree.clone();
            inner.durable = selected.tree;
            inner.live_data = selected.data.clone();
            inner.durable_data = selected.durable_data;
        } else {
            inner.live = inner.durable.clone();
            let mut ids = Vec::new();
            collect_ids(&inner.live, &mut ids);
            let mut rebuilt = HashMap::with_capacity(ids.len());
            for id in ids {
                let bytes = inner.durable_data.get(&id).cloned().unwrap_or_default();
                rebuilt.insert(id, bytes);
            }
            inner.live_data = rebuilt;
        }
        recount(inner);
        #[cfg(feature = "model-trace")]
        if let (Some(trace), Some(before)) = (&inner.durability, before) {
            #[cfg(feature = "model-trace")]
            let choices = choices.map(|choices| {
                choices
                    .into_iter()
                    .map(|(path, outcome)| {
                        let path = trace.path(&name::native(&path));
                        crate::model_trace::CrashChoice {
                            path,
                            outcome: outcome.name().to_owned(),
                            at: outcome.at(),
                        }
                    })
                    .collect()
            });
            durability_trace::crash_after(
                trace,
                before,
                &inner.live,
                &inner.live_data,
                &inner.durable,
                &inner.durable_data,
                choices,
            );
        }
        drop(guard);
        drop(table);
        self.locks.released.notify_all();
        Ok(MemFs {
            inner: Arc::clone(&self.inner),
            mode: self.mode,
            locks: Arc::clone(&self.locks),
            process: AtomicU64::new(next_process),
        })
    }

    /// The live and durable inode identities at a file path, for crash-model replay.
    #[cfg(test)]
    pub(crate) fn file_inodes(&self, path: &Path) -> VfsResult<(Option<u64>, Option<u64>)> {
        let parts = split_path(path, "file_inodes", self.mode)?;
        let guard = self.tree();
        let inode = |tree: &BTreeMap<Name, Node>| match node_at(tree, &parts, "file_inodes", path) {
            Ok(Node::File(id)) => Ok(Some(*id)),
            Ok(Node::Dir(_)) => Err(err(
                VfsErrorKind::IsADirectory,
                "file_inodes",
                path,
                "is a directory",
            )),
            Err(error) if error.kind() == VfsErrorKind::NotFound => Ok(None),
            Err(error) => Err(error),
        };
        Ok((inode(&guard.live)?, inode(&guard.durable)?))
    }

    /// How many files' live and durable bytes are held, so a test can see data reclaimed.
    #[cfg(test)]
    pub(crate) fn held_file_data(&self) -> (usize, usize) {
        let guard = self.tree();
        (guard.live_data.len(), guard.durable_data.len())
    }

    /// Recounts every reference from scratch and panics if the incremental counts, or the
    /// data maps they govern, disagree with it.
    #[cfg(test)]
    pub(crate) fn audit_refs(&self) {
        let guard = self.tree();
        let mut expected: HashMap<u64, usize> = HashMap::new();
        let mut live = Vec::new();
        collect_ids(&guard.live, &mut live);
        let mut all = live.clone();
        collect_ids(&guard.durable, &mut all);
        for snapshot in guard.carried.values() {
            walk_ids(snapshot, &mut |id| all.push(id));
        }
        for id in all {
            *expected.entry(id).or_default() += 1;
        }
        assert_eq!(guard.refs, expected, "incremental reference counts drifted");
        let mut live_expected: HashMap<u64, usize> = HashMap::new();
        for id in &live {
            *live_expected.entry(*id).or_default() += 1;
        }
        assert_eq!(guard.live_refs, live_expected, "live name counts drifted");
        let live: HashSet<u64> = live.into_iter().collect();
        let held: HashSet<u64> = guard.live_data.keys().copied().collect();
        assert_eq!(held, live, "live bytes held for exactly the live files");
        for id in guard.durable_data.keys() {
            assert!(
                expected.contains_key(id),
                "durable bytes of unreachable inode {id}"
            );
        }
    }

    /// Locks the inner state, recovering the guard if a prior holder panicked
    /// (poisoning is not treated as a fault to propagate; D56).
    fn tree(&self) -> MutexGuard<'_, Inner> {
        self.inner.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// Builds a [`VfsError`] of `kind` for operation `op` on `path`.
fn err(kind: VfsErrorKind, op: &'static str, path: &Path, message: &'static str) -> VfsError {
    VfsError::new(kind, op, message).with_path(path)
}

/// Normalizes `path` into the sequence of named components under the mock's
/// single implicit root, collapsing `.`/root/prefix and applying `..` by
/// popping. An empty result (the root itself) is rejected as invalid input,
/// because every operation names at least one entry.
fn split_path(path: &Path, op: &'static str, mode: CaseMode) -> VfsResult<Vec<Name>> {
    validate_path_components(path, op)?;
    let mut parts: Vec<Name> = Vec::new();
    for comp in path.components() {
        match comp {
            Component::Prefix(_) | Component::RootDir | Component::CurDir => {}
            Component::ParentDir => {
                parts.pop();
            }
            Component::Normal(s) => parts.push(Name::new(s, mode)),
        }
    }
    if parts.is_empty() {
        return Err(err(
            VfsErrorKind::InvalidInput,
            op,
            path,
            "empty or root path",
        ));
    }
    Ok(parts)
}

/// Hands out the next inode id, or an error if the 64-bit id space is somehow
/// exhausted (checked so an overflow is a value, never a panic; D56).
fn next_id(next: &mut u64, op: &'static str, path: &Path) -> VfsResult<u64> {
    let id = *next;
    *next = next
        .checked_add(1)
        .ok_or_else(|| err(VfsErrorKind::Other, op, path, "inode id space exhausted"))?;
    Ok(id)
}

/// Resolves the directory reached by walking `parents` from `root` (immutable).
fn dir_of<'a>(
    mut cur: &'a BTreeMap<Name, Node>,
    parents: &[Name],
    op: &'static str,
    full: &Path,
) -> VfsResult<&'a BTreeMap<Name, Node>> {
    for p in parents {
        match cur.get(p) {
            Some(Node::Dir(m)) => cur = m,
            Some(Node::File(_)) => {
                return Err(err(
                    VfsErrorKind::NotADirectory,
                    op,
                    full,
                    "path component is not a directory",
                ));
            }
            None => return Err(err(VfsErrorKind::NotFound, op, full, "no such directory")),
        }
    }
    Ok(cur)
}

/// Resolves the directory reached by walking `parents` from `cur` (mutable).
fn dir_of_mut<'a>(
    cur: &'a mut BTreeMap<Name, Node>,
    parents: &[Name],
    op: &'static str,
    full: &Path,
) -> VfsResult<&'a mut BTreeMap<Name, Node>> {
    match parents.split_first() {
        None => Ok(cur),
        Some((head, rest)) => match cur.get_mut(head) {
            Some(Node::Dir(m)) => dir_of_mut(m, rest, op, full),
            Some(Node::File(_)) => Err(err(
                VfsErrorKind::NotADirectory,
                op,
                full,
                "path component is not a directory",
            )),
            None => Err(err(VfsErrorKind::NotFound, op, full, "no such directory")),
        },
    }
}

/// Resolves the node at the full `parts` path (immutable).
fn node_at<'a>(
    root: &'a BTreeMap<Name, Node>,
    parts: &[Name],
    op: &'static str,
    full: &Path,
) -> VfsResult<&'a Node> {
    let Some((name, parents)) = parts.split_last() else {
        return Err(err(VfsErrorKind::InvalidInput, op, full, "empty path"));
    };
    let dir = dir_of(root, parents, op, full)?;
    dir.get(name)
        .ok_or_else(|| err(VfsErrorKind::NotFound, op, full, "no such path"))
}

/// Ensures every component of `parts` exists as a directory under `cur`,
/// creating empty directories as needed, and returns the deepest directory.
fn ensure_dir<'a>(
    cur: &'a mut BTreeMap<Name, Node>,
    parts: &[Name],
    op: &'static str,
    full: &Path,
) -> VfsResult<&'a mut BTreeMap<Name, Node>> {
    match parts.split_first() {
        None => Ok(cur),
        Some((head, rest)) => {
            let child = cur
                .entry(head.clone())
                .or_insert_with(|| Node::Dir(BTreeMap::new()));
            match child {
                Node::Dir(m) => ensure_dir(m, rest, op, full),
                Node::File(_) => Err(err(
                    VfsErrorKind::NotADirectory,
                    op,
                    full,
                    "path component is not a directory",
                )),
            }
        }
    }
}

/// Records that the entry `name` in the live directory `parent` changed.
///
/// The implicit root is never synced, so its entries are not tracked.
fn mark(dirty: &mut HashMap<Vec<Name>, Option<HashSet<Name>>>, parent: &[Name], name: &Name) {
    if parent.is_empty() {
        return;
    }
    match dirty.get_mut(parent) {
        Some(Some(names)) => {
            names.insert(name.clone());
        }
        Some(None) => {}
        None => {
            dirty.insert(parent.to_vec(), Some(HashSet::from([name.clone()])));
        }
    }
}

/// Records that the durable directory at `parts` no longer matches its live one except by
/// recorded changes, so its next sync reconciles every entry.
fn mark_all(dirty: &mut HashMap<Vec<Name>, Option<HashSet<Name>>>, parts: &[Name]) {
    if !parts.is_empty() {
        dirty.insert(parts.to_vec(), None);
    }
}

/// The marks strictly beneath `parts`, relative to it.
fn marks_beneath(unnamed: &HashSet<Vec<Name>>, parts: &[Name]) -> Vec<Vec<Name>> {
    unnamed
        .iter()
        .filter(|marked| marked.len() > parts.len() && marked.starts_with(parts))
        .map(|marked| marked[parts.len()..].to_vec())
        .collect()
}

/// Calls `f` with the path of `node`, at `path`, and of every directory beneath it.
fn for_each_dir(path: &mut Vec<Name>, node: &Node, f: &mut impl FnMut(&[Name])) {
    if let Node::Dir(children) = node {
        f(path);
        for (name, child) in children {
            path.push(name.clone());
            for_each_dir(path, child, f);
            path.pop();
        }
    }
}

/// Takes the subtree at `parts` out of the snapshot a renamed ancestor carries, if one does.
///
/// A directory moved out of a renamed directory before either was synced exists durably
/// only inside that ancestor's snapshot. Nothing is extracted if a path between the
/// ancestor and `parts` was replaced since: the directory there now is a new one, and the
/// snapshot's copy belongs to its predecessor.
fn extract_carried(
    carried: &mut HashMap<Vec<Name>, Node>,
    carried_unnamed: &mut HashMap<Vec<Name>, Vec<Vec<Name>>>,
    replaced: &HashSet<Vec<Name>>,
    parts: &[Name],
) -> Option<(Node, Vec<Vec<Name>>)> {
    let ancestor = (1..parts.len())
        .rev()
        .map(|depth| &parts[..depth])
        .find(|prefix| carried.contains_key(*prefix))?
        .to_vec();
    if (ancestor.len() + 1..=parts.len()).any(|depth| replaced.contains(&parts[..depth])) {
        return None;
    }
    let Node::Dir(cur) = carried.get_mut(&ancestor)? else {
        return None;
    };
    let mut cur = cur;
    let rest = &parts[ancestor.len()..];
    let (name, between) = rest.split_last()?;
    for component in between {
        match cur.get_mut(component) {
            Some(Node::Dir(next)) => cur = next,
            _ => return None,
        }
    }
    // A file there is a predecessor of the directory being moved, not a snapshot of it.
    if !matches!(cur.get(name), Some(Node::Dir(_))) {
        return None;
    }
    let node = cur.remove(name)?;
    // The marks beneath the extracted directory go with it; its own name is its new parent's.
    let mut marks = Vec::new();
    if let Some(held) = carried_unnamed.get_mut(&ancestor) {
        held.retain(|marked| {
            if !marked.starts_with(rest) {
                return true;
            }
            if marked.len() > rest.len() {
                marks.push(marked[rest.len()..].to_vec());
            }
            false
        });
    }
    Some((node, marks))
}

/// Collects every inode id reachable in `map` (recursively) into `out`.
fn collect_ids(map: &BTreeMap<Name, Node>, out: &mut Vec<u64>) {
    for node in map.values() {
        walk_ids(node, &mut |id| out.push(id));
    }
}

/// Calls `f` with every inode id in `node`'s subtree.
fn walk_ids(node: &Node, f: &mut impl FnMut(u64)) {
    #[cfg(test)]
    NODES_WALKED.with(|walked| walked.set(walked.get() + 1));
    match node {
        Node::File(id) => f(*id),
        Node::Dir(map) => {
            for child in map.values() {
                walk_ids(child, f);
            }
        }
    }
}

#[cfg(test)]
thread_local! {
    /// Nodes this thread's operations have walked, so a test can bound an operation's cost.
    static NODES_WALKED: std::cell::Cell<u64> = const { std::cell::Cell::new(0) };
}

/// Nodes walked on this thread so far (see [`walk_ids`]).
#[cfg(test)]
pub(crate) fn nodes_walked() -> u64 {
    NODES_WALKED.with(std::cell::Cell::get)
}

/// The reference counts and the durable bytes they govern, borrowed together.
struct Refs<'a> {
    counts: &'a mut HashMap<u64, usize>,
    durable_data: &'a mut HashMap<u64, Vec<u8>>,
}

impl Refs<'_> {
    fn retain(&mut self, id: u64) {
        *self.counts.entry(id).or_default() += 1;
    }

    fn retain_node(&mut self, node: &Node) {
        walk_ids(node, &mut |id| self.retain(id));
    }

    /// Drops one reference to `id`, and its durable bytes with the last one.
    fn release(&mut self, id: u64) {
        if let std::collections::hash_map::Entry::Occupied(mut count) = self.counts.entry(id) {
            *count.get_mut() -= 1;
            if *count.get() == 0 {
                count.remove();
                self.durable_data.remove(&id);
            }
        }
    }

    fn release_node(&mut self, node: &Node) {
        walk_ids(node, &mut |id| self.release(id));
    }
}

/// The kind of an existing node, used for [`Vfs::rename`] type checks.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Kind {
    File,
    Dir,
}

/// Drops one live name for `id`, and its live bytes with the last one.
fn unlink_live(
    live_refs: &mut HashMap<u64, usize>,
    live_data: &mut HashMap<u64, Vec<u8>>,
    pending: &mut HashMap<u64, crash::Pending>,
    id: u64,
) {
    if let std::collections::hash_map::Entry::Occupied(mut count) = live_refs.entry(id) {
        *count.get_mut() -= 1;
        if *count.get() == 0 {
            count.remove();
            live_data.remove(&id);
            pending.remove(&id);
        }
    }
}

/// Discards every carried snapshot at or beneath `parts`, releasing what each one named.
fn drop_carried_under(
    carried: &mut HashMap<Vec<Name>, Node>,
    carried_unnamed: &mut HashMap<Vec<Name>, Vec<Vec<Name>>>,
    refs: &mut Refs<'_>,
    parts: &[Name],
) {
    carried_unnamed.retain(|key, _| !key.starts_with(parts));
    carried.retain(|key, snapshot| {
        let keep = !key.starts_with(parts);
        if !keep {
            refs.release_node(snapshot);
        }
        keep
    });
}

/// Rebuilds every reference count from the trees, and drops the bytes of every file no tree
/// names. A crash replaces the whole live tree at once, so it alone pays a full walk.
fn recount(inner: &mut Inner) {
    let mut live_ids = Vec::new();
    collect_ids(&inner.live, &mut live_ids);
    inner.live_refs.clear();
    for id in &live_ids {
        *inner.live_refs.entry(*id).or_default() += 1;
    }
    let live_refs = &inner.live_refs;
    inner.live_data.retain(|id, _| live_refs.contains_key(id));
    let mut all = live_ids;
    collect_ids(&inner.durable, &mut all);
    for snapshot in inner.carried.values() {
        walk_ids(snapshot, &mut |id| all.push(id));
    }
    inner.refs.clear();
    for id in all {
        *inner.refs.entry(id).or_default() += 1;
    }
    let refs = &inner.refs;
    inner.durable_data.retain(|id, _| refs.contains_key(id));
}
