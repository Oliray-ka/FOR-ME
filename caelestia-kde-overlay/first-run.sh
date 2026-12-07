#!/usr/bin/env bash
# First-login Caelestia KDE setup for OliOS. Must run as the target desktop user.
set -Eeuo pipefail

UPSTREAM_REPO="https://github.com/caelestia-kde/caelestia.git"
UPSTREAM_REV="b6ec5e56e9ecc8c6b7fea44bb0b1c74265a3a259"
OVERLAY="/usr/share/olios/caelestia-lockscreen-overlay"
CHECKOUT="${XDG_DATA_HOME:-$HOME/.local/share}/olios/caelestia-kde"
AUTOSTART="$HOME/.config/autostart/olios-caelestia-first-run.desktop"

log() { printf '\n[OliOS / Caelestia KDE] %s\n' "$*"; }
die() { printf '\n[OliOS / Caelestia KDE] ERROR: %s\n' "$*" >&2; exit 1; }

[[ "$EUID" -ne 0 ]] || die "Не запускай Caelestia от root."
[[ "${XDG_SESSION_TYPE:-}" == "wayland" ]] || die "Нужен сеанс KDE Plasma на Wayland. Выйди и выбери Plasma (Wayland)."
[[ "${KDE_SESSION_VERSION:-}" == "6" ]] || die "Нужен KDE Plasma 6."
command -v git >/dev/null || die "git не установлен."
command -v sudo >/dev/null || die "sudo не найден; проверь права пользователя wheel."
[[ -f "$OVERLAY/metadata.json" && -f "$OVERLAY/contents/lockscreen/LockScreenConfig.qml" && -f "$OVERLAY/contents/lockscreen/components/ShellCall.qml" ]] || die "Не найден OliOS lockscreen overlay."

mkdir -p "$(dirname "$CHECKOUT")"
if [[ ! -d "$CHECKOUT/.git" ]]; then
    [[ ! -e "$CHECKOUT" ]] || die "$CHECKOUT уже существует, но это не Git checkout."
    log "Получаю закреплённую версию Caelestia KDE..."
    git init "$CHECKOUT"
    git -C "$CHECKOUT" remote add origin "$UPSTREAM_REPO"
    git -C "$CHECKOUT" fetch --depth 1 origin "$UPSTREAM_REV"
    git -C "$CHECKOUT" checkout --detach FETCH_HEAD
else
    log "Использую существующий checkout: $CHECKOUT"
    git -C "$CHECKOUT" checkout --detach "$UPSTREAM_REV"
fi

log "Загружаю необходимые upstream submodules..."
git -C "$CHECKOUT" submodule update --init --recursive --depth 1

GREETER="$CHECKOUT/src/kde/shells/caelestia.desktop"
[[ -d "$GREETER" ]] || die "В исходниках не найден KDE lockscreen: $GREETER"

log "Встраиваю OliOS Lock Screen в пакет Caelestia (сохраняем ID caelestia.desktop)..."
install -Dm644 "$OVERLAY/metadata.json" "$GREETER/metadata.json"
sed -i 's/"Id": "olios-caelestia.desktop"/"Id": "caelestia.desktop"/' "$GREETER/metadata.json"
install -Dm644 "$OVERLAY/contents/lockscreen/LockScreenConfig.qml" "$GREETER/contents/lockscreen/LockScreenConfig.qml"
install -Dm644 "$OVERLAY/contents/lockscreen/components/ShellCall.qml" "$GREETER/contents/lockscreen/components/ShellCall.qml"

log "Запускаю официальный интерактивный установщик Caelestia KDE."
log "Он устанавливает оболочку в пользовательский сеанс. В меню установщика проверь дополнительные приложения и SDDM; OliOS сохраняет rEFInd как загрузчик."
cd "$CHECKOUT"
set +e
bash scripts/setup.sh
status=$?
set -e

if (( status == 0 )); then
    rm -f "$AUTOSTART"
    log "Первичная настройка завершена. Автозапуск мастера отключён."
    log "Перезайди в Plasma, чтобы Caelestia Shell загрузилась полностью."
else
    log "Установщик завершился с кодом $status. Мастер останется доступен для повторного запуска:"
    log "  /usr/local/bin/olios-caelestia-first-run"
fi
exit "$status"
