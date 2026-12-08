#!/usr/bin/env bash
# Stage 40 — assemble the live ISO: initramfs, squashfs, GRUB hybrid image.
#
# Layout produced:
#   /boot/grub/grub.cfg
#   /boot/vmlinuz-divinityos
#   /boot/initramfs-divinityos.img
#   /live/divinityos.squashfs          <- the live system, also the install source
#   /divinityos/version                <- branding, read by the live session
set -Eeuo pipefail
DIVINITYOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export DIVINITYOS_ROOT
source "${DIVINITYOS_ROOT}/scripts/lib/common.sh"

step "iso: building live medium"
require_root
require_cmd mksquashfs xorriso grub-mkrescue mformat dracut lsinitrd
assert_stage_order iso
trap_umount

KREL="$(cat "${BUILD_DIR}/.kernel-release" 2>/dev/null || ls "${ROOTFS_DIR}/lib/modules" | sort -V | tail -n1)"
[[ -n "${KREL}" ]] || die "kernel release unknown"

rm -rf "${ISO_STAGING}"
install -d "${ISO_STAGING}/boot/grub" \
           "${ISO_STAGING}/live" \
           "${ISO_STAGING}/divinityos"

# ------------------------------------------------------------ kernel ---------
info "copying kernel ${KREL}"
cp -f "${ROOTFS_DIR}/boot/vmlinuz-${KREL}" "${ISO_STAGING}/boot/vmlinuz-divinityos"

# ---------------------------------------------------------- initramfs --------
# Build inside the chroot so dracut sees the real module tree.
step "iso: building live initramfs (dracut, dmsquash-live)"
mount_chroot
mkdir -p "${CHROOT}/etc/dracut.conf.d"
DRACUT_CONFDIR="$(mktemp -d "${BUILD_DIR}/dracut-conf.XXXXXX")"
cat > "${DRACUT_CONFDIR}/divinityos-live.conf" <<EOF
add_dracutmodules+=" dmsquash-live pollcdrom "
omit_dracutmodules+=" network-legacy "
# Do not force proprietary NVIDIA into the live initramfs: it can black-screen
# before the live menu on hybrid/firmware-sensitive systems. The modules remain
# on the live filesystem for installation/use; nouveau/simpledrm handle boot.
force_drivers+=" overlay squashfs loop isofs sr_mod sd_mod ahci nvme usb-storage xhci_pci virtio_blk virtio_pci "
compress="zstd"
hostonly="no"
use_fstab="no"
early_microcode="yes"
EOF
# Build with host dracut using the chroot kernel modules. Building inside the
# chroot produced a truncated initramfs missing dmsquash-live hooks. Include
# the chroot's firmware too: nvidia-drivers installs its GSP blobs there, and
# the host's /lib/firmware does not have them.
dracut --confdir "${DRACUT_CONFDIR}" --force --no-hostonly --kver "${KREL}" \
	--kmoddir "${CHROOT}/lib/modules/${KREL}" \
	--fwdir "${CHROOT}/lib/firmware:/lib/firmware" \
	"${CHROOT}/boot/initramfs-divinityos.img" \
	|| die "dracut failed"
rm -rf "${DRACUT_CONFDIR}"
if [[ -f "${CHROOT}/boot/initramfs-divinityos.img" ]]; then
	cp -f "${CHROOT}/boot/initramfs-divinityos.img" "${ISO_STAGING}/boot/initramfs-divinityos.img"
elif [[ -f "${ROOTFS_DIR}/boot/initramfs-divinityos.img" ]]; then
	cp -f "${ROOTFS_DIR}/boot/initramfs-divinityos.img" "${ISO_STAGING}/boot/initramfs-divinityos.img"
else
	die "initramfs not found in chroot or rootfs"
fi
if command -v lsinitrd >/dev/null 2>&1; then
	if lsinitrd "${ISO_STAGING}/boot/initramfs-divinityos.img" 2>/dev/null | grep -F 'dmsquash-live-root' >/dev/null; then
		ok "initramfs contains dmsquash-live"
	else
		die "initramfs is missing dmsquash-live (live ISO would not boot)"
	fi
fi

# microcode blobs, if present
for f in intel-uc.img amd-uc.img; do
	[[ -f "${ROOTFS_DIR}/boot/${f}" ]] && cp -f "${ROOTFS_DIR}/boot/${f}" "${ISO_STAGING}/boot/${f}"
done

# ----------------------------------------------------------- squashfs --------
step "iso: compressing live filesystem"
if [[ -n "${DIVINITYOS_REUSE_SQUASHFS:-}" && -f "${DIVINITYOS_REUSE_SQUASHFS}" ]]; then
	info "reusing existing squashfs: ${DIVINITYOS_REUSE_SQUASHFS}"
	cp -f "${DIVINITYOS_REUSE_SQUASHFS}" "${ISO_STAGING}/live/divinityos.squashfs"
