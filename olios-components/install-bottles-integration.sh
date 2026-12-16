#!/usr/bin/env bash
set -Eeuo pipefail

VERSION="0.1.1"
BASE_URL="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/releases/olios-bottles-integration-${VERSION}.tar.gz"

[[ "$EUID" -eq 0 ]] || {
    printf 'Run with sudo: sudo bash %s\n' "$0" >&2
    exit 1
}
command -v curl >/dev/null 2>&1 || { echo "curl is required." >&2; exit 1; }
command -v sha256sum >/dev/null 2>&1 || { echo "coreutils (sha256sum) is required." >&2; exit 1; }

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

printf '[OliOS] Downloading Bottles integration %s...\n' "$VERSION"
curl -fL --retry 3 "$BASE_URL" -o "$WORK_DIR/package.tar.gz"
EXPECTED="$(curl -fsSL --retry 3 "${BASE_URL}.sha256" | awk 'NR == 1 {print $1}')"
ACTUAL="$(sha256sum "$WORK_DIR/package.tar.gz" | awk '{print $1}')"
[[ -n "$EXPECTED" && "$ACTUAL" == "$EXPECTED" ]] || {
    echo "Archive checksum mismatch; refusing to install." >&2
    exit 1
}

tar -xzf "$WORK_DIR/package.tar.gz" -C "$WORK_DIR"
INSTALLER="$WORK_DIR/olios-bottles-integration-${VERSION}/install.sh"
[[ -x "$INSTALLER" ]] || { echo "Archive is missing its installer." >&2; exit 1; }
bash "$INSTALLER" "$@"
