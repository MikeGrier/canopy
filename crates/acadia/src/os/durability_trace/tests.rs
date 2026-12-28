// Copyright (c) Michael Grier.

use crate::model_trace::{VfsDurabilityAction, VfsDurabilityTrace};
use crate::{OsFs, Vfs, VfsErrorKind};

fn root(tag: &str) -> crate::tests::TempDir {
    crate::tests::TempDir::new(tag)
}

fn actions(trace: &VfsDurabilityTrace) -> Vec<VfsDurabilityAction> {
    trace
        .events()
        .into_iter()
        .map(|event| event.action)
        .collect()
}

#[test]
fn writes_appends_truncates_and_syncs_emit_contract_actions() {
    let dir = root("os-durability-actions");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let file = dir.path().join("file");
    fs.write(&file, b"A").unwrap();
    fs.append(&file, b"B").unwrap();
    fs.truncate(&file, 1).unwrap();
    fs.fsync(&file).unwrap();
    fs.fsync(dir.path()).unwrap();
    let actions = actions(&trace);
    assert!(matches!(&actions[0], VfsDurabilityAction::Write { value, .. } if value == "41"));
    assert!(
        matches!(&actions[1], VfsDurabilityAction::AppendFile { suffix, value, .. } if suffix == "42" && value == "4142")
    );
    assert!(
        matches!(&actions[2], VfsDurabilityAction::Truncate { len: 1, value, .. } if value == "41")
    );
    assert!(matches!(&actions[3], VfsDurabilityAction::SyncFile { .. }));
    assert!(matches!(&actions[4], VfsDurabilityAction::SyncDir { .. }));
    assert_eq!(
        trace
            .events()
            .iter()
            .map(|event| event.seq)
            .collect::<Vec<_>>(),
        [1, 2, 3, 4, 5]
    );
    let output = dir.path().join("trace.ndjson");
    trace.write_to(&output).unwrap();
    let text = std::fs::read_to_string(output).unwrap();
    let header: serde_json::Value = serde_json::from_str(text.lines().next().unwrap()).unwrap();
    assert_eq!(header["model"], "VfsDurability");
    assert_eq!(header["initial"][0]["kind"], "dir");
    let event: serde_json::Value = serde_json::from_str(text.lines().nth(2).unwrap()).unwrap();
    assert_eq!(event["event"], "AppendFile");
    assert_eq!(event["suffix"], "42");
    assert_eq!(event["value"], "4142");
}

#[test]
fn recursive_creation_and_removal_emit_single_actions() {
    let dir = root("os-durability-tree");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let tree = dir.path().join("tree");
    let nested = tree.join("nested");
    fs.create_dir_all(&nested).unwrap();
    fs.create_dir_all(&nested).unwrap();
    fs.write(&nested.join("file"), b"x").unwrap();
    fs.remove_dir_all(&tree).unwrap();
    let actions = actions(&trace);
    assert_eq!(actions.len(), 3);
    assert!(matches!(
        &actions[0],
        VfsDurabilityAction::CreateDirAll { .. }
    ));
    assert!(matches!(&actions[1], VfsDurabilityAction::Write { .. }));
    assert!(matches!(
        &actions[2],
        VfsDurabilityAction::RemoveTree { .. }
    ));
}

#[test]
fn directory_renames_record_descendant_pairs_and_copy_is_one_action() {
    let dir = root("os-durability-move");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let source = dir.path().join("source");
    let nested = source.join("nested");
    let target = dir.path().join("target");
    fs.create_dir(&source).unwrap();
    fs.create_dir(&nested).unwrap();
    fs.write(&nested.join("file"), b"x").unwrap();
    fs.rename(&source, &target).unwrap();
    fs.copy_file(&target.join("nested/file"), &dir.path().join("copy"))
        .unwrap();
    let actions = actions(&trace);
    let movement = actions
        .iter()
        .find_map(|action| match action {
            VfsDurabilityAction::Move { from, to, pairs } => Some((*from, *to, pairs)),
            _ => None,
        })
        .unwrap();
    assert_ne!(movement.0, movement.1);
    assert_eq!(movement.2.len(), 3);
    assert!(movement.2.iter().all(|pair| pair.old != pair.new));
    assert!(matches!(
        actions.last(),
        Some(VfsDurabilityAction::Copy { .. })
    ));
}

