// Copyright (c) Michael Grier.

//! Merging the durability traces of a family -- executions that share a history, such as forks of
//! one populated filesystem -- into one tree, so a checker consumes the shared history once.
//!
//! The tree is an NDJSON trace like any other: a metadata header, then events. Events are
//! numbered in preorder, so an event's first child is the event after it. An event whose
//! successors are not exactly the next event names them in `next` (an empty list for a leaf), and
//! an event at which a member trace ends carries `end`. A linear trace carries neither field, and
//! `MemFsDurabilityTrace` treats it as before.
//!
//! Two events are the same history when they agree in everything but `source`, the recorder's
//! name, which differs between forks.
//!
//! A recorder numbers paths per trace, so two forks that each register a path after forking can
//! give one number to paths under different parents. A path's parent is a constant of the model,
//! so such a number is renumbered in the later member, in its header and in every event that names
//! it. The shared history is not disturbed: before the fork both members name the same paths by
//! the same numbers, so a number whose parents disagree occurs only after it. Two branches may
//! still use one number for different paths under the same parent; no behaviour of the tree passes
//! through both branches, so nothing in the model relates them.

use std::collections::{BTreeMap, BTreeSet};

use serde_json::{Map, Value};
use sha2::{Digest, Sha256};

/// A merged family: the tree trace's text, and for each member, in the order given, the 1-based
/// position of the event at which that member ends. `events` counts the tree's events, each shared
/// event once; `depth` is the longest member's length, the deepest behaviour a check explores.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Family {
    pub text: String,
    pub ends: Vec<usize>,
    pub events: usize,
    pub depth: usize,
}

struct Node {
    key: String,
    event: Value,
    children: Vec<usize>,
    end: bool,
}

struct Member {
    header: Map<String, Value>,
    events: Vec<Value>,
}

/// The event fields that name a path, as a number or in a list of records that do.
const PATH_FIELDS: [&str; 5] = ["path", "from", "to", "old", "new"];

fn parse(member: usize, text: &str) -> Result<Member, String> {
    let mut lines = text.lines().filter(|line| !line.trim().is_empty());
    let header = lines
        .next()
        .ok_or_else(|| format!("member {member} is empty"))?;
    let header: Value = serde_json::from_str(header)
        .map_err(|error| format!("member {member} header is not JSON: {error}"))?;
    let Value::Object(header) = header else {
        return Err(format!("member {member} header is not an object"));
    };
    if header.get("event") != Some(&Value::String("Metadata".into())) {
        return Err(format!(
            "member {member} does not begin with a Metadata record"
        ));
    }
    let events = lines
        .enumerate()
        .map(|(index, line)| {
            serde_json::from_str(line).map_err(|error| {
                format!("member {member} event {} is not JSON: {error}", index + 1)
            })
        })
        .collect::<Result<Vec<Value>, String>>()?;
    if events.is_empty() {
        return Err(format!("member {member} records no events"));
    }
    Ok(Member { header, events })
}

fn key(event: &Value) -> String {
    let mut event = event.clone();
    if let Value::Object(fields) = &mut event {
        fields.remove("source");
    }
    event.to_string()
}

fn number(value: &Value, what: &str) -> Result<u64, String> {
    match value {
        Value::Number(number) => number.as_u64(),
        Value::String(text) => text.parse().ok(),
        _ => None,
    }
    .ok_or_else(|| format!("{what} is not a path number: {value}"))
}

fn array<'a>(header: &'a Map<String, Value>, field: &str) -> Result<&'a [Value], String> {
    match header.get(field) {
        Some(Value::Array(items)) => Ok(items),
        None => Ok(&[]),
        Some(other) => Err(format!("header field {field} is not a list: {other}")),
    }
}

/// The member's paths with their parents, each after its parent, so a parent is renumbered before
/// the paths below it are compared.
fn by_depth(member: usize, header: &Map<String, Value>) -> Result<Vec<(u64, u64)>, String> {
    let mut parent = BTreeMap::new();
    for entry in array(header, "parents")? {
        parent.insert(
            number(&entry["path"], "a parent entry's path")?,
            number(&entry["parent"], "a parent entry's parent")?,
        );
    }
    let depth = |mut path: u64| {
        let mut depth = 0usize;
        while let Some(&up) = parent.get(&path) {
            if up == 0 || depth > parent.len() {
                break;
            }
            path = up;
            depth += 1;
        }
        depth
    };
    let mut paths: Vec<(u64, u64)> = parent.iter().map(|(&path, &up)| (path, up)).collect();
    paths.sort_by_key(|&(path, _)| (depth(path), path));
    if paths.iter().any(|&(path, up)| up == path) {
        return Err(format!("member {member} makes a path its own parent"));
    }
    Ok(paths)
}

fn renumber(value: &mut Value, map: &BTreeMap<u64, u64>) {
    match value {
        Value::Object(fields) => {
            for (name, field) in fields.iter_mut() {
                let renamed = PATH_FIELDS.contains(&name.as_str())
                    && match field {
                        Value::Number(number) => number
                            .as_u64()
                            .and_then(|path| map.get(&path))
                            .map(|&to| *field = serde_json::json!(to))
                            .is_some(),
                        _ => false,
                    };
                if !renamed {
                    renumber(field, map);
                }
            }
        }
        Value::Array(items) => items.iter_mut().for_each(|item| renumber(item, map)),
        _ => {}
    }
}

