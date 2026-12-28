// Copyright (c) Michael Grier.

use std::path::Path;

use crate::{CrashOutcome, CrashPolicy, FileType, MemFs, PathMatcher, Vfs, VfsErrorKind};

fn names(fs: &MemFs, path: &str) -> Vec<String> {
    fs.read_dir(Path::new(path))
        .unwrap()
        .into_iter()
        .map(|entry| entry.file_name)
        .collect()
}

#[test]
fn default_is_sensitive_and_distinct_names_stay_distinct() {
    let fs = MemFs::new();
    fs.create_dir(Path::new("Root")).unwrap();
    fs.write(Path::new("Root/File"), b"upper").unwrap();
    fs.write(Path::new("Root/file"), b"lower").unwrap();
    assert_eq!(fs.read(Path::new("Root/File")).unwrap(), b"upper");
    assert_eq!(fs.read(Path::new("Root/file")).unwrap(), b"lower");
    assert_eq!(names(&fs, "Root"), ["File", "file"]);
    fs.rename(Path::new("Root/File"), Path::new("Root/FILE"))
        .unwrap();
    assert_eq!(names(&fs, "Root"), ["FILE", "file"]);
}

#[test]
fn insensitive_lookup_covers_all_file_operations_and_keeps_creation_spelling() {
    let fs = MemFs::new_case_insensitive();
    fs.create_dir(Path::new("MiXeD")).unwrap();
    fs.write(Path::new("mixed/Foo"), b"abc").unwrap();
    fs.append(Path::new("MIXED/fOO"), b"de").unwrap();
    fs.truncate(Path::new("Mixed/FOO"), 4).unwrap();
    assert_eq!(fs.read_at(Path::new("mIxEd/foo"), 1, 3).unwrap(), b"bcd");
    assert_eq!(fs.metadata(Path::new("MIXED/FOO")).unwrap().len, 4);
    fs.write(Path::new("mixed/FOO"), b"final").unwrap();
    assert_eq!(fs.read(Path::new("MIXED/foo")).unwrap(), b"final");
    assert_eq!(names(&fs, "mIxEd"), ["Foo"]);
    assert_eq!(
        fs.copy_file(Path::new("mixed/fOO"), Path::new("MIXED/Copy"))
            .unwrap(),
        5
    );
    assert_eq!(
        fs.copy_file(Path::new("mixed/foo"), Path::new("mixed/cOPY"))
            .unwrap(),
        5
    );
    assert_eq!(names(&fs, "MIXED"), ["Copy", "Foo"]);
    assert_eq!(
        fs.copy_file(Path::new("mixed/foo"), Path::new("mixed/FOO"))
            .unwrap_err()
            .kind(),
        VfsErrorKind::InvalidInput
    );
    fs.remove_file(Path::new("MIXED/cOpy")).unwrap();
    assert_eq!(names(&fs, "mixed"), ["Foo"]);
}

#[test]
fn insensitive_create_publish_and_directory_removal_reject_equivalent_names() {
    let fs = MemFs::new_case_insensitive();
    fs.create_dir_all(Path::new("Root/Inner")).unwrap();
    fs.create_dir_all(Path::new("ROOT/INNER")).unwrap();
    assert_eq!(
        fs.create_dir(Path::new("root/inner")).unwrap_err().kind(),
        VfsErrorKind::AlreadyExists
    );
    fs.publish_new(Path::new("root/inner/Name"), b"x").unwrap();
    assert_eq!(
        fs.publish_new(Path::new("ROOT/INNER/name"), b"y")
            .unwrap_err()
            .kind(),
        VfsErrorKind::AlreadyExists
    );
    assert_eq!(names(&fs, "root/INNER"), ["Name"]);
    fs.remove_file(Path::new("root/INNER/NAME")).unwrap();
    fs.remove_dir(Path::new("ROOT/inner")).unwrap();
    assert!(names(&fs, "root").is_empty());
    fs.create_dir_all(Path::new("root/Child/Leaf")).unwrap();
    fs.remove_dir_all(Path::new("ROOT/chILD")).unwrap();
    assert!(names(&fs, "ROOT").is_empty());
}

#[test]
fn rename_in_place_rekeys_only_spelling_and_keeps_inode() {
    let fs = MemFs::new_case_insensitive();
    fs.write(Path::new("Name"), b"data").unwrap();
    fs.fsync(Path::new("NAME")).unwrap();
    let old = fs.file_inodes(Path::new("name")).unwrap();
    fs.rename(Path::new("NAME"), Path::new("nAmE")).unwrap();
    fs.rename(Path::new("name"), Path::new("nAmE")).unwrap();
    assert_eq!(fs.file_inodes(Path::new("NAME")).unwrap(), old);
    fs.audit_refs();
    assert_eq!(fs.read(Path::new("NAME")).unwrap(), b"data");
    assert_eq!(
        fs.rename(Path::new("missing"), Path::new("MISSING"))
            .unwrap_err()
            .kind(),
        VfsErrorKind::NotFound
    );
}

