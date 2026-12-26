//! Where does the system we are about to install actually live?
//!
//! On a DopeOS live medium the answer is a squashfs mounted by dracut's
//! `dmsquash-live` module. In CI, and for `--check`, it can also be a
//! directory or a tarball that someone pointed us at with DOPEOS_ROOTFS.
//!
//! The installer never assumes: it looks in a fixed list of places, verifies
//! that what it found is really a DopeOS root, and says so out loud.

use std::path::{Path, PathBuf};

use anyhow::{bail, Context, Result};

#[derive(Debug, Clone)]
pub enum Source {
    /// A directory tree that can be rsynced straight onto the target.
    Dir(PathBuf),
    /// A compressed tarball of a root filesystem.
    Tarball(PathBuf),
}

impl std::fmt::Display for Source {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Source::Dir(p) => write!(f, "{} (directory)", p.display()),
            Source::Tarball(p) => write!(f, "{} (tarball)", p.display()),
        }
    }
}

/// Directories that may hold a mounted live root, most likely first.
const DIR_CANDIDATES: &[&str] = &[
    "/run/rootfsbase",
    "/run/initramfs/rootfsbase",
    "/run/initramfs/live",
    "/run/initramfs/live/LiveOS",
    "/run/initramfs/squashfs",
    "/run/rootfs",
    "/run/dopeos/rootfs",
    "/mnt/live",
    "/live",
];

/// Tarballs that may hold a root filesystem, most likely first.
const TARBALL_CANDIDATES: &[&str] = &[
    "/run/initramfs/live/dopeos/rootfs.tar.zst",
    "/run/initramfs/live/rootfs.tar.zst",
    "/run/dopeos/rootfs.tar.zst",
    "/opt/dopeos/rootfs.tar.zst",
];

pub fn locate() -> Result<Source> {
    // An explicit override always wins.
    if let Some(p) = std::env::var_os("DOPEOS_ROOTFS") {
        let path = PathBuf::from(p);
        if path.is_dir() {
            return Ok(Source::Dir(path));
        }
        if path.is_file() {
            return Ok(Source::Tarball(path));
        }
        bail!("DOPEOS_ROOTFS points at {} which does not exist", path.display());
    }

    for cand in DIR_CANDIDATES {
        let path = Path::new(cand);
        if is_dopeos_root(path) {
            return Ok(Source::Dir(path.to_path_buf()));
        }
    }

    for cand in TARBALL_CANDIDATES {
        let path = Path::new(cand);
        if path.is_file() {
            return Ok(Source::Tarball(path.to_path_buf()));
        }
    }

    // Last resort: a squashfs sitting on the live medium that dracut did not
    // auto-mount. We cannot mount it here (that is the caller's job), so just
    // report it clearly.
    for cand in ["/run/initramfs/live/live/dopeos.squashfs", "/live/dopeos.squashfs"] {
        if Path::new(cand).is_file() {
            bail!(
                "found the live image at {cand} but it is not mounted.\n\
                 Boot the live medium normally (the installer expects it at \
                 /run/initramfs/live), or mount it yourself and set DOPEOS_ROOTFS."
            );
        }
    }

    bail!("could not find a DopeOS root filesystem to install from")
}

/// Is this directory plausibly a DopeOS root?
pub fn is_dopeos_root(path: &Path) -> bool {
    if !path.is_dir() {
        return false;
    }
    // A root fs always has these two.
    if !path.join("etc").is_dir() || !path.join("usr").is_dir() {
        return false;
    }
    // DopeOS marker.
    if path.join("etc/dopeos-release").is_file() {
        return true;
    }
    // os-release marker.
    let os_release = path.join("etc/os-release");
    if let Ok(text) = std::fs::read_to_string(&os_release) {
        let lower = text.to_lowercase();
        if lower.contains("id=dopeos") || lower.contains("dopeos") {
            return true;
        }
        // Legacy image marker (pre-rename builds).
        if lower.contains("id=") && lower.contains("gentoo") && path.join("usr/bin/dopeos-installer").is_file() {
            return true;
        }
    }
    // Common image markers.
    if path.join("usr/bin/dopeos-installer").is_file()
        || path.join("usr/share/dopeos").is_dir()
        || path.join("usr/local/portage/dopeos").is_dir()
    {
        return true;
    }
    false
}

/// One-line description for the preflight output.
pub fn describe() -> String {
    match locate() {
        Ok(Source::Dir(p)) => format!("directory {}", p.display()),
        Ok(Source::Tarball(p)) => {
            let size = std::fs::metadata(&p).map(|m| m.len()).unwrap_or(0);
            format!("tarball {} ({})", p.display(), crate::disk::human(size))
        }
        Err(_) => "not found".to_string(),
    }
}

/// Mount the squashfs image from the live medium at `mountpoint`, if needed.
pub fn ensure_mounted(mountpoint: &str) -> Result<()> {
    let mp = Path::new(mountpoint);
    if is_dopeos_root(mp) {
        return Ok(());
    }
    std::fs::create_dir_all(mp).context("creating live mountpoint")?;

    // Accept an already-mounted root if present (dmsquash-live layouts vary).
    for cand in DIR_CANDIDATES {
        let p = Path::new(cand);
        if is_dopeos_root(p) {
            return Ok(());
        }
    }
    if let Ok(mounts) = std::fs::read_to_string("/proc/mounts") {
        for line in mounts.lines() {
            if let Some(mnt) = line.split_whitespace().nth(1) {
                let p = Path::new(mnt);
                if is_dopeos_root(p) {
                    return Ok(());
                }
            }
        }
    }

    let mut images: Vec<String> = vec![
        "/run/initramfs/live/LiveOS/squashfs.img".into(),
        "/run/initramfs/live/live/dopeos.squashfs".into(),
        "/run/initramfs/live/dopeos.squashfs".into(),
        "/live/dopeos.squashfs".into(),
    ];
    // Scan common live locations for *.squashfs / squashfs.img.
    for dir in ["/run/initramfs/live", "/run/initramfs/livedev", "/run/initramfs", "/run"] {
        if let Ok(entries) = std::fs::read_dir(dir) {
            for e in entries.flatten() {
                let p = e.path();
                if let Some(name) = p.file_name().and_then(|n| n.to_str()) {
                    let is_img = name == "squashfs.img"
                        || name.ends_with(".squashfs")
                        || name.ends_with(".squashimg");
                    if is_img && p.is_file() {
                        let s = p.display().to_string();
                        if !images.contains(&s) {
                            images.push(s);
                        }
                    }
                }
            }
        }
    }

    let mut tried: Vec<String> = Vec::new();
    for image in images {
        if !Path::new(&image).is_file() {
            continue;
        }
        let status = std::process::Command::new("mount")
            .args(["-t", "squashfs", "-o", "loop,ro", &image, mountpoint])
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .status()
            .context("mounting the live squashfs")?;
        if status.success() {
            if is_dopeos_root(mp) {
                return Ok(());
            }
            tried.push(format!("{image} (mounted but did not look like a system root)"));
            let _ = std::process::Command::new("umount")
                .arg(mountpoint)
                .stdin(std::process::Stdio::null())
                .stdout(std::process::Stdio::null())
                .stderr(std::process::Stdio::null())
                .status();
        } else {
            tried.push(format!("{image} (mount failed)"));
        }
    }

    if tried.is_empty() {
        bail!(
            "could not find a live squashfs image to mount (checked /run/initramfs/live and common locations)"
        );
    }
    bail!("could not mount a usable live filesystem at {mountpoint}: {}", tried.join("; "))
}
