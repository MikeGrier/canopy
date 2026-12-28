// Copyright (c) Michael Grier.

//! The Windows, locale-independent comparison used by case-insensitive VFS names.

mod windows_upcase;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum CaseMode {
    #[default]
    Sensitive,
    Insensitive,
}

/// Uppercase for one UTF-16 code unit, not a Unicode scalar or a locale-sensitive fold.
pub(crate) fn windows_upcase(unit: u16) -> u16 {
    let runs = windows_upcase::RUNS;
    let i = runs.partition_point(|&(start, _, _, _)| start <= unit);
    if i == 0 {
        return unit;
    }
    let (start, delta, length, stride) = runs[i - 1];
    let offset = unit - start;
    if offset.is_multiple_of(u16::from(stride)) && offset / u16::from(stride) < u16::from(length) {
        unit.wrapping_add(delta)
    } else {
        unit
    }
}

pub(crate) fn fold(name: &str) -> String {
    let units: Vec<_> = name.encode_utf16().map(windows_upcase).collect();
    String::from_utf16(&units).expect("upcase preserves surrogate pairs")
}

#[cfg(test)]
mod tests;
