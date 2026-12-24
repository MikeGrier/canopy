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

pub(crate) mod durability;
pub(crate) mod record_log;
pub(crate) mod vfs_durability;
pub use durability::{
    CrashChoice, DataValue, DurabilityAction, DurabilityEvent, DurabilityTrace, MovePair,
    NodeValue, ParentEntry,
};
pub use record_log::{RecordLogAction, RecordLogEvent, RecordLogRecord, RecordLogTrace};
pub use vfs_durability::{
    VfsDurabilityAction, VfsDurabilityEvent, VfsDurabilityTrace, VfsObservation,
};

static NEXT_SOURCE: AtomicU64 = AtomicU64::new(0);

pub(crate) mod model_number {
    use serde::{Deserialize, Deserializer, Serializer};

    #[derive(Deserialize)]
    #[serde(untagged)]
    enum Number {
        Integer(u64),
        Text(String),
    }

    pub(crate) mod optional_numbers {
        use serde::{Deserialize, Deserializer, Serializer};

        #[derive(Deserialize)]
        #[serde(untagged)]
        enum Number {
            Integer(u64),
            Text(String),
        }

        pub fn serialize<S: Serializer>(
            value: &Option<Vec<u64>>,
            serializer: S,
        ) -> Result<S::Ok, S::Error> {
            match value {
                None => serializer.serialize_none(),
                Some(values) => {
                    use serde::ser::SerializeSeq;
                    let mut seq = serializer.serialize_seq(Some(values.len()))?;
                    for value in values {
                        if *value <= i32::MAX as u64 {
                            seq.serialize_element(value)?;
                        } else {
                            seq.serialize_element(&value.to_string())?;
                        }
                    }
                    seq.end()
                }
            }
        }

        pub fn deserialize<'de, D: Deserializer<'de>>(
            deserializer: D,
        ) -> Result<Option<Vec<u64>>, D::Error> {
            let values = Option::<Vec<Number>>::deserialize(deserializer)?;
            values
                .map(|values| {
                    values
                        .into_iter()
                        .map(|value| match value {
                            Number::Integer(value) => Ok(value),
                            Number::Text(value) => value.parse().map_err(serde::de::Error::custom),
                        })
                        .collect()
                })
                .transpose()
        }
    }

    pub(crate) mod optional_number {
        use serde::{Deserialize, Deserializer, Serializer};

        #[derive(Deserialize)]
        #[serde(untagged)]
        enum Number {
            Integer(u64),
            Text(String),
        }

        pub fn serialize<S: Serializer>(
            value: &Option<u64>,
            serializer: S,
        ) -> Result<S::Ok, S::Error> {
            match value {
                None => serializer.serialize_none(),
                Some(value) if *value <= i32::MAX as u64 => serializer.serialize_some(value),
                Some(value) => serializer.serialize_some(&value.to_string()),
            }
        }

        pub fn deserialize<'de, D: Deserializer<'de>>(
            deserializer: D,
        ) -> Result<Option<u64>, D::Error> {
            match Option::<Number>::deserialize(deserializer)? {
                None => Ok(None),
                Some(Number::Integer(value)) => Ok(Some(value)),
                Some(Number::Text(value)) => {
                    value.parse().map(Some).map_err(serde::de::Error::custom)
                }
            }
        }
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
    /// Windows attempted to cancel an outstanding overlapped request.
    Cancel {
        /// What `CancelIoEx` reported at that instant.
        outcome: Cancellation,
    },
    /// The simulated process died while the acquisition was held or waiting.
    Die,
    /// The Unix worker observed a kernel grant that no caller still waits to claim.
    TakeStray {
        /// The kernel grant's mode.
        mode: LockMode,
    },
    /// The Unix worker released its unclaimed grant.
    ReleaseStray,
}

/// The outcome of a Windows `CancelIoEx` call; completion can still win the race.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Cancellation {
    /// The kernel accepted the cancellation request.
    Submitted,
    /// The operation had already completed.
    NotFound,
    /// The cancellation call reported another error.
    Failed,
}

/// An action of the Unix waiter queue mechanism.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(tag = "event", rename_all = "PascalCase")]
pub enum QueueAction {
    /// A local bounded caller joined the queue.
    RequestLocal,
    /// The queue started its kernel worker.
    StartWorker,
    /// The worker observed a kernel grant.
    KernelGrant,
    /// A queued caller claimed the grant.
    Claim,
    /// The worker released a grant with no claimant.
    ReleaseUnclaimed,
    /// The first waiter's deadline became due.
    DeadlineArrives,
    /// That waiter left without a guard.
    Expire,
    /// A claimant dropped its guard.
    Release,
}

