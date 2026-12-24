// Copyright (c) Michael Grier.

//! The store's migration boundary for Acadia's checksummed record logs.

use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use acadia::{RecordLog, RecordLogError, Vfs, VfsErrorKind};

#[derive(Clone, Copy)]
pub(crate) enum Legacy {
    Lines,
    DirectoryDebt,
}

pub(crate) fn open<'a>(
    vfs: &'a Arc<dyn Vfs>,
    path: &Path,
    name_synced: Arc<AtomicBool>,
    legacy: Legacy,
) -> Result<RecordLog<'a>, RecordLogError> {
    if !exists(vfs.as_ref(), path)? {
        name_synced.store(false, Ordering::Release);
        return Ok(RecordLog::attach_shared(vfs.as_ref(), path, name_synced));
    }
    match RecordLog::open_shared(vfs.as_ref(), path, Arc::clone(&name_synced)) {
        Ok(log) => Ok(log),
        Err(RecordLogError::LegacyFormat) => {
            migrate(vfs, path, Arc::clone(&name_synced), legacy)?;
            RecordLog::open_shared(vfs.as_ref(), path, name_synced)
        }
        Err(error) => Err(error),
    }
}

fn migrate(
    vfs: &Arc<dyn Vfs>,
    path: &Path,
    name_synced: Arc<AtomicBool>,
    legacy: Legacy,
) -> Result<(), RecordLogError> {
    let bytes = vfs.read(path)?;
    let records = match legacy {
        Legacy::Lines => bytes
            .split_inclusive(|byte| *byte == b'\n')
            .filter_map(|line| line.strip_suffix(b"\n"))
            .filter(|line| !line.is_empty())
            .map(<[u8]>::to_vec)
            .collect(),
        Legacy::DirectoryDebt => {
            let paths = bytes
                .split_inclusive(|byte| *byte == b'\n')
                .filter_map(|line| line.strip_suffix(b"\n"))
                .filter_map(|line| std::str::from_utf8(line).ok())
                .map(|line| line.replace('\\', "/"))
                .filter(|line| valid_relative(line))
                .collect::<Vec<_>>();
            if paths.is_empty() {
                Vec::new()
            } else {
                vec![serde_json::to_vec(&paths).expect("string paths are JSON encodable")]
            }
        }
    };
    let name = path
        .file_name()
        .expect("a record log names a file")
        .to_string_lossy();
    let temp = path.with_file_name(format!("{name}.record-log-migration"));
    vfs.write(&temp, b"")?;
    vfs.fsync(&temp)?;
    let log = RecordLog::open(vfs.as_ref(), &temp)?;
    for record in records {
        log.append(&record)?;
    }
    name_synced.store(false, Ordering::Release);
    vfs.rename(&temp, path)?;
    if let Some(parent) = path.parent() {
        vfs.fsync(parent)?;
    }
    Ok(())
}

pub(crate) fn valid_relative(path: &str) -> bool {
    !path.is_empty()
        && Path::new(path)
            .components()
            .all(|part| matches!(part, std::path::Component::Normal(_)))
}

pub(crate) fn exists(vfs: &dyn Vfs, path: &Path) -> Result<bool, acadia::VfsError> {
    match vfs.metadata(path) {
        Ok(_) => Ok(true),
        Err(error) if error.kind() == VfsErrorKind::NotFound => Ok(false),
        Err(error) => Err(error),
    }
}

pub(super) fn migrate_logs(vfs: &Arc<dyn Vfs>, root: &Path) -> Result<(), super::StoreError> {
    for (name, legacy) in [
        (crate::commit_log::LOG_NAME, Legacy::Lines),
        (super::DIR_SYNC_DEBT_NAME, Legacy::DirectoryDebt),
        (super::PUBLICATION_RECORD_NAME, Legacy::Lines),
    ] {
        let path = root.join(name);
        if !exists(vfs.as_ref(), &path)? {
            continue;
        }
        let legacy_format = RecordLog::is_legacy(vfs.as_ref(), &path)
            .map_err(|error| migration_error(name, root, RecordLogError::Vfs(error)))?;
        if legacy_format && let Err(error) = open(vfs, &path, Arc::default(), legacy) {
            return Err(migration_error(name, root, error));
        }
    }
    Ok(())
}

fn migration_error(name: &str, root: &Path, error: RecordLogError) -> super::StoreError {
    match name {
        crate::commit_log::LOG_NAME => {
            super::StoreError::CommitLog(crate::commit_log::record_error(error))
        }
        super::PUBLICATION_RECORD_NAME => match error {
            RecordLogError::Vfs(error) => super::StoreError::Vfs(error),
            error => super::StoreError::MalformedPublicationRecord {
                root: root.to_path_buf(),
                detail: error.to_string(),
            },
        },
        _ => error.into(),
    }
}
