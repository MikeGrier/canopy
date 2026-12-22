// Copyright (c) Michael Grier.

use std::cell::Cell;
use std::collections::{BTreeMap, HashMap};
use std::ffi::OsString;

use super::{Node, Path};
use crate::model_trace::{DataValue, DurabilityAction, DurabilityTrace, MovePair, NodeValue};

thread_local! {
    static SUPPRESSED: Cell<bool> = const { Cell::new(false) };
}

pub(super) fn suppress<T>(body: impl FnOnce() -> T) -> T {
    struct Reset(bool);
    impl Drop for Reset {
        fn drop(&mut self) {
            SUPPRESSED.set(self.0);
        }
    }
    let _reset = Reset(SUPPRESSED.replace(true));
    body()
}

pub(super) fn record(
    trace: &Option<DurabilityTrace>,
    action: DurabilityAction,
    live: Vec<NodeValue>,
    durable: Vec<NodeValue>,
    live_data: Vec<DataValue>,
    durable_data: Vec<DataValue>,
) {
    if let Some(trace) = trace
        && !SUPPRESSED.get()
    {
        trace.record(action, live, durable, live_data, durable_data);
    }
}

pub(super) fn write(
    trace: &Option<DurabilityTrace>,
    parts: &[OsString],
    id: u64,
    bytes: &[u8],
    created: bool,
) {
    if let Some(path) = path(trace, parts) {
        let value = crate::model_trace::durability::contents(bytes);
        let action = if created {
            DurabilityAction::CreateFile { path, value }
        } else {
            DurabilityAction::WriteFile { path, value }
        };
        record(
            trace,
            action,
            vec![node(path, Some(&Node::File(id)))],
            Vec::new(),
            vec![data(id, bytes)],
            Vec::new(),
        );
    }
}

pub(super) fn create_dir(trace: &Option<DurabilityTrace>, parts: &[OsString]) {
    if let Some(path) = path(trace, parts) {
        record(
            trace,
            DurabilityAction::CreateDir { path },
            vec![node(path, Some(&Node::Dir(BTreeMap::new())))],
            Vec::new(),
            Vec::new(),
            Vec::new(),
        );
    }
}

pub(super) fn remove_file(trace: &Option<DurabilityTrace>, parts: &[OsString]) {
    if let Some(path) = path(trace, parts) {
        record(
            trace,
            DurabilityAction::RemoveFile { path },
            vec![node(path, None)],
            Vec::new(),
            Vec::new(),
            Vec::new(),
        );
    }
}

pub(super) fn remove_dir(trace: &Option<DurabilityTrace>, parts: &[OsString]) {
    if let Some(path) = path(trace, parts) {
        record(
            trace,
            DurabilityAction::RemoveEmptyDir { path },
            vec![node(path, None)],
            Vec::new(),
            Vec::new(),
            Vec::new(),
        );
    }
}

pub(super) fn remove_tree(
    trace: &Option<DurabilityTrace>,
    parts: &[OsString],
    removed: Vec<NodeValue>,
) {
    if let Some(path) = path(trace, parts) {
        record(
            trace,
            DurabilityAction::RemoveTree { path },
            removed,
            Vec::new(),
            Vec::new(),
            Vec::new(),
        );
    }
}

pub(super) fn rename(
    trace: &Option<DurabilityTrace>,
    movement: Option<(u32, u32, Vec<MovePair>)>,
    source_file: Option<u64>,
) {
    if let Some((from, to, pairs)) = movement {
        let destination = if let Some(id) = source_file {
            node(to, Some(&Node::File(id)))
        } else {
            node(to, Some(&Node::Dir(BTreeMap::new())))
        };
        record(
            trace,
            DurabilityAction::Move { from, to, pairs },
            vec![node(from, None), destination],
            Vec::new(),
            Vec::new(),
            Vec::new(),
        );
    }
}

