#!/usr/bin/env bash
# Create (or locate) the DopeOS repository signing key and export public artifacts.
#
# The private key lives in dopeos-repo/keys/.gnupg (gitignored). The exported
# public key, binary keyring, and trusted-fingerprint file are committed so the
# ISO and installed systems can trust packages from the DopeOS repo.
set -Eeuo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
KEYS_DIR="${REPO_ROOT}/keys"
export GNUPGHOME="${DOPEOS_GNUPGHOME:-${KEYS_DIR}/.gnupg}"
FPR_FILE="${KEYS_DIR}/.fingerprint"
PUB_KEY="${KEYS_DIR}/dopeos-public.asc"
KEYRING="${KEYS_DIR}/dopeos.gpg"
TRUSTED="${KEYS_DIR}/dopeos-trusted"
KEY_UID="DopeOS Package Signing Key <packages@dopeos.dev>"

mkdir -p "${GNUPGHOME}"
chmod 700 "${GNUPGHOME}"

fingerprint_for_uid() {
	gpg --batch --list-keys --with-colons "${KEY_UID}" 2>/dev/null \
		| awk -F: '/^fpr:/ { print $10; exit }'
}

if [[ -s "${FPR_FILE}" ]]; then
	FPR="$(tr -d '[:space:]' < "${FPR_FILE}")"
else
	FPR="$(fingerprint_for_uid)"
fi

if [[ -z "${FPR}" ]] || ! gpg --batch --list-keys "${FPR}" >/dev/null 2>&1; then
	[[ -n "${FPR}" ]] || gpg --batch --pinentry-mode loopback --passphrase '' \
		--quick-generate-key "${KEY_UID}" ed25519 sign never >/dev/null 2>&1
	FPR="$(fingerprint_for_uid)"
fi

[[ -n "${FPR}" ]] || { echo "fail: could not create DopeOS signing key" >&2; exit 1; }

printf '%s\n' "${FPR}" > "${FPR_FILE}"
gpg --batch --yes --armor --export "${FPR}" > "${PUB_KEY}"
gpg --batch --yes --export "${FPR}" > "${KEYRING}"
printf '%s:4:\n' "${FPR}" > "${TRUSTED}"

printf '%s\n' "${FPR}"
