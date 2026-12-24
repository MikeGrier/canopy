// Copyright (c) Michael Grier.

use std::collections::BTreeMap;
use std::io::{self, Write};
use std::path::Path;
use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex, PoisonError};

use super::{NEXT_SOURCE, durability};
use crate::record_log::format::{Parsed, Status, checksum};

/// A complete payload and its checksum, as observed by a record log.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct RecordLogRecord {
    pub payload: String,
    pub checksum: String,
    #[serde(rename = "payloadHex")]
    pub payload_hex: String,
    pub index: u32,
}

impl RecordLogRecord {
    fn new(bytes: &[u8]) -> Self {
        Self {
            payload: std::str::from_utf8(bytes)
                .expect("a parsed record is valid UTF-8")
                .to_owned(),
            checksum: String::from_utf8(checksum(bytes).to_vec()).expect("ASCII checksum"),
            payload_hex: durability::contents(bytes),
            index: 0,
        }
    }
}

/// An operation of the record log, including the boundaries of its Vfs mutations.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(tag = "event", rename_all = "PascalCase")]
pub enum RecordLogAction {
    Open {
        created: bool,
        status: String,
        records: Vec<RecordLogRecord>,
        cut: u64,
    },
    Cut {
        records: Vec<RecordLogRecord>,
        cut: u64,
    },
    /// An external write was observed as a torn tail rather than recorded as an append.
    /// The known records are carried so a trace can represent the unknown suffix.
    TornTail {
        records: Vec<RecordLogRecord>,
    },
    SyncCreate {
        ok: bool,
    },
    SyncCut {
        ok: bool,
    },
    Append {
        payload: String,
        #[serde(rename = "payloadHex")]
        payload_hex: String,
        checksum: String,
        frame: String,
        ok: bool,
        index: u32,
    },
    SyncAppend {
        ok: bool,
    },
    Records {
        status: String,
        records: Vec<RecordLogRecord>,
    },
    Clear {
        ok: bool,
    },
    SyncClear {
        ok: bool,
    },
    Sync {
        ok: bool,
    },
    Crash,
    Error {
        operation: String,
    },
}

/// One record-log event in operation order.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct RecordLogEvent {
    pub model: String,
    pub source: String,
    pub seq: u64,
    #[serde(flatten)]
    pub action: RecordLogAction,
}

#[derive(Debug)]
struct Records {
    source: String,
    events: Vec<RecordLogEvent>,
    payloads: BTreeMap<String, u32>,
    current: Vec<RecordLogRecord>,
}

/// An opt-in recorder for a record log and its recovery across restarts.
#[derive(Clone, Debug)]
pub struct RecordLogTrace(Arc<Mutex<Records>>);

impl RecordLogTrace {
    pub(crate) fn new() -> Self {
        let id = NEXT_SOURCE.fetch_add(1, Ordering::AcqRel);
        Self(Arc::new(Mutex::new(Records {
            source: format!("record-log-{}-{id}", std::process::id()),
            events: Vec::new(),
            payloads: BTreeMap::new(),
            current: Vec::new(),
        })))
    }

    /// The recorder's name, shared by every event.
    #[must_use]
    pub fn source(&self) -> String {
        self.state().source.clone()
    }

    /// The recorded events in operation order.
    #[must_use]
    pub fn events(&self) -> Vec<RecordLogEvent> {
        self.state().events.clone()
    }

    /// Returns an independent recorder for the first `count` events, preserving payload identities
    /// and known records. Later events on either recorder do not affect the other.
    pub fn prefix(&self, count: usize) -> Self {
        let state = self.state();
        assert!(
            count <= state.events.len(),
            "record log trace prefix exceeds its events"
        );
        let mut records = Records {
            source: state.source.clone(),
            events: state.events[..count].to_vec(),
            payloads: BTreeMap::new(),
            current: Vec::new(),
        };
        for event in &state.events[..count] {
            match &event.action {
                RecordLogAction::Open {
                    records: observed, ..
                }
                | RecordLogAction::Cut {
                    records: observed, ..
                }
                | RecordLogAction::Records {
                    records: observed, ..
                } => {
                    for record in observed {
                        records
                            .payloads
                            .insert(record.payload.clone(), record.index);
                    }
                    records.current = observed.clone();
                }
                RecordLogAction::Append {
                    payload,
                    index,
                    ok,
                    checksum,
                    payload_hex,
                    ..
                } => {
                    records.payloads.insert(payload.clone(), *index);
                    if *ok {
                        records.current.push(RecordLogRecord {
                            payload: payload.clone(),
                            checksum: checksum.clone(),
                            payload_hex: payload_hex.clone(),
                            index: *index,
                        });
                    }
                }
                RecordLogAction::Clear { ok: true } => records.current.clear(),
                _ => {}
            }
        }
        Self(Arc::new(Mutex::new(records)))
    }

    /// Writes the snapshot as one JSON object per line.
    pub fn write(&self, mut writer: impl Write) -> io::Result<()> {
        for event in self.events() {
            serde_json::to_writer(&mut writer, &event)?;
            writer.write_all(b"\n")?;
        }
        Ok(())
    }

    /// Creates or replaces a file containing the snapshot.
    pub fn write_to(&self, path: &Path) -> io::Result<()> {
        let mut file = std::fs::File::create(path)?;
        self.write(&mut file)?;
        file.flush()
    }

    /// Records an external crash between log operations. The next open can share this recorder.
    pub fn crash(&self) {
        self.record(RecordLogAction::Crash);
    }

