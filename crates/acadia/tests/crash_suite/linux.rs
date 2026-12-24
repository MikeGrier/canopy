// Copyright (c) Michael Grier.

use std::fs::{self, OpenOptions};
use std::io;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};
use std::sync::atomic::{AtomicU64, Ordering};

const IMAGE_BYTES: u64 = 384 * 1024 * 1024;
static NEXT: AtomicU64 = AtomicU64::new(0);

pub(super) fn command(program: &str, args: &[&str]) -> io::Result<Output> {
    let output = Command::new(program).args(args).output()?;
    if !output.status.success() {
        return Err(io::Error::other(format!(
            "{program} {args:?}: {}\n{}\n{}",
            output.status,
            String::from_utf8_lossy(&output.stdout),
            String::from_utf8_lossy(&output.stderr)
        )));
    }
    Ok(output)
}

pub(super) fn text(output: Output) -> io::Result<String> {
    let text = String::from_utf8(output.stdout)
        .map_err(io::Error::other)?
        .trim()
        .to_owned();
    if text.is_empty() {
        return Err(io::Error::other("device command returned no value"));
    }
    Ok(text)
}

pub fn available() -> io::Result<()> {
    let uid = unsafe { libc::geteuid() };
    if uid != 0 {
        return Err(io::Error::other(
            "the crash suite must run as root in WSL (wsl -u root)",
        ));
    }
    command("modprobe", &["dm-flakey"])?;
    let targets = text(command("dmsetup", &["targets"])?)?;
    if !targets
        .lines()
        .any(|line| line.split_whitespace().next() == Some("flakey"))
    {
        return Err(io::Error::other(
            "dm-flakey did not register a device-mapper target",
        ));
    }
    for program in [
        "losetup",
        "blockdev",
        "mount",
        "umount",
        "mkfs.ext4",
        "mkfs.xfs",
    ] {
        command("which", &[program])?;
    }
    Ok(())
}

pub struct Fixture {
    pub root: PathBuf,
    image: PathBuf,
    target: String,
    loop_device: Option<String>,
    sectors: String,
    filesystem: &'static str,
    active: bool,
    mounted: bool,
}

impl Fixture {
    pub fn new(filesystem: &'static str) -> io::Result<Self> {
        let n = NEXT.fetch_add(1, Ordering::Relaxed);
        let tag = format!("acadia-crash-{}-{n}", std::process::id());
        let root = Path::new("/var/tmp").join(format!("{tag}-mount"));
        let image = Path::new("/var/tmp").join(format!("{tag}.img"));
        fs::create_dir(&root)?;
        let mut fixture = Self {
            root,
            image,
            target: tag,
            loop_device: None,
            sectors: String::new(),
            filesystem,
            active: false,
            mounted: false,
        };
        fixture.prepare()?;
        Ok(fixture)
    }

    fn prepare(&mut self) -> io::Result<()> {
        OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&self.image)?
            .set_len(IMAGE_BYTES)?;
        let loop_device = text(command(
            "losetup",
            &["--find", "--show", self.image.to_str().unwrap()],
        )?)?;
        self.loop_device = Some(loop_device);
        self.sectors = text(command(
            "blockdev",
            &["--getsz", self.loop_device.as_deref().unwrap()],
        )?)?;
        self.sectors.parse::<u64>().map_err(io::Error::other)?;
        let table = self.table(false);
        command("dmsetup", &["create", &self.target, "--table", &table])?;
        self.active = true;
        let device = self.device();
        match self.filesystem {
            "ext4" => {
                command("mkfs.ext4", &["-q", "-F", &device])?;
            }
            "xfs" => {
                command("mkfs.xfs", &["-q", "-f", &device])?;
            }
            _ => return Err(io::Error::other("unknown crash filesystem")),
        }
        self.mount(&device)?;
        Ok(())
    }

    fn device(&self) -> String {
        format!("/dev/mapper/{}", self.target)
    }

    fn table(&self, drop: bool) -> String {
        let (up, down, feature) = if drop {
            (0, 3600, " 1 drop_writes")
        } else {
            (3600, 0, "")
        };
        format!(
            "0 {} flakey {} 0 {up} {down}{feature}",
            self.sectors,
            self.loop_device.as_deref().unwrap()
        )
    }

    fn mount(&mut self, device: &str) -> io::Result<()> {
        command(
            "mount",
            &["-t", self.filesystem, device, self.root.to_str().unwrap()],
        )?;
        self.mounted = true;
        Ok(())
    }

    pub fn crash(&mut self) -> io::Result<()> {
        if !self.mounted || !self.active {
            return Err(io::Error::other(
                "crash fixture is not mounted beneath dm-flakey",
            ));
        }
        command(
            "dmsetup",
            &["suspend", "--nolockfs", "--noflush", &self.target],
        )?;
        let table = self.table(true);
        command("dmsetup", &["load", &self.target, "--table", &table])?;
        command("dmsetup", &["resume", &self.target])?;
        command("umount", &[self.root.to_str().unwrap()])?;
        self.mounted = false;
        command("dmsetup", &["remove", &self.target])?;
        self.active = false;
        let device = self.loop_device.clone().unwrap();
        self.mount(&device)
    }

    pub fn cleanup(&mut self) -> io::Result<()> {
        let mut errors = Vec::new();
        if self.mounted {
            match command("umount", &[self.root.to_str().unwrap()]) {
                Ok(_) => self.mounted = false,
                Err(error) => errors.push(error.to_string()),
            }
        }
        if self.active {
            match command("dmsetup", &["remove", &self.target]) {
                Ok(_) => self.active = false,
                Err(error) => errors.push(error.to_string()),
            }
        }
        if let Some(device) = &self.loop_device {
            match command("losetup", &["-d", device]) {
                Ok(_) => self.loop_device = None,
                Err(error) => errors.push(error.to_string()),
            }
        }
        if self.image.exists()
            && let Err(error) = fs::remove_file(&self.image)
        {
            errors.push(error.to_string());
        }
        if self.root.exists()
            && let Err(error) = fs::remove_dir(&self.root)
        {
            errors.push(error.to_string());
        }
        if errors.is_empty() {
            Ok(())
        } else {
            Err(io::Error::other(errors.join("; ")))
        }
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        if let Err(error) = self.cleanup() {
            eprintln!("crash fixture cleanup failed: {error}");
        }
    }
}
