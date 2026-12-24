// Copyright (c) Michael Grier.

use std::fs;
use std::path::Path;
use std::sync::Arc;
use std::time::Instant;

use acadia::{Fault, FaultOp, FaultPolicy, FaultyFs, OsFs, RecordLog, Vfs, When};

use super::{
    Manifest, Recorded, linux, manifest_path,
    scenarios::{self, Model, Op, Point, SCENARIOS},
};

fn setting(name: &str, default: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| default.to_owned())
}

pub fn run(dir: &Path) {
    linux::available().unwrap();
    let fs = setting("ACADIA_CRASH_FS", "both");
    let scenario = std::env::var("ACADIA_CRASH_SCENARIO").ok();
    let seed = setting("ACADIA_CRASH_SEED", "1")
        .parse::<u64>()
        .expect("ACADIA_CRASH_SEED must be an integer");
    let sample = setting("ACADIA_CRASH_SAMPLE", "0")
        .parse::<usize>()
        .expect("ACADIA_CRASH_SAMPLE must be a nonnegative integer");
    let points = scenarios::points(&fs, scenario.as_deref());
    let total = points.len();
    let points = scenarios::select(points, seed, sample);
    fs::create_dir_all(dir.join("traces")).unwrap();
    let started = Instant::now();
    let mut traces = Vec::new();
    for point in &points {
        let scenario = SCENARIOS[point.scenario];
        let file = format!(
            "traces/{}-{}-{}.ndjson",
            point.filesystem, scenario.name, point.boundary
        );
        let output = dir.join(&file);
        eprintln!(
            "{} {} boundary {} / {}",
            point.filesystem,
            scenario.name,
            point.boundary,
            scenario.ops.len()
        );
        run_point(*point, &output);
        traces.push(Recorded {
            filesystem: point.filesystem.into(),
            scenario: scenario.name.into(),
            boundary: point.boundary,
            operation: if point.boundary == 0 {
                "start"
            } else {
                scenario.ops[point.boundary - 1].name()
            }
            .into(),
            model: scenario.model,
            file,
        });
    }
    let manifest = Manifest {
        kernel: fs::read_to_string("/proc/sys/kernel/osrelease")
            .unwrap()
            .trim()
            .to_owned(),
        seed,
        sample,
        total,
        elapsed_ms: started.elapsed().as_millis(),
        traces,
    };
    fs::write(
        manifest_path(dir),
        serde_json::to_vec_pretty(&manifest).unwrap(),
    )
    .unwrap();
    eprintln!(
        "crash suite: {} / {} boundaries; seed {seed}; {} ms",
        manifest.traces.len(),
        manifest.total,
        manifest.elapsed_ms
    );
}

fn run_point(point: Point, output: &Path) {
    let scenario = SCENARIOS[point.scenario];
    let mut fixture = linux::Fixture::new(point.filesystem).unwrap();
    if scenario.model == Model::VfsDurability {
        let fs = OsFs::new();
        let trace = fs.trace_durability(&fixture.root).unwrap();
        for op in &scenario.ops[..point.boundary] {
            vfs_op(&fs, &fixture.root, *op);
        }
        fixture.crash().unwrap();
        trace.crash();
        let paths = scenario
            .paths
            .iter()
            .map(|name| scenarios::path(&fixture.root, name))
            .collect::<Vec<_>>();
        if scenario.name == "truncate-known-prefix" && point.boundary >= 3 {
            // Leave the file unobserved at the crash so the contract can select an indeterminate tail.
            trace.observe(&[&fixture.root]).unwrap();
            let file = fixture.root.join("file");
            let actual = fs::read(&file).unwrap();
            assert!(actual == b"A" || actual == b"AB", "{:?}", actual);
            vfs_op(&fs, &fixture.root, Op::Truncate("file", 1));
            fs.fsync(&file).unwrap();
            trace.observe(&[&fixture.root, &file]).unwrap();
            assert_eq!(fs::read(&file).unwrap(), b"A");
        } else {
            trace
                .observe(&paths.iter().map(|path| path.as_path()).collect::<Vec<_>>())
                .unwrap();
        }
        check_vfs(&fs, &fixture.root, scenario.name, point.boundary);
        trace.write_to(output).unwrap();
    } else {
        let path = fixture.root.join("log");
        let policy = if scenario.name == "record-crash-prefix" {
            FaultPolicy::new().inject(FaultOp::Fsync, &path, Fault::io_error(), When::OnCall(3))
        } else {
            FaultPolicy::new()
        };
        let fs = FaultyFs::new(OsFs::new(), policy);
        let mut log = RecordLog::attach_shared(&fs, &path, Arc::default());
        let trace = log.trace();
        for op in &scenario.ops[..point.boundary] {
            record_op(&fs, &mut log, &path, *op);
        }
        fixture.crash().unwrap();
        trace.crash();
        check_record_before_open(&path, scenario.name, point.boundary);
        let reopened = RecordLog::open_with_trace(&fs, &path, trace.clone()).unwrap();
        let records = reopened.records().unwrap();
        check_record_after_open(&records, scenario.name, point.boundary);
        trace.write_to(output).unwrap();
    }
    fixture.cleanup().unwrap();
}

