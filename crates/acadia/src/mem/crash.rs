// Copyright (c) Michael Grier.

use super::Name;
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::ffi::OsString;
use std::path::{Path, PathBuf};

use super::{Inner, Node, dir_of_mut, err};
use crate::{PathMatcher, VfsErrorKind, VfsResult, case::CaseMode};

#[cfg(test)]
mod tests;

/// The resolution chosen for a path when the simulated host crashes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CrashOutcome {
    /// Keep only the durable name and bytes.
    Lose,
    /// Keep the live name and bytes.
    Keep,
    /// Keep this many bytes of an unsynced append; other changes are lost.
    Prefix(usize),
    /// Keep this many zero bytes after the synced append prefix, or as an unsynced whole
    /// file. The count is capped by the live data's available length.
    Zeros(usize),
    /// Keep the live file name but resolve its unsynced contents to empty.
    Nothing,
}

impl CrashOutcome {
    #[cfg(feature = "model-trace")]
    pub(crate) fn name(self) -> &'static str {
        match self {
            Self::Lose => "lose",
            Self::Keep => "keep",
            Self::Prefix(_) => "prefix",
            Self::Zeros(_) => "zeros",
            Self::Nothing => "nothing",
        }
    }

    #[cfg(feature = "model-trace")]
    pub(crate) fn at(self) -> Option<usize> {
        match self {
            Self::Prefix(n) | Self::Zeros(n) => Some(n),
            _ => None,
        }
    }
}

/// A deterministic crash policy, with first-matching path rules overriding its default.
///
/// The default loses every unsynced change. Rules select paths, not Vfs calls; they are
/// evaluated when a crash starts, without consuming operation fault schedules. A live
/// ancestor is retained when needed to reach an explicitly selected live descendant.
#[derive(Clone, Debug)]
pub struct CrashPolicy {
    default: CrashOutcome,
    rules: Vec<(PathMatcher, CrashOutcome)>,
}

impl Default for CrashPolicy {
    fn default() -> Self {
        Self::lose()
    }
}

impl CrashPolicy {
    /// Loses all unsynced changes.
    #[must_use]
    pub fn lose() -> Self {
        Self {
            default: CrashOutcome::Lose,
            rules: Vec::new(),
        }
    }

    /// Keeps all live names and bytes.
    #[must_use]
    pub fn keep() -> Self {
        Self {
            default: CrashOutcome::Keep,
            rules: Vec::new(),
        }
    }

    /// Tears unsynced appends at `at` bytes beyond their synced prefix; other unsynced
    /// changes are lost. Counts beyond the available tail retain the entire append.
    #[must_use]
    pub fn tear(at: usize) -> Self {
        Self {
            default: CrashOutcome::Prefix(at),
            rules: Vec::new(),
        }
    }

    /// Sets the default resolution, overridden by subsequent matching rules.
    #[must_use]
    pub fn with_default(mut self, outcome: CrashOutcome) -> Self {
        self.default = outcome;
        self
    }

    /// Adds a first-matching rule for paths accepted by `matcher`.
    #[must_use]
    pub fn rule(mut self, matcher: PathMatcher, outcome: CrashOutcome) -> Self {
        self.rules.push((matcher, outcome));
        self
    }

    /// The configured resolution for `path`, before checking whether it applies to a live file.
    #[must_use]
    pub fn outcome_for(&self, path: impl AsRef<Path>) -> CrashOutcome {
        self.outcome_for_mode(path, CaseMode::Sensitive)
    }

    pub(super) fn outcome_for_mode(&self, path: impl AsRef<Path>, mode: CaseMode) -> CrashOutcome {
        self.choice(path.as_ref(), mode).0
    }

    pub(super) fn is_loss(&self) -> bool {
        self.default == CrashOutcome::Lose && self.rules.is_empty()
    }

    fn choice(&self, path: &Path, mode: CaseMode) -> (CrashOutcome, bool) {
        self.rules
            .iter()
            .find(|(matcher, _)| matcher.matches_case(path, mode))
            .map_or((self.default, false), |(_, outcome)| (*outcome, true))
    }
}

#[derive(Clone, Debug)]
pub(super) enum Pending {
    Whole,
    Append(Vec<u8>),
}

pub(super) struct Resolution {
    pub tree: BTreeMap<Name, Node>,
    pub data: HashMap<u64, Vec<u8>>,
    pub durable_data: HashMap<u64, Vec<u8>>,
}

type Paths = BTreeMap<Vec<Name>, (Option<Node>, Option<Node>)>;
type Fingerprint = Vec<(Vec<OsString>, Option<u64>, Option<Vec<u8>>)>;

