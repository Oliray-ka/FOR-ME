#!/usr/bin/env bash
# Build and install the translated Mayonnaise suite as a native Arch package.
set -Eeuo pipefail

REPO_OVERLAY="https://github.com/Oliray-ka/FOR-ME.git"
UPSTREAM_REPO="https://github.com/egely1337/mayonnaise.git"
UPSTREAM_REV="9eccbfe2f4411ea8766305ef76eaa23afdd112be"
JOBS="${MAYONNAISE_JOBS:-2}"
WORK="${MAYONNAISE_WORKDIR:-/var/tmp/olios-mayonnaise-$$}"
BUILD_USER="mayo-build-$$"
LOG="/var/log/olios-mayonnaise-install.log"
BUILD_USER_CREATED=0
SUCCESS=0

log() { printf '\n[OliOS / Mayonnaise] %s\n' "$*"; }
die() { printf '\n[OliOS / Mayonnaise] ERROR: %s\n' "$*" >&2; exit 1; }

cleanup() {
    if (( BUILD_USER_CREATED )); then
        userdel -r "$BUILD_USER" >/dev/null 2>&1 || true
    fi
    if (( SUCCESS )); then
        rm -rf -- "$WORK"
    else
        log "Build stopped. Log: $LOG"
        log "Build files were kept for diagnosis: $WORK"
    fi
}
trap cleanup EXIT

[[ $EUID -eq 0 ]] || die "Run this script as root (arch-chroot already does this)."
[[ -f /etc/arch-release ]] || die "This installer requires Arch Linux or an Arch-based distribution with pacman."
command -v pacman >/dev/null || die "pacman was not found."

if [[ "${OLIOS_MAYONNAISE_AUTO:-0}" != "1" ]]; then
    [[ -t 0 ]] || die "No interactive terminal. Set OLIOS_MAYONNAISE_AUTO=1 when running from OliOS install.sh."
    read -r -p "Install the Mayonnaise Russian application suite? [Y/n] " answer
    case "${answer,,}" in
        n|no|н|нет) log "Mayonnaise installation skipped."; exit 0 ;;
    esac
fi

mkdir -p /var/log
exec > >(tee -a "$LOG") 2>&1

