// Copyright (c) Michael Grier.

use std::cell::Cell;

use super::*;

/// A scratch directory removed when the test ends.
struct Scratch(PathBuf);

impl Scratch {
    fn new(tag: &str) -> Self {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let path = std::env::temp_dir().join(format!(
            "acadia-os-{}-{tag}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let _ = fs::remove_dir_all(&path);
        fs::create_dir_all(&path).unwrap();
        Scratch(path)
    }
}

impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

#[test]
fn a_taken_staging_name_is_skipped_and_left_alone() {
    let dir = Scratch::new("stale-stage");
    let target = dir.0.join("record");
    let stale = dir.0.join("record.publishing.stale");
    let fresh = dir.0.join("record.publishing.fresh");
    fs::write(&stale, b"left by a crash").unwrap();
    let mut names = [stale.clone(), fresh.clone()].into_iter();

    publish_staged(&target, b"published", || names.next()).unwrap();

    assert_eq!(fs::read(&target).unwrap(), b"published");
    assert_eq!(fs::read(&stale).unwrap(), b"left by a crash");
    assert!(!fresh.exists(), "the staging sibling used is removed");
}

#[test]
fn a_publication_whose_every_staging_name_is_taken_does_not_claim_the_target() {
    let dir = Scratch::new("all-stale");
    let target = dir.0.join("record");
    let stale = dir.0.join("record.publishing.stale");
    fs::write(&stale, b"left by a crash").unwrap();
    let tried = Cell::new(0);

    let error = publish_staged(&target, b"published", || {
        tried.set(tried.get() + 1);
        Some(stale.clone())
    })
    .unwrap_err();

    assert_eq!(error.kind(), VfsErrorKind::Other);
    assert_eq!(tried.get(), STAGING_ATTEMPTS);
    assert!(!target.exists());
    assert_eq!(fs::read(&stale).unwrap(), b"left by a crash");
}

#[test]
fn a_taken_target_still_refuses_after_a_taken_staging_name() {
    let dir = Scratch::new("stale-and-taken");
    let target = dir.0.join("record");
    let stale = dir.0.join("record.publishing.stale");
    let fresh = dir.0.join("record.publishing.fresh");
    fs::write(&target, b"first").unwrap();
    fs::write(&stale, b"left by a crash").unwrap();
    let mut names = [stale, fresh.clone()].into_iter();

    let error = publish_staged(&target, b"second", || names.next()).unwrap_err();

    assert_eq!(error.kind(), VfsErrorKind::AlreadyExists);
    assert_eq!(fs::read(&target).unwrap(), b"first");
    assert!(!fresh.exists(), "the staging sibling used is removed");
}

#[test]
fn a_failure_after_staging_removes_only_its_own_sibling() {
    let dir = Scratch::new("staged-failure");
    let target = dir.0.join("record");
    fs::write(&target, b"first").unwrap();
    let stale = (0..3)
        .map(|i| dir.0.join(format!("record.publishing.stale-{i}")))
        .collect::<Vec<_>>();
    for (i, path) in stale.iter().enumerate() {
        fs::write(path, [i as u8; 8]).unwrap();
    }
    let fresh = dir.0.join("record.publishing.fresh");
    let mut names = stale.iter().chain([&fresh]).cloned();
    let mut cleaned = 0;
    let error = publish_staged_with(
        &target,
        b"second",
        || names.next(),
        |staging| {
            cleaned += 1;
            assert_eq!(staging, fresh);
            assert_eq!(fs::read(staging).unwrap(), b"second");
            assert_eq!(fs::read(&target).unwrap(), b"first");
            fs::remove_file(staging)
        },
    )
    .unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::AlreadyExists);
    assert_eq!(error.op(), "publish_new");
    assert_eq!(cleaned, 1);
    assert!(!fresh.exists());
    assert_eq!(fs::read(&target).unwrap(), b"first");
    for (i, path) in stale.iter().enumerate() {
        assert_eq!(fs::read(path).unwrap(), [i as u8; 8]);
    }
    assert_eq!(fs::read_dir(&dir.0).unwrap().count(), stale.len() + 1);
}

#[cfg(unix)]
#[test]
fn a_failed_staging_removal_after_placement_leaves_the_whole_target_and_sibling() {
    use std::os::unix::fs::MetadataExt;

    let dir = Scratch::new("staged-unlink-failure");
    let target = dir.0.join("record");
    let staging = dir.0.join("record.publishing.fresh");
    #[cfg(feature = "model-trace")]
    let trace = OsFs::new().trace_durability(&dir.0).unwrap();
    let mut attempts = 0;
    let error = publish_staged_with(
        &target,
        b"whole",
        || Some(staging.clone()),
        |path| {
            attempts += 1;
            assert_eq!(path, staging);
            assert_eq!(fs::read(path).unwrap(), b"whole");
            assert_eq!(fs::read(&target).unwrap(), b"whole");
            Err(io::Error::from(io::ErrorKind::PermissionDenied))
        },
    )
    .unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::PermissionDenied);
    assert_eq!(error.op(), "publish_new");
    assert_eq!(attempts, 2, "the failed first cleanup is retried once");
    let target_meta = fs::metadata(&target).unwrap();
    let staging_meta = fs::metadata(&staging).unwrap();
    assert_eq!(target_meta.dev(), staging_meta.dev());
    assert_eq!(target_meta.ino(), staging_meta.ino());
    assert_eq!(target_meta.nlink(), 2);
    assert_eq!(fs::read(&target).unwrap(), b"whole");
    assert_eq!(fs::read(&staging).unwrap(), b"whole");
    #[cfg(feature = "model-trace")]
    assert!(matches!(
        &trace.events()[0].action,
        crate::model_trace::VfsDurabilityAction::PublishNew { value, .. } if value == "77686f6c65"
    ));
}

