// Copyright (c) Michael Grier.
// Split from mem.rs at 2367be3.

#[cfg(feature = "model-trace")]
use super::durability_trace as dt;
use super::locks::LockWait;
use super::*;

mod rename;

impl Vfs for MemFs {
    fn check_process(&self, op: &'static str, path: &Path) -> VfsResult<()> {
        validate_path_components(path, op)?;
        let table = self.table();
        table.running(self.process.load(Ordering::Acquire), op, path)
    }

    fn commit_process(
        &self,
        op: &'static str,
        path: &Path,
        commit: &mut dyn FnMut(),
    ) -> VfsResult<()> {
        validate_path_components(path, op)?;
        let table = self.table();
        table.running(self.process.load(Ordering::Acquire), op, path)?;
        #[cfg(test)]
        self.run_after_check();
        commit();
        Ok(())
    }

    fn read(&self, path: &Path) -> VfsResult<Vec<u8>> {
        self.check_process("read", path)?;
        let parts = split_path(path, "read")?;
        let holds = self.holds("read", path)?;
        let guard = self.tree();
        match node_at(&guard.live, &parts, "read", path)? {
            Node::File(id) => {
                let bytes = guard
                    .live_data
                    .get(id)
                    .map(Vec::as_slice)
                    .unwrap_or_default();
                holds.check(*id, Access::Read, 0, bytes.len() as u64, "read", path)?;
                Ok(bytes.to_vec())
            }
            Node::Dir(_) => Err(err(
                VfsErrorKind::IsADirectory,
                "read",
                path,
                "is a directory",
            )),
        }
    }

    fn read_at(&self, path: &Path, offset: u64, len: usize) -> VfsResult<Vec<u8>> {
        self.check_process("read_at", path)?;
        let parts = split_path(path, "read_at")?;
        let holds = self.holds("read_at", path)?;
        let guard = self.tree();
        match node_at(&guard.live, &parts, "read_at", path)? {
            Node::File(id) => {
                let bytes = guard
                    .live_data
                    .get(id)
                    .map(Vec::as_slice)
                    .unwrap_or_default();
                // An offset past what a `usize` holds is past the end of any file memory holds.
                let start = usize::try_from(offset)
                    .unwrap_or(usize::MAX)
                    .min(bytes.len());
                let end = start.saturating_add(len).min(bytes.len());
                holds.check(*id, Access::Read, start as u64, end as u64, "read_at", path)?;
                Ok(bytes[start..end].to_vec())
            }
            Node::Dir(_) => Err(err(
                VfsErrorKind::IsADirectory,
                "read_at",
                path,
                "is a directory",
            )),
        }
    }

    fn write(&self, path: &Path, contents: &[u8]) -> VfsResult<()> {
        self.check_process("write", path)?;
        let parts = split_path(path, "write")?;
        let Some((name, parents)) = parts.split_last() else {
            return Err(err(VfsErrorKind::InvalidInput, "write", path, "empty path"));
        };
        let holds = self.holds("write", path)?;
        let mut guard = self.tree();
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
        let dir = dir_of_mut(live, parents, "write", path)?;
        match dir.get(name) {
            Some(Node::Dir(_)) => Err(err(
                VfsErrorKind::IsADirectory,
                "write",
                path,
                "is a directory",
            )),
            Some(Node::File(id)) => {
                let id = *id;
                let old_len = live_data.get(&id).map_or(0, Vec::len);
                let touched = old_len.max(contents.len()) as u64;
                holds.check(id, Access::Write, 0, touched, "write", path)?;
                pending.insert(id, super::crash::Pending::Whole);
                live_data.insert(id, contents.to_vec());
                #[cfg(feature = "model-trace")]
                dt::write(&trace, &parts, id, contents, false);
                Ok(())
            }
            None => {
                let id = next_id(next_inode, "write", path)?;
                pending.insert(id, super::crash::Pending::Whole);
                live_data.insert(id, contents.to_vec());
                dir.insert(name.clone(), Node::File(id));
                *refs.entry(id).or_default() += 1;
                *live_refs.entry(id).or_default() += 1;
                mark(dirty, parents, name);
                #[cfg(feature = "model-trace")]
                dt::write(&trace, &parts, id, contents, true);
                Ok(())
            }
        }
    }

