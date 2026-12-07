#!/usr/bin/env bash
# Install the standalone lock screen into an Arch target mounted at /mnt.
set -Eeuo pipefail

TARGET_ROOT="@{1:-/mnt}"
TARGET_USER="@{2:-}"
INSTALLER_URL="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/caelestia-lockscreen-overlay/install-arch.sh"
TARGET_SCRIPT="$TARGET_ROOT/root/olios-install-caelestia-lockscreen.sh"

die() { echo "[OliOS] $*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || die "Запусти этот модуль от root из live Arch ISO."
command -v arch-chroot >/dev/null || die "arch-chroot не найден. Нужен пакет arch-install-scripts."
[[ -x "$TARGET_ROOT/usr/bin/pacman" ]] || die "В целевой системе ещё нет pacman."
[[ -f "$TARGET_ROOT/etc/pacman.conf" ]] || die "В целевой системе не найден pacman.conf."
command -v curl >/dev/null || die "curl не найден в live-системе."

mkdir -p "$TARGET_ROOT/root"
trap 'rm -f -- "$TARGET_SCRIPT"' EXIT
echo "[OliOS] Загружаю установщик Caelestia Lock Screen..."
curl -fsSL --retry 3 --retry-delay 2 "$INSTALLER_URL" -o "$TARGET_SCRIPT"
chmod 700 "$TARGET_SCRIPT"

echo "[OliOS] Собираю отдельный KDE lockscreen-пакет внутри целевой Arch-системы..."
arch-chroot "$TARGET_ROOT" env \
    OLIOS_CAELESTIA_AUTO=1 \
    OLIOS_LOCKSCREEN_USER="$TARGET_USER" \
    OLIOS_CAELESTIA_JOBS="\${OLIOS_CAELESTIA_JOBS:-2}" \
    bash /root/olios-install-caelestia-lockscreen.sh

echo "[OliOS] Caelestia Lock Screen установлен."
