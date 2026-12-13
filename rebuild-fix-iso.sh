#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

VENTOY_DEV="${VENTOY_DEV:-/dev/sdc1}"
VENTOY_MOUNT="${VENTOY_MOUNT:-/run/media/$USER/Ventoy}"

echo "==> Build fixed installer"
cd installer
cargo build --release --offline
cd ..

echo "==> Sync overlay"
sudo rsync -a --delete overlay/ build/rootfs/var/db/repos/chudos/

echo "==> Refresh Portage sets and package config in the image"
sudo install -d build/rootfs/etc/portage/sets
sudo cp -a config/sets/. build/rootfs/etc/portage/sets/
for d in package.use package.license package.accept_keywords package.mask package.env env; do
  [ -d "config/$d" ] || continue
  sudo install -d "build/rootfs/etc/portage/$d"
  sudo rm -f "build/rootfs/etc/portage/$d"/* 2>/dev/null || true
  sudo cp -a "config/$d/." "build/rootfs/etc/portage/$d/"
done
sudo install -m 0644 config/make.conf build/rootfs/etc/portage/make.conf

echo "==> Refresh branding in existing rootfs"
sudo install -d build/rootfs/etc build/rootfs/usr/lib
sudo install -m 0644 branding/os-release build/rootfs/usr/lib/os-release
sudo ln -sfn ../usr/lib/os-release build/rootfs/etc/os-release
sudo install -m 0644 branding/issue build/rootfs/etc/issue
sudo install -m 0644 branding/issue build/rootfs/etc/issue.logo
sudo install -m 0644 branding/lsb-release build/rootfs/etc/lsb-release
sudo rm -f build/rootfs/etc/gentoo-release

echo "==> Sync rootfs kernel/modules into chroot (ISO dracut uses chroot)"
kver="$(ls -1 build/rootfs/lib/modules 2>/dev/null | sort -V | tail -n1)"
if [ -n "$kver" ] && [ -f "build/rootfs/boot/vmlinuz-$kver" ]; then
  sudo mkdir -p build/chroot/boot build/chroot/lib/modules
  sudo cp -a "build/rootfs/boot/vmlinuz-$kver" build/chroot/boot/
  sudo cp -a "build/rootfs/boot/config-$kver" "build/rootfs/boot/System.map-$kver" build/chroot/boot/ 2>/dev/null || true
  sudo rm -rf "build/chroot/lib/modules/$kver"
  sudo cp -a "build/rootfs/lib/modules/$kver" "build/chroot/lib/modules/$kver"
  sudo rm -f build/chroot/boot/vmlinuz-*divinityos* build/chroot/boot/config-*divinityos* build/chroot/boot/System.map-*divinityos* build/chroot/boot/*divinityos*fragment* build/chroot/boot/initramfs-*divinityos*.img
fi

echo "==> Remove stale kernel/initramfs/module leftovers"
# Safety net: keep only module/initramfs artifacts that match kernels present.
for root in build/rootfs build/chroot; do
  [ -d "$root/boot" ] || continue
  for img in "$root"/boot/initramfs-*.img; do
    [ -e "$img" ] || continue
    b="$(basename "$img")"
    img_kver="${b#initramfs-}"; img_kver="${img_kver%.img}"
    [ -f "$root/boot/vmlinuz-$img_kver" ] && continue
    [ "$b" = "initramfs-chudos.img" ] && continue
    sudo rm -f "$img"
  done
  for mod in "$root"/lib/modules/*; do
    [ -d "$mod" ] || continue
    mod_kver="$(basename "$mod")"
    [ -f "$root/boot/vmlinuz-$mod_kver" ] && continue
    sudo rm -rf "$mod"
  done
done

echo "==> Purge pre-rebrand files and packages from the image"
for root in build/rootfs build/chroot; do
  [ -d "$root" ] || continue
  # Old overlay, package database entries, portage config, skel/Kvantum/
  # fastfetch assets and GTK backups from before the ChudOS rename. Without
  # this the image keeps shipping the old name even though the source tree is
  # clean. The old theme seeded /etc/skel from its own rice, so drop those
  # seeds too; the current ChudOS theme hook repopulates them from the new
  # rice below.
  sudo rm -rf "$root/etc/skel/.config" "$root/etc/skel/.local"
  sudo find "$root" \( -iname '*divinity*' -o -iname '*webos*' -o -iname '*sanus*' \) -prune -exec rm -rf {} + 2>/dev/null || true
  sudo find "$root/etc" -name '._cfg*' -delete 2>/dev/null || true
  sudo find "$root/etc/gtk-3.0" "$root/etc/gtk-4.0" -name '*.chudos-orig' -delete 2>/dev/null || true
  sudo rm -f "$root/etc/gtk-3.0/gtk.css" "$root/etc/gtk-3.0/settings.ini" \
             "$root/etc/gtk-4.0/gtk.css" "$root/etc/gtk-4.0/settings.ini" 2>/dev/null || true
  if [ -f "$root/var/lib/portage/world" ]; then
    sudo sed -i -E '/divinityos|webos|sanus/I d' "$root/var/lib/portage/world" 2>/dev/null || true
    sudo sed -i -E '/divinityos|webos|sanus/I d' "$root/var/lib/portage/world_sets" 2>/dev/null || true
  fi
done
# A reused chroot may also still expose the old repo in repos.conf.
sudo find build/rootfs/etc/portage build/chroot/etc/portage -type f \
  \( -iname '*divinity*' -o -iname '*webos*' -o -iname '*sanus*' \) -delete 2>/dev/null || true
if sudo find build/rootfs \( -iname '*divinity*' -o -iname '*webos*' -o -iname '*sanus*' \) -print -quit 2>/dev/null | grep -q .; then
  echo "legacy pre-rebrand paths remain under build/rootfs; refusing to build" >&2
  exit 1
fi

echo "==> Reinstall theme and inject fixed installer"
sudo ebuild overlay/chudos-theme/chudos-theme/chudos-theme-1.0-r53.ebuild manifest
sudo env ROOT="$PWD/build/rootfs" PORTAGE_CONFIGROOT="$PWD/build/rootfs" emerge --unmerge chudos-theme/chudos-theme 2>/dev/null || true
sudo env ROOT="$PWD/build/rootfs" PORTAGE_CONFIGROOT="$PWD/build/rootfs" emerge --oneshot --nodeps --jobs=1 --quiet-build=n chudos-theme/chudos-theme
sudo install -Dm0755 installer/target/release/chudos-installer build/rootfs/usr/bin/chudos-installer
sudo install -Dm0755 installer/target/release/chudos-installer build/chroot/usr/bin/chudos-installer
sudo rm -f build/rootfs/usr/bin/chudos-installer.old build/chroot/usr/bin/chudos-installer.old

echo "==> Verify no pre-rebrand branding remains"
if sudo find build/rootfs \( -iname '*divinity*' -o -iname '*webos*' -o -iname '*sanus*' \) -print -quit 2>/dev/null | grep -q .; then
  echo "legacy pre-rebrand paths remain under build/rootfs; refusing to build" >&2
  exit 1
fi
if sudo grep -rIl -iE 'divinityos|sanus|webos' \
      build/rootfs/etc/skel build/rootfs/etc/gtk-3.0 build/rootfs/etc/gtk-4.0 \
      build/rootfs/etc/xdg build/rootfs/usr/share/chudos \
      build/rootfs/usr/bin build/rootfs/usr/local/bin 2>/dev/null | grep -q .; then
  echo "legacy pre-rebrand strings remain in the image; refusing to build" >&2
  exit 1
fi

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
