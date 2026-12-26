# DopeOS package repository

This is DopeOS's own signed pacman repository — the layer that turns the ISO
from a reskin into a distro with its own packages, update channel, and identity.

## What lives here

| Path | Purpose |
|---|---|
| `keys/init-key.sh` | Creates the Ed25519 signing key and exports public key artifacts |
| `keys/dopeos-public.asc` | Public signing key (committed; trusted by DopeOS systems) |
| `keys/dopeos.gpg` / `dopeos-trusted` | Binary keyring + trust entry for `pacman-key --populate dopeos` |
| `PKGBUILDs/dopeos-keyring` | Installs the keyring on DopeOS systems |
| `PKGBUILDs/dopeos-branding` | `os-release`, logos, wallpaper — replaces base-release packages |
| `PKGBUILDs/dopeos-rice` | Quickshell/Hyprland rice, SDDM lock theme, wallpapers, helper scripts |
| `PKGBUILDs/dopeos-meta` | Meta package pulling the full DopeOS desktop and gaming base |
| `PKGBUILDs/dopeos-calamares` | Calamares branding/config + `[dopeos]` pacman config |
| `scripts/update-kernel.sh` | Generates `linux-dopeos` from Zen packaging + DopeOS config fragment |
| `build-repo.sh` | Builds → signs → `repo-add` → `out/$ARCH/` |
| `serve-repo.sh` | Serves the repo locally over HTTP for testing |
| `dopeos.conf` | `[dopeos]` snippet for `/etc/pacman.conf` |

## How a DopeOS repo actually works

A pacman repo is just a directory of `.pkg.tar.zst` packages plus two generated
indexes (`dopeos.db.tar.gz`, `dopeos.files.tar.gz`) served over HTTP:

```
https://repo.dopeos.dev/dopeos/os/x86_64/
  dopeos.db.tar.gz          (+ .sig)
  dopeos.files.tar.gz       (+ .sig)
  dopeos-keyring-1.1-1-any.pkg.tar.zst (+ .sig)
  dopeos-branding-1.1-1-any.pkg.tar.zst (+ .sig)
  ...
```

Client `/etc/pacman.conf`:

```ini
[dopeos]
SigLevel = Required DatabaseOptional TrustedOnly
Server = https://repo.dopeos.dev/$repo/os/$arch
```

Packages are signed with the DopeOS Ed25519 key; `dopeos-keyring` puts that key
into `/usr/share/pacman/keyrings/dopeos.gpg` so pacman verifies every install.

## Build it (on Gentoo host, via Podman)

```bash
cd /home/brah/ChudOS
sudo ./build-in-container.sh repo
```

The Artix container has `base-devel`, `gnupg`, and `pacman`; the signing key
persists in `dopeos-repo/keys/.gnupg` on the host via the `/src` bind mount.

Native Artix/Arch host:

```bash
./dopeos-repo/build-repo.sh
```

Build only selected packages: `./dopeos-repo/build-repo.sh dopeos-branding dopeos-rice`.

## Wire it into the ISO

If `dopeos-repo/out/$ARCH/dopeos.db.tar.gz` exists, `scripts/30-rootfs.sh`
automatically serves it from the build chroot (`file:///opt/dopeos-repo`),
imports the key, installs `dopeos-keyring`, `dopeos-branding`, `dopeos-rice`,
and `dopeos-calamares` from **our own repo**, then rewrites `[dopeos]` in the
installed system's `pacman.conf` to `DOPEOS_REPO_URL` (default
`https://repo.dopeos.dev/$repo/os/$arch`).

No built repo? The existing direct file-copy path is used, so current ISO builds
keep working unchanged.

Override the public URL at ISO build time:

```bash
sudo DOPEOS_REPO_URL='https://my-mirror.example/dopeos/$repo/os/$arch' \
  ./build-in-container.sh all
```

## Test it locally

```bash
./dopeos-repo/serve-repo.sh 8080
```

On a test DopeOS machine:

```bash
sudo pacman-key --add dopeos-repo/keys/dopeos-public.asc
sudo pacman-key --lsign-key "$(cat dopeos-repo/keys/.fingerprint)"
sudo pacman -Syyu
sudo pacman -S dopeos-meta
```

## Publish it

`dopeos-repo/out/x86_64` is a static directory — upload it to any HTTPS host
(GitHub Pages, Cloudflare R2, nginx box, Hetzner, etc.) preserving the path
`/dopeos/os/x86_64/`. `.github/workflows/dopeos-repo.yml` builds, signs with
`DOPEOS_GPG_KEY`, and publishes artifacts on version tags.

To get the private key into CI secrets:

```bash
./dopeos-repo/build-repo.sh --export-key > /tmp/dopeos-gpg-key.b64
# put the contents in GitHub secret DOPEOS_GPG_KEY
```

## Adding your own DopeOS package

1. `mkdir -p dopeos-repo/PKGBUILDs/<name>` and write a `PKGBUILD`.
2. `cd dopeos-repo/PKGBUILDs/<name> && updpkgsums`
3. `./dopeos-repo/build-repo.sh <name>`
4. `repo-add` signs and indexes it; it is now installable via `pacman -S <name>`.

## Independence roadmap

1. **Now:** DopeOS-owned branding, rice, installer, keyring, and meta packages in a
   signed DopeOS repo on top of Artix/Arch binary repos (fast, Steam works).
2. **Next:** `linux-dopeos` (Zen + DopeOS config fragment) and gaming/mesa/pipewire
   overrides published from `dopeos-repo`.
3. **Later:** Gradually fork more packages into DopeOS PKGBUILDs as time allows;
   eventually own the full base and drop the upstream dependency.
