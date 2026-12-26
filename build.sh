#!/usr/bin/env bash
# DopeOS top-level build entry point (Artix/OpenRC base).
#
#   ./build.sh all | bootstrap | rootfs | iso | repo
#   ./build.sh clean | distclean | status | help
#
# Environment knobs (all optional):
#   DOPEOS_ARCH=x86_64|aarch64   target architecture            (default x86_64)
#   DOPEOS_JOBS=N                parallelism                    (default nproc)
#   DOPEOS_BUILD_DIR=path        scratch directory              (default ./build)
#   DOPEOS_INIT=openrc           init system                    (default openrc)
#   DOPEOS_KERNEL_PKG=linux-zen  kernel package                 (default linux-zen)
#   DOPEOS_MIRROR=url            Artix mirror
#   DOPEOS_FORCE=1               run on a non-Artix host
#   DOPEOS_DEBUG=1               echo every command
#
set -Eeuo pipefail

DOPEOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export DOPEOS_ROOT
# shellcheck source=scripts/lib/common.sh
source "${DOPEOS_ROOT}/scripts/lib/common.sh"

usage() {
	awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"
	cat <<-'EOF'

	Stages:
	  bootstrap  basestrap/pacstrap base system into build/chroot
	  rootfs     install DopeOS packages, branding, services, Calamares
	  iso        build squashfs + initramfs + hybrid GRUB ISO
	  repo       build/sign/publish the DopeOS package repository
	  all        bootstrap -> rootfs -> iso
	EOF
}

cmd_all() {
	cmd_bootstrap
	cmd_rootfs
	cmd_iso
	step "DopeOS ${DOPEOS_VERSION_FULL} built"
	step "  ISO: ${ISO_OUT}"
	step "  sha256: $(cut -d' ' -f1 "${ISO_OUT}.sha256" 2>/dev/null || echo n/a)"
}

cmd_bootstrap()  { bash "${DOPEOS_ROOT}/scripts/10-bootstrap.sh"; }
cmd_rootfs()     { bash "${DOPEOS_ROOT}/scripts/30-rootfs.sh"; }
cmd_iso()        { bash "${DOPEOS_ROOT}/scripts/40-iso.sh"; }
cmd_repo()       { bash "${DOPEOS_ROOT}/dopeos-repo/build-repo.sh"; }

cmd_clean() {
	step "removing ${DOPEOS_BUILD_DIR}/{rootfs,iso,iso-staging}"
	rm -rf -- "${DOPEOS_BUILD_DIR}/rootfs" "${DOPEOS_BUILD_DIR}/iso" \
	          "${DOPEOS_BUILD_DIR}/iso-staging" "${DOPEOS_BUILD_DIR}/cache"
	ok "cleaned (chroot and downloads kept; use distclean to remove those too)"
}

cmd_distclean() {
	cmd_clean
	step "removing ${DOPEOS_BUILD_DIR} entirely"
	umount_chroot 2>/dev/null || true
	rm -rf -- "${DOPEOS_BUILD_DIR}"
	ok "distcleaned"
}

cmd_status() {
	require_root
	load_branding
	printf '%s\n' "DopeOS ${DOPEOS_VERSION_FULL} (${DOPEOS_CODENAME})"
	printf '  root        : %s\n' "${DOPEOS_ROOT}"
	printf '  build dir   : %s\n' "${DOPEOS_BUILD_DIR}"
	printf '  arch        : %s\n' "${DOPEOS_ARCH}"
	printf '  init        : %s\n' "${DOPEOS_INIT}"
	printf '  kernel      : %s\n' "${DOPEOS_KERNEL_PKG}"
	printf '  chroot      : %s\n' "$([ -d "${CHROOT}/etc" ] && echo present || echo absent)"
	printf '  rootfs      : %s\n' "$([ -d "${BUILD_DIR}/rootfs" ] && du -sh "${BUILD_DIR}/rootfs" | cut -f1 || echo absent)"
	printf '  iso         : %s\n' "$([ -f "${ISO_OUT}" ] && du -h "${ISO_OUT}" | cut -f1 || echo absent)"
	check_host_tools
}

main() {
	[[ $# -ge 1 ]] || { usage; exit 1; }
	case "$1" in
		all)       cmd_all ;;
		bootstrap) cmd_bootstrap ;;
		rootfs)    cmd_rootfs ;;
		iso)       cmd_iso ;;
		repo)      cmd_repo ;;
		clean)     cmd_clean ;;
		distclean) cmd_distclean ;;
		status)    cmd_status ;;
		help|-h|--help) usage ;;
		*) die "unknown stage: $1 (try: ./build.sh help)" ;;
	esac
}
main "$@"
