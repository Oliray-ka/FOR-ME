#!/usr/bin/env bash
# One entry point for optional OliOS desktop components from the stock Arch live ISO.
# Run after the target Arch system, KDE Plasma and the first user exist under /mnt.
set -Eeuo pipefail

TARGET_ROOT="@{1:-/mnt}"
TARGET_USER="@{2:-}"
REPO_RAW="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main"

die() { echo "[OliOS components] $*" >&2; exit 1; }
log() { echo "[OliOS components] $*"; }

[[ "$EUID" -eq 0 ]] || die "Запусти от root в Live-среде Arch."
command -v arch-chroot >/dev/null || die "arch-chroot не найден."
command -v curl >/dev/null || die "curl не найден."
[[ -x "$TARGET_ROOT/usr/bin/pacman" ]] || die "В $TARGET_ROOT не установлена базовая Arch-система."
[[ -f "$TARGET_ROOT/etc/pacman.conf" ]] || die "Не найден pacman.conf целевой системы."

if [[ -n "$TARGET_USER" ]] && ! arch-chroot "$TARGET_ROOT" getent passwd "$TARGET_USER" >/dev/null; then
    die "Пользователь '$TARGET_USER' не найден в целевой системе."
fi

install_component() {
    local name="$1" path="$2" target_script="$3"
    log "Загружаю модуль $name..."
    curl -fsSL --retry 3 --retry-delay 2 "$REPO_RAW/$path" -o "$TARGET_ROOT/root/$target_script"
    chmod 700 "$TARGET_ROOT/root/$target_script"
}

if [[ "@{OLIOS_INSTALL_MAYONNAISE:-1}" == "1" ]]; then
    install_component "Mayonnaise RU" \
        "mayonnaise-ru-overlay/install-arch.sh" \
        "olios-install-mayonnaise.sh"
    log "Собираю и устанавливаю Mayonnaise RU..."
    arch-chroot "$TARGET_ROOT" env \
        OLIOS_MAYONNAISE_AUTO=1 \
        MAYONNAISE_JOBS="\${MAYONNAISE_JOBS:-2}" \
        bash /root/olios-install-mayonnaise.sh
else
    log "Mayonnaise пропущена по настройке OLIOS_INSTALL_MAYONNAISE."
fi

if [[ "@{OLIOS_INSTALL_CAELESTIA_LOCKSCREEN:-1}" == "1" ]]; then
    install_component "Caelestia Lock Screen" \
        "caelestia-lockscreen-overlay/install-arch.sh" \
        "olios-install-caelestia-lockscreen.sh"
    log "Собираю и устанавливаю отдельный Caelestia Lock Screen..."
    arch-chroot "$TARGET_ROOT" env \
        OLIOS_CAELESTIA_AUTO=1 \
        OLIOS_LOCKSCREEN_USER="$TARGET_USER" \
        OLIOS_CAELESTIA_JOBS="\${OLIOS_CAELESTIA_JOBS:-2}" \
        bash /root/olios-install-caelestia-lockscreen.sh
else
    log "Caelestia Lock Screen пропущен по настройке OLIOS_INSTALL_CAELESTIA_LOCKSCREEN."
fi

rm -f "$TARGET_ROOT/root/olios-install-mayonnaise.sh" \
      "$TARGET_ROOT/root/olios-install-caelestia-lockscreen.sh"

log "Модули OliOS обработаны."
