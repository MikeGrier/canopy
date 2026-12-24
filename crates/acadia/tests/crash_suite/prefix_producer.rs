// Copyright (c) Michael Grier.

use std::fs;
use std::path::Path;
use std::sync::Arc;
use std::time::Instant;

use acadia::model_trace::{
    RecordLogAction, RecordLogTrace, VfsDurabilityAction, VfsDurabilityTrace,
};
use acadia::{Fault, FaultOp, FaultPolicy, FaultyFs, OsFs, RecordLog, Vfs, When};

use super::{
    log_writes::{Extent, Log, Prefix},
    prefix::{Manifest, Recorded, manifest_path},
    prefix_linux::{self, Capture},
    producer::{record_op, vfs_op},
    scenarios::{self, Model, SCENARIOS, Scenario},
};

const PAGE: usize = 4096;
const FRAME_OVERHEAD: usize = 10;
const PAGE_SCENARIO: &str = "page-append";

#[derive(Clone, Copy)]
struct Counts {
    vfs_before: usize,
    vfs_after: usize,
    record_before: usize,
    record_after: usize,
}

struct CaptureResult {
    vfs: Option<VfsDurabilityTrace>,
    record: Option<RecordLogTrace>,
    counts: Vec<Counts>,
    extents: Vec<Extent>,
}

fn setting(name: &str, default: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| default.to_owned())
}

pub fn run(dir: &Path) {
    prefix_linux::available().unwrap();
    let fs = setting("ACADIA_PREFIX_FS", "both");
    let filter = std::env::var("ACADIA_PREFIX_SCENARIO").ok();
    let filesystems = match fs.as_str() {
        "ext4" => &["ext4"][..],
        "xfs" => &["xfs"][..],
        "both" => &["ext4", "xfs"][..],
        _ => panic!("unknown prefix filesystem: {fs}"),
    };
    let mut names = SCENARIOS
        .iter()
        .map(|scenario| scenario.name)
        .collect::<Vec<_>>();
    names.push(PAGE_SCENARIO);
    if let Some(filter) = filter.as_deref() {
        assert!(names.contains(&filter), "unknown prefix scenario: {filter}");
        names.retain(|name| *name == filter);
    }
    fs::create_dir_all(dir.join("traces")).unwrap();
    let started = Instant::now();
    let jobs = filesystems
        .iter()
        .flat_map(|filesystem| names.iter().map(move |name| (*filesystem, *name)))
        .collect::<Vec<_>>();
    let parallel = setting("ACADIA_PREFIX_PARALLEL", "4")
        .parse::<usize>()
        .expect("ACADIA_PREFIX_PARALLEL is a positive integer");
    assert!(parallel > 0);
    let size = jobs.len().div_ceil(parallel);
    let mut traces = Vec::new();
    std::thread::scope(|scope| {
        let mut handles = Vec::new();
        for chunk in jobs.chunks(size) {
            let dir = &dir;
            handles.push(scope.spawn(move || {
                let mut traces = Vec::new();
                for (filesystem, name) in chunk {
                    eprintln!("{filesystem} {name}: recording writes");
                    run_scenario(dir, filesystem, name, &mut traces);
                }
                traces
            }));
        }
        for handle in handles {
            traces.extend(handle.join().unwrap());
        }
    });
    let manifest = Manifest {
        kernel: fs::read_to_string("/proc/sys/kernel/osrelease")
            .unwrap()
            .trim()
            .to_owned(),
        elapsed_ms: started.elapsed().as_millis(),
        traces,
    };
    fs::write(
        manifest_path(dir),
        serde_json::to_vec_pretty(&manifest).unwrap(),
    )
    .unwrap();
    eprintln!(
        "write prefixes: {} traces; {} ms",
        manifest.traces.len(),
        manifest.elapsed_ms
    );
}

