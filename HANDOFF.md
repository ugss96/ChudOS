# DopeOS handoff (current state)

## Identity / naming
- Distro name: **DopeOS** (rebrand applied across repo source/config/scripts/overlay/docs/installer/branding).
- Repo: `https://github.com/ugss96/DopeOS.git` (local clone, branch `main`).
- No tracked old distro-name matches should remain in source (except intentional cleanup patterns where needed).
- Kernel packaging renamed to DopeOS: `overlay/sys-kernel/dopeos-kernel/`, `overlay/sys-kernel/dopeos-kernel-sources/`, `overlay/eclass/dopeos-kernel.eclass`, profile/config refs updated.

## Repo structure (important paths)
- `build.sh`, `Makefile`, `scripts/` - build pipeline (stage3/rootfs/ISO/image). `./build.sh iso` repacks existing `build/rootfs` (does **not** rebuild rootfs).
- `config/` - Portage/make/profile/package sets/repos/conf (`config/make.conf`, `config/package.use/*`, `config/sets/*`, `config/repos.conf/*`).
- `overlay/` - local Portage overlay (DopeOS packages).
  - `overlay/dopeos-theme/dopeos-theme/` - rice/theme package (`dopeos-theme-1.0-r53.ebuild` + `files/`).
  - `overlay/dopeos-desktop/` - desktop metapackage.
  - `overlay/app-admin/dopeos-installer/` - installer package.
  - `overlay/sys-kernel/dopeos-kernel*` - kernel packages.
  - `overlay/media-sound/bettersoundcloud/` - BetterSoundCloud ebuild.
- `installer/` - Rust TUI/GUI installer (`dopeos-installer`).
- `branding/` - branding assets (`dopeos-logo*`, `dopeos-login.png`, `github-social-preview.png`, os-release/issue/version).
- `overlay/dopeos-theme/dopeos-theme/files/` - source-of-truth rice/system files installed by theme ebuild.
- `docs/`, `README.md`, `DOPEOS-STATUS.txt`, `HANDOFF.md` - docs/status/handoff.

## Installer (Rust, default)
- Source: `installer/src/{main.rs,app.rs,ui.rs,gui.rs,config.rs,install.rs,bootloader.rs,disk.rs,rootfs.rs,...}`
- Branding: DopeOS name/wordmark; TUI logo uses the new ASCII (`installer/src/theme.rs` `LOGO`).
- ESP/FAT label: **`DOPEOS`** (safe <=11 chars) in `installer/src/install.rs` (`mkfs.vfat -n DOPEOS`, GPT label `DOPEOS_ESP`).
- Extras menu includes: Gaming stack, Steam (Flatpak fallback), Firefox, Discord, OpenCode, Spotify, **BetterSoundCloud**, Waypaper, Fish, Zsh, Flatpak (`installer/src/config.rs/app.rs/install.rs/gui.rs`).
- BetterSoundCloud install path: `emerge_app media-sound/bettersoundcloud` (overlay ebuild present).
- Build check passed: `cd installer && cargo check --offline`.

## Live rice (applied on this machine) + repo copies
- Bar (Quickshell, primary): `~/.config/quickshell/shell.qml` (repo: `overlay/dopeos-theme/dopeos-theme/files/rice/quickshell/shell.qml`)
  - Frosted dark/minimal bar, edge-flush option, animations kept light.
  - Workspace beans (1-9), clickable; Hyprland 0.57 dispatch: `Hyprland.dispatch("hl.dsp.focus({ workspace = N })")` / `hyprctl eval "hl.dsp.focus({ workspace = N })"`.
  - Center music pill (shows paused/track present, hides when closed).
  - Tray, updater, wallpaper, stats, vol/net, clock, power. Action icon opens actions/menu.
- Bar mode: `~/.config/dopeos/bar-mode` (quickshell). Switcher: `~/.local/bin/dopeos-bar-switch` (symlinked) / repo `overlay/.../files/system/dopeos-bar-switch`.
- Startup/autostart: ``dopeos-autostart`` and repo `overlay/.../files/system/dopeos-autostart` respect bar mode, start Quickshell when selected, create/update XDG user dirs, apply monitor-selected wallpaper.
- Wallpaper/accent scripts: `dopeos-accent`, `dopeos-bar-settings` restart active bar only (no Waybar relaunch when Quickshell active).
- Wallpaper system: `overlay/.../files/system/dopeos-wallpaper` (and `~/.local/bin/dopeos-wallpaper`)
  - Auto-selects best bundled variant by monitor resolution (exact or closest aspect/size).
  - Applies via hyprpaper; writes Waypaper config to show only the fitted wallpaper (`~/.local/state/dopeos/current/` symlink).
  - Variants bundled in repo: `overlay/dopeos-theme/dopeos-theme/files/rice/wallpapers/variants/` (`1920x1080, 2560x1440, 2560x1600, 2880x1800, 3840x2160` PNG). Ebuild installs variants and defaults 3840x2160 as fallback.
