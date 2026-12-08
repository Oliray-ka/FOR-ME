#!/usr/bin/env bash
# Build the Caelestia KDE greeter and its QML runtime modules as an Arch package.
# Deliberately excludes Caelestia's Quickshell desktop shell, panels, launcher and SDDM theme.
set -Eeuo pipefail

REPO_OVERLAY="https://github.com/Oliray-ka/FOR-ME.git"
UPSTREAM_REPO="https://github.com/caelestia-kde/caelestia.git"
UPSTREAM_REV="b6ec5e56e9ecc8c6b7fea44bb0b1c74265a3a259"
JOBS="${OLIOS_CAELESTIA_JOBS:-2}"
TARGET_USER="${OLIOS_LOCKSCREEN_USER:-}"
WORK="${OLIOS_CAELESTIA_WORKDIR:-/var/tmp/olios-caelestia-$$}"
BUILD_USER="olios-lock-build-$$"
LOG="/var/log/olios-caelestia-lockscreen-install.log"
BUILD_USER_CREATED=0
SUCCESS=0

log() { printf '\n[OliOS / Caelestia Lock Screen] %s\n' "$*"; }
die() { printf '\n[OliOS / Caelestia Lock Screen] ERROR: %s\n' "$*" >&2; exit 1; }

cleanup() {
    if (( BUILD_USER_CREATED )); then
        userdel -r "$BUILD_USER" >/dev/null 2>&1 || true
    fi
    if (( SUCCESS )); then
        rm -rf -- "$WORK"
    else
        log "Рабочие файлы сохранены для диагностики: $WORK"
        log "Журнал: $LOG"
    fi
}
trap cleanup EXIT

[[ "$EUID" -eq 0 ]] || die "Запусти установщик от root (в arch-chroot это обычно уже root)."
[[ -f /etc/arch-release ]] || die "Этот установщик предназначен для Arch Linux и производных с pacman."
command -v pacman >/dev/null || die "pacman не найден."
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die "OLIOS_CAELESTIA_JOBS должен быть положительным числом."

if [[ "${OLIOS_CAELESTIA_AUTO:-0}" != "1" ]]; then
    [[ -t 0 ]] || die "Нет интерактивного терминала. Передай OLIOS_CAELESTIA_AUTO=1 из основного установщика."
    read -r -p "Собрать и установить Caelestia Lock Screen для OliOS? [Y/n] " answer
    case "${answer,,}" in
        n|no|н|нет) log "Установка пропущена."; exit 0 ;;
    esac
fi

mkdir -p /var/log "$WORK"
exec > >(tee -a "$LOG") 2>&1

log "Устанавливаю зависимости сборки и runtime-модули KDE/Qt"
# Do not run -Syu here: the main OliOS installer owns system updates.
pacman -S --needed --noconfirm \
    base-devel git cmake ninja pkgconf extra-cmake-modules \
    qt6-base qt6-declarative qt6-wayland qt6-shadertools qt6-5compat qt6-tools qt6-svg \
    kglobalaccel kguiaddons kcoreaddons kconfig kwindowsystem networkmanager-qt pulseaudio-qt \
    libpipewire aubio libqalculate lm_sensors libx11 protobuf openssl libpulse \
    plasma-workspace plasma-desktop plasma5support libplasma kirigami kwin python fontconfig \
     ttf-jetbrains-mono-nerd ttf-material-symbols-variable

log "Загружаю закреплённую ревизию Caelestia KDE"
mkdir -p "$WORK/caelestia"
git -C "$WORK/caelestia" init
git -C "$WORK/caelestia" remote add origin "$UPSTREAM_REPO"
git -C "$WORK/caelestia" fetch --depth 1 origin "$UPSTREAM_REV"
git -C "$WORK/caelestia" checkout --detach FETCH_HEAD

