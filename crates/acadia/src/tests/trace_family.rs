// Copyright (c) Michael Grier.

//! Durability traces that share a history are checked once as a tree
//! ([`crate::model_trace::family`]).

use std::path::{Path, PathBuf};

use serde_json::Value;

use super::lock_trace_validation::{Tlc, Verdict, artifact_dir, ends_reached};
use crate::model_trace::DurabilityTrace;
use crate::model_trace::family::{group, merge};
use crate::{CrashPolicy, MemFs, Vfs};

const HEADER: &str = r#"{"event":"Metadata","model":"MemFsDurability","source":"s","seq":0,"paths":[1,2],"parents":[{"path":1,"parent":0},{"path":2,"parent":1}],"moves":[]}"#;

fn member(source: &str, header: &str, events: &[&str]) -> String {
    let mut text = header.replace("\"source\":\"s\"", &format!("\"source\":\"{source}\""));
    text.push('\n');
    for (seq, event) in events.iter().enumerate() {
        text.push_str(&format!(
            "{{\"model\":\"MemFsDurability\",\"source\":\"{source}\",\"seq\":{},{event}}}\n",
            seq + 1
        ));
    }
    text
}

fn events(text: &str) -> Vec<Value> {
    text.lines()
        .skip(1)
        .map(|line| serde_json::from_str(line).unwrap())
        .collect()
}

const CREATE_DIR: &str = r#""event":"CreateDir","path":1"#;
const SYNC_DIR: &str = r#""event":"SyncDir","path":1"#;
const CREATE_FILE: &str = r#""event":"CreateFile","path":2,"value":"41""#;
const CRASH: &str = r#""event":"Crash""#;

#[test]
fn members_sharing_a_history_share_its_events() {
    let a = member("a", HEADER, &[CREATE_DIR, SYNC_DIR, CREATE_FILE]);
    let b = member("b", HEADER, &[CREATE_DIR, SYNC_DIR, CRASH]);
    let family = merge(&[&a, &b]).unwrap();
    assert_eq!(family.events, 4);
    assert_eq!(family.ends, vec![3, 4]);
    let merged = events(&family.text);
    assert_eq!(merged[0]["event"], "CreateDir");
    assert!(merged[0].get("next").is_none());
    assert_eq!(merged[1]["next"], serde_json::json!([3, 4]));
    assert_eq!(merged[2]["next"], serde_json::json!([]));
    assert_eq!(merged[2]["end"], true);
    assert_eq!(merged[3]["event"], "Crash");
    assert_eq!(merged[3]["end"], true);
}

#[test]
fn traces_sharing_enough_events_are_grouped_in_the_order_given() {
    let a = member("a", HEADER, &[CREATE_DIR, SYNC_DIR, CREATE_FILE]);
    let b = member("b", HEADER, &[CREATE_DIR, SYNC_DIR, CRASH]);
    let c = member("c", HEADER, &[CREATE_DIR, CRASH]);
    let d = member("d", HEADER, &[CREATE_DIR, SYNC_DIR]);
    assert_eq!(group(&[&a, &b, &c, &d], 2).unwrap(), vec![vec![0, 1, 3]]);
    assert_eq!(group(&[&a, &b, &c, &d], 1).unwrap(), vec![vec![0, 1, 2, 3]]);
    assert_eq!(
        group(&[&a, &b, &c, &d], 3).unwrap(),
        Vec::<Vec<usize>>::new()
    );
}

#[test]
fn separate_histories_form_separate_groups() {
    let a = member("a", HEADER, &[CREATE_DIR, SYNC_DIR]);
    let b = member("b", HEADER, &[CREATE_FILE, CRASH]);
    let c = member("c", HEADER, &[CREATE_DIR, SYNC_DIR, CRASH]);
    let d = member("d", HEADER, &[CREATE_FILE, CRASH, SYNC_DIR]);
    let e = member("e", HEADER, &[CRASH, CRASH]);
    assert_eq!(
        group(&[&a, &b, &c, &d, &e], 2).unwrap(),
        vec![vec![0, 2], vec![1, 3]]
    );
}

