// Copyright (c) Michael Grier.

use std::cmp::Ordering;
use std::collections::BTreeMap;
use std::ffi::{OsStr, OsString};
use std::hash::{Hash, Hasher};

use crate::case::{CaseMode, fold};

use super::{MemFs, Node};

impl MemFs {
    /// Creates an empty filesystem whose names are case-preserving but case-insensitive.
    ///
    /// The spelling of a newly created entry is preserved; all lookups compare Windows
    /// locale-independent UTF-16 code-unit uppercasing. The mode is fixed for every process
    /// view, fork and restart of this filesystem.
    #[must_use]
    // MemFs implements Drop when model-trace records its durability, so the mode cannot be set
    // with struct-update syntax.
    #[allow(clippy::field_reassign_with_default)]
    pub fn new_case_insensitive() -> Self {
        let mut fs = Self::default();
        fs.mode = CaseMode::Insensitive;
        fs
    }

    #[cfg(test)]
    pub(crate) fn root_names(&self) -> Vec<String> {
        self.tree()
            .live
            .keys()
            .map(|name| name.spelling().to_str().unwrap().to_owned())
            .collect()
    }
}

/// The spelling shown by a directory, and the key by which every tree and bookkeeping map
/// compares it. The two differ only in a case-insensitive filesystem.
#[derive(Clone, Debug)]
pub(super) struct Name {
    spelling: Option<OsString>,
    key: OsString,
}

impl Name {
    pub(super) fn new(spelling: &OsStr, mode: CaseMode) -> Self {
        if mode == CaseMode::Sensitive {
            return Self {
                spelling: None,
                key: spelling.to_owned(),
            };
        }
        let spelling = spelling.to_owned();
        let key = OsString::from(fold(spelling.to_str().expect("validated UTF-8 component")));
        if key == spelling {
            Self {
                spelling: None,
                key,
            }
        } else {
            Self {
                spelling: Some(spelling),
                key,
            }
        }
    }

    pub(super) fn spelling(&self) -> &OsStr {
        self.spelling.as_deref().unwrap_or(&self.key)
    }

    pub(super) fn key(&self) -> &OsStr {
        &self.key
    }
}

impl PartialEq for Name {
    fn eq(&self, other: &Self) -> bool {
        self.key() == other.key()
    }
}

impl Eq for Name {}

impl PartialOrd for Name {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for Name {
    fn cmp(&self, other: &Self) -> Ordering {
        self.key().cmp(other.key())
    }
}

impl Hash for Name {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.key().hash(state);
    }
}

#[cfg(feature = "model-trace")]
pub(super) fn native(parts: &[Name]) -> Vec<OsString> {
    parts.iter().map(|name| name.key().to_owned()).collect()
}

#[cfg(feature = "model-trace")]
pub(super) fn from_native(parts: &[OsString], mode: CaseMode) -> Vec<Name> {
    parts.iter().map(|part| Name::new(part, mode)).collect()
}

/// The spelling stored in `tree`, not a lookup's spelling, at each existing component.
pub(super) fn live_names(tree: &BTreeMap<Name, Node>, parts: &[Name]) -> Vec<Name> {
    let mut cur = tree;
    let mut names = Vec::with_capacity(parts.len());
    for name in parts {
        match cur.get_key_value(name) {
            Some((stored, node)) => {
                names.push(stored.clone());
                match node {
                    Node::Dir(children) => cur = children,
                    Node::File(_) => {
                        names.extend_from_slice(&parts[names.len()..]);
                        break;
                    }
                }
            }
            None => {
                names.extend_from_slice(&parts[names.len()..]);
                break;
            }
        }
    }
    names
}

/// Updates an entry's spelling without replacing its node or affecting reference counts.
pub(super) fn set_spelling(map: &mut BTreeMap<Name, Node>, name: &Name) {
    if let Some((stored, _)) = map.get_key_value(name)
        && stored.spelling() != name.spelling()
        && let Some(node) = map.remove(name)
    {
        map.insert(name.clone(), node);
    }
}
