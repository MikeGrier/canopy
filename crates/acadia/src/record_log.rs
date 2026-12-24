// Copyright (c) Michael Grier.

//! A checksummed UTF-8 record log above [`Vfs`].
//!
//! Each line is eight lowercase CRC-32C hex digits, a space, the UTF-8 payload and `\n`.
//! The checksum detects damage; it is not authentication. A failing final line is torn, while
//! a failing line with a complete line after it is corruption and is never skipped.

use std::fmt;
use std::path::{Component, Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use crate::{Vfs, VfsError, VfsErrorKind, VfsResult};

pub(crate) mod format;

#[cfg(test)]
mod tests;

/// A record log failure. Filesystem errors retain their original path and operation.
#[derive(Debug)]
pub enum RecordLogError {
    /// The filesystem operation failed.
    Vfs(VfsError),
    /// The payload is not UTF-8 or contains a newline.
    InvalidPayload(&'static str),
    /// The first line predates checksum framing.
    LegacyFormat,
    /// A failing line has a complete line after it; no records are skipped.
    Corrupt {
        /// The byte offset of the failing line.
        offset: u64,
    },
}

impl fmt::Display for RecordLogError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Vfs(error) => error.fmt(f),
            Self::InvalidPayload(reason) => write!(f, "invalid record payload: {reason}"),
            Self::LegacyFormat => f.write_str("record log predates checksum framing"),
            Self::Corrupt { offset } => write!(f, "corrupt record log at byte {offset}"),
        }
    }
}

impl std::error::Error for RecordLogError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Vfs(error) => Some(error),
            _ => None,
        }
    }
}

impl From<VfsError> for RecordLogError {
    fn from(error: VfsError) -> Self {
        Self::Vfs(error)
    }
}

/// A UTF-8 record log: one checksummed line per append, with explicit durability.
///
/// Payloads may be empty but must be valid UTF-8 and cannot contain `\n`. An append is durable
/// when it returns `Ok`; a failed append may leave any prefix, and a later append or open repairs
/// a torn tail before writing. The log is not a writer lock: callers that share a path must
/// serialize their operations.
pub struct RecordLog<'fs> {
    fs: &'fs dyn Vfs,
    path: PathBuf,
    name_synced: Arc<AtomicBool>,
    #[cfg(feature = "model-trace")]
    trace: crate::model_trace::RecordLogTrace,
}

impl fmt::Debug for RecordLog<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("RecordLog")
            .field("path", &self.path)
            .finish_non_exhaustive()
    }
}

impl<'fs> RecordLog<'fs> {
    /// Whether an existing file starts in the pre-checksum format. Missing and empty files are
    /// not legacy. This is a read-only probe; it does not create, cut or sync anything.
    pub fn is_legacy(fs: &dyn Vfs, path: &Path) -> VfsResult<bool> {
        match fs.read(path) {
            Ok(bytes) => Ok(format::parse(&bytes).status == format::Status::Legacy),
            Err(error) if error.kind() == VfsErrorKind::NotFound => Ok(false),
            Err(error) => Err(error),
        }
    }

    /// Opens `path`, creating and durably naming it if absent. A torn final line is cut and
    /// synced; a pre-checksum log or a failing non-final line is reported, never skipped.
    pub fn open(fs: &'fs dyn Vfs, path: impl AsRef<Path>) -> Result<Self, RecordLogError> {
        Self::open_inner(
            fs,
            path.as_ref(),
            Arc::default(),
            #[cfg(feature = "model-trace")]
            crate::model_trace::RecordLogTrace::new(),
        )
    }

    /// Opens a log while sharing whether its name is durable across handles to the same path.
    /// A missing file resets that state; failed parent syncs remain retryable.
    pub fn open_shared(
        fs: &'fs dyn Vfs,
        path: impl AsRef<Path>,
        name_synced: Arc<AtomicBool>,
    ) -> Result<Self, RecordLogError> {
        Self::open_inner(
            fs,
            path.as_ref(),
            name_synced,
            #[cfg(feature = "model-trace")]
            crate::model_trace::RecordLogTrace::new(),
        )
    }

    /// Attaches to a path without creating it. The first append creates and durably names it;
    /// reads of an absent path are empty. The shared flag is reset if a subsequent open sees it
    /// absent.
    pub fn attach_shared(
        fs: &'fs dyn Vfs,
        path: impl AsRef<Path>,
        name_synced: Arc<AtomicBool>,
    ) -> Self {
        Self {
            fs,
            path: path.as_ref().to_path_buf(),
            name_synced,
            #[cfg(feature = "model-trace")]
            trace: crate::model_trace::RecordLogTrace::new(),
        }
    }

