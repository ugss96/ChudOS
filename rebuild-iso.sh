#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

VENTOY_DEV="${VENTOY_DEV:-/dev/sdc1}"
VENTOY_MOUNT="${VENTOY_MOUNT:-/run/media/$USER/Ventoy}"

# 1) Build installer
cd installer
cargo build --release --offline
cd ..

# 2) Sync build/rootfs overlay/config names (ChudOS)
sudo mkdir -p build/rootfs/var/db/repos/chudos build/rootfs/etc/portage/repos.conf
sudo rsync -a --delete overlay/ build/rootfs/var/db/repos/chudos/

# 3) Reinstall updated theme into existing build/rootfs (required before iso repack)
sudo ebuild overlay/chudos-theme/chudos-theme/chudos-theme-1.0-r53.ebuild manifest
sudo env ROOT="$PWD/build/rootfs" PORTAGE_CONFIGROOT="$PWD/build/rootfs" emerge --unmerge chudos-theme/chudos-theme 2>/dev/null || true
sudo env ROOT="$PWD/build/rootfs" PORTAGE_CONFIGROOT="$PWD/build/rootfs" emerge --oneshot --nodeps --jobs=1 --quiet-build=n chudos-theme/chudos-theme

# 4) Inject updated installer
sudo install -m 0755 installer/target/release/chudos-installer build/rootfs/usr/bin/chudos-installer
sudo strings build/rootfs/usr/bin/chudos-installer | grep -m1 -o CHUDOS

# 5) Rebuild ISO (repacks rootfs), copy to Ventoy, verify
sudo ./build.sh iso
udisksctl mount -b "$VENTOY_DEV" >/dev/null 2>&1 || true
if [ ! -d "$VENTOY_MOUNT" ]; then
  echo "Ventoy mount not found at $VENTOY_MOUNT (set VENTOY_DEV/VENTOY_MOUNT)" >&2
  exit 1
fi
cp -fv build/chudos-1.1-Ashen-amd64.iso "$VENTOY_MOUNT/ChudOS-1.1-amd64.iso"
sync
sha256sum build/chudos-1.1-Ashen-amd64.iso "$VENTOY_MOUNT/ChudOS-1.1-amd64.iso"

echo "Rebuild complete."