log "Загружаю отдельный OliOS overlay"
git clone --depth 1 "$REPO_OVERLAY" "$WORK/FOR-ME"
OVERLAY="$WORK/FOR-ME/caelestia-lockscreen-overlay"
[[ -f "$OVERLAY/metadata.json" ]] || die "Не найден metadata.json в overlay."
[[ -f "$OVERLAY/contents/lockscreen/components/ShellCall.qml" ]] || die "Не найден ShellCall.qml в overlay."
[[ -x "$OVERLAY/bin/olios-caelestia-shell-ipc" ]] || die "Не найден IPC-адаптер."

log "Готовлю исходники и overlay для Arch-пакета"
mkdir -p "$WORK/pkg"
git -C "$WORK/caelestia" archive --format=tar --prefix=caelestia/ HEAD | gzip -n > "$WORK/pkg/caelestia-src.tar.gz"
tar -czf "$WORK/pkg/olios-lockscreen-overrides.tar.gz" \
    -C "$WORK/FOR-ME" \
    caelestia-lockscreen-overlay/metadata.json \
    caelestia-lockscreen-overlay/contents \
    caelestia-lockscreen-overlay/bin

cat > "$WORK/pkg/PKGBUILD" <<'PKG'
pkgname=olios-caelestia-lockscreen
pkgver=2.7.6
pkgrel=1
pkgdesc='Standalone Caelestia KDE lock screen package for OliOS'
arch=('x86_64')
url='https://github.com/caelestia-kde/caelestia'
license=('GPL-3.0-or-later' 'OFL-1.1')
depends=(
  'plasma-workspace' 'plasma-desktop' 'kscreenlocker' 'libplasma' 'plasma5support' 'kirigami' 'kwin'
  'qt6-base' 'qt6-declarative' 'qt6-wayland' 'qt6-svg' 'qt6-5compat'
  'kglobalaccel' 'kguiaddons' 'kcoreaddons' 'kconfig' 'kwindowsystem'
  'networkmanager-qt' 'pulseaudio-qt' 'libpipewire' 'libpulse' 'aubio'
  'libqalculate' 'lm_sensors' 'libx11' 'protobuf' 'openssl'
  'python' 'fontconfig'
  'ttf-jetbrains-mono-nerd' 'ttf-material-symbols-variable'
)
makedepends=(
  'base-devel' 'cmake' 'ninja' 'pkgconf' 'extra-cmake-modules'
  'qt6-base' 'qt6-declarative' 'qt6-wayland' 'qt6-shadertools'
  'kglobalaccel' 'kguiaddons' 'kcoreaddons' 'kconfig' 'kwindowsystem'
  'networkmanager-qt' 'pulseaudio-qt' 'libpipewire' 'aubio'
  'libqalculate' 'lm_sensors' 'libx11' 'protobuf' 'openssl'
)
source=('caelestia-src.tar.gz' 'olios-lockscreen-overrides.tar.gz')
sha256sums=('SKIP' 'SKIP')
options=(!debug)

prepare() {
  tar -xzf "$srcdir/olios-lockscreen-overrides.tar.gz" -C "$srcdir"
  local overlay="$srcdir/caelestia-lockscreen-overlay"
  local target="$srcdir/caelestia/src/kde/shells/caelestia.desktop"

  install -Dm644 "$overlay/metadata.json" "$target/metadata.json"
  install -Dm644 "$overlay/contents/lockscreen/LockScreenConfig.qml" \
    "$target/contents/lockscreen/LockScreenConfig.qml"
  install -Dm644 "$overlay/contents/lockscreen/components/ShellCall.qml" \
    "$target/contents/lockscreen/components/ShellCall.qml"
}

build() {
  cmake -S "$srcdir/caelestia/shell" -B "$srcdir/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr \
    "-DENABLE_MODULES=plugin;m3shapes" \
    -DINSTALL_BINDIR=bin \
    -DINSTALL_LIBDIR=lib/caelestia \
    -DINSTALL_DATADIR=share/caelestia \
    -DINSTALL_QMLDIR=lib/qt6/qml \
    -DCAELESTIA_PACKAGE=OFF
  cmake --build "$srcdir/build" --parallel "${OLIOS_CAELESTIA_JOBS:-2}"
}