    /// Opens a log under an existing recorder, so recovery after a restart continues its trace.
    #[cfg(feature = "model-trace")]
    pub fn open_with_trace(
        fs: &'fs dyn Vfs,
        path: impl AsRef<Path>,
        trace: crate::model_trace::RecordLogTrace,
    ) -> Result<Self, RecordLogError> {
        Self::open_inner(fs, path.as_ref(), Arc::default(), trace)
    }

    fn open_inner(
        fs: &'fs dyn Vfs,
        path: &Path,
        name_synced: Arc<AtomicBool>,
        #[cfg(feature = "model-trace")] trace: crate::model_trace::RecordLogTrace,
    ) -> Result<Self, RecordLogError> {
        let path = path.to_path_buf();
        fs.check_process("record_log_open", &path)?;
        if path.file_name().is_none() {
            return Err(VfsError::new(
                VfsErrorKind::InvalidInput,
                "record_log_open",
                "record log path must name a file",
            )
            .with_path(path)
            .into());
        }
        let log = Self {
            fs,
            path,
            name_synced,
            #[cfg(feature = "model-trace")]
            trace,
        };
        let bytes = match log.fs.read(&log.path) {
            Ok(bytes) => Some(bytes),
            Err(error) if error.kind() == VfsErrorKind::NotFound => {
                log.name_synced.store(false, Ordering::Release);
                None
            }
            Err(error) => {
                log.event_error("open");
                return Err(error.into());
            }
        };
        let parsed = match bytes.as_deref() {
            Some(bytes) => format::parse(bytes),
            None => format::Parsed::empty(),
        };
        #[cfg(feature = "model-trace")]
        log.trace.open(bytes.is_none(), &parsed, &log.path);
        match parsed.status {
            format::Status::Legacy => return Err(RecordLogError::LegacyFormat),
            format::Status::Corrupt => {
                return Err(RecordLogError::Corrupt {
                    offset: parsed.offset,
                });
            }
            format::Status::Torn => {
                if let Err(error) = log.cut(parsed.offset) {
                    log.event_sync("SyncCut", false);
                    return Err(error);
                }
                log.event_sync("SyncCut", true);
                if let Err(error) = log.sync_parent() {
                    log.event_error("sync_parent");
                    return Err(error);
                }
            }
            format::Status::Ok if bytes.is_none() => {
                if let Err(error) = log.fs.append(&log.path, b"") {
                    log.event_error("create");
                    return Err(error.into());
                }
                if let Err(error) = log.sync_name() {
                    log.event_sync("SyncCreate", false);
                    return Err(error);
                }
                log.event_sync("SyncCreate", true);
            }
            format::Status::Ok => {
                if let Err(error) = log.sync_parent() {
                    log.event_error("sync_parent");
                    return Err(error);
                }
            }
        }
        Ok(log)
    }

    /// The path this log owns.
    #[must_use]
    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Returns complete records as their validated UTF-8 bytes, in append order. A final torn
    /// line is excluded; corruption and pre-checksum input are errors. This operation does not cut.
    pub fn records(&self) -> Result<Vec<Vec<u8>>, RecordLogError> {
        let bytes = match self.read() {
            Ok(bytes) => bytes,
            Err(error) if error.kind() == VfsErrorKind::NotFound => Vec::new(),
            Err(error) => {
                self.event_error("records");
                return Err(error.into());
            }
        };
        let parsed = format::parse(&bytes);
        #[cfg(feature = "model-trace")]
        self.trace.records(&parsed);
        match parsed.status {
            format::Status::Legacy => Err(RecordLogError::LegacyFormat),
            format::Status::Corrupt => Err(RecordLogError::Corrupt {
                offset: parsed.offset,
            }),
            format::Status::Ok | format::Status::Torn => Ok(parsed.records),
        }
    }

