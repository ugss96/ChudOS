#!/usr/bin/env bash
# Stage 30 — emerge the ChudOS meta sets, install the installer + branding,
# and export the finished rootfs that the ISO and the installer both use.
set -Eeuo pipefail
CHUDOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export CHUDOS_ROOT
source "${CHUDOS_ROOT}/scripts/lib/common.sh"

step "rootfs: emerging ChudOS system"
require_root
assert_stage_order rootfs
trap_umount
mount_chroot

# Legacy cleanup for pre-rebrand package names in reused chroots.
# Old names are intentionally not spelled here; the shipped identity is ChudOS.

# Refresh the overlay + sets inside the chroot.
rm -rf "${CHROOT}/usr/local/portage/chudos"
cp -a "${CHUDOS_ROOT}/overlay" "${CHROOT}/usr/local/portage/chudos"
install -d "${CHROOT}/etc/portage/sets"
for s in "${CHUDOS_ROOT}"/config/sets/*; do
	[[ -e "$s" ]] || continue
	install -m 0644 "$s" "${CHROOT}/etc/portage/sets/$(basename -- "$s")"
done

# Refresh the Portage configuration too. Bootstrap only copies these once, so
# a reused chroot keeps stale make.conf/package.use/repos.conf files and can
# silently mask packages or ship obsolete CPU_FLAGS_X86 (e.g. AVX-512 flags
# that crash NumPy on CPUs without AVX-512).
install -m 0644 "${CHUDOS_ROOT}/config/make.conf" "${CHROOT}/etc/portage/make.conf"
install -d "${CHROOT}/etc/portage/binrepos.conf"
install -m 0644 "${CHUDOS_ROOT}/config/binrepos.conf/gentoo.conf" \
	"${CHROOT}/etc/portage/binrepos.conf/gentoo.conf"
install -d "${CHROOT}/etc/portage/repos.conf"
rm -f "${CHROOT}"/etc/portage/repos.conf/*.conf 2>/dev/null || true
cp -a "${CHUDOS_ROOT}"/config/repos.conf/*.conf "${CHROOT}/etc/portage/repos.conf/"
for d in package.use package.license package.accept_keywords package.mask package.env env; do
	[[ -d "${CHUDOS_ROOT}/config/${d}" ]] || continue
	install -d "${CHROOT}/etc/portage/${d}"
	rm -f "${CHROOT}/etc/portage/${d}"/* 2>/dev/null || true
	cp -a "${CHUDOS_ROOT}/config/${d}/." "${CHROOT}/etc/portage/${d}/"
done
# Rebuild packages whose compiled code follows CPU_FLAGS_X86. A reused chroot
# keeps binaries built with the old AVX-512 flags even after make.conf is
# corrected; NumPy in particular then SIGILLs waypaper on AVX2-only CPUs.
chroot_sh "emerge --quiet-build=y --changed-use --oneshot \
	dev-python/numpy dev-cpp/eigen dev-libs/libgcrypt \
	media-libs/libde265 media-libs/svt-av1 sys-libs/zlib-ng" \
	|| warn "CPU_FLAGS-sensitive rebuild had failures (review before release)"

# The theme ebuild changed with the 1.01 rebuild (-r1 adds the new helpers).
# SRC_URI is empty, so there is no Manifest to regenerate; force a reinstall
# to guarantee the new files land.
chroot_sh "emerge --quiet --unmerge chudos-theme/chudos-theme 2>/dev/null || true"
chroot_sh "egencache --repo=chudos --update --jobs=${CHUDOS_JOBS} >/dev/null 2>&1 || true"

# Browsers moved from the source build to the prebuilt binary. Remove a stale
# source copy from a reused chroot before the set merge so the image does not
# carry (and recompile) both.
chroot_sh "emerge --quiet --unmerge www-client/firefox 2>/dev/null || true"

# --------------------------------------------------- installer sources -------
# Stage the installer tarball and Manifest *before* any emerge that can pull
# app-admin/chudos-installer (@chudos-installer includes it). Otherwise Portage
# validates a distfile left over from a previous build against the freshly
# generated Manifest and aborts on a checksum mismatch.
step "rootfs: staging the installer sources"
# shellcheck source=scripts/lib/mkmanifest.sh
source "${CHUDOS_ROOT}/scripts/lib/mkmanifest.sh"

INST_PV="$(sed -n 's/^version = "\(.*\)"/\1/p' "${CHUDOS_ROOT}/installer/Cargo.toml" | head -n1)"
[[ -n ${INST_PV} ]] || die "could not read the installer version from Cargo.toml"
INST_NAME="chudos-installer-${INST_PV}"
INST_TARBALL="${INST_NAME}.tar.gz"
INST_DISTDIR="${CHROOT}/var/cache/distfiles"
INST_PKGDIR="${CHROOT}/usr/local/portage/chudos/app-admin/chudos-installer"

[[ -d "${CHUDOS_ROOT}/installer/vendor" ]] \
	|| die "installer/vendor is missing — run ./build.sh fetch first"

# DISTDIR must be writable by the portage user.
chroot_sh "install -d -m 0775 -o root -g portage /var/cache/distfiles" \
	|| install -d "${INST_DISTDIR}"

# (Re)build the deterministic tarball and Manifest as a matched pair. Any
# leftover tarball (or Portage's `._checksum_failure_` copy) from an earlier
# run is removed first, so its bytes can never be checked against this run's
# Manifest. Fixed mtimes/owners and sorted entries make rebuilding the same
# sources produce identical bytes; `gzip -n` suppresses gzip's own timestamp.
stage_installer_tarball() {
	rm -f "${INST_DISTDIR}/${INST_TARBALL}" \
	      "${INST_DISTDIR}/${INST_TARBALL}"._checksum_failure_*
	tar -C "${CHUDOS_ROOT}/installer" \
		--sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner \
		--transform "s,^,${INST_NAME}/," \
		--exclude='./target' \
		-I 'gzip -n' -cf "${INST_DISTDIR}/${INST_TARBALL}" \
		Cargo.toml Cargo.lock README.md src .cargo vendor \
		|| die "could not create the installer tarball"
	info "installer tarball: $(du -h "${INST_DISTDIR}/${INST_TARBALL}" | cut -f1)"
	mkmanifest "${INST_PKGDIR}" "${INST_DISTDIR}/${INST_TARBALL}" \
		|| die "could not write the installer Manifest"
}
stage_installer_tarball

# ------------------------------------------------------------- sets ----------
# nvidia-drivers builds kernel modules against /usr/src/linux. The sources
# ebuild deliberately drops .config/Module.symvers, so restore the build tree
# from the /boot artifacts the chudos-kernel ebuild installs.
step "rootfs: preparing the kernel build tree"
KREL="$(cat "${BUILD_DIR}/.kernel-release" 2>/dev/null || true)"
[[ -n ${KREL} ]] || KREL="$(chroot_sh "ls /lib/modules | sort -V | tail -n1" | tr -d '\r')"
[[ -n ${KREL} ]] || die "could not determine kernel release for module builds"
chroot_sh "set -e
KREL='${KREL}'
# Pin to the ChudOS sources. A reused chroot can also hold newer vanilla
# gentoo-sources (e.g. 7.3.4), whose Kconfig syntax this kernel's kconfig
# parser cannot read; version-sorting would pick the wrong tree.
SRC='/usr/src/linux-${CHUDOS_KERNEL_SERIES}'
[[ -d \"\$SRC\" ]] || { echo \"ChudOS kernel sources missing at \$SRC\"; exit 1; }
ln -sfn \"\$SRC\" /usr/src/linux
ln -sfn \"\$SRC\" \"/lib/modules/\$KREL/build\"
cp -f \"/boot/config-\$KREL\" \"\$SRC/.config\"
cp -f /boot/Module.symvers \"\$SRC/Module.symvers\"
cp -a /boot/include/. \"\$SRC/include/\"
cp -a /boot/scripts/. \"\$SRC/scripts/\"
find \"\$SRC/scripts\" -type f -exec sh -c 'head -c2 \"\$1\" 2>/dev/null | grep -q \"#!\" && chmod +x \"\$1\"' _ {} \; 2>/dev/null || true
cd \"\$SRC\" && make olddefconfig >/dev/null && make modules_prepare >/dev/null
" || die "kernel build tree preparation failed"

# Exclude packages known to hit merged-usr internal collisions in this build
# environment (stage3 provides working versions). Keep going to tolerate
# non-critical failures in the large desktop/gaming set.
chroot_sh "emerge --quiet-build=y --jobs=${CHUDOS_JOBS} --load-average=$((CHUDOS_JOBS * 2)) \
	--keep-going --exclude='app-alternatives/awk sys-apps/coreutils sys-apps/shadow sys-apps/systemd-utils' \
	@base @desktop @gaming @chudos-installer" \
	|| warn "ChudOS set emerge had failures (continuing; reviewing critical packages next)"

# `--keep-going` is deliberate (one broken optional package should not abort a
# multi-hour build), but it also means a failed set articulation can produce an
# image with no desktop at all. That is exactly what happened when the set still
# named gui-apps/foot and x11-terms/alacritty: Portage could not resolve the
# set, warned, and the ISO shipped a text console instead of Hyprland. Never
# let a release continue without the core session stack.
step "rootfs: verifying the core desktop stack"
for _bin in \
	/usr/bin/Hyprland \
	/usr/bin/waybar \
	/usr/bin/wofi \
	/usr/bin/sddm \
	/usr/bin/kitty \
	/usr/bin/waypaper \
	/usr/sbin/NetworkManager
do
	chroot_sh "test -x ${_bin}" \
		|| die "core desktop component missing after set merge: ${_bin} (fix the set/atom, do not ship this image)"
done
# chudos-session and its Wayland session entry come from the rice package,
# which is merged later (see "applying the rice"); they are verified there.

# Vesktop is no longer in @desktop. The chroot is reused between builds, so
# unmerge it (and drop it from world) when it came from an older image.
chroot_sh 'pkgs="$(qlist -I 2>/dev/null | grep -E "^net-im/vesktop(-bin)?(-[0-9]|$)" || true)"; if [ -n "$pkgs" ]; then emerge --quiet --unmerge $pkgs >/dev/null 2>&1 || true; fi; sed -i -E "/^net-im\/vesktop(-bin)?$/d" /var/lib/portage/world 2>/dev/null || true' || true

# A reused chroot can still hold Plasma from before it moved into @plasma.
# Strip it from the live rootfs so the image itself has no Plasma session;
# keep systemsettings (used by chudos-settings) and breeze (the cursor theme).
# qlist -I prints "category/package" here (no version), while the find fallback
# prints "=package-version", so the keep-list must match both forms.
chroot_sh 'pkgs="$(qlist -I 2>/dev/null | grep "^kde-plasma/" | grep -Ev "^kde-plasma/(systemsettings|breeze)(-[0-9]|$)" || true)"; if [ -n "$pkgs" ]; then emerge --quiet --unmerge $pkgs >/dev/null 2>&1 || true; fi; rm -f /usr/share/wayland-sessions/plasma.desktop' || true

# The bar must be built with the ChudOS USE flags (mpris/tray/logind). The
# plain set emerge above does not rebuild for USE changes on an existing
# chroot, so force it explicitly.
chroot_sh "emerge --quiet-build=y --changed-use --oneshot gui-apps/waybar" \
	|| warn "waybar rebuild with ChudOS USE flags failed"

# A reused chroot keeps nvidia-drivers built against the old kernel name.
# Rebuild it against the current chudos kernel so the modules land under
# /lib/modules/${KREL}/ and the installer does not have to fall back to
# nouveau. Failure is non-fatal: an AMD/Intel system has no nvidia modules
# anyway, and the installer detects the missing stack.
chroot_sh "if qlist -Iq x11-drivers/nvidia-drivers >/dev/null 2>&1; then
	emerge --quiet-build=y --oneshot x11-drivers/nvidia-drivers
fi" || warn "nvidia-drivers rebuild against ${KREL} failed; image will use nouveau"
chroot_sh "modinfo -k '${KREL}' nvidia >/dev/null 2>&1" \
	|| warn "nvidia.ko is not present for ${KREL} (open-source modesetting will be used)"

# Only the ChudOS session should be offered by SDDM. The upstream
# hyprland.desktop starts a bare Hyprland with no rice, which is exactly the
# "no bar / no portals / no fastfetch" failure mode.
rm -f "${CHROOT}/usr/share/wayland-sessions/hyprland.desktop"
install -d "${CHROOT}/etc/sddm.conf.d"

# --------------------------------------------------------- installer ---------
step "rootfs: building the ChudOS installer"
# The ebuild version does not change between fix rounds, so Portage considers
# the package installed and keeps the stale binary. Unmerge first, then build
# from the freshly staged tarball.
chroot_sh "emerge --quiet --unmerge app-admin/chudos-installer" >/dev/null 2>&1 || true
# If an interrupted earlier run left a mismatched distfile/Manifest pair,
# rebuild the pair and retry rather than failing the whole stage.
installed=0
for attempt in 1 2 3; do
	if chroot_sh "emerge --quiet-build=y app-admin/chudos-installer"; then
		installed=1
		break
	fi
	warn "installer emerge attempt ${attempt} failed; rebuilding the tarball + Manifest"
	stage_installer_tarball
done
[[ ${installed} == 1 ]] || die "installer emerge failed"
chroot_sh "test -x /usr/bin/chudos-installer" || die "installer binary missing"
info "installer: $(chroot_sh 'chudos-installer --version' | tr -d '\r')"

# The large set merge can abort on unrelated desktop USE conflicts, which
# would leave a chrony config with no actual chronyd behind. Install it
# explicitly so the live medium really can discipline the clock.
chroot_sh "emerge --quiet-build=y --noreplace net-misc/chrony" \
	|| die "chrony emerge failed"

# The live medium must also keep time correctly while the wizard is open;
# otherwise `hwclock --systohc` copies a drifted clock onto the new system.
install -d "${CHROOT}/etc/chrony"
cat > "${CHROOT}/etc/chrony/chrony.conf" <<'EOF'
pool pool.ntp.org iburst
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
logdir /var/log/chrony
EOF
chroot_sh "if [ -x /etc/init.d/chronyd ]; then rc-update add chronyd default >/dev/null 2>&1 || true; fi" || true
chroot_sh "command -v chronyd >/dev/null 2>&1 && test -x /etc/init.d/chronyd && test -e /etc/runlevels/default/chronyd" \
	|| die "chronyd is not installed and enabled in the live rootfs"

# ---------------------------------------------------------- branding ---------
step "rootfs: installing branding"
install -d "${CHROOT}/etc" "${CHROOT}/usr/lib/os-release.d" "${CHROOT}/etc/skel"
install -m 0644 "${CHUDOS_ROOT}/branding/os-release" "${CHROOT}/usr/lib/os-release"
ln -sfn ../usr/lib/os-release "${CHROOT}/etc/os-release"
install -m 0644 "${CHUDOS_ROOT}/branding/issue"      "${CHROOT}/etc/issue"
install -m 0644 "${CHUDOS_ROOT}/branding/issue"      "${CHROOT}/etc/issue.logo"
install -m 0644 "${CHUDOS_ROOT}/branding/lsb-release" "${CHROOT}/etc/lsb-release"
install -d "${CHROOT}/usr/share/chudos"

# ----------------------------------------------------- legacy shells ---------
# The build chroot is reused across releases. Older trees installed Noctalia
# (and its niri template) even though 1.0 ships only the mono rice. Remove the
# package and every seed/session file before the rootfs is exported.
step "rootfs: stripping legacy shells"
chroot_sh "emerge --quiet --deselect gui-apps/noctalia >/dev/null 2>&1 || true"
chroot_sh "emerge --quiet --unmerge gui-apps/noctalia >/dev/null 2>&1 || true"
chroot_sh 'rm -rf /usr/share/chudos/noctalia /usr/share/noctalia \
	/etc/skel/.config/noctalia /root/.config/noctalia /home/*/.config/noctalia \
	/usr/share/wayland-sessions/chudos-noctalia.desktop \
	/usr/share/wayland-sessions/chudos-niri.desktop' || true
