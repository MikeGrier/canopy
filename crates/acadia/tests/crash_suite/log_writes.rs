// Copyright (c) Michael Grier.

use std::fs::{File, OpenOptions};
use std::io;
use std::os::fd::AsRawFd;
use std::os::unix::fs::FileExt;
use std::path::Path;

const MAGIC: u64 = 0x6a736677736872;
const VERSION: u64 = 1;
const SECTOR: u64 = 512;
const FLUSH: u64 = 1 << 0;
const FUA: u64 = 1 << 1;
const DISCARD: u64 = 1 << 2;
const MARK: u64 = 1 << 3;
const METADATA: u64 = 1 << 4;
const PUNCH_HOLE: i32 = 0x02;
const KEEP_SIZE: i32 = 0x01;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Extent {
    pub start: u64,
    pub end: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry {
    pub index: usize,
    pub offset: u64,
    pub sector: u64,
    pub sectors: u64,
    pub flags: u64,
    pub data_len: u64,
    pub mark: Option<String>,
}

impl Entry {
    pub fn data(&self) -> bool {
        self.sectors > 0 && self.flags & DISCARD == 0
    }
    fn overlaps(&self, extents: &[Extent]) -> bool {
        self.data()
            && extents.iter().any(|extent| {
                self.sector < extent.end && extent.start < self.sector.saturating_add(self.sectors)
            })
    }
}

#[derive(Debug)]
pub struct Log {
    pub sector_size: u64,
    pub entries: Vec<Entry>,
    file: File,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Prefix {
    pub end: usize,
    pub sectors: Option<u64>,
}

fn invalid(message: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, message)
}

fn u64_at(bytes: &[u8], at: usize) -> u64 {
    u64::from_le_bytes(bytes[at..at + 8].try_into().unwrap())
}

fn read_at(file: &File, mut offset: u64, mut out: &mut [u8]) -> io::Result<()> {
    while !out.is_empty() {
        let n = file.read_at(out, offset)?;
        if n == 0 {
            return Err(io::ErrorKind::UnexpectedEof.into());
        }
        offset += n as u64;
        out = &mut out[n..];
    }
    Ok(())
}

fn write_at(file: &File, mut offset: u64, mut data: &[u8]) -> io::Result<()> {
    while !data.is_empty() {
        let n = file.write_at(data, offset)?;
        if n == 0 {
            return Err(io::ErrorKind::WriteZero.into());
        }
        offset += n as u64;
        data = &data[n..];
    }
    Ok(())
}

impl Log {
    pub fn open(path: &Path) -> io::Result<Self> {
        let file = File::open(path)?;
        let mut superblock = [0; SECTOR as usize];
        read_at(&file, 0, &mut superblock)?;
        if u64_at(&superblock, 0) != MAGIC || u64_at(&superblock, 8) != VERSION {
            return Err(invalid("invalid dm-log-writes superblock"));
        }
        let count = u64_at(&superblock, 16);
        let sector_size = u32::from_le_bytes(superblock[24..28].try_into().unwrap()) as u64;
        if !matches!(sector_size, 512 | 1024 | 2048 | 4096) {
            return Err(invalid("invalid dm-log-writes sector size"));
        }
        let file_len = file.metadata()?.len();
        let mut offset = sector_size;
        let mut entries = Vec::new();
        let mut header = vec![0; sector_size as usize];
        for index in 0..count {
            if offset
                .checked_add(sector_size)
                .is_none_or(|end| end > file_len)
            {
                return Err(invalid("truncated dm-log-writes entry"));
            }
            read_at(&file, offset, &mut header)?;
            let sector = u64_at(&header, 0);
            let sectors = u64_at(&header, 8);
            let flags = u64_at(&header, 16);
            let data_len = u64_at(&header, 24);
            if flags & !(FLUSH | FUA | DISCARD | MARK | METADATA) != 0 {
                return Err(invalid("unknown dm-log-writes flags"));
            }
            let mark = if flags & MARK != 0 {
                if data_len > sector_size - 32 {
                    return Err(invalid("dm-log-writes mark exceeds a sector"));
                }
                Some(
                    std::str::from_utf8(&header[32..32 + data_len as usize])
                        .map_err(|_| invalid("dm-log-writes mark is not UTF-8"))?
                        .to_owned(),
                )
            } else {
                None
            };
            let data_sectors = if flags & DISCARD != 0 { 0 } else { sectors };
            let data = data_sectors
                .checked_mul(sector_size)
                .ok_or_else(|| invalid("dm-log-writes data size overflow"))?;
            let next = offset
                .checked_add(sector_size)
                .and_then(|n| n.checked_add(data))
                .ok_or_else(|| invalid("dm-log-writes offset overflow"))?;
            if next > file_len {
                return Err(invalid("truncated dm-log-writes data"));
            }
            entries.push(Entry {
                index: index as usize,
                offset,
                sector,
                sectors,
                flags,
                data_len,
                mark,
            });
            offset = next;
        }
        Ok(Self {
            sector_size,
            entries,
            file,
        })
    }

    pub fn mark(&self, name: &str) -> io::Result<usize> {
        self.entries
            .iter()
            .find(|entry| entry.mark.as_deref() == Some(name))
            .map(|entry| entry.index)
            .ok_or_else(|| invalid(&format!("missing dm-log-writes mark {name}")))
    }

    pub fn prefixes(
        &self,
        baseline: usize,
        end: usize,
        expand: Option<&[Extent]>,
    ) -> io::Result<Vec<Prefix>> {
        if baseline >= self.entries.len() || end >= self.entries.len() || end < baseline {
            return Err(invalid("invalid dm-log-writes prefix range"));
        }
        let mut out = vec![Prefix {
            end: baseline + 1,
            sectors: None,
        }];
        for entry in &self.entries[baseline + 1..=end] {
            if expand.is_some_and(|extents| entry.overlaps(extents)) && entry.sectors > 1 {
                for sectors in 0..entry.sectors {
                    out.push(Prefix {
                        end: entry.index + 1,
                        sectors: Some(sectors),
                    });
                }
            }
            out.push(Prefix {
                end: entry.index + 1,
                sectors: None,
            });
        }
        Ok(out)
    }

    pub fn replay(&self, image: &Path, size: u64, prefix: Prefix) -> io::Result<()> {
        let file = OpenOptions::new()
            .create_new(true)
            .write(true)
            .read(true)
            .open(image)?;
        file.set_len(size)?;
        if prefix.end > self.entries.len() {
            return Err(invalid("dm-log-writes prefix exceeds log"));
        }
        for entry in &self.entries[..prefix.end] {
            let target = entry
                .sector
                .checked_mul(self.sector_size)
                .ok_or_else(|| invalid("dm-log-writes target overflow"))?;
            let length = entry
                .sectors
                .checked_mul(self.sector_size)
                .ok_or_else(|| invalid("dm-log-writes length overflow"))?;
            if target > size || length > size - target {
                return Err(invalid("dm-log-writes entry exceeds replay image"));
            }
            if entry.flags & DISCARD != 0 {
                discard(&file, target, length)?;
            } else if entry.data() {
                let sectors = if entry.index + 1 == prefix.end {
                    prefix.sectors.unwrap_or(entry.sectors)
                } else {
                    entry.sectors
                };
                if sectors > entry.sectors {
                    return Err(invalid("dm-log-writes prefix exceeds entry"));
                }
                let mut offset = entry.offset + self.sector_size;
                let mut target = target;
                let mut remaining = sectors * self.sector_size;
                let mut buffer = [0; 64 * 1024];
                while remaining > 0 {
                    let len = remaining.min(buffer.len() as u64) as usize;
                    read_at(&self.file, offset, &mut buffer[..len])?;
                    write_at(&file, target, &buffer[..len])?;
                    offset += len as u64;
                    target += len as u64;
                    remaining -= len as u64;
                }
            }
        }
        file.sync_all()
    }
}

fn discard(file: &File, offset: u64, len: u64) -> io::Result<()> {
    if len == 0 {
        return Ok(());
    }
    // SAFETY: the image is open and the checked range is within its declared size.
    let result = unsafe {
        libc::fallocate(
            file.as_raw_fd(),
            PUNCH_HOLE | KEEP_SIZE,
            offset as libc::off_t,
            len as libc::off_t,
        )
    };
    if result == 0 {
        return Ok(());
    }
    let error = io::Error::last_os_error();
    if !matches!(error.raw_os_error(), Some(libc::EINVAL | libc::EOPNOTSUPP)) {
        return Err(error);
    }
    let zeros = [0; 64 * 1024];
    let mut offset = offset;
    let mut remaining = len;
    while remaining > 0 {
        let len = remaining.min(zeros.len() as u64) as usize;
        write_at(file, offset, &zeros[..len])?;
        offset += len as u64;
        remaining -= len as u64;
    }
    Ok(())
}

#[cfg(test)]
#[test]
fn log_parser_and_replay_handle_marks_discards_and_partial_writes() {
    let dir = crate::runner::artifact_dir().unwrap();
    let log = dir.join("log");
    let file = OpenOptions::new()
        .create_new(true)
        .write(true)
        .read(true)
        .open(&log)
        .unwrap();
    file.set_len(8192).unwrap();
    let mut superblock = [0; 512];
    superblock[..8].copy_from_slice(&MAGIC.to_le_bytes());
    superblock[8..16].copy_from_slice(&VERSION.to_le_bytes());
    superblock[16..24].copy_from_slice(&3u64.to_le_bytes());
    superblock[24..28].copy_from_slice(&(SECTOR as u32).to_le_bytes());
    write_at(&file, 0, &superblock).unwrap();
    let mut mark = [0; 512];
    mark[16..24].copy_from_slice(&MARK.to_le_bytes());
    mark[24..32].copy_from_slice(&4u64.to_le_bytes());
    mark[32..36].copy_from_slice(b"base");
    write_at(&file, 512, &mark).unwrap();
    let mut write = [0; 512];
    write[..8].copy_from_slice(&1u64.to_le_bytes());
    write[8..16].copy_from_slice(&2u64.to_le_bytes());
    write_at(&file, 1024, &write).unwrap();
    write_at(&file, 1536, &[0xA5; 512]).unwrap();
    write_at(&file, 2048, &[0x5A; 512]).unwrap();
    let mut discard = [0; 512];
    discard[..8].copy_from_slice(&1u64.to_le_bytes());
    discard[8..16].copy_from_slice(&1u64.to_le_bytes());
    discard[16..24].copy_from_slice(&DISCARD.to_le_bytes());
    write_at(&file, 2560, &discard).unwrap();
    let log = Log::open(&log).unwrap();
    assert_eq!(log.mark("base").unwrap(), 0);
    assert_eq!(
        log.prefixes(0, 2, Some(&[Extent { start: 1, end: 3 }]))
            .unwrap(),
        [
            Prefix {
                end: 1,
                sectors: None
            },
            Prefix {
                end: 2,
                sectors: Some(0)
            },
            Prefix {
                end: 2,
                sectors: Some(1)
            },
            Prefix {
                end: 2,
                sectors: None
            },
            Prefix {
                end: 3,
                sectors: None
            }
        ]
    );
    let image = dir.join("image");
    log.replay(
        &image,
        4096,
        Prefix {
            end: 2,
            sectors: Some(1),
        },
    )
    .unwrap();
    let mut bytes = [0; 1024];
    read_at(&File::open(image).unwrap(), 512, &mut bytes).unwrap();
    assert_eq!(&bytes[..512], &[0xA5; 512]);
    assert_eq!(&bytes[512..], &[0; 512]);
    std::fs::remove_dir_all(dir).unwrap();
}
