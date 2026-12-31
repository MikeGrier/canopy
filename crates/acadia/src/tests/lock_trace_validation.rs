// Copyright (c) Michael Grier.

//! The Rust-side TLC runner; a rejected trace and its TLC log are kept for diagnosis.

use std::collections::BTreeMap;
use std::ffi::{OsStr, OsString};
use std::io::{self, BufRead, Read};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicU64, Ordering};

use sha2::{Digest, Sha256};

const PIN: &str = include_str!("../../../../tools/lib/tlc-toolchain.json");
static NEXT_ARTIFACT: AtomicU64 = AtomicU64::new(0);
const MAX_DFS_EVENTS: i32 = 32;
const AUTO_DFS_EVENTS: i32 = 8;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Model {
    BoundedLock,
    WaiterQueue,
    MemFsDurability,
    VfsDurability,
    RecordLog,
}

impl Model {
    fn spec(self) -> &'static str {
        match self {
            Self::BoundedLock => "BoundedLockTrace.tla",
            Self::WaiterQueue => "WaiterQueueTrace.tla",
            Self::MemFsDurability => "MemFsDurabilityTrace.tla",
            Self::VfsDurability => "VfsDurabilityTrace.tla",
            Self::RecordLog => "RecordLogTrace.tla",
        }
    }
}

#[derive(serde::Deserialize)]
pub(super) struct Pin {
    #[serde(rename = "downloadUrl")]
    pub(super) url: String,
    pub(super) sha256: String,
}

#[derive(Debug)]
pub(super) enum Availability {
    Ready(Tlc),
    Missing(String),
}

#[derive(Clone, Debug)]
pub(super) struct Tlc {
    java: OsString,
    jar: PathBuf,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Verdict {
    Accepted,
    Rejected,
}

#[derive(Debug, PartialEq, Eq)]
pub(super) enum Search {
    Complete,
    Exhausted,
}

#[derive(Debug)]
pub(super) struct Validation {
    pub(super) verdict: Verdict,
    pub(super) artifact: Option<PathBuf>,
    pub(super) output: String,
}

/// What checking a family found: each member's validation, in the order given, and how many events
/// the merged tree holds. The family items serve the library's tests, not every target that
/// includes this file.
#[allow(dead_code)]
#[derive(Debug)]
pub(super) struct FamilyValidation {
    pub(super) members: Vec<Validation>,
    pub(super) events: usize,
}

fn report(message: &str) {
    eprintln!("{message}");
}

pub(super) fn missing(required: bool, reason: &str) -> Result<(), String> {
    if required {
        Err(format!("TLC validation required: {reason}"))
    } else {
        report(&format!("SKIPPED: TLC validation unavailable: {reason}"));
        Ok(())
    }
}

pub(super) fn pin() -> Pin {
    serde_json::from_str(PIN).expect("the shared TLC pin is valid JSON")
}

fn spec_dir() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("spec")
}