pub(super) fn publish(trace: &Option<DurabilityTrace>, parts: &[OsString], id: u64, bytes: &[u8]) {
    if let Some(path) = path(trace, parts) {
        record(
            trace,
            DurabilityAction::PublishNew {
                path,
                value: crate::model_trace::durability::contents(bytes),
            },
            vec![node(path, Some(&Node::File(id)))],
            Vec::new(),
            vec![data(id, bytes)],
            vec![data(id, bytes)],
        );
    }
}

pub(super) fn append(
    trace: &Option<DurabilityTrace>,
    parts: &[OsString],
    id: u64,
    suffix: &[u8],
    result: &[u8],
) {
    if let Some(path) = path(trace, parts) {
        record(
            trace,
            DurabilityAction::Append {
                path,
                suffix: crate::model_trace::durability::contents(suffix),
                value: crate::model_trace::durability::contents(result),
            },
            vec![node(path, Some(&Node::File(id)))],
            Vec::new(),
            vec![data(id, result)],
            Vec::new(),
        );
    }
}

pub(super) fn truncate(
    trace: &Option<DurabilityTrace>,
    parts: &[OsString],
    id: u64,
    len: u64,
    result: &[u8],
) {
    if let Some(path) = path(trace, parts) {
        record(
            trace,
            DurabilityAction::Truncate {
                path,
                len,
                value: crate::model_trace::durability::contents(result),
            },
            vec![node(path, Some(&Node::File(id)))],
            Vec::new(),
            vec![data(id, result)],
            Vec::new(),
        );
    }
}

pub(super) fn path(trace: &Option<DurabilityTrace>, parts: &[OsString]) -> Option<u32> {
    trace.as_ref().map(|trace| trace.path(parts))
}

pub(super) fn node(path: u32, node: Option<&Node>) -> NodeValue {
    let (kind, inode) = match node {
        None => ("absent", 0),
        Some(Node::Dir(_)) => ("dir", 0),
        Some(Node::File(id)) => ("file", crate::model_trace::durability::inode(*id)),
    };
    NodeValue {
        path,
        kind: kind.into(),
        inode,
    }
}

pub(super) fn data(id: u64, bytes: &[u8]) -> DataValue {
    DataValue {
        inode: crate::model_trace::durability::inode(id),
        value: crate::model_trace::durability::contents(bytes),
    }
}

pub(super) fn copy(fs: &super::MemFs, from: &Path, to: &Path) -> crate::VfsResult<u64> {
    let copied = suppress(|| crate::copy_in_chunks(fs, from, to))?;
    let from_parts = path_parts(from);
    let to_parts = path_parts(to);
    let guard = fs.tree();
    if let (Some(trace), Some(from_parts), Some(to_parts)) =
        (&guard.durability, from_parts, to_parts)
        && let Ok(Node::File(id)) = super::node_at(&guard.live, &to_parts, "copy_file", to)
    {
        let from = trace.path(&from_parts);
        let to = trace.path(&to_parts);
        let bytes = guard
            .live_data
            .get(id)
            .map(Vec::as_slice)
            .unwrap_or_default();
        record(
            &Some(trace.clone()),
            DurabilityAction::CopyFile {
                from,
                to,
                value: crate::model_trace::durability::contents(bytes),
            },
            vec![node(to, Some(&Node::File(*id)))],
            Vec::new(),
            vec![data(*id, bytes)],
            Vec::new(),
        );
    }
    Ok(copied)
}

pub(super) fn move_pairs(
    trace: &Option<DurabilityTrace>,
    from: &[OsString],
    to: &[OsString],
    node: &Node,
) -> Option<(u32, u32, Vec<MovePair>)> {
    let trace = trace.as_ref()?;
    let mut descendants = Vec::new();
    let mut relative = Vec::new();
    walk(node, &mut relative, &mut |parts, _| {
        descendants.push(parts.to_vec())
    });
    Some(trace.move_pairs(from, to, &descendants))
}

