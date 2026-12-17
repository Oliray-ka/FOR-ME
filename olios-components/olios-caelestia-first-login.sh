#!/usr/bin/env bash
# Runs once inside the user's Plasma 6 Wayland session. No AUR helper is used.
set -Eeuo pipefail
export LANG=C LC_ALL=C

CAELESTIA_COMMIT="f2c96d603adc5edd20a993570bbae74d614b5655"
CAELESTIA_TAG="v2.8.0"
BUNDLE_DIR="$HOME/.local/share/olios/caelestia-kde"
STATE_DIR="$HOME/.local/state/olios"
LOG_FILE="$STATE_DIR/caelestia-first-login.log"
DONE_FILE="$STATE_DIR/caelestia-first-login.done"
AUTOSTART_FILE="$HOME/.config/autostart/olios-caelestia-first-login.desktop"
mkdir -p "$STATE_DIR"
[[ -e "$DONE_FILE" ]] && exit 0
exec > >(tee -a "$LOG_FILE") 2>&1

log() { printf '\n[OliOS/Caelestia] %s\n' "$*"; }
notify() { command -v notify-send >/dev/null 2>&1 && notify-send "OliOS \u00b7 Caelestia" "$1" || true; }
on_error() {
    local status=$?
    printf '\n[OliOS/Caelestia] Setup failed (exit %s). Log: %s\n' "$status" "$LOG_FILE" >&2
    notify "Setup failed. The log is at ~/.local/state/olios/caelestia-first-login.log. It will retry at the next login."
    exit "$status"
}
trap on_error ERR

[[ "${XDG_SESSION_TYPE:-}" == "wayland" ]] || { log "Waiting for a Plasma Wayland session; got '${XDG_SESSION_TYPE:-unset}'."; exit 1; }
command -v kwriteconfig6 >/dev/null 2>&1 || { log "KDE session tools are not ready yet."; exit 1; }
command -v git >/dev/null 2>&1 || { log "git is missing."; exit 1; }

log "Waiting briefly for Plasma services to finish starting."
sleep 10

log "Fetching the pinned Caelestia KDE port and its declared submodules."
mkdir -p "$(dirname "$BUNDLE_DIR")"
if [[ ! -d "$BUNDLE_DIR/.git" ]]; then
    git clone --filter=blob:none https://github.com/caelestia-kde/caelestia.git "$BUNDLE_DIR"
fi
# Fetch the exact upstream release tag. The upstream build script accepts a
# prebuilt only for an exact release tag or the current main tip; pinning the
# tag keeps the source deterministic and lets it use its verified release asset.
git -C "$BUNDLE_DIR" fetch --depth 1 origin "refs/tags/$CAELESTIA_TAG:refs/tags/$CAELESTIA_TAG"
FETCHED_COMMIT="$(git -C "$BUNDLE_DIR" rev-parse "$CAELESTIA_TAG^{commit}")"
[[ "$FETCHED_COMMIT" == "$CAELESTIA_COMMIT" ]] || {
    log "The Caelestia release tag does not match the pinned commit; refusing to continue."
    exit 1
}
git -C "$BUNDLE_DIR" checkout --detach "$CAELESTIA_TAG"
git -C "$BUNDLE_DIR" submodule sync --recursive
git -C "$BUNDLE_DIR" submodule update --init --recursive --depth 1 --jobs 2

export BUNDLE_DIR
export BASE_DISTRO=arch
export CI=1 NONINTERACTIVE=1 CAELESTIA_SETUP_RUNNING=1 CAELESTIA_FRESH_INSTALL=1
export CONFIRM_ARG=--noconfirm
# Prefer upstream's compatible release artifact when available; the upstream script
# validates its shared-library dependencies and falls back to a local build if needed.
export CAELESTIA_BUILD_JOBS=2
export CMAKE_BUILD_PARALLEL_LEVEL=2
export APPLY_DARKLY=false
export INSTALL_KVANTUM=false
export INSTALL_FISH=true
export INSTALL_SDDM=false
export INSTALL_THUNAR=false
export INSTALL_VSCODE=false INSTALL_ZED=false
export INSTALL_SPICETIFY=false INSTALL_DISCORD=false INSTALL_TODOIST=false
export INSTALL_FIREFOX_THEME=false
export APPLY_LOCKSCREEN=true

# Install the optional Caelestia CAVA SDK through the upstream release verifier.
# Its GitHub release digest is resolved at download time; unverified archives are refused.
source "$BUNDLE_DIR/scripts/lib/privileges.sh"
source "$BUNDLE_DIR/scripts/lib/toolchain.sh"
if ! cava_sdk_installed; then
    log "Installing the verified CAVA SDK for the Caelestia audio visualizer."
    if install_cava_sdk arch; then
        log "CAVA SDK installed and verified."
    else
        log "CAVA SDK unavailable; Caelestia will build without the optional audio visualizer provider."
    fi
fi

log "Deploying the upstream KDE configuration and building the Caelestia shell (two jobs max)."
bash "$BUNDLE_DIR/scripts/02a-submodules.sh"
bash "$BUNDLE_DIR/scripts/03-deploy-configs.sh"
bash "$BUNDLE_DIR/scripts/03a-wallpapers.sh"
bash "$BUNDLE_DIR/scripts/04-deploy-kde.sh"
bash "$BUNDLE_DIR/scripts/08-build-shell.sh"
# Services include ydotool/uinput and Quick Share (Avahi/firewall). These are
# best-effort system integrations; they must not prevent the desktop shell starting.
if ! bash "$BUNDLE_DIR/scripts/06-services.sh"; then
    log "Some optional input or Quick Share services could not be configured. See the log above."
    notify "Caelestia opened with optional input/Quick Share services unavailable."
