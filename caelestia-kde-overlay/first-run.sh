#!/usr/bin/env bash
# First-login Caelestia KDE setup for OliOS. Must run as the target desktop user.
set -Eeuo pipefail

UPSTREAM_REPO="https://github.com/caelestia-kde/caelestia.git"
UPSTREAM_REV="b6ec5e56e9ecc8c6b7fea44bb0b1c74265a3a259"
OVERLAY="/usr/share/olios/caelestia-lockscreen-overlay"
CHECKOUT="${XDG_DATA_HOME:-$HOME/.local/share}/olios/caelestia-kde"
AUTOSTART="$HOME/.config/autostart/olios-caelestia-first-run.desktop"
AUTOSTART_DISABLED="$AUTOSTART.disabled"
LOG="${XDG_STATE_HOME:-$HOME/.local/state}/olios/caelestia-first-run.log"

log() { printf '\n[OliOS / Caelestia KDE] %s\n' "$*"; }

disable_autostart() {
    if [[ -f "$AUTOSTART" ]]; then
        mv -f "$AUTOSTART" "$AUTOSTART_DISABLED" || true
        log "Автозапуск отключён после ошибки, чтобы не открывать это окно при каждом входе."
        log "После исправления причины повтори вручную: /usr/local/bin/olios-caelestia-first-run"
    fi
}

die() {
    printf '\n[OliOS / Caelestia KDE] ERROR: %s\n' "$*" >&2
    disable_autostart
    exit 1
}

on_error() {
    local status=$?
    printf '\n[OliOS / Caelestia KDE] ERROR: ошибка команды (код %s).\n' "$status" >&2
    disable_autostart
    exit "$status"
}
trap on_error ERR

[[ "$EUID" -ne 0 ]] || die "Не запускай Caelestia от root."
[[ "${XDG_SESSION_TYPE:-}" == "wayland" ]] || die "Нужен сеанс KDE Plasma на Wayland. На SDDM выбери сеанс Plasma (Wayland), затем повтори команду вручную."
[[ "${KDE_SESSION_VERSION:-}" == "6" ]] || die "Нужен KDE Plasma 6."
command -v git >/dev/null || die "git не установлен."
command -v sudo >/dev/null || die "sudo не найден; проверь права пользователя wheel."
[[ -f "$OVERLAY/metadata.json" && -f "$OVERLAY/contents/lockscreen/LockScreenConfig.qml" && -f "$OVERLAY/contents/lockscreen/components/ShellCall.qml" ]] || die "Не найден OliOS lockscreen overlay."
[[ -x /usr/bin/olios-caelestia-shell-ipc ]] || die "Не установлен IPC-адаптер OliOS."

mkdir -p "$(dirname "$CHECKOUT")" "$(dirname "$LOG")"
exec > >(tee -a "$LOG") 2>&1

# Keep first-login AUR builds from using every CPU core on OliOS hardware.
# New accounts normally have no per-user makepkg config; preserve any existing
# custom MAKEFLAGS rather than overwriting them.
if [[ ! -f "$HOME/.makepkg.conf" ]]; then
    cat > "$HOME/.makepkg.conf" <<'MAKEPKG'
# OliOS default: moderate memory usage during AUR builds.
MAKEFLAGS="-j2"
MAKEPKG
    chmod 600 "$HOME/.makepkg.conf"
elif ! grep -q '^[[:space:]]*MAKEFLAGS=' "$HOME/.makepkg.conf"; then
    printf '\n# OliOS default: moderate memory usage during AUR builds.\nMAKEFLAGS="-j2"\n' >> "$HOME/.makepkg.conf"
fi

if [[ ! -d "$CHECKOUT/.git" ]]; then
    [[ ! -e "$CHECKOUT" ]] || die "$CHECKOUT уже существует, но это не Git checkout."
    log "Получаю закреплённую версию Caelestia KDE..."
    git init "$CHECKOUT"
    git -C "$CHECKOUT" remote add origin "$UPSTREAM_REPO"
else
    remote="$(git -C "$CHECKOUT" remote get-url origin 2>/dev/null || true)"
    [[ "$remote" == "$UPSTREAM_REPO" ]] || die "В $CHECKOUT находится Git checkout с неожиданным origin: $remote"
fi

git -C "$CHECKOUT" fetch --depth 1 origin "$UPSTREAM_REV"
git -C "$CHECKOUT" checkout --detach FETCH_HEAD

log "Проверяю наличие официального установщика и этапа установки lockscreen..."
[[ -f "$CHECKOUT/scripts/setup.sh" ]] || die "В закреплённой версии не найден scripts/setup.sh."
[[ -f "$CHECKOUT/scripts/08-build-shell.sh" ]] || die "В закреплённой версии не найден scripts/08-build-shell.sh."
grep -Fq 'install_lockscreen_greeter' "$CHECKOUT/scripts/08-build-shell.sh" || die "Upstream setup больше не устанавливает Caelestia lockscreen ожидаемым способом."
grep -Fq 'ShellPackage' "$CHECKOUT/scripts/08-build-shell.sh" || die "Upstream setup не настраивает Plasma ShellPackage."

log "Загружаю необходимые upstream submodules..."
git -C "$CHECKOUT" submodule update --init --recursive --depth 1

