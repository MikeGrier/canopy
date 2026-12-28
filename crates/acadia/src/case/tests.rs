// Copyright (c) Michael Grier.

use super::windows_upcase;

#[test]
fn windows_upcase_keeps_ascii_and_identity() {
    for (source, upper) in [
        (0x0000, 0x0000),
        (0x0020, 0x0020),
        (0x0030, 0x0030),
        (0x0041, 0x0041),
        (0x005A, 0x005A),
        (0x0061, 0x0041),
        (0x007A, 0x005A),
        (0x007B, 0x007B),
        (0x0080, 0x0080),
        (0x00DF, 0x00DF),
        (0x0131, 0x0131),
        (0x017F, 0x017F),
    ] {
        assert_eq!(windows_upcase(source), upper, "{source:04X}");
    }
}

#[test]
fn windows_upcase_covers_non_ascii_and_run_boundaries() {
    for (source, upper) in [
        (0x00E0, 0x00C0),
        (0x00F6, 0x00D6),
        (0x00F7, 0x00F7),
        (0x00FF, 0x0178),
        (0x0100, 0x0100),
        (0x0101, 0x0100),
        (0x0102, 0x0102),
        (0x03C2, 0x03C2),
        (0x03C3, 0x03A3),
        (0x1C80, 0x1C80),
        (0x1E9E, 0x1E9E),
        (0x212A, 0x212A),
        (0x212B, 0x212B),
        (0xAB70, 0xAB70),
        (0xABBF, 0xABBF),
        (0x13A0, 0x13A0),
        (0x13EF, 0x13EF),
        (0xD7FF, 0xD7FF),
        (0xD800, 0xD800),
        (0xDBFF, 0xDBFF),
        (0xDC00, 0xDC00),
        (0xDFFF, 0xDFFF),
        (0xE000, 0xE000),
        (0xFFFF, 0xFFFF),
    ] {
        assert_eq!(windows_upcase(source), upper, "{source:04X}");
    }
}

#[test]
fn every_code_unit_is_covered_by_at_most_one_run() {
    let runs = super::windows_upcase::RUNS;
    let mut seen = [false; 65536];
    let mut mappings = 0;
    let mut previous = None;
    for &(start, delta, length, stride) in runs {
        assert!(length > 0 && stride > 0 && delta != 0);
        assert!(previous.is_none_or(|last| last < start));
        previous = Some(start + u16::from(stride) * (u16::from(length) - 1));
        for i in 0..u16::from(length) {
            let source = start + i * u16::from(stride);
            assert!(!seen[usize::from(source)], "{source:04X}");
            assert_ne!(source.wrapping_add(delta), source);
            assert_eq!(windows_upcase(source), source.wrapping_add(delta));
            seen[usize::from(source)] = true;
            mappings += 1;
        }
    }
    assert_eq!(mappings, 973);
    for (i, mapped) in seen.into_iter().enumerate() {
        if !mapped {
            assert_eq!(windows_upcase(i as u16), i as u16);
        }
    }
}
