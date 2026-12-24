// Copyright (c) Michael Grier.

use super::*;
use crate::{
    GENESIS_FORMAT_VERSION, Migration, PUBLICATION_RECORD_NAME,
    RECORD_LOG_MIGRATABLE_FORMAT_VERSION,
};
use acadia::{Fault, FaultOp, FaultPolicy, FaultyFs, PathMatcher, When};
use std::path::Path;

fn set_version(vfs: &Arc<dyn Vfs>, root: &Path, version: u32) {
    let marker = root.join(MARKER_NAME);
    let mut genesis: serde_json::Value =
        serde_json::from_slice(&vfs.read(&marker).unwrap()).unwrap();
    genesis["format_version"] = serde_json::Value::from(version);
    vfs.write(&marker, &serde_json::to_vec_pretty(&genesis).unwrap())
        .unwrap();
    vfs.fsync(&marker).unwrap();
}

fn version(vfs: &Arc<dyn Vfs>, root: &Path) -> u32 {
    let genesis: serde_json::Value =
        serde_json::from_slice(&vfs.read(&root.join(MARKER_NAME)).unwrap()).unwrap();
    genesis["format_version"].as_u64().unwrap() as u32
}

fn framed(payload: &[u8]) -> bool {
    payload.len() >= 10
        && payload[..8]
            .iter()
            .all(|byte| byte.is_ascii_digit() || matches!(byte, b'a'..=b'f'))
        && payload[8] == b' '
        && payload.last() == Some(&b'\n')
}

#[test]
fn v6_nonempty_logs_migrate_before_recovery_and_group_directory_debt() {
    let (vfs, store) = fresh_store();
    let root = store.root().to_path_buf();
    store
        .write_document_replicated_as(name("tickets"), &doc("record"), &body(b"v1"), &nonce("w1"))
        .unwrap();
    let digest = body(b"v1").digest().to_hex();
    drop(store);
    let commit = root.join(crate::commit_log::LOG_NAME);
    let debt = root.join(crate::store::DIR_SYNC_DEBT_NAME);
    let publication = root.join(PUBLICATION_RECORD_NAME);
    vfs.write(
        &commit,
        b"{\"type\":\"begin\",\"txn\":\"TX1\"}\n{\"type\":\"end\",\"txn\":\"TX1\"}\n",
    )
    .unwrap();
    vfs.write(&debt, b"namespace/p0/TICKETS\nnamespace/p1/TICKETS\n")
        .unwrap();
    let publication_payload = format!(
        "{{\"node\":\"tickets\",\"document\":\"record\",\"digest\":\"{digest}\",\"nonce\":\"w1\"}}\n"
    );
    vfs.write(&publication, publication_payload.as_bytes())
        .unwrap();
    set_version(&vfs, &root, RECORD_LOG_MIGRATABLE_FORMAT_VERSION);

    assert!(matches!(
        Store::open_unsourced(Arc::clone(&vfs), root.clone()),
        Err(StoreError::MigrationRequired { found, .. })
            if found == RECORD_LOG_MIGRATABLE_FORMAT_VERSION
    ));
    assert_eq!(
        Store::migrate(Arc::clone(&vfs), root.clone()).unwrap(),
        Migration::Migrated
    );
    assert_eq!(version(&vfs, &root), GENESIS_FORMAT_VERSION);
    let commit_bytes = vfs.read(&commit).unwrap();
    assert!(
        commit_bytes
            .split_inclusive(|byte| *byte == b'\n')
            .all(framed)
    );
    let debt_bytes = vfs.read(&debt).unwrap();
    assert!(framed(&debt_bytes));
    let debt_payload = &debt_bytes[9..debt_bytes.len() - 1];
    let paths: Vec<String> = serde_json::from_slice(debt_payload).unwrap();
    assert_eq!(paths, ["namespace/p0/TICKETS", "namespace/p1/TICKETS"]);
    assert!(framed(&vfs.read(&publication).unwrap()));

    let reopened = Store::open_unsourced(vfs, root).unwrap();
    assert_eq!(reopened.commit_log().read().unwrap().len(), 2);
    assert_eq!(
        reopened.read_body(name("tickets"), &doc("record")).unwrap(),
        Some(body(b"v1"))
    );
}

#[test]
fn a_current_marker_resumes_an_interrupted_legacy_conversion() {
    let (vfs, store) = fresh_store();
    let root = store.root().to_path_buf();
    drop(store);
    let commit = root.join(crate::commit_log::LOG_NAME);
    vfs.write(&commit, b"{\"type\":\"begin\",\"txn\":\"TX1\"}\n")
        .unwrap();
    let reopened = Store::open_unsourced(Arc::clone(&vfs), root.clone()).unwrap();
    assert_eq!(reopened.commit_log().read().unwrap().len(), 1);
    assert!(framed(&vfs.read(&commit).unwrap()));
}

#[test]
fn the_marker_barrier_lands_before_log_conversion_and_retries_after_failure() {
    let root = PathBuf::from("barrier");
    let temp = root.join(".commit-log.record-log-migration");
    let policy = FaultPolicy::new().inject_matching(
        FaultOp::Rename,
        PathMatcher::exact(&temp),
        Fault::io_error(),
        When::Once,
    );
    let faulty = Arc::new(FaultyFs::new(MemFs::new(), policy));
    let vfs: Arc<dyn Vfs> = faulty.clone();
    vfs.create_dir_all(&root).unwrap();
    drop(Store::init_unsourced(Arc::clone(&vfs), root.clone(), test_config()).unwrap());
    let commit = root.join(crate::commit_log::LOG_NAME);
    let legacy = b"{\"type\":\"begin\",\"txn\":\"TX1\"}\n";
    vfs.write(&commit, legacy).unwrap();
    set_version(&vfs, &root, RECORD_LOG_MIGRATABLE_FORMAT_VERSION);

    assert!(Store::migrate(Arc::clone(&vfs), root.clone()).is_err());
    assert_eq!(version(&vfs, &root), GENESIS_FORMAT_VERSION);
    assert_eq!(vfs.read(&commit).unwrap(), legacy);
    assert_eq!(
        Store::migrate(Arc::clone(&vfs), root.clone()).unwrap(),
        Migration::AlreadyCurrent
    );
    assert!(framed(&vfs.read(&commit).unwrap()));
    Store::open_unsourced(vfs, root).unwrap();
}

#[test]
fn checksummed_corruption_is_not_treated_as_a_legacy_log() {
    let (vfs, store) = fresh_store();
    let root = store.root().to_path_buf();
    drop(store);
    let commit = root.join(crate::commit_log::LOG_NAME);
    vfs.write(&commit, b"00000000 A\nf23d3e1a B\n").unwrap();
    assert!(matches!(
        Store::open_unsourced(vfs, root),
        Err(StoreError::CommitLog(
            crate::commit_log::CommitLogError::Malformed(_)
        ))
    ));
}
