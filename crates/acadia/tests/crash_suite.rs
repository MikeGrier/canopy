// Copyright (c) Michael Grier.

#![cfg(feature = "model-trace")]

use std::path::{Path, PathBuf};

#[cfg(target_os = "linux")]
#[path = "crash_suite/linux.rs"]
mod linux;
#[cfg(target_os = "linux")]
#[path = "crash_suite/log_writes.rs"]
mod log_writes;
#[path = "crash_suite/prefix.rs"]
mod prefix;
#[cfg(target_os = "linux")]
#[path = "crash_suite/prefix_linux.rs"]
mod prefix_linux;
#[cfg(target_os = "linux")]
#[path = "crash_suite/prefix_producer.rs"]
mod prefix_producer;
#[cfg(target_os = "linux")]
#[path = "crash_suite/producer.rs"]
mod producer;
#[allow(dead_code)]
#[path = "../src/tests/lock_trace_validation.rs"]
mod runner;
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
#[path = "crash_suite/scenarios.rs"]
mod scenarios;

use runner::{Tlc, Verdict, directory};
use scenarios::Model;

#[derive(Debug, serde::Serialize, serde::Deserialize)]
struct Recorded {
    filesystem: String,
    scenario: String,
    boundary: usize,
    operation: String,
    model: Model,
    file: String,
}

#[derive(Debug, serde::Serialize, serde::Deserialize)]
struct Manifest {
    kernel: String,
    seed: u64,
    sample: usize,
    total: usize,
    elapsed_ms: u128,
    traces: Vec<Recorded>,
}

fn manifest_path(dir: &Path) -> PathBuf {
    dir.join("manifest.json")
}

#[test]
fn crash_catalog_covers_each_contract_rule_and_boundary() {
    let points = scenarios::points("both", None);
    assert_eq!(scenarios::SCENARIOS.len(), 10);
    assert_eq!(
        points
            .iter()
            .filter(|point| point.filesystem == "ext4")
            .count(),
        points
            .iter()
            .filter(|point| point.filesystem == "xfs")
            .count()
    );
    for (index, scenario) in scenarios::SCENARIOS.iter().enumerate() {
        let boundaries = points
            .iter()
            .filter(|point| point.filesystem == "ext4" && point.scenario == index)
            .map(|point| point.boundary)
            .collect::<Vec<_>>();
        assert_eq!(
            boundaries,
            (0..=scenario.ops.len()).collect::<Vec<_>>(),
            "{}",
            scenario.name
        );
    }
    assert!(
        scenarios::SCENARIOS
            .iter()
            .all(|scenario| !scenario.paths.is_empty() && !scenario.ops.is_empty())
    );
}

#[test]
fn crash_selection_is_seeded_and_reproducible() {
    let all = scenarios::points("both", None);
    assert_eq!(scenarios::select(all.clone(), 7, 0), all);
    assert_eq!(scenarios::select(all.clone(), 7, all.len()), all);
    let a = scenarios::select(all.clone(), 7, 11);
    assert_eq!(a, scenarios::select(all.clone(), 7, 11));
    assert_ne!(a, scenarios::select(all, 8, 11));
    assert_eq!(a.len(), 11);
    assert!(
        a.iter()
            .all(|point| point.boundary <= scenarios::SCENARIOS[point.scenario].ops.len())
    );
}

#[test]
fn crash_suite() {
    #[cfg(target_os = "linux")]
    if let Some(dir) = directory("ACADIA_CRASH_DIR") {
        producer::run(&dir);
        return;
    }
    eprintln!(
        "SKIPPED: set ACADIA_CRASH_DIR on Linux as root, or use tools/run-acadia-crash-suite.ps1"
    );
}

#[test]
fn prefix_suite() {
    #[cfg(target_os = "linux")]
    if let Some(dir) = directory("ACADIA_PREFIX_DIR") {
        prefix_producer::run(&dir);
        return;
    }
    eprintln!(
        "SKIPPED: set ACADIA_PREFIX_DIR on Linux as root, or use tools/run-acadia-crash-suite.ps1 -Prefixes"
    );
}

#[test]
fn replay_prefix_suite() {
    let Some(dir) = directory("ACADIA_PREFIX_REPLAY_DIR") else {
        eprintln!("SKIPPED: set ACADIA_PREFIX_REPLAY_DIR to a completed write-prefix recording");
        return;
    };
    prefix::replay(&dir);
}

#[test]
fn replay_crash_suite() {
    let Some(dir) = directory("ACADIA_CRASH_REPLAY_DIR") else {
        eprintln!("SKIPPED: set ACADIA_CRASH_REPLAY_DIR to a completed crash recording");
        return;
    };
    let manifest: Manifest =
        serde_json::from_slice(&std::fs::read(manifest_path(&dir)).unwrap()).unwrap();
    assert!(
        !manifest.traces.is_empty(),
        "crash manifest contains no traces"
    );
    assert_eq!(
        manifest.traces.len(),
        if manifest.sample == 0 {
            manifest.total
        } else {
            manifest.sample.min(manifest.total)
        }
    );
    let parallel = std::env::var("ACADIA_CRASH_PARALLEL")
        .ok()
        .map(|value| {
            value
                .parse::<usize>()
                .expect("ACADIA_CRASH_PARALLEL is a positive integer")
        })
        .unwrap_or(4);
    assert!(parallel > 0, "ACADIA_CRASH_PARALLEL must be positive");
    let tlc = Tlc::for_test().expect("TLC is required to replay the crash suite");
    let size = manifest.traces.len().div_ceil(parallel);
    std::thread::scope(|scope| {
        for entries in manifest.traces.chunks(size) {
            let tlc = &tlc;
            let dir = &dir;
            scope.spawn(move || {
                for entry in entries {
                    let path = dir.join(&entry.file);
                    assert!(path.is_file(), "missing crash trace {}", path.display());
                    let result = match entry.model {
                        Model::VfsDurability => tlc.validate_vfs_durability(&path),
                        Model::RecordLog => tlc.validate_record_log(&path),
                    }
                    .unwrap_or_else(|error| {
                        panic!(
                            "{} {} boundary {}: {error}",
                            entry.filesystem, entry.scenario, entry.boundary
                        )
                    });
                    assert_eq!(
                        result.verdict,
                        Verdict::Accepted,
                        "{} {} boundary {}: {}",
                        entry.filesystem,
                        entry.scenario,
                        entry.boundary,
                        result.output
                    );
                }
            });
        }
    });
}
