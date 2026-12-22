// Copyright (c) Michael Grier.

use super::{MemFs, Node, Path, VfsErrorKind, VfsResult, err, node_at, split_path};

pub(super) fn copy(fs: &MemFs, from: &Path, to: &Path) -> VfsResult<u64> {
    if let (Ok(from_parts), Ok(to_parts)) =
        (split_path(from, "copy_file"), split_path(to, "copy_file"))
    {
        let guard = fs.tree();
        if let (Ok(Node::File(source)), Ok(Node::File(target))) = (
            node_at(&guard.live, &from_parts, "copy_file", from),
            node_at(&guard.live, &to_parts, "copy_file", to),
        ) && source == target
        {
            return Err(err(
                VfsErrorKind::InvalidInput,
                "copy_file",
                to,
                "source and destination name the same file",
            ));
        }
    }
    #[cfg(feature = "model-trace")]
    return super::durability_trace::copy(fs, from, to);
    #[cfg(not(feature = "model-trace"))]
    crate::copy_in_chunks(fs, from, to)
}
