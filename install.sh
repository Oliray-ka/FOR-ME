#!/usr/bin/env bash
# OLIOS-INSTALLER-FIX: 2026-12-09 — external ESP support and interactive stdin safety.
# OliOS one-command installer for the official Arch Linux ISO.
# Run: curl -fL --retry 3 https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/install.sh -o /tmp/olios-install.sh && bash /tmp/olios-install.sh
set -Eeuo pipefail

OLIOS_VERSION="0.1.1"
REPO_RAW="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main"
REFIND_GLASSY_REV="dcf38ccca2d4503dcd632549347e5a1ecdf8c100"
ESP_GUID="c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
MNT="/mnt"
ESP_MNT="/mnt/efi"
LOG_FILE="/var/log/olios-install.log"
WORK_DIR=""
DRY_RUN=0
TARGET_MOUNTED_BY_SCRIPT=0
KEEP_TARGET_MOUNTS=0

cleanup_target_mounts() {
    if (( TARGET_MOUNTED_BY_SCRIPT )); then
        if mountpoint -q "$MNT"; then
            umount -R "$MNT" || warn "Не удалось автоматически размонтировать /mnt. Выполни: umount -R /mnt"
        fi
        TARGET_MOUNTED_BY_SCRIPT=0
    fi
}

on_exit() {
    local status=$?
    if (( ! KEEP_TARGET_MOUNTS )); then
        cleanup_target_mounts
    fi
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        rm -rf "$WORK_DIR"
    fi
    return "$status"
}
trap on_exit EXIT

log()  { printf '\n[OliOS] %s\n' "$*"; }
ok()   { printf '\n[OliOS OK] %s\n' "$*"; }
warn() { printf '\n[OliOS WARNING] %s\n' "$*" >&2; }
die()  { printf '\n[OliOS ERROR] %s\n' "$*" >&2; exit 1; }

on_error() {
    local status=$?
    printf '\n[OliOS] Установка прервана (код %s). Журнал: %s\n' "$status" "$LOG_FILE" >&2
    printf '[OliOS] Другие разделы автоматически не очищались.\n' >&2
    exit "$status"
}
trap on_error ERR

usage() {
    cat <<'HELP'
OliOS installer

Запуск из официального Arch Linux ISO:
  curl -fL --retry 3 https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/install.sh -o /tmp/olios-install.sh && bash /tmp/olios-install.sh

Опции:
  --dry-run   Проверить окружение и выбрать разделы, ничего не форматировать.
  --help      Показать эту справку.

Переменные окружения (необязательно):
  OLIOS_TARGET_PARTITION=/dev/nvme0n1pX
  OLIOS_ESP_PARTITION=/dev/nvme0n1pY
  OLIOS_USERNAME=oli
  OLIOS_INSTALL_MAYONNAISE=1
  OLIOS_INSTALL_CAELESTIA_LOCKSCREEN=1
  OLIOS_INSTALL_CAELESTIA_KDE=1

Скрипт не переразмечает диск. Он форматирует только выбранный
раздел OliOS и не форматирует EFI System Partition Windows.
HELP
}

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --help|-h) usage; exit 0 ;;
        *) die "Неизвестный параметр: $arg" ;;
    esac
done

[[ "$EUID" -eq 0 ]] || die "Запусти установщик из Arch ISO от root."
[[ -f /etc/arch-release ]] || die "Это не Arch Linux Live. Загрузи официальный Arch ISO."
[[ -d /sys/firmware/efi ]] || die "Система загружена не в UEFI-режиме. Перезагрузи Arch ISO в UEFI."
[[ -x /usr/bin/pacman ]] || die "pacman was not found."
[[ -t 0 ]] || die "Interactive stdin is required. Do not pipe this script into bash; run it from a file or use bash <(curl ...)."

mkdir -p /var/log
exec > >(tee -a "$LOG_FILE") 2>&1

log "OliOS installer v$OLIOS_VERSION"
log "Checking UEFI, network connectivity, and required tools."

mkdir -p /sys/firmware/efi/efivars
if ! mountpoint -q /sys/firmware/efi/efivars; then
    mount -t efivarfs efivarfs /sys/firmware/efi/efivars || die "Не удалось подключить efivarfs; управление UEFI-записями недоступно."
fi
EFIVARS_OPTIONS="$(findmnt -rn -o OPTIONS /sys/firmware/efi/efivars 2>/dev/null || true)"
[[ ",$EFIVARS_OPTIONS," == *,rw,* ]] || die "UEFI NVRAM смонтирована только для чтения; не буду устанавливать систему без возможности проверить загрузочную запись."
efibootmgr -v >/tmp/olios-efiboot-preflight.txt 2>&1 || die "efibootmgr не может прочитать UEFI NVRAM."
grep -q '^BootCurrent: ' /tmp/olios-efiboot-preflight.txt || die "UEFI не сообщает BootCurrent; установка загрузчика будет небезопасна."
grep -q '^BootOrder: ' /tmp/olios-efiboot-preflight.txt || die "UEFI не сообщает BootOrder; остановка до форматирования."

for var in /sys/firmware/efi/efivars/SecureBoot-*; do
    [[ -f "$var" ]] || continue
    secure_boot="$(od -An -t u1 -j4 -N1 "$var" 2>/dev/null | tr -d ' ')"
    [[ "$secure_boot" != "1" ]] || die "Secure Boot включён. Отключи Secure Boot в BIOS/UEFI и снова запусти установщик."
    break
done

