// Copyright (c) Michael Grier.

use std::path::{Path, PathBuf};

use super::{
    runner::{Tlc, Verdict},
    scenarios::Model,
};

#[derive(Debug, serde::Serialize, serde::Deserialize)]
pub struct Recorded {
    pub filesystem: String,
    pub scenario: String,
    pub prefix: usize,
    pub sectors: Option<u64>,
    pub model: Model,
    pub file: String,
    pub raw_len: Option<u64>,
    pub torn: bool,
}

#[derive(Debug, serde::Serialize, serde::Deserialize)]
pub struct Manifest {
    pub kernel: String,
    pub elapsed_ms: u128,
    pub traces: Vec<Recorded>,
}

pub fn manifest_path(dir: &Path) -> PathBuf {
    dir.join("manifest.json")
}

pub fn replay(dir: &Path) {
    let manifest: Manifest =
        serde_json::from_slice(&std::fs::read(manifest_path(dir)).unwrap()).unwrap();
    assert!(
        !manifest.traces.is_empty(),
        "prefix manifest contains no traces"
    );
    let parallel = std::env::var("ACADIA_CRASH_PARALLEL")
        .ok()
        .map(|value| {
            value
                .parse::<usize>()
                .expect("ACADIA_CRASH_PARALLEL is a positive integer")
        })
        .unwrap_or(4);
    assert!(parallel > 0);
    let tlc = Tlc::for_test().expect("TLC is required to replay write prefixes");
    let size = manifest.traces.len().div_ceil(parallel);
    std::thread::scope(|scope| {
        for entries in manifest.traces.chunks(size) {
            let tlc = &tlc;
            let dir = &dir;
            scope.spawn(move || {
                for entry in entries {
                    let path = dir.join(&entry.file);
                    assert!(path.is_file(), "missing prefix trace {}", path.display());
                    let result = match entry.model {
                        Model::VfsDurability => tlc.validate_vfs_durability(&path),
                        Model::RecordLog => tlc.validate_record_log(&path),
                    }
                    .unwrap_or_else(|error| {
                        panic!(
                            "{} {} prefix {} sectors {:?}: {error}",
                            entry.filesystem, entry.scenario, entry.prefix, entry.sectors
                        )
                    });
                    assert_eq!(
                        result.verdict,
                        Verdict::Accepted,
                        "{} {} prefix {} sectors {:?}: {}",
                        entry.filesystem,
                        entry.scenario,
                        entry.prefix,
                        entry.sectors,
                        result.output
                    );
                }
            });
        }
    });
}