fn run_scenario(dir: &Path, filesystem: &'static str, name: &str, traces: &mut Vec<Recorded>) {
    let mut capture = Capture::new(filesystem, name).unwrap();
    let (result, baseline, end) = if name == PAGE_SCENARIO {
        page_capture(&capture)
    } else {
        let scenario = SCENARIOS
            .iter()
            .find(|scenario| scenario.name == name)
            .unwrap();
        general_capture(&capture, scenario)
    };
    capture.close().unwrap();
    let log = Log::open(&capture.log).unwrap();
    let baseline = log.mark(baseline).unwrap();
    let end = log.mark(end).unwrap();
    let expand = if name == PAGE_SCENARIO {
        Some(result.extents.as_slice())
    } else {
        None
    };
    let prefixes = log.prefixes(baseline, end, expand).unwrap();
    eprintln!("{filesystem} {name}: {} prefixes", prefixes.len());
    for (index, prefix) in prefixes.into_iter().enumerate() {
        let mut replay = capture.replay(&log, prefix).unwrap();
        let paths = if name == PAGE_SCENARIO {
            vec![capture.root.join("log")]
        } else {
            SCENARIOS
                .iter()
                .find(|scenario| scenario.name == name)
                .unwrap()
                .paths
                .iter()
                .map(|path| scenarios::path(&capture.root, path))
                .collect::<Vec<_>>()
        };
        let (vfs_count, record_count, record_safe) = counts(&log, prefix, &result, &capture);
        let stem = format!("{filesystem}-{name}-{index}");
        if let Some(trace) = &result.vfs {
            let trace = trace.prefix(vfs_count);
            trace.crash();
            trace
                .observe(&paths.iter().map(|path| path.as_path()).collect::<Vec<_>>())
                .unwrap();
            let file = format!("traces/{stem}-vfs.ndjson");
            trace.write_to(&dir.join(&file)).unwrap();
            traces.push(Recorded {
                filesystem: filesystem.into(),
                scenario: name.into(),
                prefix: index,
                sectors: prefix.sectors,
                model: Model::VfsDurability,
                file,
                raw_len: None,
                torn: false,
            });
        }
        if let Some(trace) = &result.record
            && record_safe
        {
            let trace = trace.prefix(record_count);
            trace.crash();
            let path = capture.root.join("log");
            let raw_len = match fs::metadata(&path) {
                Ok(meta) => Some(meta.len()),
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => None,
                Err(error) => panic!("could not observe raw record log: {error}"),
            };
            let os = OsFs::new();
            let reopened = RecordLog::open_with_trace(&os, &path, trace.clone()).unwrap();
            let records = reopened.records().unwrap();
            if name == PAGE_SCENARIO {
                assert!(!records.is_empty(), "the synced page baseline must survive");
                assert_eq!(records[0].len(), PAGE - 1 - FRAME_OVERHEAD);
                assert!(records.len() == 1 || records.len() == 2 && records[1] == b"PAGE");
            }
            let torn = trace.events().iter().any(|event| {
                event.seq > record_count as u64 + 1 && (matches!(&event.action, RecordLogAction::Open { status, .. } if status == "torn")
                    || matches!(&event.action, RecordLogAction::TornTail { .. }))
            });
            let file = format!("traces/{stem}-record.ndjson");
            trace.write_to(&dir.join(&file)).unwrap();
            traces.push(Recorded {
                filesystem: filesystem.into(),
                scenario: name.into(),
                prefix: index,
                sectors: prefix.sectors,
                model: Model::RecordLog,
                file,
                raw_len,
                torn,
            });
        }
        replay.cleanup().unwrap();
    }
    capture.cleanup().unwrap();
}

fn general_capture(
    capture: &Capture,
    scenario: &Scenario,
) -> (CaptureResult, &'static str, &'static str) {
    let fs = OsFs::new();
    let vfs = fs.trace_durability(&capture.root).unwrap();
    let path = capture.root.join("log");
    let policy = if scenario.name == "record-crash-prefix" {
        FaultPolicy::new().inject(FaultOp::Fsync, &path, Fault::io_error(), When::OnCall(3))
    } else {
        FaultPolicy::new()
    };
    let fs = FaultyFs::new(fs, policy);
    let mut record = (scenario.model == Model::RecordLog)
        .then(|| RecordLog::attach_shared(&fs, &path, Arc::default()));
    let mut counts = Vec::new();
    for (index, op) in scenario.ops.iter().enumerate() {
        let before = Counts {
            vfs_before: vfs.events().len(),
            vfs_after: 0,
            record_before: record.as_ref().map_or(0, |log| log.trace().events().len()),
            record_after: 0,
        };
        capture.mark(&format!("op-{index}-start")).unwrap();
        if scenario.model == Model::VfsDurability {
            vfs_op(&OsFs::new(), &capture.root, *op);
        } else {
            record_op(&fs, record.as_mut().unwrap(), &path, *op);
        }
        prefix_linux::syncfs(&capture.root).unwrap();
        capture.mark(&format!("op-{index}-end")).unwrap();
        counts.push(Counts {
            vfs_after: vfs.events().len(),
            record_after: record.as_ref().map_or(0, |log| log.trace().events().len()),
            ..before
        });
    }
    capture.mark("end").unwrap();
    (
        CaptureResult {
            vfs: Some(vfs),
            record: record.map(|log| log.trace()),
            counts,
            extents: Vec::new(),
        },
        "baseline",
        "end",
    )
}

