<p align="center">
  <img src="assets/gothangelsos-cobweb-logo-512.png" alt="GothAngelsOS pentagram logo" width="160" />
</p>

# GothAngelsOS

A lightweight, source-built gaming operating system based on **Gentoo** (OpenRC), with its own kernel, installer, and Deep Black desktop experience for **Hyprland** and **regular Plasma**.

| | |
|---|---|
| **Version** | 1.1 (Ashen) |
| **Base** | Gentoo (OpenRC + elogind, GothAngelsOS overlay/profile) |
| **Kernel** | `sys-kernel/gothangelsos-kernel` — 6.12.119 LTS + gaming-oriented tuning, `-gothangelsos` localversion |
| **Init** | OpenRC (default) |
| **Desktops** | Hyprland with the monochrome rice (default); regular Plasma (Wayland) is an opt-in profile |
| **Installer** | `gothangelsos-installer` — custom Rust TUI/GUI wizard with session profiles and feature/app customization |
| **Filesystem** | btrfs (default, subvolumes), ext4, xfs; LUKS2 option |
| **Bootloader** | GRUB2 (BIOS + UEFI) |
| **Arch** | amd64 (64-bit image, `ABI_X86="64"`) |
| **ISO** | `gothangelsos-1.1-Ashen-amd64.iso` |

**`v1.1` is a fresh GothAngelsOS ISO.** It carries the full GothAngelsOS rebrand (renamed repo, binaries, configs, installer, and assets), the pentagram fastfetch logo, lightweight quick actions/cheatsheet menus, and compatibility fallbacks for mixed installs. Existing systems can pull source changes with `sudo gothangelsos-update` after switching to the GothAngelsOS repo.

GothAngelsOS aims for a fast, gaming-focused desktop with one consistent greyscale look — floating rounded top-bar capsules, near-opaque panels and rounded windows — prebuilt desktop/gaming essentials, and a simple update flow on top of Gentoo/Portage.

## What’s in 1.1

