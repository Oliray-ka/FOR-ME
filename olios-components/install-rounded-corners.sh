#!/usr/bin/env bash
# Build the pinned shader-based KWin Rounded Corners effect for OliOS.
# Install mode runs from the Arch ISO; --build-only/--rebuild run inside OliOS.
set -Eeuo pipefail
export LANG=C LC_ALL=C

REPOSITORY="https://github.com/matinlotfali/KDE-Rounded-Corners.git"
SOURCE_COMMIT="f6a0864e4fdb2ad237e53a7c96bee91cc7ad7c91"
SOURCE_DIR="/usr/local/share/olios/KDE-Rounded-Corners"
BUILD_DIR="/var/tmp/olios-rounded-corners-build"
SCRIPT_PATH="/usr/local/lib/olios/rebuild-kwin-rounded-corners.sh"
MARKER="/var/lib/olios/rounded-corners-rebuild-required"
SERVICE_NAME="olios-rounded-corners-rebuild.service"
HOOK_NAME="olios-kwin-rounded-corners.hook"
USERNAME="oliray"

log() { printf '[OliOS/RoundedCorners] %s\n' "$*"; }
die() { printf '[OliOS/RoundedCorners] ERROR: %s\n' "$*" >&2; exit 1; }

build_effect() {
    id "$USERNAME" >/dev/null 2>&1 || { log "Target account $USERNAME is missing."; return 1; }
    [[ -d "$SOURCE_DIR" ]] || { log "Pinned source directory is missing."; return 1; }
    rm -rf -- "$BUILD_DIR"
    install -d -m 0755 -o "$USERNAME" -g "$USERNAME" "$BUILD_DIR"
    log "Configuring the effect against the installed KWin version."
    if ! runuser -u "$USERNAME" -- cmake -S "$SOURCE_DIR" -B "$BUILD_DIR" -DCMAKE_BUILD_TYPE=Release; then
        return 1
    fi
    log "Compiling with two jobs at reduced scheduling priority."
    if ! runuser -u "$USERNAME" -- nice -n 10 cmake --build "$BUILD_DIR" --parallel 2; then
        return 1
    fi
    if ! cmake --install "$BUILD_DIR"; then
        return 1
    fi
    if ! find /usr/lib -type f -name 'kwin4_effect_shapecorners.so' -print -quit 2>/dev/null | grep -q .; then
        log "The effect module was not found after installation."
        return 1
    fi
    log "Rounded Corners module installed."
    return 0
}

case "\${1:-install}" in
    --build-only)
        build_effect || die "The initial Rounded Corners build failed."
        ;;
    --rebuild)
        if build_effect; then
            rm -f "$MARKER"
            log "KWin update rebuild completed."
        else
            log "Rebuild failed after a KWin update; disabling the effect to keep Plasma stable."
            if id "$USERNAME" >/dev/null 2>&1; then
                USER_HOME="$(getent passwd "$USERNAME" | cut -d: -f6)"
                runuser -u "$USERNAME" -- kwriteconfig6 --file "$USER_HOME/.config/kwinrc" \
                    --group Plugins --key kwin4_effect_shapecornersEnabled false || true
            fi
            rm -f "$MARKER"
            exit 0
        fi
        ;;
    install)
        TARGET_ROOT="\${2:-/mnt}"
        USERNAME="\${3:-oliray}"
        [[ "$EUID" -eq 0 ]] || die "Run this installer as root."
        [[ -d "$TARGET_ROOT/etc" && -d "$TARGET_ROOT/usr" ]] || die "Target root is not an installed OliOS system."
        command -v arch-chroot >/dev/null 2>&1 || die "arch-chroot is required."
        WORK_DIR="$(mktemp -d /tmp/olios-rounded-corners.XXXXXX)"
        trap 'rm -rf -- "$WORK_DIR"' EXIT

        log "Fetching pinned source revision $SOURCE_COMMIT."
        git clone --filter=blob:none --no-checkout "$REPOSITORY" "$WORK_DIR/source"
        git -C "$WORK_DIR/source" fetch --depth 1 origin "$SOURCE_COMMIT"
        git -C "$WORK_DIR/source" checkout --detach "$SOURCE_COMMIT"
        [[ "$(git -C "$WORK_DIR/source" rev-parse HEAD)" == "$SOURCE_COMMIT" ]] \
            || die "Rounded Corners source commit verification failed."

        install -d -m 0755 "$TARGET_ROOT/usr/local/share/olios" "$TARGET_ROOT/usr/local/lib/olios"
        rm -rf -- "$TARGET_ROOT$SOURCE_DIR"
        install -d -m 0755 "$TARGET_ROOT$SOURCE_DIR"
        cp -a "$WORK_DIR/source/." "$TARGET_ROOT$SOURCE_DIR/"
        install -m 0755 "$0" "$TARGET_ROOT$SCRIPT_PATH"

        log "Building the effect for the KWin version installed in OliOS."
        arch-chroot "$TARGET_ROOT" "$SCRIPT_PATH" --build-only

        install -d -m 0755 "$TARGET_ROOT/etc/pacman.d/hooks" "$TARGET_ROOT/etc/systemd/system" "$TARGET_ROOT/var/lib/olios"
        cat > "$TARGET_ROOT/etc/pacman.d/hooks/$HOOK_NAME" <<'HOOK'
[Trigger]
Operation = Upgrade
Type = Package
Target = kwin

[Action]
Description = Queue OliOS Rounded Corners rebuild after KWin update
When = PostTransaction
Exec = /usr/bin/touch /var/lib/olios/rounded-corners-rebuild-required
HOOK
        chmod 0644 "$TARGET_ROOT/etc/pacman.d/hooks/$HOOK_NAME"

        cat > "$TARGET_ROOT/etc/systemd/system/$SERVICE_NAME" <<'UNIT'
[Unit]
Description=Rebuild OliOS KWin Rounded Corners after a KWin update
ConditionPathExists=/var/lib/olios/rounded-corners-rebuild-required
After=local-fs.target
Before=graphical.target

[Service]
Type=oneshot
ExecStart=/usr/local/lib/olios/rebuild-kwin-rounded-corners.sh --rebuild
Nice=10
IOSchedulingClass=idle
IOSchedulingPriority=7
TimeoutStartSec=10min

[Install]
WantedBy=graphical.target
UNIT
        systemctl --root="$TARGET_ROOT" enable "$SERVICE_NAME"
        log "Installed the conditional one-shot KWin-upgrade rebuild hook; no resident watcher."
        ;;
    *)
        die "Unknown mode: \${1:-}"
        ;;
esac
