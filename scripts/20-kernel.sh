#!/usr/bin/env bash
# Stage 20 — build the GothAngelsOS kernel (sys-kernel/gothangelsos-kernel) inside the
# chroot and install it under /boot.
set -Eeuo pipefail
GOTHANGELOSOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export GOTHANGELOSOS_ROOT
source "${GOTHANGELOSOS_ROOT}/scripts/lib/common.sh"

step "kernel: sys-kernel/gothangelsos-kernel (${GOTHANGELOSOS_KERNEL_SERIES}-gothangelsos)"
require_root
assert_stage_order kernel
trap_umount

mount_chroot

# Make sure the overlay inside the chroot is current.
rm -rf "${CHROOT}/usr/local/portage/gothangelsos"
cp -a "${GOTHANGELOSOS_ROOT}/overlay" "${CHROOT}/usr/local/portage/gothangelsos"
# Patches resolved by the fetch stage.
install -d "${CHROOT}/var/cache/gothangelsos/patches"
cp -a "${CACHE_DIR}/kernel-patches/." "${CHROOT}/var/cache/gothangelsos/patches/" 2>/dev/null || true

# egencache so the new ebuild is visible immediately.
chroot_sh "egencache --repo=gothangelsos --update --jobs=${GOTHANGELOSOS_JOBS} >/dev/null 2>&1 || true"

# The committed Manifests pin the base tarball and stable patch digests.
# Regenerate the kernel Manifests here so a reused chroot sees the current
# ebuild; this also downloads linux-6.12.tar.xz and patch-6.12.119.xz into
# DISTDIR, which the emerge below would have done anyway.
step "kernel: refreshing overlay manifests"
chroot_sh 'for p in sys-kernel/gothangelsos-kernel-sources sys-kernel/gothangelsos-kernel; do
	e=$(ls /usr/local/portage/gothangelsos/$p/*.ebuild 2>/dev/null | head -n1)
	[[ -n "$e" ]] && ebuild "$e" manifest >/dev/null 2>&1 || true
done' || warn "manifest refresh reported problems"

# A reused chroot still carries pre-rename legacy kernel packages. They
# own /usr/src/linux-6.12 and /boot/vmlinuz-* with the OLD config, so the new
# gothangelsos-kernel collides on install. Remove them before emerging the replacement
# (the earlier build skipped this because it never rebuilt the kernel).
# Legacy pre-rebrand kernel cleanup removed after GothAngelsOS rename.

step "kernel: emerging sources + kernel"
# The GothAngelsOS fragment can change without an ebuild revision, so Portage would
# otherwise keep the old kernel (and its old config). The ebuild stamps the
# fragment hash in /boot; rebuild when that stamp is missing or stale. Old
# images have no stamp at all, so they are rebuilt once.
FRAGMENT="${GOTHANGELOSOS_ROOT}/overlay/sys-kernel/gothangelsos-kernel/files/gothangelsos-fragment.config"
FRAGMENT_SHA="$(sha256sum "${FRAGMENT}" | awk '{print $1}')"
INSTALLED_SHA="$(chroot_sh "cat /boot/gothangelsos-fragment.sha256 2>/dev/null || true" | tr -d '\r')"
if [[ "${INSTALLED_SHA}" != "${FRAGMENT_SHA}" ]]; then
	step "kernel: fragment changed, forcing a rebuild"
	chroot_sh "emerge --quiet --unmerge sys-kernel/gothangelsos-kernel >/dev/null 2>&1 || true"
fi
chroot_sh "emerge --quiet-build=y --jobs=${GOTHANGELOSOS_JOBS} \
	sys-kernel/gothangelsos-kernel-sources sys-kernel/gothangelsos-kernel" \
	|| die "kernel emerge failed"

step "kernel: installing to /boot"
chroot_sh "emerge --quiet-build=y sys-kernel/gothangelsos-kernel && \
	eselect kernel list && \
	ln -sfn \$(eselect kernel list | awk '/\\*/{print \$2}') /usr/src/linux 2>/dev/null || true"

KREL="$(chroot_sh "ls /lib/modules | sort -V | tail -n1" | tr -d '\r')"
[[ -n "${KREL}" ]] || die "could not determine installed kernel release"
info "installed kernel: ${KREL}"
chroot_sh "ls -lh /boot/vmlinuz-${KREL} /boot/initramfs-${KREL}.img 2>/dev/null || true"

printf '%s\n' "${KREL}" > "${BUILD_DIR}/.kernel-release"
ok "kernel ${KREL} built"