pub(super) fn vfs_op(fs: &OsFs, root: &Path, op: Op) {
    match op {
        Op::Write(name, bytes) => fs.write(&scenarios::path(root, name), bytes).unwrap(),
        Op::Append(name, bytes) => fs.append(&scenarios::path(root, name), bytes).unwrap(),
        Op::Truncate(name, len) => fs.truncate(&scenarios::path(root, name), len).unwrap(),
        Op::SyncFile(name) | Op::SyncDir(name) => fs.fsync(&scenarios::path(root, name)).unwrap(),
        Op::Move(from, to) => fs
            .rename(&scenarios::path(root, from), &scenarios::path(root, to))
            .unwrap(),
        Op::Publish(name, bytes) => fs.publish_new(&scenarios::path(root, name), bytes).unwrap(),
        _ => panic!("unexpected Vfs crash operation: {op:?}"),
    }
}

pub(super) fn record_op<'fs>(fs: &'fs dyn Vfs, log: &mut RecordLog<'fs>, path: &Path, op: Op) {
    match op {
        Op::Open | Op::Reopen => *log = RecordLog::open_with_trace(fs, path, log.trace()).unwrap(),
        Op::RecordAppend(bytes) => log.append(bytes).unwrap(),
        Op::RecordAppendUnsynced(bytes) => assert!(log.append(bytes).is_err()),
        Op::ExternalTorn => fs.append(path, b"00000000 A\n").unwrap(),
        Op::Records => {
            log.records().unwrap();
        }
        Op::Clear => log.clear().unwrap(),
        Op::SyncExisting => log.sync().unwrap(),
        _ => panic!("unexpected record crash operation: {op:?}"),
    }
}

fn check_vfs(fs: &OsFs, root: &Path, scenario: &str, boundary: usize) {
    match scenario {
        "synced-file-survives" if boundary == 3 => {
            assert_eq!(fs.read(&root.join("file")).unwrap(), b"A")
        }
        "synced-file-survives" if boundary >= 5 => {
            assert_eq!(fs.read(&root.join("file")).unwrap(), b"B")
        }
        "rename-atomic" if boundary >= 5 => {
            assert!(matches!(
                fs.read(&root.join("to")).unwrap().as_slice(),
                b"A" | b"B"
            ));
            if fs.exists(&root.join("from")).unwrap() {
                assert_eq!(fs.read(&root.join("from")).unwrap(), b"A");
            }
        }
        "append-keeps-synced-prefix" if boundary >= 3 => {
            let bytes = fs.read(&root.join("file")).unwrap();
            assert!(
                bytes == b"A" || bytes == b"AB" || bytes == b"ABC",
                "{bytes:?}"
            );
            if boundary >= 6 {
                assert_eq!(bytes, b"ABC");
            }
        }
        "publication-bytes-durable" if boundary >= 1 => {
            let target = root.join("published");
            if boundary >= 2 || fs.exists(&target).unwrap() {
                assert_eq!(fs.read(&target).unwrap(), b"D");
            }
        }
        _ => {}
    }
}

fn check_record_before_open(path: &Path, scenario: &str, boundary: usize) {
    let a = b"e16dcdee A\n";
    let b = b"f23d3e1a B\n";
    match scenario {
        "record-open-names-file" if boundary >= 1 => assert_eq!(fs::read(path).unwrap(), b""),
        "record-clear-durable" if boundary == 3 || boundary == 4 => {
            assert_eq!(fs::read(path).unwrap(), b"")
        }
        "record-crash-prefix" if boundary >= 2 => {
            let bytes = fs::read(path).unwrap();
            assert!(bytes.starts_with(a), "{bytes:?}");
            assert!(b.starts_with(&bytes[a.len()..]), "{bytes:?}");
        }
        "record-torn-tail-recognized" | "record-open-cuts-torn" if boundary >= 2 => {
            let bytes = fs::read(path).unwrap();
            assert!(bytes.starts_with(a), "{bytes:?}");
            if scenario == "record-open-cuts-torn" && boundary >= 4 {
                assert_eq!(bytes, a);
            }
        }
        _ => {}
    }
}

fn check_record_after_open(records: &[Vec<u8>], scenario: &str, boundary: usize) {
    match scenario {
        "record-open-names-file" => assert!(records.is_empty()),
        "record-clear-durable" if boundary == 3 || boundary == 4 => assert!(records.is_empty()),
        "record-crash-prefix" if boundary >= 2 => {
            assert_eq!(records[0], b"A");
            assert!(records.len() == 1 || records.len() == 2 && records[1] == b"B");
        }
        "record-torn-tail-recognized" | "record-open-cuts-torn" if boundary >= 2 => {
            assert_eq!(records, [b"A".to_vec()])
        }
        _ => {}
    }
}
