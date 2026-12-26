#!/usr/bin/env bash
set -Eeuo pipefail

cd "$(dirname -- "${BASH_SOURCE[0]}")"

echo "== mount chroot binds =="
for d in dev proc sys run; do sudo mkdir -p "build/chroot/$d"; done
sudo mountpoint -q build/chroot/dev  || sudo mount --rbind /dev  build/chroot/dev
sudo mountpoint -q build/chroot/proc || sudo mount --rbind /proc build/chroot/proc
sudo mountpoint -q build/chroot/sys  || sudo mount --rbind /sys  build/chroot/sys
sudo mountpoint -q build/chroot/run  || sudo mount --rbind /run  build/chroot/run
sudo mount --make-rslave build/chroot/sys 2>/dev/null || true
sudo cp --dereference /etc/resolv.conf build/chroot/etc/resolv.conf

echo "== ensure quickshell USE in chroot =="
sudo install -d build/chroot/etc/portage/package.use
sudo tee build/chroot/etc/portage/package.use/quickshell >/dev/null <<'EOF'
# gui-apps/quickshell[crash-handler] requires cpptrace with unwind.
dev-cpp/cpptrace unwind
EOF

echo "== install quickshell+dolphin, remove waybar, rebuild nvidia =="
sudo chroot build/chroot /bin/bash -lc '
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

KREL="$(ls /lib/modules | sort -V | tail -n1)"
echo "KREL=$KREL"
test -n "$KREL"

# Prepare kernel build tree for out-of-tree NVIDIA module build.
# Clean up possible bad self-symlink from a previous failed run.
if [[ -L /usr/src/linux ]]; then
  link="$(readlink /usr/src/linux || true)"
  [[ "$link" == "/usr/src/linux" || "$link" == "linux" ]] && rm -f /usr/src/linux
fi
SRC=""
for cand in /usr/src/linux-*dopeos* "/usr/src/linux-$KREL" /usr/src/linux-6.12 /usr/src/linux; do
  [[ -e "$cand" ]] || continue
  real="$(readlink -f "$cand" 2>/dev/null || true)"
  [[ -n "$real" && -d "$real" && "$real" != "/" ]] || continue
  SRC="$real"
  break
done
if [[ -z "$SRC" ]]; then
  SRC="$(readlink -f "$(ls -1d /usr/src/linux-* 2>/dev/null | sort -V | tail -n1)" 2>/dev/null || true)"
fi
test -n "$SRC" && test -d "$SRC" || { echo "missing kernel source tree in /usr/src" >&2; ls -la /usr/src >&2 || true; exit 1; }
echo "Using kernel source: $SRC"
if [[ "$(readlink -f /usr/src/linux 2>/dev/null || true)" != "$SRC" ]]; then
  rm -f /usr/src/linux 2>/dev/null || true
  ln -sfn "$SRC" /usr/src/linux
fi
ln -sfn "$SRC" "/lib/modules/$KREL/build"
if [[ -f "/boot/config-$KREL" ]]; then cp -f "/boot/config-$KREL" "$SRC/.config"; fi
if [[ -f /boot/Module.symvers ]]; then cp -f /boot/Module.symvers "$SRC/Module.symvers"; fi
if [[ -d /boot/include ]]; then cp -a /boot/include/. "$SRC/include/"; fi
if [[ -d /boot/scripts ]]; then cp -a /boot/scripts/. "$SRC/scripts/"; fi
if [[ -d "$SRC/scripts" ]]; then
  find "$SRC/scripts" -type f -exec sh -c '\''head -c2 "$1" 2>/dev/null | grep -q "#!" && chmod +x "$1"'\'' _ {} \; 2>/dev/null || true
fi
cd "$SRC"
make olddefconfig >/dev/null
make modules_prepare >/dev/null
cd /

emerge --quiet-build=y gui-apps/quickshell kde-apps/dolphin media-fonts/noto-cjk

if qlist -Iq gui-apps/waybar >/dev/null 2>&1; then
  emerge --quiet --unmerge gui-apps/waybar || true
  sed -i "/^gui-apps\\/waybar$/d" /var/lib/portage/world || true
fi

emerge --oneshot --quiet-build=y x11-drivers/nvidia-drivers
modinfo -k "$KREL" nvidia | head -n 5
find "/lib/modules/$KREL" -name "nvidia*.ko*" | sort | head -n 10
test -n "$(find "/lib/modules/$KREL" -name "nvidia*.ko*" -print -quit)"
echo "NVIDIA_MODULES_OK"
'

echo "== unmount chroot binds =="
sudo umount -R build/chroot/run build/chroot/sys build/chroot/proc build/chroot/dev 2>/dev/null || true

echo "== rebuild ISO/copy/verify =="
sudo -v
sudo env VENTOY_DEV=/dev/sdc1 VENTOY_MOUNT=/run/media/brah/Ventoy ./rebuild-fix-iso.sh

echo "== verify result =="
ls -lh build/rootfs/usr/bin/quickshell build/rootfs/usr/bin/dolphin
echo "---"
ls -lh build/rootfs/usr/bin/waybar 2>&1 || echo "waybar absent (ok)"
echo "---"
find build/rootfs/lib/modules/* -name 'nvidia*.ko*' | head
echo "---"
sha256sum build/dopeos-1.1-Ashen-amd64.iso /run/media/brah/Ventoy/DopeOS-1.1-amd64.iso