fn page_capture(capture: &Capture) -> (CaptureResult, &'static str, &'static str) {
    let fs = OsFs::new();
    let path = capture.root.join("log");
    let log = RecordLog::open(&fs, &path).unwrap();
    let payload = vec![b'A'; PAGE - 1 - FRAME_OVERHEAD];
    log.append(&payload).unwrap();
    assert_eq!(fs.metadata(&path).unwrap().len, (PAGE - 1) as u64);
    prefix_linux::syncfs(&capture.root).unwrap();
    capture.mark("page-baseline").unwrap();
    let before = log.trace().events().len();
    capture.mark("op-0-start").unwrap();
    log.append(b"PAGE").unwrap();
    prefix_linux::syncfs(&capture.root).unwrap();
    capture.mark("op-0-end").unwrap();
    let after = log.trace().events().len();
    let extents = prefix_linux::extents(&path).unwrap();
    capture.mark("end").unwrap();
    (
        CaptureResult {
            vfs: None,
            record: Some(log.trace()),
            counts: vec![Counts {
                vfs_before: 0,
                vfs_after: 0,
                record_before: before,
                record_after: after,
            }],
            extents,
        },
        "page-baseline",
        "end",
    )
}

fn counts(
    log: &Log,
    prefix: Prefix,
    result: &CaptureResult,
    _capture: &Capture,
) -> (usize, usize, bool) {
    let mut vfs = 0;
    let mut record = 0;
    let mut safe = true;
    for (index, counts) in result.counts.iter().enumerate() {
        let start = log.mark(&format!("op-{index}-start")).unwrap();
        let end = log.mark(&format!("op-{index}-end")).unwrap();
        if prefix.end <= start {
            break;
        }
        if prefix.end > end {
            vfs = counts.vfs_after;
            record = counts.record_after;
            safe = true;
        } else {
            vfs = attempted_vfs(result.vfs.as_ref(), counts.vfs_before, counts.vfs_after);
            record = attempted_record(
                result.record.as_ref(),
                counts.record_before,
                counts.record_after,
            );
            safe = if let Some(trace) = &result.record {
                let actions = trace.events();
                !actions[counts.record_before..counts.record_after]
                    .iter()
                    .any(|event| {
                        matches!(
                            event.action,
                            RecordLogAction::Open { .. }
                                | RecordLogAction::Clear { .. }
                                | RecordLogAction::Cut { .. }
                        )
                    })
            } else {
                true
            };
            break;
        }
    }
    if result.vfs.is_none() && result.counts.len() == 1 {
        record = if prefix.end <= log.mark("op-0-start").unwrap() {
            result.counts[0].record_before
        } else {
            record
        };
    }
    (vfs, record, safe)
}

fn attempted_vfs(trace: Option<&VfsDurabilityTrace>, before: usize, after: usize) -> usize {
    let Some(trace) = trace else {
        return 0;
    };
    let events = trace.events();
    (before..after)
        .find(|index| {
            matches!(
                events[*index].action,
                VfsDurabilityAction::SyncFile { .. } | VfsDurabilityAction::SyncDir { .. }
            )
        })
        .unwrap_or(after)
}

fn attempted_record(trace: Option<&RecordLogTrace>, before: usize, after: usize) -> usize {
    let Some(trace) = trace else {
        return 0;
    };
    let events = trace.events();
    (before..after)
        .find(|index| {
            matches!(
                events[*index].action,
                RecordLogAction::SyncCreate { .. }
                    | RecordLogAction::SyncCut { .. }
                    | RecordLogAction::SyncAppend { .. }
                    | RecordLogAction::SyncClear { .. }
                    | RecordLogAction::Sync { .. }
            )
        })
        .unwrap_or(after)
}
