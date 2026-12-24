// Copyright (c) Michael Grier.

use super::locks::Access;
use super::{
    Inner, MemFs, Node, Path, VfsErrorKind, VfsResult, dir_of, dir_of_mut, err, mark, next_id,
    node_at, split_path,
};

pub(super) fn copy(fs: &MemFs, from: &Path, to: &Path) -> VfsResult<u64> {
    let from_parts = split_path(from, "copy_file")?;
    let holds = fs.holds("copy_file", from)?;
    let mut guard = fs.tree();
    let source = match node_at(&guard.live, &from_parts, "copy_file", from)? {
        Node::File(id) => *id,
        Node::Dir(_) => {
            return Err(err(
                VfsErrorKind::IsADirectory,
                "copy_file",
                from,
                "is a directory",
            ));
        }
    };
    let bytes = guard
        .live_data
        .get(&source)
        .map(Vec::as_slice)
        .unwrap_or_default();
    let len = bytes.len() as u64;
    holds.check(source, Access::Read, 0, len, "copy_file", from)?;

    let to_parts = split_path(to, "copy_file")?;
    let (name, parents) = to_parts.split_last().expect("split_path names an entry");
    let target = dir_of(&guard.live, parents, "copy_file", to)?.get(name);
    let target = match target {
        Some(Node::File(id)) if *id == source => {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "copy_file",
                to,
                "source and destination name the same file",
            ));
        }
        Some(Node::File(id)) => Some(*id),
        Some(Node::Dir(_)) => {
            return Err(err(
                VfsErrorKind::IsADirectory,
                "copy_file",
                to,
                "is a directory",
            ));
        }
        None => None,
    };
    if let Some(id) = target {
        let old_len = guard.live_data.get(&id).map_or(0, Vec::len) as u64;
        holds.check(id, Access::Write, 0, old_len.max(len), "copy_file", to)?;
    }

    // The copy and its event are one tree transition. No reader or competing writer can
    // observe a prefix or change the destination between the copy and its recording.
    let data = bytes.to_vec();
    #[cfg(feature = "model-trace")]
    let trace = guard.durability.clone();
    let Inner {
        live,
        live_data,
        refs,
        live_refs,
        next_inode,
        dirty,
        pending,
        ..
    } = &mut *guard;
    let id = if let Some(id) = target {
        id
    } else {
        let id = next_id(next_inode, "copy_file", to)?;
        let dir = dir_of_mut(live, parents, "copy_file", to)?;
        dir.insert(name.clone(), Node::File(id));
        *refs.entry(id).or_default() += 1;
        *live_refs.entry(id).or_default() += 1;
        mark(dirty, parents, name);
        id
    };
    pending.insert(id, super::crash::Pending::Whole);
    let bytes = live_data.entry(id).or_default();
    *bytes = data;
    #[cfg(feature = "model-trace")]
    super::durability_trace::copy(&trace, &from_parts, &to_parts, id, bytes);
    Ok(len)
}