chroot_sh 'rm -rf /var/log/portage/elog/*noctalia* /var/log/portage/elog/*niri* \
	/var/cache/distfiles/noctalia-* /var/cache/distfiles/niri-*' || true

# ---------------------------------------------------------- theming ----------
step "rootfs: applying the rice (chudos-theme)"
THEME_EBUILD="chudos-theme-1.0-r53.ebuild"
chroot_sh "test -f /usr/local/portage/chudos/chudos-theme/chudos-theme/${THEME_EBUILD}" \
	|| die "${THEME_EBUILD} missing from the copied overlay"
# Same-package-version edits are not picked up by a plain emerge, so remove the
# package first. Without this the ISO keeps the previous rice, session helper
# and fastfetch wrapper.
chroot_sh "emerge --quiet --unmerge chudos-theme/chudos-theme" >/dev/null 2>&1 || true
chroot_sh "emerge --quiet-build=y chudos-theme/chudos-theme" \
	|| die "chudos-theme merge failed (rice/session helpers would be missing)"
# 1.03 shipped hyprland.conf and chudos-colors.conf; 1.0 uses hyprland.lua
# plus chudos-colors.lua. The chroot is reused between builds, so remove the
# dead files from the seeded homes before the config hook applies the rice.
chroot_sh 'rm -f /root/.config/hypr/hyprland.conf /root/.config/hypr/hyprland.lua.chudos-disabled /root/.config/hypr/chudos-colors.conf /etc/skel/.config/hypr/hyprland.conf /etc/skel/.config/hypr/hyprland.lua.chudos-disabled /etc/skel/.config/hypr/chudos-colors.conf' || true
chroot_sh "emerge --config chudos-theme/chudos-theme" \
	|| warn "chudos-theme config hook reported an issue; continuing"
