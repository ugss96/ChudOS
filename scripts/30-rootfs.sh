#!/usr/bin/env bash
# Stage: rootfs — install DopeOS desktop, branding, Calamares, and live config.
set -Eeuo pipefail
DOPEOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/common.sh
source "${DOPEOS_ROOT}/scripts/lib/common.sh"

require_root
require_artix_host
trap_umount

step "rootfs: configuring DopeOS (Artix ${DOPEOS_INIT})"
[[ -d "${CHROOT}/etc" ]] || die "chroot missing; run ./build.sh bootstrap first"
rm -f "${BUILD_DIR}/missing-packages.txt"

mount_chroot
cp -fL /etc/resolv.conf "${CHROOT}/etc/resolv.conf" 2>/dev/null || true

# Pacman sandbox (Landlock/download user) can fail inside containers; disable in chroot.
if [[ -f "${CHROOT}/etc/pacman.conf" ]]; then
	# Only add DisableSandbox if this pacman understands it (avoid breaking config)
	if chroot_sh "pacman --help 2>&1 | grep -q -- --disable-sandbox"; then
		grep -q '^DisableSandbox' "${CHROOT}/etc/pacman.conf" || sed -i '/^\[options\]/a DisableSandbox' "${CHROOT}/etc/pacman.conf"
	fi
	sed -i 's/^#\?DownloadUser.*/#DownloadUser = alpm/' "${CHROOT}/etc/pacman.conf" || true
	# Avoid false "not enough free disk space" in container/bind-mount setups.
	sed -i 's/^CheckSpace/#CheckSpace/' "${CHROOT}/etc/pacman.conf" || true
fi
mkdir -p "${CHROOT}/var/cache/pacman/pkg" "${CHROOT}/var/lib/pacman"
# Ensure cache dir is a real writable dir (not a broken mountpoint/file)
if [[ ! -d "${CHROOT}/var/cache/pacman/pkg" ]]; then
	rm -rf "${CHROOT}/var/cache/pacman/pkg" 2>/dev/null || true
	mkdir -p "${CHROOT}/var/cache/pacman/pkg"
fi
# Wrapper: always pass --disable-sandbox when supported.
install -d "${CHROOT}/usr/local/bin"
cat > "${CHROOT}/usr/local/bin/pacman-safe" <<'SH'
#!/usr/bin/env bash
args=()
if /usr/bin/pacman --help 2>&1 | grep -q -- --disable-sandbox; then
  args+=(--disable-sandbox)
fi
# Noninteractive: pick defaults for providers/prompts where possible.
exec /usr/bin/pacman --noconfirm --needed --ask=4 "${args[@]}" "$@"
SH
chmod +x "${CHROOT}/usr/local/bin/pacman-safe"

# Ensure chroot has usable keyrings before package installs.
chroot_sh "pacman-key --init >/dev/null 2>&1 || true; pacman-key --populate artix >/dev/null 2>&1 || true; pacman-key --populate archlinux >/dev/null 2>&1 || true" || true

# Keep Artix base repos, and add Arch [extra] + [multilib] for hyprland,
# quickshell and native Steam (which lives in Arch [multilib] along with the
# lib32-* gaming libraries). Disable Artix [lib32] so the two 32-bit repos
# never provide conflicting lib32-* packages.
if [[ -f "${CHROOT}/etc/pacman.conf" ]]; then
	sed -i '/^\[lib32\]/s/^/#/' "${CHROOT}/etc/pacman.conf" || true
	if [[ ! -f "${CHROOT}/etc/pacman.d/mirrorlist-arch" ]]; then
		cat > "${CHROOT}/etc/pacman.d/mirrorlist-arch" <<'EOF'
Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch
Server = https://mirror.rackspace.com/archlinux/$repo/os/$arch
EOF
	fi
	if ! grep -q '^\[extra\]' "${CHROOT}/etc/pacman.conf"; then
		cat >> "${CHROOT}/etc/pacman.conf" <<'EOF'

