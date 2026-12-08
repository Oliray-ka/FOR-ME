#!/usr/bin/env bash
# Stage the full Caelestia KDE setup for the first graphical login on OliOS.
set -Eeuo pipefail

REPO_RAW="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main"
TARGET_USER="${OLIOS_CAELESTIA_USER:-}"
OVERLAY_DIR="/usr/share/olios/caelestia-lockscreen-overlay"
LOG="/var/log/olios-caelestia-kde-stage.log"

log() { printf '\n[OliOS / Caelestia KDE] %s\n' "$*"; }
die() { printf '\n[OliOS / Caelestia KDE] ERROR: %s\n' "$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || die "Запусти установщик от root."
[[ -f /etc/arch-release ]] || die "Нужна Arch Linux / производная."
[[ "$TARGET_USER" =~ ^[a-z_][a-z0-9_-]*[$]?$ ]] || die "Передай существующего пользователя через OLIOS_CAELESTIA_USER."
id "$TARGET_USER" >/dev/null 2>&1 || die "Пользователь $TARGET_USER не найден."
command -v pacman >/dev/null || die "pacman не найден."

mkdir -p /var/log "$OVERLAY_DIR"
exec > >(tee -a "$LOG") 2>&1

log "Устанавливаю инструменты, необходимые для первого запуска Caelestia..."
# curl is installed before it is used below; a minimal Arch base does not guarantee it.
pacman -S --needed --noconfirm curl git sudo konsole base-devel cmake ninja pkgconf extra-cmake-modules
command -v curl >/dev/null || die "Не удалось установить curl."

download() {
    local path="$1" destination="$2"
    mkdir -p "$(dirname "$destination")"
    curl -fsSL --retry 3 --retry-delay 2 "$REPO_RAW/$path" -o "$destination"
}

log "Устанавливаю OliOS Lock Screen overlay для встраивания в Caelestia..."
download "caelestia-lockscreen-overlay/metadata.json" "$OVERLAY_DIR/metadata.json"
download "caelestia-lockscreen-overlay/contents/lockscreen/LockScreenConfig.qml" "$OVERLAY_DIR/contents/lockscreen/LockScreenConfig.qml"
download "caelestia-lockscreen-overlay/contents/lockscreen/components/ShellCall.qml" "$OVERLAY_DIR/contents/lockscreen/components/ShellCall.qml"
download "caelestia-lockscreen-overlay/bin/olios-caelestia-shell-ipc" "/usr/bin/olios-caelestia-shell-ipc"
chmod 755 /usr/bin/olios-caelestia-shell-ipc
download "caelestia-kde-overlay/first-run.sh" "/usr/local/bin/olios-caelestia-first-run"
chmod 755 /usr/local/bin/olios-caelestia-first-run

USER_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
USER_GROUP="$(id -gn "$TARGET_USER")"
[[ -n "$USER_HOME" && -d "$USER_HOME" ]] || die "Не удалось определить домашний каталог $TARGET_USER."

AUTOSTART="$USER_HOME/.config/autostart"
install -d -o "$TARGET_USER" -g "$USER_GROUP" "$USER_HOME/.config" "$AUTOSTART"
cat > "$AUTOSTART/olios-caelestia-first-run.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=OliOS Caelestia KDE First Run
Comment=Finish setting up the Caelestia KDE desktop shell
Exec=konsole --noclose -e /usr/local/bin/olios-caelestia-first-run
Terminal=false
X-KDE-autostart-after=panel
X-KDE-StartupNotify=true
DESKTOP
chown "$TARGET_USER:$USER_GROUP" "$AUTOSTART/olios-caelestia-first-run.desktop"

log "Подготовка завершена для пользователя $TARGET_USER."
log "При первом входе в KDE Plasma 6 Wayland откроется официальный мастер Caelestia."
log "Полная оболочка и AUR-зависимости устанавливаются в пользовательском графическом сеансе, не в chroot."
log "Standalone OliOS Lock Screen уже включён как fallback KDE ScreenLocker greeter; обычная Plasma desktop shell остаётся штатной до установки полной Quickshell-оболочки."
log "Журнал: $LOG"