#[test]
fn a_file_rename_emits_its_root_pair() {
    let dir = root("os-durability-file-move");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let from = dir.path().join("from");
    let to = dir.path().join("to");
    fs.write(&from, b"x").unwrap();
    fs.rename(&from, &to).unwrap();
    let actions = actions(&trace);
    let VfsDurabilityAction::Move { from, to, pairs } = &actions[1] else {
        panic!("missing move");
    };
    assert_eq!(pairs.len(), 1);
    assert_eq!(pairs[0].old, *from);
    assert_eq!(pairs[0].new, *to);
}

#[cfg(windows)]
#[test]
fn windows_case_only_renames_reuse_paths_and_emit_in_place() {
    let dir = root("os-durability-case");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let lower = dir.path().join("Mixed");
    let upper = dir.path().join("MIXED");
    fs.write(&lower, b"x").unwrap();
    fs.rename(&lower, &upper).unwrap();
    fs.fsync(&lower).unwrap();
    fs.write(&upper, b"y").unwrap();
    let actions = actions(&trace);
    let VfsDurabilityAction::Write { path, .. } = actions[0] else {
        panic!("missing write")
    };
    assert!(matches!(actions[1], VfsDurabilityAction::Rename { path: renamed } if renamed == path));
    assert!(matches!(actions[2], VfsDurabilityAction::SyncFile { path: synced } if synced == path));
    assert!(
        matches!(actions[3], VfsDurabilityAction::Write { path: written, .. } if written == path)
    );
    let mut output = Vec::new();
    trace.write(&mut output).unwrap();
    let header: serde_json::Value =
        serde_json::from_slice(output.split(|b| *b == b'\n').next().unwrap()).unwrap();
    assert_eq!(header["paths"].as_array().unwrap().len(), 2);
    assert!(header["moves"].as_array().unwrap().is_empty());
}

#[cfg(windows)]
#[test]
fn windows_initial_spellings_and_scope_aliases_share_model_paths() {
    let dir = root("os-durability-case-initial");
    let fs = OsFs::new();
    let nested = dir.path().join("MiXeD");
    std::fs::create_dir(&nested).unwrap();
    std::fs::write(nested.join("FiLe"), b"x").unwrap();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let alias_root = std::path::PathBuf::from(dir.path().to_string_lossy().to_uppercase());
    assert_eq!(
        fs.trace_durability(&alias_root).unwrap().source(),
        trace.source()
    );
    fs.append(&dir.path().join("mixed/FILE"), b"y").unwrap();
    fs.fsync(&dir.path().join("MIXED/file")).unwrap();
    let actions = actions(&trace);
    let VfsDurabilityAction::AppendFile { path, .. } = actions[0] else {
        panic!("missing append")
    };
    assert!(matches!(actions[1], VfsDurabilityAction::SyncFile { path: synced } if synced == path));
    let mut output = Vec::new();
    trace.write(&mut output).unwrap();
    let header: serde_json::Value =
        serde_json::from_slice(output.split(|b| *b == b'\n').next().unwrap()).unwrap();
    assert_eq!(header["paths"].as_array().unwrap().len(), 3);
    assert_eq!(header["initial"][2]["path"], path);
}