#[cfg(unix)]
#[test]
fn a_recovered_staging_removal_still_reports_the_failed_publication() {
    let dir = Scratch::new("staged-unlink-retry");
    let target = dir.0.join("record");
    let staging = dir.0.join("record.publishing.fresh");
    let mut attempts = 0;
    let error = publish_staged_with(
        &target,
        b"whole",
        || Some(staging.clone()),
        |path| {
            attempts += 1;
            assert_eq!(fs::read(&target).unwrap(), b"whole");
            if attempts == 1 {
                Err(io::Error::from(io::ErrorKind::PermissionDenied))
            } else {
                fs::remove_file(path)
            }
        },
    )
    .unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::PermissionDenied);
    assert_eq!(attempts, 2);
    assert_eq!(fs::read(&target).unwrap(), b"whole");
    assert!(!staging.exists());
}

#[test]
fn a_path_naming_no_file_is_invalid_input() {
    let error =
        publish_staged(Path::new("/"), b"x", || publishing_path(Path::new("/"))).unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::InvalidInput);
}

#[test]
fn every_staging_name_a_publication_tries_is_recognised_as_its_own() {
    for target in ["record", ".store", "a.b", "publishing"] {
        let path = Path::new("/root").join(target);
        for _ in 0..10 {
            let staging = publishing_path(&path).unwrap();
            let name = staging
                .file_name()
                .unwrap()
                .to_str()
                .expect("UTF-8 staging name");
            assert!(crate::is_publication_staging_of(name, target), "{name:?}");
            assert!(!crate::is_publication_staging_of(name, "other"));
        }
    }
}

/// Windows refuses for a while to remove the last link of a file whose other link was removed
/// while an outside opener -- a scanner of new files -- still held it, so a publication is a
/// move there and leaves its file with one name.
#[test]
fn a_published_file_can_be_replaced_by_a_rename_at_once() {
    let dir = Scratch::new("replace-published");
    let fs_ = OsFs::new();
    for round in 0..40 {
        let target = dir.0.join(format!("record-{round}"));
        fs_.publish_new(&target, b"published").unwrap();
        let replacement = dir.0.join(format!("record-{round}.tmp"));
        fs::write(&replacement, b"replaced").unwrap();
        fs::rename(&replacement, &target).unwrap_or_else(|e| panic!("round {round}: {e}"));
        assert_eq!(fs::read(&target).unwrap(), b"replaced");
    }
}

