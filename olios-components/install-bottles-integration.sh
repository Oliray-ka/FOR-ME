#!/usr/bin/env bash
# OliOS Bottles integration
# Installs the supported Bottles Flatpak and registers Windows installers/apps
# as native KDE/Dolphin file types. Run as root inside the installed OliOS
# system (or inside its arch-chroot) after creating the regular user.
#
# Usage:
#   bash install-bottles-integration.sh oliray
#
# This deliberately delegates Wine/Proton management to Bottles. It does not
# copy, fork, or vendor Bottles itself.

set -Eeuo pipefail
export LANG=C
export LC_ALL=C

USERNAME="\${1:-oliray}"
APP_ID="com.usebottles.bottles"
FLATHUB_URL="https://flathub.org/repo/flathub.flatpakrepo"

log()  { printf '[OliOS Bottles] %s\n' "$*"; }
die()  { printf '[OliOS Bottles] ERROR: %s\n' "$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || die "Run this installer as root."
[[ "$USERNAME" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid username: $USERNAME"
getent passwd "$USERNAME" >/dev/null || die "User '$USERNAME' does not exist. Create the OliOS user first."
command -v pacman >/dev/null 2>&1 || die "pacman was not found; this module targets Arch-based OliOS."
command -v flatpak >/dev/null 2>&1 || {
    log "Installing Flatpak from the configured Arch repositories."
    pacman -S --needed --noconfirm flatpak
}
command -v flatpak >/dev/null 2>&1 || die "Flatpak installation did not provide the flatpak command."

log "Installing MIME and desktop integration tools."
pacman -S --needed --noconfirm shared-mime-info desktop-file-utils

log "Configuring the system Flathub remote."
flatpak remote-add --if-not-exists --system flathub "$FLATHUB_URL"

if flatpak info --system "$APP_ID" >/dev/null 2>&1; then
    log "Bottles is already installed system-wide; keeping the existing installation."
else
    log "Installing the official Bottles Flatpak from Flathub."
    flatpak install --system --noninteractive flathub "$APP_ID"
fi

flatpak info --system "$APP_ID" >/dev/null 2>&1 || die "Bottles is not visible as a system Flatpak after installation."

log "Installing the OliOS EXE handler."
install -d -m 0755 /usr/local/bin
cat > /usr/local/bin/olios-exe-handler <<'HANDLER'
#!/usr/bin/env bash
set -Eeuo pipefail

APP_ID="com.usebottles.bottles"
FILE="\${1:-}"

if [[ -z "$FILE" ]]; then
    notify-send "OliOS" "No Windows application file was provided." 2>/dev/null || true
    exit 2
fi

if [[ ! -f "$FILE" ]]; then
    notify-send "OliOS" "The selected file does not exist." 2>/dev/null || true
    exit 2
fi

case "\${FILE,,}" in
    *.exe|*.msi|*.bat|*.cmd|*.lnk) ;;
    *)
        notify-send "OliOS" "This file type is not supported by the Windows application handler." 2>/dev/null || true
        exit 2
        ;;
esac

if ! command -v flatpak >/dev/null 2>&1 || ! flatpak info --system "$APP_ID" >/dev/null 2>&1; then
    notify-send "OliOS" "Bottles is not installed. Run the OliOS Bottles integration installer." 2>/dev/null || true
    exit 1
fi

# --file-forwarding grants the Flatpak access to this selected file through
# the document portal. The path is passed as one argument; spaces are safe.
exec flatpak run --file-forwarding "$APP_ID" --executable @@ "$FILE" @@
HANDLER
chmod 0755 /usr/local/bin/olios-exe-handler

log "Registering Windows executable and installer MIME types."
install -d -m 0755 /usr/share/mime/packages
cat > /usr/share/mime/packages/olios-windows-applications.xml <<'MIME'
<?xml version="1.0" encoding="UTF-8"?>
<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
  <mime-type type="application/x-olios-windows-executable">
    <comment>Windows application</comment>
    <sub-class-of type="application/x-msdownload"/>
    <glob pattern="*.exe" weight="90"/>
  </mime-type>
  <mime-type type="application/x-olios-windows-installer">
    <comment>Windows Installer package</comment>
    <sub-class-of type="application/x-msi"/>
    <glob pattern="*.msi" weight="90"/>
  </mime-type>
  <mime-type type="application/x-olios-windows-batch">
    <comment>Windows batch script</comment>
    <sub-class-of type="text/plain"/>
    <glob pattern="*.bat" weight="90"/>
    <glob pattern="*.cmd" weight="90"/>
  </mime-type>
  <mime-type type="application/x-olios-windows-shortcut">
    <comment>Windows shortcut</comment>
    <glob pattern="*.lnk" weight="90"/>
  </mime-type>
</mime-info>
MIME

log "Creating the KDE/Dolphin application entry."
install -d -m 0755 /usr/share/applications
cat > /usr/share/applications/olios-bottles-exe.desktop <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Run Windows Application
GenericName=Windows Compatibility
Comment=Open Windows applications and installers with Bottles
Exec=olios-exe-handler %f
Icon=com.usebottles.bottles
Terminal=false
StartupNotify=true
Categories=System;Emulator;
MimeType=application/x-olios-windows-executable;application/x-olios-windows-installer;application/x-olios-windows-batch;application/x-olios-windows-shortcut;
DESKTOP
chmod 0644 /usr/share/applications/olios-bottles-exe.desktop

log "Setting the system-wide default handler without changing unrelated MIME associations."
python3 - <<'PY'
from pathlib import Path

path = Path("/usr/share/applications/mimeapps.list")
managed = {
    "application/x-olios-windows-executable",
    "application/x-olios-windows-installer",
    "application/x-olios-windows-batch",
    "application/x-olios-windows-shortcut",
}
lines = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
start = next((i for i, line in enumerate(lines) if line.strip() == "[Default Applications]"), None)

if start is None:
    if lines and lines[-1].strip():
        lines.append("")
    lines.append("[Default Applications]")
    lines.extend(f"{mime}=olios-bottles-exe.desktop;" for mime in sorted(managed))
else:
    end = next(
        (i for i in range(start + 1, len(lines))
         if lines[i].strip().startswith("[") and lines[i].strip().endswith("]")),
        len(lines),
    )
    section = []
    seen = set()
    for line in lines[start + 1:end]:
        if "=" in line:
            key = line.split("=", 1)[0].strip()
            if key in managed:
                if key not in seen:
                    section.append(f"{key}=olios-bottles-exe.desktop;")
                    seen.add(key)
                continue
        section.append(line)
    section.extend(f"{mime}=olios-bottles-exe.desktop;" for mime in sorted(managed - seen))
    lines = lines[:start + 1] + section + lines[end:]

path.parent.mkdir(parents=True, exist_ok=True)
path.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8")
PY
log "Refreshing MIME and desktop databases."
update-mime-database /usr/share/mime
update-desktop-database /usr/share/applications

log "Verifying the integration."
test -x /usr/local/bin/olios-exe-handler
test -f /usr/share/applications/olios-bottles-exe.desktop
test -f /usr/share/mime/packages/olios-windows-applications.xml
flatpak info --system "$APP_ID" >/dev/null

log "Bottles is installed and the OliOS Windows-file handler is registered."
log "Double-clicking .exe/.msi/.bat/.cmd/.lnk files will open them through Bottles."
log "On first use, Bottles may ask you to create/select a bottle and download a runner."
log "No Windows application is guaranteed to work; compatibility depends on the program."
