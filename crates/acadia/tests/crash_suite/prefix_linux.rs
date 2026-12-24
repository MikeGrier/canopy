// Copyright (c) Michael Grier.

use std::fs::{self, File, OpenOptions};
use std::io;
use std::os::fd::AsRawFd;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use super::{
    linux::{command, text},
    log_writes::{Extent, Log, Prefix},
};

const DATA_BYTES: u64 = 384 * 1024 * 1024;
const LOG_BYTES: u64 = 512 * 1024 * 1024;
const SECTOR: u64 = 512;
const FIEMAP: libc::c_ulong = 0xC020660B;
const EXTENT_UNKNOWN: u32 = 0x2;
static NEXT: AtomicU64 = AtomicU64::new(0);

#[repr(C)]
struct Fiemap {
    start: u64,
    length: u64,
    flags: u32,
    mapped: u32,
    count: u32,
    reserved: u32,
}
#[repr(C)]
#[derive(Clone, Copy)]
struct FiemapExtent {
    logical: u64,
    physical: u64,
    length: u64,
    reserved64: [u64; 2],
    flags: u32,
    reserved: [u32; 3],
}
#[repr(C)]
struct FiemapRequest {
    header: Fiemap,
    extents: [FiemapExtent; 32],
}

fn image(path: &Path, size: u64) -> io::Result<()> {
    OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)?
        .set_len(size)
}

fn attach(path: &Path) -> io::Result<String> {
    text(command(
        "losetup",
        &["--find", "--show", path.to_str().unwrap()],
    )?)
}
fn detach(device: &str) -> io::Result<()> {
    command("losetup", &["-d", device]).map(drop)
}

pub fn available() -> io::Result<()> {
    if unsafe { libc::geteuid() } != 0 {
        return Err(io::Error::other("prefix suite must run as root in WSL"));
    }
    if !Path::new("/sys/module/dm_log_writes").exists() {
        return Err(io::Error::other(
            "dm-log-writes is not loaded; run tools/build-dm-log-writes.sh --load in WSL",
        ));
    }
    let targets = text(command("dmsetup", &["targets"])?)?;
    if !targets
        .lines()
        .any(|line| line.split_whitespace().next() == Some("log-writes"))
    {
        return Err(io::Error::other("dm-log-writes did not register a target"));
    }
    for tool in [
        "losetup",
        "blockdev",
        "mount",
        "umount",
        "mkfs.ext4",
        "mkfs.xfs",
    ] {
        command("which", &[tool])?;
    }
    Ok(())
}

