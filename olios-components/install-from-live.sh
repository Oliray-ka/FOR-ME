#!/usr/bin/env bash
# One entry point for optional OliOS desktop components from the stock Arch live ISO.
# Run after Arch, KDE Plasma and the first user exist under /mnt.
set -Eeuo pipefail

TARGET_ROOT="${1:-/mnt}"
TARGET_USER="${2:-}"
REPO_RAW="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main"
MAYO_SCRIPT="$TARGET_ROOT/root/olios-install-mayonnaise.sh"
LOCK_SCRIPT="$TARGET_ROOT/root/olios-install-caelestia-lockscreen.sh"
KDE_SCRIPT="$TARGET_ROOT/root/olios-install-caelestia-kde.sh"
FAILED=()

die() { echo "[OliOS components] $*" >&2; exit 1; }
log() { echo "[OliOS components] $*"; }
warn() { echo "[OliOS components] WARNING: $*" >&2; }

[[ "$EUID" -eq 0 ]] || die "Запусти от root в Live-среде Arch."
command -v arch-chroot >/dev/null || die "arch-chroot не найден."
command -v curl >/dev/null || die "curl не найден."
[[ -x "$TARGET_ROOT/usr/bin/pacman" ]] || die "В $TARGET_ROOT не установлена базовая Arch-система."
[[ -f "$TARGET_ROOT/etc/pacman.conf" ]] || die "Не найден pacman.conf целевой системы."

if [[ -n "$TARGET_USER" ]] && ! arch-chroot "$TARGET_ROOT" getent passwd "$TARGET_USER" >/dev/null; then
    die "Пользователь '$TARGET_USER' не найден в целевой системе."
fi

cleanup() {
    rm -f -- "$MAYO_SCRIPT" "$LOCK_SCRIPT" "$KDE_SCRIPT"
}
trap cleanup EXIT

install_component() {
    local name="$1" path="$2" target_script="$3"
    log "Загружаю модуль $name..."
    curl -fsSL --retry 3 --retry-delay 2 "$REPO_RAW/$path" -o "$TARGET_ROOT/root/$target_script" || return 1
    chmod 700 "$TARGET_ROOT/root/$target_script"
}

if [[ "${OLIOS_INSTALL_MAYONNAISE:-1}" == "1" ]]; then
    if install_component "Mayonnaise RU" \
        "mayonnaise-ru-overlay/install-arch.sh" \
        "olios-install-mayonnaise.sh"; then
        log "Собираю и устанавливаю Mayonnaise RU..."
        if arch-chroot "$TARGET_ROOT" env \
            OLIOS_MAYONNAISE_AUTO=1 \
            MAYONNAISE_JOBS="${MAYONNAISE_JOBS:-2}" \
            bash /root/olios-install-mayonnaise.sh; then
            log "Mayonnaise RU установлена."

            # Use the packaged Mayonnaise apps as the new user's default handlers.
            # Keep the original KDE applications installed as dependencies/fallbacks.
            USER_HOME="$(arch-chroot "$TARGET_ROOT" getent passwd "$TARGET_USER" | cut -d: -f6)"
            if arch-chroot "$TARGET_ROOT" runuser -u "$TARGET_USER" -- env HOME="$USER_HOME" bash -s <<'MIME'
set -euo pipefail
xdg-mime default io.github.egely1337.Mayonnaise.Finder.desktop inode/directory

# Keep these lists aligned with the MimeType entries in the pinned upstream
# .desktop files. Do not assign unsupported WebP/TIFF formats to Mayo Photos.
for mime in image/jpeg image/png image/gif image/bmp image/x-tga image/x-portable-pixmap; do
    xdg-mime default io.github.egely1337.Mayonnaise.Photos.desktop "$mime"
done
for mime in video/mp4 video/x-matroska video/webm video/quicktime video/x-msvideo video/mpeg video/ogg video/mp2t video/x-m4v application/x-subrip; do
    xdg-mime default io.github.egely1337.Mayonnaise.VideoPlayer.desktop "$mime"
