// Copyright (c) Michael Grier.

use super::*;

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