#[test]
#[cfg(windows)]
fn long_publication_paths_preserve_no_replace_and_allow_immediate_replacement() {
    let dir = Scratch::new("long-publish");
    let parent = dir
        .0
        .join("a".repeat(120))
        .join("b".repeat(120))
        .join("long-publication");
    fs::create_dir_all(&parent).unwrap();
    let target = parent.join("record");
    let os = OsFs::new();
    os.publish_new(&target, b"first").unwrap();
    assert_eq!(
        os.publish_new(&target, b"second").unwrap_err().kind(),
        VfsErrorKind::AlreadyExists
    );
    assert_eq!(fs::read(&target).unwrap(), b"first");
    let replacement = parent.join("replacement");
    fs::write(&replacement, b"replacement").unwrap();
    fs::rename(replacement, &target).unwrap();
    assert_eq!(fs::read(&target).unwrap(), b"replacement");
}

#[test]
fn a_publication_racing_a_directory_of_its_name_refuses() {
    let dir = Scratch::new("directory-taken");
    let target = dir.0.join("record");
    fs::create_dir(&target).unwrap();
    let error = OsFs::new().publish_new(&target, b"x").unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::AlreadyExists);
    assert!(target.is_dir());
    assert_eq!(
        fs::read_dir(&dir.0).unwrap().count(),
        1,
        "no staging sibling is left"
    );
}

#[cfg(unix)]
#[test]
fn metadata_follows_a_link_and_a_listing_names_it() {
    let dir = Scratch::new("links");
    let target = dir.0.join("target");
    fs::write(&target, b"bytes").unwrap();
    std::os::unix::fs::symlink(&target, dir.0.join("link")).unwrap();
    std::os::unix::fs::symlink(dir.0.join("nowhere"), dir.0.join("dangling")).unwrap();
    let os = OsFs::new();

    let followed = os.metadata(&dir.0.join("link")).unwrap();
    assert_eq!(followed.file_type, FileType::File);
    assert_eq!(followed.len, 5);
    assert!(!os.exists(&dir.0.join("dangling")).unwrap());
    let mut listed: Vec<_> = os
        .read_dir(&dir.0)
        .unwrap()
        .into_iter()
        .map(|entry| (entry.file_name, entry.file_type))
        .collect();
    listed.sort_by(|a, b| a.0.cmp(&b.0));
    assert_eq!(
        listed,
        [
            ("dangling".to_owned(), FileType::Other),
            ("link".to_owned(), FileType::Other),
            ("target".to_owned(), FileType::File),
        ]
    );
    let moved = dir.0.join("moved");
    os.rename(&dir.0.join("link"), &moved).unwrap();
    assert_eq!(fs::read_link(&moved).unwrap(), target);
    os.remove_file(&moved).unwrap();
    assert!(!moved.exists());
    assert_eq!(fs::read(target).unwrap(), b"bytes");
}

/// A Unix entry that cannot cross the UTF-8 VFS contract makes the listing a typed refusal.
#[cfg(target_os = "linux")]
#[test]
fn a_non_utf8_directory_entry_refuses_a_listing() {
    use std::os::unix::ffi::OsStringExt;

    let dir = Scratch::new("non-utf8-entry");
    let name = std::ffi::OsString::from_vec(vec![0xFF]);
    fs::write(dir.0.join(name), b"foreign entry").unwrap();

    let error = OsFs::new().read_dir(&dir.0).unwrap_err();
    assert_eq!(error.kind(), VfsErrorKind::InvalidInput);
    assert_eq!(error.op(), "read_dir");
}

/// A read of more than any buffer can hold is an error, never an abort.
#[cfg(unix)]
#[test]
fn a_read_no_buffer_can_hold_is_an_error() {
    let dir = Scratch::new("huge-read");
    let path = dir.0.join("sparse");
    fs::File::create(&path).unwrap().set_len(1 << 43).unwrap();
    let refused = OsFs::new().read_at(&path, 0, usize::MAX).unwrap_err();
    assert_eq!(refused.kind(), VfsErrorKind::StorageFull);
    assert_eq!(refused.op(), "read_at");
}
