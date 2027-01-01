// Copyright (c) Michael Grier.

use std::cell::Cell;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use sha2::{Digest, Sha256};

use super::{Inner, MemFs};
use crate::model_trace::DurabilityTrace;
use crate::trace_validation::{
    Model, Tlc, Verdict, artifact_dir, automatic_bfs_alone, configuration_for, directory,
    trace_depth,
};

const DEFAULT_SAMPLE: u8 = 1;
static CONFIG: OnceLock<Config> = OnceLock::new();
static EXPORT: OnceLock<Option<PathBuf>> = OnceLock::new();
static NEXT_TEMP: AtomicU64 = AtomicU64::new(0);
static TLC: OnceLock<Option<Tlc>> = OnceLock::new();
static STATS: Mutex<Stats> = Mutex::new(Stats {
    active: 0,
    queued: 0,
    completed: 0,
    exported: 0,
    failed: 0,
});
static FINISHED: Condvar = Condvar::new();
static STARTED: OnceLock<Instant> = OnceLock::new();

thread_local! {
    static ORDINAL: Cell<u64> = const { Cell::new(0) };
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Config {
    seed: u64,
    sample: u8,
    jobs: usize,
}

impl Config {
    fn from_environment() -> Self {
        let seed = std::env::var("ACADIA_DURABILITY_SEED")
            .or_else(|_| std::env::var("ACADIA_DURABILITY_SAMPLE_SEED"))
            .ok()
            .map(|seed| parse_seed(&seed))
            .unwrap_or_else(|| {
                SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .expect("system clock precedes the Unix epoch")
                    .as_nanos() as u64
            });
        let sample = std::env::var("ACADIA_DURABILITY_SAMPLE")
            .or_else(|_| std::env::var("ACADIA_DURABILITY_SAMPLE_SIZE"))
            .ok()
            .map(|sample| parse_sample(&sample))
            .unwrap_or(DEFAULT_SAMPLE);
        let jobs = std::env::var("ACADIA_DURABILITY_JOBS")
            .ok()
            .map(|jobs| {
                jobs.parse::<usize>()
                    .expect("ACADIA_DURABILITY_JOBS must be positive")
            })
            .unwrap_or(4);
        assert!(jobs > 0, "ACADIA_DURABILITY_JOBS must be positive");
        Self { seed, sample, jobs }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Stats {
    active: usize,
    queued: usize,
    completed: usize,
    exported: usize,
    failed: usize,
}

impl Stats {
    /// Prints and publishes a snapshot. Callers hold the `STATS` lock, so a process publishes
    /// one snapshot at a time through its single temporary file, and the newest snapshot is the
    /// one left published.
    fn report(self, event: &str, source: &str, events: usize) {
        let elapsed = STARTED.get_or_init(Instant::now).elapsed().as_secs_f64();
        let rate = if elapsed > 0.0 {
            self.completed as f64 * 60.0 / elapsed
        } else {
            0.0
        };
        let line = format!(
            "acadia durability progress: {event} source={source} events={events} completed={} exported={} active={} queued={} failed={} rate={rate:.2}/min",
            self.completed, self.exported, self.active, self.queued, self.failed
        );
        report(&line);
        if let Some(path) = std::env::var_os("ACADIA_DURABILITY_PROGRESS") {
            let dir = PathBuf::from(path);
            std::fs::create_dir_all(&dir).expect("create durability progress directory");
            let file = dir.join(format!("progress-{}.json", std::process::id()));
            let json = format!(
                "{{\"pid\":{},\"completed\":{},\"exported\":{},\"active\":{},\"queued\":{},\"failed\":{},\"rate\":{rate:.4}}}\n",
                std::process::id(),
                self.completed,
                self.exported,
                self.active,
                self.queued,
                self.failed
            );
            // Progress is diagnostic and the next snapshot replaces it, so one that cannot be
            // published is reported and skipped: a panic here, under the `STATS` lock, would
            // poison it for every later check in the process.
            if let Err(error) = publish(&file, json.as_bytes()) {
                report(&format!(
                    "acadia durability progress: could not publish {}: {error}",
                    file.display()
                ));
            }
        }
    }
}

fn parse_seed(value: &str) -> u64 {
    let value = value.trim();
    if let Some(hex) = value
        .strip_prefix("0x")
        .or_else(|| value.strip_prefix("0X"))
    {
        u64::from_str_radix(hex, 16).expect("ACADIA_DURABILITY_SEED must be a u64")
    } else {
        value.parse().expect("ACADIA_DURABILITY_SEED must be a u64")
    }
}

fn parse_sample(value: &str) -> u8 {
    let value = value.trim();
    match value {
        "all" | "full" => 100,
        "none" | "off" => 0,
        _ => {
            let number = value.strip_suffix('%').unwrap_or(value);
            let number: u8 = number
                .parse()
                .expect("ACADIA_DURABILITY_SAMPLE must be 0..100, all, or none");
            assert!(
                number <= 100,
                "ACADIA_DURABILITY_SAMPLE must be 0..100, all, or none"
            );
            number
        }
    }
}

fn report(message: &str) {
    let mut stderr = std::io::stderr().lock();
    writeln!(stderr, "{message}").expect("write durability trace report");
}

/// The directory `ACADIA_DURABILITY_EXPORT` names, if any. Traces whose automatic check is BFS
/// alone are written there for a resumable run outside the test process instead of being checked
/// when their filesystem is dropped.
fn export_root() -> Option<&'static Path> {
    EXPORT
        .get_or_init(|| {
            let root = directory("ACADIA_DURABILITY_EXPORT");
            if let Some(root) = &root {
                report(&format!(
                    "acadia durability export: traces checked by BFS alone go to {}",
                    root.display()
                ));
            }
            root
        })
        .as_deref()
}

/// Writes `trace` to `root` as `<name>.ndjson`, beside `<name>.cfg`, the configuration the
/// automatic check uses, and `<name>.json`, which describes it. The name is a digest of the
/// trace with its recorder's name blanked, since that name embeds the process id: the same
/// execution recorded again exports to the same name, so a resumed run recognizes it. The trace
/// is published last, so a reader that lists traces always finds the configuration beside one.
fn export(trace: &Path, source: &str, events: usize, root: &Path) -> io::Result<PathBuf> {
    let text = std::fs::read_to_string(trace)?;
    let recorder = format!("\"source\":{}", serde_json::to_string(source)?);
    let digest = Sha256::digest(text.replace(&recorder, "\"source\":\"\"").as_bytes());
    let name: String = digest
        .iter()
        .take(16)
        .map(|byte| format!("{byte:02x}"))
        .collect();
    std::fs::create_dir_all(root)?;
    let target = root.join(format!("{name}.ndjson"));
    if target.exists() {
        return Ok(target);
    }
    let config = configuration_for(Model::MemFsDurability, &target).map_err(io::Error::other)?;
    let thread = std::thread::current();
    let description = serde_json::json!({
        "source": source,
        "events": events,
        "thread": thread.name().unwrap_or("unnamed"),
    });
    publish(&root.join(format!("{name}.cfg")), config.as_bytes())?;
    publish(
        &root.join(format!("{name}.json")),
        format!("{description}\n").as_bytes(),
    )?;
    publish(&target, text.as_bytes())?;
    Ok(target)
}

/// Writes `bytes` to a temporary sibling and renames it over `path`, so `path` is never partial.
/// A temporary that cannot be renamed is removed.
fn publish(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let n = NEXT_TEMP.fetch_add(1, Ordering::Relaxed);
    let mut temp = path.as_os_str().to_owned();
    temp.push(format!(".{}-{n}.tmp", std::process::id()));
    let temp = PathBuf::from(temp);
    std::fs::write(&temp, bytes)?;
    let renamed = rename_over(&temp, path);
    if renamed.is_err() {
        let _ = std::fs::remove_file(&temp);
    }
    renamed
}

/// Renames `from` over `to`. Windows refuses to replace a file another process holds open without
/// delete sharing -- a virus scanner or indexer reading a file just written -- and the holder
/// lets go within moments, so the rename is retried for a bounded time before the error stands.
fn rename_over(from: &Path, to: &Path) -> io::Result<()> {
    let mut delay = Duration::from_millis(5);
    let mut waited = Duration::ZERO;
    loop {
        match std::fs::rename(from, to) {
            Err(error) if is_held(&error) && waited < RENAME_PATIENCE => {
                #[expect(
                    clippy::disallowed_methods,
                    reason = "another process holding the target gives no signal when it lets go, so the rename backs off and retries"
                )]
                std::thread::sleep(delay);
                waited += delay;
                delay = (delay * 2).min(Duration::from_millis(250));
            }
            result => return result,
        }
    }
}

