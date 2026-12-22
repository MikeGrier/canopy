// Copyright (c) Michael Grier.

//! Events recorded by an implementation for checking against its model.
//!
//! Integers above TLC's signed 32-bit JSON limit are written as decimal strings; smaller
//! integers stay numbers. Both forms deserialize back to their original `u64`.

use std::io::{self, Write};
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, PoisonError};

use crate::{LockMode, LockSpan};

static NEXT_SOURCE: AtomicU64 = AtomicU64::new(0);

pub(crate) mod model_number {
    use serde::{Deserialize, Deserializer, Serializer};

    #[derive(Deserialize)]
    #[serde(untagged)]
    enum Number {
        Integer(u64),
        Text(String),
    }

    pub(crate) fn serialize<S: Serializer>(value: &u64, serializer: S) -> Result<S::Ok, S::Error> {
        if *value <= i32::MAX as u64 {
            serializer.serialize_u64(*value)
        } else {
            serializer.serialize_str(&value.to_string())
        }
    }

    pub(crate) fn deserialize<'de, D: Deserializer<'de>>(deserializer: D) -> Result<u64, D::Error> {
        match Number::deserialize(deserializer)? {
            Number::Integer(value) => Ok(value),
            Number::Text(value) => value.parse().map_err(serde::de::Error::custom),
        }
    }
}

/// The action a lock acquisition took in the BoundedLock model.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
#[serde(tag = "event", rename_all = "PascalCase")]
pub enum LockAction {
    /// The call asked to wait, whether or not it found a free lock immediately.
    Request {
        /// The requested mode.
        mode: LockMode,
    },
    /// The waiting acquisition was granted.
    Grant,
    /// A non-waiting call met a conflicting hold.
    Refuse {
        /// The requested mode.
        mode: LockMode,
    },
    /// The held guard was dropped.
    Release,
    /// The bounded waiter reached its deadline without a guard.
    Expire,
    /// The simulated process died while the acquisition was held or waiting.
    Die,
}

/// One event emitted under the lock table that orders it.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct LockEvent {
    /// The recorder, unique across instances and OS processes.
    pub source: String,
    /// The event's position in that recorder, starting at one.
    #[serde(with = "model_number")]
    pub seq: u64,
    /// A fresh model process per acquisition, distinct even on one simulated process.
    #[serde(with = "model_number")]
    pub proc: u64,
    /// Whether this acquisition may time out.
    pub bounded: bool,
    /// The MemFs inode. It follows a rename and distinguishes independent locks.
    #[serde(with = "model_number")]
    pub file: u64,
    /// The bytes this acquisition covers.
    pub span: LockSpan,
    /// The BoundedLock action and its arguments.
    #[serde(flatten)]
    pub action: LockAction,
}

/// An in-memory sink shared by a filesystem's simulated process views.
#[derive(Clone, Debug)]
pub struct LockTrace(Arc<Mutex<Records>>);

#[derive(Debug)]
struct Records {
    source: String,
    events: Vec<LockEvent>,
}

impl LockTrace {
    pub(crate) fn new() -> Self {
        let id = NEXT_SOURCE.fetch_add(1, Ordering::AcqRel);
        Self(Arc::new(Mutex::new(Records {
            source: format!("memfs-{}-{id}", std::process::id()),
            events: Vec::new(),
        })))
    }

    /// The recorder's name, also present on every event.
    #[must_use]
    pub fn source(&self) -> String {
        self.records().source.clone()
    }

    /// Snapshots the events so far, in the order their lock table saw them.
    #[must_use]
    pub fn events(&self) -> Vec<LockEvent> {
        self.records().events.clone()
    }

    /// Writes the snapshot as one JSON object per line, without holding the recording lock
    /// while calling the writer. The writer is flushed by its caller.
    pub fn write(&self, mut writer: impl Write) -> io::Result<()> {
        let events = self.events();
        for event in events {
            serde_json::to_writer(&mut writer, &event)?;
            writer.write_all(b"\n")?;
        }
        Ok(())
    }

    /// Creates or replaces a file containing the current snapshot as NDJSON.
    pub fn write_to(&self, path: &Path) -> io::Result<()> {
        let mut file = std::fs::File::create(path)?;
        self.write(&mut file)?;
        file.flush()
    }

    pub(crate) fn record(
        &self,
        proc: u64,
        bounded: bool,
        file: u64,
        span: LockSpan,
        action: LockAction,
    ) {
        let mut records = self.records();
        let seq = u64::try_from(records.events.len())
            .ok()
            .and_then(|n| n.checked_add(1))
            .expect("model trace sequence exhausted");
        let source = records.source.clone();
        records.events.push(LockEvent {
            source,
            seq,
            proc,
            bounded,
            file,
            span,
            action,
        });
    }

    fn records(&self) -> std::sync::MutexGuard<'_, Records> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}