#[test]
fn grouping_needs_a_positive_length_and_durability_traces() {
    let a = member("a", HEADER, &[CREATE_DIR]);
    assert!(group(&[&a, &a], 0).is_err());
    assert!(group(&["", &a], 1).is_err());
    assert!(group(&[&format!("{HEADER}\nnot json\n"), &a], 1).is_err());
    assert!(group(&[&HEADER.replace("MemFsDurability", "Other"), &a], 1).is_err());
    assert_eq!(group(&[&a], 1).unwrap(), Vec::<Vec<usize>>::new());
}

#[test]
fn short_members_group_at_three_quarters_of_the_shortest_trace() {
    let shared = vec![CREATE_DIR; 70];
    let a = member("a", HEADER, &shared);
    let mut longer = shared.clone();
    longer.extend([CREATE_FILE; 20]);
    let b = member("b", HEADER, &longer);
    let mut different = vec![CREATE_DIR; 50];
    different.push(SYNC_DIR);
    different.extend([SYNC_DIR; 20]);
    let c = member("c", HEADER, &different);
    assert_eq!(group(&[&a, &b, &c], 100).unwrap(), vec![vec![0, 1]]);
    assert_eq!(group(&[&a, &c], 100).unwrap(), Vec::<Vec<usize>>::new());
}

#[test]
fn short_members_cannot_group_below_twenty_events() {
    let a = member("a", HEADER, &vec![CREATE_DIR; 19]);
    let b = member("b", HEADER, &vec![CREATE_DIR; 19]);
    let c = member("c", HEADER, &vec![CREATE_DIR; 20]);
    assert_eq!(group(&[&a, &b], 100).unwrap(), Vec::<Vec<usize>>::new());
    assert_eq!(group(&[&a, &b, &c], 100).unwrap(), Vec::<Vec<usize>>::new());
}

#[test]
fn short_traces_do_not_widen_a_much_longer_fixture() {
    let shared = vec![CREATE_DIR; 70];
    let a = member("a", HEADER, &shared);
    let mut longer = shared.clone();
    longer.extend([CREATE_FILE; 20]);
    let b = member("b", HEADER, &longer);
    let mut very_long = shared;
    very_long.extend([CREATE_FILE; 200]);
    let c = member("c", HEADER, &very_long);
    assert_eq!(group(&[&a, &b, &c], 100).unwrap(), vec![vec![0, 1]]);
}

#[test]
fn a_member_that_is_another_members_prefix_ends_inside_the_tree() {
    let short = member("a", HEADER, &[CREATE_DIR, SYNC_DIR]);
    let long = member("b", HEADER, &[CREATE_DIR, SYNC_DIR, CREATE_FILE]);
    let family = merge(&[&short, &long]).unwrap();
    assert_eq!(family.events, 3);
    assert_eq!(family.depth, 3);
    assert_eq!(family.ends, vec![2, 3]);
    let merged = events(&family.text);
    assert_eq!(merged[1]["end"], true);
    assert!(merged[1].get("next").is_none());
}

#[test]
fn identical_members_end_at_one_event() {
    let a = member("a", HEADER, &[CREATE_DIR, CREATE_FILE]);
    let b = member("b", HEADER, &[CREATE_DIR, CREATE_FILE]);
    let family = merge(&[&a, &b]).unwrap();
    assert_eq!(family.events, 2);
    assert_eq!(family.ends, vec![2, 2]);
}

#[test]
fn a_single_member_keeps_its_events_in_order() {
    let only = member("a", HEADER, &[CREATE_DIR, SYNC_DIR, CREATE_FILE]);
    let family = merge(&[&only]).unwrap();
    assert_eq!(family.ends, vec![3]);
    let merged = events(&family.text);
    let kinds: Vec<_> = merged.iter().map(|event| event["event"].clone()).collect();
    assert_eq!(kinds, ["CreateDir", "SyncDir", "CreateFile"]);
    assert!(merged[0].get("next").is_none() && merged[1].get("next").is_none());
}

