#!/bin/bash
set -Eeuo pipefail
DOPEOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export DOPEOS_ROOT
source "${DOPEOS_ROOT}/scripts/lib/common.sh" 2>/dev/null || true
cd "$DOPEOS_ROOT"
OUT="${DOPEOS_ROOT}/build/verify.log"
exec >"$OUT" 2>&1
echo "== verify $(date -u +'%Y-%m-%dT%H:%M:%SZ') =="
# Pick this release's ISO, never an older one that happens to sort first.
ISO="${DOPEOS_ROOT}/build/${DOPEOS_ID:-dopeos}-${DOPEOS_VERSION_FULL:-}-${DOPEOS_ARCH:-amd64}.iso"
if [[ ! -f "$ISO" ]]; then
  ISO=$(ls -1t "${DOPEOS_ROOT}"/build/dopeos-*.iso 2>/dev/null | head -1 || true)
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
  grep -n 'DopeOS\|root=live\|dopeos.squashfs\|rd.live' "$MNT/boot/grub/grub.cfg" 2>/dev/null | head -20 || true
  cat "$MNT/dopeos/version" 2>/dev/null || cat "$MNT/dopeos/version" 2>/dev/null || true
  cp -f "$MNT/live/dopeos.squashfs" "$EXTRACT/dopeos.squashfs" 2>/dev/null || true
else
  echo "-- source: xorriso extract (loop mount unavailable) --"
  xorriso -osirrox on -indev "$ISO" -extract / "$EXTRACT" 2>&1 | tail -20 || echo "xorriso extract failed"
  ls -la "$EXTRACT" | head -20 || true
  find "$EXTRACT/boot" -maxdepth 2 -type f 2>/dev/null | head -20 || true
  ls -lh "$EXTRACT/live" 2>/dev/null || true
  grep -n 'DopeOS\|root=live\|dopeos.squashfs\|rd.live' "$EXTRACT/boot/grub/grub.cfg" 2>/dev/null | head -20 || true
  cat "$EXTRACT/dopeos/version" 2>/dev/null || cat "$EXTRACT/dopeos/version" 2>/dev/null || true
fi

SQ="${EXTRACT}/dopeos.squashfs"
[[ ! -f "$SQ" && -f "$MNT/live/dopeos.squashfs" ]] && SQ="$MNT/live/dopeos.squashfs"
if [[ -f "$SQ" ]]; then
  echo "-- squashfs info --"; unsquashfs -s "$SQ" 2>/dev/null | head -20 || true
  echo "-- key files in squashfs --"
  unsquashfs -ll "$SQ" 2>/dev/null | grep -E 'usr/bin/dopeos-installer$|usr/bin/Hyprland$|usr/bin/startplasma-wayland$|usr/bin/plasmashell$|usr/bin/waybar$|etc/os-release$|etc/dopeos-release$|etc/issue$|usr/local/bin/dopeos-live-session$|usr/share/dopeos/DOPEOS-INFO.txt$|usr/share/dopeos/logo.svg$' | head -40 || true
  echo "-- dopeos info --"; unsquashfs -cat "$SQ" usr/share/dopeos/DOPEOS-INFO.txt 2>/dev/null | head -6 || true
  echo "-- os-release --"; unsquashfs -cat "$SQ" etc/os-release 2>/dev/null | head -20 || true
  echo "-- issue head --"; unsquashfs -cat "$SQ" etc/issue 2>/dev/null | head -8 || true
fi
[[ $MOUNTED -eq 1 ]] && umount "$MNT" || true
echo "== verify done =="
echo rc=0