GREETER="$CHECKOUT/src/kde/shells/caelestia.desktop"
[[ -d "$GREETER" ]] || die "В исходниках не найден KDE lockscreen: $GREETER"
[[ -f "$GREETER/contents/lockscreen/LockScreenConfig.qml" ]] || die "В upstream lockscreen не найден LockScreenConfig.qml."
[[ -f "$GREETER/contents/lockscreen/components/ShellCall.qml" ]] || die "В upstream lockscreen не найден ShellCall.qml."

log "Встраиваю OliOS Lock Screen в пакет Caelestia..."
install -Dm644 "$OVERLAY/metadata.json" "$GREETER/metadata.json"
sed -i 's/"Id": "olios-caelestia.desktop"/"Id": "caelestia.desktop"/' "$GREETER/metadata.json"
grep -Fq '"Id": "caelestia.desktop"' "$GREETER/metadata.json" || die "Не удалось установить правильный package ID lockscreen."
install -Dm644 "$OVERLAY/contents/lockscreen/LockScreenConfig.qml" "$GREETER/contents/lockscreen/LockScreenConfig.qml"
install -Dm644 "$OVERLAY/contents/lockscreen/components/ShellCall.qml" "$GREETER/contents/lockscreen/components/ShellCall.qml"
grep -Fq '/usr/bin/olios-caelestia-shell-ipc' "$GREETER/contents/lockscreen/components/ShellCall.qml" || die "OliOS ShellCall adapter не подключён."

log "Запускаю официальный интерактивный установщик Caelestia KDE."
log "Он установит полную оболочку, затем upstream установит этот lockscreen и выберет caelestia.desktop."
log "Проверь предлагаемые приложения и SDDM-настройки в мастере. rEFInd остаётся загрузчиком OliOS."
cd "$CHECKOUT"
SETUP_LOG="${XDG_STATE_HOME:-$HOME/.local/state}/olios/caelestia-setup.log"
mkdir -p "$(dirname "$SETUP_LOG")"
set +e
CAELESTIA_BUILD_JOBS="${CAELESTIA_BUILD_JOBS:-2}" MAKEFLAGS="${MAKEFLAGS:--j2}" CMAKE_BUILD_PARALLEL_LEVEL="${CMAKE_BUILD_PARALLEL_LEVEL:-2}" bash scripts/setup.sh 2>&1 | tee "$SETUP_LOG"
status=${PIPESTATUS[0]}
set -e

# The upstream TUI can exit from its welcome screen with status 0. Only its
# final success marker proves Runner completed all configured installation steps.
if (( status == 0 )) && ! grep -Fq '[installer] done (success)' "$SETUP_LOG"; then
    log "Мастер завершился без финального маркера успеха: возможно, ты вышел до установки."
    status=1
fi

if (( status == 0 )); then
    rm -f "$AUTOSTART" "$AUTOSTART_DISABLED"
    log "Официальный установщик завершился успешно. Автозапуск мастера отключён."
    log "Перезайди в Plasma, чтобы Caelestia Shell загрузилась полностью."

    # The upstream setup provisions yay. Install the selected OliOS browser
    # after the desktop is configured; failure here must not undo Caelestia.
    if command -v yay >/dev/null 2>&1; then
        log "Устанавливаю Thorium Browser из AUR..."
        if MAKEFLAGS="${MAKEFLAGS:--j2}" yay -S --needed --noconfirm thorium-browser-bin; then
            browser_desktop=""
            for candidate in thorium-browser.desktop org.chromium.Thorium.desktop; do
                if [[ -f "/usr/share/applications/$candidate" || -f "$HOME/.local/share/applications/$candidate" ]]; then
                    browser_desktop="$candidate"
                    break
                fi
            done
            if [[ -n "$browser_desktop" ]]; then
                xdg-settings set default-web-browser "$browser_desktop" >/dev/null 2>&1 || true
                for mime in x-scheme-handler/http x-scheme-handler/https text/html application/xhtml+xml; do
                    xdg-mime default "$browser_desktop" "$mime" >/dev/null 2>&1 || true
                done
                log "Thorium назначен браузером по умолчанию ($browser_desktop)."
            else
                log "WARNING: desktop-файл Thorium не найден; назначь браузер по умолчанию в настройках KDE."
            fi
            log "Thorium Browser установлен."
        else
            log "WARNING: Thorium Browser не установился автоматически. Повтори позже: yay -S thorium-browser-bin"
        fi
    else
        log "WARNING: yay не найден; Thorium можно установить после входа командой: yay -S thorium-browser-bin"
    fi
else
    if grep -Fq "This Plasma session still predates the last KWin/Qt upgrade." "$SETUP_LOG"; then
        log "Caelestia обновила системные библиотеки, но остановилась, чтобы не собирать KWin-плагин против старого сеанса."
        log "Выйди из Plasma и войди снова (или перезагрузи ПК). Мастер повторится при следующем входе."
    else
        if [[ -f "$AUTOSTART" ]]; then
            mv "$AUTOSTART" "$AUTOSTART_DISABLED" || true
        fi
        log "Установщик завершился с кодом $status."
        log "Автозапуск отключён, чтобы окно не открывалось при каждом входе."
        log "Журнал: $LOG"
        log "Для повторной попытки выполни: /usr/local/bin/olios-caelestia-first-run"
    fi
fi
exit "$status"