pub(super) fn subtree(
    trace: &Option<DurabilityTrace>,
    root: &[OsString],
    node: &Node,
) -> Vec<NodeValue> {
    let Some(trace) = trace else {
        return Vec::new();
    };
    let mut paths = vec![node_value(trace, root, None)];
    let mut relative = Vec::new();
    walk(node, &mut relative, &mut |parts, _| {
        paths.push(node_value(trace, &[root, parts].concat(), None));
    });
    paths
}

fn node_value(trace: &DurabilityTrace, parts: &[OsString], node: Option<&Node>) -> NodeValue {
    self::node(trace.path(parts), node)
}

fn walk(node: &Node, parts: &mut Vec<OsString>, f: &mut impl FnMut(&[OsString], &Node)) {
    if let Node::Dir(children) = node {
        for (name, child) in children {
            parts.push(name.clone());
            f(parts, child);
            walk(child, parts, f);
            parts.pop();
        }
    }
}

type Snapshot = BTreeMap<Vec<OsString>, (NodeValue, Option<Vec<u8>>)>;

pub(super) fn crash_before(
    trace: &DurabilityTrace,
    live: &BTreeMap<OsString, Node>,
    data: &HashMap<u64, Vec<u8>>,
) -> Snapshot {
    let mut out = BTreeMap::new();
    for (name, node) in live {
        snapshot_node(trace, &mut out, &mut vec![name.clone()], node, data);
    }
    out
}

fn snapshot_node(
    trace: &DurabilityTrace,
    out: &mut Snapshot,
    parts: &mut Vec<OsString>,
    node: &Node,
    data: &HashMap<u64, Vec<u8>>,
) {
    let bytes = match node {
        Node::File(id) => Some(data.get(id).cloned().unwrap_or_default()),
        Node::Dir(_) => None,
    };
    out.insert(parts.clone(), (node_value(trace, parts, Some(node)), bytes));
    if let Node::Dir(children) = node {
        for (name, child) in children {
            parts.push(name.clone());
            snapshot_node(trace, out, parts, child, data);
            parts.pop();
        }
    }
}

pub(super) fn crash_after(
    trace: &DurabilityTrace,
    before: Snapshot,
    live: &BTreeMap<OsString, Node>,
    data: &HashMap<u64, Vec<u8>>,
) {
    let after = crash_before(trace, live, data);
    let mut live = Vec::new();
    let mut live_data = Vec::new();
    for (parts, (old, _)) in &before {
        if !after.contains_key(parts) {
            live.push(node(old.path, None));
        }
    }
    for (parts, (new, bytes)) in &after {
        let old = before.get(parts);
        if old.is_none_or(|(old, _)| old != new) {
            live.push(new.clone());
        }
        if let Some(bytes) = bytes
            && old.is_none_or(|(_, old)| old.as_ref() != Some(bytes))
        {
            live_data.push(DataValue {
                inode: new.inode,
                value: crate::model_trace::durability::contents(bytes),
            });
        }
    }
    trace.record(
        DurabilityAction::Crash,
        live,
        Vec::new(),
        live_data,
        Vec::new(),
    );
}

pub(super) fn metadata(
    trace: &Option<DurabilityTrace>,
    parts: &[OsString],
    node: &crate::VfsResult<&Node>,
) {
    let kind = match node {
        Ok(Node::File(_)) => "file",
        Ok(Node::Dir(_)) => "dir",
        Err(error) if error.kind() == crate::VfsErrorKind::NotFound => "absent",
        Err(_) => return,
    };
    if let Some(path) = path(trace, parts) {
        record(
            trace,
            DurabilityAction::Metadata {
                path,
                kind: kind.into(),
            },
            Vec::new(),
            Vec::new(),
            Vec::new(),
            Vec::new(),
        );
    }
}

pub(super) fn path_parts(path: &Path) -> Option<Vec<OsString>> {
    super::split_path(path, "trace").ok()
}
