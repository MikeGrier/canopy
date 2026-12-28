// Copyright (c) Michael Grier.

use std::collections::{BTreeMap, BTreeSet};
use std::io::{self, Write};
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use super::{
    NEXT_SOURCE,
    durability::{MovePair, ParentEntry, contents},
};
use std::sync::atomic::Ordering;

pub(crate) type Initial = Vec<(PathBuf, &'static str, Option<Vec<u8>>)>;

pub(crate) fn key(path: &Path) -> io::Result<PathBuf> {
    let exact = key_exact(path)?;
    #[cfg(windows)]
    {
        let mut out = PathBuf::new();
        for component in exact.components() {
            match component {
                Component::Prefix(prefix) => {
                    let raw = prefix.as_os_str();
                    out.push(
                        raw.to_str()
                            .map(crate::case::fold)
                            .map_or_else(|| raw.to_owned(), std::ffi::OsString::from),
                    );
                }
                Component::Normal(name) => {
                    out.push(
                        name.to_str()
                            .map(crate::case::fold)
                            .map_or_else(|| name.to_owned(), std::ffi::OsString::from),
                    );
                }
                other => out.push(other.as_os_str()),
            }
        }
        Ok(out)
    }
    #[cfg(not(windows))]
    Ok(exact)
}

pub(crate) fn key_exact(path: &Path) -> io::Result<PathBuf> {
    let absolute = std::path::absolute(path)?;
    let mut out = PathBuf::new();
    for component in absolute.components() {
        match component {
            Component::CurDir => {}
            Component::ParentDir => {
                out.pop();
            }
            other => out.push(other.as_os_str()),
        }
    }
    Ok(out)
}

/// A path and its observed kind or known bytes, without implementation inode identities.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct VfsObservation {
    pub path: u32,
    pub kind: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub value: Option<String>,
}

/// One public Vfs durability action.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(tag = "event", rename_all = "PascalCase")]
pub enum VfsDurabilityAction {
    Write {
        path: u32,
        value: String,
    },
    AppendFile {
        path: u32,
        suffix: String,
        value: String,
    },
    Truncate {
        path: u32,
        len: u64,
        value: String,
    },
    Copy {
        from: u32,
        to: u32,
        #[serde(skip_serializing_if = "Option::is_none")]
        value: Option<String>,
    },
    CreateDir {
        path: u32,
    },
    CreateDirAll {
        path: u32,
    },
    RemoveFile {
        path: u32,
    },
    RemoveDir {
        path: u32,
    },
    RemoveTree {
        path: u32,
    },
    SyncFile {
        path: u32,
    },
    SyncDir {
        path: u32,
    },
    Move {
        from: u32,
        to: u32,
        #[serde(skip_serializing_if = "Vec::is_empty")]
        pairs: Vec<MovePair>,
    },
    /// A spelling-only rename: the existing path is unchanged in the model.
    Rename {
        path: u32,
    },
    PublishNew {
        path: u32,
        value: String,
    },
    Crash,
    Observe {
        live: Vec<VfsObservation>,
    },
}

/// One recorded public action in operation order.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct VfsDurabilityEvent {
    pub model: String,
    pub source: String,
    pub seq: u64,
    #[serde(flatten)]
    pub action: VfsDurabilityAction,
}

#[derive(serde::Serialize)]
struct Metadata {
    event: &'static str,
    model: &'static str,
    source: String,
    paths: Vec<u32>,
    parents: Vec<ParentEntry>,
    moves: Vec<Move>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    initial: Vec<VfsObservation>,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, serde::Serialize)]
struct Move {
    from: u32,
    to: u32,
    pairs: Vec<MovePair>,
}

#[derive(Clone, Debug)]
struct Records {
    source: String,
    paths: BTreeMap<PathBuf, u32>,
    moves: BTreeSet<Move>,
    initial: Vec<VfsObservation>,
    events: Vec<VfsDurabilityEvent>,
}

/// The recorder owned by each public sink and the scope registry.
#[derive(Debug)]
pub(crate) struct Recorder {
    root: PathBuf,
    order: Mutex<()>,
    records: Mutex<Records>,
}

/// An opt-in recorder for OsFs operations under one root.
#[derive(Clone, Debug)]
pub struct VfsDurabilityTrace(Arc<Recorder>);

impl VfsDurabilityTrace {
    pub(crate) fn new(root: PathBuf, initial: Initial) -> Self {
        let id = NEXT_SOURCE.fetch_add(1, Ordering::AcqRel);
        let recorder = Arc::new(Recorder {
            root,
            order: Mutex::new(()),
            records: Mutex::new(Records {
                source: format!("osfs-durability-{}-{id}", std::process::id()),
                paths: BTreeMap::new(),
                moves: BTreeSet::new(),
                initial: Vec::new(),
                events: Vec::new(),
            }),
        });
        let mut records = recorder.records();
        for (path, kind, value) in initial {
            let path = recorder.path_locked(&mut records, &path);
            records.initial.push(VfsObservation {
                path,
                kind: kind.into(),
                value: value.as_deref().map(contents),
            });
        }
        drop(records);
        Self(recorder)
    }

    pub(crate) fn owner(&self) -> Arc<Recorder> {
        Arc::clone(&self.0)
    }

    pub(crate) fn from_owner(owner: Arc<Recorder>) -> Self {
        Self(owner)
    }

    /// The recorder's name, shared by all OsFs values in this scope.
    #[must_use]
    pub fn source(&self) -> String {
        self.0.records().source.clone()
    }

    /// The successful public actions in their scope order.
    #[must_use]
    pub fn events(&self) -> Vec<VfsDurabilityEvent> {
        self.0.records().events.clone()
    }

