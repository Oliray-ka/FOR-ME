#!/usr/bin/env bash
# OLIOS-COMPONENTS-FIX: 2026-12-09 — English-only installer output.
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

[[ "$EUID" -eq 0 ]] || die "Run as root in the Arch Live environment."
command -v arch-chroot >/dev/null || die "arch-chroot was not found."
command -v curl >/dev/null || die "curl was not found."
[[ -x "$TARGET_ROOT/usr/bin/pacman" ]] || die "The base Arch system is not installed at $TARGET_ROOT."
[[ -f "$TARGET_ROOT/etc/pacman.conf" ]] || die "The target system pacman.conf was not found."

if [[ -n "$TARGET_USER" ]] && ! arch-chroot "$TARGET_ROOT" getent passwd "$TARGET_USER" >/dev/null; then
    die "User '$TARGET_USER' was not found in the target system."
fi

cleanup() {
    rm -f -- "$MAYO_SCRIPT" "$LOCK_SCRIPT" "$KDE_SCRIPT"
}
trap cleanup EXIT

install_component() {
    local name="$1" path="$2" target_script="$3"
    log "Downloading component $name..."
    curl -fsSL --retry 3 --retry-delay 2 "$REPO_RAW/$path" -o "$TARGET_ROOT/root/$target_script" || return 1
    chmod 700 "$TARGET_ROOT/root/$target_script"
}

if [[ "${OLIOS_INSTALL_MAYONNAISE:-1}" == "1" ]]; then
    if install_component "Mayonnaise RU" \
        "mayonnaise-ru-overlay/install-arch.sh" \
        "olios-install-mayonnaise.sh"; then
        log "Building and installing Mayonnaise RU..."
        if arch-chroot "$TARGET_ROOT" env \
            OLIOS_MAYONNAISE_AUTO=1 \
            MAYONNAISE_JOBS="${MAYONNAISE_JOBS:-2}" \
            bash /root/olios-install-mayonnaise.sh; then
            log "Mayonnaise RU installed."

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
                log "Mayonnaise apps were set as default handlers for folders, images, video, and music."
            else
                warn "Could not assign all Mayonnaise file associations automatically; the apps are still installed."
            fi
        else
            warn "Mayonnaise RU failed to install; the base OliOS system and other components are unaffected."
            FAILED+=("Mayonnaise RU")
        fi
    else
        warn "Could not download the Mayonnaise RU component."
        FAILED+=("Mayonnaise RU: загрузка")
    fi
else
    log "Mayonnaise was skipped by OLIOS_INSTALL_MAYONNAISE."
fi

if [[ "${OLIOS_INSTALL_CAELESTIA_LOCKSCREEN:-1}" == "1" ]]; then
    if [[ -z "$TARGET_USER" ]]; then
        warn "Caelestia Lock Screen requires the target username as the second argument."
        FAILED+=("Caelestia Lock Screen: не задан пользователь")
    elif install_component "Caelestia Lock Screen" \
        "caelestia-lockscreen-overlay/install-arch.sh" \
        "olios-install-caelestia-lockscreen.sh"; then
        log "Building and installing the standalone Caelestia Lock Screen..."
        if arch-chroot "$TARGET_ROOT" env \
            OLIOS_CAELESTIA_AUTO=1 \
            OLIOS_LOCKSCREEN_USER="$TARGET_USER" \
            OLIOS_CAELESTIA_JOBS="${OLIOS_CAELESTIA_JOBS:-2}" \
            bash /root/olios-install-caelestia-lockscreen.sh; then
            log "Caelestia Lock Screen installed and enabled for $TARGET_USER."
        else
            warn "Caelestia Lock Screen failed to install; the standard KDE screen locker remains available."
            FAILED+=("Caelestia Lock Screen")
        fi
    else
        warn "Could not download the Caelestia Lock Screen component."
        FAILED+=("Caelestia Lock Screen: загрузка")
    fi
else
    log "Caelestia Lock Screen пропущен по настройке OLIOS_INSTALL_CAELESTIA_LOCKSCREEN."
fi

if [[ "${OLIOS_INSTALL_CAELESTIA_KDE:-1}" == "1" ]]; then
    if [[ -z "$TARGET_USER" ]]; then
        warn "Caelestia KDE requires the target username as the second argument."
        FAILED+=("Caelestia KDE: не задан пользователь")
    elif install_component "Caelestia KDE (полная оболочка)" \
        "caelestia-kde-overlay/install-arch.sh" \
        "olios-install-caelestia-kde.sh"; then
        log "Preparing full Caelestia KDE for the first graphical login..."
        if arch-chroot "$TARGET_ROOT" env \
            OLIOS_CAELESTIA_USER="$TARGET_USER" \
            bash /root/olios-install-caelestia-kde.sh; then
            log "The full Caelestia KDE first-login setup is ready for $TARGET_USER."
        else
            warn "Could not prepare Caelestia KDE; already installed components remain available."
            FAILED+=("Caelestia KDE")
        fi
    else
        warn "Could not download the Caelestia KDE component."
        FAILED+=("Caelestia KDE: загрузка")
    fi
else
    log "Full Caelestia KDE was skipped by OLIOS_INSTALL_CAELESTIA_KDE."
fi

if ((${#FAILED[@]})); then
    warn "Optional components failed to install: ${FAILED[*]}"
    warn "Continue the OliOS installation. To retry, run this module after booting into the installed system."
    exit 1
fi

log "All selected optional components were installed."