    /// Frames and appends one record, then fsyncs the file. A failed call may have written any
    /// prefix; a subsequent append or open repairs a torn tail before writing again.
    pub fn append(&self, payload: &[u8]) -> Result<(), RecordLogError> {
        if let Err(error) = format::validate_payload(payload) {
            self.event_error("invalid_payload");
            return Err(error);
        }
        let bytes = match self.read() {
            Ok(bytes) => bytes,
            Err(error) if error.kind() == VfsErrorKind::NotFound => {
                self.name_synced.store(false, Ordering::Release);
                Vec::new()
            }
            Err(error) => {
                self.event_error("append_read");
                return Err(error.into());
            }
        };
        let parsed = format::parse(&bytes);
        match parsed.status {
            format::Status::Legacy => return Err(RecordLogError::LegacyFormat),
            format::Status::Corrupt => {
                return Err(RecordLogError::Corrupt {
                    offset: parsed.offset,
                });
            }
            format::Status::Torn => {
                #[cfg(feature = "model-trace")]
                self.trace.cut(&parsed);
                if let Err(error) = self.cut(parsed.offset) {
                    self.event_sync("SyncCut", false);
                    return Err(error);
                }
                self.event_sync("SyncCut", true);
            }
            format::Status::Ok => {}
        }
        let frame = format::frame(payload);
        if let Err(error) = self.fs.append(&self.path, &frame) {
            #[cfg(feature = "model-trace")]
            self.trace.append(payload, &frame, false);
            return Err(error.into());
        }
        #[cfg(feature = "model-trace")]
        self.trace.append(payload, &frame, true);
        if let Err(error) = self.fs.fsync(&self.path) {
            self.event_sync("SyncAppend", false);
            return Err(error.into());
        }
        if let Err(error) = self.sync_parent() {
            self.event_sync("SyncAppend", false);
            return Err(error);
        }
        self.event_sync("SyncAppend", true);
        Ok(())
    }

    /// Durably empties the log. It does not interpret existing records.
    pub fn clear(&self) -> Result<(), RecordLogError> {
        self.fs.check_process("record_log_clear", &self.path)?;
        let mut created = false;
        if let Err(error) = self.fs.truncate(&self.path, 0) {
            if error.kind() != VfsErrorKind::NotFound {
                self.event_sync("Clear", false);
                return Err(error.into());
            }
            if let Err(error) = self.fs.append(&self.path, b"") {
                self.event_sync("Clear", false);
                return Err(error.into());
            }
            created = true;
        }
        self.event_sync("Clear", true);
        let synced = if created {
            self.sync_name()
        } else {
            self.fs.fsync(&self.path).map_err(RecordLogError::from)
        };
        if let Err(error) = synced {
            self.event_sync("SyncClear", false);
            return Err(error);
        }
        self.event_sync("SyncClear", true);
        Ok(())
    }

    /// Makes the current file contents and name durable without interpreting them. This is
    /// useful when a prior call failed after writing but before its sync returned.
    pub fn sync(&self) -> Result<(), RecordLogError> {
        if let Err(error) = self.sync_name() {
            self.event_sync("Sync", false);
            return Err(error);
        }
        self.event_sync("Sync", true);
        Ok(())
    }

    /// The recorder for this log, including its open. Available with `model-trace`.
    #[cfg(feature = "model-trace")]
    #[must_use]
    pub fn trace(&self) -> crate::model_trace::RecordLogTrace {
        self.trace.clone()
    }

    fn read(&self) -> VfsResult<Vec<u8>> {
        self.fs.read(&self.path)
    }

    fn cut(&self, offset: u64) -> Result<(), RecordLogError> {
        self.fs.truncate(&self.path, offset)?;
        self.fs.fsync(&self.path)?;
        Ok(())
    }

    fn sync_name(&self) -> Result<(), RecordLogError> {
        self.fs.fsync(&self.path)?;
        self.sync_parent()
    }

    fn sync_parent(&self) -> Result<(), RecordLogError> {
        if self.name_synced.load(Ordering::Acquire) {
            return Ok(());
        }
        let Some(parent) = self.path.parent() else {
            return Ok(());
        };
        if parent
            .components()
            .all(|part| matches!(part, Component::RootDir | Component::Prefix(_)))
        {
            if !self.fs.is_os_filesystem() {
                self.name_synced.store(true, Ordering::Release);
                return Ok(());
            }
            if parent.as_os_str().is_empty() {
                self.fs.fsync(Path::new("."))?;
            } else {
                self.fs.fsync(parent)?;
            }
        } else {
            self.fs.fsync(parent)?;
        }
        self.name_synced.store(true, Ordering::Release);
        Ok(())
    }

    fn event_sync(&self, _event: &'static str, _ok: bool) {
        #[cfg(feature = "model-trace")]
        self.trace.outcome(_event, _ok);
    }

    fn event_error(&self, _operation: &'static str) {
        #[cfg(feature = "model-trace")]
        self.trace.error(_operation);
    }
}