    /// Returns an independent recorder for the first `count` events, retaining the same scope
    /// and metadata. The source is shared; later events on either recorder do not affect the other.
    pub fn prefix(&self, count: usize) -> Self {
        let mut records = self.0.records().clone();
        assert!(
            count <= records.events.len(),
            "Vfs durability trace prefix exceeds its events"
        );
        records.events.truncate(count);
        records.moves.clear();
        for event in &records.events {
            if let VfsDurabilityAction::Move { from, to, pairs } = &event.action {
                let mut pairs = pairs.clone();
                pairs.sort_by_key(|pair| (pair.old, pair.new));
                records.moves.insert(Move {
                    from: *from,
                    to: *to,
                    pairs,
                });
            }
        }
        Self(Arc::new(Recorder {
            root: self.0.root.clone(),
            order: Mutex::new(()),
            records: Mutex::new(records),
        }))
    }

    /// Records an external crash boundary in this scope.
    pub fn crash(&self) {
        let _order = self.0.order();
        self.0.record(VfsDurabilityAction::Crash);
    }

    /// Records the current regular files and directories at `paths`, including absent names.
    /// A missing parent is also an absent path; non-regular entries and paths outside the
    /// scope are refused. The snapshot is live state, not a claim that it was synced.
    pub fn observe(&self, paths: &[&Path]) -> io::Result<()> {
        let _order = self.0.order();
        let mut snapshots = Vec::with_capacity(paths.len());
        for path in paths {
            let path = key(path)?;
            if !path.starts_with(&self.0.root) {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    "durability observation is outside its scope",
                ));
            }
            let (kind, value) = match std::fs::symlink_metadata(&path) {
                Ok(meta) if meta.is_dir() => ("dir", None),
                Ok(meta) if meta.is_file() => ("file", Some(contents(&std::fs::read(&path)?))),
                Ok(_) => {
                    return Err(io::Error::new(
                        io::ErrorKind::InvalidInput,
                        "durability observation supports regular files and directories",
                    ));
                }
                Err(error)
                    if matches!(
                        error.kind(),
                        io::ErrorKind::NotFound | io::ErrorKind::NotADirectory
                    ) =>
                {
                    ("absent", None)
                }
                Err(error) => return Err(error),
            };
            snapshots.push((path, kind, value));
        }
        let live = snapshots
            .into_iter()
            .map(|(path, kind, value)| VfsObservation {
                path: self.0.path(&path),
                kind: kind.into(),
                value,
            })
            .collect();
        self.0.record(VfsDurabilityAction::Observe { live });
        Ok(())
    }

    /// Writes metadata followed by the events as one JSON object per line.
    pub fn write(&self, mut writer: impl Write) -> io::Result<()> {
        let records = self.0.records();
        let paths = records.paths.values().copied().collect();
        let parents = records
            .paths
            .iter()
            .map(|(path, id)| ParentEntry {
                path: *id,
                parent: path
                    .parent()
                    .and_then(|parent| records.paths.get(parent))
                    .copied()
                    .unwrap_or(0),
            })
            .collect();
        let mut moves: Vec<_> = records.moves.iter().cloned().collect();
        moves.sort();
        serde_json::to_writer(
            &mut writer,
            &Metadata {
                event: "Metadata",
                model: "VfsDurability",
                source: records.source.clone(),
                paths,
                parents,
                moves,
                initial: records.initial.clone(),
            },
        )?;
        writer.write_all(b"\n")?;
        for event in &records.events {
            serde_json::to_writer(&mut writer, event)?;
            writer.write_all(b"\n")?;
        }
        Ok(())
    }

    /// Creates or replaces a file containing the current recording as NDJSON.
    pub fn write_to(&self, path: &Path) -> io::Result<()> {
        let mut file = std::fs::File::create(path)?;
        self.write(&mut file)?;
        file.flush()
    }
}

impl Recorder {
    pub(crate) fn order(&self) -> MutexGuard<'_, ()> {
        self.order.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn records(&self) -> MutexGuard<'_, Records> {
        self.records.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub(crate) fn path(&self, path: &Path) -> u32 {
        let mut records = self.records();
        self.path_locked(&mut records, path)
    }

    fn path_locked(&self, records: &mut Records, path: &Path) -> u32 {
        let path = key(path).expect("trace path is already absolute");
        let path = path.as_path();
        assert!(
            path.starts_with(&self.root),
            "trace path is outside its scope"
        );
        if let Some(id) = records.paths.get(path) {
            return *id;
        }
        if let Some(parent) = path.parent()
            && path != self.root
        {
            self.path_locked(records, parent);
        }
        let id = u32::try_from(records.paths.len())
            .ok()
            .and_then(|n| n.checked_add(1))
            .expect("Vfs durability trace path identities exhausted");
        assert!(
            id <= i32::MAX as u32,
            "Vfs durability trace path exceeds TLC's JSON integer range"
        );
        records.paths.insert(path.to_path_buf(), id);
        id
    }

    pub(crate) fn record(&self, action: VfsDurabilityAction) {
        let mut records = self.records();
        if let VfsDurabilityAction::Move { from, to, pairs } = &action {
            let mut pairs = pairs.clone();
            pairs.sort_by_key(|pair| (pair.old, pair.new));
            records.moves.insert(Move {
                from: *from,
                to: *to,
                pairs,
            });
        }
        let seq = u64::try_from(records.events.len())
            .ok()
            .and_then(|n| n.checked_add(1))
            .expect("Vfs durability trace sequence exhausted");
        let source = records.source.clone();
        records.events.push(VfsDurabilityEvent {
            model: "VfsDurability".into(),
            source,
            seq,
            action,
        });
    }
}
