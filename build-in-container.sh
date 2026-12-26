#!/usr/bin/env bash
# Build DopeOS inside an Artix Linux container (for non-Artix hosts like Gentoo).
# Requires podman or docker and rootful container privileges (mount/chroot).
#
# Usage:
#   sudo ./build-in-container.sh all|bootstrap|rootfs|iso|repo
# Env:
#   DOPEOS_CONTAINER_IMAGE=artixlinux/base   (override if needed)
#   DOPEOS_CONTAINER_ENGINE=podman|docker
#   DOPEOS_REPO_URL=https://repo.dopeos.dev/$repo/os/$arch
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="${DOPEOS_CONTAINER_IMAGE:-docker.io/artixlinux/artixlinux:latest}"
ENGINE="${DOPEOS_CONTAINER_ENGINE:-}"
STAGE="${1:-all}"

if [[ -z "$ENGINE" ]]; then
	if command -v podman >/dev/null 2>&1; then ENGINE=podman
	elif command -v docker >/dev/null 2>&1; then ENGINE=docker
	else
		echo "fail: need podman or docker to build from a non-Artix host" >&2
		exit 1
	fi
fi

if [[ ${EUID} -ne 0 ]]; then
	echo "fail: run as root (container build needs mount/chroot)" >&2
	exit 1
fi

echo "==> building in container: $ENGINE image=$IMAGE stage=$STAGE"

if [[ "${STAGE}" == "repo" ]]; then
	exec "$ENGINE" run --rm -it \
		--privileged \
		--network=host \
		--security-opt label=disable \
		-v "$ROOT:/src:Z" \
		-w /src \
		-e DOPEOS_FORCE=1 \
		-e "DOPEOS_REPO_URL=${DOPEOS_REPO_URL:-}" \
		-e "DOPEOS_GPG_KEY=${DOPEOS_GPG_KEY:-}" \
		"$IMAGE" \
		bash -lc "set -e
pacman-key --init
pacman-key --populate artix || true
pacman -Sy --noconfirm --needed artix-keyring archlinux-keyring base-devel gnupg
pacman-key --populate archlinux || true
./dopeos-repo/build-repo.sh"
fi

exec "$ENGINE" run --rm -it \
	--privileged \
	--network=host \
	--security-opt label=disable \
	-v "$ROOT:/src:Z" \
	-w /src \
	-e DOPEOS_FORCE=1 \
	-e DOPEOS_BUILD_DIR=/src/build \
	-e "DOPEOS_REPO_URL=${DOPEOS_REPO_URL:-}" \
	"$IMAGE" \
	bash -lc "set -e
pacman-key --init
pacman-key --populate artix || true
pacman -Sy --noconfirm --needed artix-keyring archlinux-keyring
pacman-key --populate archlinux || true
pacman -Syu --noconfirm --needed artools-base mkinitcpio squashfs-tools grub xorriso dosfstools mtools libisoburn
if ! pacman -Si mkinitcpio-archiso >/dev/null 2>&1; then
  if [ ! -f /etc/pacman.d/mirrorlist-arch ]; then
    printf 'Server = https://geo.mirror.pkgbuild.com/%s/os/%s\\n' '\$repo' '\$arch' > /etc/pacman.d/mirrorlist-arch
    printf 'Server = https://mirror.rackspace.com/archlinux/%s/os/%s\\n' '\$repo' '\$arch' >> /etc/pacman.d/mirrorlist-arch
  fi
  grep -q '^\[extra\]' /etc/pacman.conf || printf '\n[extra]\nInclude = /etc/pacman.d/mirrorlist-arch\n' >> /etc/pacman.conf
  pacman -Sy --noconfirm
fi
pacman -S --noconfirm --needed mkinitcpio-archiso
./build.sh ${STAGE}"