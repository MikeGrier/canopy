// Copyright (c) Michael Grier.

use std::io::Write;
use std::path::Path;

use acadia::model_trace::{VfsDurabilityAction, VfsDurabilityTrace};
use acadia::{OsFs, Vfs};

use super::runner::{Tlc, Verdict, artifact_dir, directory};

const OPERATIONS: &str = "os-durability-operations.ndjson";
const INITIAL: &str = "os-durability-initial.ndjson";
const CONTROL: &str = "os-durability-control.ndjson";

#[cfg(windows)]
#[test]
fn osfs_windows_case_only_rename_replays_as_in_place() {
    let output = artifact_dir().unwrap();
    let root = output.join("scope");
    std::fs::create_dir(&root).unwrap();
    let fs = OsFs::new();
    let trace = fs.trace_durability(&root).unwrap();
    let dir = root.join("Dir");
    let alias = root.join("dIR");
    fs.create_dir(&dir).unwrap();
    fs.write(&dir.join("Mixed"), b"x").unwrap();
    fs.fsync(&alias.join("MIXED")).unwrap();
    fs.rename(&alias.join("MIXED"), &dir.join("mIxEd")).unwrap();
    fs.fsync(&dir.join("MIXED")).unwrap();
    fs.fsync(&alias).unwrap();
    fs.rename(&dir, &alias).unwrap();
    fs.fsync(&dir).unwrap();
    fs.write(&alias.join("MIXED"), b"y").unwrap();
    assert!(matches!(
        trace.events()[3].action,
        VfsDurabilityAction::Rename { .. }
    ));
    assert!(matches!(
        trace.events()[6].action,
        VfsDurabilityAction::Rename { .. }
    ));
    if let Some(tlc) = Tlc::for_test() {
        let path = output.join("windows-case.ndjson");
        trace.write_to(&path).unwrap();
        let verdict = tlc.validate_vfs_durability(&path).unwrap();
        assert_eq!(verdict.verdict, Verdict::Accepted, "{}", verdict.output);
    }
    std::fs::remove_dir_all(output).unwrap();
}

fn action_names(trace: &VfsDurabilityTrace) -> Vec<&'static str> {
    trace
        .events()
        .iter()
        .map(|event| match event.action {
            VfsDurabilityAction::Write { .. } => "Write",
            VfsDurabilityAction::AppendFile { .. } => "AppendFile",
            VfsDurabilityAction::Truncate { .. } => "Truncate",
            VfsDurabilityAction::Copy { .. } => "Copy",
            VfsDurabilityAction::CreateDir { .. } => "CreateDir",
            VfsDurabilityAction::CreateDirAll { .. } => "CreateDirAll",
            VfsDurabilityAction::RemoveFile { .. } => "RemoveFile",
            VfsDurabilityAction::RemoveDir { .. } => "RemoveDir",
            VfsDurabilityAction::RemoveTree { .. } => "RemoveTree",
            VfsDurabilityAction::SyncFile { .. } => "SyncFile",
            VfsDurabilityAction::SyncDir { .. } => "SyncDir",
            VfsDurabilityAction::Move { .. } => "Move",
            VfsDurabilityAction::Rename { .. } => "Rename",
            VfsDurabilityAction::PublishNew { .. } => "PublishNew",
            VfsDurabilityAction::Crash => "Crash",
            VfsDurabilityAction::Observe { .. } => "Observe",
        })
        .collect()
}