pub(super) fn artifact_root() -> PathBuf {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(Path::parent)
        .expect("the crate lives beneath the repository root");
    let target = std::env::var_os("CARGO_TARGET_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| repo.join("target"));
    let target = if target.is_absolute() {
        target
    } else {
        repo.join(target)
    };
    target.join("acadia-model-traces")
}

pub(super) fn directory(name: &str) -> Option<PathBuf> {
    std::env::var_os(name).map(|value| {
        assert!(!value.is_empty(), "{name} must not be empty");
        PathBuf::from(value)
    })
}

pub(super) fn artifact_dir() -> io::Result<PathBuf> {
    let root = artifact_root();
    std::fs::create_dir_all(&root)?;
    loop {
        let n = NEXT_ARTIFACT.fetch_add(1, Ordering::AcqRel);
        let dir = root.join(format!("{}-{n}", std::process::id()));
        match std::fs::create_dir(&dir) {
            Ok(()) => return Ok(dir),
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {}
            Err(error) => return Err(error),
        }
    }
}

fn absolute(path: &Path) -> io::Result<PathBuf> {
    if path.is_absolute() {
        Ok(path.to_path_buf())
    } else {
        Ok(std::env::current_dir()?.join(path))
    }
}

pub(super) fn java_available(java: &OsStr) -> Result<bool, String> {
    match Command::new(java).arg("-version").output() {
        Ok(output) if output.status.success() => Ok(true),
        Ok(output) => Err(format!(
            "java -version failed: {}",
            String::from_utf8_lossy(&output.stderr)
        )),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(false),
        Err(error) => Err(format!("could not start java: {error}")),
    }
}

fn jar_digest(jar: &Path) -> Result<Option<String>, String> {
    let mut file = match std::fs::File::open(jar) {
        Ok(file) => file,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(format!("could not open {}: {error}", jar.display())),
    };
    let mut hash = Sha256::new();
    let mut bytes = [0; 64 * 1024];
    loop {
        let n = file
            .read(&mut bytes)
            .map_err(|error| format!("could not read {}: {error}", jar.display()))?;
        if n == 0 {
            break;
        }
        hash.update(&bytes[..n]);
    }
    Ok(Some(
        hash.finalize()
            .iter()
            .map(|byte| format!("{byte:02x}"))
            .collect(),
    ))
}

fn verify_jar(jar: &Path) -> Result<bool, String> {
    let Some(actual) = jar_digest(jar)? else {
        return Ok(false);
    };
    let pin = pin();
    if actual.eq_ignore_ascii_case(&pin.sha256) {
        Ok(true)
    } else {
        Err(format!(
            "tla2tools.jar SHA-256 at {} is {actual}; expected {} from {}",
            jar.display(),
            pin.sha256,
            pin.url
        ))
    }
}

impl Tlc {
    pub(super) fn locate(
        java: Option<&OsStr>,
        jar: Option<&OsStr>,
        profile: Option<&OsStr>,
        home: Option<&OsStr>,
    ) -> Result<Availability, String> {
        let jar = if let Some(jar) = jar {
            absolute(Path::new(jar))
                .map_err(|error| format!("could not resolve TLC jar: {error}"))?
        } else {
            let Some(home) = profile.or(home) else {
                return Ok(Availability::Missing(
                    "USERPROFILE or HOME is unset; cannot locate tla2tools.jar".into(),
                ));
            };
            Path::new(home)
                .join(".tla")
                .join("1.8.0")
                .join("tla2tools.jar")
        };
        if !verify_jar(&jar)? {
            return Ok(Availability::Missing(format!(
                "tla2tools.jar is missing: {}",
                jar.display()
            )));
        }
        let java = java.unwrap_or_else(|| OsStr::new("java")).to_os_string();
        let java = if java != "java"
            && !Path::new(&java).is_absolute()
            && Path::new(&java).components().count() > 1
        {
            absolute(Path::new(&java))
                .map_err(|error| format!("could not resolve java: {error}"))?
                .into_os_string()
        } else {
            java
        };
        if !java_available(&java)? {
            return Ok(Availability::Missing(format!(
                "JDK java is missing: {}",
                Path::new(&java).display()
            )));
        }
        Ok(Availability::Ready(Self { java, jar }))
    }

    pub(super) fn for_test() -> Option<Self> {
        let availability = Self::locate(
            std::env::var_os("ACADIA_TLC_JAVA").as_deref(),
            std::env::var_os("ACADIA_TLC_JAR").as_deref(),
            std::env::var_os("USERPROFILE").as_deref(),
            std::env::var_os("HOME").as_deref(),
        )
        .unwrap_or_else(|error| panic!("{error}"));
        let required = std::env::var_os("ACADIA_REQUIRE_TLC").as_deref() == Some(OsStr::new("1"));
        match availability {
            Availability::Ready(tlc) => Some(tlc),
            Availability::Missing(reason) => {
                missing(required, &reason).unwrap_or_else(|error| panic!("{error}"));
                None
            }
        }
    }

    pub(super) fn validate(&self, trace: &Path) -> Result<Validation, String> {
        self.validate_model(trace, Model::BoundedLock)
    }

    pub(super) fn validate_queue(&self, trace: &Path) -> Result<Validation, String> {
        self.validate_model(trace, Model::WaiterQueue)
    }

    pub(super) fn validate_durability(&self, trace: &Path) -> Result<Validation, String> {
        self.validate_model(trace, Model::MemFsDurability)
    }

    pub(super) fn validate_durability_auto(&self, trace: &Path) -> Result<Validation, String> {
        self.validate_model_mode(trace, Model::MemFsDurability, true)
    }

    pub(super) fn validate_vfs_durability(&self, trace: &Path) -> Result<Validation, String> {
        self.validate_model(trace, Model::VfsDurability)
    }

    pub(super) fn validate_record_log(&self, trace: &Path) -> Result<Validation, String> {
        self.validate_model(trace, Model::RecordLog)
    }

    fn validate_model(&self, trace: &Path, model: Model) -> Result<Validation, String> {
        self.validate_model_mode(trace, model, false)
    }

    fn validate_model_mode(
        &self,
        trace: &Path,
        model: Model,
        automatic: bool,
    ) -> Result<Validation, String> {
        let dir =
            artifact_dir().map_err(|error| format!("could not create TLC artifact: {error}"))?;
        let copied = dir.join("trace.ndjson");
        std::fs::copy(trace, &copied).map_err(|error| {
            format!(
                "could not copy {} to {}: {error}",
                trace.display(),
                copied.display()
            )
        })?;
        let depth = trace_depth(&copied)?;
        let (search, truncated, code, output) = if automatic && automatic_bfs_alone(depth) {
            let (code, output) = self.run(&dir, &copied, None, model)?;
            (None, false, code, output)
        } else {
            let (dfs_trace, dfs_depth, truncated) = Self::dfs_prefix(&copied, &dir, depth)?;
            let (dfs, bfs) = std::thread::scope(|scope| {
                let dfs = scope.spawn(|| self.run(&dir, &dfs_trace, Some(dfs_depth), model));
                let bfs = self.run(&dir, &copied, None, model);
                (dfs.join().expect("TLC depth-first thread"), bfs)
            });
            let (dfs_code, dfs_output) = dfs?;
            let search = dfs_verdict(dfs_code, &dfs_output).map_err(|error| {
                format!(
                    "{error}; trace: {}; DFS log: {}",
                    copied.display(),
                    dir.join("dfs.log").display()
                )
            })?;
            let (code, output) = bfs?;
            (Some(search), truncated, code, output)
        };
        let verdict = verdict(code, &output).map_err(|error| {
            format!(
                "{error}; trace: {}; TLC log: {}",
                copied.display(),
                dir.join("tlc.log").display()
            )
        })?;
        if let Some(search) = search {
            reconcile(search, verdict, truncated).map_err(|error| {
                format!(
                    "{error}; trace: {}; logs: {}",
                    copied.display(),
                    dir.display()
                )
            })?;
        }
        if verdict == Verdict::Rejected {
            report(&format!("TLC rejected trace: {}", copied.display()));
            return Ok(Validation {
                verdict,
                artifact: Some(copied),
                output,
            });
        }
        std::fs::remove_dir_all(&dir).map_err(|error| {
            format!(
                "could not remove successful TLC artifact {}: {error}",
                dir.display()
            )
        })?;
        Ok(Validation {
            verdict,
            artifact: None,
            output,
        })
    }

    pub(super) fn replay_directory(&self, dir: &Path) -> Result<usize, String> {
        if dir.as_os_str().is_empty() {
            return Err("model trace replay directory must not be empty".into());
        }
        let entries = std::fs::read_dir(dir).map_err(|error| {
            format!(
                "could not read model trace directory {}: {error}",
                dir.display()
            )
        })?;
        let mut traces = Vec::new();
        for entry in entries {
            let entry = entry.map_err(|error| {
                format!(
                    "could not read model trace directory {}: {error}",
                    dir.display()
                )
            })?;
            let path = entry.path();
            if path.extension() == Some(OsStr::new("ndjson")) && path.is_file() {
                traces.push(path);
            }
        }
        traces.sort();
        if traces.is_empty() {
            return Err(format!("no NDJSON model traces in {}", dir.display()));
        }
        let mut rejected = Vec::new();
        for trace in &traces {
            let result = match model_of(trace)? {
                Model::BoundedLock => self.validate(trace)?,
                Model::WaiterQueue => self.validate_queue(trace)?,
                Model::MemFsDurability => self.validate_durability(trace)?,
                Model::VfsDurability => self.validate_vfs_durability(trace)?,
                Model::RecordLog => self.validate_record_log(trace)?,
            };
            if result.verdict == Verdict::Rejected {
                rejected.push(trace.display().to_string());
            }
        }
        if !rejected.is_empty() {
            return Err(format!(
                "TLC rejected model traces: {}",
                rejected.join(", ")
            ));
        }
        Ok(traces.len())
    }

    fn dfs_prefix(trace: &Path, dir: &Path, depth: i32) -> Result<(PathBuf, i32, bool), String> {
        if depth <= MAX_DFS_EVENTS + 1 {
            return Ok((trace.to_path_buf(), depth, false));
        }
        let file = std::fs::File::open(trace)
            .map_err(|error| format!("could not open {}: {error}", trace.display()))?;
        let prefix = dir.join("dfs.ndjson");
        let mut output = std::io::BufWriter::new(
            std::fs::File::create(&prefix)
                .map_err(|error| format!("could not create {}: {error}", prefix.display()))?,
        );
        use std::io::Write;
        let mut count = 0;
        for line in io::BufReader::new(file).lines() {
            let line =
                line.map_err(|error| format!("could not read {}: {error}", trace.display()))?;
            if line.trim().is_empty() {
                continue;
            }
            writeln!(output, "{line}")
                .map_err(|error| format!("could not write {}: {error}", prefix.display()))?;
            count += 1;
            if count == MAX_DFS_EVENTS {
                break;
            }
        }
        output
            .flush()
            .map_err(|error| format!("could not flush {}: {error}", prefix.display()))?;
        Ok((prefix, MAX_DFS_EVENTS + 1, true))
    }

    fn run(
        &self,
        dir: &Path,
        trace: &Path,
        depth: Option<i32>,
        model: Model,
    ) -> Result<(Option<i32>, String), String> {
        let name = if depth.is_some() { "dfs" } else { "tlc" };
        let mut text = configuration_for(model, trace)?;
        if depth.is_some() {
            text.push_str("INVARIANT Witness_TraceComplete\n");
        }
        self.launch(dir, name, trace, &text, depth, model)
    }

    /// Checks the members of a family, traces that share a history, as one tree, the merge of the
    /// members that `model_trace::family::merge` returns as `tree` with each member's end in
    /// `ends`, so the shared history is checked once. A member is accepted when TLC reaches its
    /// end; a member whose end it does not reach is checked on its own, so its verdict and
    /// rejection report are the ones a single trace gets.
    #[allow(dead_code)]
    pub(super) fn validate_durability_family(
        &self,
        members: &[PathBuf],
        tree: &str,
        ends: &[usize],
    ) -> Result<FamilyValidation, String> {
        if members.len() != ends.len() {
            return Err(format!(
                "a family of {} members names {} ends",
                members.len(),
                ends.len()
            ));
        }
        let dir =
            artifact_dir().map_err(|error| format!("could not create TLC artifact: {error}"))?;
        let path = dir.join("family.ndjson");
        std::fs::write(&path, tree)
            .map_err(|error| format!("could not write {}: {error}", path.display()))?;
        let events = tree
            .lines()
            .filter(|line| !line.trim().is_empty())
            .count()
            .saturating_sub(1);
        let text = family_configuration(&path)?;
        let (code, output) =
            self.launch(&dir, "family", &path, &text, None, Model::MemFsDurability)?;
        if code != Some(0) || !output.contains("No error has been found") {
            return Err(format!(
                "TLC did not finish checking the family (exit {code:?}); tree: {}; TLC log: {}",
                path.display(),
                dir.join("family.log").display()
            ));
        }
        let reached = ends_reached(&output);
        let mut results = Vec::with_capacity(members.len());
        for (member, end) in members.iter().zip(ends) {
            if reached.contains(end) {
                results.push(Validation {
                    verdict: Verdict::Accepted,
                    artifact: None,
                    output: String::new(),
                });
                continue;
            }
            let alone = self.validate_durability_auto(member)?;
            if alone.verdict == Verdict::Accepted {
                return Err(format!(
                    "TLC accepted {} alone but did not reach its end in the family; tree: {}",
                    member.display(),
                    path.display()
                ));
            }
            results.push(alone);
        }
        if results
            .iter()
            .all(|result| result.verdict == Verdict::Accepted)
        {
            std::fs::remove_dir_all(&dir).map_err(|error| {
                format!(
                    "could not remove successful TLC artifact {}: {error}",
                    dir.display()
                )
            })?;
        }
        Ok(FamilyValidation {
            members: results,
            events,
        })
    }

    fn launch(
        &self,
        dir: &Path,
        name: &str,
        trace: &Path,
        text: &str,
        depth: Option<i32>,
        model: Model,
    ) -> Result<(Option<i32>, String), String> {
        let config = dir.join(format!("{name}.cfg"));
        std::fs::write(&config, text)
            .map_err(|error| format!("could not write {}: {error}", config.display()))?;
        let states = dir.join(format!("{name}-states"));
        std::fs::create_dir(&states)
            .map_err(|error| format!("could not create {}: {error}", states.display()))?;
        let mut command = Command::new(&self.java);
        // A trace configuration substitutes definitions for the model's constants. Without
        // constant caching TLC re-evaluates such a definition at every reference, rebuilding a
        // table over every path in the header each time the model reads one entry. The larger
        // thread stack is for the contract's crash outcomes, which recurse once per path, many
        // Java frames per level.
        command
            .current_dir(spec_dir())
            .arg("-Xss1g")
            .arg("-XX:+UseParallelGC")
            .arg("-Dtlc2.tool.impl.SpecProcessor.aggressiveConstantCaching=true")
            .arg("-cp")
            .arg(&self.jar)
            .args(["tlc2.TLC", "-config"])
            .arg(&config)
            .args(["-workers", "1"]);
        if let Some(depth) = depth {
            command.args(["-dfid", &depth.to_string()]);
        }
        let result = command
            .arg("-metadir")
            .arg(&states)
            .args(["-cleanup", "-noGenerateSpecTE"])
            .arg(model.spec())
            .output()
            .map_err(|error| format!("could not run TLC: {error}; trace: {}", trace.display()))?;
        let mut output = String::from_utf8_lossy(&result.stdout).into_owned();
        output.push_str(&String::from_utf8_lossy(&result.stderr));
        std::fs::write(dir.join(format!("{name}.log")), &output).map_err(|error| {
            format!(
                "could not write TLC log: {error}; trace: {}",
                trace.display()
            )
        })?;
        Ok((result.status.code(), output))
    }
}

/// Whether an automatic check of a trace of this depth (from [`trace_depth`]) runs BFS alone,
/// without the DFS cross-check; BFS's postcondition still requires every event to be consumed.
pub(super) fn automatic_bfs_alone(depth: i32) -> bool {
    depth > AUTO_DFS_EVENTS
}

pub(super) fn trace_depth(trace: &Path) -> Result<i32, String> {
    let file = std::fs::File::open(trace)
        .map_err(|error| format!("could not open {}: {error}", trace.display()))?;
    let events = io::BufReader::new(file)
        .lines()
        .try_fold(0i32, |count, line| {
            line.map_err(|error| format!("could not read {}: {error}", trace.display()))
                .and_then(|line| {
                    if line.trim().is_empty() {
                        Ok(count)
                    } else {
                        count
                            .checked_add(1)
                            .ok_or_else(|| "TLC trace is too long".into())
                    }
                })
        })?;
    if events == 0 {
        return Err(format!(
            "cannot validate an empty model trace: {}",
            trace.display()
        ));
    }
    events
        .checked_add(1)
        .ok_or_else(|| "TLC trace is too long".into())
}

pub(super) fn configuration(trace: &Path) -> Result<String, String> {
    configuration_for(Model::BoundedLock, trace)
}

/// The configuration for checking a family's tree: a durability trace's, without the postcondition,
/// which reads a single behaviour's length. A tree is accepted by the ends it reaches instead.
#[allow(dead_code)]
pub(super) fn family_configuration(tree: &Path) -> Result<String, String> {
    Ok(configuration_for(Model::MemFsDurability, tree)?
        .replace("POSTCONDITION TraceAccepted\n", ""))
}

/// The member ends a family check reached, from the positions `MemFsDurabilityTrace` prints.
#[allow(dead_code)]
pub(super) fn ends_reached(output: &str) -> std::collections::BTreeSet<usize> {
    const MARK: &str = "\"trace end reached at event\", ";
    output
        .lines()
        .filter_map(|line| {
            let rest = &line[line.find(MARK)? + MARK.len()..];
            rest[..rest.find('>')?].trim().parse().ok()
        })
        .collect()
}

pub(super) fn configuration_for(model: Model, trace: &Path) -> Result<String, String> {
    let path = trace
        .to_str()
        .ok_or_else(|| format!("TLC trace path is not UTF-8: {}", trace.display()))?;
    #[cfg(windows)]
    let path = path.replace('\\', "/");
    let path = path.replace('\\', "\\\\").replace('"', "\\\"");
    let constants = match model {
        Model::BoundedLock => "    Procs <- TraceProcs\n    Bounded <- TraceBounded\n",
        Model::WaiterQueue => {
            "    QueueMode <- TraceMode\n    Control = \"none\"\n    Local <- TraceLocal\n    Other <- OtherRole\n    Worker <- WorkerRole\n    Asker <- AskerRole\n    DeadlineRank <- TraceRank\n"
        }
        // The contract's directory sync and move are checked through their restatements that
        // evaluate only the paths each changes, which are proved equivalent to them; a long trace
        // names thousands of paths.
        Model::MemFsDurability => {
            "    Paths <- TracePaths\n    ParentTable <- TraceParents\n    Moves <- TraceMoves\n    MaxInodes <- TraceMaxInodes\n    Values <- TraceValues\n    Control = \"none\"\n    SyncDir <- [VfsDurability] FastSyncDir\n    Move <- [VfsDurability] FastMove\n"
        }
        Model::VfsDurability => {
            "    Paths <- TracePaths\n    ParentTable <- TraceParents\n    Moves <- TraceMoves\n    Staging <- TraceStaging\n    Values <- TraceValues\n    NoStaleData = TRUE\n    Control = \"none\"\n"
        }
        Model::RecordLog => return record_log_configuration(trace),
    };
    let properties = if model == Model::VfsDurability {
        "PROPERTIES\n    SyncedFileSurvives\n    RenameAtomic\n    SyncedRenameSurvives\n    AppendKeepsSyncedPrefix\n    TruncateKnownPrefix\n    PublicationBytesDurable\n"
    } else {
        ""
    };
    Ok(format!(
        "CONSTANTS\n    TraceFile = \"{path}\"\n{constants}SPECIFICATION TraceSpec\nPOSTCONDITION TraceAccepted\n{properties}CHECK_DEADLOCK FALSE\n"
    ))
}

fn record_log_configuration(trace: &Path) -> Result<String, String> {
    let file = std::fs::File::open(trace)
        .map_err(|error| format!("could not open {}: {error}", trace.display()))?;
    let mut checksums = BTreeMap::new();
    let mut values = std::collections::BTreeSet::new();
    let mut current = Vec::<u32>::new();
    let mut count = 0;
    for line in io::BufReader::new(file).lines() {
        let line = line.map_err(|error| format!("could not read {}: {error}", trace.display()))?;
        if line.trim().is_empty() {
            continue;
        }
        count += 1;
        let event: serde_json::Value = serde_json::from_str(&line)
            .map_err(|error| format!("invalid model event in {}: {error}", trace.display()))?;
        if event["event"] == "Append"
            && let (Some(payload), Some(checksum), Some(index)) = (
                event["payload"].as_str(),
                event["checksum"].as_str(),
                event["index"].as_u64(),
            )
        {
            let index = u32::try_from(index).map_err(|_| "record log trace index too large")?;
            if let Some(previous) = checksums.insert(index, checksum.to_owned())
                && previous != checksum
            {
                return Err(format!("inconsistent record checksum for {payload:?}"));
            }
            current.push(index);
            values.insert(encode_records(&current));
            values.insert(encode_records(&[index]));
        }
        if let Some(records) = event["records"].as_array() {
            let mut observed = Vec::new();
            for record in records {
                if let (Some(payload), Some(checksum), Some(index)) = (
                    record["payload"].as_str(),
                    record["checksum"].as_str(),
                    record["index"].as_u64(),
                ) {
                    let index =
                        u32::try_from(index).map_err(|_| "record log trace index too large")?;
                    if let Some(previous) = checksums.insert(index, checksum.to_owned())
                        && previous != checksum
                    {
                        return Err(format!("inconsistent record checksum for {payload:?}"));
                    }
                    observed.push(index);
                }
            }
            if !observed.is_empty() {
                values.insert(encode_records(&observed));
            }
            if matches!(event["event"].as_str(), Some("Open" | "Cut")) {
                current = observed;
            }
        }
        if event["event"] == "Clear" && event["ok"] == true {
            current.clear();
        }
    }
    if checksums.is_empty() {
        checksums.insert(1, "e16dcdee".into());
    }
    let path = trace
        .to_str()
        .ok_or_else(|| format!("TLC trace path is not UTF-8: {}", trace.display()))?;
    #[cfg(windows)]
    let path = path.replace('\\', "/");
    let path = path.replace('\\', "\\\\").replace('"', "\\\"");
    let payloads = checksums
        .keys()
        .map(|index| tla_string(&format!("P{index}")))
        .collect::<Vec<_>>()
        .join(", ");
    let data = checksums
        .iter()
        .map(|(index, checksum)| tla_string(&format!("{index}:{checksum}")))
        .collect::<Vec<_>>()
        .join(", ");
    let values = values
        .iter()
        .map(|value| tla_string(value))
        .collect::<Vec<_>>()
        .join(", ");
    Ok(format!(
        "CONSTANTS\n    TraceFile = \"{path}\"\n    MaxRecords = {}\n    PathId = 1\n    Fault = \"none\"\n    Payloads = {{{payloads}}}\n    ChecksumData = {{{data}}}\n    ValueSequences <- TraceTornSequences\n    EncodedStrings = {{{values}}}\n    EncodedValues <- TraceEncodedValues\n    Token <- TraceToken\nSPECIFICATION TraceSpec\nPOSTCONDITION TraceAccepted\nPROPERTIES\n    CrashPrefix\n    TornTailRecognized\n    OpenCutsTorn\n    OpenNamesFile\n    ClearDurable\nCHECK_DEADLOCK FALSE\n",
        count + 1
    ))
}

fn tla_string(value: &str) -> String {
    format!("\"{}\"", value.replace('\\', "\\\\").replace('"', "\\\""))
}

fn encode_records(records: &[u32]) -> String {
    let mut value = String::new();
    for record in records {
        value.push('~');
        value.push_str(&record.to_string());
    }
    value
}

pub(super) fn model_of(trace: &Path) -> Result<Model, String> {
    let file = std::fs::File::open(trace)
        .map_err(|error| format!("could not open {}: {error}", trace.display()))?;
    for line in io::BufReader::new(file).lines() {
        let line = line.map_err(|error| format!("could not read {}: {error}", trace.display()))?;
        if line.trim().is_empty() {
            continue;
        }
        let event: serde_json::Value = serde_json::from_str(&line)
            .map_err(|error| format!("invalid model event in {}: {error}", trace.display()))?;
        if event["model"] == "WaiterQueue" {
            return Ok(Model::WaiterQueue);
        }
        if event["model"] == "VfsDurability" {
            return Ok(Model::VfsDurability);
        }
        if event["model"] == "MemFsDurability" || event["event"] == "Metadata" {
            return Ok(Model::MemFsDurability);
        }
        if event["model"] == "RecordLog" {
            return Ok(Model::RecordLog);
        }
        return Ok(Model::BoundedLock);
    }
    Err(format!("empty model trace: {}", trace.display()))
}

pub(super) fn verdict(code: Option<i32>, output: &str) -> Result<Verdict, String> {
    if code == Some(10)
        && output.lines().any(|line| {
            line.starts_with("Error: Postcondition TraceAccepted ") && line.contains(" is false")
        })
    {
        return Ok(Verdict::Rejected);
    }
    if code == Some(0) && output.contains("No error has been found") {
        return Ok(Verdict::Accepted);
    }
    Err(format!(
        "TLC did not produce a trace verdict (exit {code:?}):\n{output}"
    ))
}

pub(super) fn dfs_verdict(code: Option<i32>, output: &str) -> Result<Search, String> {
    if code == Some(12) && output.contains("Error: Invariant Witness_TraceComplete is violated") {
        return Ok(Search::Complete);
    }
    if code == Some(0)
        && output.contains("Finished in ")
        && output.contains("distinct states found")
    {
        return Ok(Search::Exhausted);
    }
    Err(format!(
        "TLC depth-first search did not produce a trace verdict (exit {code:?}):\n{output}"
    ))
}

pub(super) fn reconcile(
    search: Search,
    verdict: Verdict,
    truncated: bool,
) -> Result<Verdict, String> {
    if (search == Search::Exhausted && verdict == Verdict::Accepted)
        || (search == Search::Complete && verdict == Verdict::Rejected && !truncated)
    {
        return Err(format!(
            "TLC depth-first and breadth-first disagree: {search:?}, {verdict:?}"
        ));
    }
    Ok(verdict)
}

pub(super) fn fixture(name: &str) -> PathBuf {
    spec_dir()
        .join("traces")
        .join(format!("BoundedLockTrace-{name}.ndjson"))
}

pub(super) fn assert_trace(trace: &Path) {
    let Some(tlc) = Tlc::for_test() else { return };
    let validation = tlc.validate(trace).unwrap();
    assert_eq!(
        validation.verdict,
        Verdict::Accepted,
        "{}",
        validation.output
    );
}