#[test]
fn publication_is_one_event_at_placement_and_a_taken_target_emits_none() {
    let dir = root("os-durability-publish");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let target = dir.path().join("published");
    fs.publish_new(&target, b"data").unwrap();
    assert_eq!(actions(&trace).len(), 1);
    assert!(
        matches!(&actions(&trace)[0], VfsDurabilityAction::PublishNew { value, .. } if value == "64617461")
    );
    assert_eq!(
        fs.publish_new(&target, b"other").unwrap_err().kind(),
        VfsErrorKind::AlreadyExists
    );
    assert_eq!(actions(&trace).len(), 1);
}

#[test]
fn a_scope_is_shared_and_released_by_its_sinks() {
    let dir = root("os-durability-shared");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let second = OsFs::new().trace_durability(dir.path()).unwrap();
    assert_eq!(trace.source(), second.source());
    OsFs::new().write(&dir.path().join("file"), b"x").unwrap();
    assert_eq!(actions(&trace).len(), 1);
    drop(trace);
    drop(second);
    let fresh = fs.trace_durability(dir.path()).unwrap();
    assert!(fresh.events().is_empty());
    assert_eq!(fresh.events().len(), 0);
}

#[test]
fn existing_trees_are_recorded_as_initial_state_without_inode_ids() {
    let dir = root("os-durability-initial");
    let fs = OsFs::new();
    fs.create_dir(&dir.path().join("nested")).unwrap();
    fs.write(&dir.path().join("nested/file"), b"A").unwrap();
    let trace = fs.trace_durability(dir.path()).unwrap();
    fs.append(&dir.path().join("nested/file"), b"B").unwrap();
    let output = dir.path().join("trace.ndjson");
    trace.write_to(&output).unwrap();
    let text = std::fs::read_to_string(output).unwrap();
    let header: serde_json::Value = serde_json::from_str(text.lines().next().unwrap()).unwrap();
    assert_eq!(header["initial"].as_array().unwrap().len(), 3);
    assert_eq!(header["initial"][2]["value"], "41");
    assert!(header["initial"][2].get("inode").is_none());
    assert!(
        matches!(&actions(&trace)[0], VfsDurabilityAction::AppendFile { value, .. } if value == "4142")
    );
}

#[test]
fn failed_operations_do_not_emit_contract_actions() {
    let dir = root("os-durability-failures");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    assert!(fs.remove_file(&dir.path().join("missing")).is_err());
    assert!(
        fs.rename(&dir.path().join("missing"), &dir.path().join("target"))
            .is_err()
    );
    assert!(
        fs.copy_file(&dir.path().join("missing"), &dir.path().join("target"))
            .is_err()
    );
    assert!(trace.events().is_empty());
}

#[test]
fn a_move_crossing_scopes_is_not_assigned_to_either_trace() {
    let left = root("os-durability-left");
    let right = root("os-durability-right");
    let fs = OsFs::new();
    let left_trace = fs.trace_durability(left.path()).unwrap();
    let right_trace = fs.trace_durability(right.path()).unwrap();
    fs.write(&left.path().join("file"), b"x").unwrap();
    fs.rename(&left.path().join("file"), &right.path().join("file"))
        .unwrap();
    assert_eq!(actions(&left_trace).len(), 1);
    assert!(right_trace.events().is_empty());
}

#[test]
fn an_absent_scope_can_be_created_and_traced() {
    let dir = root("os-durability-absent");
    let scope = dir.path().join("scope");
    let fs = OsFs::new();
    let trace = fs.trace_durability(&scope).unwrap();
    fs.create_dir(&scope).unwrap();
    fs.fsync(&scope).unwrap();
    assert!(matches!(
        &actions(&trace)[0],
        VfsDurabilityAction::CreateDir { .. }
    ));
    assert!(matches!(
        &actions(&trace)[1],
        VfsDurabilityAction::SyncDir { .. }
    ));
}

#[test]
fn a_non_directory_scope_is_refused() {
    let dir = root("os-durability-file-scope");
    let path = dir.path().join("file");
    std::fs::write(&path, b"x").unwrap();
    assert_eq!(
        OsFs::new().trace_durability(&path).unwrap_err().kind(),
        std::io::ErrorKind::InvalidInput
    );
}

