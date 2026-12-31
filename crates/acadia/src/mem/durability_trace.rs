// Copyright (c) Michael Grier.

use super::Name;
use std::collections::{BTreeMap, HashMap};
use std::ffi::OsString;

use super::Node;
use crate::model_trace::{DataValue, DurabilityAction, DurabilityTrace, MovePair, NodeValue};

pub(super) fn record(
    trace: &Option<DurabilityTrace>,
    action: DurabilityAction,
    live: Vec<NodeValue>,
    durable: Vec<NodeValue>,
    live_data: Vec<DataValue>,
    durable_data: Vec<DataValue>,
) {
    if let Some(trace) = trace {
        trace.record(action, live, durable, live_data, durable_data);
    }
}

pub(super) fn write(
    trace: &Option<DurabilityTrace>,
    parts: &[Name],
    id: u64,
    bytes: &[u8],
    created: bool,
) {
    if let Some(trace) = trace {
        let path = trace.path(&native(parts));
        let value = crate::model_trace::durability::contents(bytes);
        let action = if created {
            DurabilityAction::CreateFile { path, value }
        } else {
            DurabilityAction::WriteFile { path, value }
        };
        trace.record_content(path, action, node(path, Some(&Node::File(id))), bytes);
    }
}

pub(super) fn create_dir(trace: &Option<DurabilityTrace>, parts: &[Name]) {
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

pub(super) fn remove_file(trace: &Option<DurabilityTrace>, parts: &[Name]) {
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

pub(super) fn remove_dir(trace: &Option<DurabilityTrace>, parts: &[Name]) {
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
    parts: &[Name],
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

pub(super) fn rename_in_place(trace: &Option<DurabilityTrace>, parts: &[Name]) {
    if let Some(path) = path(trace, parts) {
        record(
            trace,
            DurabilityAction::Rename { path },
            Vec::new(),
            Vec::new(),
            Vec::new(),
            Vec::new(),
        );
    }
}

pub(super) fn publish(trace: &Option<DurabilityTrace>, parts: &[Name], id: u64, bytes: &[u8]) {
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
    parts: &[Name],
    id: u64,
    suffix: &[u8],
    result: &[u8],
) {
    if let Some(trace) = trace {
        let path = trace.path(&native(parts));
        trace.record_append(path, node(path, Some(&Node::File(id))), suffix, result);
    }
}

pub(super) fn truncate(
    trace: &Option<DurabilityTrace>,
    parts: &[Name],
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

pub(super) fn path(trace: &Option<DurabilityTrace>, parts: &[Name]) -> Option<u32> {
    trace.as_ref().map(|trace| trace.path(&native(parts)))
}

fn native(parts: &[Name]) -> Vec<OsString> {
    parts.iter().map(|name| name.key().to_owned()).collect()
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

pub(super) fn copy(
    trace: &Option<DurabilityTrace>,
    from: &[Name],
    to: &[Name],
    id: u64,
    bytes: &[u8],
) {
    if let Some(trace) = trace {
        let from = trace.path(&native(from));
        let to = trace.path(&native(to));
        record(
            &Some(trace.clone()),
            DurabilityAction::CopyFile {
                from,
                to,
                value: crate::model_trace::durability::contents(bytes),
            },
            vec![node(to, Some(&Node::File(id)))],
            Vec::new(),
            vec![data(id, bytes)],
            Vec::new(),
        );
    }
}

pub(super) fn move_pairs(
    trace: &Option<DurabilityTrace>,
    from: &[Name],
    to: &[Name],
    node: &Node,
) -> Option<(u32, u32, Vec<MovePair>)> {
    let trace = trace.as_ref()?;
    let mut descendants = Vec::new();
    let mut relative = Vec::new();
    walk(node, &mut relative, &mut |parts, _| {
        descendants.push(parts.to_vec())
    });
    Some(
        trace.move_pairs(
            &native(from),
            &native(to),
            &descendants
                .iter()
                .map(|path| native(path))
                .collect::<Vec<_>>(),
        ),
    )
}

pub(super) fn subtree(
    trace: &Option<DurabilityTrace>,
    root: &[Name],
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

fn node_value(trace: &DurabilityTrace, parts: &[Name], node: Option<&Node>) -> NodeValue {
    self::node(trace.path(&native(parts)), node)
}

fn walk(node: &Node, parts: &mut Vec<Name>, f: &mut impl FnMut(&[Name], &Node)) {
    if let Node::Dir(children) = node {
        for (name, child) in children {
            parts.push(name.clone());
            f(parts, child);
            walk(child, parts, f);
            parts.pop();
        }
    }
}

type Snapshot = BTreeMap<Vec<Name>, (NodeValue, Option<Vec<u8>>)>;

pub(super) fn crash_before(
    trace: &DurabilityTrace,
    live: &BTreeMap<Name, Node>,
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
    parts: &mut Vec<Name>,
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
    live: &BTreeMap<Name, Node>,
    data: &HashMap<u64, Vec<u8>>,
    durable: &BTreeMap<Name, Node>,
    durable_data: &HashMap<u64, Vec<u8>>,
    choices: Option<Vec<crate::model_trace::CrashChoice>>,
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
    // An outcome's data names every file it keeps: a policy that loses everything is resolved as
    // the default crash, whose durable map holds only synced bytes, and a kept file absent from it
    // reads as empty, as the snapshot gives it.
    let (durable, durable_data) = if choices.is_some() {
        let snapshot = crash_before(trace, durable, durable_data);
        let mut data = BTreeMap::new();
        for (node, bytes) in snapshot.values() {
            if let Some(bytes) = bytes {
                data.entry(node.inode).or_insert_with(|| DataValue {
                    inode: node.inode,
                    value: crate::model_trace::durability::contents(bytes),
                });
            }
        }
        let nodes = snapshot.into_values().map(|(node, _)| node).collect();
        (nodes, data.into_values().collect())
    } else {
        (Vec::new(), Vec::new())
    };
    trace.record(
        if let Some(choices) = choices {
            DurabilityAction::CrashOutcome { choices }
        } else {
            DurabilityAction::Crash
        },
        live,
        durable,
        live_data,
        durable_data,
    );
}
