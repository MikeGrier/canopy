// Copyright (c) Michael Grier.

use std::collections::{BTreeMap, BTreeSet};
use std::ffi::OsString;
use std::io::{self, Write};
use std::path::Path;
use std::sync::{Arc, Mutex, PoisonError};

use super::NEXT_SOURCE;
use std::sync::atomic::Ordering;

/// A model path's parent; zero is the implicit root.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct ParentEntry {
    pub path: u32,
    pub parent: u32,
}

/// One source and destination path of a directory or file move.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, serde::Serialize, serde::Deserialize)]
pub struct MovePair {
    pub old: u32,
    pub new: u32,
}

/// A subtree move known to the model.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
struct Move {
    from: u32,
    to: u32,
    pairs: Vec<MovePair>,
}

/// The model-visible node at a path after an action.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct NodeValue {
    pub path: u32,
    pub kind: String,
    pub inode: u64,
}

/// The bytes of a model inode after an action, encoded as lowercase hex.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct DataValue {
    pub inode: u64,
    pub value: String,
}

/// The outcome selected for one path at a crash.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct CrashChoice {
    pub path: u32,
    pub outcome: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub at: Option<usize>,
}

/// A mutation or explicit observation of MemFs, or a gap in the durability model.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(tag = "event", rename_all = "PascalCase")]
pub enum DurabilityAction {
    CreateDir {
        path: u32,
    },
    CreateFile {
        path: u32,
        value: String,
    },
    WriteFile {
        path: u32,
        value: String,
    },
    Append {
        path: u32,
        suffix: String,
        value: String,
    },
    Truncate {
        path: u32,
        len: u64,
        value: String,
    },
    CopyFile {
        from: u32,
        to: u32,
        value: String,
    },
    PublishNew {
        path: u32,
        value: String,
    },
    /// An explicitly recorded observation; ordinary `Vfs::metadata` and `exists` do not emit it.
    Metadata {
        path: u32,
        kind: String,
    },
    RemoveFile {
        path: u32,
    },
    RemoveEmptyDir {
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
        pairs: Vec<MovePair>,
    },
    /// A spelling-only rename: the path and its node are unchanged in the model.
    Rename {
        path: u32,
    },
    Crash,
    CrashOutcome {
        choices: Vec<CrashChoice>,
    },
    Gap {
        operation: String,
        #[serde(skip_serializing_if = "Option::is_none")]
        path: Option<u32>,
        #[serde(skip_serializing_if = "Option::is_none")]
        from: Option<u32>,
        #[serde(skip_serializing_if = "Option::is_none")]
        to: Option<u32>,
        #[serde(skip_serializing_if = "Option::is_none")]
        value: Option<String>,
        #[serde(skip_serializing_if = "Option::is_none")]
        len: Option<u64>,
    },
}

/// One durability action, in the order of the filesystem's tree mutex.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct DurabilityEvent {
    pub model: String,
    pub source: String,
    pub seq: u64,
    #[serde(flatten)]
    pub action: DurabilityAction,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub live: Vec<NodeValue>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub durable: Vec<NodeValue>,
    #[serde(default, rename = "liveData", skip_serializing_if = "Vec::is_empty")]
    pub live_data: Vec<DataValue>,
    #[serde(default, rename = "durableData", skip_serializing_if = "Vec::is_empty")]
    pub durable_data: Vec<DataValue>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub coverage_gap: Option<String>,
}

#[derive(serde::Serialize)]
struct Metadata {
    event: &'static str,
    model: &'static str,
    source: String,
    seq: u64,
    paths: Vec<u32>,
    parents: Vec<ParentEntry>,
    moves: Vec<Move>,
}

#[derive(Debug)]
struct Records {
    source: String,
    paths: BTreeMap<Vec<OsString>, u32>,
    moves: BTreeSet<MoveKey>,
    events: Vec<DurabilityEvent>,
    manual: bool,
    extendable: Option<Extendable>,
}

/// The file the last event wrote or appended to, with the content it left, so that an append
/// directly after that event can extend it instead of recording another.
#[derive(Debug)]
struct Extendable {
    path: u32,
    inode: u64,
    content: Vec<u8>,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
struct MoveKey {
    from: u32,
    to: u32,
    pairs: Vec<(u32, u32)>,
}

/// A recorder for a MemFs's durability transitions.
#[derive(Clone, Debug)]
pub struct DurabilityTrace(Arc<Mutex<Records>>);

impl DurabilityTrace {
    pub(crate) fn new() -> Self {
        let id = NEXT_SOURCE.fetch_add(1, Ordering::AcqRel);
        Self(Arc::new(Mutex::new(Records {
            source: format!("memfs-durability-{}-{id}", std::process::id()),
            paths: BTreeMap::new(),
            moves: BTreeSet::new(),
            events: Vec::new(),
            manual: false,
            extendable: None,
        })))
    }

