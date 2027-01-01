// Copyright (c) Michael Grier.

use super::*;

fn write_trace(dir: &Path, name: &str, source: &str, path: u32) -> PathBuf {
    let file = dir.join(name);
    std::fs::write(
        &file,
        format!(
            "{{\"event\":\"Metadata\",\"model\":\"MemFsDurability\",\"source\":\"{source}\",\"seq\":0,\"paths\":[1,2],\"parents\":[{{\"path\":1,\"parent\":0}},{{\"path\":2,\"parent\":0}}],\"moves\":[]}}\n\
             {{\"model\":\"MemFsDurability\",\"source\":\"{source}\",\"seq\":1,\"event\":\"CreateDir\",\"path\":{path}}}\n"
        ),
    )
    .unwrap();
    file
}

#[cfg(windows)]
#[test]
fn a_publication_waits_out_a_reader_holding_its_target() {
    use std::os::windows::fs::OpenOptionsExt;
    use windows_sys::Win32::Storage::FileSystem::FILE_SHARE_READ;

    let tmp = crate::tests::TempDir::new("auto_trace_held");
    let file = tmp.path().join("progress.json");
    std::fs::write(&file, b"old").unwrap();
    // Without delete sharing, Windows refuses a rename over the file while this handle is open.
    let held = std::fs::OpenOptions::new()
        .read(true)
        .share_mode(FILE_SHARE_READ)
        .open(&file)
        .unwrap();
    let release = std::thread::spawn(move || {
        test_timers::thread::sleep(Duration::from_millis(100));
        drop(held);
    });
    publish(&file, b"new").unwrap();
    release.join().unwrap();
    assert_eq!(std::fs::read(&file).unwrap(), b"new");
    let names: Vec<_> = std::fs::read_dir(tmp.path())
        .unwrap()
        .map(|entry| entry.unwrap().file_name())
        .collect();
    assert_eq!(names, ["progress.json"]);
}

#[test]
fn concurrent_publications_of_one_file_all_succeed() {
    let tmp = crate::tests::TempDir::new("auto_trace_publish");
    let file = tmp.path().join("progress.json");
    std::thread::scope(|scope| {
        for thread in 0..8 {
            let file = &file;
            scope.spawn(move || {
                for n in 0..25 {
                    publish(file, format!("{thread}-{n}\n").as_bytes()).unwrap();
                }
            });
        }
    });
    let last = std::fs::read_to_string(&file).unwrap();
    assert!(last.ends_with("-24\n"), "{last:?}");
    let names: Vec<String> = std::fs::read_dir(tmp.path())
        .unwrap()
        .map(|entry| entry.unwrap().file_name().to_string_lossy().into_owned())
        .collect();
    assert_eq!(names, ["progress.json"]);
}

#[test]
fn an_exported_trace_is_named_by_its_content_without_its_recorder() {
    let tmp = crate::tests::TempDir::new("auto_trace_export");
    let root = tmp.path().join("exported");
    let a = write_trace(tmp.path(), "a.ndjson", "memfs-durability-1-1", 1);
    let b = write_trace(tmp.path(), "b.ndjson", "memfs-durability-2-7", 1);
    let c = write_trace(tmp.path(), "c.ndjson", "memfs-durability-1-1", 2);

    let first = export(&a, "memfs-durability-1-1", 1, &root).unwrap();
    let again = export(&b, "memfs-durability-2-7", 1, &root).unwrap();
    let other = export(&c, "memfs-durability-1-1", 1, &root).unwrap();

    assert_eq!(first, again);
    assert_ne!(first, other);
    assert_eq!(
        std::fs::read_to_string(&first).unwrap(),
        std::fs::read_to_string(&a).unwrap()
    );
    assert_eq!(
        std::fs::read_to_string(first.with_extension("cfg")).unwrap(),
        configuration_for(Model::MemFsDurability, &first).unwrap()
    );
    let description: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(first.with_extension("json")).unwrap())
            .unwrap();
    assert_eq!(description["source"], "memfs-durability-1-1");
    assert_eq!(description["events"], 1);
    let names: Vec<String> = std::fs::read_dir(&root)
        .unwrap()
        .map(|entry| entry.unwrap().file_name().to_string_lossy().into_owned())
        .collect();
    assert_eq!(names.len(), 6, "{names:?}");
    assert!(
        names.iter().all(|name| !name.ends_with(".tmp")),
        "{names:?}"
    );
}

#[test]
fn sampling_settings_are_explicit() {
    assert_eq!(parse_sample("all"), 100);
    assert_eq!(parse_sample("full"), 100);
    assert_eq!(parse_sample("none"), 0);
    assert_eq!(parse_sample("off"), 0);
    assert_eq!(parse_sample("17%"), 17);
    assert_eq!(parse_seed("0x2a"), 42);
    assert_eq!(parse_seed("42"), 42);
    assert!(std::panic::catch_unwind(|| parse_sample("101")).is_err());
    assert!(std::panic::catch_unwind(|| parse_sample("abc")).is_err());
}

#[test]
fn selection_is_reproducible_and_varies_with_the_key() {
    let config = Config {
        seed: 42,
        sample: 50,
        jobs: 4,
    };
    let mut selected = 0;
    for ordinal in 0..100 {
        assert_eq!(
            choose(config, "named-test", ordinal),
            choose(config, "named-test", ordinal)
        );
        selected += usize::from(choose(config, "named-test", ordinal));
        assert!(choose(
            Config {
                sample: 100,
                ..config
            },
            "named-test",
            ordinal
        ));
        assert!(!choose(
            Config {
                sample: 0,
                ..config
            },
            "named-test",
            ordinal
        ));
    }
    assert!((30..=70).contains(&selected));
    let varied = (0..100).any(|n| choose(config, &format!("test-{n}"), 0));
    let varied_again = (0..100).any(|n| !choose(config, &format!("test-{n}"), 0));
    assert!(varied && varied_again);
}