#[test]
fn an_empty_scope_has_no_initial_entries() {
    let dir = root("os-durability-empty");
    let scope = dir.path().join("scope");
    let trace = OsFs::new().trace_durability(&scope).unwrap();
    let output = dir.path().join("trace.ndjson");
    trace.write_to(&output).unwrap();
    let text = std::fs::read_to_string(output).unwrap();
    let header: serde_json::Value = serde_json::from_str(text.lines().next().unwrap()).unwrap();
    assert!(header.get("initial").is_none());
    assert!(!scope.exists());
}

#[test]
fn crash_and_observation_record_live_files_directories_and_absent_names() {
    let dir = root("os-durability-observe");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let file = dir.path().join("file");
    let nested = dir.path().join("nested");
    fs.write(&file, b"A").unwrap();
    fs.create_dir(&nested).unwrap();
    trace.crash();
    trace
        .observe(&[dir.path(), &file, &nested, &nested.join("missing")])
        .unwrap();
    let actions = actions(&trace);
    assert!(matches!(actions[2], VfsDurabilityAction::Crash));
    let VfsDurabilityAction::Observe { live } = &actions[3] else {
        panic!("missing observation")
    };
    assert_eq!(
        live.iter()
            .map(|entry| (entry.kind.as_str(), entry.value.as_deref()))
            .collect::<Vec<_>>(),
        [
            ("dir", None),
            ("file", Some("41")),
            ("dir", None),
            ("absent", None)
        ]
    );
    assert!(live.iter().all(|entry| entry.path > 0));
    let output = dir.path().join("trace.ndjson");
    trace.write_to(&output).unwrap();
    let text = std::fs::read_to_string(output).unwrap();
    let event: serde_json::Value = serde_json::from_str(text.lines().nth(4).unwrap()).unwrap();
    assert_eq!(event["event"], "Observe");
    assert_eq!(event["live"][3]["kind"], "absent");
}

#[test]
fn observations_refuse_outside_paths_and_non_regular_entries() {
    let dir = root("os-durability-observe-refusal");
    let outside = root("os-durability-observe-outside");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    let inside = dir.path().join("inside");
    assert_eq!(
        trace
            .observe(&[&inside, outside.path()])
            .unwrap_err()
            .kind(),
        std::io::ErrorKind::InvalidInput
    );
    assert!(trace.events().is_empty());
    let mut output = Vec::new();
    trace.write(&mut output).unwrap();
    let header: serde_json::Value =
        serde_json::from_slice(output.split(|byte| *byte == b'\n').next().unwrap()).unwrap();
    assert_eq!(header["paths"].as_array().unwrap().len(), 1);
    #[cfg(unix)]
    {
        let link = dir.path().join("link");
        std::os::unix::fs::symlink(dir.path(), &link).unwrap();
        assert_eq!(
            trace.observe(&[&link]).unwrap_err().kind(),
            std::io::ErrorKind::InvalidInput
        );
        assert!(trace.events().is_empty());
    }
}

#[test]
fn concurrent_operations_share_one_ordered_sink() {
    let dir = root("os-durability-concurrent");
    let fs = OsFs::new();
    let trace = fs.trace_durability(dir.path()).unwrap();
    std::thread::scope(|scope| {
        for index in 0..8 {
            let path = dir.path().join(format!("file-{index}"));
            scope.spawn(move || fs.write(&path, b"x").unwrap());
        }
    });
    let events = trace.events();
    assert_eq!(events.len(), 8);
    assert_eq!(
        events.iter().map(|event| event.seq).collect::<Vec<_>>(),
        (1..=8).collect::<Vec<_>>()
    );
    assert!(
        events
            .iter()
            .all(|event| matches!(event.action, VfsDurabilityAction::Write { .. }))
    );
}