#[test]
fn case_only_directory_rename_keeps_children_and_spelling() {
    let fs = MemFs::new_case_insensitive();
    fs.create_dir_all(Path::new("Outer/Child")).unwrap();
    fs.write(Path::new("Outer/Child/Leaf"), b"x").unwrap();
    fs.rename(Path::new("outer"), Path::new("OUTER")).unwrap();
    fs.rename(Path::new("outer/CHILD"), Path::new("OUTER/cHiLd"))
        .unwrap();
    assert_eq!(names(&fs, "OUTER"), ["cHiLd"]);
    assert_eq!(names(&fs, "outer/child"), ["Leaf"]);
    assert_eq!(fs.read(Path::new("OuTeR/CHILD/lEaF")).unwrap(), b"x");
    assert_eq!(
        fs.rename(Path::new("outer"), Path::new("OUTER/inside"))
            .unwrap_err()
            .kind(),
        VfsErrorKind::InvalidInput
    );
}

#[test]
fn nested_file_spelling_is_durable_only_after_parent_sync() {
    let fs = MemFs::new_case_insensitive();
    fs.create_dir(Path::new("Parent")).unwrap();
    fs.write(Path::new("Parent/Mixed"), b"x").unwrap();
    fs.fsync(Path::new("PARENT")).unwrap();
    fs.rename(Path::new("parent/mixed"), Path::new("PARENT/MIXED"))
        .unwrap();
    assert_eq!(names(&fs, "parent"), ["MIXED"]);
    fs.fsync(Path::new("parent/mixed")).unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(names(&fs, "PARENT"), ["Mixed"]);
    fs.rename(Path::new("PARENT/mixed"), Path::new("parent/MiXeD"))
        .unwrap();
    fs.fsync(Path::new("PARENT")).unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(names(&fs, "parent"), ["MiXeD"]);
}

#[test]
fn nested_directory_spelling_and_carried_data_follow_durable_names() {
    let fs = MemFs::new_case_insensitive();
    fs.create_dir_all(Path::new("Parent/Child")).unwrap();
    fs.fsync(Path::new("Parent")).unwrap();
    fs.rename(Path::new("PARENT/child"), Path::new("parent/CHILD"))
        .unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(names(&fs, "parent"), ["Child"]);
    fs.write(Path::new("parent/child/Data"), b"x").unwrap();
    fs.fsync(Path::new("parent/child/data")).unwrap();
    fs.fsync(Path::new("parent/child")).unwrap();
    fs.rename(Path::new("PARENT/CHILD"), Path::new("PARENT/ChiLD"))
        .unwrap();
    fs.fsync(Path::new("parent")).unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(names(&fs, "parent"), ["ChiLD"]);
    assert_eq!(fs.read(Path::new("PARENT/CHILD/DATA")).unwrap(), b"x");
}

#[test]
fn implicit_root_sync_persists_spelling_of_files_and_directories() {
    let fs = MemFs::new_case_insensitive();
    fs.write(Path::new("File"), b"x").unwrap();
    fs.fsync(Path::new("file")).unwrap();
    fs.rename(Path::new("FILE"), Path::new("fILE")).unwrap();
    fs.fsync(Path::new("file")).unwrap();
    fs.create_dir(Path::new("Dir")).unwrap();
    fs.fsync(Path::new("DIR")).unwrap();
    fs.rename(Path::new("dir"), Path::new("dIR")).unwrap();
    fs.fsync(Path::new("DIR")).unwrap();
    let fs = fs.simulate_restart();
    assert_eq!(fs.read(Path::new("FILE")).unwrap(), b"x");
    assert_eq!(
        fs.metadata(Path::new("dir")).unwrap().file_type,
        FileType::Dir
    );
    assert_eq!(
        fs.read_dir(Path::new("")).unwrap_err().kind(),
        VfsErrorKind::InvalidInput
    );
    assert!(fs.root_names().iter().any(|n| n == "fILE"));
    assert!(fs.root_names().iter().any(|n| n == "dIR"));
}

