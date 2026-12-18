#!/usr/bin/env bash
# OliOS component orchestrator. Run as root from Arch ISO after pacstrap.
set -Eeuo pipefail
export LANG=C LC_ALL=C

REPO_RAW="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main"
TARGET_ROOT="${1:-/mnt}"
USERNAME="${2:-oliray}"
LOG_FILE="$TARGET_ROOT/var/log/olios-components.log"
WORK_DIR="$(mktemp -d /tmp/olios-components.XXXXXX)"
OPTIONAL_FAILED=0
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
if curl -fsSL --retry 3 "$REPO_RAW/olios-components/olios-caelestia-first-login.sh" -o "$FIRST_LOGIN"; then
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
    arch-chroot "$TARGET_ROOT" chown -R "$USERNAME:$USERNAME" "/home/$USERNAME/.config/autostart"
else
    warn "Caelestia setup could not be staged; Plasma remains available."
    OPTIONAL_FAILED=1
fi

log "Installing shader-based rounded window corners."
ROUNDED_HELPER="$WORK_DIR/install-rounded-corners.sh"
if curl -fsSL --retry 3 "$REPO_RAW/olios-components/install-rounded-corners.sh" -o "$ROUNDED_HELPER"; then
    chmod 0700 "$ROUNDED_HELPER"
    if ! bash "$ROUNDED_HELPER" install "$TARGET_ROOT" "$USERNAME"; then
        warn "Rounded Corners did not build; Plasma remains usable with native window corners. See $LOG_FILE."
    fi
else
    warn "Rounded Corners installer could not be downloaded; native Plasma corners remain enabled."
fi

if [[ "${OLIOS_INSTALL_MAYONNAISE:-1}" == "1" ]]; then
    log "Installing the Mayonnaise Russian application suite."
    MAYO_HELPER="$WORK_DIR/mayonnaise-install-from-live.sh"
    if ! curl -fsSL --retry 3 "$REPO_RAW/mayonnaise-ru-overlay/install-from-live.sh" -o "$MAYO_HELPER"; then
        warn "Mayonnaise installer could not be downloaded."
        OPTIONAL_FAILED=1
    else
        chmod 700 "$MAYO_HELPER"
        if ! OLIOS_MAYONNAISE_AUTO=1 MAYONNAISE_JOBS="${MAYONNAISE_JOBS:-2}" \
            bash "$MAYO_HELPER" "$TARGET_ROOT"; then
            warn "Mayonnaise did not finish. Details: $TARGET_ROOT/var/log/olios-mayonnaise-install.log"
            OPTIONAL_FAILED=1
        fi
    fi
fi

if [[ -x "$TARGET_ROOT/usr/bin/taskmanager" ]]; then
    log "Creating the Mayo Task Manager desktop entry and Ctrl+Shift+Esc shortcut."
    install -d -m 0755 "$TARGET_ROOT/usr/share/applications"
    cat > "$TARGET_ROOT/usr/share/applications/olios-task-manager.desktop" <<'TASKMANAGER'
[Desktop Entry]
Type=Application
Name=Диспетчер задач
GenericName=Монитор системы
Comment=Процессы, процессор, память, диск и сеть
Exec=taskmanager
TryExec=taskmanager
Icon=io.github.egely1337.Mayonnaise.TaskManager
Terminal=false
StartupNotify=true
Categories=System;Monitor;
X-KDE-Shortcuts=Ctrl+Shift+Esc
TASKMANAGER
    chmod 0644 "$TARGET_ROOT/usr/share/applications/olios-task-manager.desktop"
else
    warn "Mayonnaise Task Manager binary is missing; the Ctrl+Shift+Esc launcher was not created."
fi

if [[ "${OLIOS_INSTALL_BOTTLES:-1}" == "1" ]]; then
    log "Staging the checksum-verified Bottles Flatpak integration for first boot."
    BOTTLES_SHIM="$WORK_DIR/install-bottles-integration.sh"
    if curl -fsSL --retry 3 "$REPO_RAW/olios-components/install-bottles-integration.sh" -o "$BOTTLES_SHIM"; then
        install -d -m 0755 "$TARGET_ROOT/usr/local/lib/olios"
        install -m 0755 "$BOTTLES_SHIM" "$TARGET_ROOT/usr/local/lib/olios/install-bottles-integration.sh"

        # Flatpak's system helper needs the running system D-Bus. Running flatpak
        # inside arch-chroot is unreliable, so Flathub and Bottles are installed
        # by a retrying system unit after the first real boot.
        cat > "$TARGET_ROOT/usr/local/lib/olios/firstboot-flatpak.sh" <<'FIRSTBOOT'
