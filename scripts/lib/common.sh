#!/usr/bin/env bash
# Shared shell library for the DopeOS build pipeline.
# Sourced by build.sh and by every scripts/NN-*.sh stage.

# ---------------------------------------------------------------- guards -----
[[ -n "${DOPEOS_COMMON_SOURCED:-}" ]] && return 0
DOPEOS_COMMON_SOURCED=1

# ---------------------------------------------------------------- output -----
if [[ -t 1 ]]; then
	C_RESET=$'\033[0m'; C_DIM=$'\033[2m'; C_BOLD=$'\033[1m'
	C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'; C_BLU=$'\033[34m'
	C_CYN=$'\033[36m'
else
	C_RESET=; C_DIM=; C_BOLD=; C_RED=; C_GRN=; C_YEL=; C_BLU=; C_CYN=
fi

_msg()  { printf '%s\n' "$*" >&2; }
step()  { printf '%s==>%s %s%s%s\n' "${C_BLU}${C_BOLD}" "${C_RESET}" "${C_BOLD}" "$*" "${C_RESET}" >&2; }
info()  { printf '%s  ->%s %s\n' "${C_CYN}" "${C_RESET}" "$*" >&2; }
ok()    { printf '%s  ok%s %s\n' "${C_GRN}" "${C_RESET}" "$*" >&2; }
warn()  { printf '%swarn%s %s\n' "${C_YEL}" "${C_RESET}" "$*" >&2; }
die()   { printf '%sfail%s %s\n' "${C_RED}" "${C_RESET}" "$*" >&2; exit 1; }
debug() { [[ -n "${DOPEOS_DEBUG:-}" ]] && printf '%sdebug%s %s\n' "${C_DIM}" "${C_RESET}" "$*" >&2 || true; }

# --------------------------------------------------------------- branding ----
load_branding() {
	# shellcheck source=/dev/null
	source "${DOPEOS_ROOT}/branding/version"
}

# --------------------------------------------------------------- defaults ----
load_branding
: "${DOPEOS_ARCH:=x86_64}"
: "${DOPEOS_INIT:=openrc}"
: "${DOPEOS_JOBS:=$(nproc 2>/dev/null || echo 4)}"
: "${DOPEOS_BUILD_DIR:=${DOPEOS_ROOT}/build}"
: "${DOPEOS_MIRROR:=https://mirror1.artixlinux.org/repos}"
: "${DOPEOS_LOG_LEVEL:=info}"
# Lightweight gaming-tuned kernel package (Artix/Arch). Override if desired.
: "${DOPEOS_KERNEL_PKG:=linux-zen}"

export DOPEOS_ARCH DOPEOS_JOBS DOPEOS_BUILD_DIR DOPEOS_INIT DOPEOS_KERNEL_PKG

BUILD_DIR="${DOPEOS_BUILD_DIR}"
CHROOT="${BUILD_DIR}/chroot"
DL_DIR="${BUILD_DIR}/downloads"
CACHE_DIR="${BUILD_DIR}/cache"
ROOTFS_DIR="${BUILD_DIR}/rootfs"
ISO_STAGING="${BUILD_DIR}/iso-staging"
ISO_OUT="${BUILD_DIR}/${DOPEOS_ID:-dopeos}-${DOPEOS_VERSION_FULL}-${DOPEOS_ARCH}.iso"

case "${DOPEOS_ARCH}" in
	x86_64|amd64) DOPEOS_ARCH="x86_64" ;;
	aarch64|arm64) DOPEOS_ARCH="aarch64" ;;
	*) die "unsupported DOPEOS_ARCH: ${DOPEOS_ARCH} (want x86_64 or aarch64)" ;;
esac

# --------------------------------------------------------------- helpers -----
have() { command -v "$1" >/dev/null 2>&1; }

require_root() {
	[[ ${EUID} -eq 0 ]] || die "this stage needs root (try: sudo ./build.sh ...)"
}

require_artix_host() {
	[[ -f /etc/artix-release || -f /etc/arch-release || -n "${DOPEOS_FORCE:-}" ]] && return 0
	die "DopeOS builds on Artix/Arch. Set DOPEOS_FORCE=1 to override (unsupported)."
}

require_cmd() {
	local c
	for c in "$@"; do have "$c" || die "missing host tool: $c"; done
}