# Arch repos (hyprland, quickshell, native Steam and 32-bit gaming libs)
[extra]
Include = /etc/pacman.d/mirrorlist-arch
EOF
	fi
	if ! grep -q '^\[multilib\]' "${CHROOT}/etc/pacman.conf"; then
		cat >> "${CHROOT}/etc/pacman.conf" <<'EOF'

[multilib]
Include = /etc/pacman.d/mirrorlist-arch
EOF
	fi
	# Import Arch keyring trust in target if possible
	chroot_sh "pacman-key --init >/dev/null 2>&1 || true; pacman-key --populate artix >/dev/null 2>&1 || true; pacman-key --populate archlinux >/dev/null 2>&1 || true" || true
	chroot_sh "/usr/local/bin/pacman-safe -Sy --noconfirm --needed artix-keyring archlinux-keyring >/dev/null 2>&1 || true" || true
fi

# universe/omniverse naming fallback is handled by Artix mirrorlists; just sync.
chroot_sh "/usr/local/bin/pacman-safe -Sy --noconfirm" || true

# ------------------------------------------------------- DopeOS own repo -----
# If dopeos-repo has been built, install DopeOS-owned packages from our signed
# repository. Otherwise fall back to direct overlay copies (keeps ISO builds
# working before the repo exists).
DOPEOS_REPO_ROOT="${DOPEOS_ROOT}/dopeos-repo"
DOPEOS_REPO_ARCH_DIR="${DOPEOS_REPO_OUT:-${DOPEOS_REPO_ROOT}/out/${DOPEOS_ARCH}}"
DOPEOS_REPO_URL="${DOPEOS_REPO_URL:-https://repo.dopeos.dev/\$repo/os/\$arch}"
USE_LOCAL_DOPEOS_REPO=0
if [[ -f "${DOPEOS_REPO_ARCH_DIR}/dopeos.db.tar.gz" ]]; then
	step "rootfs: installing DopeOS packages from local signed repo"
	USE_LOCAL_DOPEOS_REPO=1
	install -d "${CHROOT}/opt/dopeos-repo"
	cp -f "${DOPEOS_REPO_ARCH_DIR}"/* "${CHROOT}/opt/dopeos-repo/"
	cp -f "${DOPEOS_REPO_ROOT}/keys/dopeos-public.asc" "${DOPEOS_REPO_ROOT}/keys/.fingerprint" "${CHROOT}/opt/dopeos-repo/" 2>/dev/null || true
	if ! grep -q '^\[dopeos\]' "${CHROOT}/etc/pacman.conf"; then
		cat >> "${CHROOT}/etc/pacman.conf" <<'EOF'

[dopeos]
SigLevel = Required DatabaseOptional TrustedOnly
Server = file:///opt/dopeos-repo
EOF
	fi
	chroot_sh "pacman-key --init >/dev/null 2>&1 || true; pacman-key --add /opt/dopeos-repo/dopeos-public.asc >/dev/null 2>&1 || true; pacman-key --lsign-key \"\$(cat /opt/dopeos-repo/.fingerprint)\" >/dev/null 2>&1 || true" || true
	chroot_sh "/usr/local/bin/pacman-safe -Sy --noconfirm" || true
	# dopeos-keyring bootstraps trust for the rest of the repo
	chroot_sh "/usr/local/bin/pacman-safe -U --noconfirm /opt/dopeos-repo"/dopeos-keyring-*.pkg.tar.zst \
		|| warn "dopeos-keyring install from local repo failed"
	for dopeos_pkg in dopeos-branding dopeos-rice dopeos-calamares; do
		chroot_sh "/usr/local/bin/pacman-safe -S --noconfirm ${dopeos_pkg}" \
			|| warn "DopeOS repo package not installed: ${dopeos_pkg}"
	done
else
	info "rootfs: local DopeOS repo not built; using direct overlay copies"
fi

# Install package sets
install_pkgs_from_list() {
	local list="$1"
	local optional="${2:-0}"
	[[ -f "$list" ]] || die "missing package list: $list"
	mapfile -t pkgs < <(grep -vE '^\s*(#|$)' "$list")
	((${#pkgs[@]})) || return 0
	if [[ "${optional}" == "1" ]]; then
		for pkg in "${pkgs[@]}"; do
			chroot_sh "/usr/local/bin/pacman-safe -S ${pkg}" || warn "optional package not installed: ${pkg}"
		done
		return 0
	fi
	# Try bulk install first (best dep resolution). If it fails (e.g. a package
	# name differs on Artix repos), fall back to per-package installs so one bad
	# name doesn't kill the whole build.
	if ! chroot_sh "/usr/local/bin/pacman-safe -Syu --noconfirm --needed ${pkgs[*]}"; then
		warn "bulk install failed for ${list}; retrying package-by-package"
		local missing=()
		for pkg in "${pkgs[@]}"; do
			chroot_sh "/usr/local/bin/pacman-safe -S ${pkg}" || missing+=("${pkg}")
		done
		if ((${#missing[@]})); then
			warn "packages not installed from $(basename "$list"): ${missing[*]}"
			printf '%s
' "${missing[@]}" >> "${BUILD_DIR}/missing-packages.txt"
		fi
	fi
}

step "rootfs: installing desktop packages"
install_pkgs_from_list "${DOPEOS_ROOT}/config/packages/desktop.list"

# If the bulk install missed core packages due provider prompts/name drift, retry critical ones explicitly.
for pkg in hyprland quickshell sddm-openrc xorg-xwayland xdg-desktop-portal-hyprland xdg-desktop-portal-gtk fuzzel thunar kitty firefox qt6-wayland qt5-wayland qt6-declarative qt6-svg qt5-graphicaleffects; do
  chroot_sh "pacman -Q ${pkg} >/dev/null 2>&1 || /usr/local/bin/pacman-safe -S ${pkg}" || warn "critical package retry failed: ${pkg}"
done
step "rootfs: installing live/installer packages"
# Calamares package name can vary; try common names.
if ! chroot_sh "/usr/local/bin/pacman-safe -S calamares" 2>/dev/null; then
	chroot_sh "/usr/local/bin/pacman-safe -S calamares-git" 2>/dev/null || die "calamares package not found (required for installer ISO)"
fi
install_pkgs_from_list "${DOPEOS_ROOT}/config/packages/live.list" "1"

# Gaming/runtime tools (safe/optional). Heavy/driver-specific ones are offered by Calamares.
step "rootfs: installing lightweight gaming/runtime tools"
for pkg in gamemode lib32-gamemode mangohud gamescope vulkan-tools mesa lib32-mesa; do
  chroot_sh "/usr/local/bin/pacman-safe -S ${pkg}" || warn "optional package not installed: ${pkg}"
done

# Critical desktop components check (fail early, don't ship broken ISO)
step "rootfs: verifying critical desktop components"
THEME_FILES="${DOPEOS_ROOT}/overlay/dopeos-theme/dopeos-theme/files"
missing_critical=()
for cmd in Hyprland sddm thunar kitty firefox fuzzel; do
  if ! chroot_sh "command -v ${cmd} >/dev/null 2>&1"; then
    missing_critical+=("${cmd}")
  fi
done
# quickshell binary name can vary
if ! chroot_sh "command -v quickshell >/dev/null 2>&1 || command -v qs >/dev/null 2>&1"; then
  missing_critical+=("quickshell")
fi
# Ensure session entry exists (independent of package installs)
if [[ ! -f "${CHROOT}/usr/share/wayland-sessions/dopeos.desktop" ]]; then
  install -d "${CHROOT}/usr/share/wayland-sessions"
  if [[ -f "${THEME_FILES}/system/dopeos.desktop" ]]; then
    install -m 0644 "${THEME_FILES}/system/dopeos.desktop" "${CHROOT}/usr/share/wayland-sessions/dopeos.desktop"
  fi
fi
if ! chroot_sh "test -f /usr/share/wayland-sessions/dopeos.desktop"; then
  missing_critical+=("dopeos.desktop(session)")
fi
if ((${#missing_critical[@]})); then
  echo "Missing critical components: ${missing_critical[*]}" >&2
  [[ -f "${BUILD_DIR}/missing-packages.txt" ]] && echo "See ${BUILD_DIR}/missing-packages.txt" >&2
  die "critical desktop components missing; refusing to build broken ISO"
fi

# Branding: os-release / lsb-release / issue (owned by dopeos-branding when repo is used)
if ! chroot_sh "pacman -Q dopeos-branding >/dev/null 2>&1"; then
	step "rootfs: applying DopeOS branding"
	install -d "${CHROOT}/etc" "${CHROOT}/usr/lib"
	if [[ -f "${DOPEOS_ROOT}/branding/os-release" ]]; then
		install -m 0644 "${DOPEOS_ROOT}/branding/os-release" "${CHROOT}/usr/lib/os-release"
		ln -sfn ../usr/lib/os-release "${CHROOT}/etc/os-release"
	fi
	[[ -f "${DOPEOS_ROOT}/branding/lsb-release" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/lsb-release" "${CHROOT}/etc/lsb-release"
	[[ -f "${DOPEOS_ROOT}/branding/issue" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/issue" "${CHROOT}/etc/issue"

	# Logos/wallpapers
	install -d "${CHROOT}/usr/share/dopeos" "${CHROOT}/usr/share/dopeos/wallpaper" "${CHROOT}/usr/share/pixmaps"
	[[ -f "${DOPEOS_ROOT}/branding/logo.svg" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/logo.svg" "${CHROOT}/usr/share/dopeos/logo.svg"
	[[ -f "${DOPEOS_ROOT}/branding/dopeos-logo.png" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/dopeos-logo.png" "${CHROOT}/usr/share/dopeos/dopeos-logo.png"
	[[ -f "${DOPEOS_ROOT}/branding/dopeos-logo-512.png" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/dopeos-logo-512.png" "${CHROOT}/usr/share/dopeos/dopeos-logo-512.png"
	[[ -f "${DOPEOS_ROOT}/branding/dopeos-login.png" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/dopeos-login.png" "${CHROOT}/usr/share/dopeos/dopeos-login.png"
	[[ -f "${DOPEOS_ROOT}/branding/dopeos-logo.png" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/dopeos-logo.png" "${CHROOT}/usr/share/pixmaps/dopeos-logo.png"
	[[ -f "${DOPEOS_ROOT}/branding/wallpaper.png" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/wallpaper.png" "${CHROOT}/usr/share/dopeos/wallpaper/dopeos-wallpaper.png"
	[[ -f "${DOPEOS_ROOT}/branding/wallpaper.png" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/wallpaper.png" "${CHROOT}/usr/share/dopeos/wallpaper/dopeos-wallpaper-dark.png"
fi

# Rice/system files from overlay (owned by dopeos-rice when repo is used)
THEME_FILES="${DOPEOS_ROOT}/overlay/dopeos-theme/dopeos-theme/files"
[[ -d "${THEME_FILES}" ]] || die "missing theme files at ${THEME_FILES}"

if ! chroot_sh "pacman -Q dopeos-rice >/dev/null 2>&1"; then
	step "rootfs: installing DopeOS rice"
	install -d "${CHROOT}/usr/share/dopeos/rice" "${CHROOT}/usr/share/dopeos/colourways"
	cp -a "${THEME_FILES}/rice/." "${CHROOT}/usr/share/dopeos/rice/"
	cp -a "${THEME_FILES}/colourways/." "${CHROOT}/usr/share/dopeos/colourways/" 2>/dev/null || true
	cp -a "${THEME_FILES}/dotfiles" "${CHROOT}/usr/share/dopeos/dotfiles" 2>/dev/null || true

	# System configs / helpers
	install -d "${CHROOT}/etc/sddm.conf.d" "${CHROOT}/usr/share/sddm/themes/dopeos-lock" "${CHROOT}/usr/bin" "${CHROOT}/usr/share/wayland-sessions" "${CHROOT}/usr/share/applications" "${CHROOT}/etc/profile.d" "${CHROOT}/etc/xdg/autostart"
	install -m 0644 "${THEME_FILES}/system/sddm-dopeos.conf" "${CHROOT}/etc/sddm.conf.d/10-dopeos.conf"
	install -m 0644 "${THEME_FILES}/system/sddm-dopeos-lock.conf" "${CHROOT}/etc/sddm.conf.d/30-dopeos-lock.conf"
	cp -a "${THEME_FILES}/sddm/dopeos-lock/." "${CHROOT}/usr/share/sddm/themes/dopeos-lock/"

	# Helper scripts/binaries
	for f in dopeos-rice dopeos-session dopeos-portals dopeos-autostart dopeos-dotfiles dopeos-wallpaper dopeos-accent dopeos-shot dopeos-gaming dopeos-shell dopeos-fastfetch dopeos-update dopeos-settings dopeos-menu dopeos-actions dopeos-bar-switch dopeos-bar-settings dopeos-cheatsheet dopeos-chafa-logo dopeos-music dopeos-mpris dopeos-workspace-scroll dopeos-refresh dopeos-discord-theme dopeos-spotify-transparency dopeos-stats dopeos-update-indicator; do
		if [[ -f "${THEME_FILES}/system/${f}" ]]; then
			install -m 0755 "${THEME_FILES}/system/${f}" "${CHROOT}/usr/bin/${f}"
		fi
	done

	# Session entries
	install -d "${CHROOT}/usr/share/wayland-sessions" "${CHROOT}/usr/share/applications"
	install -m 0644 "${THEME_FILES}/system/dopeos.desktop" "${CHROOT}/usr/share/wayland-sessions/dopeos.desktop"
	[[ -f "${THEME_FILES}/system/dopeos-gamescope.desktop" ]] && install -m 0644 "${THEME_FILES}/system/dopeos-gamescope.desktop" "${CHROOT}/usr/share/wayland-sessions/dopeos-gamescope.desktop"
	[[ -f "${THEME_FILES}/system/dopeos-settings.desktop" ]] && install -m 0644 "${THEME_FILES}/system/dopeos-settings.desktop" "${CHROOT}/usr/share/applications/dopeos-settings.desktop"

	# Profile/env/autostart
	install -m 0644 "${THEME_FILES}/system/profile.d-dopeos.sh" "${CHROOT}/etc/profile.d/dopeos.sh"
	[[ -f "${THEME_FILES}/system/dopeos-rice-autostart.desktop" ]] && install -m 0644 "${THEME_FILES}/system/dopeos-rice-autostart.desktop" "${CHROOT}/etc/xdg/autostart/dopeos-rice.desktop"
	[[ -f "${THEME_FILES}/system/dopeos-plasma-setup.desktop" ]] && install -m 0644 "${THEME_FILES}/system/dopeos-plasma-setup.desktop" "${CHROOT}/etc/xdg/autostart/dopeos-plasma-setup.desktop"

	# xdg-desktop-portal config (Hyprland preferred)
	install -d "${CHROOT}/etc/xdg-desktop-portal"
	cat > "${CHROOT}/etc/xdg-desktop-portal/portals.conf" <<'EOF'
[preferred]
default=hyprland;gtk
EOF
fi

# SDDM live autologin (removed by installer shellprocess)
install -d "${CHROOT}/etc/sddm.conf.d"
cat > "${CHROOT}/etc/sddm.conf.d/20-dopeos-session.conf" <<'EOF'
[Autologin]
User=live
Session=dopeos

[General]
DisplayServer=wayland
EOF

# Live user
step "rootfs: creating live user"
chroot_sh "id -u live >/dev/null 2>&1 || useradd -m -G wheel,video,audio,input,storage,network -s /bin/bash live"
chroot_sh "echo 'live:live' | chpasswd"
chroot_sh "mkdir -p /etc/sudoers.d && echo '%wheel ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/99-dopeos-wheel && chmod 440 /etc/sudoers.d/99-dopeos-wheel"

# Apply rice for live user and skel
step "rootfs: applying DopeOS rice defaults"
chroot_sh "mkdir -p /etc/skel"
chroot_sh "HOME=/etc/skel /usr/bin/dopeos-rice --user --force >/dev/null 2>&1 || true"
chroot_sh "cp -a /etc/skel/. /home/live/ && chown -R live:live /home/live" || true

# Make sure wallpaper exists in expected path
if [[ ! -f "${CHROOT}/usr/share/dopeos/wallpaper/dopeos-wallpaper.png" && -f "${CHROOT}/usr/share/dopeos/rice/wallpapers/dopeos-wallpaper.png" ]]; then
	install -d "${CHROOT}/usr/share/dopeos/wallpaper"
	cp -f "${CHROOT}/usr/share/dopeos/rice/wallpapers/dopeos-wallpaper.png" "${CHROOT}/usr/share/dopeos/wallpaper/dopeos-wallpaper.png"
fi

# Remove stale legacy names from reused image layers (only in generated/runtime areas)
find "${CHROOT}/etc/sddm.conf.d" -maxdepth 1 -type f \( -name '*divinityos*.conf' -o -name '*sanus*.conf' -o -name '*webos*.conf' \) -delete 2>/dev/null || true
rm -rf "${CHROOT}/usr/share/sddm/themes/divinityos-lock" "${CHROOT}/usr/share/sddm/themes/webos-lock" 2>/dev/null || true

# Enable display manager and required services
step "rootfs: enabling services"
for svc in dbus elogind NetworkManager sddm bluetoothd cronie; do
	chroot_sh "rc-update add ${svc} default >/dev/null 2>&1 || true"
done

# Calamares config (owned by dopeos-calamares when repo is used)
if ! chroot_sh "pacman -Q dopeos-calamares >/dev/null 2>&1"; then
	step "rootfs: installing Calamares config"
	install -d "${CHROOT}/etc/calamares" "${CHROOT}/etc/calamares/branding/dopeos" "${CHROOT}/etc/calamares/modules"
	cp -a "${DOPEOS_ROOT}/config/calamares/." "${CHROOT}/etc/calamares/"

	# Put branding assets where Calamares expects
	[[ -f "${DOPEOS_ROOT}/branding/dopeos-logo.png" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/dopeos-logo.png" "${CHROOT}/etc/calamares/branding/dopeos/logo.png"
	[[ -f "${DOPEOS_ROOT}/branding/wallpaper.png" ]] && install -m 0644 "${DOPEOS_ROOT}/branding/wallpaper.png" "${CHROOT}/etc/calamares/branding/dopeos/wallpaper.png"
fi

# Ensure Calamares desktop entry exists (live only)
install -d "${CHROOT}/home/live/Desktop"
cat > "${CHROOT}/home/live/Desktop/install-dopeos.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Install DopeOS
Comment=Install DopeOS to disk
Exec=pkexec calamares
Icon=system-software-install
Terminal=false
Categories=System;
EOF
chmod +x "${CHROOT}/home/live/Desktop/install-dopeos.desktop"
chroot_sh "chown -R live:live /home/live/Desktop" || true

# Safety: ensure no legacy session is offered
rm -f "${CHROOT}/usr/share/wayland-sessions/hyprland.desktop" "${CHROOT}/usr/share/wayland-sessions/plasma.desktop" 2>/dev/null || true

# Installed systems point at the public DopeOS repo, not the local build path.
if (( USE_LOCAL_DOPEOS_REPO )); then
	sed -i "s|^Server = file:///opt/dopeos-repo\$|Server = ${DOPEOS_REPO_URL}|" "${CHROOT}/etc/pacman.conf"
	rm -rf "${CHROOT}/opt/dopeos-repo"
fi

# Clean package cache a bit (keep image lighter)
chroot_sh "/usr/local/bin/pacman-safe -Scc --noconfirm >/dev/null 2>&1 || true"
rm -rf "${CHROOT}/var/cache/pacman/pkg"/* 2>/dev/null || true

ok "rootfs configured"
