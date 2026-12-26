#!/usr/bin/env bash
# Serve the built DopeOS repo over HTTP for local/VM testing.
#
#   ./dopeos-repo/serve-repo.sh [port]
#
# Point a test machine at:
#   [dopeos]
#   SigLevel = Required DatabaseOptional TrustedOnly
#   Server = http://<host-ip>:8080/$repo/os/$arch
set -Eeuo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ARCH="${DOPEOS_ARCH:-$(uname -m)}"
OUT="${DOPEOS_REPO_OUT:-${REPO_ROOT}/out/${ARCH}}"
PORT="${1:-8080}"

[[ -f "${OUT}/dopeos.db.tar.gz" ]] || {
	echo "fail: repo not built yet (${OUT}); run ./dopeos-repo/build-repo.sh first" >&2
	exit 1
}

echo "==> serving ${OUT} on http://0.0.0.0:${PORT}"
echo "    client pacman.conf:"
echo "    [dopeos]"
echo "    SigLevel = Required DatabaseOptional TrustedOnly"
echo "    Server = http://\$(hostname -I | awk '{print \$1}'):${PORT}/\$repo/os/\$arch"
exec python3 -m http.server --bind 0.0.0.0 --directory "${REPO_ROOT}/out" "${PORT}"
