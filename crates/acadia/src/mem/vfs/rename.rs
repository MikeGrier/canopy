// Copyright (c) Michael Grier.
// Split from vfs.rs at 07d8b87.

#[cfg(feature = "model-trace")]
use super::super::durability_trace as dt;
use super::super::*;

impl MemFs {
    pub(super) fn rename_path(&self, from: &Path, to: &Path) -> VfsResult<()> {
        let _process = self.holds("rename", from)?;
        let from_parts = split_path(from, "rename", self.mode)?;
        let to_parts = split_path(to, "rename", self.mode)?;
        if from_parts == to_parts {
            let (Some(from_name), Some(to_name)) = (from_parts.last(), to_parts.last()) else {
                return Err(err(
                    VfsErrorKind::InvalidInput,
                    "rename",
                    from,
                    "empty path",
                ));
            };
            let mut guard = self.tree();
            let dir = dir_of_mut(
                &mut guard.live,
                &from_parts[..from_parts.len() - 1],
                "rename",
                from,
            )?;
            let (stored, _) = dir
                .get_key_value(from_name)
                .ok_or_else(|| err(VfsErrorKind::NotFound, "rename", from, "no such path"))?;
            if stored.spelling() != to_name.spelling() {
                set_spelling(dir, to_name);
                mark(&mut guard.dirty, &to_parts[..to_parts.len() - 1], to_name);
                #[cfg(feature = "model-trace")]
                dt::rename_in_place(&guard.durability, &to_parts);
            }
            return Ok(());
        }
        // Reject renaming a directory into its own subtree.
        if from_parts.len() < to_parts.len() && to_parts.starts_with(&from_parts) {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "rename",
                to,
                "cannot rename a directory into its own subtree",
            ));
        }
        let Some((from_name, from_parents)) = from_parts.split_last() else {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "rename",
                from,
                "empty path",
            ));
        };
        let Some((to_name, to_parents)) = to_parts.split_last() else {
            return Err(err(VfsErrorKind::InvalidInput, "rename", to, "empty path"));
        };
        let mut guard = self.tree();
        #[cfg(feature = "model-trace")]
        let trace = guard.durability.clone();
        let Inner {
            live,
            durable,
            live_data,
            durable_data,
            carried,
            carried_unnamed,
            replaced,
            unnamed,
            refs,
            live_refs,
            dirty,
            pending,
            ..
        } = &mut *guard;
        let mut refs = Refs {
            counts: refs,
            durable_data,
        };
        let (src_kind, src_file) = {
            let sdir = dir_of(live, from_parents, "rename", from)?;
            match sdir.get(from_name) {
                None => return Err(err(VfsErrorKind::NotFound, "rename", from, "no such path")),
                Some(Node::File(id)) => (Kind::File, Some(*id)),
                Some(Node::Dir(_)) => (Kind::Dir, None),
            }
        };
        let dst_info = {
            let ddir = dir_of(live, to_parents, "rename", to)?;
            if let (Some(Node::File(id)), Some(source)) = (ddir.get(to_name), src_file)
                && *id == source
            {
                // Two names of one file, which a crash can leave: renaming one over the other
                // changes nothing, as POSIX `rename` does.
                return Ok(());
            }
            ddir.get(to_name).map(|n| match n {
                Node::File(_) => (Kind::File, true),
                Node::Dir(m) => (Kind::Dir, m.is_empty()),
            })
        };
        match (src_kind, dst_info) {
            (_, None) => {}
            (Kind::File, Some((Kind::File, _))) => {}
            (Kind::File, Some((Kind::Dir, _))) => {
                return Err(err(
                    VfsErrorKind::IsADirectory,
                    "rename",
                    to,
                    "destination is a directory",
                ));
            }
            (Kind::Dir, Some((Kind::File, _))) => {
                return Err(err(
                    VfsErrorKind::NotADirectory,
                    "rename",
                    to,
                    "destination is not a directory",
                ));
            }
            (Kind::Dir, Some((Kind::Dir, empty))) => {
                if !empty {
                    return Err(err(
                        VfsErrorKind::DirectoryNotEmpty,
                        "rename",
                        to,
                        "destination directory is not empty",
                    ));
                }
            }
        }
        #[cfg(feature = "model-trace")]
        let movement = dir_of(live, from_parents, "rename", from)?
            .get(from_name)
            .and_then(|node| dt::move_pairs(&trace, &from_parts, &to_parts, node));
        let node = {
            let sdir = dir_of_mut(live, from_parents, "rename", from)?;
            sdir.remove(from_name)
        };
        let Some(node) = node else {
            return Err(err(VfsErrorKind::NotFound, "rename", from, "no such path"));
        };
        let ddir = dir_of_mut(live, to_parents, "rename", to)?;
        // Only a file can be displaced: a directory destination was checked empty.
        if let Some(Node::File(displaced)) = ddir.insert(to_name.clone(), node) {
            unlink_live(live_refs, live_data, pending, displaced);
            refs.release(displaced);
        }
        mark(dirty, from_parents, from_name);
        mark(dirty, to_parents, to_name);
        if src_kind == Kind::Dir {
            // Both paths are replaced below, so the next sync naming either starts it, and
            // everything beneath it, from empty and reconciles every entry: the records under
            // either path describe nothing any more.
            dirty.remove(&to_parts);
            if let Ok(moved) = node_at(live, &to_parts, "rename", to) {
                let mut stale = Vec::new();
                for_each_dir(&mut from_parts.clone(), moved, &mut |old| {
                    stale.push(old.to_vec())
                });
                for old in stale {
                    dirty.remove(&old);
                }
            }
        }
        if src_kind == Kind::Dir {
            // What the directory carries is captured now, so syncing its old parent first --
            // which drops the old name from the durable tree -- cannot lose it.
            // The durable tree holds this directory's contents at its path only if nothing at
            // or above that path has been replaced since.
            let durable_is_ours =
                !(1..=from_parts.len()).any(|depth| replaced.contains(&from_parts[..depth]));
            // The unnamed marks beneath the directory travel with its snapshot. Those beneath its
            // old path stay too, for whatever the durable tree still holds there.
            let durable_holds_a_file = matches!(
                node_at(durable, &from_parts, "rename", from),
                Ok(Node::File(_))
            );
            let snapshot = match carried.remove(&from_parts) {
                Some(node) => {
                    let mut marks = carried_unnamed.remove(&from_parts).unwrap_or_default();
                    // Beneath a durable file, the marks there are this snapshot's own.
                    if durable_holds_a_file {
                        marks.extend(marks_beneath(unnamed, &from_parts));
                    }
                    Some((node, marks))
                }
                None => {
                    extract_carried(carried, carried_unnamed, replaced, &from_parts).or_else(|| {
                        durable_is_ours
                            .then(|| node_at(durable, &from_parts, "rename", from).ok())
                            .flatten()
                            .filter(|node| matches!(node, Node::Dir(_)))
                            .cloned()
                            .inspect(|copy| refs.retain_node(copy))
                            .map(|copy| (copy, marks_beneath(unnamed, &from_parts)))
                    })
                }
            };
            // The destination's own history goes with it: an empty directory renamed over
            // carries nothing, and must not inherit a snapshot the replaced one was carrying.
            for key in carried.keys().cloned().collect::<Vec<_>>() {
                if key.starts_with(&to_parts)
                    && let Some(old) = carried.remove(&key)
                {
                    refs.release_node(&old);
                }
            }
            carried_unnamed.retain(|key, _| !key.starts_with(&to_parts));
            replaced.retain(|key| key.len() == to_parts.len() || !key.starts_with(&to_parts));
            for map_keys in [
                carried.keys().cloned().collect::<Vec<_>>(),
                replaced.iter().cloned().collect::<Vec<_>>(),
            ] {
                for key in map_keys {
                    if !key.starts_with(&from_parts) || key == from_parts {
                        continue;
                    }
                    let mut rekeyed = to_parts.clone();
                    rekeyed.extend_from_slice(&key[from_parts.len()..]);
                    if let Some(subtree) = carried.remove(&key) {
                        carried.insert(rekeyed.clone(), subtree);
                    }
                    if let Some(marks) = carried_unnamed.remove(&key) {
                        carried_unnamed.insert(rekeyed.clone(), marks);
                    }
                    if replaced.remove(&key) {
                        replaced.insert(rekeyed);
                    }
                }
            }
            // Whatever is at either path from now on is not what the durable tree holds there.
            replaced.insert(from_parts.clone());
            replaced.insert(to_parts.clone());
            if let Some((snapshot, marks)) = snapshot {
                if !marks.is_empty() {
                    carried_unnamed.insert(to_parts.clone(), marks);
                }
                if let Some(old) = carried.insert(to_parts, snapshot) {
                    refs.release_node(&old);
                }
            }
        }
        #[cfg(feature = "model-trace")]
        dt::rename(&trace, movement, src_file);
        Ok(())
    }
}