done
for mime in audio/mpeg audio/flac audio/x-flac audio/ogg audio/x-vorbis+ogg audio/opus audio/mp4 audio/x-m4a audio/aac audio/x-wav audio/x-aiff audio/x-ape audio/x-wavpack; do
    xdg-mime default io.github.egely1337.Mayonnaise.Music.desktop "$mime"
done
MIME
            then
                log "Приложения Mayonnaise назначены стандартными обработчиками папок, изображений, видео и музыки."
            else
                warn "Не удалось автоматически назначить все ассоциации Mayonnaise; приложения всё равно установлены."
            fi
        else
            warn "Mayonnaise RU не установилась; базовая OliOS и другие модули не затрагиваются."
            FAILED+=("Mayonnaise RU")
        fi
    else
        warn "Не удалось загрузить модуль Mayonnaise RU."
        FAILED+=("Mayonnaise RU: загрузка")
    fi
else
    log "Mayonnaise пропущена по настройке OLIOS_INSTALL_MAYONNAISE."
fi

if [[ "${OLIOS_INSTALL_CAELESTIA_LOCKSCREEN:-0}" == "1" ]]; then
    if [[ -z "$TARGET_USER" ]]; then
        warn "Для включения Caelestia Lock Screen нужен логин целевого пользователя: передай его вторым аргументом."
        FAILED+=("Caelestia Lock Screen: не задан пользователь")
    elif install_component "Caelestia Lock Screen" \
        "caelestia-lockscreen-overlay/install-arch.sh" \
        "olios-install-caelestia-lockscreen.sh"; then
        log "Собираю и устанавливаю отдельный Caelestia Lock Screen..."
        if arch-chroot "$TARGET_ROOT" env \
            OLIOS_CAELESTIA_AUTO=1 \
            OLIOS_LOCKSCREEN_USER="$TARGET_USER" \
            OLIOS_CAELESTIA_JOBS="${OLIOS_CAELESTIA_JOBS:-2}" \
            bash /root/olios-install-caelestia-lockscreen.sh; then
            log "Caelestia Lock Screen установлен и включён для $TARGET_USER."
        else
            warn "Caelestia Lock Screen не установился; стандартная блокировка KDE остаётся доступной."
            FAILED+=("Caelestia Lock Screen")
        fi
    else
        warn "Не удалось загрузить модуль Caelestia Lock Screen."
        FAILED+=("Caelestia Lock Screen: загрузка")
    fi
else
    log "Caelestia Lock Screen пропущен по настройке OLIOS_INSTALL_CAELESTIA_LOCKSCREEN."
fi

if [[ "${OLIOS_INSTALL_CAELESTIA_KDE:-1}" == "1" ]]; then
    if [[ -z "$TARGET_USER" ]]; then
        warn "Для Caelestia KDE нужен логин целевого пользователя: передай его вторым аргументом."
        FAILED+=("Caelestia KDE: не задан пользователь")
    elif install_component "Caelestia KDE (полная оболочка)" \
        "caelestia-kde-overlay/install-arch.sh" \
        "olios-install-caelestia-kde.sh"; then
        log "Подготавливаю полный Caelestia KDE для первого графического входа..."
        if arch-chroot "$TARGET_ROOT" env \
            OLIOS_CAELESTIA_USER="$TARGET_USER" \
            bash /root/olios-install-caelestia-kde.sh; then
            log "Мастер полной Caelestia KDE подготовлен для первого входа $TARGET_USER."
        else
            warn "Не удалось подготовить Caelestia KDE; уже установленные компоненты остаются доступны."
            FAILED+=("Caelestia KDE")
        fi
    else
        warn "Не удалось загрузить модуль Caelestia KDE."
        FAILED+=("Caelestia KDE: загрузка")
    fi
else
    log "Полная Caelestia KDE пропущена по настройке OLIOS_INSTALL_CAELESTIA_KDE."
fi

if ((${#FAILED[@]})); then
    warn "Не удалось установить необязательные компоненты: ${FAILED[*]}"
    warn "Продолжай установку OliOS; для повторной попытки используй этот модуль после загрузки в систему."
    exit 1
fi

log "Все выбранные дополнительные компоненты установлены."