chroot_sh "test -x /usr/bin/chudos-shell" \
	|| die "chudos-shell missing after chudos-theme merge"
chroot_sh "test -f /usr/share/chudos/rice/waybar/config.jsonc" \
	|| die "waybar config missing after chudos-theme merge"
# The Waybar package ships a stale /etc/xdg fallback with a systemctl-based
# power menu. Replace it with the ChudOS rice so the logind-only ⏻ widget is
# consistent even when a user has no ~/.config/waybar of their own.
chroot_sh "install -m 0644 /usr/share/chudos/rice/waybar/config.jsonc /etc/xdg/waybar/config.jsonc" \
	|| die "failed to install ChudOS Waybar fallback config"
chroot_sh "install -m 0644 /usr/share/chudos/rice/waybar/style.css /etc/xdg/waybar/style.css" \
	|| die "failed to install ChudOS Waybar fallback style"
chroot_sh "test -x /usr/bin/chudos-portals" \
	|| die "chudos-portals missing after chudos-theme merge"
chroot_sh "test -x /usr/bin/chudos-autostart" \
	|| die "chudos-autostart missing after chudos-theme merge"
chroot_sh "test -x /usr/bin/chudos-dotfiles" \
	|| die "chudos-dotfiles missing after chudos-theme merge"
