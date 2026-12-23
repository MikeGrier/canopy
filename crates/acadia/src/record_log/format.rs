// Copyright (c) Michael Grier.

use super::RecordLogError;

const CHECKSUM_LEN: usize = 8;
const HEX: &[u8; 16] = b"0123456789abcdef";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Status {
    Ok,
    Torn,
    Legacy,
    Corrupt,
}

#[derive(Debug)]
pub(crate) struct Parsed {
    pub(crate) records: Vec<Vec<u8>>,
    pub(crate) status: Status,
    pub(crate) offset: u64,
}

impl Parsed {
    pub(super) fn empty() -> Self {
        Self {
            records: Vec::new(),
            status: Status::Ok,
            offset: 0,
        }
    }
}

pub(super) fn validate_payload(payload: &[u8]) -> Result<(), RecordLogError> {
    if std::str::from_utf8(payload).is_err() {
        return Err(RecordLogError::InvalidPayload("payload is not UTF-8"));
    }
    if payload.contains(&b'\n') {
        return Err(RecordLogError::InvalidPayload("payload contains a newline"));
    }
    Ok(())
}

pub(super) fn frame(payload: &[u8]) -> Vec<u8> {
    let mut frame = Vec::with_capacity(CHECKSUM_LEN + 2 + payload.len());
    frame.extend_from_slice(&checksum(payload));
    frame.push(b' ');
    frame.extend_from_slice(payload);
    frame.push(b'\n');
    frame
}

pub(crate) fn checksum(payload: &[u8]) -> [u8; CHECKSUM_LEN] {
    let value = crc32c(payload);
    let mut hex = [0; CHECKSUM_LEN];
    for (index, digit) in hex.iter_mut().enumerate() {
        *digit = HEX[((value >> (28 - index * 4)) & 15) as usize];
    }
    hex
}

fn crc32c(payload: &[u8]) -> u32 {
    let mut crc = u32::MAX;
    for byte in payload {
        crc ^= u32::from(*byte);
        for _ in 0..8 {
            crc = (crc >> 1) ^ (0x82f6_3b78 & (0u32.wrapping_sub(crc & 1)));
        }
    }
    !crc
}

pub(super) fn parse(bytes: &[u8]) -> Parsed {
    let mut parsed = Parsed::empty();
    let mut start = 0;
    while start < bytes.len() {
        let remaining = &bytes[start..];
        let end = remaining.iter().position(|byte| *byte == b'\n');
        let line = &remaining[..end.unwrap_or(remaining.len())];
        if start == 0 && !starts_checksum(line) {
            parsed.status = Status::Legacy;
            return parsed;
        }
        let Some(end) = end else {
            parsed.status = Status::Torn;
            parsed.offset = start as u64;
            return parsed;
        };
        if let Some(payload) = payload(line) {
            parsed.records.push(payload.to_vec());
            start += end + 1;
            continue;
        }
        parsed.offset = start as u64;
        parsed.status = if remaining[end + 1..].contains(&b'\n') {
            Status::Corrupt
        } else {
            Status::Torn
        };
        return parsed;
    }
    parsed
}

fn starts_checksum(line: &[u8]) -> bool {
    !line.is_empty()
        && line
            .iter()
            .take(CHECKSUM_LEN)
            .all(|byte| byte.is_ascii_digit() || matches!(byte, b'a'..=b'f'))
}

fn payload(line: &[u8]) -> Option<&[u8]> {
    if line.len() < CHECKSUM_LEN + 1 || line[CHECKSUM_LEN] != b' ' {
        return None;
    }
    let payload = &line[CHECKSUM_LEN + 1..];
    if std::str::from_utf8(payload).is_err() || line[..CHECKSUM_LEN] != checksum(payload) {
        return None;
    }
    Some(payload)
}