else
	# The live overlay: strip anything the live session must generate itself.
	LIVE_ROOT="${BUILD_DIR}/live-root"
	rm -rf "${LIVE_ROOT}"
	cp -a "${ROOTFS_DIR}" "${LIVE_ROOT}"
	rm -rf "${LIVE_ROOT}/etc/machine-id" "${LIVE_ROOT}/var/lib/systemd" 2>/dev/null || true
	: > "${LIVE_ROOT}/etc/machine-id"
	rm -f "${LIVE_ROOT}/etc/ssh/ssh_host_"* 2>/dev/null || true
	# live-specific files (exclude boot/grub template; ISO staging gets the rendered grub.cfg)
	cp -a "${DIVINITYOS_ROOT}/livecd/etc/." "${LIVE_ROOT}/etc/" 2>/dev/null || true
	cp -a "${DIVINITYOS_ROOT}/livecd/usr/." "${LIVE_ROOT}/usr/" 2>/dev/null || true
	chmod +x "${LIVE_ROOT}/usr/local/bin/divinityos-live-session" 2>/dev/null || true

	# The system reference must exist on every medium, even if the theme
	# package was skipped or its merge failed. Keep it in sync with the repo
	# copy rather than trusting whatever the last emerge left behind.
	install -Dm0644 \
		"${DIVINITYOS_ROOT}/overlay/divinityos-theme/divinityos-theme/files/DIVINITYOS-INFO.txt" \
		"${LIVE_ROOT}/usr/share/divinityos/DIVINITYOS-INFO.txt"

	# The live tree is the install source: the installer rsyncs it with
	# --numeric-ids, so every owner here is copied to the target verbatim.
	# Normalize only files the build host wrote as its own user; system
	# accounts (mail, sddm, polkitd, portage, messagebus) keep their owners,
	# and no chown touches a root-owned file, so setuid/setgid bits survive.
	chown 0:0 "${LIVE_ROOT}" 2>/dev/null || true
	# The build runs as root inside Docker, but the bind-mounted source tree
	# belongs to the invoking user; use that uid, not `id -u`.
	BUILD_UID="$(stat -c %u "${DIVINITYOS_ROOT}" 2>/dev/null || id -u)"
	if [[ ${BUILD_UID} -ne 0 ]]; then
		find "${LIVE_ROOT}" -xdev -uid "${BUILD_UID}" -exec chown 0:0 {} + 2>/dev/null || true
	fi

	# dbus-daemon-launch-helper must be setuid root and group messagebus.
	# A mass chown used to strip this to 0110 root:root, which made polkitd
	# impossible to D-Bus activate (no authentication agent on the desktop).
	DBUS_HELPER="${LIVE_ROOT}/usr/libexec/dbus-daemon-launch-helper"
	if [[ -e ${DBUS_HELPER} ]]; then
		chown 0:messagebus "${DBUS_HELPER}" 2>/dev/null || chown 0:101 "${DBUS_HELPER}" 2>/dev/null || true
		chmod 4754 "${DBUS_HELPER}"
	fi
	[[ "$(stat -c %u "${LIVE_ROOT}")" == 0 ]] || die "live root is not owned by root"
	[[ "$(stat -c %u "${LIVE_ROOT}/usr")" == 0 ]] || die "live /usr is not owned by root"
	[[ "$(stat -c %u "${LIVE_ROOT}/etc")" == 0 ]] || die "live /etc is not owned by root"
	if [[ -e ${DBUS_HELPER} ]]; then
		[[ "$(stat -c '%a %u' "${DBUS_HELPER}")" == "4754 0" ]] \
			|| die "dbus-daemon-launch-helper has wrong permissions: $(stat -c '%a %u:%g' "${DBUS_HELPER}")"
	fi

	# --- strip regenerable leftovers from the live tree --------------------------
	# Python bytecode is recreated on first use; dropping it keeps the squashfs
	# smaller without changing behaviour.
	find "${LIVE_ROOT}" -xdev -type d -name __pycache__ -prune \
		-exec rm -rf {} + 2>/dev/null || true
	find "${LIVE_ROOT}" -xdev -type f -name '*.pyc' -delete 2>/dev/null || true
	# The cava visualizer was removed in r51. A reused chroot can still carry
	# its helper or config, so make sure none of it reaches a fresh install.
	rm -f "${LIVE_ROOT}/usr/bin/divinityos-visualizer" \
		"${LIVE_ROOT}"/home/*/.local/bin/divinityos-visualizer 2>/dev/null || true
	rm -rf "${LIVE_ROOT}/etc/cava" "${LIVE_ROOT}/home/"*/.config/cava \
		"${LIVE_ROOT}/root/.config/cava" 2>/dev/null || true

	# --- live-only autologin -----------------------------------------------------
	# tty1 logs in as root and runs the live session. Two mechanisms, because a
	# stage3 may use either: OpenRC's agetty services (livecd/etc/conf.d) and
	# sysvinit's /etc/inittab. The inittab is patched here, with a backup the
	# installer restores so the target system boots to a normal login.
	if [[ -f "${LIVE_ROOT}/etc/inittab" ]]; then
		cp -a "${LIVE_ROOT}/etc/inittab" "${LIVE_ROOT}/etc/inittab.divinityos-orig"
		# Autologin root on tty1..tty6: the live root password is locked, so a
		# plain login prompt on tty2+ would be a dead end. The installer
		# restores inittab.divinityos-orig on the target, which undoes this.
		sed -i -E '/tty[1-6]/ s|(/sbin/agetty)([[:space:]])|\1 --autologin root\2|' \
			"${LIVE_ROOT}/etc/inittab"
		# Also give the live medium a serial console (headless installs and
		# automated testing). The installer restores inittab.divinityos-orig.
		sed -i -E 's|^#s0:.*|s0:12345:respawn:/sbin/agetty --autologin root -L 115200 ttyS0 vt100|' \
			"${LIVE_ROOT}/etc/inittab"
	elif [[ -f "${LIVE_ROOT}/etc/init.d/agetty.tty1" ]]; then
		# OpenRC-only stage3: enable the agetty service in the default runlevel.
		mkdir -p "${LIVE_ROOT}/etc/runlevels/default"
		ln -sfn /etc/init.d/agetty.tty1 "${LIVE_ROOT}/etc/runlevels/default/agetty.tty1"
	fi

	mksquashfs_root "${LIVE_ROOT}" "${ISO_STAGING}/live/divinityos.squashfs" divinityos
