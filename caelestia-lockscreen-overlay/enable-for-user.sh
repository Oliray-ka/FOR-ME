#!/usr/bin/env bash
# Activate the standalone OliOS package as KDE ScreenLocker's greeter.
# This changes the lock-screen package only; it does not replace the Plasma desktop shell.
set -Eeuo pipefail

TARGET_USER="${1:-}"
die() { printf '[OliOS Lock Screen] ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '[OliOS Lock Screen] %s\n' "$*"; }

[[ "$EUID" -eq 0 ]] || die "Запусти от root."
[[ -n "$TARGET_USER" ]] || die "Укажи пользователя целевой системы."
command -v getent >/dev/null || die "getent не найден."
command -v runuser >/dev/null || die "runuser не найден."

PASSWD_ENTRY="$(getent passwd "$TARGET_USER" || true)"
[[ -n "$PASSWD_ENTRY" ]] || die "Пользователь '$TARGET_USER' не существует."
USER_HOME="$(cut -d: -f6 <<<"$PASSWD_ENTRY")"
[[ -n "$USER_HOME" && -d "$USER_HOME" ]] || die "Домашний каталог пользователя не найден."
[[ -f /usr/share/plasma/shells/olios-caelestia.desktop/metadata.json ]] || die "Пакет olios-caelestia.desktop не установлен."
[[ -f /usr/share/plasma/shells/olios-caelestia.desktop/contents/lockscreen/LockScreenUi.qml ]] || die "Файл lockscreen UI не найден."

PACKAGE_ID="$(sed -n 's/^[[:space:]]*"Id":[[:space:]]*"\([^"]*\)".*/\1/p' /usr/share/plasma/shells/olios-caelestia.desktop/metadata.json | head -n1)"
[[ "$PACKAGE_ID" == "olios-caelestia.desktop" ]] || die "Неожиданный Package ID: $PACKAGE_ID"

install -d -o "$TARGET_USER" -g "$(id -gn "$TARGET_USER")" -m 0755 "$USER_HOME/.config"
runuser -u "$TARGET_USER" -- env HOME="$USER_HOME" XDG_CONFIG_HOME="$USER_HOME/.config" \
    kwriteconfig6 --file plasmashellrc --group Shell --key ShellPackage "$PACKAGE_ID"
runuser -u "$TARGET_USER" -- env HOME="$USER_HOME" XDG_CONFIG_HOME="$USER_HOME/.config" \
    kwriteconfig6 --file kscreenlockerrc --group Greeter --key Theme --delete

SELECTED="$(runuser -u "$TARGET_USER" -- env HOME="$USER_HOME" XDG_CONFIG_HOME="$USER_HOME/.config" \
    kreadconfig6 --file plasmashellrc --group Shell --key ShellPackage)"
[[ "$SELECTED" == "$PACKAGE_ID" ]] || die "KDE ScreenLocker package selection did not persist."

log "KDE ScreenLocker greeter '$PACKAGE_ID' включён для '$TARGET_USER'."
log "Это меняет только экран блокировки; Plasma desktop shell/panels остаются прежними."