chroot_sh "test -d /usr/share/chudos/dotfiles" \
	|| die "dotfiles profiles missing after chudos-theme merge"
chroot_sh "test -f /etc/bash/bashrc.d/00-chudos-fastfetch.bash" \
	|| die "bash fastfetch hook missing after chudos-theme merge"
chroot_sh "test -f /etc/zsh/zshrc" \
	|| die "zsh fastfetch hook missing after chudos-theme merge"
chroot_sh "test -f /etc/fish/conf.d/00-chudos-fastfetch.fish" \
	|| die "fish fastfetch hook missing after chudos-theme merge"
chroot_sh "grep -q 'chudos.txt' /usr/share/chudos/rice/fastfetch/fastfetch.json" \
	|| die "fastfetch config does not reference the ChudOS ASCII logo"
chroot_sh "test -x /usr/bin/chudos-session" \
	|| die "chudos-session missing after chudos-theme merge"
chroot_sh "test -f /usr/share/wayland-sessions/chudos.desktop" \
	|| die "ChudOS Wayland session file missing after chudos-theme merge"
chroot_sh "grep -q 'hyprland.lua' /usr/bin/chudos-session" \
	|| die "chudos-session does not use the Lua Hyprland config"
for helper in chudos-menu chudos-chafa-logo chudos-music chudos-refresh chudos-stats; do
	chroot_sh "test -x /usr/bin/${helper}" \
		|| die "${helper} missing after chudos-theme merge"