/// How long a rename waits out another process holding its target.
const RENAME_PATIENCE: Duration = Duration::from_secs(5);

/// Whether a rename failed because another process holds its target. Windows reports that as
/// access denied or a sharing violation; elsewhere a rename is not refused for it.
fn is_held(error: &io::Error) -> bool {
    /// Windows' `ERROR_ACCESS_DENIED`.
    const ERROR_ACCESS_DENIED: i32 = 5;
    /// Windows' `ERROR_SHARING_VIOLATION`.
    const ERROR_SHARING_VIOLATION: i32 = 32;
    cfg!(windows)
        && matches!(
            error.raw_os_error(),
            Some(ERROR_ACCESS_DENIED | ERROR_SHARING_VIOLATION)
        )
}

fn config() -> Config {
    *CONFIG.get_or_init(|| {
        let config = Config::from_environment();
        report(&format!(
            "acadia durability sampling: seed={} sample={}%",
            config.seed, config.sample
        ));
        config
    })
}

fn hash(seed: u64, name: &str, ordinal: u64) -> u64 {
    let mut hash = 0xcbf29ce484222325u64;
    for byte in seed
        .to_le_bytes()
        .iter()
        .chain(name.as_bytes())
        .chain(&ordinal.to_le_bytes())
    {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(0x100000001b3);
    }
    hash ^= hash >> 30;
    hash = hash.wrapping_mul(0xbf58476d1ce4e5b9);
    hash ^= hash >> 27;
    hash = hash.wrapping_mul(0x94d049bb133111eb);
    hash ^ (hash >> 31)
}

