# Calamares Installer Feasibility (GothAngelsOS)

## Status
**Not integrated.** Current installer remains `gothangelsos-installer` (Rust TUI/GUI).

## Why Calamares is possible
- Gentoo portage includes `app-admin/calamares` (3.3.14/3.4.2 ebuilds present in snapshot).
- Calamares can be themed/branded and configured with QML/modules for custom distros.

## Why it is not a drop-in for GothAngelsOS
GothAngelsOS is a source-built Gentoo/OpenRC live ISO with custom install behavior. Calamares would need project-specific integration:

1. **Packaging/build**
   - Add Calamares + required Qt/KPMcore deps to overlay/sets (or accept upstream ebuilds) and verify OpenRC/non-systemd behavior.
   - Ensure it builds in the chroot and fits ISO size/runtime deps.

2. **Install flow parity (must match current installer)**
   - Disk partitioning (UEFI/BIOS, Btrfs/subvol layout used by GothAngelsOS).
   - Optional LUKS/encryption flow.
   - Copy/unpack live rootfs/squashfs payload exactly as current installer expects.
   - Bootloader install (GRUB) with GothAngelsOS IDs/naming.
   - User creation, hostname, locale/timezone/keymap (including auto-detect behavior).
   - OpenRC services enablement (display manager, NetworkManager, etc.), fstab/crypttab, initramfs/dracut as needed.
   - Preserve GothAngelsOS branding, logs, and post-install cleanup of live-only files.

3. **Calamares modules/config to author**
   - `settings.conf` sequence, branding desc/QML, `welcome`, `locale`, `keyboard`, `partition`, `users`, `summary`.
   - Likely `unpackfs` (or custom module) for the live image payload.
   - `fstab`, `localecfg`, `openrcdmcryptcfg`/services, `grubcfg`/`bootloader`, `umount`.
   - Custom job/module for GothAngelsOS-specific cleanup and config (live marker removal, service tweaks).

4. **Risk/testing**
   - High regression risk vs. working Rust installer (`--check`, dry-run, unattended config, GUI/TUI).
   - Needs full VM install tests (BIOS/UEFI, encrypted/plain, auto/manual partition).

## Recommendation
- Keep `gothangelsos-installer` as the supported installer.
- If Calamares is desired later, add it as **experimental** in parallel:
  - create `overlay/app-misc/gothangelsos-calamares-config` (branding + settings/modules),
  - add a `gothangelsos-calamares` set/profile hook,
  - wire a live-session launcher,
  - validate against the same install checklist before replacing default installer.