done

# -------------------------------------------------------- debranding ---------
step "rootfs: applying ChudOS branding overrides (remove Gentoo identifiers)"
rm -f "${CHROOT}/etc/gentoo-release"
install -d "${CHROOT}/etc/xdg" "${CHROOT}/usr/local/share/applications"
install -m 0644 "${CHUDOS_ROOT}/overlay/chudos-theme/chudos-theme/files/system/xdg/kcm-about-distrorc" \
	"${CHROOT}/etc/xdg/kcm-about-distrorc"
install -m 0644 "${CHUDOS_ROOT}/overlay/chudos-theme/chudos-theme/files/system/locale.conf" \
	"${CHROOT}/etc/locale.conf"
install -m 0644 "${CHUDOS_ROOT}/overlay/chudos-theme/chudos-theme/files/system/desktop-overrides/kdesystemsettings.desktop" \
	"${CHROOT}/usr/local/share/applications/kdesystemsettings.desktop"
install -m 0644 "${CHUDOS_ROOT}/overlay/chudos-theme/chudos-theme/files/system/desktop-overrides/systemsettings.desktop" \
	"${CHROOT}/usr/local/share/applications/systemsettings.desktop"
install -d "${CHROOT}/usr/share/icons/default"
install -m 0644 "${CHUDOS_ROOT}/overlay/chudos-theme/chudos-theme/files/system/icons-default/index.theme" \
	"${CHROOT}/usr/share/icons/default/index.theme"