    pub(crate) fn open(&self, created: bool, parsed: &Parsed, _path: &Path) {
        self.torn_tail(parsed.status);
        self.record(RecordLogAction::Open {
            created,
            status: status(parsed.status).into(),
            records: records(&parsed.records),
            cut: abstract_cut(&parsed.records),
        });
    }

    pub(crate) fn cut(&self, parsed: &Parsed) {
        self.record(RecordLogAction::Cut {
            records: records(&parsed.records),
            cut: abstract_cut(&parsed.records),
        });
    }

    pub(crate) fn records(&self, parsed: &Parsed) {
        self.torn_tail(parsed.status);
        self.record(RecordLogAction::Records {
            status: status(parsed.status).into(),
            records: records(&parsed.records),
        });
    }

    pub(crate) fn append(&self, payload: &[u8], frame: &[u8], ok: bool) {
        let record = RecordLogRecord::new(payload);
        self.record(RecordLogAction::Append {
            payload: record.payload,
            payload_hex: record.payload_hex,
            checksum: record.checksum,
            frame: durability::contents(frame),
            ok,
            index: 0,
        });
    }

    fn torn_tail(&self, status: Status) {
        if status != Status::Torn {
            return;
        }
        let mut state = self.state();
        if state.events.iter().rev().find(|event| !matches!(event.action, RecordLogAction::Crash)).is_some_and(|event| {
            matches!(
                event.action,
                RecordLogAction::Append { ok: false, .. }
                    | RecordLogAction::TornTail { .. }
            ) || matches!(&event.action, RecordLogAction::Records { status, .. } if status == "torn")
        }) {
            return;
        }
        if state
            .events
            .iter()
            .rev()
            .find(|event| !matches!(event.action, RecordLogAction::Crash))
            .is_some_and(|event| {
                matches!(
                    event.action,
                    RecordLogAction::Open { ref status, .. } if status == "torn"
                )
            })
        {
            return;
        }
        let seq = u64::try_from(state.events.len())
            .ok()
            .and_then(|n| n.checked_add(1))
            .expect("record log trace sequence exhausted");
        let source = state.source.clone();
        let records = state.current.clone();
        state.events.push(RecordLogEvent {
            model: "RecordLog".into(),
            source,
            seq,
            action: RecordLogAction::TornTail { records },
        });
    }

    pub(crate) fn outcome(&self, event: &str, ok: bool) {
        let action = match event {
            "SyncCreate" => RecordLogAction::SyncCreate { ok },
            "SyncCut" => RecordLogAction::SyncCut { ok },
            "SyncAppend" => RecordLogAction::SyncAppend { ok },
            "Clear" => RecordLogAction::Clear { ok },
            "SyncClear" => RecordLogAction::SyncClear { ok },
            "Sync" => RecordLogAction::Sync { ok },
            _ => unreachable!("unknown record log outcome"),
        };
        self.record(action);
    }

    pub(crate) fn error(&self, operation: &str) {
        self.record(RecordLogAction::Error {
            operation: operation.into(),
        });
    }

    fn record(&self, mut action: RecordLogAction) {
        let mut records = self.state();
        match &mut action {
            RecordLogAction::Open {
                records: observed, ..
            }
            | RecordLogAction::Cut {
                records: observed, ..
            }
            | RecordLogAction::Records {
                records: observed, ..
            } => {
                for record in observed {
                    record.index = index(&mut records.payloads, &record.payload);
                }
            }
            RecordLogAction::Append {
                payload,
                index: id,
                ok,
                checksum,
                payload_hex,
                ..
            } => {
                *id = index(&mut records.payloads, payload);
                if *ok {
                    records.current.push(RecordLogRecord {
                        payload: payload.clone(),
                        checksum: checksum.clone(),
                        payload_hex: payload_hex.clone(),
                        index: *id,
                    });
                }
            }
            RecordLogAction::Clear { ok: true } => records.current.clear(),
            _ => {}
        }
        if let RecordLogAction::Open {
            records: observed, ..
        }
        | RecordLogAction::Cut {
            records: observed, ..
        }
        | RecordLogAction::Records {
            records: observed, ..
        } = &action
        {
            records.current = observed.clone();
        }
        let seq = u64::try_from(records.events.len())
            .ok()
            .and_then(|n| n.checked_add(1))
            .expect("record log trace sequence exhausted");
        let source = records.source.clone();
        records.events.push(RecordLogEvent {
            model: "RecordLog".into(),
            source,
            seq,
            action,
        });
    }

    fn state(&self) -> std::sync::MutexGuard<'_, Records> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

fn records(records: &[Vec<u8>]) -> Vec<RecordLogRecord> {
    records
        .iter()
        .map(|record| RecordLogRecord::new(record))
        .collect()
}

fn index(payloads: &mut BTreeMap<String, u32>, payload: &str) -> u32 {
    if let Some(index) = payloads.get(payload) {
        return *index;
    }
    let index = u32::try_from(payloads.len())
        .ok()
        .and_then(|n| n.checked_add(1))
        .expect("record log trace payload identities exhausted");
    payloads.insert(payload.to_owned(), index);
    index
}

fn status(status: Status) -> &'static str {
    match status {
        Status::Ok => "ok",
        Status::Torn => "torn",
        Status::Legacy => "legacy",
        Status::Corrupt => "corrupt",
    }
}

fn abstract_cut(records: &[Vec<u8>]) -> u64 {
    u64::try_from(records.len())
        .ok()
        .and_then(|n| n.checked_mul(11))
        .expect("record log trace cut exhausted")
}
