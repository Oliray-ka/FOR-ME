#!/usr/bin/env bash
# Called by the stock-Arch live installer after the target system exists at /mnt.
set -Eeuo pipefail

TARGET_ROOT="${1:-/mnt}"
JOBS="${MAYONNAISE_JOBS:-2}"
INSTALLER_URL="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/mayonnaise-ru-overlay/install-arch.sh"
TARGET_SCRIPT="$TARGET_ROOT/root/olios-install-mayonnaise.sh"

die() { echo "[OliOS] $*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "Запусти этот модуль от root из live Arch ISO."
[[ -x "$(command -v arch-chroot || true)" ]] || die "arch-chroot не найден. Нужен пакет arch-install-scripts."
[[ -x "$TARGET_ROOT/usr/bin/pacman" ]] || die "В $TARGET_ROOT ещё нет установленной базовой системы Arch."
[[ -f "$TARGET_ROOT/etc/pacman.conf" ]] || die "Не найден pacman.conf целевой системы."
command -v curl >/dev/null || die "curl не найден в live-системе."

if [[ "${OLIOS_MAYONNAISE_AUTO:-0}" != "1" ]]; then
    [[ -t 0 ]] || die "Нет терминала для вопроса. Передай OLIOS_MAYONNAISE_AUTO=1, чтобы установить автоматически."
    read -r -p "Установить Mayonnaise с русским интерфейсом в OliOS? [Y/n] " answer
    case "${answer,,}" in
        n|no|н|нет) echo "[OliOS] Mayonnaise пропущена."; exit 0 ;;
    esac
fi

mkdir -p "$TARGET_ROOT/root"
trap 'rm -f -- "$TARGET_SCRIPT"' EXIT
echo "[OliOS] Загружаю установщик Mayonnaise в целевую систему..."
curl -fL --retry 3 --retry-delay 2 "$INSTALLER_URL" -o "$TARGET_SCRIPT"
chmod 700 "$TARGET_SCRIPT"

echo "[OliOS] Собираю и устанавливаю русский пакет внутри arch-chroot..."
arch-chroot "$TARGET_ROOT" env OLIOS_MAYONNAISE_AUTO=1 MAYONNAISE_JOBS="$JOBS" \
    bash /root/olios-install-mayonnaise.sh

echo "[OliOS] Русская Mayonnaise установлена."