[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die "MAYONNAISE_JOBS must be a positive integer."
mkdir -p "$WORK"

log "Installing only the required build and runtime dependencies"
# Deliberately do not run -Syu here: the main OliOS installer owns system updates.
# The target Arch package database was populated by pacstrap in the live installer.
pacman -S --needed --noconfirm \
    base-devel git cmake ninja pkgconf python tar \
    sdl3 freetype2 ffmpeg glib2 gsettings-desktop-schemas \
    vulkan-headers shaderc fontconfig dbus hicolor-icon-theme xdg-utils

log "Downloading the Russian localization overlay from FOR-ME"
git clone --depth 1 "$REPO_OVERLAY" "$WORK/FOR-ME"
OVERLAY="$WORK/FOR-ME/mayonnaise-ru-overlay"
[[ -f "$OVERLAY/tools/apply-russian.py" ]] || die "apply-russian.py is missing from FOR-ME."
[[ -f "$OVERLAY/tools/translate-source.py" ]] || die "translate-source.py is missing from FOR-ME."

log "Downloading the pinned Mayonnaise revision"
mkdir -p "$WORK/upstream"
git -C "$WORK/upstream" init
git -C "$WORK/upstream" remote add origin "$UPSTREAM_REPO"
git -C "$WORK/upstream" fetch --depth 1 origin "$UPSTREAM_REV"
git -C "$WORK/upstream" checkout --detach FETCH_HEAD

log "Applying Russian translations to the application sources"
python3 "$OVERLAY/tools/apply-russian.py" "$WORK/upstream"
python3 "$OVERLAY/tools/translate-source.py" "$WORK/upstream"

log "Preparing the source archive"
mkdir -p "$WORK/pkg"
tar -czf "$WORK/pkg/mayonnaise-src.tar.gz" --exclude="upstream/.git" -C "$WORK" upstream

cat > "$WORK/pkg/PKGBUILD" <<'PKG'
pkgname=mayonnaise-russian
pkgver=0.1.0.r29.5489758
pkgrel=1
pkgdesc='Mayonnaise desktop applications with Russian UI for OliOS'
arch=('x86_64')
url='https://github.com/egely1337/mayonnaise'
license=('GPL-3.0-only' 'OFL-1.1')
depends=('glibc' 'gcc-libs' 'sdl3' 'freetype2' 'fontconfig' 'dbus'
         'hicolor-icon-theme' 'xdg-utils' 'ffmpeg' 'glib2'
         'gsettings-desktop-schemas')
makedepends=('cmake' 'ninja' 'pkgconf' 'vulkan-headers' 'shaderc')
optdepends=('vulkan-icd-loader: Vulkan renderer (OpenGL fallback is available)'
            'zenity: graphical file dialogs'
            'libva: VAAPI hardware video decoding')
source=('mayonnaise-src.tar.gz')
sha256sums=('SKIP')
options=(!debug)

build() {
  cmake -S "$srcdir/upstream" -B "$srcdir/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DMAYONNAISE_USE_SYSTEM_DEPS=ON \
    -DMAYONNAISE_BUILD_APPS=ON \
    -DMAYONNAISE_BUILD_TESTS=OFF \
    -DMAYONNAISE_VULKAN=ON
  cmake --build "$srcdir/build" --parallel "${MAYONNAISE_JOBS:-2}"
}

package() {
  for component in finder terminal taskmanager photos video_player systemsettings calculator music; do
    DESTDIR="$pkgdir" cmake --install "$srcdir/build" --component "$component"
  done
  install -Dm644 "$srcdir/upstream/LICENSE.txt" \
    "$pkgdir/usr/share/licenses/$pkgname/LICENSE.txt"
  install -Dm644 "$srcdir/upstream/assets/fonts/Inter-LICENSE.txt" \
    "$pkgdir/usr/share/licenses/$pkgname/Inter-LICENSE.txt"
}
PKG

log "Building the package as an unprivileged user"
id "$BUILD_USER" >/dev/null 2>&1 && die "Temporary build user $BUILD_USER already exists."
useradd --system --user-group --create-home --home-dir "$WORK/home" --shell /bin/bash "$BUILD_USER"
BUILD_USER_CREATED=1
chown -R "$BUILD_USER:$BUILD_USER" "$WORK"
runuser -u "$BUILD_USER" -- env HOME="$WORK/home" MAYONNAISE_JOBS="$JOBS" \
    bash -c "cd '$WORK/pkg' && makepkg --noconfirm --cleanbuild"

shopt -s nullglob
packages=("$WORK/pkg"/mayonnaise-russian-*.pkg.tar.zst)
selected_package=""
for candidate in "${packages[@]}"; do
    case "$(basename "$candidate")" in
        *-debug-*) continue ;;
    esac
    [[ -z "$selected_package" ]] || die "Multiple main Mayonnaise Arch packages were produced."
    selected_package="$candidate"
done
[[ -n "$selected_package" ]] || die "The mayonnaise-russian Arch package was not created."

log "Installing the package with pacman"
install -d /var/cache/olios
install -m 0644 "$selected_package" "/var/cache/olios/$(basename "$selected_package")"
pacman -U --needed --noconfirm "/var/cache/olios/$(basename "$selected_package")"

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database /usr/share/applications || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
fi

log "The localized Mayonnaise suite is installed as a pacman package."
printf 'Applications: finder, terminal, taskmanager, photos, video_player, systemsettings, calculator, music\n'
printf 'Package saved: /var/cache/olios/%s\n' "$(basename "$selected_package")"
printf 'Log: %s\n' "$LOG"
SUCCESS=1
