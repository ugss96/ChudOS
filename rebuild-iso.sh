#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

VENTOY_DEV="${VENTOY_DEV:-/dev/sdc1}"
VENTOY_MOUNT="${VENTOY_MOUNT:-/run/media/$USER/Ventoy}"

# 1) Build installer
cd installer
cargo build --release --offline
cd ..

# 2) Sync build/rootfs overlay/config names (DopeOS)
sudo mkdir -p build/rootfs/var/db/repos/dopeos build/rootfs/etc/portage/repos.conf
sudo rsync -a --delete overlay/ build/rootfs/var/db/repos/dopeos/

# 3) Reinstall updated theme into existing build/rootfs (required before iso repack)
sudo ebuild overlay/dopeos-theme/dopeos-theme/dopeos-theme-1.0-r53.ebuild manifest
sudo env ROOT="$PWD/build/rootfs" PORTAGE_CONFIGROOT="$PWD/build/rootfs" emerge --unmerge dopeos-theme/dopeos-theme 2>/dev/null || true
sudo env ROOT="$PWD/build/rootfs" PORTAGE_CONFIGROOT="$PWD/build/rootfs" emerge --oneshot --nodeps --jobs=1 --quiet-build=n dopeos-theme/dopeos-theme

# 4) Inject updated installer
sudo install -m 0755 installer/target/release/dopeos-installer build/rootfs/usr/bin/dopeos-installer
sudo strings build/rootfs/usr/bin/dopeos-installer | grep -m1 -o DOPEOS

# 5) Rebuild ISO (repacks rootfs), copy to Ventoy, verify
sudo ./build.sh iso
udisksctl mount -b "$VENTOY_DEV" >/dev/null 2>&1 || true
if [ ! -d "$VENTOY_MOUNT" ]; then
  echo "Ventoy mount not found at $VENTOY_MOUNT (set VENTOY_DEV/VENTOY_MOUNT)" >&2
  exit 1
fi
cp -fv build/dopeos-1.1-Ashen-amd64.iso "$VENTOY_MOUNT/DopeOS-1.1-amd64.iso"
sync
sha256sum build/dopeos-1.1-Ashen-amd64.iso "$VENTOY_MOUNT/DopeOS-1.1-amd64.iso"

echo "Rebuild complete."
