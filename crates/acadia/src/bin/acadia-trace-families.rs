// Copyright (c) Michael Grier.

//! Groups exported durability traces into families that share a history, and writes each family as
//! one tree trace for a single TLC check.
//!
//! Usage: `acadia-trace-families --shared <events> --out <dir> <list>`, where `<list>` names one
//! trace file per line. Traces whose first `<events>` events are the same history form a family;
//! shorter traces can share at least three quarters of the shortest, or 20 events if larger.
//! each family's tree is written to `<dir>` under a name digesting its members' file names, so the
//! same members always make the same file. One JSON record per family is written to standard
//! output: the tree's path, its members' paths in the order listed, the 1-based event at which each
//! member ends, the tree's event count and its depth. A trace in no family is not mentioned.

use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use acadia::model_trace::family;
use sha2::{Digest, Sha256};

struct Arguments {
    shared: usize,
    out: PathBuf,
    list: PathBuf,
}

fn arguments() -> Result<Arguments, String> {
    let usage = "usage: acadia-trace-families --shared <events> --out <dir> <list>";
    let mut shared = None;
    let mut out = None;
    let mut list = None;
    let mut given = std::env::args_os().skip(1);
    while let Some(argument) = given.next() {
        match argument.to_str() {
            Some("--shared") => {
                let value = given.next().ok_or(usage)?;
                shared = Some(
                    value
                        .to_str()
                        .and_then(|text| text.parse().ok())
                        .ok_or_else(|| format!("--shared is not a count: {value:?}"))?,
                );
            }
            Some("--out") => out = Some(PathBuf::from(given.next().ok_or(usage)?)),
            _ if list.is_none() => list = Some(PathBuf::from(argument)),
            _ => return Err(usage.into()),
        }
    }
    Ok(Arguments {
        shared: shared.ok_or(usage)?,
        out: out.ok_or(usage)?,
        list: list.ok_or(usage)?,
    })
}

fn read(path: &Path) -> Result<String, String> {
    std::fs::read_to_string(path)
        .map_err(|error| format!("cannot read {}: {error}", path.display()))
}

fn name(members: &[&Path]) -> String {
    let mut digest = Sha256::new();
    for member in members {
        digest.update(member.file_name().unwrap_or_default().as_encoded_bytes());
        digest.update(b"\n");
    }
    let digest = digest.finalize();
    let hex: String = digest[..8]
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect();
    format!("family-{hex}")
}

fn run(out: &mut impl Write) -> Result<(), String> {
    let arguments = arguments()?;
    let traces: Vec<PathBuf> = read(&arguments.list)?
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty())
        .map(PathBuf::from)
        .collect();
    let texts = traces
        .iter()
        .map(|path| read(path))
        .collect::<Result<Vec<_>, _>>()?;
    let borrowed: Vec<&str> = texts.iter().map(String::as_str).collect();
    let groups = family::group(&borrowed, arguments.shared)?;
    std::fs::create_dir_all(&arguments.out)
        .map_err(|error| format!("cannot create {}: {error}", arguments.out.display()))?;
    for members in groups {
        let paths: Vec<&Path> = members
            .iter()
            .map(|&index| traces[index].as_path())
            .collect();
        let merged = family::merge(
            &members
                .iter()
                .map(|&index| borrowed[index])
                .collect::<Vec<_>>(),
        )
        .map_err(|error| format!("cannot merge {paths:?}: {error}"))?;
        let name = name(&paths);
        let tree = arguments.out.join(format!("{name}.ndjson"));
        std::fs::write(&tree, &merged.text)
            .map_err(|error| format!("cannot write {}: {error}", tree.display()))?;
        let record = serde_json::json!({
            "family": name,
            "trace": tree,
            "members": paths,
            "ends": merged.ends,
            "events": merged.events,
            "depth": merged.depth,
        });
        writeln!(out, "{record}").map_err(|error| format!("cannot write a record: {error}"))?;
    }
    Ok(())
}

fn main() -> ExitCode {
    let mut stdout = std::io::stdout().lock();
    match run(&mut stdout) {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            drop(stdout);
            let _ = writeln!(std::io::stderr(), "acadia-trace-families: {error}");
            ExitCode::FAILURE
        }
    }
}