fi
bash "$BUNDLE_DIR/scripts/09-system-tweaks.sh"
bash "$BUNDLE_DIR/scripts/10-autostart.sh"

log "Applying OliOS cursor defaults and Russian Mayonnaise locale."
kwriteconfig6 --file kcminputrc --group Mouse --key cursorTheme breeze_cursors
kwriteconfig6 --file kcminputrc --group Mouse --key cursorSize 24
# Enable the shader-based rounded-corners effect only when its module was installed.
ROUNDED_CORNER_PLUGIN="$(find /usr/lib -type f -name 'kwin4_effect_shapecorners.so' -print -quit 2>/dev/null || true)"
if [[ -n "$ROUNDED_CORNER_PLUGIN" ]]; then
    kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_shapecornersEnabled true
    kwriteconfig6 --file kwinrc --group Round-Corners --key Size 36
    kwriteconfig6 --file kwinrc --group Round-Corners --key InactiveCornerRadius 34
    kwriteconfig6 --file kwinrc --group Round-Corners --key UseSquircleShape true
    kwriteconfig6 --file kwinrc --group Round-Corners --key AnimationDuration 180
    log "Rounded Corners enabled with 36 px active / 34 px inactive squircle corners."
else
    log "Rounded Corners module is not installed; keeping native KWin corners."
fi

for gtk_version in 3.0 4.0; do
    gtk_settings="$HOME/.config/gtk-$gtk_version/settings.ini"
    install -d -m 0755 "$(dirname "$gtk_settings")"
    kwriteconfig6 --file "$gtk_settings" --group Settings --key gtk-cursor-theme-name breeze_cursors
    kwriteconfig6 --file "$gtk_settings" --group Settings --key gtk-cursor-theme-size 24
done
install -d -m 0755 "$HOME/.config/environment.d"
printf 'MAYO_LANGUAGE=ru\n' > "$HOME/.config/environment.d/50-olios-mayonnaise.conf"
export MAYO_LANGUAGE=ru
systemctl --user import-environment MAYO_LANGUAGE || true
dbus-update-activation-environment --systemd MAYO_LANGUAGE 2>/dev/null || true

# Use host Bash in the VS Code Flatpak terminal so Python and PlatformIO are available.
VSCODE_SETTINGS="$HOME/.var/app/com.visualstudio.code/config/Code/User/settings.json"
if [[ ! -e "$VSCODE_SETTINGS" ]]; then
    install -d -m 0755 "$(dirname "$VSCODE_SETTINGS")"
    cat > "$VSCODE_SETTINGS" <<'VSCODE'
{
    "terminal.integrated.defaultProfile.linux": "bash (Host)",
    "terminal.integrated.profiles.linux": {
        "bash (Host)": {
            "path": "/usr/bin/flatpak-spawn",
            "args": ["--host", "--env=TERM=xterm-256color", "bash"],
            "icon": "terminal-bash",
            "overrideName": true
        }
    }
}
VSCODE
fi


# OliOS has 8 GiB of RAM and no physical performance benchmark for this GPU/desktop.
# Keep Caelestia animations, but disable expensive background blur by default.
# The user can enable blur later in Caelestia after checking real-world performance.
CONFIG_FILE="$HOME/.config/caelestia/shell.json"
install -d -m 0755 "$(dirname "$CONFIG_FILE")"
CONFIG_TMP="$(mktemp "$(dirname "$CONFIG_FILE")/shell.json.XXXXXX")"
if [[ -f "$CONFIG_FILE" ]]; then
    jq '.appearance.blur = false
        | .appearance.blurMask = false
        | .overview.enableOverviewBlur = false
        | .overview.disableWallpaperBlur = true
        | .lock.blurWallpaper = false' "$CONFIG_FILE" > "$CONFIG_TMP"
else
    jq -n '{appearance:{blur:false,blurMask:false},overview:{enableOverviewBlur:false,disableWallpaperBlur:true},lock:{blurWallpaper:false}}' > "$CONFIG_TMP"
fi
chmod 0644 "$CONFIG_TMP"
mv -f "$CONFIG_TMP" "$CONFIG_FILE"
kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled false
qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true

# Upstream requests a negative nice value, which can fail for a normal user manager.
# Keep the shell at the normal scheduler priority on OliOS.
install -d -m 0755 "$HOME/.config/systemd/user/caelestia-shell.service.d"
cat > "$HOME/.config/systemd/user/caelestia-shell.service.d/10-olios-performance.conf" <<'OVERRIDE'
[Service]
Nice=0
OVERRIDE

log "Starting the Caelestia shell in the existing Plasma/KWin session."
systemctl --user daemon-reload
systemctl --user start caelestia-shell.service

touch "$DONE_FILE"
rm -f "$AUTOSTART_FILE"
notify "Caelestia KDE is installed and running. Plasma/KWin remains the compositor; no Hyprland session was installed."
log "Caelestia KDE setup completed successfully."
exit 0