fn choose(config: Config, name: &str, ordinal: u64) -> bool {
    config.sample == 100 || hash(config.seed, name, ordinal) % 100 < u64::from(config.sample)
}

pub(super) fn selected() -> bool {
    let config = config();
    let ordinal = ORDINAL.with(|ordinal| {
        let value = ordinal.get();
        ordinal.set(
            value
                .checked_add(1)
                .expect("durability sampling ordinal exhausted"),
        );
        value
    });
    let thread = std::thread::current();
    let name = thread
        .name()
        .map(str::to_owned)
        .unwrap_or_else(|| format!("{:?}", thread.id()));
    choose(config, &name, ordinal)
}

struct Slot;

impl Slot {
    fn take() -> Self {
        let mut stats = STATS.lock().unwrap();
        let jobs = config().jobs;
        while stats.active >= jobs {
            stats = FINISHED.wait(stats).unwrap();
        }
        stats.queued -= 1;
        stats.active += 1;
        Self
    }
}

impl Drop for Slot {
    fn drop(&mut self) {
        STATS.lock().unwrap().active -= 1;
        FINISHED.notify_one();
    }
}

fn validate(trace: &DurabilityTrace) {
    let events = trace.event_count();
    if events == 0 || trace.is_manual() {
        return;
    }
    trace.mark_manual();
    let config = config();
    let Some(tlc) = TLC.get_or_init(Tlc::for_test) else {
        assert!(
            config.sample != 100,
            "full durability trace validation requires TLC"
        );
        return;
    };
    {
        let mut stats = STATS.lock().unwrap();
        stats.queued += 1;
        stats.report("queued", &trace.source(), events);
        drop(stats);
    }
    let dir = artifact_dir().expect("create automatic durability trace artifact");
    let path = dir.join("durability.ndjson");
    trace
        .write_to(&path)
        .expect("write automatic durability trace");
    if let Some(root) = export_root()
        && automatic_bfs_alone(trace_depth(&path).expect("measure automatic durability trace"))
    {
        let exported = export(&path, &trace.source(), events, root)
            .expect("export automatic durability trace");
        std::fs::remove_dir_all(&dir).expect("remove exported automatic durability trace");
        let mut stats = STATS.lock().unwrap();
        stats.queued -= 1;
        stats.exported += 1;
        stats.report("exported", &trace.source(), events);
        drop(stats);
        report(&format!(
            "acadia durability trace {}: exported {events} events to {}",
            trace.source(),
            exported.display()
        ));
        return;
    }
    let started = Instant::now();
    let slot = Slot::take();
    STATS
        .lock()
        .unwrap()
        .report("active", &trace.source(), events);
    let validation = tlc
        .validate_durability_auto(&path)
        .expect("validate automatic durability trace");
    if validation.verdict == Verdict::Rejected {
        let mut stats = STATS.lock().unwrap();
        stats.failed += 1;
        stats.report("failed", &trace.source(), events);
        drop(stats);
        panic!(
            "acadia durability trace {} rejected; trace and TLC logs: {}",
            trace.source(),
            validation.artifact.as_deref().unwrap_or(&path).display()
        );
    }
    std::fs::remove_dir_all(&dir).expect("remove accepted automatic durability trace");
    drop(slot);
    let mut stats = STATS.lock().unwrap();
    stats.completed += 1;
    stats.report("completed", &trace.source(), events);
    drop(stats);
    report(&format!(
        "acadia durability trace {}: validated {events} events in {:?}",
        trace.source(),
        started.elapsed()
    ));
}

impl Default for MemFs {
    fn default() -> Self {
        let selected = selected();
        Self {
            inner: Arc::new(Mutex::new(Inner {
                durability: Some(DurabilityTrace::new()),
                auto_durability: selected,
                ..Inner::default()
            })),
            mode: Default::default(),
            locks: Arc::default(),
            process: AtomicU64::new(0),
        }
    }
}

impl Drop for MemFs {
    fn drop(&mut self) {
        if std::thread::panicking() || Arc::strong_count(&self.inner) != 1 {
            return;
        }
        let inner = self.tree();
        let trace = inner
            .auto_durability
            .then(|| inner.durability.clone())
            .flatten();
        drop(inner);
        if let Some(trace) = trace {
            validate(&trace);
        }
    }
}

#[cfg(test)]
mod tests;