#[test]
fn headers_are_merged_by_path() {
    let other = r#"{"event":"Metadata","model":"MemFsDurability","source":"s","seq":0,"paths":[1,3],"parents":[{"path":1,"parent":0},{"path":3,"parent":1}],"moves":[{"from":3,"to":1,"pairs":[]}]}"#;
    let a = member("a", HEADER, &[CREATE_DIR]);
    let b = member("b", other, &[CREATE_DIR]);
    let family = merge(&[&a, &b]).unwrap();
    let header: Value = serde_json::from_str(family.text.lines().next().unwrap()).unwrap();
    assert_eq!(header["paths"], serde_json::json!([1, 2, 3]));
    assert_eq!(header["parents"].as_array().unwrap().len(), 3);
    assert_eq!(header["moves"].as_array().unwrap().len(), 1);
}

#[test]
fn a_later_members_path_under_another_parent_is_renumbered() {
    let other = r#"{"event":"Metadata","model":"MemFsDurability","source":"s","seq":0,"paths":[1,2,3],"parents":[{"path":1,"parent":0},{"path":2,"parent":0},{"path":3,"parent":2}],"moves":[{"from":3,"to":2,"pairs":[{"old":3,"new":2}]}]}"#;
    let a = member("a", HEADER, &[CREATE_DIR, CREATE_FILE]);
    let b = member(
        "b",
        other,
        &[
            CREATE_DIR,
            r#""event":"CreateDir","path":2,"live":[{"path":2,"kind":"dir","inode":0}]"#,
            r#""event":"CreateDir","path":3"#,
        ],
    );
    let family = merge(&[&a, &b]).unwrap();
    let header: Value = serde_json::from_str(family.text.lines().next().unwrap()).unwrap();
    assert_eq!(header["paths"], serde_json::json!([1, 2, 3, 4]));
    let parents: Vec<_> = header["parents"]
        .as_array()
        .unwrap()
        .iter()
        .map(|entry| {
            (
                entry["path"].as_u64().unwrap(),
                entry["parent"].as_u64().unwrap(),
            )
        })
        .collect();
    // Path 2 is renumbered to 4; path 3, unknown to the first member, keeps its number under it.
    assert_eq!(parents, [(1, 0), (2, 1), (3, 4), (4, 0)]);
    assert_eq!(
        header["moves"],
        serde_json::json!([{ "from": 3, "to": 4, "pairs": [{ "old": 3, "new": 4 }] }])
    );
    let merged = events(&family.text);
    assert_eq!(merged[0]["path"], 1);
    assert_eq!(merged[2]["path"], 4);
    assert_eq!(merged[2]["live"][0]["path"], 4);
    assert_eq!(merged[3]["path"], 3);
}

