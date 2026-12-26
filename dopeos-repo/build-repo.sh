#!/usr/bin/env bash
# Build, sign, and publish the DopeOS pacman repository.
#
#   ./dopeos-repo/build-repo.sh [options] [package ...]
#
# Options:
#   --no-sign       build without GPG signatures (local testing only)
#   --clean         remove old built packages from the output repo first
#   --export-key    print the base64-encoded private key for CI secrets, then exit
#   -h, --help      show help
#
# Environment:
#   DOPEOS_ARCH=x86_64        target architecture (default: uname -m)
#   DOPEOS_REPO_OUT=path      output directory (default: dopeos-repo/out/$ARCH)
#   DOPEOS_GNUPGHOME=path     GPG home (default: dopeos-repo/keys/.gnupg)
#   DOPEOS_GPG_KEY=base64     private key for unattended CI signing
set -Eeuo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DOPEOS_ROOT="$(cd -- "${REPO_ROOT}/.." && pwd)"
export DOPEOS_SRC_ROOT="${DOPEOS_ROOT}"

ARCH="${DOPEOS_ARCH:-$(uname -m)}"
OUT="${DOPEOS_REPO_OUT:-${REPO_ROOT}/out/${ARCH}}"
PKGBUILDS="${REPO_ROOT}/PKGBUILDs"
KEYS_DIR="${REPO_ROOT}/keys"
SIGN=1
CLEAN=0
ONLY=()

for arg in "$@"; do
	case "$arg" in
		--no-sign)    SIGN=0 ;;
		--clean)      CLEAN=1 ;;
		--export-key)
			export GNUPGHOME="${DOPEOS_GNUPGHOME:-${KEYS_DIR}/.gnupg}"
			FPR="$(bash "${KEYS_DIR}/init-key.sh")"
			gpg --batch --pinentry-mode loopback --passphrase '' \
				--armor --export-secret-keys "${FPR}" | base64 -w0
			exit 0 ;;
		-h|--help)    sed -n '2,21p' "${BASH_SOURCE[0]}"; exit 0 ;;
		-*)           echo "fail: unknown option: $arg" >&2; exit 1 ;;
		*)            ONLY+=("$arg") ;;
	esac
done

for tool in makepkg repo-add gpg; do
	command -v "${tool}" >/dev/null 2>&1 || { echo "fail: missing ${tool}" >&2; exit 1; }
done

export GNUPGHOME="${DOPEOS_GNUPGHOME:-${KEYS_DIR}/.gnupg}"

# Unattended CI: import the signing key from DOPEOS_GPG_KEY into the same
# GNUPGHOME that init-key.sh and repo-add -s will use.
if [[ -n "${DOPEOS_GPG_KEY:-}" ]]; then
	printf '%s' "${DOPEOS_GPG_KEY}" | base64 -d | gpg --batch --yes --import >/dev/null 2>&1
fi

FPR="$(bash "${KEYS_DIR}/init-key.sh")"

# Let the local build host trust our own key so pacman -S from the repo works.
if command -v pacman-key >/dev/null 2>&1; then
	pacman-key --init >/dev/null 2>&1 || true
	pacman-key --add "${KEYS_DIR}/dopeos-public.asc" >/dev/null 2>&1 || true
	pacman-key --lsign-key "${FPR}" >/dev/null 2>&1 || true
fi

mkdir -p "${OUT}"
if (( CLEAN )); then
	rm -f "${OUT}"/dopeos.{db,files}{,.sig,.tar.gz,.tar.gz.sig} "${OUT}"/*.pkg.tar.zst{,.sig}
fi

shopt -s nullglob
dirs=()
if ((${#ONLY[@]})); then
	for name in "${ONLY[@]}"; do
		[[ -f "${PKGBUILDS}/${name}/PKGBUILD" ]] || { echo "fail: no PKGBUILD for ${name}" >&2; exit 1; }
		dirs+=("${PKGBUILDS}/${name}")
	done
else
	for d in "${PKGBUILDS}"/*/; do
		[[ -f "${d}/PKGBUILD" ]] && dirs+=("${d%/}")
	done
fi

if ((${#dirs[@]} == 0)); then
	echo "fail: no PKGBUILDs found in ${PKGBUILDS}" >&2
	exit 1
fi

echo "==> DopeOS repo: arch=${ARCH} signing=${SIGN} packages=${#dirs[@]} out=${OUT}"
for d in "${dirs[@]}"; do
	echo "==> building $(basename -- "${d}")"
	(
		cd "${d}"
		PKGEXT='.pkg.tar.zst' makepkg --asroot --syncdeps --noconfirm --clean --force --skip-check
	)
	cp -f "${d}"/*.pkg.tar.zst "${OUT}/"
done

pkgs=("${OUT}"/*.pkg.tar.zst)
((${#pkgs[@]})) || { echo "fail: no packages built" >&2; exit 1; }

if (( SIGN )); then
	echo "==> signing packages with ${FPR}"
	for pkg in "${pkgs[@]}"; do
		gpg --batch --yes --local-user "${FPR}" --detach-sign \
			--output "${pkg}.sig" "${pkg}"
	done
	repo-add -f -s -k "${FPR}" "${OUT}/dopeos.db.tar.gz" "${pkgs[@]}"
else
	repo-add -f "${OUT}/dopeos.db.tar.gz" "${pkgs[@]}"
fi

echo "==> repo ready at ${OUT}"
ls -lh "${OUT}"/dopeos.db* "${OUT}"/*.pkg.tar.zst
