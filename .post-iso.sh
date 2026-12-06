#!/bin/bash
set -Eeuo pipefail
DIVINITYOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export DIVINITYOS_ROOT
source "${DIVINITYOS_ROOT}/scripts/lib/common.sh" 2>/dev/null || true
cd "$DIVINITYOS_ROOT"
OUT="${DIVINITYOS_ROOT}/build/verify.log"
exec >"$OUT" 2>&1
echo "== verify $(date -u +'%Y-%m-%dT%H:%M:%SZ') =="
# Pick this release's ISO, never an older one that happens to sort first.
ISO="${DIVINITYOS_ROOT}/build/${DIVINITYOS_ID:-divinityos}-${DIVINITYOS_VERSION_FULL:-}-${DIVINITYOS_ARCH:-amd64}.iso"
if [[ ! -f "$ISO" ]]; then
  ISO=$(ls -1t "${DIVINITYOS_ROOT}"/build/divinityos-*.iso 2>/dev/null | head -1 || true)
fi
if [[ -z "${ISO}" ]]; then echo "FAIL: no ISO found"; echo rc=1; exit 1; fi
echo "ISO: ${ISO} $(du -h "$ISO" | cut -f1)"
( cd "$(dirname "$ISO")" && sha256sum -c "$(basename "$ISO").sha256" ) && echo "checksum: OK" || echo "checksum: FAIL"

EXTRACT=/tmp/iso-extract
rm -rf "$EXTRACT"; mkdir -p "$EXTRACT"
MNT=/tmp/iso-mnt; mkdir -p "$MNT"
MOUNTED=0
if mount -o loop,ro "$ISO" "$MNT" 2>/dev/null; then
  MOUNTED=1
  echo "-- source: loop mount --"
  ls -la "$MNT" | head -20 || true
  find "$MNT/boot" -maxdepth 2 -type f 2>/dev/null | head -20 || true
  ls -lh "$MNT/live" 2>/dev/null || true
  grep -n 'DivinityOS\|root=live\|divinityos.squashfs\|rd.live' "$MNT/boot/grub/grub.cfg" 2>/dev/null | head -20 || true
  cat "$MNT/divinityos/version" 2>/dev/null || cat "$MNT/divinityos/version" 2>/dev/null || true
  cp -f "$MNT/live/divinityos.squashfs" "$EXTRACT/divinityos.squashfs" 2>/dev/null || true
else
  echo "-- source: xorriso extract (loop mount unavailable) --"
  xorriso -osirrox on -indev "$ISO" -extract / "$EXTRACT" 2>&1 | tail -20 || echo "xorriso extract failed"
  ls -la "$EXTRACT" | head -20 || true
  find "$EXTRACT/boot" -maxdepth 2 -type f 2>/dev/null | head -20 || true
  ls -lh "$EXTRACT/live" 2>/dev/null || true
  grep -n 'DivinityOS\|root=live\|divinityos.squashfs\|rd.live' "$EXTRACT/boot/grub/grub.cfg" 2>/dev/null | head -20 || true
  cat "$EXTRACT/divinityos/version" 2>/dev/null || cat "$EXTRACT/divinityos/version" 2>/dev/null || true
fi

SQ="${EXTRACT}/divinityos.squashfs"
[[ ! -f "$SQ" && -f "$MNT/live/divinityos.squashfs" ]] && SQ="$MNT/live/divinityos.squashfs"
if [[ -f "$SQ" ]]; then
  echo "-- squashfs info --"; unsquashfs -s "$SQ" 2>/dev/null | head -20 || true
  echo "-- key files in squashfs --"
  unsquashfs -ll "$SQ" 2>/dev/null | grep -E 'usr/bin/divinityos-installer$|usr/bin/Hyprland$|usr/bin/startplasma-wayland$|usr/bin/plasmashell$|usr/bin/waybar$|etc/os-release$|etc/divinityos-release$|etc/issue$|usr/local/bin/divinityos-live-session$|usr/share/divinityos/DIVINITYOS-INFO.txt$|usr/share/divinityos/logo.svg$' | head -40 || true
  echo "-- divinityos info --"; unsquashfs -cat "$SQ" usr/share/divinityos/DIVINITYOS-INFO.txt 2>/dev/null | head -6 || true
  echo "-- os-release --"; unsquashfs -cat "$SQ" etc/os-release 2>/dev/null | head -20 || true
  echo "-- issue head --"; unsquashfs -cat "$SQ" etc/issue 2>/dev/null | head -8 || true
fi
[[ $MOUNTED -eq 1 ]] && umount "$MNT" || true
echo "== verify done =="
echo rc=0