fn paths(inner: &Inner) -> Paths {
    let mut paths = BTreeMap::new();
    fn walk(tree: &BTreeMap<Name, Node>, path: &mut Vec<Name>, paths: &mut Paths, live: bool) {
        for (name, node) in tree {
            path.push(name.clone());
            let entry = paths.entry(path.clone()).or_default();
            let node_key = match node {
                Node::Dir(_) => Node::Dir(BTreeMap::new()),
                Node::File(id) => Node::File(*id),
            };
            if live {
                entry.0 = Some(node_key);
            } else {
                entry.1 = Some(node_key);
            }
            if let Node::Dir(children) = node {
                walk(children, path, paths, live);
            }
            path.pop();
        }
    }
    walk(&inner.live, &mut Vec::new(), &mut paths, true);
    walk(&inner.durable, &mut Vec::new(), &mut paths, false);
    paths
}

fn full(parts: &[Name]) -> PathBuf {
    parts.iter().map(Name::spelling).collect()
}

fn effective(inner: &Inner) -> BTreeMap<Name, Node> {
    let mut tree = inner.durable.clone();
    let mut unnamed: Vec<_> = inner.unnamed.iter().collect();
    unnamed.sort();
    for parts in unnamed {
        if let Some((name, parents)) = parts.split_last()
            && let Ok(dir) = dir_of_mut(&mut tree, parents, "crash", Path::new(""))
        {
            dir.remove(name);
        }
    }
    tree
}

#[cfg(feature = "model-trace")]
pub(super) fn choices(
    inner: &Inner,
    policy: &CrashPolicy,
    mode: CaseMode,
) -> Vec<(Vec<Name>, CrashOutcome)> {
    paths(inner)
        .into_iter()
        .map(|(path, (live, _))| {
            let outcome = normalize(inner, live.as_ref(), policy.choice(&full(&path), mode).0);
            (path, outcome)
        })
        .collect()
}

fn normalize(inner: &Inner, live: Option<&Node>, outcome: CrashOutcome) -> CrashOutcome {
    if matches!(outcome, CrashOutcome::Lose | CrashOutcome::Keep) {
        return outcome;
    }
    if let Some(Node::File(id)) = live {
        if matches!(outcome, CrashOutcome::Prefix(_))
            && !matches!(inner.pending.get(id), Some(Pending::Append(base))
                if inner.live_data.get(id).is_some_and(|data| data.starts_with(base)))
        {
            return CrashOutcome::Lose;
        }
        outcome
    } else {
        CrashOutcome::Lose
    }
}

#[derive(Debug)]
struct Selected {
    data: Vec<u8>,
    known: bool,
    explicit: bool,
}

fn file_data(inner: &Inner, id: u64, outcome: CrashOutcome, explicit: bool) -> VfsResult<Selected> {
    let live = inner
        .live_data
        .get(&id)
        .map(Vec::as_slice)
        .unwrap_or_default();
    let durable = inner.durable_data.get(&id);
    let old = || Selected {
        data: durable.cloned().unwrap_or_default(),
        known: true,
        explicit,
    };
    let current = || Selected {
        data: live.to_vec(),
        known: true,
        explicit,
    };
    let same = durable.is_some_and(|old| old == live);
    if same {
        return Ok(old());
    }
    let selected = match outcome {
        CrashOutcome::Lose => old(),
        CrashOutcome::Keep => current(),
        CrashOutcome::Prefix(n) => match inner.pending.get(&id) {
            Some(Pending::Append(base)) if live.starts_with(base) => {
                let end = base.len() + n.min(live.len() - base.len());
                Selected {
                    data: live[..end].to_vec(),
                    known: true,
                    explicit,
                }
            }
            _ => old(),
        },
        CrashOutcome::Zeros(n) => {
            let (base, limit) = match inner.pending.get(&id) {
                Some(Pending::Append(base)) if live.starts_with(base) => {
                    (base.as_slice(), live.len() - base.len())
                }
                _ => (&[][..], live.len()),
            };
            let mut data = base.to_vec();
            data.resize(base.len() + n.min(limit), 0);
            Selected {
                data,
                known: true,
                explicit,
            }
        }
        CrashOutcome::Nothing => {
            if matches!(inner.pending.get(&id), Some(Pending::Append(base)) if !base.is_empty()) {
                return Err(err(
                    VfsErrorKind::InvalidInput,
                    "crash",
                    Path::new(""),
                    "empty cannot discard a synced append prefix",
                ));
            }
            Selected {
                data: Vec::new(),
                known: true,
                explicit,
            }
        }
    };
    Ok(selected)
}

