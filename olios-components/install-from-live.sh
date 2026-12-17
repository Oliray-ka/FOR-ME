#!/usr/bin/env bash
# OliOS component orchestrator. Run as root from Arch ISO after pacstrap.
set -Eeuo pipefail
export LANG=C LC_ALL=C

REPO_RAW="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main"
TARGET_ROOT="${1:-/mnt}"
USERNAME="${2:-oliray}"
LOG_FILE="$TARGET_ROOT/var/log/olios-components.log"
WORK_DIR="$(mktemp -d /tmp/olios-components.XXXXXX)"
mkdir -p "$(dirname "$LOG_FILE")"
exec > >(tee -a "$LOG_FILE") 2>&1
trap 'rm -rf -- "$WORK_DIR"' EXIT

log()  { printf '\n[Components] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || die "Run this component installer as root."
[[ -d "$TARGET_ROOT/etc" && -d "$TARGET_ROOT/home/$USERNAME" ]] || die "Target root or user home was not found."
command -v arch-chroot >/dev/null 2>&1 || die "arch-chroot is missing."

# Caelestia's on-screen keyboard uses ydotoold and the kernel uinput device.
# Load the module at boot; the first-login service installs the session-scoped udev rule.
install -d -m 0755 "$TARGET_ROOT/etc/modules-load.d"
printf 'uinput\n' > "$TARGET_ROOT/etc/modules-load.d/olios-uinput.conf"
chmod 0644 "$TARGET_ROOT/etc/modules-load.d/olios-uinput.conf"

log "Preparing Caelestia KDE first-login setup."
FIRST_LOGIN="$WORK_DIR/olios-caelestia-first-login.sh"
curl -fsSL --retry 3 "$REPO_RAW/olios-components/olios-caelestia-first-login.sh" -o "$FIRST_LOGIN" \
    || die "Could not download the Caelestia first-login script."
install -d -m 0755 "$TARGET_ROOT/usr/local/lib/olios"
install -m 0755 "$FIRST_LOGIN" "$TARGET_ROOT/usr/local/lib/olios/caelestia-first-login.sh"
install -d -m 0755 "$TARGET_ROOT/home/$USERNAME/.config/autostart"
cat > "$TARGET_ROOT/home/$USERNAME/.config/autostart/olios-caelestia-first-login.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=OliOS Caelestia Setup
Comment=Build and configure the Caelestia KDE shell for OliOS
Exec=/usr/bin/bash /usr/local/lib/olios/caelestia-first-login.sh
Terminal=false
X-GNOME-Autostart-enabled=true
DESKTOP
chown -R "$USERNAME:$USERNAME" "$TARGET_ROOT/home/$USERNAME/.config/autostart"

log "Component staging finished. Caelestia KDE setup is prepared for first login."
exit 0
