#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

VENTOY_DEV="${VENTOY_DEV:-/dev/sdc1}"
VENTOY_MOUNT="${VENTOY_MOUNT:-/run/media/$USER/Ventoy}"
KVER="$(ls -1 build/rootfs/lib/modules 2>/dev/null | sort -V | tail -n1)"
[ -n "$KVER" ] || { echo "No kernel modules found in build/rootfs/lib/modules" >&2; exit 1; }

echo "==> Sync rootfs kernel/modules into chroot (KVER=$KVER)"
sudo mkdir -p build/chroot/boot build/chroot/lib/modules
sudo cp -a "build/rootfs/boot/vmlinuz-$KVER" \
           "build/rootfs/boot/config-$KVER" \
           "build/rootfs/boot/System.map-$KVER" \
           build/chroot/boot/
sudo rm -rf "build/chroot/lib/modules/$KVER"
sudo cp -a "build/rootfs/lib/modules/$KVER" "build/chroot/lib/modules/$KVER"
sudo rm -f build/chroot/boot/vmlinuz-*divinityos* \
           build/chroot/boot/config-*divinityos* \
           build/chroot/boot/System.map-*divinityos* \
           build/chroot/boot/*divinityos*fragment* \
           build/chroot/boot/initramfs-*divinityos*.img

echo "==> Rebuild ISO"
sudo ./build.sh iso

echo "==> Copy to Ventoy and verify"
udisksctl mount -b "$VENTOY_DEV" >/dev/null 2>&1 || true
if [ ! -d "$VENTOY_MOUNT" ]; then
  echo "Ventoy mount not found at $VENTOY_MOUNT (set VENTOY_DEV/VENTOY_MOUNT)" >&2
  exit 1
fi
cp -fv build/chudos-1.1-Ashen-amd64.iso "$VENTOY_MOUNT/ChudOS-1.1-amd64.iso"
sync
sha256sum build/chudos-1.1-Ashen-amd64.iso "$VENTOY_MOUNT/ChudOS-1.1-amd64.iso"

echo "==> Done"
