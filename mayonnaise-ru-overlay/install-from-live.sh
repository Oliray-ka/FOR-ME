#!/usr/bin/env bash
# Called by the stock-Arch live installer after the target system exists at /mnt.
set -Eeuo pipefail

TARGET_ROOT="${1:-/mnt}"
JOBS="${MAYONNAISE_JOBS:-2}"
INSTALLER_URL="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/mayonnaise-ru-overlay/install-arch.sh"
TARGET_SCRIPT="$TARGET_ROOT/root/olios-install-mayonnaise.sh"

die() { echo "[OliOS] $*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "Run this module as root from the Arch live ISO."
[[ -x "$(command -v arch-chroot || true)" ]] || die "arch-chroot was not found. Install arch-install-scripts in the live environment."
[[ -x "$TARGET_ROOT/usr/bin/pacman" ]] || die "The Arch base system is not installed under $TARGET_ROOT yet."
[[ -f "$TARGET_ROOT/etc/pacman.conf" ]] || die "The target pacman.conf was not found."
command -v curl >/dev/null || die "curl is missing from the live environment."

if [[ "${OLIOS_MAYONNAISE_AUTO:-0}" != "1" ]]; then
    [[ -t 0 ]] || die "No interactive terminal. Set OLIOS_MAYONNAISE_AUTO=1 for automatic installation."
    read -r -p "Install the Mayonnaise Russian application suite in OliOS? [Y/n] " answer
    case "${answer,,}" in
        n|no|н|нет) echo "[OliOS] Mayonnaise installation skipped."; exit 0 ;;
    esac
fi

mkdir -p "$TARGET_ROOT/root"
trap 'rm -f -- "$TARGET_SCRIPT"' EXIT
echo "[OliOS] Downloading the Mayonnaise installer into the target system..."
curl -fL --retry 3 --retry-delay 2 "$INSTALLER_URL" -o "$TARGET_SCRIPT"
chmod 700 "$TARGET_SCRIPT"

echo "[OliOS] Building and installing the localized package inside arch-chroot..."
arch-chroot "$TARGET_ROOT" env OLIOS_MAYONNAISE_AUTO=1 MAYONNAISE_JOBS="$JOBS" \
    bash /root/olios-install-mayonnaise.sh

echo "[OliOS] Mayonnaise has been installed."
