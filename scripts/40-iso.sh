#!/usr/bin/env bash
# Stage: iso — build bootable DopeOS ISO (UEFI + BIOS) from rootfs.
set -Eeuo pipefail
DOPEOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/common.sh
source "${DOPEOS_ROOT}/scripts/lib/common.sh"

require_root
require_artix_host
trap_umount

step "iso: building DopeOS ISO"
[[ -d "${CHROOT}/etc" ]] || die "chroot missing; run ./build.sh bootstrap/rootfs first"

require_cmd mksquashfs xorriso grub-mkrescue grub-mkstandalone

WORK="${BUILD_DIR}/iso"
ISO_DIR="${ISO_STAGING}"
rm -rf "${WORK}" "${ISO_DIR}"
mkdir -p "${WORK}" "${ISO_DIR}/boot/grub" "${ISO_DIR}/dopeos/${DOPEOS_ARCH}"

# Ensure kernel/initramfs exist in chroot
KVER="$(chroot_sh "ls -1 /lib/modules 2>/dev/null | sort -V | tail -n1" | tr -d '\r')"
[[ -n "${KVER}" ]] || die "no kernel modules found in chroot (/lib/modules empty)"
info "kernel: ${KVER}"

# Build initramfs for live boot (mkinitcpio)
step "iso: generating initramfs"
mount_chroot
cp -fL /etc/resolv.conf "${CHROOT}/etc/resolv.conf" 2>/dev/null || true

# Pacman sandbox can fail in containers.
if [[ -f "${CHROOT}/etc/pacman.conf" ]]; then
  sed -i 's/^#\?DownloadUser.*/#DownloadUser = alpm/' "${CHROOT}/etc/pacman.conf" || true
  sed -i 's/^CheckSpace/#CheckSpace/' "${CHROOT}/etc/pacman.conf" || true
fi
mkdir -p "${CHROOT}/var/cache/pacman/pkg"
if [[ -x "${CHROOT}/usr/local/bin/pacman-safe" ]]; then
  true
else
  install -d "${CHROOT}/usr/local/bin"
  cat > "${CHROOT}/usr/local/bin/pacman-safe" <<'SH'
#!/usr/bin/env bash
args=()
if /usr/bin/pacman --help 2>&1 | grep -q -- --disable-sandbox; then args+=(--disable-sandbox); fi
exec /usr/bin/pacman "${args[@]}" "$@"
SH
  chmod +x "${CHROOT}/usr/local/bin/pacman-safe"
fi

# Install mkinitcpio config for live ISO if missing
if [[ ! -f "${CHROOT}/etc/mkinitcpio.conf" ]]; then
	chroot_sh "/usr/local/bin/pacman-safe -S --noconfirm --needed mkinitcpio" >/dev/null
fi
# Ensure mkinitcpio-archiso hooks are installed (provides archiso hook)
chroot_sh "/usr/local/bin/pacman-safe -S --noconfirm --needed mkinitcpio squashfs-tools >/dev/null 2>&1 || true"
chroot_sh "/usr/local/bin/pacman-safe -S --noconfirm --needed mkinitcpio-archiso >/dev/null 2>&1 || true" || warn "mkinitcpio-archiso not available; live boot may fail"

# Ensure hooks are sane for live squashfs boot (archiso hook required)
if grep -q '^HOOKS=' "${CHROOT}/etc/mkinitcpio.conf"; then
	sed -i 's/^HOOKS=.*/HOOKS=(base udev modconf kms block filesystems keyboard archiso archiso_loop_mnt)/' "${CHROOT}/etc/mkinitcpio.conf"
fi
if grep -q '^COMPRESSION=' "${CHROOT}/etc/mkinitcpio.conf"; then
	sed -i 's/^COMPRESSION=.*/COMPRESSION="zstd"/' "${CHROOT}/etc/mkinitcpio.conf"
fi

# Ensure archiso hooks exist
chroot_sh "test -f /usr/lib/initcpio/hooks/archiso && test -f /usr/lib/initcpio/install/archiso" || die "mkinitcpio-archiso hooks missing in chroot"

# Build initramfs image (fatal on error)
chroot_sh "mkinitcpio -k ${KVER} -g /boot/initramfs-linux.img"

# Locate kernel + initramfs
VMLINUZ=""
INITRAMFS=""
for cand in \
	"${CHROOT}/boot/vmlinuz-${DOPEOS_KERNEL_PKG}" \
	"${CHROOT}/boot/vmlinuz-linux-zen" \
	"${CHROOT}/boot/vmlinuz-linux" \
	"${CHROOT}/boot/vmlinuz-${KVER}"; do
	[[ -f "$cand" ]] && VMLINUZ="$cand" && break
done
for cand in \
	"${CHROOT}/boot/initramfs-${DOPEOS_KERNEL_PKG}.img" \
	"${CHROOT}/boot/initramfs-linux-zen.img" \
	"${CHROOT}/boot/initramfs-linux.img" \
	"${CHROOT}/boot/initramfs-${KVER}.img"; do
	[[ -f "$cand" ]] && INITRAMFS="$cand" && break
done
# Fallback: first vmlinuz/initramfs in /boot
if [[ -z "$VMLINUZ" ]]; then
	VMLINUZ="$(ls -1 "${CHROOT}"/boot/vmlinuz-* 2>/dev/null | head -n1 || true)"