package() {
  DESTDIR="$pkgdir" cmake --install "$srcdir/build"

  local source_shell="$srcdir/caelestia/src/kde/shells/caelestia.desktop"
  local target_shell="$pkgdir/usr/share/plasma/shells/olios-caelestia.desktop"

  install -d "$target_shell"
  cp -a "$source_shell/contents" "$target_shell/"
  install -Dm644 "$source_shell/metadata.json" "$target_shell/metadata.json"

  install -Dm755 "$srcdir/caelestia-lockscreen-overlay/bin/olios-caelestia-shell-ipc" \
    "$pkgdir/usr/bin/olios-caelestia-shell-ipc"
  install -Dm644 "$source_shell/contents/fonts/GoogleSansFlex.ttf" \
    "$pkgdir/usr/share/fonts/TTF/OliOS/GoogleSansFlex.ttf"
  install -Dm644 "$srcdir/caelestia/LICENSE" \
    "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
  install -Dm644 "$srcdir/caelestia/shell/assets/google-sans-flex/LICENSE" \
    "$pkgdir/usr/share/licenses/$pkgname/GoogleSansFlex-LICENSE"

  # M3Shapes headers/CMake export are build artifacts, not runtime lock-screen files.
  rm -rf "$pkgdir/usr/include/m3shapes" "$pkgdir/usr/lib/cmake/M3Shapes"

  [[ -f "$target_shell/metadata.json" ]]
  [[ -f "$target_shell/contents/lockscreen/LockScreenUi.qml" ]]
  [[ -f "$pkgdir/usr/lib/qt6/qml/Caelestia/Services/qmldir" ]]
  [[ -f "$pkgdir/usr/lib/qt6/qml/M3Shapes/qmldir" ]]
}
PKG


log "Собираю пакет от отдельного непривилегированного пользователя"
id "$BUILD_USER" >/dev/null 2>&1 && die "Временный пользователь $BUILD_USER уже существует."
useradd --system --user-group --create-home --home-dir "$WORK/home" --shell /bin/bash "$BUILD_USER"
BUILD_USER_CREATED=1
chown -R "$BUILD_USER:$BUILD_USER" "$WORK"
runuser -u "$BUILD_USER" -- env HOME="$WORK/home" OLIOS_CAELESTIA_JOBS="$JOBS" \
    bash -c "cd '$WORK/pkg' && makepkg --noconfirm --cleanbuild"

shopt -s nullglob
packages=("$WORK/pkg"/olios-caelestia-lockscreen-*.pkg.tar.zst)
selected_package=""
for candidate in "${packages[@]}"; do
    case "$(basename "$candidate")" in
        *-debug-*) continue ;;
    esac
    [[ -z "$selected_package" ]] || die "Создано несколько основных пакетов локскрина."
    selected_package="$candidate"
done
[[ -n "$selected_package" ]] || die "Arch-пакет локскрина не создан."

log "Устанавливаю пакет через pacman"
install -d /var/cache/olios
install -m 0644 "$selected_package" "/var/cache/olios/$(basename "$selected_package")"
pacman -U --needed --noconfirm "/var/cache/olios/$(basename "$selected_package")"

if command -v fc-cache >/dev/null 2>&1; then
    fc-cache -f >/dev/null 2>&1 || true
fi

log "Пакет lockscreen собран и установлен, но НЕ активирован самостоятельно."
log "KDE ShellPackage выбирает всю оболочку Plasma, а этот пакет содержит только экран блокировки."
log "Он будет подключён безопасно при установке полной Caelestia KDE через OliOS first-run."
log "Не запускай enable-for-user.sh: он намеренно откажется переключать Plasma на неполный пакет."

log "Caelestia Lock Screen overlay установлен как неактивный пакет. Полноценная оболочка Caelestia не устанавливалась."
printf 'Пакет: /var/cache/olios/%s\n' "$(basename "$selected_package")"
printf 'Журнал: %s\n' "$LOG"
SUCCESS=1