#[test]
fn folds_non_ascii_but_keeps_supplementary_and_windows_identity_cases() {
    let fs = MemFs::new_case_insensitive();
    for (source, alias) in [("École", "éCOLE"), ("Σ", "σ"), ("Ä", "ä"), ("Ж", "ж")] {
        fs.write(Path::new(source), b"x").unwrap();
        assert_eq!(fs.read(Path::new(alias)).unwrap(), b"x");
    }
    for distinct in ["ς", "Σ", "I", "ı", "S", "ſ", "𐐀", "𐐨"] {
        fs.create_dir(Path::new(distinct))
            .unwrap_or_else(|e| assert_eq!(e.kind(), VfsErrorKind::AlreadyExists));
    }
    assert_eq!(
        fs.metadata(Path::new("𐐀")).unwrap().file_type,
        FileType::Dir
    );
    assert_eq!(
        fs.metadata(Path::new("𐐨")).unwrap().file_type,
        FileType::Dir
    );
    assert_eq!(
        fs.metadata(Path::new("ς")).unwrap().file_type,
        FileType::Dir
    );
    assert_eq!(
        fs.metadata(Path::new("Σ")).unwrap().file_type,
        FileType::File
    );
}

#[test]
fn crash_policy_and_outcomes_distinguish_the_spellings() {
    let fs = MemFs::new_case_insensitive();
    fs.write(Path::new("Mixed"), b"x").unwrap();
    fs.fsync(Path::new("mixed")).unwrap();
    fs.rename(Path::new("MIXED"), Path::new("MiXeD")).unwrap();
    assert_eq!(fs.crash_outcomes().count(), 2);
    let selected = CrashPolicy::lose().rule(PathMatcher::exact("mIxEd"), CrashOutcome::Keep);
    let fresh = fs.simulate_restart_with(&selected).unwrap();
    assert!(fresh.root_names().iter().any(|n| n == "MiXeD"));
    let selected = CrashPolicy::lose().rule(PathMatcher::file_name("mixed"), CrashOutcome::Keep);
    fresh
        .rename(Path::new("MiXeD"), Path::new("MIXED"))
        .unwrap();
    let fresh = fresh.simulate_restart_with(&selected).unwrap();
    assert!(fresh.root_names().iter().any(|n| n == "MIXED"));
}

#[test]
fn mode_survives_forks_processes_and_locks() {
    let fs = MemFs::new_case_insensitive();
    fs.write(Path::new("File"), b"x").unwrap();
    let other = fs.another_process();
    let _hold = fs.lock_exclusive(Path::new("FILE")).unwrap();
    assert_eq!(
        other
            .try_lock(Path::new("file"), crate::LockMode::Exclusive)
            .unwrap_err()
            .kind(),
        VfsErrorKind::Locked
    );
    let fork = fs.fork();
    assert_eq!(fork.read(Path::new("fILE")).unwrap(), b"x");
    let fresh = fs.simulate_restart();
    assert_eq!(
        fresh.read(Path::new("fILE")).unwrap_err().kind(),
        VfsErrorKind::NotFound
    );
    fresh.write(Path::new("New"), b"y").unwrap();
    assert_eq!(fresh.read(Path::new("NEW")).unwrap(), b"y");
}

#[cfg(feature = "model-trace")]
#[test]
fn case_only_rename_is_an_in_place_trace_action_and_aliases_share_ids() {
    let fs = MemFs::new_case_insensitive();
    let trace = fs.trace_durability().unwrap();
    fs.create_dir(Path::new("Dir")).unwrap();
    fs.write(Path::new("Dir/File"), b"x").unwrap();
    fs.rename(Path::new("DIR/FILE"), Path::new("dir/fILE"))
        .unwrap();
    fs.fsync(Path::new("DIR/file")).unwrap();
    fs.rename(Path::new("dir"), Path::new("dIR")).unwrap();
    fs.write(Path::new("DIR/FILE"), b"y").unwrap();
    let events = trace.events();
    let path = |event: &crate::model_trace::DurabilityEvent| match event.action {
        crate::model_trace::DurabilityAction::CreateFile { path, .. }
        | crate::model_trace::DurabilityAction::SyncFile { path }
        | crate::model_trace::DurabilityAction::WriteFile { path, .. }
        | crate::model_trace::DurabilityAction::Rename { path } => Some(path),
        _ => None,
    };
    assert_eq!(path(&events[2]), path(&events[1]));
    assert_eq!(path(&events[3]), path(&events[1]));
    assert_eq!(path(&events[5]), path(&events[1]));
    assert!(matches!(
        events[2].action,
        crate::model_trace::DurabilityAction::Rename { .. }
    ));
    assert!(matches!(
        events[4].action,
        crate::model_trace::DurabilityAction::Rename { .. }
    ));
    assert!(!matches!(
        events[2].action,
        crate::model_trace::DurabilityAction::Move { .. }
    ));
}