- **Clean rebuild:** built from a fresh stage3 chroot populated only from this repository, so no maintainer accounts, browser profiles, game saves or local overrides are baked into the image. The theme is `gothangelsos-theme-1.0-r52` with `gothangelsos-theme-1.0-r49` installers still upgradeable via `sudo gothangelsos-update`.
- **Hyprland config that actually loads:** Hyprland 0.57 reads `~/.config/hypr/hyprland.lua` and ignores `hyprland.conf`. The rice is now a Lua config plus a `gothangelsos-colors.lua` palette module, with `~/.config/hypr/local.lua` loaded for personal tweaks.
- **Session reliability:** SDDM shows exactly the one session chosen in the installer (GothAngelsOS or regular Plasma), seeded in `/var/lib/sddm/state.conf`. Portals and a polkit agent start from `gothangelsos-portals` on OpenRC; `gothangelsos-session` applies the rice before launch; waybar and fastfetch have system-wide fallbacks and reliable autostart.
- **One look, no appearance page:** the refined Ashen greyscale rice — floating rounded top-bar capsules on a near-opaque bar, rounded windows — is the only GothAngelsOS appearance and is applied to every install. `gothangelsos-dotfiles` remains available for advanced users but the installer no longer asks.
- **Installer:** desktop profile choices are Hyprland, regular Plasma and TTY-only; the chosen session is seeded for the installed user. Plasma comes from the opt-in `@plasma` set and is removed from non-Plasma installs. The progress panel lists finished stages at 100%, shows the real stage count, and no helper command can paint over the TUI.
- **Fixes:** repaired `gothangelsos-theme` merge collisions that could leave an ISO without `gothangelsos-shell`, waybar config, portal prefs or dark-mode defaults; portal overrides live under `/etc/xdg-desktop-portal`.
- **Settings/devices:** `gothangelsos-settings` launcher; under Hyprland use `wdisplays` and compositor device tools (KDE device panels require a Plasma session).
- **Branding & theme:** soft-white spiderweb GothAngelsOS logo and GothAngelsOS identity (no Gentoo welcome/identity leaks). Refined Ashen greyscale parity across Hyprland and regular Plasma (#000000 base, #D8D8D8 text, #E8E8E8 accents, #7A7A7A dim); translucent kitty (opacity 0.82, `auto` fonts) with a chafa-symbol cobweb fastfetch card, and `Super+Shift+S` screenshot snips.
- **Hyprland UI:** near-opaque top bar (waybar) — left: clickable workspace boxes and window title; centre: mpris pill (icon, title and artist only — no stuck track time, no playlist name) that follows Spotify first and then BetterSoundCloud, and toggles the music dropdown; right: ▧ waypaper, ⟳ update badge, clock, tray, ▾ performance, ⏻ power. `gothangelsos-menu` backs Super+D / Super+R, Super+M toggles a compact 340×340 music card with lightly frosted cover art, a spinning vinyl whose centre label is the current cover, bold pure black/white title/artist at the top left, an elapsed/total progress bar with borderless playback buttons directly beneath it, and a slim flat vertical volume bar on the right edge. `gothangelsos-stats` opens the corner performance panel. Both dropdowns dismiss on outside click.
- **Updates & packaging:** updates are not automatic — run `sudo gothangelsos-update` yourself when the Waybar badge appears. `gothangelsos-update` handles sync/@world/depclean/config/kernel+GRUB/flatpak/rice. Gentoo x86-64-v3 binpkgs are used by default via `--getbinpkg`, with `--fast`, `--strict-use`, `--buildpkg` and `--no-compile` controls; third-party overlays ship in the image so @world stays resolvable.

> **Plasma & X11:** regular Plasma 6.8.3 in this image is **Wayland-only** (`startplasma-wayland`, no `startplasma-x11` / Plasma X11 session). X11 Plasma is not available in 1.1 without adding X11 session packages.

## Colourways (dynamic accents)

The Deep Black base and grey text ramp never change, so CJK glyphs and kaomoji stay readable on every wallpaper. Only accents follow the colourway:

- **Automatic:** waypaper runs `gothangelsos-accent "$wallpaper"` after each wallpaper change. It extracts a bright, saturated colour and retints Hyprland borders, waybar, GTK 3/4, kitty, wofi and Spicetify.
- **Signature crimson:** `gothangelsos-accent --apply /usr/share/gothangelsos/colourways/gothangelsos-crimson.json`
- **Any colour:** `gothangelsos-accent --apply '#ee0001'`
- **Back to Ashen soft-white:** `gothangelsos-accent --reset`

Presets live in `overlay/gothangelsos-theme/gothangelsos-theme/files/colourways/` and install to `/usr/share/gothangelsos/colourways/`.

## Recent desktop implementations (theme r41–r52)

- **Spinning vinyl:** a rotating vinyl record drawn in GTK/Cairo has grooves, a fixed light reflection and the current cover as the centre label. It spins only while Spotify plays, and the cover is treated as the label rather than the whole card background.
- **High-contrast everything:** `art_is_light()` drives pure white or black text, buttons, the seek bar and the volume bar. On dark art they are plain white; on light art they are plain black. No glows, outlines or button boxes, so nothing blends into the cover. Artwork detection never blocks the GTK thread.
- **Faster track changes:** the card polls Spotify once every 250 ms with a single `playerctl` metadata call, and prepares artwork in a background thread. The name and cover appear much sooner without disturbing the animation.
- **Waybar time removed:** the MPRIS pill's `{dynamic}` lists only title and artist, so the static track length/position that never moved is gone. The card keeps its elapsed/total labels and seek bar.
- **Cleaner layout:** the title and artist are bold and slightly larger at the top left, the mute button is gone, and flat playback buttons sit directly under the progress bar. The volume control is a slim, flat vertical bar on the right edge; dragging it up raises Spotify-only volume and down lowers it, applied live while dragging. No system sink is touched.
- **Smoother interaction:** dragging the seek bar only previews it; on release Spotify seeks to that point and playback continues from there without the bar snapping back. Volume changes are applied continuously during the drag (up = louder, down = quieter), without touching the system sink.
- **Long titles:** a title too wide for the card wraps onto a second line instead of being cut off.
- **Centred music pill:** the Spotify MPRIS pill sits alone at the centre of the top bar and shows only icon, title and artist. No audio visualizer is installed.
- **Cleaner updater:** retired Vesktop entries are removed from custom Portage sets as well as `world`, so `@world` stops reinstalling it and the update badge clears after a successful run.
- **Packaging:** these changes ship in `gothangelsos-theme-1.0-r52`; theme r46 also added animation to floating window toggles.

## Screenshots

| Terminal | Top bar |
|---|---|
| ![GothAngelsOS fastfetch card and health check](docs/screenshots/01-terminal.png) | ![Waybar](docs/screenshots/02-waybar.png) |

| Music card | Music over wallpaper |
|---|---|
| ![Music card](docs/screenshots/03-music-card.png) | ![Music over wallpaper](docs/screenshots/06-music-background.png) |

| Performance | Launcher |
|---|---|
| ![Performance panel](docs/screenshots/04-stats.png) | ![Curated application launcher](docs/screenshots/05-launcher.png) |

## Key features

- **Two desktop experiences:** Hyprland (Wayland) by default, with regular Plasma available through the opt-in profile.
- **Gaming-oriented stack:** gamescope, gamemode, MangoHud, vkBasalt, vkd3d-proton, Lutris, Heroic, PipeWire/WirePlumber, Vulkan/Mesa tooling (and NVIDIA driver support option).
- **Prebuilt essentials:** Firefox, Discord, OpenCode, Spotify, BetterSoundCloud (ad-free SoundCloud client), Dolphin, kitty, waybar, wofi, mako, mpv/imv and more (no compile during install for included apps).
- **Music everywhere:** the Super+M card and vinyl show Spotify first, then fall back to BetterSoundCloud tracks through a small bundled bridge; BetterSoundCloud itself ships a matching black/JetBrains Mono GothAngelsOS theme with Discord-level compositor transparency.
- **GothAngelsOS tooling:** `gothangelsos-installer`, `gothangelsos-update`, `gothangelsos-rice`, `gothangelsos-fastfetch`, `gothangelsos-shell`, `gothangelsos-session`, `gothangelsos-wallpaper`, `gothangelsos-shot`, `gothangelsos-gaming`, `gothangelsos-plasma-setup`, `gothangelsos-settings`.

## Install

Download the latest release ISO (split parts + checksums): **[Releases](https://github.com/ugss96/GothAngelsOS/releases)**

Reassemble and verify (Linux/macOS):
```bash
cat gothangelsos-1.1-Ashen-amd64.iso.part-* > gothangelsos-1.1-Ashen-amd64.iso
sha256sum -c SHA256SUMS.txt
```

Windows (PowerShell/CMD):
```bat
copy /b gothangelsos-1.1-Ashen-amd64.iso.part-* gothangelsos-1.1-Ashen-amd64.iso
```

Flash with Ventoy, Rufus, balenaEtcher, or `dd` (UEFI supported). Boot the live medium and run:
```bash
gothangelsos-installer
```

Unattended install:
```bash
gothangelsos-installer -c /etc/gothangelsos/install.toml -y
```

## Package management & updates

GothAngelsOS uses **Portage** (Gentoo) and **OpenRC**. The Gentoo **x86-64-v3 binhost is configured by default** with source fallback: `emerge` prefers matching prebuilt binaries and builds from source when a binary does not match.

```bash
sudo emerge --sync
sudo emerge -av <package>
sudo emerge -avuDN @world
```

One-command updater:
```bash
sudo gothangelsos-update           # sync, update world, depclean, config updates, flatpak, rice
sudo gothangelsos-update --check   # dry run
```

- Enabled repos in image config: `gentoo`, `gothangelsos` (local overlay), and the three third-party overlays (`guru`, `hyproverlay`, `steam-overlay`), which ship in the image and stay enabled on installed systems.
- See installed docs: `/usr/share/gothangelsos/GOTHANGELOSOS-INFO.txt`

## Steam / 32-bit note

This image is **64-bit only** (no multilib runtime shipped). Native 32-bit Steam/Wine stacks are not included yet.
- **Flatpak Steam** works (kernel has 32-bit emulation). Flatpak and Flathub are preinstalled, so just install `com.valvesoftware.Steam`.
- Distrobox is another option.
- Native multilib/Steam support is on the roadmap.

## Repository layout

```text
GothAngelsOS/
├── build.sh                  # build entry point
├── config/                   # Portage config, repos, sets, profile bits
├── kernel/                   # kernel config/patchset
├── overlay/                  # GothAngelsOS Gentoo overlay (ebuilds, theme/rice, tools)
├── installer/                # Rust installer (gothangelsos-installer)
├── livecd/                   # live-medium overlay
├── branding/                 # os-release, logos, version, issue
├── scripts/                  # build pipeline stages (00-fetch … 50-check)
└── docs/                     # build/architecture/release docs
```

## Building (from source)

GothAngelsOS is built on a Gentoo-capable host with the required tools and disk space.

```bash
git clone https://github.com/ugss96/GothAngelsOS && cd GothAngelsOS
sudo ./build.sh fetch      # stage3, snapshots, overlays, patchset, vendor deps
sudo ./build.sh bootstrap  # unpack/apply config/base system
sudo ./build.sh kernel     # build gothangelsos-kernel
sudo ./build.sh rootfs     # emerge sets, installer, rice, branding
sudo ./build.sh iso        # squashfs/initramfs/GRUB hybrid ISO
# or
sudo ./build.sh all
```

Output: `build/gothangelsos-1.1-Ashen-amd64.iso`

See [`docs/BUILD.md`](docs/BUILD.md), [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md), and [`docs/RELEASE.md`](docs/RELEASE.md) for details. If you are maintaining GothAngelsOS or pushing out updates, start with [`docs/MAINTENANCE.txt`](docs/MAINTENANCE.txt).

## Design rules

1. **Everything is an ebuild where practical.** System components and theme are packaged in the overlay.
2. **No silent patching.** Kernel patch sources/hashes are tracked and verified.
3. **The rice is a package.** `gothangelsos-theme`/`gothangelsos-rice` can re-apply the look idempotently.
4. **Installer installs the built system.** The live/install flow uses the produced rootfs + your choices.

## Roadmap

Planned work beyond 1.1 is tracked in [`ROADMAP.md`](ROADMAP.md) (multilib/native Steam, encryption/install UX improvements, handheld support, richer UI shell experiments, etc.).

## License

MIT for the build system, installer, rice and docs (where applicable). Ebuilds follow Gentoo conventions (typically GPL-2.0). See [`LICENSE`](LICENSE).