/// One event recorded under the Unix waiter's queue mutex.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct QueueEvent {
    /// The model this event belongs to.
    pub model: String,
    /// The recorder, unique across instances and OS processes.
    pub source: String,
    /// The event's position in that recorder, starting at one.
    #[serde(with = "model_number")]
    pub seq: u64,
    /// The local acquisition for caller events, absent on worker events.
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        with = "model_number::optional_number"
    )]
    pub proc: Option<u64>,
    /// The queue's fixed mode.
    pub mode: LockMode,
    /// The acquisition's deadline as three 21-bit chunks and a three-chunk tie breaker.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub deadline: Option<[u32; 6]>,
    /// The queued acquisition identities after the transition.
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        with = "model_number::optional_numbers"
    )]
    pub waiters: Option<Vec<u64>>,
    /// The acquisition whose deadline is due after the transition.
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        with = "model_number::optional_numbers"
    )]
    pub due: Option<Vec<u64>>,
    /// The worker state after an explicit worker transition.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub worker: Option<String>,
    /// The grant disposition after an explicit worker transition.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub disposition: Option<String>,
    /// The WaiterQueue action.
    #[serde(flatten)]
    pub action: QueueAction,
}

/// An in-memory sink for a Unix waiter queue.
#[derive(Clone, Debug)]
pub struct WaiterQueueTrace(pub(crate) Arc<Mutex<QueueRecords>>);

#[derive(Debug)]
pub(crate) struct QueueRecords {
    pub(crate) source: String,
    pub(crate) events: Vec<QueueEvent>,
}

impl WaiterQueueTrace {
    #[cfg(target_os = "linux")]
    pub(crate) fn new() -> Self {
        let id = NEXT_SOURCE.fetch_add(1, Ordering::AcqRel);
        Self(Arc::new(Mutex::new(QueueRecords {
            source: format!("waiterqueue-{}-{id}", std::process::id()),
            events: Vec::new(),
        })))
    }

    /// The recorder's name, also present on every event.
    #[must_use]
    pub fn source(&self) -> String {
        self.0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .source
            .clone()
    }

    /// Snapshots the queue events in mutex order.
    #[must_use]
    pub fn events(&self) -> Vec<QueueEvent> {
        self.0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .events
            .clone()
    }

    /// Writes the snapshot as one JSON object per line.
    pub fn write_to(&self, path: &Path) -> io::Result<()> {
        let mut file = std::fs::File::create(path)?;
        for event in self.events() {
            serde_json::to_writer(&mut file, &event)?;
            file.write_all(b"\n")?;
        }
        file.flush()
    }

    #[cfg(target_os = "linux")]
    pub(crate) fn record(&self, mut event: QueueEvent) {
        let mut records = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        event.model = "WaiterQueue".into();
        event.source = records.source.clone();
        event.seq = u64::try_from(records.events.len())
            .ok()
            .and_then(|n| n.checked_add(1))
            .expect("queue trace sequence exhausted");
        records.events.push(event);
    }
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
    /// The stray state observed after a worker transition.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub stray: Option<String>,
    /// The BoundedLock action and its arguments.
    #[serde(flatten)]
    pub action: LockAction,
}

/// An in-memory sink shared by a filesystem's simulated process views.
#[derive(Clone)]
pub struct LockTrace {
    records: Arc<Mutex<Records>>,
    #[cfg(any(windows, target_os = "linux"))]
    owner: Option<Arc<dyn std::fmt::Debug + Send + Sync>>,
}

impl std::fmt::Debug for LockTrace {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        #[cfg(any(windows, target_os = "linux"))]
        if self.owner.is_some() {
            return f
                .debug_struct("LockTrace")
                .field("records", &self.records)
                .field("owner", &"native")
                .finish();
        }
        f.debug_struct("LockTrace")
            .field("records", &self.records)
            .finish_non_exhaustive()
    }
}

#[derive(Debug)]
struct Records {
    source: String,
    events: Vec<LockEvent>,
}

impl LockTrace {
    pub(crate) fn new() -> Self {
        Self::named("memfs")
    }

    pub(crate) fn named(kind: &str) -> Self {
        let id = NEXT_SOURCE.fetch_add(1, Ordering::AcqRel);
        Self {
            records: Arc::new(Mutex::new(Records {
                source: format!("{kind}-{}-{id}", std::process::id()),
                events: Vec::new(),
            })),
            #[cfg(any(windows, target_os = "linux"))]
            owner: None,
        }
    }

    #[cfg(any(windows, target_os = "linux"))]
    pub(crate) fn with_owner(&self, owner: Arc<dyn std::fmt::Debug + Send + Sync>) -> Self {
        Self {
            records: Arc::clone(&self.records),
            owner: Some(owner),
        }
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
        let stray = match action {
            LockAction::TakeStray { mode } => Some(match mode {
                LockMode::Shared => "shared".into(),
                LockMode::Exclusive => "exclusive".into(),
            }),
            LockAction::ReleaseStray => Some("none".into()),
            _ => None,
        };
        records.events.push(LockEvent {
            source,
            seq,
            proc,
            bounded,
            file,
            span,
            stray,
            action,
        });
    }

    fn records(&self) -> std::sync::MutexGuard<'_, Records> {
        self.records.lock().unwrap_or_else(PoisonError::into_inner)
    }
}
