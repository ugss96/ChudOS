#!/usr/bin/env bash
# Stage: bootstrap — create Artix base system in build/chroot.
set -Eeuo pipefail
DOPEOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/common.sh
source "${DOPEOS_ROOT}/scripts/lib/common.sh"

require_root
require_artix_host
trap_umount

step "bootstrap: Artix ${DOPEOS_INIT} base (${DOPEOS_ARCH})"

PACSTRAP="$(pacstrap_cmd)"
require_cmd "$PACSTRAP" pacman-key
info "using ${PACSTRAP}"

# Clean any partial/broken previous bootstrap
if [[ -d "${CHROOT}" ]] && [[ -n "$(ls -A "${CHROOT}" 2>/dev/null)" ]]; then
	warn "existing chroot found at ${CHROOT}; removing for clean bootstrap"
	umount_chroot 2>/dev/null || true
	# best-effort extra unmounts for stale mounts
	umount -R "${CHROOT}" 2>/dev/null || true
	for m in proc sys dev/pts dev/shm dev tmp; do
		umount -R "${CHROOT}/${m}" 2>/dev/null || umount -l "${CHROOT}/${m}" 2>/dev/null || true
	done
	rm -rf "${CHROOT}"
fi
mkdir -p "${CHROOT}" "${CACHE_DIR}/pacman"
# Make chroot a mountpoint (libalpm/pacman disk-space checks can fail otherwise).
mount --bind "${CHROOT}" "${CHROOT}"
CHROOT_SELF_MOUNT=1

# Ensure keyring on host (best effort)
pacman-key --init 2>/dev/null || true
pacman-key --populate artix 2>/dev/null || true
pacman-key --populate archlinux 2>/dev/null || true

# Base package set
mapfile -t BASE_PKGS < <(grep -vE '^\s*(#|$)' "${DOPEOS_ROOT}/config/packages/base.list")
# Kernel package
BASE_PKGS+=("${DOPEOS_KERNEL_PKG}" "${DOPEOS_KERNEL_PKG}-headers")

step "installing base packages into ${CHROOT}"
"${PACSTRAP}" -c "${CHROOT}" "${BASE_PKGS[@]}"

# Copy DNS for chroot operations
cp -fL /etc/resolv.conf "${CHROOT}/etc/resolv.conf" 2>/dev/null || true

# Pacman sandbox (Landlock/download user) can fail inside containers; disable in chroot.
if [[ -f "${CHROOT}/etc/pacman.conf" ]]; then
	sed -i 's/^#\?DownloadUser.*/#DownloadUser = alpm/' "${CHROOT}/etc/pacman.conf" || true
	sed -i 's/^CheckSpace/#CheckSpace/' "${CHROOT}/etc/pacman.conf" || true
fi
mkdir -p "${CHROOT}/var/cache/pacman/pkg"
chmod 755 "${CHROOT}/var/cache/pacman/pkg" || true
# Install a pacman wrapper that adds --disable-sandbox when supported.
install -d "${CHROOT}/usr/local/bin"
cat > "${CHROOT}/usr/local/bin/pacman-safe" <<'SH'
#!/usr/bin/env bash
args=()
if /usr/bin/pacman --help 2>&1 | grep -q -- --disable-sandbox; then
  args+=(--disable-sandbox)
fi
exec /usr/bin/pacman --noconfirm --needed --ask=4 "${args[@]}" "$@"
SH
chmod +x "${CHROOT}/usr/local/bin/pacman-safe"
# Install a pacman wrapper that adds --disable-sandbox when supported.
install -d "${CHROOT}/usr/local/bin"
cat > "${CHROOT}/usr/local/bin/pacman-safe" <<'SH'
#!/usr/bin/env bash
args=()
if /usr/bin/pacman --help 2>&1 | grep -q -- --disable-sandbox; then
  args+=(--disable-sandbox)
fi
exec /usr/bin/pacman "${args[@]}" "$@"
SH
chmod +x "${CHROOT}/usr/local/bin/pacman-safe"

# Basic locale/time defaults (installer will finalize)
printf 'LANG=en_US.UTF-8\n' > "${CHROOT}/etc/locale.conf"
printf 'dopeos\n' > "${CHROOT}/etc/hostname"
cat > "${CHROOT}/etc/hosts" <<'EOF'
127.0.0.1   localhost
::1         localhost
127.0.1.1   dopeos.localdomain dopeos
EOF

# Ensure locale.gen has en_US.UTF-8
if grep -q '^#en_US.UTF-8 UTF-8' "${CHROOT}/etc/locale.gen" 2>/dev/null; then
	sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' "${CHROOT}/etc/locale.gen"
elif ! grep -q '^en_US.UTF-8 UTF-8' "${CHROOT}/etc/locale.gen" 2>/dev/null; then
	printf 'en_US.UTF-8 UTF-8\n' >> "${CHROOT}/etc/locale.gen"
fi

mount_chroot
chroot_sh "locale-gen || true"

# Make sure pacman is configured sanely in target (color off for logs, ParallelDownloads ok)
if [[ -f "${CHROOT}/etc/pacman.conf" ]]; then
	sed -i 's/^#Color/Color/' "${CHROOT}/etc/pacman.conf" || true
	sed -i 's/^#ParallelDownloads.*/ParallelDownloads = 5/' "${CHROOT}/etc/pacman.conf" || true
fi

# Enable core services (OpenRC names on Artix)
for svc in dbus elogind NetworkManager cronie sshd bluetoothd; do
	chroot_sh "rc-update add ${svc} default >/dev/null 2>&1 || true"
done
# pipewire/wireplumber are user services; no system rc needed.

ok "bootstrap complete: ${CHROOT}"