#[test]
fn a_trace_without_a_header_or_events_is_refused() {
    assert!(merge(&[]).is_err());
    assert!(merge(&[HEADER]).is_err());
    assert!(merge(&[r#"{"event":"CreateDir"}"#]).is_err());
}

#[test]
fn the_ends_a_check_reached_are_read_from_its_output() {
    let output = "Starting...\n<<\"trace end reached at event\", 12>>\n<<\"trace end reached at event\", 3>>\n<<\"trace end reached at event\", 12>>\nNo error has been found.\n";
    assert_eq!(
        ends_reached(output).into_iter().collect::<Vec<_>>(),
        vec![3, 12]
    );
    assert!(ends_reached("No error has been found.\n").is_empty());
}

/// A populated filesystem forked twice, each fork doing its own work and crashing.
fn forked_family() -> (DurabilityTrace, DurabilityTrace) {
    let fs = MemFs::new();
    fs.trace_durability().unwrap();
    let dir = Path::new("/d");
    fs.create_dir(dir).unwrap();
    let shared = Path::new("/g");
    fs.create_dir(shared).unwrap();
    for i in 0..6 {
        let file = dir.join(format!("f{i}"));
        fs.write(&file, format!("body {i}").as_bytes()).unwrap();
        fs.fsync(&file).unwrap();
    }
    fs.fsync(dir).unwrap();
    let left = fs.fork();
    let left_trace = left.trace_durability().unwrap();
    left.write(&dir.join("left"), b"L").unwrap();
    left.fsync(dir).unwrap();
    drop(left.simulate_restart_with(&CrashPolicy::keep()).unwrap());
    let right = fs.fork();
    let right_trace = right.trace_durability().unwrap();
    // A path the left branch never registered, numbered like the left branch's new file under
    // `/d` but created under `/g`, so merging renumbers it. Syncing `/d` afterwards leaves it
    // undurable, so the restart may lose it -- which a model placing it under `/d` rejects.
    let other = shared.join("e");
    right.create_dir(&other).unwrap();
    right.write(&other.join("r"), b"R").unwrap();
    right.remove_file(&dir.join("f0")).unwrap();
    right.fsync(dir).unwrap();
    drop(right.simulate_restart());
    (left_trace, right_trace)
}

fn write(trace: &DurabilityTrace, dir: &Path, name: &str) -> (PathBuf, String) {
    trace.mark_manual();
    let path = dir.join(name);
    trace.write_to(&path).unwrap();
    let text = std::fs::read_to_string(&path).unwrap();
    (path, text)
}

#[test]
fn a_family_whose_branches_all_pass_is_accepted_once() {
    let Some(tlc) = Tlc::for_test() else { return };
    let (left, right) = forked_family();
    let dir = artifact_dir().unwrap();
    let (left_path, left_text) = write(&left, &dir, "left.ndjson");
    let (right_path, right_text) = write(&right, &dir, "right.ndjson");
    let family = merge(&[&left_text, &right_text]).unwrap();
    assert!(family.events < left.events().len() + right.events().len());
    let paths = |text: &str| {
        let header: Value = serde_json::from_str(text.lines().next().unwrap()).unwrap();
        header["paths"].as_array().unwrap().len()
    };
    // The right branch's new directory shares a number with the left branch's new file.
    assert_eq!(
        paths(&family.text),
        paths(&left_text).max(paths(&right_text)) + 1
    );
    let result = tlc
        .validate_durability_family(&[left_path, right_path], &family.text, &family.ends)
        .unwrap();
    assert!(
        result
            .members
            .iter()
            .all(|member| member.verdict == Verdict::Accepted)
    );
    assert_eq!(result.events, family.events);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_rejected_branch_is_reported_on_its_own_while_its_sibling_passes() {
    let Some(tlc) = Tlc::for_test() else { return };
    let (left, right) = forked_family();
    let dir = artifact_dir().unwrap();
    let (left_path, left_text) = write(&left, &dir, "left.ndjson");
    let (_, right_text) = write(&right, &dir, "right.ndjson");
    // The right branch's removal reports the removed path still live, which the model refuses.
    let mut lines: Vec<String> = right_text.lines().map(str::to_owned).collect();
    let removal = lines
        .iter()
        .rposition(|line| line.contains("\"event\":\"RemoveFile\""))
        .unwrap();
    let mut event: Value = serde_json::from_str(&lines[removal]).unwrap();
    event["live"][0]["kind"] = Value::String("file".into());
    lines[removal] = event.to_string();
    let tampered = dir.join("tampered.ndjson");
    let tampered_text = lines.join("\n") + "\n";
    std::fs::write(&tampered, &tampered_text).unwrap();
    let family = merge(&[&left_text, &tampered_text]).unwrap();
    let result = tlc
        .validate_durability_family(&[left_path, tampered], &family.text, &family.ends)
        .unwrap();
    assert_eq!(result.members[0].verdict, Verdict::Accepted);
    assert_eq!(result.members[1].verdict, Verdict::Rejected);
    assert!(result.members[1].artifact.is_some());
}

#[test]
fn a_single_trace_is_accepted_as_a_family_of_one() {
    let Some(tlc) = Tlc::for_test() else { return };
    let (left, _) = forked_family();
    let dir = artifact_dir().unwrap();
    let (path, text) = write(&left, &dir, "left.ndjson");
    let family = merge(&[&text]).unwrap();
    let result = tlc
        .validate_durability_family(&[path], &family.text, &family.ends)
        .unwrap();
    assert_eq!(result.members[0].verdict, Verdict::Accepted);
    std::fs::remove_dir_all(dir).unwrap();
}
