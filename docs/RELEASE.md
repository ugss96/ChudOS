# Releasing GothAngelsOS

This is the checklist for cutting a GothAngelsOS release. A release is a signed,
checksummed ISO built from a frozen tree, plus the notes that describe it.

---

## 1. Versioning

The single source of truth is `branding/version`:

```sh
GOTHANGELOSOS_NAME="GothAngelsOS"
GOTHANGELOSOS_CODENAME="Ashen"
GOTHANGELOSOS_VERSION="1.034"
GOTHANGELOSOS_VERSION_FULL="1.034-Ashen"
GOTHANGELOSOS_ID="gothangelsos"
GOTHANGELOSOS_HOME="https://github.com/ugss96/GothAngelsOS"
GOTHANGELOSOS_KERNEL_SERIES="6.12"
```

* `GOTHANGELOSOS_VERSION` — the marketing version (`1.034`). Used in the ISO label.
* `GOTHANGELOSOS_VERSION_FULL` — `GOTHANGELOSOS_VERSION` + codename (`1.034-Ashen`). Used in
  `os-release`, the ISO filename, and the live GRUB menu.
* `GOTHANGELOSOS_CODENAME` — the release name (`Ashen`).

The ISO filename is derived, not written down anywhere:

```
build/${GOTHANGELOSOS_ID}-${GOTHANGELOSOS_VERSION_FULL}-${GOTHANGELOSOS_ARCH}.iso
→ build/gothangelsos-1.034-Ashen-amd64.iso
```

**The installer has its own version.** `installer/Cargo.toml`'s `version`
(`1.0.0`) is what names the installer tarball
(`gothangelsos-installer-1.0.0.tar.gz`) and the ebuild. Bump it independently of
`branding/version` when the installer changes.

### Codename policy

Codenames are single words, alphabetical-ish, and evocative of the aesthetic
(Ashen). A codename is assigned when a release line opens, not per point
release: `1.03.x` all ship as Ashen.

---

## 2. Before you build

- [ ] `branding/version` has the intended `GOTHANGELOSOS_VERSION` /
      `GOTHANGELOSOS_VERSION_FULL` / `GOTHANGELOSOS_CODENAME`.
- [ ] `installer/Cargo.toml` version is bumped if the installer changed, and
      the matching `gothangelsos-installer-<PV>.ebuild` exists.
- [ ] Kernel: `branding/version`'s `GOTHANGELOSOS_KERNEL_SERIES` matches the ebuilds
      and `kernel/patchset.conf` (an empty patchset is valid — stock LTS).
- [ ] Every overlay package has a `metadata.xml`, and a `Manifest` unless it
      uses `SRC_URI=""` (no distfiles to checksum).
- [ ] `config/repos.conf/` lists every repository the tree needs
      (`gentoo`, `gothangelsos`, and the third-party overlays), each with the intended
      priority.
- [ ] Every atom resolved from `guru` / `hyproverlay` / `steam-overlay` still
      exists at the overlay HEAD fetched for the build.
- [ ] `docs/` reflects reality (BUILD.md, ARCHITECTURE.md, this file).
- [ ] `README.md` reflects reality (tree layout, build commands).
- [ ] `CHANGELOG` / release notes drafted (see §6).

---

## 3. Verify the tree

Run the integrity checks. They are cheap and catch the boring mistakes:

```bash
./scripts/50-check.sh
```

It checks:

1. every overlay package has a `metadata.xml`, and a `Manifest` unless it uses
   `SRC_URI=""` (no distfiles to checksum);
2. `branding/os-release`'s `ID` matches `branding/version`;
3. the `desktop` and `kernel/gothangelsos-fragment.config` symlinks resolve;
4. `kernel/patchset.conf` entries are well formed and pinned — an empty
   patchset is valid (stock LTS), a malformed entry is not;
5. `installer/Cargo.toml` parses (`cargo metadata`, when cargo is present);
6. every first-party `scripts/*.sh`, `build.sh`, `kernel/fetch-patches.sh` and
   `installer/vendor.sh` passes `bash -n` (third-party `installer/vendor/` is
   skipped);
7. the core rice files exist;
8. the 1.021 regressions stay fixed (CPU_FLAGS rebuild, third-party overlays
   shipped in the rootfs, `kconfig[qml]` USE preset);
