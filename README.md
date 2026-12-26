<p align="center">
  <img src="branding/github-social-preview.png" alt="DopeOS" width="100%" />
</p>

# DopeOS

**Dopamine, not bloat.** A lightweight, gaming-tuned Linux distribution on
**Artix Linux / OpenRC**, with its own signed pacman repository, Quickshell +
Hyprland desktop, Calamares installer, native Steam, and a leaf identity all
the way down to the kernel.

| | |
|---|---|
| **Version** | 1.1 (Ashen) |
| **Base** | Artix Linux (OpenRC) + Arch `[extra]` / `[multilib]` binary packages |
| **Package manager** | `pacman` — Artix/Arch repos + DopeOS's own signed `[dopeos]` repo |
| **Init** | OpenRC (no systemd) |
| **Desktop** | Quickshell + Hyprland (only shell; no Waybar fallback) |
| **Installer** | Calamares with DopeOS branding and native `steam` app selection |
| **Gaming** | Native Steam (multilib, no Flatpak), gamemode, MangoHud, gamescope, Mesa/Vulkan, optional NVIDIA |
| **Kernel** | `linux-zen` (with `linux-dopeos` / `-dopeos` localversion in progress) |
| **Signature** | Green DopeOS leaf — vector `logo.svg`, 7-frame `.ico`, wallpapers, leaf ASCII in fastfetch / `/etc/issue` |
| **Arch** | `x86_64` |
| **ISO** | `dopeos-1.1-Ashen-x86_64.iso` |

## Why Artix + our own repo?
Binary packages mean a fast install and no compilation on the target machine,
while OpenRC keeps the base lean. Independence comes from owning the parts users
actually see and update:

- `[dopeos]` — our own **GPG-signed** pacman repo (`dopeos-repo/`), with
  `dopeos-keyring`, `dopeos-branding`, `dopeos-rice`, `dopeos-calamares`,
  `dopeos-meta`, and `linux-dopeos`.
- DopeOS-owned `os-release`, Calamares branding/app list, SDDM lock theme,
  Quickshell rice, wallpapers, leaf icons, fastfetch banner, and helper scripts.
- A clear path to fork more packages into our PKGBUILDs over time without
  sacrificing native Steam or 32-bit gaming support.

See [`dopeos-repo/README.md`](dopeos-repo/README.md) for the signing key, repo
build, local testing, and publishing workflow.

## Defaults
- **Launcher:** `fuzzel` · **File manager:** `thunar`
- **Terminals:** `kitty` and `foot`
- **Shell UI:** Quickshell only (no Waybar autostart)
- **Wallpaper:** `/usr/share/dopeos/wallpaper/dopeos-wallpaper.png`, also used by
  SDDM lock and hyprlock
- **Fonts:** `noto-fonts-cjk`, Inter, JetBrains Mono
- **Updates:** `sudo dopeos-update` → `pacman -Syu` across all configured repos

## Build
On an Artix/Arch host:
```bash
sudo ./build-in-container.sh repo     # build + sign the DopeOS repo (one time)
sudo ./build.sh all                   # bootstrap, rootfs, ISO
```

On any other host (Podman/Docker):
```bash
sudo ./build-in-container.sh repo
sudo DOPEOS_CONTAINER_IMAGE=docker.io/artixlinux/artixlinux:latest ./build-in-container.sh all
```

The ISO build detects `dopeos-repo/out/x86_64/dopeos.db.tar.gz` automatically,
installs DopeOS packages from the local signed repo, then rewrites `[dopeos]` in
the installed system's `/etc/pacman.conf` to `DOPEOS_REPO_URL`
(default `https://repo.dopeos.dev/$repo/os/$arch`).

## Regenerating branding art
All leaf art comes from one 2048×2048 master (`branding/logo-master.png`) and
the shipped wallpapers:
```bash
python3 branding/render-icons.py           # 256/512 PNGs + 7-frame ICO
python3 branding/generate-branding-art.py  # vector logo.svg, login badge, social card
```

## Project layout
| Path | Purpose |
|---|---|
| `branding/` | `os-release`, `issue`, leaf master, SVG/PNG/ICO icons, wallpapers, ASCII banner, art generators |
| `config/packages/` | Desktop, gaming, and live package lists |
| `config/calamares/` | Calamares settings, branding, and app selection (native `steam`) |
| `dopeos-repo/` | Signing key, PKGBUILDs, repo builder, README, CI publish workflow |
| `overlay/dopeos-theme/` | Quickshell/Hyprland rice, wallpapers, SDDM lock theme, helper scripts |
| `scripts/` | Bootstrap, rootfs, ISO, and verification stages |

## Roadmap
1. **Now:** Artix/OpenRC base + Quickshell desktop + signed `[dopeos]` repo + Calamares ISO.
2. **Next:** `linux-dopeos` kernel package, gaming/Mesa/PipeWire overrides in our repo.
3. **Later:** A super-stripped-down DopeOS variant for low-power laptops, and gradual
   growth of DopeOS-owned packages toward full independence.

## License
MIT — see [`LICENSE`](LICENSE).
