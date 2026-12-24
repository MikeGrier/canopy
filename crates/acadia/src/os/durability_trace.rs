// Copyright (c) Michael Grier.

use std::collections::HashMap;
use std::fs;
use std::io;
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock, PoisonError, Weak};

use crate::model_trace::vfs_durability::{Initial, Recorder};
use crate::model_trace::{MovePair, VfsDurabilityAction, VfsDurabilityTrace};

static TRACES: OnceLock<Mutex<HashMap<PathBuf, Weak<Recorder>>>> = OnceLock::new();

fn registry() -> std::sync::MutexGuard<'static, HashMap<PathBuf, Weak<Recorder>>> {
    TRACES
        .get_or_init(|| Mutex::new(HashMap::new()))
        .lock()
        .unwrap_or_else(PoisonError::into_inner)
}

pub(super) fn key(path: &Path) -> io::Result<PathBuf> {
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

pub(super) fn register(root: &Path) -> io::Result<VfsDurabilityTrace> {
    let root = key(root)?;
    let mut registry = registry();
    registry.retain(|_, trace| trace.strong_count() > 0);
    if let Some(trace) = registry.get(&root).and_then(Weak::upgrade) {
        return Ok(VfsDurabilityTrace::from_owner(trace));
    }
    let initial = snapshot(&root)?;
    let trace = VfsDurabilityTrace::new(root.clone(), initial);
    registry.insert(root, Arc::downgrade(&trace.owner()));
    Ok(trace)
}

pub(super) fn find(paths: &[&Path]) -> Option<Arc<Recorder>> {
    let paths = paths
        .iter()
        .map(|path| key(path))
        .collect::<io::Result<Vec<_>>>()
        .ok()?;
    let mut registry = registry();
    registry.retain(|_, trace| trace.strong_count() > 0);
    registry
        .iter()
        .filter(|(root, _)| paths.iter().all(|path| path.starts_with(root)))
        .max_by_key(|(root, _)| root.components().count())
        .and_then(|(_, trace)| trace.upgrade())
}

fn snapshot(root: &Path) -> io::Result<Initial> {
    fn walk(path: &Path, out: &mut Initial) -> io::Result<()> {
        let meta = match fs::symlink_metadata(path) {
            Ok(meta) => meta,
            Err(error) if error.kind() == io::ErrorKind::NotFound && out.is_empty() => {
                return Ok(());
            }
            Err(error) => return Err(error),
        };
        if meta.is_dir() {
            out.push((path.to_path_buf(), "dir", None));
            let mut children = fs::read_dir(path)?.collect::<io::Result<Vec<_>>>()?;
            children.sort_by_key(|entry| entry.file_name());
            for child in children {
                let path = child.path();
                if path
                    .components()
                    .any(|part| matches!(part, Component::Normal(name) if name.to_str().is_none()))
                {
                    return Err(io::Error::new(
                        io::ErrorKind::InvalidInput,
                        "durability trace path is not UTF-8",
                    ));
                }
                walk(&path, out)?;
            }
        } else if meta.is_file() {
            if out.is_empty() {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    "durability trace root must be a directory",
                ));
            }
            out.push((path.to_path_buf(), "file", Some(fs::read(path)?)));
        } else {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "durability trace supports regular files and directories",
            ));
        }
        Ok(())
    }
    let mut out = Vec::new();
    walk(root, &mut out)?;
    Ok(out)
}

pub(super) fn path(trace: &Recorder, path: &Path) -> u32 {
    trace.path(&key(path).expect("matched durability trace path"))
}

pub(super) fn exists(path: &Path) -> io::Result<bool> {
    match fs::symlink_metadata(path) {
        Ok(_) => Ok(true),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(false),
        Err(error) => Err(error),
    }
}

pub(super) fn bytes(path: &Path) -> io::Result<Vec<u8>> {
    match fs::read(path) {
        Ok(bytes) => Ok(bytes),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(Vec::new()),
        Err(error) => Err(error),
    }
}

pub(super) fn move_pairs(trace: &Recorder, from: &Path, to: &Path) -> io::Result<Vec<MovePair>> {
    let from = key(from)?;
    let to = key(to)?;
    let mut pairs = vec![MovePair {
        old: trace.path(&from),
        new: trace.path(&to),
    }];
    let meta = match fs::symlink_metadata(&from) {
        Ok(meta) => meta,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(pairs),
        Err(error) => return Err(error),
    };
    if !meta.is_dir() {
        return Ok(pairs);
    }
    fn walk(trace: &Recorder, from: &Path, to: &Path, pairs: &mut Vec<MovePair>) -> io::Result<()> {
        let mut children = fs::read_dir(from)?.collect::<io::Result<Vec<_>>>()?;
        children.sort_by_key(|entry| entry.file_name());
        for child in children {
            let name = child.file_name();
            if name.to_str().is_none() {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    "durability trace path is not UTF-8",
                ));
            }
            let old = from.join(&name);
            let new = to.join(&name);
            pairs.push(MovePair {
                old: trace.path(&old),
                new: trace.path(&new),
            });
            if child.file_type()?.is_dir() {
                walk(trace, &old, &new, pairs)?;
            }
        }
        Ok(())
    }
    walk(trace, &from, &to, &mut pairs)?;
    Ok(pairs)
}

pub(super) fn publish(path: &Path, contents: &[u8]) {
    let Some(trace) = find(&[path]) else { return };
    let path = path_id(&trace, path);
    trace.record(VfsDurabilityAction::PublishNew {
        path,
        value: super::super::model_trace::durability::contents(contents),
    });
}

pub(super) fn path_id(trace: &Recorder, full: &Path) -> u32 {
    path(trace, full)
}

#[cfg(test)]
mod tests;
