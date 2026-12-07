#!/usr/bin/env bash
# Build and install a pacman-managed Russian Mayonnaise suite on Arch Linux.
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
        log "Сборка остановилась. Журнал: $LOG"
        log "Рабочие файлы оставлены для диагностики: $WORK"
    fi
}
trap cleanup EXIT

[[ $EUID -eq 0 ]] || die "Запусти скрипт от root (в arch-chroot это обычно уже root)."
[[ -f /etc/arch-release ]] || die "Этот установщик предназначен для Arch Linux и производных с pacman."
command -v pacman >/dev/null || die "pacman не найден."

if [[ "${OLIOS_MAYONNAISE_AUTO:-0}" != "1" ]]; then
    [[ -t 0 ]] || die "Нет интерактивного терминала. Для запуска из OliOS install.sh передай OLIOS_MAYONNAISE_AUTO=1."
    read -r -p "Установить Mayonnaise с русским интерфейсом? [Y/n] " answer
    case "${answer,,}" in
        n|no|н|нет) log "Установка Mayonnaise пропущена."; exit 0 ;;
    esac
fi

mkdir -p /var/log
exec > >(tee -a "$LOG") 2>&1

[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die "MAYONNAISE_JOBS должен быть положительным числом."
mkdir -p "$WORK"

log "Обновляю систему и устанавливаю инструменты сборки"
pacman -Syu --needed --noconfirm \
    base-devel git cmake ninja pkgconf python tar \
    sdl3 freetype2 ffmpeg glib2 gsettings-desktop-schemas \
    vulkan-headers shaderc fontconfig dbus hicolor-icon-theme xdg-utils

log "Загружаю русификатор из FOR-ME"
git clone --depth 1 "$REPO_OVERLAY" "$WORK/FOR-ME"
OVERLAY="$WORK/FOR-ME/mayonnaise-ru-overlay"
[[ -f "$OVERLAY/tools/apply-russian.py" ]] || die "В FOR-ME не найден apply-russian.py."
[[ -f "$OVERLAY/tools/translate-source.py" ]] || die "В FOR-ME не найден translate-source.py."

log "Загружаю закреплённую версию Mayonnaise"
mkdir -p "$WORK/upstream"
git -C "$WORK/upstream" init
git -C "$WORK/upstream" remote add origin "$UPSTREAM_REPO"
git -C "$WORK/upstream" fetch --depth 1 origin "$UPSTREAM_REV"
git -C "$WORK/upstream" checkout --detach FETCH_HEAD

log "Встраиваю перевод прямо в исходники приложений"
python3 "$OVERLAY/tools/apply-russian.py" "$WORK/upstream"
python3 "$OVERLAY/tools/translate-source.py" "$WORK/upstream"

log "Готовлю исходный архив для сборки Arch-пакета"
mkdir -p "$WORK/pkg"
tar -czf "$WORK/pkg/mayonnaise-src.tar.gz" --exclude="upstream/.git" -C "$WORK" upstream

cat > "$WORK/pkg/PKGBUILD" <<'PKG'
pkgname=mayonnaise-russian
pkgver=0.1.0.r29.g5489758
pkgrel=1
pkgdesc='Mayonnaise desktop applications with Russian UI for OliOS'
arch=('x86_64')
url='https://github.com/egely1337/mayonnaise'
license=('GPL-3.0-only' 'OFL-1.1')
depends=('sdl3' 'freetype2' 'fontconfig' 'dbus' 'hicolor-icon-theme'
         'xdg-utils' 'ffmpeg' 'glib2' 'gsettings-desktop-schemas')
makedepends=('cmake' 'ninja' 'pkgconf' 'vulkan-headers' 'shaderc')
optdepends=('vulkan-icd-loader: Vulkan renderer when supported by the GPU'
            'libpulse: audio controls in Mayo System Settings'
            'libva: VAAPI hardware video decoding')
source=('mayonnaise-src.tar.gz')
sha256sums=('SKIP')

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
  DESTDIR="$pkgdir" cmake --install "$srcdir/build"
  install -Dm644 "$srcdir/upstream/LICENSE.txt" \
    "$pkgdir/usr/share/licenses/$pkgname/LICENSE.txt"
  install -Dm644 "$srcdir/upstream/assets/fonts/Inter-LICENSE.txt" \
    "$pkgdir/usr/share/licenses/$pkgname/Inter-LICENSE.txt"
}
PKG

log "Собираю пакет от отдельного непривилегированного пользователя"
id "$BUILD_USER" >/dev/null 2>&1 && die "Временный пользователь $BUILD_USER уже существует."
useradd --system --user-group --create-home --home-dir "$WORK/home" --shell /bin/bash "$BUILD_USER"
BUILD_USER_CREATED=1
chown -R "$BUILD_USER:$BUILD_USER" "$WORK"
runuser -u "$BUILD_USER" -- env HOME="$WORK/home" MAYONNAISE_JOBS="$JOBS" \
    bash -c "cd '$WORK/pkg' && makepkg --noconfirm --cleanbuild"

shopt -s nullglob
packages=("$WORK/pkg"/mayonnaise-russian-*.pkg.tar.zst)
(("${#packages[@]}" == 1)) || die "Ожидался один Arch-пакет, найдено: ${#packages[@]}"

log "Устанавливаю собранный пакет через pacman"
install -d /var/cache/olios
install -m 0644 "${packages[0]}" /var/cache/olios/
pacman -U --needed --noconfirm "/var/cache/olios/$(basename "${packages[0]}")"

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database /usr/share/applications || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
fi

log "Mayonnaise с русским переводом установлена как pacman-пакет."
printf 'Приложения: finder, terminal, taskmanager, photos, video_player, systemsettings, calculator, music\n'
printf 'Пакет сохранён: /var/cache/olios/%s\n' "$(basename "${packages[0]}")"
printf 'Журнал: %s\n' "$LOG"
SUCCESS=1
