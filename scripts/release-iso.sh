#!/usr/bin/env bash
# Build and package the current DivinityOS ISO release.
#
#   sudo ./scripts/release-iso.sh            # reuse the existing chroot
#   sudo ./scripts/release-iso.sh --fresh     # full fetch/bootstrap/kernel/rootfs/iso
#
# The script verifies the source tree first, builds the ISO, checks the version
# stamped inside it and its SHA-256, then prepares split GitHub assets in
# ${HOME}/release-<version>. It does NOT publish to GitHub and never powers the
# machine off. Set DIVINITYOS_RELEASE_DIR to override that location.
set -Eeuo pipefail

DIVINITYOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export DIVINITYOS_ROOT
# shellcheck source=lib/common.sh
source "${DIVINITYOS_ROOT}/scripts/lib/common.sh"

[[ ${EUID} -eq 0 ]] || die "this script needs root (sudo ./scripts/release-iso.sh)"

FRESH=0
case "${1:-}" in
	'')        ;;
	--fresh)   FRESH=1 ;;
	*)         die "usage: $0 [--fresh]" ;;
esac

NAME="${DIVINITYOS_ID:-divinityos}-${DIVINITYOS_VERSION_FULL}-${DIVINITYOS_ARCH}.iso"
ISO="${BUILD_DIR}/${NAME}"
_release_user="${SUDO_USER:-$(id -un)}"
RELEASE_HOME="${DIVINITYOS_RELEASE_DIR:-$(getent passwd "${_release_user}" | cut -d: -f6)}"
[[ -n ${RELEASE_HOME} ]] || RELEASE_HOME=/root
WORK="${RELEASE_HOME}/release-${DIVINITYOS_VERSION}"
LOG="${RELEASE_HOME}/divinityos-release-${DIVINITYOS_VERSION}.log"
mkdir -p "${RELEASE_HOME}"

exec > >(tee -a "${LOG}") 2>&1

step "release ${DIVINITYOS_VERSION_FULL}: source regression gate"
bash "${DIVINITYOS_ROOT}/scripts/50-check.sh" >/dev/null \
	|| die "50-check.sh failed; fix the tree before building"

export DIVINITYOS_FORCE="${DIVINITYOS_FORCE:-1}"
cd "${DIVINITYOS_ROOT}"

if [[ ${FRESH} -eq 1 ]]; then
	step "release: full clean build (distclean -> fetch -> bootstrap -> kernel -> rootfs -> iso)"
	# bootstrap deliberately skips stage3 unpack when ${CHROOT}/etc exists,
	# so 'all' alone would reuse the old tree. Remove it for a real fresh build.
	./build.sh distclean
	./build.sh all
else
	step "release: incremental build (kernel -> rootfs -> iso, reusing chroot)"
	./build.sh kernel
	./build.sh rootfs
	./build.sh iso
fi

[[ -s "${ISO}" ]] || die "ISO missing at ${ISO}"
[[ -s "${ISO}.sha256" ]] || die "ISO checksum sidecar missing"

step "release: verifying the ISO"
( cd "${BUILD_DIR}" && sha256sum -c "${NAME}.sha256" ) \
	|| die "ISO SHA-256 mismatch"

EXTRACT="$(mktemp -d /tmp/opencode/divinityos-iso-verify.XXXXXX)"
trap 'rm -rf "${EXTRACT}"' EXIT
xorriso -osirrox on -indev "${ISO}" -extract /divinityos/version "${EXTRACT}/version" >/dev/null 2>&1 \
	|| die "could not read /divinityos/version from the ISO"
info "ISO /divinityos/version:"
sed 's/^/    /' "${EXTRACT}/version"
grep -qF "DIVINITYOS_VERSION=${DIVINITYOS_VERSION_FULL}" "${EXTRACT}/version" \
	|| die "ISO stamps the wrong version"
grep -q "DIVINITYOS_KERNEL=6.12.119-divinityos" "${EXTRACT}/version" \
	|| die "ISO does not stamp the 6.12.119 kernel"

step "release: preparing split assets in ${WORK}"
rm -rf "${WORK}"
mkdir -p "${WORK}"
cp -a "${ISO}" "${ISO}.sha256" "${WORK}/"
cd "${WORK}"

b2sum "${NAME}" > "${NAME}.b2"
rm -f "${NAME}.part-"*
split -b 2086666240 -d -a 2 "${NAME}" "${NAME}.part-"

cat > README.txt <<EOF
DivinityOS ${DIVINITYOS_VERSION} "Ashen" (amd64)
Linux/macOS reassemble: cat ${NAME}.part-* > ${NAME}
Windows reassemble:     copy /b ${NAME}.part-* ${NAME}
Verify: sha256sum -c SHA256SUMS.txt
Source: https://github.com/ugss96/DivinityOS
EOF
sha256sum "${NAME}".part-* > SHA256SUMS.txt

step "release: done"
info "ISO:        ${ISO}"
info "SHA256:     $(cut -d' ' -f1 "${ISO}.sha256")"
info "Parts:      $(printf '%s\n' "${NAME}".part-* | wc -l) x 2086666240 bytes max"
info "Assets:     ${WORK}"
info "Notes:      ${DIVINITYOS_ROOT}/docs/releases/v${DIVINITYOS_VERSION}.md"
info "Publish with: gh release create v${DIVINITYOS_VERSION} --repo ugss96/DivinityOS --verify-tag \\"
info "  --title 'DivinityOS ${DIVINITYOS_VERSION} \"Ashen\"' \\"
info "  --notes-file ${DIVINITYOS_ROOT}/docs/releases/v${DIVINITYOS_VERSION}.md \\"
info "  ${WORK}/README.txt ${WORK}/SHA256SUMS.txt ${WORK}/${NAME}.b2 ${WORK}/${NAME}.part-*"