/// Merges the member traces, given as NDJSON text, into one tree. Fails when a member is not a
/// durability trace.
pub fn merge(members: &[&str]) -> Result<Family, String> {
    if members.is_empty() {
        return Err("a family has at least one member".into());
    }
    let mut parsed = members
        .iter()
        .enumerate()
        .map(|(index, text)| parse(index, text))
        .collect::<Result<Vec<_>, _>>()?;
    let depth = parsed
        .iter()
        .map(|member| member.events.len())
        .max()
        .unwrap_or(0);
    let mut fresh = 0u64;
    for member in &parsed {
        for path in array(&member.header, "paths")? {
            fresh = fresh.max(number(path, "a header path")?);
        }
    }

    let mut parents = BTreeMap::<u64, u64>::new();
    let mut moves = BTreeMap::<String, Value>::new();
    let mut nodes = vec![Node {
        key: String::new(),
        event: Value::Null,
        children: Vec::new(),
        end: false,
    }];
    let mut ends = Vec::with_capacity(parsed.len());
    for (index, member) in parsed.iter_mut().enumerate() {
        let mut map = BTreeMap::new();
        for (path, parent) in by_depth(index, &member.header)? {
            let parent = map.get(&parent).copied().unwrap_or(parent);
            match parents.get(&path) {
                Some(&known) if known != parent => {
                    fresh += 1;
                    parents.insert(fresh, parent);
                    map.insert(path, fresh);
                }
                Some(_) => {}
                None => {
                    parents.insert(path, parent);
                }
            }
        }
        let paths: BTreeSet<u64> = array(&member.header, "paths")?
            .iter()
            .map(|path| number(path, "a header path"))
            .collect::<Result<_, _>>()?;
        if let Some(missing) = paths
            .iter()
            .find(|path| !parents.contains_key(&map.get(path).copied().unwrap_or(**path)))
        {
            return Err(format!(
                "member {index} names path {missing} without a parent entry"
            ));
        }
        for movement in array(&member.header, "moves")? {
            let mut movement = movement.clone();
            renumber(&mut movement, &map);
            moves.insert(movement.to_string(), movement);
        }
        let mut at = 0;
        for event in &mut member.events {
            renumber(event, &map);
            let key = key(event);
            at = match nodes[at]
                .children
                .iter()
                .copied()
                .find(|&child| nodes[child].key == key)
            {
                Some(child) => child,
                None => {
                    nodes.push(Node {
                        key,
                        event: event.clone(),
                        children: Vec::new(),
                        end: false,
                    });
                    let child = nodes.len() - 1;
                    nodes[at].children.push(child);
                    child
                }
            };
        }
        nodes[at].end = true;
        ends.push(at);
    }

    // Number the events in preorder: position[node] is its 1-based place in the merged trace.
    let mut order = Vec::with_capacity(nodes.len() - 1);
    let mut stack: Vec<usize> = nodes[0].children.iter().rev().copied().collect();
    while let Some(node) = stack.pop() {
        order.push(node);
        stack.extend(nodes[node].children.iter().rev().copied());
    }
    let mut position = vec![0usize; nodes.len()];
    for (index, &node) in order.iter().enumerate() {
        position[node] = index + 1;
    }

    let mut header = parsed.swap_remove(0).header;
    header.insert(
        "paths".into(),
        Value::Array(
            parents
                .keys()
                .map(|&path| serde_json::json!(path))
                .collect(),
        ),
    );
    header.insert(
        "parents".into(),
        Value::Array(
            parents
                .iter()
                .map(|(&path, &parent)| serde_json::json!({ "path": path, "parent": parent }))
                .collect(),
        ),
    );
    header.insert("moves".into(), Value::Array(moves.into_values().collect()));
    let mut text = Value::Object(header).to_string();
    text.push('\n');
    for &node in &order {
        let here = position[node];
        let next: Vec<usize> = nodes[node]
            .children
            .iter()
            .map(|&child| position[child])
            .collect();
        let mut event = nodes[node].event.clone();
        if let Value::Object(fields) = &mut event {
            if next != [here + 1] {
                fields.insert("next".into(), serde_json::json!(next));
            }
            if nodes[node].end {
                fields.insert("end".into(), Value::Bool(true));
            }
        }
        text.push_str(&event.to_string());
        text.push('\n');
    }
    Ok(Family {
        text,
        ends: ends.into_iter().map(|node| position[node]).collect(),
        events: order.len(),
        depth,
    })
}

/// Groups the traces, given as NDJSON text, whose first `shared` events are the same history, as
/// lists of their indices in the order given. A trace in no list shares that many events with no
/// other trace, or has fewer. Two traces in one list therefore share at least `shared` events,
/// which is what a family check saves for each member after the first. Fails when a trace is not
/// a durability trace, or `shared` is zero.
pub fn group(traces: &[&str], shared: usize) -> Result<Vec<Vec<usize>>, String> {
    if shared == 0 {
        return Err("a family shares at least one event".into());
    }
    let mut groups = BTreeMap::<[u8; 32], Vec<usize>>::new();
    for (index, text) in traces.iter().enumerate() {
        let mut lines = text.lines().filter(|line| !line.trim().is_empty());
        if lines.next().is_none() {
            return Err(format!("trace {index} is empty"));
        }
        let mut digest = Sha256::new();
        let mut counted = 0;
        for line in lines.take(shared) {
            let event: Value = serde_json::from_str(line).map_err(|error| {
                format!("trace {index} event {} is not JSON: {error}", counted + 1)
            })?;
            digest.update(key(&event).as_bytes());
            digest.update(b"\n");
            counted += 1;
        }
        if counted == shared {
            groups
                .entry(digest.finalize().into())
                .or_default()
                .push(index);
        }
    }
    let mut groups: Vec<Vec<usize>> = groups
        .into_values()
        .filter(|members| members.len() > 1)
        .collect();
    groups.sort();
    Ok(groups)
}