timedatectl set-ntp true >/dev/null 2>&1 || true
for attempt in {1..15}; do
    if [[ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null || true)" == "yes" ]]; then
        break
    fi
    sleep 1
done
log "Live environment time: $(date -Is)"
curl -fsSI --retry 2 --retry-delay 2 --connect-timeout 8 --max-time 30 https://archlinux.org/ >/dev/null \
    || die "Не удалось подключиться к archlinux.org. Проверь интернет и дату/время в Live-среде."

log "Installing tools required for safe partition discovery."
pacman -Syu --needed --noconfirm archlinux-keyring jq efibootmgr dosfstools e2fsprogs ntfs-3g curl git rsync

# Enable multilib in the temporary Live environment so pacstrap can install
# 32-bit Mesa/Vulkan libraries for gaming.
if ! grep -q '^\[multilib\]' /etc/pacman.conf; then
    cat >> /etc/pacman.conf <<'MULTILIB'
 
[multilib]
Include = /etc/pacman.d/mirrorlist
MULTILIB
fi
grep -q '^\[multilib\]' /etc/pacman.conf || die "Не удалось включить multilib."
# The new multilib database did not exist during the initial Live update.
# Sync it now, before resolving lib32-* packages and before any disk operation.
pacman -Sy --noconfirm || die "Не удалось обновить базы пакетов multilib."

PACKAGES=(
    base linux linux-firmware intel-ucode linux-headers
    base-devel sudo git curl wget rsync ca-certificates python desktop-file-utils
    networkmanager iwd
    plasma-meta plasma-workspace discover sddm sddm-kcm konsole
    qt6-wayland xorg-xwayland qt6-imageformats
    refind efibootmgr dosfstools e2fsprogs ntfs-3g
    flatpak zram-generator
    pipewire pipewire-alsa pipewire-pulse pipewire-jack wireplumber pavucontrol
    bluez bluez-utils cups avahi
    mesa libva vulkan-radeon vulkan-icd-loader lib32-mesa lib32-libva lib32-vulkan-radeon lib32-vulkan-icd-loader
    vulkan-intel lib32-vulkan-intel xf86-video-amdgpu intel-media-driver
    xdg-utils xdg-user-dirs
    noto-fonts noto-fonts-cjk noto-fonts-emoji tzdata
    ttf-jetbrains-mono-nerd ttf-material-symbols-variable
    cmake ninja pkgconf extra-cmake-modules qt6-tools
    qt6-base qt6-declarative qt6-shadertools qt6-svg qt6-5compat qt6-multimedia
    kglobalaccel kglobalacceld kguiaddons kcoreaddons kconfig kwindowsystem
    kpipewire krunner baloo networkmanager-qt pulseaudio-qt libpipewire
    aubio libqalculate lm_sensors fftw libx11 protobuf openssl libpulse
    libsecret ksshaskpass wl-clipboard cliphist inotify-tools trash-cli jq
    power-profiles-daemon ffmpeg sdl3 shaderc fontconfig
)
log "Checking availability of all OliOS packages in the configured Arch repositories."
pacman -Sp --print-format "%n" -- "${PACKAGES[@]}" > /tmp/olios-package-plan.txt \
    || die "Не удалось разрешить полный список пакетов. Целевой раздел ещё не форматировался."
PACKAGE_COUNT="$(wc -l < /tmp/olios-package-plan.txt | tr -d '[:space:]')"
(( PACKAGE_COUNT > 0 )) || die "Arch вернул пустой план пакетов."
log "OliOS package plan resolved: $PACKAGE_COUNT packages."

PART_JSON="$(lsblk -J -b -o PATH,TYPE,SIZE,FSTYPE,PARTTYPE,LABEL,PARTLABEL,PKNAME)"
mapfile -t PART_ROWS < <(
    jq -r '.. | objects | select(.type == "part") |
      [.path, (.size|tostring), (.fstype // "-"), (.parttype // "-"),
       (.label // "-"), (.partlabel // "-"), (.pkname // "-")] | @tsv' <<<"$PART_JSON"
)
(( ${#PART_ROWS[@]} > 0 )) || die "Не удалось получить список разделов через lsblk."

is_partition() {
    [[ -b "$1" ]] && [[ "$(lsblk -dnro TYPE "$1" 2>/dev/null | tr -d '[:space:]')" == "part" ]]
}

partition_is_mounted() {
    local wanted source resolved
    wanted="$(readlink -f "$1")"
    while IFS= read -r source; do
        [[ -n "$source" ]] || continue
        # Btrfs sources may be rendered as /dev/…[/subvolume].
        source="${source%%\[*}"
        resolved="$(readlink -f "$source" 2>/dev/null || true)"
        [[ -n "$resolved" && "$resolved" == "$wanted" ]] && return 0
    done < <(findmnt -rn -o SOURCE 2>/dev/null || true)
    return 1
}

log "Current disk layout. No disk changes have been made."
lsblk -o NAME,PATH,SIZE,TYPE,FSTYPE,PARTTYPE,LABEL,PARTLABEL,MODEL,MOUNTPOINTS

TARGET=""
if [[ -n "${OLIOS_TARGET_PARTITION:-}" ]]; then
    TARGET="$(readlink -f "$OLIOS_TARGET_PARTITION")"
    is_partition "$TARGET" || die "OLIOS_TARGET_PARTITION должен указывать на существующий раздел, а не на весь диск."
else
    TARGET_CANDIDATES=()
    for row in "${PART_ROWS[@]}"; do
        IFS=$'\t' read -r p size fs ptype label partlabel pkname <<<"$row"
        [[ "${ptype,,}" != "$ESP_GUID" ]] || continue
        case "${fs,,}" in vfat|fat|fat16|fat32|swap) continue ;; esac
        (( size >= 75*1024*1024*1024 && size <= 100*1024*1024*1024 )) || continue
        partition_is_mounted "$p" && continue
        TARGET_CANDIDATES+=("$p")
    done

    if (( ${#TARGET_CANDIDATES[@]} == 1 )); then
        TARGET="${TARGET_CANDIDATES[0]}"
        log "Found the only partition in the expected size range (~87.45 GB): $TARGET"
    elif (( ${#TARGET_CANDIDATES[@]} > 1 )); then
        log "Multiple partitions match the expected size. Select the reserved OliOS partition."
        for i in "${!TARGET_CANDIDATES[@]}"; do
            p="${TARGET_CANDIDATES[$i]}"
            printf '  %s) %s  %s  %s\n' "$((i+1))" "$p" "$(lsblk -dnro SIZE "$p")" "$(lsblk -dnro FSTYPE "$p")"
        done
        read -r -p "Номер раздела OliOS: " choice
        [[ "$choice" =~ ^[0-9]+$ ]] || die "Неверный номер раздела."
        (( choice >= 1 && choice <= ${#TARGET_CANDIDATES[@]} )) || die "Номер раздела вне списка."
        TARGET="${TARGET_CANDIDATES[$((choice-1))]}"
    else
        die "Не найден раздел размером 75–100 GiB. Проверь lsblk и запусти с OLIOS_TARGET_PARTITION=/dev/..."
    fi
fi

TARGET="$(readlink -f "$TARGET")"
is_partition "$TARGET" || die "Выбранный объект не является разделом: $TARGET"
TARGET_TYPE="$(lsblk -dnro PARTTYPE "$TARGET" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
[[ "$TARGET_TYPE" != "$ESP_GUID" ]] || die "Нельзя использовать EFI System Partition как корневой раздел OliOS."
TARGET_FS="$(lsblk -dnro FSTYPE "$TARGET" | tr -d '[:space:]')"
case "${TARGET_FS,,}" in vfat|fat|fat16|fat32|swap) die "Выбранный раздел имеет неподходящую файловую систему: $TARGET_FS" ;; esac
TARGET_SIZE_BYTES="$(lsblk -dnro SIZE -b "$TARGET" | tr -d '[:space:]')"
[[ "$TARGET_SIZE_BYTES" =~ ^[0-9]+$ ]] || die "Не удалось определить точный размер $TARGET."
(( TARGET_SIZE_BYTES >= 75*1024*1024*1024 && TARGET_SIZE_BYTES <= 100*1024*1024*1024 )) || die "Для этой приватной установки ожидается отдельный раздел 75–100 GiB (~87,45 GB). Размер $TARGET выходит за безопасный диапазон."
partition_is_mounted "$TARGET" && die "Раздел $TARGET уже смонтирован. Размонтируй его и повтори запуск."

DISK_NAME="$(lsblk -dnro PKNAME "$TARGET" | tr -d '[:space:]')"
[[ -n "$DISK_NAME" ]] || die "Не удалось определить физический диск для $TARGET."
DISK="/dev/$DISK_NAME"
[[ "$(lsblk -dnro PTTYPE "$DISK" | tr -d '[:space:]')" == "gpt" ]] || die "Диск $DISK не использует GPT. Установщик не будет менять таблицу разделов."
[[ "$(lsblk -dnro RM "$DISK" | tr -d '[:space:]')" == "0" ]] || die "Выбран съёмный диск. Установка на USB/съёмные диски заблокирована."
[[ "$(lsblk -dnro TRAN "$DISK" | tr -d '[:space:]')" != "usb" ]] || die "Выбран USB-диск, а не внутренний NVMe/SATA-диск."

DISK_MODEL="$(lsblk -dnro MODEL "$DISK" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
TARGET_SIZE="$(lsblk -dnro SIZE "$TARGET" | tr -d '[:space:]')"

log "Discovering an existing EFI System Partition (ESP)."
ESP_SAME_DISK=()
ESP_OTHER_DISK=()

esp_has_windows_bootloader() {
    local esp="$1" mounted_at temp_dir found=1
    mounted_at="$(findmnt -rn -S "$esp" -o TARGET 2>/dev/null | head -n1 || true)"
    if [[ -n "$mounted_at" ]]; then
        [[ -f "$mounted_at/EFI/Microsoft/Boot/bootmgfw.efi" ]]
        return $?
    fi
    temp_dir="$(mktemp -d /run/olios-esp-check.XXXXXX)"
    if mount -t vfat -o ro "$esp" "$temp_dir" 2>/dev/null; then
        [[ -f "$temp_dir/EFI/Microsoft/Boot/bootmgfw.efi" ]] && found=0
        umount "$temp_dir" || true
    fi
    rmdir "$temp_dir" 2>/dev/null || true
    return "$found"
}

for row in "${PART_ROWS[@]}"; do
    IFS=$'\t' read -r p size fs ptype label partlabel pkname <<<"$row"
    [[ "${ptype,,}" == "$ESP_GUID" ]] || continue
    [[ "${fs,,}" == "vfat" ]] || continue
    partition_is_mounted "$p" && continue
    if esp_has_windows_bootloader "$p"; then
        if [[ "$pkname" == "$DISK_NAME" ]]; then
            ESP_SAME_DISK+=("$p")
        else
            ESP_OTHER_DISK+=("$p")
        fi
    fi
done

ESP_CANDIDATES=()
if (( ${#ESP_SAME_DISK[@]} > 0 )); then
    ESP_CANDIDATES=("${ESP_SAME_DISK[@]}")
else
    ESP_CANDIDATES=("${ESP_OTHER_DISK[@]}")
    if (( ${#ESP_CANDIDATES[@]} > 0 )); then
        warn "No eligible ESP exists on the OliOS disk. An existing ESP on another internal disk will be used."
        warn "The ESP will only receive a new EFI/refind directory; it will not be formatted."
    fi
fi
(( ${#ESP_CANDIDATES[@]} > 0 )); then
        warn "Windows EFI System Partition находится не на том же диске, что $TARGET."
        read -r -p "Продолжить с отдельным EFI-диском? [y/N] " external_esp_answer
        case "${external_esp_answer,,}" in y|yes|д|да) ;; *) die "Отдельный EFI-диск не подтверждён." ;; esac
    fi
fi
(( ${#ESP_CANDIDATES[@]} > 0 )) || die "Не найден EFI-раздел с Windows Boot Manager на внутреннем диске. Ничего не форматировал."

if [[ -n "${OLIOS_ESP_PARTITION:-}" ]]; then
    ESP="$(readlink -f "$OLIOS_ESP_PARTITION")"
    is_partition "$ESP" || die "OLIOS_ESP_PARTITION должен быть существующим разделом."
    found=0
    for candidate in "${ESP_CANDIDATES[@]}"; do [[ "$candidate" == "$ESP" ]] && found=1; done
    (( found == 1 )) || die "Выбранный EFI-раздел не содержит Windows Boot Manager."
elif (( ${#ESP_CANDIDATES[@]} == 1 )); then
    ESP="${ESP_CANDIDATES[0]}"
else
    log "Multiple eligible EFI System Partitions found. Select the ESP to use."
    for i in "${!ESP_CANDIDATES[@]}"; do
        p="${ESP_CANDIDATES[$i]}"
        printf '  %s) %s  %s  %s\n' "$((i+1))" "$p" "$(lsblk -dnro SIZE "$p")" "$(lsblk -dnro PKNAME "$p")"
    done
    read -r -p "Номер EFI-раздела: " choice
    [[ "$choice" =~ ^[0-9]+$ ]] || die "Неверный номер EFI-раздела."
    (( choice >= 1 && choice <= ${#ESP_CANDIDATES[@]} )) || die "Номер EFI-раздела вне списка."
    ESP="${ESP_CANDIDATES[$((choice-1))]}"
fi

ESP="$(readlink -f "$ESP")"
partition_is_mounted "$ESP" && die "EFI-раздел $ESP уже смонтирован в другом месте."
ESP_PARTNUM="$(lsblk -dnro PARTN "$ESP" | tr -d '[:space:]')"
ESP_DISK_NAME="$(lsblk -dnro PKNAME "$ESP" | tr -d '[:space:]')"
ESP_DISK="/dev/$ESP_DISK_NAME"
[[ -n "$ESP_PARTNUM" && -b "$ESP_DISK" ]] || die "Не удалось определить устройство EFI-раздела."
[[ "$ESP" != "$TARGET" ]] || die "Корневой раздел и EFI-раздел совпали."
[[ "$(lsblk -dnro PTTYPE "$ESP_DISK" | tr -d '[:space:]')" == "gpt" ]] || die "Диск EFI-раздела $ESP_DISK не использует GPT."
[[ "$(lsblk -dnro RM "$ESP_DISK" | tr -d '[:space:]')" == "0" ]] || die "EFI-раздел находится на съёмном диске."
[[ "$(lsblk -dnro TRAN "$ESP_DISK" | tr -d '[:space:]')" != "usb" ]] || die "EFI-раздел находится на USB-диске."

# Check the Windows ESP has room for a new rEFInd install and a backup of
# any existing EFI/refind directory before the target partition is erased.
ESP_CHECK_DIR="$(mktemp -d /run/olios-esp-space.XXXXXX)"
if ! mount -t vfat -o ro "$ESP" "$ESP_CHECK_DIR"; then
    rmdir "$ESP_CHECK_DIR" 2>/dev/null || true
    die "Не удалось проверить свободное место на Windows EFI-разделе."
fi
if ! ESP_FREE_BYTES="$(df -PB1 "$ESP_CHECK_DIR" | awk 'END {print $4}')"; then
    umount "$ESP_CHECK_DIR" || true
    rmdir "$ESP_CHECK_DIR" 2>/dev/null || true
    die "Не удалось определить свободное место на Windows EFI-разделе."
fi
ESP_OLD_REFIND_BYTES=0
if [[ -d "$ESP_CHECK_DIR/EFI/refind" ]]; then
    if ! ESP_OLD_REFIND_BYTES="$(du -s -B1 "$ESP_CHECK_DIR/EFI/refind" | awk '{print $1}')"; then
        umount "$ESP_CHECK_DIR" || true
        rmdir "$ESP_CHECK_DIR" 2>/dev/null || true
        die "Не удалось оценить размер старой папки rEFInd на EFI."
    fi
fi
umount "$ESP_CHECK_DIR"
rmdir "$ESP_CHECK_DIR"
ESP_MIN_FREE_BYTES=$((20 * 1024 * 1024 + ESP_OLD_REFIND_BYTES))
[[ "$ESP_FREE_BYTES" =~ ^[0-9]+$ ]] || die "Не удалось определить свободное место на Windows EFI-разделе."
(( ESP_FREE_BYTES >= ESP_MIN_FREE_BYTES )) || die "На Windows EFI мало места: свободно $(numfmt --to=iec --suffix=B "$ESP_FREE_BYTES"), нужно минимум $(numfmt --to=iec --suffix=B "$ESP_MIN_FREE_BYTES") с учётом резервной копии старого rEFInd."

printf '\n'
printf '==================== ПРОВЕРЬ ПЕРЕД ФОРМАТИРОВАНИЕМ ====================\n'
printf 'Целевой раздел OliOS : %s\n' "$TARGET"
printf 'Физический диск      : %s (%s)\n' "$DISK" "${DISK_MODEL:-модель не определена}"
printf 'Размер целевого      : %s\n' "$(numfmt --to=iec --suffix=B "$TARGET_SIZE")"
printf 'Текущая файловая система : %s\n' "${TARGET_FS:-неизвестно}"
printf 'Windows EFI          : %s\n' "$ESP"
printf 'EFI-диск             : %s\n' "$ESP_DISK"
printf 'Windows loader       : %s/EFI/Microsoft/Boot/bootmgfw.efi (проверен)\n' "$ESP"
printf 'Файловая система     : ext4 (только на %s)\n' "$TARGET"
printf 'Таблица разделов     : НЕ ИЗМЕНЯЕТСЯ\n'
printf 'Windows EFI-файлы    : НЕ ФОРМАТИРУЮТСЯ И НЕ УДАЛЯЮТСЯ\n'
printf '======================================================================\n\n'

if (( DRY_RUN )); then
    ok "Проверка завершена. --dry-run: никаких изменений не внесено."
    exit 0
fi

if [[ -n "${OLIOS_USERNAME:-}" ]]; then
    USERNAME="$OLIOS_USERNAME"
else
    read -r -p "OliOS username [oli]: " USERNAME
    USERNAME="${USERNAME:-oli}"
fi
[[ "$USERNAME" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Некорректное имя пользователя."
[[ "$USERNAME" != "root" ]] || die "Нельзя использовать root как обычного пользователя."

PASSWORD=""
PASSWORD_CONFIRM=""
while :; do
    read -r -s -p "Password for $USERNAME (at least 8 characters): " PASSWORD
    printf '\n'
    [[ ${#PASSWORD} -ge 8 ]] || { warn "Пароль слишком короткий."; continue; }
    [[ "$PASSWORD" != *:* ]] || { warn "Двоеточие в пароле не поддерживается chpasswd."; continue; }
    read -r -s -p "Repeat password: " PASSWORD_CONFIRM
    printf '\n'
    [[ "$PASSWORD" == "$PASSWORD_CONFIRM" ]] && break
    warn "Пароли не совпадают."
done
unset PASSWORD_CONFIRM

TIMEZONE="${OLIOS_TIMEZONE:-}"
if [[ -z "$TIMEZONE" ]]; then
    read -r -p "Timezone [Europe/Moscow]: " TIMEZONE
    TIMEZONE="${TIMEZONE:-Europe/Moscow}"
fi
[[ "$TIMEZONE" =~ ^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$ ]] || die "Некорректный формат часового пояса."
[[ -f "/usr/share/zoneinfo/$TIMEZONE" ]] || die "Часовой пояс $TIMEZONE не найден."

# Download and validate the selected rEFInd theme before the target partition is erased.
WORK_DIR="$(mktemp -d /tmp/olios-installer.XXXXXX)"
THEME_STAGE="$WORK_DIR/rEFInd-glassy"
mkdir -p "$THEME_STAGE"
log "Downloading and validating the rEFInd Glassy theme before formatting."
curl -fL --retry 3 "https://github.com/Pr0cella/rEFInd-glassy/archive/$REFIND_GLASSY_REV.tar.gz" -o "$WORK_DIR/refind-glassy.tar.gz" \
    || die "Не удалось скачать rEFInd Glassy. Раздел OliOS ещё не форматировался."
tar -xzf "$WORK_DIR/refind-glassy.tar.gz" --strip-components=1 -C "$THEME_STAGE"
[[ -f "$THEME_STAGE/theme.conf" && -d "$THEME_STAGE/icons" ]] || die "Архив rEFInd Glassy повреждён или имеет неожиданный формат. Ничего не форматировалось."

log "Checking the Arch rEFInd package contents before formatting."
pacman -Sw --needed --noconfirm refind || die "Не удалось скачать пакет rEFInd. Раздел OliOS ещё не форматировался."
REFIND_PACKAGE="$(find /var/cache/pacman/pkg -maxdepth 1 -type f -name 'refind-*.pkg.tar.*' ! -name '*.sig' -printf '%T@ %p\n' | sort -nr | head -n1 | cut -d' ' -f2-)"
[[ -n "$REFIND_PACKAGE" && -f "$REFIND_PACKAGE" ]] || die "Пакет rEFInd не появился в pacman cache."
bsdtar -tf "$REFIND_PACKAGE" | grep -Fq 'usr/share/refind/drivers_x64/ext4_x64.efi' || die "В пакете rEFInd нет ext4_x64.efi. Установка остановлена до форматирования."

COMPONENT_SCRIPT="$WORK_DIR/install-components.sh"
COMPONENTS_AVAILABLE=0
if curl -fsSL --retry 3 "$REPO_RAW/olios-components/install-from-live.sh" -o "$COMPONENT_SCRIPT"; then
    chmod 700 "$COMPONENT_SCRIPT"
    COMPONENTS_AVAILABLE=1
else
    warn "Не удалось заранее скачать модуль дополнительных компонентов. Базовая OliOS всё равно будет установлена."
fi

read -r -p "To format ONLY $TARGET, type exactly: FORMAT $TARGET : " FORMAT_CONFIRM
[[ "$FORMAT_CONFIRM" == "FORMAT $TARGET" ]] || die "Подтверждение не совпало. Ничего не форматировалось."

[[ ! -e "$MNT/var/lib/pacman/local" ]] || die "$MNT уже содержит установленную систему. Очисти /mnt вручную перед установкой."
mountpoint -q "$MNT" && die "$MNT уже смонтирован. Размонтируй его перед запуском."

log "Formatting only $TARGET as ext4."
wipefs --all --force "$TARGET"
mkfs.ext4 -F -L OliOS -O ^64bit,^metadata_csum,^metadata_csum_seed,^orphan_file "$TARGET"

mkdir -p "$MNT" "$ESP_MNT"
mount "$TARGET" "$MNT"
TARGET_MOUNTED_BY_SCRIPT=1
mount "$ESP" "$ESP_MNT"

log "Installing Arch Linux and the OliOS desktop base."
pacstrap -K "$MNT" "${PACKAGES[@]}"

cp /etc/pacman.conf "$MNT/etc/pacman.conf"
cp /etc/pacman.d/mirrorlist "$MNT/etc/pacman.d/mirrorlist"
grep -q '^\[multilib\]' "$MNT/etc/pacman.conf" || die "В целевой pacman.conf не активирован multilib."

log "Generating fstab by UUID. The existing ESP will be mounted at /efi and will not be formatted."
genfstab -U "$MNT" > "$MNT/etc/fstab"
grep -q ' /efi ' "$MNT/etc/fstab" || die "EFI-раздел не попал в fstab."
# Keep the shared Windows ESP root-only inside OliOS.
sed -i -E '/[[:space:]]\/efi[[:space:]]/ {
    s/(^|,)fmask=[^,]+/\1fmask=0077/
    s/(^|,)dmask=[^,]+/\1dmask=0077/
}' "$MNT/etc/fstab"

log "Configuring OliOS, the user account, locale, and system services."
arch-chroot "$MNT" /bin/bash -s -- "$USERNAME" "$TIMEZONE" <<'CHROOT'
set -Eeuo pipefail
USERNAME="$1"
TIMEZONE="$2"

ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc

sed -i 's/^#ru_RU.UTF-8 UTF-8/ru_RU.UTF-8 UTF-8/' /etc/locale.gen
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
cat > /etc/locale.conf <<'EOF'
LANG=ru_RU.UTF-8
LC_MESSAGES=ru_RU.UTF-8
EOF
cat > /etc/vconsole.conf <<'EOF'
KEYMAP=us
EOF

echo "olios" > /etc/hostname

# Keep Arch's package-managed /etc/os-release symlink untouched. Replacing it
# with an unmanaged file can break later pacman updates. The base ID remains
# Arch for reliable package and application detection; OliOS identity lives in
# its own release marker and in the boot entry label.
cat > /etc/olios-release <<'OLIOSRELEASE'
NAME="OliOS"
PRETTY_NAME="OliOS (Arch Linux base)"
ID=olios
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="1;33"
HOME_URL="https://github.com/Oliray-ka/FOR-ME"
SUPPORT_URL="https://github.com/Oliray-ka/FOR-ME/issues"
BUG_REPORT_URL="https://github.com/Oliray-ka/FOR-ME/issues"
OLIOSRELEASE
cat > /etc/hosts <<'EOF'
127.0.0.1 localhost
::1       localhost
127.0.1.1 olios.localdomain olios
EOF

getent group wheel >/dev/null || groupadd wheel
useradd --create-home --groups wheel --shell /bin/bash "$USERNAME"

# NetworkManager uses iwd as its Wi-Fi backend on OliOS.
install -d /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/20-wifi-backend.conf <<'EOF'
[device]
wifi.backend=iwd
EOF

cat > /etc/sudoers.d/10-wheel <<'EOF'
%wheel ALL=(ALL:ALL) ALL
EOF
chmod 0440 /etc/sudoers.d/10-wheel
visudo -cf /etc/sudoers.d/10-wheel
passwd --lock root

# plasma-meta currently pulls Plasma Login Manager as a dependency, but OliOS
# deliberately uses SDDM. Never leave both display-manager services enabled.
systemctl disable plasmalogin.service >/dev/null 2>&1 || true
systemctl enable sddm.service
systemctl enable NetworkManager.service
# NetworkManager manages its iwd backend itself; do not enable iwd.service separately.
systemctl disable iwd.service >/dev/null 2>&1 || true
systemctl enable bluetooth.service
systemctl enable cups.service
systemctl enable avahi-daemon.service
systemctl enable systemd-timesyncd.service
systemctl enable fstrim.timer
install -d -m 0755 /etc/systemd
cat > /etc/systemd/zram-generator.conf <<'ZRAM'
[zram0]
zram-size = min(ram / 2, 4096)
compression-algorithm = zstd
swap-priority = 100
ZRAM
systemctl set-default graphical.target
DM_TARGET="$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || true)"
[[ "$DM_TARGET" == */sddm.service ]] || {
    echo "Expected display-manager.service to point to sddm.service, got: $DM_TARGET" >&2
    exit 1
}
CHROOT

# Preserve Wi-Fi profiles created in the Arch Live environment. iwd keeps its
# network profiles under /var/lib/iwd; copy them with root-only permissions so
# NetworkManager+iwd can reconnect after the first reboot. Saved NM keyfiles are
# copied too when the live session used NetworkManager instead of iwctl.
if [[ -d /var/lib/iwd ]]; then
    shopt -s nullglob
    IWD_PROFILES=(/var/lib/iwd/*.psk /var/lib/iwd/*.open /var/lib/iwd/*.8021x)
    if (( ${#IWD_PROFILES[@]} > 0 )); then
        install -d -m 0700 -o root -g root "$MNT/var/lib/iwd"
        for profile in "${IWD_PROFILES[@]}"; do
            [[ -f "$profile" ]] || continue
            install -m 0600 -o root -g root "$profile" "$MNT/var/lib/iwd/$(basename "$profile")"
        done
        log "Saved iwd Wi-Fi profiles from the Live environment (secrets are root-only)."
    fi
    shopt -u nullglob
fi

if [[ -d /etc/NetworkManager/system-connections ]]; then
    shopt -s nullglob
    NM_PROFILES=(/etc/NetworkManager/system-connections/*.nmconnection)
    if (( ${#NM_PROFILES[@]} > 0 )); then
        install -d -m 0700 -o root -g root "$MNT/etc/NetworkManager/system-connections"
        for profile in "${NM_PROFILES[@]}"; do
            [[ -f "$profile" ]] || continue
            install -m 0600 -o root -g root "$profile" "$MNT/etc/NetworkManager/system-connections/$(basename "$profile")"
        done
        log "Saved NetworkManager profiles from the Live environment."
    fi
    shopt -u nullglob
fi

printf '%s:%s\n' "$USERNAME" "$PASSWORD" | arch-chroot "$MNT" chpasswd
unset PASSWORD

log "Adding Flathub."
if ! arch-chroot "$MNT" flatpak remote-add --if-not-exists --system flathub https://flathub.org/repo/flathub.flatpakrepo; then
    warn "Flathub не удалось добавить из Live-среды. После загрузки OliOS выполни: flatpak remote-add --if-not-exists --system flathub https://flathub.org/repo/flathub.flatpakrepo"
fi

ROOT_UUID="$(blkid -s UUID -o value "$TARGET")"
[[ -n "$ROOT_UUID" ]] || die "Не удалось получить UUID ext4-раздела."
cat > "$MNT/boot/refind_linux.conf" <<EOF
"Boot OliOS" "root=UUID=$ROOT_UUID rw initrd=\boot\intel-ucode.img initrd=\boot\initramfs-linux.img"
"Boot OliOS (fallback initramfs)" "root=UUID=$ROOT_UUID rw initrd=\boot\intel-ucode.img initrd=\boot\initramfs-linux-fallback.img"
EOF

log "Installing rEFInd and the ext4 driver to the existing ESP without formatting it."
REFIND_SOURCE="$MNT/usr/share/refind"
REFIND_DIR="$ESP_MNT/EFI/refind"
[[ -f "$REFIND_SOURCE/refind_x64.efi" ]] || die "Пакет refind не содержит refind_x64.efi."
EXT4_DRIVER="$(find "$REFIND_SOURCE/drivers_x64" -maxdepth 1 -type f -iname 'ext4_x64.efi' -print -quit 2>/dev/null || true)"
[[ -n "$EXT4_DRIVER" ]] || die "Не найден ext4_x64.efi. rEFInd не будет установлен без драйвера."

if [[ -d "$REFIND_DIR" ]]; then
    BACKUP_DIR="$ESP_MNT/EFI/refind-backup-$(date +%Y%m%d-%H%M%S)"
    log "Existing rEFInd directory found. Creating a backup at $BACKUP_DIR."
    cp -a "$REFIND_DIR" "$BACKUP_DIR"
fi

# Start from a clean known-good config and only the single ext4 driver needed
# for OliOS. The old installation remains available in the backup directory.
[[ -f "$REFIND_SOURCE/refind.conf-sample" ]] || die "Не найден refind.conf-sample."
install -d "$REFIND_DIR"
install -m 0644 "$REFIND_SOURCE/refind_x64.efi" "$REFIND_DIR/refind_x64.efi"
install -m 0644 "$REFIND_SOURCE/refind.conf-sample" "$REFIND_DIR/refind.conf"

rm -rf "$REFIND_DIR/drivers_x64" "$REFIND_DIR/icons" "$REFIND_DIR/fonts"
mkdir -p "$REFIND_DIR/drivers_x64"
install -m 0644 "$EXT4_DRIVER" "$REFIND_DIR/drivers_x64/ext4_x64.efi"

# Copy stock icon/font resources; Glassy supplies its own theme artwork.
for asset_dir in icons fonts; do
    [[ -d "$REFIND_SOURCE/$asset_dir" ]] || die "В пакете rEFInd отсутствует каталог $asset_dir."
    cp -a "$REFIND_SOURCE/$asset_dir" "$REFIND_DIR/"
done

THEME_DIR="$REFIND_DIR/themes/rEFInd-glassy"
rm -rf "$THEME_DIR"
mkdir -p "$THEME_DIR"
cp -a "$THEME_STAGE/." "$THEME_DIR/"

if grep -Eq '^[[:space:]]*extra_kernel_version_strings[[:space:]]' "$REFIND_DIR/refind.conf"; then
    sed -i -E 's/^[[:space:]]*extra_kernel_version_strings[[:space:]].*/extra_kernel_version_strings linux/' "$REFIND_DIR/refind.conf"
else
    printf '\nextra_kernel_version_strings linux\n' >> "$REFIND_DIR/refind.conf"
fi
if grep -Eq '^[[:space:]]*timeout[[:space:]]' "$REFIND_DIR/refind.conf"; then
    sed -i -E 's/^[[:space:]]*timeout[[:space:]].*/timeout 8/' "$REFIND_DIR/refind.conf"
else
    printf '\ntimeout 8\n' >> "$REFIND_DIR/refind.conf"
fi
if ! grep -Fq 'include themes/rEFInd-glassy/theme.conf' "$REFIND_DIR/refind.conf"; then
    printf '\n# OliOS Glassy theme\ninclude themes/rEFInd-glassy/theme.conf\n' >> "$REFIND_DIR/refind.conf"
fi
if ! grep -Eq '^[[:space:]]*scanfor[[:space:]]' "$REFIND_DIR/refind.conf"; then
    printf '\nscanfor internal,external,optical\n' >> "$REFIND_DIR/refind.conf"
fi
if grep -Eq '^[[:space:]]*default_selection[[:space:]]' "$REFIND_DIR/refind.conf"; then
    sed -i -E 's/^[[:space:]]*default_selection[[:space:]].*/default_selection OliOS/' "$REFIND_DIR/refind.conf"
else
    printf '\ndefault_selection OliOS\n' >> "$REFIND_DIR/refind.conf"
fi

log "Creating a separate OliOS rEFInd UEFI entry. Existing boot entries are preserved."
efibootmgr --create --disk "$ESP_DISK" --part "$ESP_PARTNUM" \
    --loader '\EFI\refind\refind_x64.efi' --label 'OliOS rEFInd' --unicode

NEW_BOOT_ID="$(efibootmgr | sed -nE 's/^Boot([0-9A-Fa-f]{4})\* OliOS rEFInd$/\1/p' | tail -n1)"
[[ "$NEW_BOOT_ID" =~ ^[0-9A-Fa-f]{4}$ ]] || die "Не удалось определить созданную UEFI-запись OliOS rEFInd."
CURRENT_BOOT_ORDER="$(efibootmgr | sed -n 's/^BootOrder: //p' | tr -d '[:space:]')"
[[ -n "$CURRENT_BOOT_ORDER" ]] || die "UEFI не вернул текущий BootOrder; не буду перезаписывать его вслепую."
NEW_BOOT_ORDER="$NEW_BOOT_ID"
IFS=',' read -r -a ORDER_ENTRIES <<<"$CURRENT_BOOT_ORDER"
for entry in "${ORDER_ENTRIES[@]}"; do
    [[ -n "$entry" && "${entry^^}" != "${NEW_BOOT_ID^^}" ]] || continue
    NEW_BOOT_ORDER+=",${entry}"
done
efibootmgr --bootorder "$NEW_BOOT_ORDER"
log "OliOS rEFInd is first in UEFI BootOrder; existing boot entries remain in the list."

log "Checking for old Linux UEFI entries and offering individual removal."
BOOT_CURRENT="$(efibootmgr | sed -n 's/^BootCurrent: //p' | tr -d '[:space:]')"
mapfile -t BOOT_LINES < <(efibootmgr -v | grep -E '^Boot[0-9A-Fa-f]{4}\*?[[:space:]]+' || true)
OLD_IDS=()
OLD_LABELS=()
for line in "${BOOT_LINES[@]}"; do
    id="${line:4:4}"
    [[ "$id" != "$BOOT_CURRENT" ]] || continue
    label="$(sed -E 's/^Boot[[:xdigit:]]{4}\*?[[:space:]]+//; s/[[:space:]]+HD\(.*$//; s/[[:space:]]+File\(.*$//' <<<"$line")"
    case "${label,,}" in *windows*|*microsoft*|*olios*) continue ;; esac
    case "${label,,}" in
        *arch*|*grub*|*refind*|*ubuntu*|*debian*|*fedora*|*manjaro*|*opensuse*|*cachyos*|*endeavour*|*garuda*|*nixos*|*pop!*|*kali*|*mint*|*linux\ boot\ manager*)
            OLD_IDS+=("$id")
            OLD_LABELS+=("$label")
            ;;
    esac
done

if (( ${#OLD_IDS[@]} == 0 )); then
    log "No old UEFI entries with recognized Linux labels were found."
else
    printf '\nНайдены возможные старые записи Linux:\n'
    for i in "${!OLD_IDS[@]}"; do
        printf '  Boot%s  %s\n' "${OLD_IDS[$i]}" "${OLD_LABELS[$i]}"
    done
    printf '\nУдаление затрагивает только выбранную запись UEFI NVRAM, не файлы на EFI-разделе.\n'
    for i in "${!OLD_IDS[@]}"; do
        read -r -p "Delete Boot${OLD_IDS[$i]} (${OLD_LABELS[$i]})? [y/N] " remove_answer
        case "${remove_answer,,}" in
            y|yes|д|да)
                if efibootmgr --bootnum "${OLD_IDS[$i]}" --delete-bootnum; then
                    ok "Удалена UEFI-запись Boot${OLD_IDS[$i]}."
                else
                    warn "Не удалось удалить Boot${OLD_IDS[$i]}."
                fi
                ;;
            *) log "Оставляю Boot${OLD_IDS[$i]} без изменений." ;;
        esac
    done
fi

log "Installing optional OliOS components."
if (( COMPONENTS_AVAILABLE )); then
    if ! OLIOS_INSTALL_MAYONNAISE="${OLIOS_INSTALL_MAYONNAISE:-1}" \
         OLIOS_INSTALL_CAELESTIA_LOCKSCREEN="${OLIOS_INSTALL_CAELESTIA_LOCKSCREEN:-1}" \
         OLIOS_INSTALL_CAELESTIA_KDE="${OLIOS_INSTALL_CAELESTIA_KDE:-1}" \
         MAYONNAISE_JOBS="${MAYONNAISE_JOBS:-2}" \
         OLIOS_CAELESTIA_JOBS="${OLIOS_CAELESTIA_JOBS:-2}" \
         bash "$COMPONENT_SCRIPT" "$MNT" "$USERNAME"; then
        warn "Один или несколько необязательных компонентов не установились. Базовая OliOS сохранена; смотри журналы в /var/log целевой системы."
    fi
else
    warn "Дополнительные компоненты пропущены: модуль не удалось скачать до начала установки."
fi

mkdir -p "$MNT/var/log"
cp "$LOG_FILE" "$MNT/var/log/olios-install.log" || true
sync

ok "Установка OliOS завершена."
printf '\nSystem: OliOS\nUser: %s\nRoot partition: %s\nESP: %s (not formatted)\nBootloader: OliOS rEFInd + Glassy\nLog: /var/log/olios-install.log\n' \
    "$USERNAME" "$TARGET" "$ESP"

if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
    rm -rf "$WORK_DIR"
fi

read -r -p "Unmount the partitions and reboot now? [Y/n] " reboot_answer
case "${reboot_answer,,}" in
    n|no|н|нет)
        KEEP_TARGET_MOUNTS=1
        log "Оставляю систему смонтированной в /mnt. Для завершения вручную выполни: umount -R /mnt"
        ;;
    *)
        sync
        umount -R "$MNT"
        reboot
        ;;
esac