#!/usr/bin/env bash
set -Eeuo pipefail
STATE_DIR=/var/lib/olios
DONE_FILE="$STATE_DIR/flatpak-desktop-apps-installed"
[[ -e "$DONE_FILE" ]] && exit 0
flatpak remote-add --if-not-exists --system flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --system --noninteractive -y flathub com.visualstudio.code
flatpak override --system --talk-name=org.freedesktop.Flatpak com.visualstudio.code
bash /usr/local/lib/olios/install-bottles-integration.sh
install -d -m 0755 "$STATE_DIR"
touch "$DONE_FILE"
FIRSTBOOT
        chmod 0755 "$TARGET_ROOT/usr/local/lib/olios/firstboot-flatpak.sh"

        install -d -m 0755 "$TARGET_ROOT/etc/systemd/system"
        cat > "$TARGET_ROOT/etc/systemd/system/olios-firstboot-flatpak.service" <<'UNIT'
[Unit]
Description=OliOS first-boot Flathub and Bottles setup
Wants=network-online.target dbus.service
After=network-online.target dbus.service
StartLimitIntervalSec=0

[Service]
Type=oneshot
ExecStart=/usr/local/lib/olios/firstboot-flatpak.sh
RemainAfterExit=yes
Restart=on-failure
RestartSec=60s
TimeoutStartSec=0

[Install]
WantedBy=multi-user.target
UNIT
        systemctl --root="$TARGET_ROOT" enable olios-firstboot-flatpak.service
    else
        warn "Bottles integration shim could not be downloaded; it can be installed manually after first boot."
    fi
fi

log "Installing only the paru AUR helper; no other AUR packages are installed automatically."
PARU_PKG="$WORK_DIR/paru-bin-PKGBUILD"
if curl -fsSL --retry 3 "$REPO_RAW/packages/paru-bin/PKGBUILD" -o "$PARU_PKG"; then
    install -d -m 0755 "$TARGET_ROOT/tmp/olios-paru-build"
    install -m 0644 "$PARU_PKG" "$TARGET_ROOT/tmp/olios-paru-build/PKGBUILD"
    if ! arch-chroot "$TARGET_ROOT" /bin/bash -s <<'PARU'
set -Eeuo pipefail
BUILD_USER="oliosbuild"
if ! id "$BUILD_USER" >/dev/null 2>&1; then
    useradd --create-home --system --shell /bin/bash "$BUILD_USER"
fi
chown -R "$BUILD_USER:$BUILD_USER" /tmp/olios-paru-build
runuser -u "$BUILD_USER" -- /bin/bash -lc 'cd /tmp/olios-paru-build && makepkg --noconfirm'
PACKAGE="$(find /tmp/olios-paru-build -maxdepth 1 -type f -name 'paru-bin-*.pkg.tar.*' ! -name '*.sig' -print -quit)"
[[ -n "$PACKAGE" ]] || { echo "paru package file was not created." >&2; exit 1; }
pacman -U --noconfirm "$PACKAGE"
rm -rf /tmp/olios-paru-build
userdel -r "$BUILD_USER" >/dev/null 2>&1 || true
PARU
    then
        warn "paru could not be built; AUR helper installation can be retried manually."
    fi
else
    warn "The reviewed paru PKGBUILD could not be downloaded."
fi

install -d -m 0755 "$TARGET_ROOT/etc/olios"
cat > "$TARGET_ROOT/etc/olios/aur-policy.txt" <<'POLICY'
OliOS AUR policy

paru is installed as an AUR helper. OliOS does not automatically install other
AUR packages. Read PKGBUILDs, verify sources and checksums, and review build
scripts before approving any AUR package.

Thorium M158.0.8127.41 AVX2 is installed from collaborator gz83's Linux beta release
as a checksum-pinned AppImage by the main installer. This is a beta build, not a
stable release from Alex313031/thorium. The outdated AUR M138 binary is not used,
and Firefox is not installed as a replacement.
POLICY

if (( OPTIONAL_FAILED )); then
    warn "Some optional desktop components did not finish. Core OliOS remains bootable; review $LOG_FILE and individual component logs."
fi
log "Component staging finished. Caelestia, rounded corners, Mayonnaise, VS Code and Bottles setup are staged."
exit 0
