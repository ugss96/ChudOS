#!/usr/bin/env bash
# Generate PKGBUILDs/linux-dopeos from the upstream Zen kernel packaging and
# apply the DopeOS kernel config fragment.
#
#   ./dopeos-repo/scripts/update-kernel.sh
#   cd dopeos-repo/PKGBUILDs/linux-dopeos && updpkgsums
#   ./dopeos-repo/build-repo.sh linux-dopeos
#
# Upstream packaging is fetched fresh so checksums and build fixes stay current;
# DopeOS only owns the identity rename and the config fragment.
set -Eeuo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DOPEOS_ROOT="$(cd -- "${REPO_ROOT}/.." && pwd)"
DEST="${REPO_ROOT}/PKGBUILDs/linux-dopeos"
URL="${DOPEOS_KERNEL_PKGBUILD_URL:-https://gitlab.archlinux.org/archlinux/packaging/packages/linux-zen/-/raw/main/PKGBUILD}"
FRAGMENT="${DOPEOS_ROOT}/overlay/sys-kernel/dopeos-kernel/files/dopeos-fragment.config"

mkdir -p "${DEST}"
curl -fL --retry 3 -o "${DEST}/PKGBUILD" "${URL}"
cp -f "${FRAGMENT}" "${DEST}/dopeos-fragment.config"

python3 - "${DEST}/PKGBUILD" <<'PY'
import re
import sys
from pathlib import Path

p = Path(sys.argv[1])
text = p.read_text()
text = text.replace('linux-zen', 'linux-dopeos')

# Apply the DopeOS fragment at the end of prepare()'s config stage.
m = re.search(r'^prepare\(\)\s*\{', text, re.M)
if not m:
    sys.exit('fail: could not find prepare() in upstream PKGBUILD')
idx = text.find('make olddefconfig', m.end())
if idx == -1:
    sys.exit('fail: could not find make olddefconfig in prepare()')
insert = (
    '\n  # DopeOS gaming/desktop kernel tuning\n'
    '  scripts/kconfig/merge_config.sh -m .config "${startdir}/dopeos-fragment.config"\n'
    '  make olddefconfig'
)
text = text[:idx] + insert + text[idx + len('make olddefconfig'):]
p.write_text(text)
PY

echo "==> generated ${DEST}/PKGBUILD"
echo "==> next: cd ${DEST} && updpkgsums && ../../build-repo.sh linux-dopeos"
