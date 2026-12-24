// Copyright (c) Michael Grier.

use std::path::{Path, PathBuf};

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum Model {
    VfsDurability,
    RecordLog,
}

#[derive(Clone, Copy, Debug)]
pub enum Op {
    Write(&'static str, &'static [u8]),
    Append(&'static str, &'static [u8]),
    Truncate(&'static str, u64),
    SyncFile(&'static str),
    SyncDir(&'static str),
    Move(&'static str, &'static str),
    Publish(&'static str, &'static [u8]),
    Open,
    RecordAppend(&'static [u8]),
    RecordAppendUnsynced(&'static [u8]),
    ExternalTorn,
    Records,
    Reopen,
    Clear,
    SyncExisting,
}

impl Op {
    pub fn name(self) -> &'static str {
        match self {
            Self::Write(..) => "write",
            Self::Append(..) => "append",
            Self::Truncate(..) => "truncate",
            Self::SyncFile(..) => "sync-file",
            Self::SyncDir(..) => "sync-dir",
            Self::Move(..) => "rename",
            Self::Publish(..) => "publish",
            Self::Open => "open",
            Self::RecordAppend(..) => "append-record",
            Self::RecordAppendUnsynced(..) => "append-unsynced",
            Self::ExternalTorn => "external-torn",
            Self::Records => "records",
            Self::Reopen => "reopen",
            Self::Clear => "clear",
            Self::SyncExisting => "sync-existing",
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Scenario {
    pub name: &'static str,
    pub model: Model,
    pub paths: &'static [&'static str],
    pub ops: &'static [Op],
}

pub const SCENARIOS: &[Scenario] = &[
    Scenario {
        name: "synced-file-survives",
        model: Model::VfsDurability,
        paths: &[".", "file"],
        ops: &[
            Op::Write("file", b"A"),
            Op::SyncFile("file"),
            Op::SyncDir("."),
            Op::Write("file", b"B"),
            Op::SyncFile("file"),
            Op::SyncDir("."),
        ],
    },
    Scenario {
        name: "rename-atomic",
        model: Model::VfsDurability,
        paths: &[".", "from", "to"],
        ops: &[
            Op::Write("from", b"A"),
            Op::SyncFile("from"),
            Op::Write("to", b"B"),
            Op::SyncFile("to"),
            Op::SyncDir("."),
            Op::Move("from", "to"),
            Op::SyncDir("."),
        ],
    },
    Scenario {
        name: "append-keeps-synced-prefix",
        model: Model::VfsDurability,
        paths: &[".", "file"],
        ops: &[
            Op::Write("file", b"A"),
            Op::SyncFile("file"),
            Op::SyncDir("."),
            Op::Append("file", b"B"),
            Op::Append("file", b"C"),
            Op::SyncFile("file"),
        ],
    },
    Scenario {
        name: "truncate-known-prefix",
        model: Model::VfsDurability,
        paths: &[".", "file"],
        ops: &[
            Op::Write("file", b"A"),
            Op::SyncFile("file"),
            Op::SyncDir("."),
            Op::Append("file", b"B"),
            Op::SyncFile("file"),
        ],
    },
    Scenario {
        name: "publication-bytes-durable",
        model: Model::VfsDurability,
        paths: &[".", "published"],
        ops: &[Op::Publish("published", b"D"), Op::SyncDir(".")],
    },
    Scenario {
        name: "record-crash-prefix",
        model: Model::RecordLog,
        paths: &["log"],
        ops: &[
            Op::Open,
            Op::RecordAppend(b"A"),
            Op::RecordAppendUnsynced(b"B"),
            Op::Records,
        ],
    },
    Scenario {
        name: "record-torn-tail-recognized",
        model: Model::RecordLog,
        paths: &["log"],
        ops: &[
            Op::Open,
            Op::RecordAppend(b"A"),
            Op::ExternalTorn,
            Op::Records,
            Op::Records,
        ],
    },
    Scenario {
        name: "record-open-cuts-torn",
        model: Model::RecordLog,
        paths: &["log"],
        ops: &[
            Op::Open,
            Op::RecordAppend(b"A"),
            Op::ExternalTorn,
            Op::Reopen,
            Op::Records,
        ],
    },
    Scenario {
        name: "record-open-names-file",
        model: Model::RecordLog,
        paths: &["log"],
        ops: &[Op::Open, Op::SyncExisting],
    },
    Scenario {
        name: "record-clear-durable",
        model: Model::RecordLog,
        paths: &["log"],
        ops: &[
            Op::Open,
            Op::RecordAppend(b"A"),
            Op::Clear,
            Op::Records,
            Op::RecordAppend(b"B"),
        ],
    },
];

pub fn path(root: &Path, name: &str) -> PathBuf {
    if name == "." {
        root.to_path_buf()
    } else {
        root.join(name)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize)]
pub struct Point {
    pub filesystem: &'static str,
    pub scenario: usize,
    pub boundary: usize,
}

pub fn points(filesystem: &str, scenario: Option<&str>) -> Vec<Point> {
    let filesystems = match filesystem {
        "ext4" => &["ext4"][..],
        "xfs" => &["xfs"][..],
        "both" => &["ext4", "xfs"][..],
        _ => panic!("unknown crash filesystem: {filesystem}"),
    };
    let mut points = Vec::new();
    for &filesystem in filesystems {
        for (index, scenario_info) in SCENARIOS.iter().enumerate() {
            if scenario.is_some_and(|name| name != scenario_info.name) {
                continue;
            }
            for boundary in 0..=scenario_info.ops.len() {
                points.push(Point {
                    filesystem,
                    scenario: index,
                    boundary,
                });
            }
        }
    }
    if scenario.is_some() {
        assert!(!points.is_empty(), "unknown crash scenario: {scenario:?}");
    }
    points
}

pub fn select(mut points: Vec<Point>, seed: u64, sample: usize) -> Vec<Point> {
    if sample == 0 || sample >= points.len() {
        return points;
    }
    for i in (1..points.len()).rev() {
        let j = (random(seed, i as u64) % (i as u64 + 1)) as usize;
        points.swap(i, j);
    }
    points.truncate(sample);
    points.sort_by_key(|point| (point.filesystem, point.scenario, point.boundary));
    points
}

fn random(seed: u64, i: u64) -> u64 {
    let mut value = seed.wrapping_add(i.wrapping_add(0x9e3779b97f4a7c15));
    value = (value ^ (value >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
    value = (value ^ (value >> 27)).wrapping_mul(0x94d049bb133111eb);
    value ^ (value >> 31)
}