pub fn syncfs(root: &Path) -> io::Result<()> {
    let file = File::open(root)?;
    // SAFETY: syncfs only uses the open directory descriptor.
    if unsafe { libc::syncfs(file.as_raw_fd()) } != 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

pub fn extents(path: &Path) -> io::Result<Vec<Extent>> {
    let file = File::open(path)?;
    let mut request = FiemapRequest {
        header: Fiemap {
            start: 0,
            length: u64::MAX,
            flags: 0,
            mapped: 0,
            count: 32,
            reserved: 0,
        },
        extents: [FiemapExtent {
            logical: 0,
            physical: 0,
            length: 0,
            reserved64: [0; 2],
            flags: 0,
            reserved: [0; 3],
        }; 32],
    };
    // SAFETY: the file is open and the request has the header plus the declared extent array.
    if unsafe { libc::ioctl(file.as_raw_fd(), FIEMAP, &mut request) } != 0 {
        return Err(io::Error::last_os_error());
    }
    if request.header.mapped == 0 || request.header.mapped > request.header.count {
        return Err(io::Error::other("FIEMAP did not return the file's extents"));
    }
    let mut out = Vec::new();
    for extent in &request.extents[..request.header.mapped as usize] {
        if extent.flags & EXTENT_UNKNOWN != 0 || extent.length == 0 {
            continue;
        }
        out.push(Extent {
            start: extent.physical / SECTOR,
            end: extent
                .physical
                .checked_add(extent.length)
                .ok_or_else(|| io::Error::other("FIEMAP extent overflow"))?
                .div_ceil(SECTOR),
        });
    }
    if out.is_empty() {
        return Err(io::Error::other(
            "FIEMAP returned no known physical extents",
        ));
    }
    Ok(out)
}

pub struct Capture {
    pub root: PathBuf,
    pub log: PathBuf,
    data: PathBuf,
    target: String,
    data_loop: Option<String>,
    log_loop: Option<String>,
    filesystem: &'static str,
    mounted: bool,
    active: bool,
}

impl Capture {
    pub fn new(filesystem: &'static str, name: &str) -> io::Result<Self> {
        let n = NEXT.fetch_add(1, Ordering::Relaxed);
        let tag = format!("acadia-prefix-{}-{n}-{name}", std::process::id());
        let root = Path::new("/var/tmp").join(format!("{tag}-mount"));
        let data = Path::new("/var/tmp").join(format!("{tag}-data.img"));
        let log = Path::new("/var/tmp").join(format!("{tag}-log.img"));
        fs::create_dir(&root)?;
        let mut fixture = Self {
            root,
            log,
            data,
            target: tag,
            data_loop: None,
            log_loop: None,
            filesystem,
            mounted: false,
            active: false,
        };
        fixture.prepare()?;
        Ok(fixture)
    }

    fn prepare(&mut self) -> io::Result<()> {
        image(&self.data, DATA_BYTES)?;
        image(&self.log, LOG_BYTES)?;
        self.data_loop = Some(attach(&self.data)?);
        self.log_loop = Some(attach(&self.log)?);
        let data = self.data_loop.as_deref().unwrap();
        let log = self.log_loop.as_deref().unwrap();
        let sectors = text(command("blockdev", &["--getsz", data])?)?;
        sectors.parse::<u64>().map_err(io::Error::other)?;
        let table = format!("0 {sectors} log-writes {data} {log}");
        command("dmsetup", &["create", &self.target, "--table", &table])?;
        self.active = true;
        let device = format!("/dev/mapper/{}", self.target);
        match self.filesystem {
            "ext4" => {
                command("mkfs.ext4", &["-q", "-F", &device])?;
            }
            "xfs" => {
                command("mkfs.xfs", &["-q", "-f", &device])?;
            }
            _ => return Err(io::Error::other("unknown prefix filesystem")),
        }
        command(
            "mount",
            &["-t", self.filesystem, &device, self.root.to_str().unwrap()],
        )?;
        self.mounted = true;
        syncfs(&self.root)?;
        self.mark("baseline")
    }

    pub fn mark(&self, name: &str) -> io::Result<()> {
        command("dmsetup", &["message", &self.target, "0", "mark", name]).map(drop)
    }

    pub fn close(&mut self) -> io::Result<()> {
        if self.mounted {
            command("umount", &[self.root.to_str().unwrap()])?;
            self.mounted = false;
        }
        if self.active {
            command("dmsetup", &["remove", &self.target])?;
            self.active = false;
        }
        if let Some(device) = self.data_loop.take() {
            detach(&device)?;
        }
        if let Some(device) = self.log_loop.take() {
            detach(&device)?;
        }
        Ok(())
    }

    pub fn replay(&self, log: &Log, prefix: Prefix) -> io::Result<Replay> {
        let n = NEXT.fetch_add(1, Ordering::Relaxed);
        let image = self
            .data
            .with_file_name(format!("{}-replay-{n}.img", self.target));
        log.replay(&image, DATA_BYTES, prefix)?;
        let mut replay = Replay {
            root: self.root.clone(),
            image,
            device: None,
            mounted: false,
            keep: false,
        };
        if let Err(error) = replay.mount(self.filesystem) {
            replay.keep = true;
            return Err(error);
        }
        Ok(replay)
    }

    pub fn cleanup(&mut self) -> io::Result<()> {
        if self.mounted || self.active {
            self.close()?;
        }
        if self.data.exists() {
            fs::remove_file(&self.data)?;
        }
        if self.log.exists() {
            fs::remove_file(&self.log)?;
        }
        if self.root.exists() {
            fs::remove_dir(&self.root)?;
        }
        Ok(())
    }
}

impl Drop for Capture {
    fn drop(&mut self) {
        if let Err(error) = self.cleanup() {
            eprintln!("prefix capture cleanup failed: {error}");
        }
    }
}

pub struct Replay {
    root: PathBuf,
    image: PathBuf,
    device: Option<String>,
    mounted: bool,
    keep: bool,
}

impl Replay {
    fn mount(&mut self, filesystem: &str) -> io::Result<()> {
        self.device = Some(attach(&self.image)?);
        command(
            "mount",
            &[
                "-t",
                filesystem,
                self.device.as_deref().unwrap(),
                self.root.to_str().unwrap(),
            ],
        )?;
        self.mounted = true;
        Ok(())
    }

    pub fn cleanup(&mut self) -> io::Result<()> {
        if self.mounted {
            command("umount", &[self.root.to_str().unwrap()])?;
            self.mounted = false;
        }
        if let Some(device) = self.device.take() {
            detach(&device)?;
        }
        if !self.keep && self.image.exists() {
            fs::remove_file(&self.image)?;
        }
        Ok(())
    }
}

impl Drop for Replay {
    fn drop(&mut self) {
        if let Err(error) = self.cleanup() {
            eprintln!("prefix replay cleanup failed: {error}");
        }
    }
}