- Menus/UI style:
  - Wofi: `~/.config/wofi/style.css` + `config` (repo `overlay/.../rice/wofi/`), frosted dark, plain search prompt.
  - Quick actions: ``dopeos-actions`` (symlinked as `dopeos-actions`), prompt ``; repo `overlay/.../files/system/dopeos-actions`.
  - Wlogout: frosted style (`~/.config/wlogout/style.css`, repo `overlay/.../rice/wlogout/style.css`).
  - Mako: frosted notifications (`~/.config/mako/config`, repo copies).
- Hyprland/lock: `~/.config/hypr/hyprland.lua` tuned for frosted look (lower blur passes for perf), workspace binds/scroll support 1-9. Hyprlock updated for local login image path (`~/.local/share/dopeos/rice/dopeos-login.png`).
- Terminal: Kitty frosted transparent dark (`background #0b0f12`, opacity ~0.32, blur 32), repo `overlay/.../rice/kitty/kitty.conf`.
- Login/SDDM (repo/build): `overlay/.../files/sddm/dopeos-lock/Main.qml` restyled to match frosted rice; uses `/usr/share/dopeos/rice/dopeos-login.png` and `/usr/share/dopeos/wallpaper/dopeos-wallpaper.png`. SDDM conf files installed by ebuild (`/etc/sddm.conf.d` + theme in `/usr/share/sddm/themes/dopeos-lock`).
- Fastfetch: DopeOS ASCII set (`~/.config/fastfetch/dopeos.txt` + repo fastfetch files/config).
- User dirs/Dolphin: standard dirs created; `~/.config/user-dirs.dirs` and `~/.local/share/user-places.xbel` pinned (Home/Desktop/Documents/Downloads/Music/Pictures/Videos). Repo defaults added (`overlay/.../rice/xdg/user-dirs.dirs`, `user-places.xbel`); `dopeos-rice`/autostart seed them.
- Login image asset used: `/home/brah/Downloads/login_lock screen.png` copied to repo `overlay/.../rice/dopeos-login.png` and live `~/.face`/`~/.face.icon`/`~/.local/share/dopeos/rice/dopeos-login.png`. Social preview copied to `branding/github-social-preview.png`.

## Package/theme wiring
- `dopeos-theme` ebuild installs rice, quickshell config, sddm theme/config, wallpaper variants/default, scripts (including `dopeos-bar-switch`, `dopeos-actions`), icon overrides, and docs. Postinst runs wallpaper + `dopeos-rice --system`.
- `dopeos-rice` manages rice trees and also seeds XDG user-dirs/places files.
- Desktop deps include cursor/icon support (`kde-plasma/breeze`, Papirus/Adwaita/bibata etc. in desktop/theme where relevant); Hyprland cursor config points to Breeze Light.
- Folder icons: `Papirus-DopeOS-Dark` (inherits Papirus-Dark) overrides folder icons with white variants for Dolphin/GTK/Qt consistency.

## Build / release safety notes (critical)
- **Do not use `./build.sh iso` alone after source changes** expecting rootfs updates; it repacks existing `build/rootfs`. Reinstall updated theme into `build/rootfs` before ISO rebuild.
- `DOPEOS-STATUS.txt` contains the prior known-good rebuild/copy commands and pitfalls.
- Built/ventoy ISO may be stale vs source (rebuild needed). Do not upload GitHub v1.1 assets until real install/boot is verified.
- No sudo-capable TTY in this shell: system SDDM/AccountsService install, rootfs package reinstall, ISO rebuild/copy, and privileged tests must be run by user in sudo TTY.
- For freshest packages on the built image, refresh Portage snapshot/sync and rebuild packages/rootfs during the build (package freshness depends on snapshot/mirrors at build time).

## Suggested sudo rebuild/install sequence (user-run)
```bash
cd installer && cargo build --release --offline
# reinstall updated dopeos-theme into build/rootfs (ebuild manifest/install per project flow)
# inject/copy built installer into build/rootfs as needed
sudo ./build.sh iso
# copy ISO to Ventoy, sync, sha256 verify
```
(Use the exact commands from `DOPEOS-STATUS.txt` for your local build layout; ensure theme is reinstalled into `build/rootfs` first.)

## Known/remaining items
- Real install/boot verification on rebuilt ISO still required (UEFI boot, ESP formats as `DOPEOS`, SDDM/login/rice, installer extras including BetterSoundCloud/Discord/Spotify).
- Local system SDDM/AccountsService icon not applied by agent (no sudo). Repo/theme files are ready.
- Warframe/Flatpak performance issue was diagnosed partially (GE-Proton11-17 installed; CPU governor/EPP/power/VRAM checks recommended) but not fully resolved.
