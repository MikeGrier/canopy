// Copyright (c) Michael Grier.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::io::Write;
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Condvar, LazyLock, Mutex, OnceLock};

use super::lock_trace_validation::{Tlc, Verdict, artifact_dir, directory};
use crate::model_trace::{LockAction, LockEvent, LockTrace};
use crate::{LockMode, LockSpan};

static TLC: OnceLock<Option<Tlc>> = OnceLock::new();
static NEXT_RECORD: AtomicU64 = AtomicU64::new(0);
static RUNS: Mutex<usize> = Mutex::new(0);
static FINISHED: Condvar = Condvar::new();
const MAX_RUNS: usize = 4;
type Key = Vec<(usize, bool, LockAction)>;

#[derive(Default)]
struct Cache {
    accepted: HashSet<Key>,
    running: HashSet<Key>,
}

static CACHE: LazyLock<Mutex<Cache>> = LazyLock::new(|| Mutex::new(Cache::default()));
static CACHE_CHANGED: Condvar = Condvar::new();

struct Claim {
    key: Key,
    accepted: bool,
}

impl Claim {
    fn take(key: Key) -> Option<Self> {
        let mut cache = CACHE.lock().unwrap();
        loop {
            if cache.accepted.contains(&key) {
                return None;
            }
            if cache.running.insert(key.clone()) {
                return Some(Self {
                    key,
                    accepted: false,
                });
            }
            cache = CACHE_CHANGED.wait(cache).unwrap();
        }
    }

    fn accept(mut self) {
        self.accepted = true;
    }
}

impl Drop for Claim {
    fn drop(&mut self) {
        let mut cache = CACHE.lock().unwrap();
        if self.accepted {
            cache.accepted.insert(self.key.clone());
        }
        cache.running.remove(&self.key);
        CACHE_CHANGED.notify_all();
    }
}

struct Slot;

impl Slot {
    fn take() -> Self {
        let mut runs = RUNS.lock().unwrap();
        while *runs >= MAX_RUNS {
            runs = FINISHED.wait(runs).unwrap();
        }
        *runs += 1;
        Self
    }
}

impl Drop for Slot {
    fn drop(&mut self) {
        *RUNS.lock().unwrap() -= 1;
        FINISHED.notify_one();
    }
}

pub(crate) fn validate(trace: &LockTrace) {
    if let Some(verdicts) = validate_events(trace) {
        assert!(
            verdicts.iter().all(|verdict| *verdict == Verdict::Accepted),
            "a recorded MemFs lock violated BoundedLock: {verdicts:?}"
        );
    }
}

pub(super) fn validate_events(trace: &LockTrace) -> Option<Vec<Verdict>> {
    let events = trace.events();
    if events.is_empty() {
        return Some(Vec::new());
    }
    if let Some(dir) = directory("ACADIA_TLC_RECORD_DIR") {
        record_events(&dir, &events).expect("record model trace for host validation");
    }
    let Some(tlc) = TLC.get_or_init(Tlc::for_test) else {
        return None;
    };
    let mut verdicts = Vec::new();
    for events in partitions(events) {
        if events.is_empty() {
            continue;
        }
        let Some(claim) = Claim::take(key(&events)) else {
            verdicts.push(Verdict::Accepted);
            continue;
        };
        let dir = artifact_dir().expect("create model trace input");
        let path = dir.join("input.ndjson");
        write_events(&path, &events).expect("write model trace input");
        let validation = {
            let _slot = Slot::take();
            tlc.validate(&path).expect("validate model trace")
        };
        std::fs::remove_dir_all(&dir).expect("remove model trace input");
        if validation.verdict == Verdict::Rejected {
            eprintln!(
                "file {:?}, span {:?}: {}",
                events[0].file, events[0].span, validation.output
            );
        } else {
            claim.accept();
        }
        verdicts.push(validation.verdict);
    }
    Some(verdicts)
}

pub(super) fn record_events(dir: &Path, events: &[LockEvent]) -> std::io::Result<usize> {
    if dir.as_os_str().is_empty() {
        return Err(std::io::Error::new(
            std::io::ErrorKind::InvalidInput,
            "model trace recording directory must not be empty",
        ));
    }
    std::fs::create_dir_all(dir)?;
    let mut count = 0;
    for events in partitions(events.to_vec()) {
        if events.is_empty() {
            continue;
        }
        loop {
            let n = NEXT_RECORD.fetch_add(1, Ordering::AcqRel);
            let path = dir.join(format!("trace-{}-{n}.ndjson", std::process::id()));
            let file = match std::fs::OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(&path)
            {
                Ok(file) => file,
                Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => continue,
                Err(error) => return Err(error),
            };
            write_events_to(file, &events)?;
            eprintln!("RECORDED model trace: {}", path.display());
            count += 1;
            break;
        }
    }
    Ok(count)
}