9. the binhost/`--getbinpkg` defaults, updater messages, logind power actions,
   ⏻ power widget, theme pin and hyprlock/hypridle/music/stats details.

Then, where the tools are available:

```bash
make lint                       # shellcheck + cargo clippy + pkgcheck
cargo clippy --manifest-path installer/Cargo.toml --all-targets -- -D warnings
kernel/fetch-patches.sh --verify    # catch upstream patch rewrites
```

`make check` degrades gracefully when `shellcheck` / `pkgcheck` are not
installed; a release should be made where they *are*.

---

## 4. Build the release

From a clean tree (or at least a clean `build/rootfs` and `build/iso-staging`):

```bash
sudo ./build.sh clean
sudo ./build.sh all
```

`build.sh all` is `fetch → bootstrap → kernel → rootfs → iso`. It prints the
ISO path and its SHA-256 when it finishes.

Confirm the kernel that went in:

```bash
cat build/.kernel-release        # e.g. 6.12.119-gothangelsos
```

---

## 5. Smoke test the ISO

Never publish an ISO you have not booted.

```bash
qemu-system-x86_64 -m 4096 -enable-kvm -cdrom build/gothangelsos-1.034-Ashen-amd64.iso -boot d
```

- [ ] GRUB menu appears with the three GothAngelsOS entries and the "first hard
      disk" entry.
- [ ] The live medium boots to the GothAngelsOS live menu on tty1.
- [ ] `gothangelsos-installer --check` finds the firmware, the install source and the
      candidate disks.
- [ ] A **BIOS** install completes and reboots into Hyprland.
- [ ] A **UEFI** install completes and reboots into Hyprland.
- [ ] A **btrfs + LUKS2** install completes, prompts for the passphrase, and
      reboots into Hyprland.
- [ ] The installed system does **not** autologin and does **not** show the
      live menu (`/etc/gothangelsos-live` is gone, `/etc/inittab` is restored).
- [ ] `uname -r` reports `…-gothangelsos`.
- [ ] `cat /etc/os-release` reports `ID=gothangelsos`, `VERSION="1.034 (Ashen)"`.
- [ ] `gothangelsos-rice --doctor` is clean; the desktop is black with near-opaque
      greyscale panels and no ice-blue accents.
- [ ] Flatpak Steam installs and launches from Flathub
      (`flatpak install com.valvesoftware.Steam`), with gamescope/MangoHud as
      configured — the 64-bit-only image uses this fallback, not native Steam.
- [ ] `/etc/gothangelsos/install.toml` exists and re-running
      `gothangelsos-installer --config /etc/gothangelsos/install.toml --yes` is valid.

Record the firmware(s) and GPU(s) you tested. An untested GPU is an untested
release.

---

## 6. Release notes

Write notes that say what changed, not what the ISO contains. Include:

* the version, codename, and the kernel series/release;
* the base: Gentoo snapshot date and profile;
* kernel patches in this release (from `kernel/patchset.conf`);
* new/changed packages (the meta sets and the rice are the usual suspects);
* installer changes (flags, defaults, answer-file keys);
* known issues and the hardware you validated against.

A short template:

```markdown
# GothAngelsOS 1.034 "Ashen"

Kernel: 6.12.119-gothangelsos (stock LTS + GothAngelsOS config fragment)
Base:   Gentoo <snapshot date>, profile gothangelsos:default/linux/amd64/gothangelsos
Desktop: Hyprland (Wayland), SDDM
Installer: gothangelsos-installer 1.0.0

## Highlights
- …

## Changes
- …

## Known issues
- …

## Validated hardware
- UEFI, AMD (RADV) …
- BIOS, AMD (RADV) …
```

---

## 7. Checksums and signing

`40-iso.sh` already writes `build/gothangelsos-1.034-Ashen-amd64.iso.sha256`. Verify it,
then produce stronger artefacts:

```bash
cd build
sha256sum -c gothangelsos-1.034-Ashen-amd64.iso.sha256

# BLAKE2b alongside SHA-256
b2sum gothangelsos-1.034-Ashen-amd64.iso > gothangelsos-1.034-Ashen-amd64.iso.b2

# Detached, ASCII-armoured signature
gpg --armor --detach-sign gothangelsos-1.034-Ashen-amd64.iso
```