fn required(inner: &Inner, policy: &CrashPolicy, mode: CaseMode) -> BTreeSet<Vec<Name>> {
    let mut out = BTreeSet::new();
    for (path, (live, _)) in paths(inner) {
        if live.is_some() {
            let (outcome, explicit) = policy.choice(&full(&path), mode);
            if explicit && outcome != CrashOutcome::Lose {
                for depth in 1..path.len() {
                    out.insert(path[..depth].to_vec());
                }
            }
        }
    }
    out
}

pub(super) fn resolve(
    inner: &Inner,
    policy: &CrashPolicy,
    mode: CaseMode,
) -> VfsResult<Resolution> {
    let old = effective(inner);
    let required = required(inner, policy, mode);
    let mut selected = HashMap::<u64, Selected>::new();
    fn merge(
        inner: &Inner,
        policy_mode: (&CrashPolicy, CaseMode),
        required: &BTreeSet<Vec<Name>>,
        live: &BTreeMap<Name, Node>,
        old: &BTreeMap<Name, Node>,
        path: &mut Vec<Name>,
        selected: &mut HashMap<u64, Selected>,
    ) -> VfsResult<BTreeMap<Name, Node>> {
        let (policy, mode) = policy_mode;
        let names: BTreeSet<_> = live.keys().chain(old.keys()).collect();
        let mut tree = BTreeMap::new();
        for name in names {
            path.push(name.clone());
            let live_entry = live.get_key_value(name);
            let old_entry = old.get_key_value(name);
            let (live, old) = (
                live_entry.map(|(_, node)| node),
                old_entry.map(|(_, node)| node),
            );
            let (outcome, explicit) = policy.choice(&full(path), mode);
            let outcome = normalize(inner, live, outcome);
            let node = if outcome == CrashOutcome::Keep
                || (required.contains(path) && matches!(live, Some(Node::Dir(_))))
            {
                live_entry
            } else if outcome == CrashOutcome::Lose {
                old_entry
            } else if matches!(live, Some(Node::File(_))) {
                live_entry
            } else {
                old_entry
            };
            if let Some((name, node)) = node {
                let node = if let Node::Dir(_) = node {
                    let empty = BTreeMap::new();
                    let live_children = if let Some(Node::Dir(children)) = live {
                        children
                    } else {
                        &empty
                    };
                    let old_children = if let Some(Node::Dir(children)) = old {
                        children
                    } else {
                        &empty
                    };
                    Node::Dir(merge(
                        inner,
                        policy_mode,
                        required,
                        live_children,
                        old_children,
                        path,
                        selected,
                    )?)
                } else {
                    if let Node::File(id) = node {
                        let value = file_data(inner, *id, outcome, explicit)?;
                        if let Some(previous) = selected.get(id) {
                            if !previous.explicit && value.explicit {
                                selected.insert(*id, value);
                            } else if previous.explicit && !value.explicit {
                            } else if previous.data != value.data {
                                return Err(err(
                                    VfsErrorKind::InvalidInput,
                                    "crash",
                                    &full(path),
                                    "aliases select different crash bytes",
                                ));
                            } else if value.known && !previous.known {
                                selected.insert(*id, value);
                            }
                        } else {
                            selected.insert(*id, value);
                        }
                    }
                    node.clone()
                };
                tree.insert(name.clone(), node);
            }
            path.pop();
        }
        Ok(tree)
    }
    let tree = merge(
        inner,
        (policy, mode),
        &required,
        &inner.live,
        &old,
        &mut Vec::new(),
        &mut selected,
    )?;
    let (data, durable_data) = selected.into_iter().fold(
        (HashMap::new(), HashMap::new()),
        |(mut data, mut durable), (id, value)| {
            data.insert(id, value.data.clone());
            if value.known {
                durable.insert(id, value.data);
            }
            (data, durable)
        },
    );
    let mut live_data = HashMap::new();
    for node in tree.values() {
        fn collect(node: &Node, data: &HashMap<u64, Vec<u8>>, out: &mut HashMap<u64, Vec<u8>>) {
            match node {
                Node::File(id) => {
                    out.entry(*id)
                        .or_insert_with(|| data.get(id).cloned().unwrap_or_default());
                }
                Node::Dir(children) => {
                    for child in children.values() {
                        collect(child, data, out);
                    }
                }
            }
        }
        collect(node, &data, &mut live_data);
    }
    Ok(Resolution {
        tree,
        data: live_data,
        durable_data,
    })
}