    /// The recorder's name, shared by its simulated process views.
    #[must_use]
    pub fn source(&self) -> String {
        self.records().source.clone()
    }

    /// The mutations and explicit coverage gaps in their mutex order.
    #[must_use]
    pub fn events(&self) -> Vec<DurabilityEvent> {
        self.records().events.clone()
    }

    /// The distinct operations the model currently does not describe.
    #[must_use]
    pub fn gaps(&self) -> Vec<String> {
        let mut gaps = Vec::new();
        for event in &self.records().events {
            if let Some(gap) = &event.coverage_gap
                && !gaps.contains(gap)
            {
                gaps.push(gap.clone());
            }
            if let DurabilityAction::Gap { operation, .. } = &event.action
                && !gaps.contains(operation)
            {
                gaps.push(operation.clone());
            }
        }
        gaps
    }

    pub(crate) fn mark_manual(&self) {
        self.records().manual = true;
    }

    pub(crate) fn is_manual(&self) -> bool {
        self.records().manual
    }

    pub(crate) fn event_count(&self) -> usize {
        self.records().events.len()
    }

    pub(crate) fn fork(&self) -> Self {
        let id = NEXT_SOURCE.fetch_add(1, Ordering::AcqRel);
        let source = format!("memfs-durability-{}-{id}", std::process::id());
        let records = self.records();
        let mut events = records.events.clone();
        for event in &mut events {
            event.source = source.clone();
        }
        let paths = records.paths.clone();
        let moves = records.moves.clone();
        drop(records);
        Self(Arc::new(Mutex::new(Records {
            source,
            paths,
            moves,
            events,
            manual: false,
            extendable: None,
        })))
    }