    fn append(&self, path: &Path, contents: &[u8]) -> VfsResult<()> {
        self.check_process("append", path)?;
        let parts = split_path(path, "append")?;
        let Some((name, parents)) = parts.split_last() else {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "append",
                path,
                "empty path",
            ));
        };
        let holds = self.holds("append", path)?;
        let mut guard = self.tree();
        #[cfg(feature = "model-trace")]
        let trace = guard.durability.clone();
        let Inner {
            live,
            live_data,
            durable_data,
            refs,
            live_refs,
            next_inode,
            dirty,
            pending,
            ..
        } = &mut *guard;
        let dir = dir_of_mut(live, parents, "append", path)?;
        match dir.get(name) {
            Some(Node::Dir(_)) => Err(err(
                VfsErrorKind::IsADirectory,
                "append",
                path,
                "is a directory",
            )),
            Some(Node::File(id)) => {
                let id = *id;
                let bytes = live_data.entry(id).or_default();
                let old_len = bytes.len() as u64;
                let new_len = old_len + contents.len() as u64;
                holds.check(id, Access::Write, old_len, new_len, "append", path)?;
                pending.entry(id).or_insert_with(|| {
                    super::crash::Pending::Append(
                        durable_data.get(&id).cloned().unwrap_or_default(),
                    )
                });
                bytes.extend_from_slice(contents);
                #[cfg(feature = "model-trace")]
                dt::append(&trace, &parts, id, contents, bytes);
                Ok(())
            }
            None => {
                let id = next_id(next_inode, "append", path)?;
                pending.insert(id, super::crash::Pending::Append(Vec::new()));
                live_data.insert(id, contents.to_vec());
                dir.insert(name.clone(), Node::File(id));
                *refs.entry(id).or_default() += 1;
                *live_refs.entry(id).or_default() += 1;
                mark(dirty, parents, name);
                #[cfg(feature = "model-trace")]
                dt::append(&trace, &parts, id, contents, contents);
                Ok(())
            }
        }
    }

    fn truncate(&self, path: &Path, len: u64) -> VfsResult<()> {
        self.check_process("truncate", path)?;
        let new_len = usize::try_from(len).map_err(|_| {
            err(
                VfsErrorKind::InvalidInput,
                "truncate",
                path,
                "length too large",
            )
        })?;
        let parts = split_path(path, "truncate")?;
        let Some((name, parents)) = parts.split_last() else {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "truncate",
                path,
                "empty path",
            ));
        };
        let holds = self.holds("truncate", path)?;
        let mut guard = self.tree();
        #[cfg(feature = "model-trace")]
        let trace = guard.durability.clone();
        let Inner {
            live,
            live_data,
            pending,
            ..
        } = &mut *guard;
        let dir = dir_of_mut(live, parents, "truncate", path)?;
        match dir.get(name) {
            Some(Node::Dir(_)) => Err(err(
                VfsErrorKind::IsADirectory,
                "truncate",
                path,
                "is a directory",
            )),
            Some(Node::File(id)) => {
                let id = *id;
                pending.insert(id, super::crash::Pending::Whole);
                let bytes = live_data.entry(id).or_default();
                let (low, high) = (bytes.len().min(new_len), bytes.len().max(new_len));
                holds.check(id, Access::Write, low as u64, high as u64, "truncate", path)?;
                bytes
                    .try_reserve(new_len.saturating_sub(bytes.len()))
                    .map_err(|_| {
                        err(
                            VfsErrorKind::InvalidInput,
                            "truncate",
                            path,
                            "length too large",
                        )
                    })?;
                bytes.resize(new_len, 0);
                #[cfg(feature = "model-trace")]
                dt::truncate(&trace, &parts, id, len, bytes);
                Ok(())
            }
            None => Err(err(
                VfsErrorKind::NotFound,
                "truncate",
                path,
                "no such file",
            )),
        }
    }

    fn fsync(&self, path: &Path) -> VfsResult<()> {
        let _process = self.holds("fsync", path)?;
        self.sync_path(path)
    }

    fn rename(&self, from: &Path, to: &Path) -> VfsResult<()> {
        self.rename_path(from, to)
    }

    fn remove_file(&self, path: &Path) -> VfsResult<()> {
        let _process = self.holds("remove_file", path)?;
        let parts = split_path(path, "remove_file")?;
        let Some((name, parents)) = parts.split_last() else {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "remove_file",
                path,
                "empty path",
            ));
        };
        let mut guard = self.tree();
        #[cfg(feature = "model-trace")]
        let trace = guard.durability.clone();
        let Inner {
            live,
            live_data,
            durable_data,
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
        let dir = dir_of_mut(live, parents, "remove_file", path)?;
        match dir.get(name) {
            None => Err(err(
                VfsErrorKind::NotFound,
                "remove_file",
                path,
                "no such file",
            )),
            Some(Node::Dir(_)) => Err(err(
                VfsErrorKind::IsADirectory,
                "remove_file",
                path,
                "is a directory",
            )),
            Some(Node::File(_)) => {
                if let Some(Node::File(id)) = dir.remove(name) {
                    unlink_live(live_refs, live_data, pending, id);
                    refs.release(id);
                }
                mark(dirty, parents, name);
                #[cfg(feature = "model-trace")]
                dt::remove_file(&trace, &parts);
                Ok(())
            }
        }
    }

    fn create_dir(&self, path: &Path) -> VfsResult<()> {
        let _process = self.holds("create_dir", path)?;
        let parts = split_path(path, "create_dir")?;
        let Some((name, parents)) = parts.split_last() else {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "create_dir",
                path,
                "empty path",
            ));
        };
        let mut guard = self.tree();
        #[cfg(feature = "model-trace")]
        let trace = guard.durability.clone();
        let Inner { live, dirty, .. } = &mut *guard;
        let dir = dir_of_mut(live, parents, "create_dir", path)?;
        if dir.contains_key(name) {
            return Err(err(
                VfsErrorKind::AlreadyExists,
                "create_dir",
                path,
                "already exists",
            ));
        }
        dir.insert(name.clone(), Node::Dir(BTreeMap::new()));
        mark(dirty, parents, name);
        #[cfg(feature = "model-trace")]
        dt::create_dir(&trace, &parts);
        Ok(())
    }

    fn create_dir_all(&self, path: &Path) -> VfsResult<()> {
        let _process = self.holds("create_dir_all", path)?;
        let parts = split_path(path, "create_dir_all")?;
        let mut guard = self.tree();
        #[cfg(feature = "model-trace")]
        let trace = guard.durability.clone();
        #[cfg(feature = "model-trace")]
        let mut created = Vec::new();
        let Inner { live, dirty, .. } = &mut *guard;
        // Every level this creates is a new entry in its parent.
        let mut cur = Some(&*live);
        for depth in 1..=parts.len() {
            cur = match cur.and_then(|dir| dir.get(&parts[depth - 1])) {
                Some(Node::Dir(next)) => Some(next),
                Some(Node::File(_)) => break,
                None => {
                    mark(dirty, &parts[..depth - 1], &parts[depth - 1]);
                    #[cfg(feature = "model-trace")]
                    created.push(parts[..depth].to_vec());
                    None
                }
            };
        }
        ensure_dir(live, &parts, "create_dir_all", path)?;
        #[cfg(feature = "model-trace")]
        for parts in created {
            dt::create_dir(&trace, &parts);
        }
        Ok(())
    }

    fn remove_dir(&self, path: &Path) -> VfsResult<()> {
        let _process = self.holds("remove_dir", path)?;
        let parts = split_path(path, "remove_dir")?;
        let Some((name, parents)) = parts.split_last() else {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "remove_dir",
                path,
                "empty path",
            ));
        };
        let mut guard = self.tree();
        #[cfg(feature = "model-trace")]
        let trace = guard.durability.clone();
        let Inner {
            live,
            durable_data,
            carried,
            carried_unnamed,
            replaced,
            refs,
            dirty,
            ..
        } = &mut *guard;
        let mut refs = Refs {
            counts: refs,
            durable_data,
        };
        let dir = dir_of_mut(live, parents, "remove_dir", path)?;
        match dir.get(name) {
            None => Err(err(
                VfsErrorKind::NotFound,
                "remove_dir",
                path,
                "no such directory",
            )),
            Some(Node::File(_)) => Err(err(
                VfsErrorKind::NotADirectory,
                "remove_dir",
                path,
                "not a directory",
            )),
            Some(Node::Dir(children)) => {
                if children.is_empty() {
                    dir.remove(name);
                    drop_carried_under(carried, carried_unnamed, &mut refs, &parts);
                    mark(dirty, parents, name);
                    dirty.remove(&parts);
                    replaced.insert(parts.clone());
                    #[cfg(feature = "model-trace")]
                    dt::remove_dir(&trace, &parts);
                    Ok(())
                } else {
                    Err(err(
                        VfsErrorKind::DirectoryNotEmpty,
                        "remove_dir",
                        path,
                        "directory not empty",
                    ))
                }
            }
        }
    }

    fn remove_dir_all(&self, path: &Path) -> VfsResult<()> {
        let _process = self.holds("remove_dir_all", path)?;
        let parts = split_path(path, "remove_dir_all")?;
        let Some((name, parents)) = parts.split_last() else {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "remove_dir_all",
                path,
                "empty path",
            ));
        };
        let mut guard = self.tree();
        #[cfg(feature = "model-trace")]
        let trace = guard.durability.clone();
        let Inner {
            live,
            live_data,
            durable_data,
            carried,
            carried_unnamed,
            replaced,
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
        let dir = dir_of_mut(live, parents, "remove_dir_all", path)?;
        match dir.get(name) {
            None => {
                return Err(err(
                    VfsErrorKind::NotFound,
                    "remove_dir_all",
                    path,
                    "no such directory",
                ));
            }
            Some(Node::File(_)) => {
                return Err(err(
                    VfsErrorKind::NotADirectory,
                    "remove_dir_all",
                    path,
                    "not a directory",
                ));
            }
            Some(Node::Dir(_)) => {}
        }
        #[cfg(feature = "model-trace")]
        let removed = dir
            .get(name)
            .map(|node| dt::subtree(&trace, &parts, node))
            .unwrap_or_default();
        if let Some(Node::Dir(sub)) = dir.remove(name) {
            let mut ids = Vec::new();
            collect_ids(&sub, &mut ids);
            for id in ids {
                unlink_live(live_refs, live_data, pending, id);
                refs.release(id);
            }
            // Records for directories that no longer exist only cost memory.
            for_each_dir(&mut parts.clone(), &Node::Dir(sub), &mut |dir_parts| {
                dirty.remove(dir_parts);
            });
        }
        mark(dirty, parents, name);
        drop_carried_under(carried, carried_unnamed, &mut refs, &parts);
        #[cfg(feature = "model-trace")]
        dt::remove_tree(&trace, &parts, removed);
        replaced.insert(parts);
        Ok(())
    }

    fn read_dir(&self, path: &Path) -> VfsResult<Vec<DirEntry>> {
        let _process = self.holds("read_dir", path)?;
        let parts = split_path(path, "read_dir")?;
        let guard = self.tree();
        match node_at(&guard.live, &parts, "read_dir", path)? {
            Node::Dir(children) => children
                .iter()
                .map(|(k, n)| {
                    let file_name = k.to_str().ok_or_else(|| {
                        err(
                            VfsErrorKind::InvalidInput,
                            "read_dir",
                            path,
                            "a directory entry is not valid UTF-8",
                        )
                    })?;
                    Ok(DirEntry {
                        file_name: file_name.to_owned(),
                        file_type: match n {
                            Node::File(_) => FileType::File,
                            Node::Dir(_) => FileType::Dir,
                        },
                    })
                })
                .collect(),
            Node::File(_) => Err(err(
                VfsErrorKind::NotADirectory,
                "read_dir",
                path,
                "not a directory",
            )),
        }
    }

    fn metadata(&self, path: &Path) -> VfsResult<Metadata> {
        let _process = self.holds("metadata", path)?;
        let parts = split_path(path, "metadata")?;
        let guard = self.tree();
        let node = node_at(&guard.live, &parts, "metadata", path);
        match node? {
            Node::File(id) => Ok(Metadata {
                file_type: FileType::File,
                len: guard.live_data.get(id).map_or(0, |v| v.len() as u64),
            }),
            Node::Dir(_) => Ok(Metadata {
                file_type: FileType::Dir,
                len: 0,
            }),
        }
    }

    fn copy_file(&self, from: &Path, to: &Path) -> VfsResult<u64> {
        super::copy::copy(self, from, to)
    }

    // An exclusive hold on the whole file: it excludes every other lock on the path, which on
    // Windows its share mode does too, and nothing a reader of the contract may rely on.
    fn lock_exclusive(&self, path: &Path) -> VfsResult<Box<dyn VfsLock>> {
        self.take_lock(
            path,
            "lock_exclusive",
            LockMode::Exclusive,
            LockSpan::File,
            LockWait::Never,
            true,
        )
    }

    fn try_lock(&self, path: &Path, mode: LockMode, span: LockSpan) -> VfsResult<Box<dyn VfsLock>> {
        self.take_lock(path, "try_lock", mode, span, LockWait::Never, true)
    }

    fn lock(&self, path: &Path, mode: LockMode, span: LockSpan) -> VfsResult<Box<dyn VfsLock>> {
        self.take_lock(path, "lock", mode, span, LockWait::Wait, true)
    }

    fn lock_until(
        &self,
        path: &Path,
        mode: LockMode,
        span: LockSpan,
        deadline: std::time::Instant,
    ) -> VfsResult<Box<dyn VfsLock>> {
        self.take_lock(
            path,
            "lock_until",
            mode,
            span,
            LockWait::Until(deadline),
            true,
        )
    }

    fn lock_existing(
        &self,
        path: &Path,
        mode: LockMode,
        span: LockSpan,
    ) -> VfsResult<Box<dyn VfsLock>> {
        self.take_lock(path, "lock_existing", mode, span, LockWait::Wait, false)
    }

    fn publish_new(&self, path: &Path, contents: &[u8]) -> VfsResult<()> {
        let _process = self.holds("publish_new", path)?;
        let parts = split_path(path, "publish_new")?;
        let Some((name, parents)) = parts.split_last() else {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "publish_new",
                path,
                "empty path",
            ));
        };
        let mut guard = self.tree();
        #[cfg(feature = "model-trace")]
        let trace = guard.durability.clone();
        let Inner {
            live,
            live_data,
            durable_data,
            refs,
            live_refs,
            next_inode,
            dirty,
            ..
        } = &mut *guard;
        let dir = dir_of_mut(live, parents, "publish_new", path)?;
        if dir.contains_key(name) {
            return Err(err(
                VfsErrorKind::AlreadyExists,
                "publish_new",
                path,
                "already exists",
            ));
        }
        // Staged, synced and linked into place in one step: the bytes are durable and the name
        // is not, which is the state `OsFs` reaches before its staging sibling is removed.
        let id = next_id(next_inode, "publish_new", path)?;
        live_data.insert(id, contents.to_vec());
        durable_data.insert(id, contents.to_vec());
        dir.insert(name.clone(), Node::File(id));
        *refs.entry(id).or_default() += 1;
        *live_refs.entry(id).or_default() += 1;
        mark(dirty, parents, name);
        #[cfg(feature = "model-trace")]
        dt::publish(&trace, &parts, id, contents);
        Ok(())
    }

    fn boot_identity(&self) -> VfsResult<Vec<u8>> {
        let _process = self.holds("boot_identity", Path::new(""))?;
        Ok(self.tree().boots.to_le_bytes().to_vec())
    }
}