fi
if [[ -z "$INITRAMFS" ]]; then
	INITRAMFS="$(ls -1 "${CHROOT}"/boot/initramfs-*.img 2>/dev/null | head -n1 || true)"
fi
[[ -n "$VMLINUZ" && -f "$VMLINUZ" ]] || die "could not find kernel image in chroot /boot"
[[ -n "$INITRAMFS" && -f "$INITRAMFS" ]] || die "could not find initramfs in chroot /boot"

cp -f "$VMLINUZ" "${ISO_DIR}/boot/vmlinuz"
cp -f "$INITRAMFS" "${ISO_DIR}/boot/initramfs.img"
# Copy microcode if present
for uc in intel-ucode.img amd-ucode.img; do
	[[ -f "${CHROOT}/boot/${uc}" ]] && cp -f "${CHROOT}/boot/${uc}" "${ISO_DIR}/boot/${uc}"
done

# Unmount chroot bind mounts before squashing (prevents I/O errors and leaking host proc/sys/dev).
umount_chroot || true

# Squashfs root image
step "iso: creating squashfs (this can take a while)"
mkdir -p "${ISO_DIR}/dopeos/${DOPEOS_ARCH}"
# Exclude boot artifacts and runtime junk
mksquashfs "${CHROOT}" "${ISO_DIR}/dopeos/${DOPEOS_ARCH}/airootfs.sfs" \
	-comp zstd -Xcompression-level 15 \
	-e boot/vmlinuz* boot/initramfs* boot/*.img \
	-e var/cache/pacman/pkg/* \
	-e var/tmp/* \
	-e tmp/* \
	-e run/* \
	-e proc/* \
	-e sys/* \
	-e dev/* \
	-e root/.cache/* \
	-e home/*/.cache/*

# GRUB config for ISO
cat > "${ISO_DIR}/boot/grub/grub.cfg" <<'EOF'
set default=0
set timeout=5
insmod iso9660
insmod part_gpt
insmod part_msdos
insmod fat

menuentry "DopeOS Live (OpenRC)" {
    search --no-floppy --set=root --label DOPEOS
    if [ ! -f /boot/vmlinuz ]; then
        search --no-floppy --set=root --file /dopeos/x86_64/airootfs.sfs
    fi
    linux /boot/vmlinuz archisobasedir=dopeos archisolabel=DOPEOS copytoram=n cow_spacesize=2G loglevel=4 quiet splash
    initrd /boot/initramfs.img
}

menuentry "DopeOS Live (safe graphics / nomodeset)" {
    search --no-floppy --set=root --label DOPEOS
    if [ ! -f /boot/vmlinuz ]; then
        search --no-floppy --set=root --file /dopeos/x86_64/airootfs.sfs
    fi
    linux /boot/vmlinuz archisobasedir=dopeos archisolabel=DOPEOS copytoram=n cow_spacesize=2G nomodeset noapic loglevel=4
    initrd /boot/initramfs.img
}
EOF

# Add microcode to initrd line if available (grub will use first initrd; keep simple by rebuilding combined initrd? no)
# Better: include microcode as first initrd in grub.cfg when present.
if [[ -f "${ISO_DIR}/boot/intel-ucode.img" || -f "${ISO_DIR}/boot/amd-ucode.img" ]]; then
	UC_LINE=""
	[[ -f "${ISO_DIR}/boot/intel-ucode.img" ]] && UC_LINE+=" /boot/intel-ucode.img"
	[[ -f "${ISO_DIR}/boot/amd-ucode.img" ]] && UC_LINE+=" /boot/amd-ucode.img"
	sed -i "s|initrd /boot/initramfs.img|initrd${UC_LINE} /boot/initramfs.img|g" "${ISO_DIR}/boot/grub/grub.cfg"
fi

# Build hybrid BIOS/UEFI ISO
step "iso: creating hybrid ISO"
mkdir -p "${BUILD_DIR}"
ISO_OUT="${BUILD_DIR}/${DOPEOS_ID:-dopeos}-${DOPEOS_VERSION_FULL}-${DOPEOS_ARCH}.iso"

grub-mkrescue -o "${ISO_OUT}" "${ISO_DIR}" -volid "DOPEOS" \
	--modules="part_gpt part_msdos fat iso9660 linux normal search search_label configfile echo all_video gfxterm gfxmenu png jpeg" \
	|| {
		warn "grub-mkrescue failed; trying xorriso fallback"
		xorriso -as mkisofs \
			-iso-level 3 -full-iso9660-filenames \
			-volid DOPEOS \
			-eltorito-boot boot/grub/i386-pc/eltorito.img \
				-no-emul-boot -boot-load-size 4 -boot-info-table \
			-isohybrid-mbr /usr/lib/grub/i386-pc/boot_hybrid.img \
			-eltorito-alt-boot \
				-e EFI/boot/bootx64.efi -no-emul-boot -isohybrid-gpt-basdat \
			-output "${ISO_OUT}" "${ISO_DIR}"
	}

( cd "${BUILD_DIR}" && sha256sum "$(basename -- "${ISO_OUT}")" > "$(basename -- "${ISO_OUT}").sha256" )

ok "ISO created: ${ISO_OUT}"
ls -lh "${ISO_OUT}" "${ISO_OUT}.sha256"
