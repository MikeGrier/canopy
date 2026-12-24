// Copyright (c) Michael Grier.

use std::ffi::OsStr;
use std::path::Path;

use super::lock_trace_validation::{
    Availability, Model, Search, Tlc, Verdict, artifact_dir, configuration, dfs_verdict,
    java_available, missing, model_of, pin, reconcile, trace_depth, verdict,
};

#[test]
fn a_different_jar_digest_is_an_explicit_error() {
    let dir = artifact_dir().unwrap();
    let jar = dir.join("wrong.jar");
    std::fs::write(&jar, b"not the pinned TLC").unwrap();
    let error = Tlc::locate(None, Some(jar.as_os_str()), None, None).unwrap_err();
    assert!(error.contains("expected") && error.contains(&pin().sha256));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_missing_jar_is_unavailable_not_an_error() {
    let dir = artifact_dir().unwrap();
    let jar = dir.join("missing.jar");
    assert!(matches!(
        Tlc::locate(None, Some(jar.as_os_str()), None, None).unwrap(),
        Availability::Missing(_)
    ));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_missing_java_is_unavailable_not_an_error() {
    assert!(!java_available(OsStr::new("this-java-executable-does-not-exist-for-acadia")).unwrap());
}

#[test]
fn a_missing_toolchain_is_a_failure_only_when_required() {
    assert!(missing(false, "missing JDK").is_ok());
    assert_eq!(
        missing(true, "missing JDK").unwrap_err(),
        "TLC validation required: missing JDK"
    );
}

#[test]
fn the_shared_pin_is_the_published_digest() {
    let pin = pin();
    assert_eq!(pin.sha256.len(), 64);
    assert!(pin.url.ends_with("/v1.8.0/tla2tools.jar"));
}

#[test]
fn a_postcondition_failure_is_the_only_rejection() {
    let line = "Error: Postcondition TraceAccepted at line 1, col 1 to line 2, col 2 of module BoundedLockTrace is false.";
    assert_eq!(verdict(Some(10), line).unwrap(), Verdict::Rejected);
    assert_eq!(
        verdict(Some(0), "No error has been found").unwrap(),
        Verdict::Accepted
    );
    assert!(verdict(Some(10), "Error: Assumption is false.").is_err());
    assert!(verdict(Some(12), line).is_err());
    assert!(verdict(Some(0), "an unrelated success-shaped output").is_err());
}

#[test]
fn dfs_must_report_the_witness_or_exhaust_the_search() {
    assert_eq!(
        dfs_verdict(
            Some(12),
            "Error: Invariant Witness_TraceComplete is violated."
        )
        .unwrap(),
        Search::Complete
    );
    assert_eq!(
        dfs_verdict(Some(0), "1 distinct states found.\nFinished in 00s").unwrap(),
        Search::Exhausted
    );
    assert!(dfs_verdict(Some(12), "Error: Invariant Other is violated.").is_err());
    assert!(dfs_verdict(Some(0), "unrelated output").is_err());
}

#[test]
fn disagreement_between_searches_is_an_error_not_a_trace_rejection() {
    assert_eq!(
        reconcile(Search::Complete, Verdict::Accepted, false).unwrap(),
        Verdict::Accepted
    );
    assert_eq!(
        reconcile(Search::Exhausted, Verdict::Rejected, false).unwrap(),
        Verdict::Rejected
    );
    assert!(
        reconcile(Search::Complete, Verdict::Rejected, false)
            .unwrap_err()
            .contains("disagree")
    );
    assert!(
        reconcile(Search::Exhausted, Verdict::Accepted, true)
            .unwrap_err()
            .contains("disagree")
    );
    assert_eq!(
        reconcile(Search::Complete, Verdict::Rejected, true).unwrap(),
        Verdict::Rejected
    );
}

#[test]
fn config_quotes_paths_and_sets_both_constants_from_the_trace() {
    let config = configuration(Path::new("trace with \"quotes\"")).unwrap();
    assert!(config.contains("TraceFile = \"trace with \\\"quotes\\\"\""));
    assert!(config.contains("Procs <- TraceProcs"));
    assert!(config.contains("Bounded <- TraceBounded"));
    assert!(config.contains("POSTCONDITION TraceAccepted"));
}

#[test]
fn trace_depth_counts_records_not_blank_lines_and_rejects_empty_traces() {
    let dir = artifact_dir().unwrap();
    let path = dir.join("trace.ndjson");
    std::fs::write(&path, "{}\n\n{}\n").unwrap();
    assert_eq!(trace_depth(&path).unwrap(), 3);
    std::fs::write(&path, "\n").unwrap();
    assert!(
        trace_depth(&path)
            .unwrap_err()
            .contains("empty model trace")
    );
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn vfs_contract_metadata_dispatches_without_changing_legacy_memfs_metadata() {
    let dir = artifact_dir().unwrap();
    let path = dir.join("metadata.ndjson");
    std::fs::write(
        &path,
        "{\"event\":\"Metadata\",\"model\":\"VfsDurability\",\"paths\":[],\"parents\":[]}\n",
    )
    .unwrap();
    assert_eq!(model_of(&path).unwrap(), Model::VfsDurability);
    std::fs::write(
        &path,
        "{\"event\":\"Metadata\",\"paths\":[],\"parents\":[]}\n",
    )
    .unwrap();
    assert_eq!(model_of(&path).unwrap(), Model::MemFsDurability);
    std::fs::remove_dir_all(dir).unwrap();
}
