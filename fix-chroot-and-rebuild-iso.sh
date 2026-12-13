#!/usr/bin/env bash
# Compatibility wrapper. The full rebuild script now syncs the chroot kernel,
# purges pre-rebrand leftovers, reinstalls the theme, injects the installer,
# rebuilds the ISO and copies it to Ventoy.
set -euo pipefail

cd "$(dirname "$0")"
exec ./rebuild-fix-iso.sh "$@"