check_host_tools() {
	local missing=()
	local t
	for t in curl tar zstd sha256sum mksquashfs xorriso grub-mkrescue grub-mkstandalone; do have "$t" || missing+=("$t"); done
	if ((${#missing[@]})); then
		warn "missing optional host tools: ${missing[*]}"
	fi
}

pacstrap_cmd() {
	if have basestrap; then echo basestrap
	elif have pacstrap; then echo pacstrap
	else die "missing basestrap/pacstrap (install artools-base or arch-install-scripts)"; fi
}

chroot_cmd_bin() {
	if have artix-chroot; then echo artix-chroot
	elif have arch-chroot; then echo arch-chroot
	else echo chroot; fi
}

# Run a command, echoing it first when debugging.
run() {
	debug "+ $*"
	"$@"
}

# Run a command inside the build chroot. The chroot must be mounted.
chroot_run() {
	[[ -d "${CHROOT}/etc" ]] || die "chroot not bootstrapped (${CHROOT})"
	debug "+ chroot ${CHROOT} $*"
	local cc
	cc="$(chroot_cmd_bin)"
	if [[ "$cc" == "chroot" ]]; then
		env -i \
			HOME=/root \
			TERM="${TERM:-dumb}" \
			PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
			LANG=C.UTF-8 \
			chroot "${CHROOT}" "$@"
	else
		"$cc" "${CHROOT}" "$@"
	fi
}

# chroot_run with a shell snippet.
chroot_sh() {
	chroot_run /bin/bash -c "$*"
}

# ------------------------------------------------------- chroot mounting -----
CHROOT_MOUNTS=()
CHROOT_SELF_MOUNT="${CHROOT_SELF_MOUNT:-0}"

mount_chroot() {
	# pacman/libalpm expects filesystem roots to be mountpoints in some setups.
	if ! mountpoint -q "${CHROOT}"; then
		mkdir -p "${CHROOT}"
		mount --bind "${CHROOT}" "${CHROOT}" 2>/dev/null || true
		if mountpoint -q "${CHROOT}"; then
			CHROOT_SELF_MOUNT=1
		fi
	fi
	local m
	for m in proc sys dev dev/pts; do
		if ! mountpoint -q "${CHROOT}/${m}"; then
			mkdir -p "${CHROOT}/${m}"
			mount --rbind "/${m}" "${CHROOT}/${m}" 2>/dev/null \
				|| mount --bind "/${m}" "${CHROOT}/${m}"
			CHROOT_MOUNTS+=("${CHROOT}/${m}")
		fi
	done
	if [[ -e /dev/shm ]]; then
		mkdir -p "${CHROOT}/dev/shm"
		if ! mountpoint -q "${CHROOT}/dev/shm"; then
			mount --bind /dev/shm "${CHROOT}/dev/shm" 2>/dev/null || true
			mountpoint -q "${CHROOT}/dev/shm" && CHROOT_MOUNTS+=("${CHROOT}/dev/shm")
		fi
	fi
	# keep the build chroot's DNS working
	if [[ -f /etc/resolv.conf ]]; then
		mkdir -p "${CHROOT}/etc"
		cp -fL /etc/resolv.conf "${CHROOT}/etc/resolv.conf" 2>/dev/null || true
	fi
	# tmpfs for builds
	if [[ -d "${CHROOT}" ]]; then
		mkdir -p "${CHROOT}/tmp"
		if ! mountpoint -q "${CHROOT}/tmp"; then
			mount -t tmpfs -o mode=1777,size=8G tmpfs "${CHROOT}/tmp" 2>/dev/null || true
		fi
	fi
	# pacman cache dir must exist and be a mountpoint (libalpm mountpoint check)
	mkdir -p "${CHROOT}/var/cache/pacman/pkg" "${CHROOT}/var/lib/pacman"
	if ! mountpoint -q "${CHROOT}/var/cache/pacman/pkg"; then
		mount --bind "${CHROOT}/var/cache/pacman/pkg" "${CHROOT}/var/cache/pacman/pkg" 2>/dev/null || true
		mountpoint -q "${CHROOT}/var/cache/pacman/pkg" && CHROOT_MOUNTS+=("${CHROOT}/var/cache/pacman/pkg")
	fi
	debug "mounted chroot filesystems"
}

umount_chroot() {
	local m
	umount -R "${CHROOT}/tmp" 2>/dev/null || umount -l "${CHROOT}/tmp" 2>/dev/null || true
	for ((i = ${#CHROOT_MOUNTS[@]} - 1; i >= 0; i--)); do
		m="${CHROOT_MOUNTS[i]}"
		umount -R "$m" 2>/dev/null || umount -l "$m" 2>/dev/null || true
	done
	CHROOT_MOUNTS=()
	if [[ "${CHROOT_SELF_MOUNT}" == "1" ]]; then
		umount "${CHROOT}" 2>/dev/null || umount -l "${CHROOT}" 2>/dev/null || true
		CHROOT_SELF_MOUNT=0
	fi
	debug "unmounted chroot filesystems"
}

trap_umount() {
	trap 'umount_chroot 2>/dev/null || true' EXIT
}

# ------------------------------------------------------------- downloads -----
fetch() {
	local url="$1" dest="$2"
	mkdir -p "$(dirname -- "${dest}")"
	if [[ -s "${dest}" ]]; then
		debug "cached: ${dest}"
		return 0
	fi
	info "downloading $(basename -- "${dest}")"
	curl -fL --retry 5 --retry-delay 2 -C - -o "${dest}.part" "${url}" \
		|| die "download failed: ${url}"
	mv -f "${dest}.part" "${dest}"
	ok "fetched $(basename -- "${dest}")"
}

sha256_verify() {
	local file="$1" want="$2"
	local got
	got="$(sha256sum -- "${file}" | awk '{print $1}')"
	[[ "${got}" == "${want}" ]] || die "sha256 mismatch for ${file} (want ${want}, got ${got})"
	ok "sha256 ok $(basename -- "${file}")"
}