Publish, together:

```
gothangelsos-1.034-Ashen-amd64.iso
gothangelsos-1.034-Ashen-amd64.iso.sha256
gothangelsos-1.034-Ashen-amd64.iso.b2
gothangelsos-1.034-Ashen-amd64.iso.asc
RELEASE-NOTES-1.034-Ashen.md
```

Announce the **signing key fingerprint** in the release notes and on the
website, so users can verify the `.asc` out of band. Do not rely on the
checksum file alone: it travels next to the thing it checks.

---

## 8. Reproducibility notes

GothAngelsOS is not bit-for-bit reproducible yet, and the release notes should say
so honestly. What *is* deterministic:

* the kernel patch series — `kernel/fetch-patches.sh --verify` fails on any
  upstream rewrite;
* the installer — built `--locked --offline` from vendored crates;
* the rice — owned by `gothangelsos-theme`, re-applied idempotently.

What is not, and why:

* the Gentoo **snapshot** and **stage3** are date-stamped downloads;
* the third-party overlays (`guru`, `hyproverlay`, `steam-overlay`) are
  shallow-cloned at their moving HEAD, so the exact ebuild that satisfies an
  overlay atom can change between builds and is not a pinned commit.
* `make.conf` targets `-march=x86-64-v3`, but a native rebuild differs;
* `grub-mkrescue`, `mksquashfs` and `dracut` embed timestamps.

The build records the kernel release and the ISO gets a `.sha256`, which is
enough to verify a download, not to reproduce it.

---

## 9. Tag and publish

From the project's git checkout:

```bash
git tag -s v1.034 -m "GothAngelsOS 1.034 (Ashen)"
git push origin v1.034
```

A source-only patch release does not change the ISO identity. Tag it
`v1.03.2` (annotated when no signing key is available), publish
`docs/releases/v1.03.2.md`, and attach no ISO assets — installed machines get
the fix through `gothangelsos-update`:

```bash
git tag -a v1.03.2 -m "GothAngelsOS 1.03.2 (Ashen) — corrected kernel security update"
git push origin v1.03.2
gh release create v1.03.2 --notes-file docs/releases/v1.03.2.md --latest
```

Then upload the artefacts from §7 to the release page, and update:

* the website's download page and signing-key page;
* the mirror list, if you run mirrors;
* `README.md` / `docs/` if anything user-facing changed.

---

## 10. Post-release

* Open the next codename and bump `branding/version` on `main`.
* Re-pin the kernel patchset if upstream moved (`kernel/fetch-patches.sh`).
* Refresh the Gentoo snapshot for the next `fetch`.
* File anything the smoke test only *worked around* as a bug, not a note.

## 11. Shipping kernel security updates to installed machines

Installed systems keep the GothAngelsOS overlay as a plain local repo at
`/usr/local/portage/gothangelsos` with `auto-sync = no`, so `emerge --sync` alone never
sees new GothAngelsOS ebuilds. `gothangelsos-update` fixes that by refreshing the overlay
from `https://github.com/ugss96/GothAngelsOS/archive/refs/heads/main.tar.gz` before it
resolves updates. To ship a kernel security fix:

1. Move both kernel ebuilds to the new upstream LTS version (for example
   `gothangelsos-kernel-6.12.119.ebuild` and
   `gothangelsos-kernel-sources-6.12.119.ebuild`), keep `SRC_URI="${KERNEL_URI}"`
   so `kernel-2.eclass` uses the base tarball plus incremental patch, and
   refresh both `Manifest` files. A narrow CVE backport on the same base
   stays a revision bump instead.
2. Commit and push to `main`. No ISO rebuild is required for existing users.
3. Users run `sudo gothangelsos-update`. It pulls the new overlay, emerges the new
   kernel revision (the kernel is intentionally not in `@world`, so it is
   updated explicitly), regenerates `/boot/grub/grub.cfg` when a new
   `/boot/vmlinuz-*` appears, and asks for a reboot. Old kernels stay in the
   GRUB menu as a fallback.
4. Users who are offline or behind a firewall keep the last local overlay;
   the updater warns instead of failing. `--no-sync` skips both repo and
   overlay refresh.

The same path delivers new GothAngelsOS-only app ebuilds and theme updates — anything
committed under `overlay/` reaches installed machines on the next update.
