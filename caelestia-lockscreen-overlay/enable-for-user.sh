#!/usr/bin/env bash
set -Eeuo pipefail

USER_NAME="${1:-}"
[[ -n "$USER_NAME" ]] || { echo "Usage: $0 <existing-non-root-user>" >&2; exit 2; }
[[ "$EUID" -eq 0 ]] || { echo "Run this helper as root." >&2; exit 1; }

PASSWD_ENTRY="$(getent passwd "$USER_NAME" || true)"
[[ -n "$PASSWD_ENTRY" ]] || { echo "User not found: $USER_NAME" >&2; exit 1; }

USER_UID="$(cut -d: -f3 <<<"$PASSWD_ENTRY")"
USER_HOME="$(cut -d: -f6 <<<"$PASSWD_ENTRY")"
[[ "$USER_UID" != "0" ]] || { echo "Refusing to configure the root account." >&2; exit 1; }
[[ -d "$USER_HOME" ]] || { echo "Home directory does not exist: $USER_HOME" >&2; exit 1; }
command -v kwriteconfig6 >/dev/null || { echo "kwriteconfig6 is missing; install KDE Frameworks kconfig." >&2; exit 1; }

install -d -o "$USER_NAME" -g "$(id -gn "$USER_NAME")" "$USER_HOME/.config"
runuser -u "$USER_NAME" -- env HOME="$USER_HOME" \
    kwriteconfig6 --file plasmashellrc --group Shell --key ShellPackage "olios-caelestia.desktop"

echo "OliOS Caelestia Lock Screen enabled for $USER_NAME."
echo "To return to Breeze: kwriteconfig6 --file plasmashellrc --group Shell --key ShellPackage --delete"