fn write_events(path: &Path, events: &[LockEvent]) -> std::io::Result<()> {
    write_events_to(std::fs::File::create(path)?, events)
}

fn write_events_to(file: std::fs::File, events: &[LockEvent]) -> std::io::Result<()> {
    let mut output = std::io::BufWriter::new(file);
    for event in events {
        serde_json::to_writer(&mut output, event)?;
        output.write_all(b"\n")?;
    }
    output.flush()
}

pub(super) fn key(events: &[LockEvent]) -> Key {
    let mut names = HashMap::new();
    events
        .iter()
        .map(|event| {
            let next = names.len();
            let proc = *names.entry(event.proc).or_insert(next);
            (proc, event.bounded, event.action)
        })
        .collect()
}

pub(super) fn partitions(events: Vec<LockEvent>) -> Vec<Vec<LockEvent>> {
    let mut files = BTreeMap::<u64, Vec<LockEvent>>::new();
    for event in events {
        files.entry(event.file).or_default().push(event);
    }
    let mut result = Vec::new();
    for mut events in files.into_values() {
        events.sort_by_key(|event| event.seq);
        let justified = justified_refusals(&events);
        let mut spans = events
            .iter()
            .map(|event| event.span.bounds().expect("recorded lock span is valid"))
            .collect::<Vec<_>>();
        spans.sort_unstable();
        spans.dedup();
        let mut boundaries = spans
            .iter()
            .flat_map(|(start, end)| [*start, *end])
            .collect::<Vec<_>>();
        boundaries.sort_unstable();
        boundaries.dedup();
        let mut groups = Vec::<Vec<usize>>::new();
        // Each elementary interval is one BoundedLock resource. A broad acquisition can occur
        // in several; disjoint holders must never be placed in the same model run.
        for boundary in boundaries.windows(2) {
            let (start, end) = (boundary[0], boundary[1]);
            let group = spans
                .iter()
                .enumerate()
                .filter_map(|(i, (from, to))| (*from <= start && end <= *to).then_some(i))
                .collect::<Vec<_>>();
            if !group.is_empty() && !groups.contains(&group) {
                groups.push(group);
            }
        }
        // A subset adds no evidence and can omit the holder that justified a broad refusal.
        let maximal = groups
            .iter()
            .enumerate()
            .filter(|(i, group)| {
                !groups.iter().enumerate().any(|(j, other)| {
                    i != &j
                        && group.len() < other.len()
                        && group.iter().all(|span| other.contains(span))
                })
            })
            .map(|(_, group)| group.clone())
            .collect::<Vec<_>>();
        for group in maximal {
            let mut group = events
                .iter()
                .filter(|event| {
                    let span = event.span.bounds().expect("recorded lock span is valid");
                    group.iter().any(|&i| spans[i] == span)
                })
                .cloned()
                .collect::<Vec<_>>();
            group.sort_by_key(|event| event.seq);
            let local = justified_refusals(&group);
            group.retain(|event| {
                !matches!(event.action, LockAction::Refuse { .. })
                    || !justified.contains(&event.seq)
                    || local.contains(&event.seq)
            });
            result.push(group);
        }
    }
    result
}

fn justified_refusals(events: &[LockEvent]) -> HashSet<u64> {
    let mut modes = HashMap::new();
    let mut held = HashMap::<u64, (LockMode, LockSpan)>::new();
    let mut justified = HashSet::new();
    for event in events {
        match event.action {
            LockAction::Request { mode } => {
                modes.insert(event.proc, mode);
            }
            LockAction::Grant => {
                if let Some(mode) = modes.get(&event.proc) {
                    held.insert(event.proc, (*mode, event.span));
                }
            }
            LockAction::Refuse { mode } => {
                let (start, end) = event.span.bounds().expect("recorded lock span is valid");
                if held.iter().any(|(&proc, (held_mode, span))| {
                    let (from, to) = span.bounds().expect("recorded lock span is valid");
                    proc != event.proc
                        && (mode == LockMode::Exclusive || *held_mode == LockMode::Exclusive)
                        && start < to
                        && from < end
                }) {
                    justified.insert(event.seq);
                }
            }
            LockAction::Release | LockAction::Die => {
                held.remove(&event.proc);
            }
            LockAction::Expire
            | LockAction::Cancel { .. }
            | LockAction::TakeStray { .. }
            | LockAction::ReleaseStray => {}
        }
    }
    justified
}