    /// Writes metadata followed by the events as one JSON object per line.
    pub fn write(&self, mut writer: impl Write) -> io::Result<()> {
        let records = self.records();
        let paths: Vec<_> = records.paths.values().copied().collect();
        let parents = records
            .paths
            .iter()
            .map(|(parts, path)| ParentEntry {
                path: *path,
                parent: parts
                    .split_last()
                    .and_then(|(_, parent)| records.paths.get(parent))
                    .copied()
                    .unwrap_or(0),
            })
            .collect();
        let moves = records
            .moves
            .iter()
            .map(|movement| Move {
                from: movement.from,
                to: movement.to,
                pairs: movement
                    .pairs
                    .iter()
                    .map(|(old, new)| MovePair {
                        old: *old,
                        new: *new,
                    })
                    .collect(),
            })
            .collect();
        serde_json::to_writer(
            &mut writer,
            &Metadata {
                event: "Metadata",
                model: "MemFsDurability",
                source: records.source.clone(),
                seq: 0,
                paths,
                parents,
                moves,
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

    pub(crate) fn path(&self, parts: &[OsString]) -> u32 {
        let mut records = self.records();
        records.path(parts)
    }

    pub(crate) fn registered_paths(&self) -> Vec<(Vec<OsString>, u32)> {
        self.records()
            .paths
            .iter()
            .map(|(path, id)| (path.clone(), *id))
            .collect()
    }

    pub(crate) fn move_pairs(
        &self,
        from: &[OsString],
        to: &[OsString],
        descendants: &[Vec<OsString>],
    ) -> (u32, u32, Vec<MovePair>) {
        let mut records = self.records();
        let from_id = records.path(from);
        let to_id = records.path(to);
        let mut pairs = Vec::with_capacity(descendants.len() + 1);
        pairs.push((from_id, to_id));
        for relative in descendants {
            let old = [from, relative].concat();
            let new = [to, relative].concat();
            pairs.push((records.path(&old), records.path(&new)));
        }
        pairs.sort();
        records.moves.insert(MoveKey {
            from: from_id,
            to: to_id,
            pairs: pairs.clone(),
        });
        (
            from_id,
            to_id,
            pairs
                .into_iter()
                .map(|(old, new)| MovePair { old, new })
                .collect(),
        )
    }

    pub(crate) fn record(
        &self,
        action: DurabilityAction,
        live: Vec<NodeValue>,
        durable: Vec<NodeValue>,
        live_data: Vec<DataValue>,
        durable_data: Vec<DataValue>,
    ) {
        self.record_with_gap(action, live, durable, live_data, durable_data, None);
    }

    pub(crate) fn record_with_gap(
        &self,
        action: DurabilityAction,
        live: Vec<NodeValue>,
        durable: Vec<NodeValue>,
        live_data: Vec<DataValue>,
        durable_data: Vec<DataValue>,
        coverage_gap: Option<String>,
    ) {
        self.records()
            .push(action, live, durable, live_data, durable_data, coverage_gap);
    }

    /// Records a write or creation of `path` that left file `file` holding `content`; an append
    /// directly after it may extend it.
    pub(crate) fn record_content(
        &self,
        path: u32,
        action: DurabilityAction,
        file: NodeValue,
        content: &[u8],
    ) {
        let mut records = self.records();
        let inode = file.inode;
        let data = DataValue {
            inode,
            value: contents(content),
        };
        records.push(action, vec![file], Vec::new(), vec![data], Vec::new(), None);
        records.extendable = Some(Extendable {
            path,
            inode,
            content: content.to_vec(),
        });
    }

    /// Records an append of `suffix` to `path` that left file `file` holding `result`.
    ///
    /// An append directly after a write or append of the same file, with no event between them,
    /// extends that event instead of recording another. Nothing observes the content in between,
    /// and both durability models reach the same state from appending `a` then `b` as from
    /// appending `a` followed by `b` at once, and from writing `v` then appending `s` as from
    /// writing `v` followed by `s`. The extension is taken only when `result` is the content the
    /// event recorded followed by `suffix`, so the event still carries what the file held, and a
    /// stream of small appends costs time and trace space in proportion to the bytes appended.
    pub(crate) fn record_append(&self, path: u32, file: NodeValue, suffix: &[u8], result: &[u8]) {
        let mut records = self.records();
        let extends = records.extendable.as_ref().is_some_and(|open| {
            open.path == path
                && open.inode == file.inode
                && result.len() == open.content.len() + suffix.len()
                && result.starts_with(&open.content)
                && result.ends_with(suffix)
        });
        if extends {
            let tail = contents(suffix);
            let event = records
                .events
                .last_mut()
                .expect("an extendable file has its event");
            match &mut event.action {
                DurabilityAction::Append {
                    suffix: recorded,
                    value,
                    ..
                } => {
                    recorded.push_str(&tail);
                    value.push_str(&tail);
                }
                DurabilityAction::CreateFile { value, .. }
                | DurabilityAction::WriteFile { value, .. } => value.push_str(&tail),
                other => unreachable!("an extendable event writes or appends: {other:?}"),
            }
            event.live_data[0].value.push_str(&tail);
            records
                .extendable
                .as_mut()
                .expect("an extendable file was found")
                .content
                .extend_from_slice(suffix);
            return;
        }
        let inode = file.inode;
        let action = DurabilityAction::Append {
            path,
            suffix: contents(suffix),
            value: contents(result),
        };
        let data = DataValue {
            inode,
            value: contents(result),
        };
        records.push(action, vec![file], Vec::new(), vec![data], Vec::new(), None);
        records.extendable = Some(Extendable {
            path,
            inode,
            content: result.to_vec(),
        });
    }

    fn records(&self) -> std::sync::MutexGuard<'_, Records> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

impl Records {
    /// Appends an event; it is not one an append can extend.
    fn push(
        &mut self,
        action: DurabilityAction,
        live: Vec<NodeValue>,
        durable: Vec<NodeValue>,
        live_data: Vec<DataValue>,
        durable_data: Vec<DataValue>,
        coverage_gap: Option<String>,
    ) {
        let seq = u64::try_from(self.events.len())
            .ok()
            .and_then(|n| n.checked_add(1))
            .expect("durability trace sequence exhausted");
        self.events.push(DurabilityEvent {
            model: "MemFsDurability".into(),
            source: self.source.clone(),
            seq,
            action,
            live,
            durable,
            live_data,
            durable_data,
            coverage_gap,
        });
        self.extendable = None;
    }

    fn path(&mut self, parts: &[OsString]) -> u32 {
        if let Some(path) = self.paths.get(parts) {
            return *path;
        }
        let parent = parts.split_last().and_then(|(_, parent)| {
            if parent.is_empty() {
                None
            } else {
                Some(self.path(parent))
            }
        });
        let path = u32::try_from(self.paths.len())
            .ok()
            .and_then(|n| n.checked_add(1))
            .expect("durability trace path identities exhausted");
        assert!(
            path <= i32::MAX as u32,
            "durability trace path exceeds TLC's JSON integer range"
        );
        self.paths.insert(parts.to_vec(), path);
        if let Some(parent) = parent {
            assert!(self.paths.values().any(|id| *id == parent));
        }
        path
    }
}

pub(crate) fn inode(id: u64) -> u64 {
    id.checked_add(1).expect("durability trace inode exhausted")
}

pub(crate) fn contents(bytes: &[u8]) -> String {
    const HEX: &[u8] = b"0123456789abcdef";
    let mut value = String::with_capacity(bytes.len().saturating_mul(2));
    for byte in bytes {
        value.push(HEX[(byte >> 4) as usize] as char);
        value.push(HEX[(byte & 15) as usize] as char);
    }
    value
}