fn operations(output: &Path) {
    let dir = artifact_dir().unwrap();
    let root = dir.join("scope");
    std::fs::create_dir(&root).unwrap();
    let fs = OsFs::new();
    let trace = fs.trace_durability(&root).unwrap();
    let tree = root.join("tree");
    let nested = tree.join("nested");
    let deep = nested.join("deep");
    let file = deep.join("file");
    let copy = deep.join("copy");
    let moved = root.join("moved");
    let moved_file = moved.join("nested/deep/file");
    let published = root.join("published");
    let empty = root.join("empty");
    let from = root.join("from");
    let to = root.join("to");

    fs.create_dir(&tree).unwrap();
    fs.create_dir_all(&deep).unwrap();
    fs.create_dir_all(&deep).unwrap();
    fs.fsync(&root).unwrap();
    fs.write(&file, b"A").unwrap();
    fs.append(&file, b"B").unwrap();
    fs.fsync(&file).unwrap();
    fs.fsync(&deep).unwrap();
    fs.truncate(&file, 1).unwrap();
    fs.fsync(&file).unwrap();
    fs.write(&copy, b"C").unwrap();
    assert_eq!(fs.copy_file(&file, &copy).unwrap(), 1);
    assert_eq!(fs.read(&copy).unwrap(), b"A");
    fs.remove_file(&copy).unwrap();
    fs.rename(&tree, &moved).unwrap();
    assert_eq!(fs.read(&moved_file).unwrap(), b"A");
    fs.fsync(&moved.join("nested/deep")).unwrap();
    fs.fsync(&root).unwrap();
    fs.publish_new(&published, b"D").unwrap();
    assert_eq!(fs.read(&published).unwrap(), b"D");
    fs.fsync(&root).unwrap();
    fs.remove_file(&published).unwrap();
    fs.fsync(&root).unwrap();
    fs.create_dir(&empty).unwrap();
    fs.remove_dir(&empty).unwrap();
    fs.remove_dir_all(&moved).unwrap();
    fs.fsync(&root).unwrap();
    fs.write(&from, b"E").unwrap();
    fs.fsync(&from).unwrap();
    fs.rename(&from, &to).unwrap();
    fs.fsync(&root).unwrap();
    assert_eq!(fs.read(&to).unwrap(), b"E");

    assert_eq!(
        action_names(&trace),
        [
            "CreateDir",
            "CreateDirAll",
            "SyncDir",
            "Write",
            "AppendFile",
            "SyncFile",
            "SyncDir",
            "Truncate",
            "SyncFile",
            "Write",
            "Copy",
            "RemoveFile",
            "Move",
            "SyncDir",
            "SyncDir",
            "PublishNew",
            "SyncDir",
            "RemoveFile",
            "SyncDir",
            "CreateDir",
            "RemoveDir",
            "RemoveTree",
            "SyncDir",
            "Write",
            "SyncFile",
            "Move",
            "SyncDir",
        ]
    );
    let events = trace.events();
    assert_eq!(
        events.iter().map(|event| event.seq).collect::<Vec<_>>(),
        (1..=events.len() as u64).collect::<Vec<_>>()
    );
    assert!(
        matches!(&events[4].action, VfsDurabilityAction::AppendFile { suffix, value, .. }
        if suffix == "42" && value == "4142")
    );
    assert!(
        matches!(&events[7].action, VfsDurabilityAction::Truncate { len: 1, value, .. }
        if value == "41")
    );
    assert!(
        matches!(&events[12].action, VfsDurabilityAction::Move { from, to, pairs }
        if from != to && pairs.len() == 4 && pairs.iter().all(|pair| pair.old != pair.new))
    );
    assert!(
        matches!(&events[15].action, VfsDurabilityAction::PublishNew { value, .. }
        if value == "44")
    );
    assert!(
        matches!(&events[25].action, VfsDurabilityAction::Move { from, to, pairs }
        if from != to && pairs.len() == 1 && pairs[0].old == *from && pairs[0].new == *to)
    );
    trace.write_to(&output.join(OPERATIONS)).unwrap();
    std::fs::remove_dir_all(dir).unwrap();
}