fn options(inner: &Inner, live: Option<&Node>, old: Option<&Node>) -> Vec<CrashOutcome> {
    let mut out = vec![CrashOutcome::Lose];
    if live.is_some() || old.is_some() {
        out.push(CrashOutcome::Keep);
    }
    if let Some(Node::File(id)) = live {
        let data = inner
            .live_data
            .get(id)
            .map(Vec::as_slice)
            .unwrap_or_default();
        let durable = inner.durable_data.get(id);
        if matches!(old, Some(Node::File(old)) if old == id)
            && durable.map(Vec::as_slice).unwrap_or_default() == data
        {
            return Vec::new();
        }
        if durable.is_some_and(|old| old == data) {
            return out;
        }
        if let Some(Pending::Append(base)) = inner.pending.get(id) {
            if data.starts_with(base) {
                for n in 0..=data.len() - base.len() {
                    out.push(CrashOutcome::Prefix(n));
                    out.push(CrashOutcome::Zeros(n));
                }
            }
            if base.is_empty() {
                out.push(CrashOutcome::Nothing);
            }
        } else {
            for n in 0..=data.len() {
                out.push(CrashOutcome::Zeros(n));
            }
            out.push(CrashOutcome::Nothing);
        }
    } else if matches!(old, Some(Node::File(_))) && live.is_none() {
        return vec![CrashOutcome::Lose, CrashOutcome::Keep];
    }
    if matches!((live, old), (Some(Node::Dir(_)), Some(Node::Dir(_)))) {
        return Vec::new();
    }
    if matches!((live, old), (None, None)) {
        return Vec::new();
    }
    if let (Some(Node::File(a)), Some(Node::File(b))) = (live, old)
        && a == b
        && inner
            .live_data
            .get(a)
            .map(Vec::as_slice)
            .unwrap_or_default()
            == inner
                .durable_data
                .get(a)
                .map(Vec::as_slice)
                .unwrap_or_default()
    {
        return Vec::new();
    }
    out
}

fn fingerprint(resolution: &Resolution) -> Fingerprint {
    fn walk(
        tree: &BTreeMap<Name, Node>,
        data: &HashMap<u64, Vec<u8>>,
        path: &mut Vec<Name>,
        out: &mut Fingerprint,
    ) {
        for (name, node) in tree {
            path.push(name.clone());
            match node {
                Node::File(id) => out.push((
                    path.iter().map(|n| n.spelling().to_owned()).collect(),
                    Some(*id),
                    data.get(id).cloned(),
                )),
                Node::Dir(children) => {
                    out.push((
                        path.iter().map(|n| n.spelling().to_owned()).collect(),
                        None,
                        None,
                    ));
                    walk(children, data, path, out);
                }
            }
            path.pop();
        }
    }
    let mut out = Vec::new();
    walk(
        &resolution.tree,
        &resolution.data,
        &mut Vec::new(),
        &mut out,
    );
    out
}

pub(super) fn outcomes(inner: &Inner, mode: CaseMode) -> Vec<CrashPolicy> {
    let mut variables = Vec::new();
    for (path, (live, old)) in paths(inner) {
        let mut choices = options(inner, live.as_ref(), old.as_ref());
        if live.is_some() && old.is_some() {
            let live_names = super::name::live_names(&inner.live, &path);
            let old_names = super::name::live_names(&inner.durable, &path);
            if live_names.last().unwrap().spelling() != old_names.last().unwrap().spelling() {
                choices = vec![CrashOutcome::Lose, CrashOutcome::Keep];
            }
        }
        if choices.len() > 1 {
            variables.push((path, choices));
        }
    }
    let mut out = Vec::new();
    let mut seen = BTreeSet::new();
    fn visit(
        inner: &Inner,
        mode: CaseMode,
        vars: &[(Vec<Name>, Vec<CrashOutcome>)],
        at: usize,
        policy: CrashPolicy,
        seen: &mut BTreeSet<Fingerprint>,
        out: &mut Vec<CrashPolicy>,
    ) {
        if at == vars.len() {
            if let Ok(resolution) = resolve(inner, &policy, mode)
                && seen.insert(fingerprint(&resolution))
            {
                out.push(policy);
            }
            return;
        }
        let (path, choices) = &vars[at];
        for choice in choices {
            let next = if *choice == CrashOutcome::Lose {
                policy.clone()
            } else {
                policy.clone().rule(PathMatcher::exact(full(path)), *choice)
            };
            visit(inner, mode, vars, at + 1, next, seen, out);
        }
    }
    visit(
        inner,
        mode,
        &variables,
        0,
        CrashPolicy::lose(),
        &mut seen,
        &mut out,
    );
    out
}