fi

# ------------------------------------------------------------- branding ------
{
	printf 'DIVINITYOS_VERSION=%s\n' "${DIVINITYOS_VERSION_FULL}"
	printf 'DIVINITYOS_CODENAME=%s\n' "${DIVINITYOS_CODENAME}"
	printf 'DIVINITYOS_KERNEL=%s\n' "${KREL}"
	printf 'DIVINITYOS_ARCH=%s\n' "${DIVINITYOS_ARCH}"
	printf 'DIVINITYOS_BUILD=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "${ISO_STAGING}/divinityos/version"
cp -f "${DIVINITYOS_ROOT}/branding/logo.svg" "${ISO_STAGING}/divinityos/logo.svg" 2>/dev/null || true

# -------------------------------------------------------------- grub ---------
step "iso: writing the GRUB configuration"
VOLID="DIVINITYOS_${DIVINITYOS_VERSION//./_}"
sed -e "s|@VOLID@|${VOLID}|g" \
    -e "s|@VERSION_FULL@|${DIVINITYOS_VERSION_FULL}|g" \
    "${DIVINITYOS_ROOT}/livecd/boot/grub/grub.cfg" \
    > "${ISO_STAGING}/boot/grub/grub.cfg"

# --------------------------------------------------------------- iso ---------
# grub-mkrescue builds the BIOS El Torito image and the EFI system image for
# us; hand-rolling them with xorriso means keeping two sets of GRUB modules in
# sync, which is a bug factory. Extra xorriso arguments go after `--`.
step "iso: building the hybrid image (grub-mkrescue)"
# divinityos.squashfs can exceed 4 GiB; ISO 9660 level 3 removes the per-file limit.
grub-mkrescue \
	--output="${ISO_OUT}" \
	--product-name="DivinityOS" \
	--product-version="${DIVINITYOS_VERSION_FULL}" \
	--iso-level 3 \
	"${ISO_STAGING}" \
	-- -volid "${VOLID}" \
	|| die "grub-mkrescue failed"

# ------------------------------------------------------------ checksums ------
( cd "$(dirname -- "${ISO_OUT}")" && sha256sum "$(basename -- "${ISO_OUT}")" > "$(basename -- "${ISO_OUT}").sha256" )

ok "ISO built: ${ISO_OUT} ($(du -h "${ISO_OUT}" | cut -f1))"
ok "checksum:  ${ISO_OUT}.sha256"
info "flash with:  sudo dd if=${ISO_OUT} of=/dev/sdX bs=4M status=progress oflag=sync"
info "or boot in QEMU:"
info "  qemu-system-x86_64 -m 4096 -enable-kvm -cdrom ${ISO_OUT} -boot d"