fn initial(output: &Path) {
    let dir = artifact_dir().unwrap();
    let root = dir.join("scope");
    std::fs::create_dir_all(root.join("nested")).unwrap();
    let file = root.join("nested/file");
    std::fs::write(&file, b"A").unwrap();
    let fs = OsFs::new();
    let trace = fs.trace_durability(&root).unwrap();
    fs.append(&file, b"B").unwrap();
    fs.fsync(&file).unwrap();
    fs.fsync(&root.join("nested")).unwrap();
    fs.fsync(&root).unwrap();
    assert_eq!(fs.read(&file).unwrap(), b"AB");
    assert_eq!(
        action_names(&trace),
        ["AppendFile", "SyncFile", "SyncDir", "SyncDir"]
    );
    let path = output.join(INITIAL);
    trace.write_to(&path).unwrap();
    let text = std::fs::read_to_string(path).unwrap();
    let header: serde_json::Value = serde_json::from_str(text.lines().next().unwrap()).unwrap();
    assert_eq!(header["initial"][0]["kind"], "dir");
    assert_eq!(header["initial"][1]["kind"], "dir");
    assert_eq!(header["initial"][2]["kind"], "file");
    assert_eq!(header["initial"][2]["value"], "41");
    std::fs::remove_dir_all(dir).unwrap();
}

fn control(output: &Path) {
    let dir = artifact_dir().unwrap();
    let root = dir.join("scope");
    std::fs::create_dir(&root).unwrap();
    let file = root.join("file");
    let fs = OsFs::new();
    let trace = fs.trace_durability(&root).unwrap();
    fs.write(&file, b"A").unwrap();
    fs.fsync(&file).unwrap();
    fs.append(&file, b"B").unwrap();
    fs.fsync(&file).unwrap();
    assert_eq!(fs.read(&file).unwrap(), b"AB");
    let mut original = Vec::new();
    trace.write(&mut original).unwrap();
    let original = String::from_utf8(original).unwrap();
    let mut events = original
        .lines()
        .map(|line| serde_json::from_str::<serde_json::Value>(line).unwrap())
        .collect::<Vec<_>>();
    let append = events
        .iter_mut()
        .find(|event| event["event"] == "AppendFile")
        .unwrap();
    assert_eq!(append["suffix"], "42");
    assert_eq!(append["value"], "4142");
    append["value"] = "4143".into();
    let mut output = std::fs::File::create(output.join(CONTROL)).unwrap();
    for event in events {
        serde_json::to_writer(&mut output, &event).unwrap();
        output.write_all(b"\n").unwrap();
    }
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn osfs_native_trace() {
    let output = artifact_dir().unwrap();
    operations(&output);
    initial(&output);
    if let Some(tlc) = Tlc::for_test() {
        assert_eq!(tlc.replay_directory(&output).unwrap(), 2);
    }
    std::fs::remove_dir_all(output).unwrap();
}

#[test]
fn osfs_rejects_a_changed_value() {
    let output = artifact_dir().unwrap();
    control(&output);
    if let Some(tlc) = Tlc::for_test() {
        let result = tlc.validate_vfs_durability(&output.join(CONTROL)).unwrap();
        assert_eq!(result.verdict, Verdict::Rejected, "{}", result.output);
        assert!(result.output.contains("trace rejected after event"));
    }
    std::fs::remove_dir_all(output).unwrap();
}

#[test]
fn osfs_wsl_handoff() {
    if let Some(record) = directory("ACADIA_TLC_RECORD_DIR") {
        assert_eq!(
            std::env::consts::OS,
            "linux",
            "the durability producer must be Linux"
        );
        let dir = record.join("durability");
        let controls = dir.join("controls");
        std::fs::create_dir_all(&controls).unwrap();
        operations(&dir);
        initial(&dir);
        control(&controls);
        return;
    }
    if let Some(replay) = directory("ACADIA_TLC_REPLAY_DIR") {
        assert_eq!(
            std::env::consts::OS,
            "windows",
            "the durability replay host must be Windows"
        );
        let dir = replay.join("durability");
        let tlc = Tlc::for_test().expect("Windows must provide TLC for WSL durability replay");
        assert_eq!(tlc.replay_directory(&dir).unwrap(), 2);
        let control = dir.join("controls").join(CONTROL);
        let result = tlc.validate_vfs_durability(&control).unwrap();
        assert_eq!(result.verdict, Verdict::Rejected, "{}", result.output);
        assert!(result.output.contains("trace rejected after event"));
        return;
    }
    eprintln!(
        "SKIPPED: set ACADIA_TLC_RECORD_DIR or ACADIA_TLC_REPLAY_DIR for the WSL durability handoff"
    );
}