# Ensure UTF-8 locale is the default in the live/installed environment.
printf 'LANG=C.UTF-8\nLC_CTYPE=C.UTF-8\n' > "${CHROOT}/etc/env.d/02locale"
chroot_sh "env-update" || true

# Patch OpenRC boot branding in its ELF string table. The replacement MUST be
# byte-for-byte the same length: changing the size shifts every following
# offset in the file and made `openrc --help` segfault (which could break a
# real boot). Reinstall first so a previously corrupted binary is restored
# before this runs.
chroot_sh "emerge --oneshot --usepkg=y --quiet-build=y sys-apps/openrc" \
	|| warn "openrc reinstall failed; branding patch may be skipped"
chroot_sh "python3 -c '
from pathlib import Path
path = Path(\"/sbin/openrc\")
if path.exists():
    data = bytearray(path.read_bytes()); count = 0
    for old, new in [
        (b\"Gentoo Linux (%s)\", b\"ChudOS   (%s)\"),
        (b\"Gentoo Linux\", b\"ChudOS  \"),
    ]:
        assert len(old) == len(new), (old, new)
        start = 0
        while True:
            at = data.find(old, start)
            if at == -1:
                break
            data[at:at + len(old)] = new
            count += 1
            start = at + len(new)
    if count:
        path.write_bytes(bytes(data))
        print(\"patched\", path, count)
'" || die "OpenRC branding patch failed"
chroot_sh "/sbin/openrc --help >/dev/null 2>&1" \
	|| die "openrc binary is corrupt after branding patch (refusing to ship a broken init)"

# ------------------------------------------------------- finalize ------------
step "rootfs: finalizing"
chroot_sh "env-update; ldconfig" || true
# Keep NVIDIA modules available for install, but do not let the proprietary
# driver hijack the live boot. nouveau/simpledrm/efifb are the safe default for
# the live medium; the installer applies NVIDIA config on the installed target.
chroot_sh "mkdir -p /etc/modprobe.d; rm -f /etc/modprobe.d/blacklist-nouveau.conf /etc/modprobe.d/nvidia.conf /etc/modprobe.d/zz-chudos-live-nvidia.conf; printf 'options nvidia-drm modeset=0\n' > /etc/modprobe.d/zz-chudos-live-nvidia.conf" || true
# Freeze the world file so rebuilds are reproducible.
install -d "${ROOTFS_DIR}"
rsync -aHAX --delete \
	--exclude='/proc/*' --exclude='/sys/*' --exclude='/dev/*' \
	--exclude='/tmp/*' --exclude='/var/tmp/*' --exclude='/var/cache/*' \
	--exclude='/usr/src/*' \
	--exclude='/lib/modules/*/build' \
	"${CHROOT}/" "${ROOTFS_DIR}/" || die "rootfs export failed"

# rsync protects excluded paths from --delete, so stale build links survive.
# A dangling /lib/modules/*/build confuses module tooling on the target.
rm -f "${ROOTFS_DIR}"/lib/modules/*/build
# dbus-daemon-launch-helper must be setuid root and group messagebus. A
# root:root 0110 helper makes polkitd impossible to D-Bus activate, so no
# authentication agent ever appears on the desktop.
MB_GID="$(awk -F: '$1=="messagebus"{print $3}' "${ROOTFS_DIR}/etc/group" 2>/dev/null || true)"
[[ -n ${MB_GID} ]] || MB_GID=101
for _root in "${CHROOT}" "${ROOTFS_DIR}"; do
	_h="$_root/usr/libexec/dbus-daemon-launch-helper"
	[[ -e ${_h} ]] || continue
	chown 0:"${MB_GID}" "${_h}" 2>/dev/null || true
	chmod 4754 "${_h}"
done
[[ "$(stat -c '%a %u' "${ROOTFS_DIR}/usr/libexec/dbus-daemon-launch-helper" 2>/dev/null || true)" == "4754 0" ]] \
	|| die "dbus-daemon-launch-helper permissions are wrong in the rootfs"
# chudos-theme is not always re-emerged (same version), so make sure the
# boot-glue script is the current one from the tree.
install -m 0755 "${CHUDOS_ROOT}/overlay/chudos-theme/chudos-theme/files/system/local.d-chudos.start" \
	"${ROOTFS_DIR}/etc/local.d/chudos.start"

# Hyprland 0.57 reads Lua configuration (~/.config/hypr/hyprland.lua) and
# ignores hyprland.conf. It seeds that file from this upstream example on
# first run; the example has different keybinds and no ChudOS autostart, so
# remove it and let chudos-rice install the real config.
rm -f "${CHROOT}/usr/share/hypr/hyprland.lua" "${ROOTFS_DIR}/usr/share/hypr/hyprland.lua"

# The ::gentoo tree and the three third-party overlays ship with the image so
# `emerge` works on a fresh install without a network round-trip. The overlays
# are NOT build-time-only: packages from them (waypaper, ananicy-cpp,
# opencode-bin, hyprpolkitagent) are in world, so hiding the repos
# makes `emerge @world` fail with "no available ebuilds" and an invalid world
# file. Keep their repos.conf entries enabled and their .git metadata intact
# so `chudos-update` can sync them later.

ok "rootfs exported to ${ROOTFS_DIR} ($(du -sh "${ROOTFS_DIR}" | cut -f1))"
