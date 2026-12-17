#!/usr/bin/env bash
# OliOS installer 0.3.10 — private hardware profile
# Run from the official Arch Linux ISO in UEFI mode.
set -Eeuo pipefail
export LANG=C LC_ALL=C

OLIOS_VERSION="0.3.10"
REPO_RAW="https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main"
TARGET_DEFAULT="/dev/nvme0n1p2"
EXPECTED_DISK_MODEL="PSEJN512GA87EC0"
EXPECTED_USER="oliray"
EXPECTED_TIMEZONE="Europe/Moscow"
CACHYOS_KEY="F3B607488DB35A47"
CACHYOS_FINGERPRINT="882DCFE48E2051D48E2562ABF3B607488DB35A47"
CACHYOS_REPO_BASE="https://mirror.cachyos.org/repo/x86_64_v3"
THORIUM_VERSION="158.0.8127.41"
THORIUM_URL="https://github.com/gz83/thorium/releases/download/M158.0.8127.41/Thorium_Browser_158.0.8127.41_AVX2.AppImage"
THORIUM_SHA256="370d3e540569c0a3ef67a3e8a66f3f1a0625f77582c2efb25aa5180c66138615"
HAPP_VERSION="4.8.17"
HAPP_URL="https://github.com/Happ-proxy/happ-desktop/releases/download/4.8.17/Happ.linux.x64.pkg.tar.zst"
HAPP_SHA256="368182f972e385f37627a16c1259be747d8bd23896eb37b88a564c537eb0fcf1"
ARDUINO_IDE_VERSION="2.3.11"
ARDUINO_IDE_URL="https://github.com/arduino/arduino-ide/releases/download/2.3.11/arduino-ide_2.3.11_Linux_64bit.AppImage"
ARDUINO_IDE_SHA256="f243f8f894ebec50cbdf0e4decc4f31dd16f22254250de6243eab80ed83d3a90"
MNT="/mnt"
ESP_MNT="/mnt/efi"
LOG_FILE="/var/log/olios-install.log"
WORK_DIR=""
CACHYOS_KEY_EXPORT="/tmp/olios-cachyos-key-${BASHPID}.asc"
TARGET_MOUNTED_BY_SCRIPT=0
CACHE_BIND_MOUNTED=0
DRY_RUN=0

printf "\nOli, Hi!\nOliOS installer v%s\n\n" "$OLIOS_VERSION"

log()  { printf '\n[OliOS] %s\n' "$*"; }
ok()   { printf '[OK] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

cleanup() {
    local status=$?
    if (( CACHE_BIND_MOUNTED )) && mountpoint -q /var/cache/pacman/pkg; then
        umount /var/cache/pacman/pkg || true
        CACHE_BIND_MOUNTED=0
    fi
    if (( TARGET_MOUNTED_BY_SCRIPT )); then
        if mountpoint -q "$MNT"; then
            mkdir -p "$MNT/var/log" 2>/dev/null || true
            [[ -f "$LOG_FILE" ]] && cp "$LOG_FILE" "$MNT/var/log/olios-install.log" 2>/dev/null || true
            sync
            umount -R "$MNT" || true
        fi
        TARGET_MOUNTED_BY_SCRIPT=0
    fi
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then rm -rf -- "$WORK_DIR"; fi
    rm -f -- "$CACHYOS_KEY_EXPORT"
    return "$status"
}
trap cleanup EXIT

on_error() {
    local status=$?
    printf '\n[OliOS] Installation stopped (exit %s). Log: %s\n' "$status" "$LOG_FILE" >&2
    printf '[OliOS] The verified root partition and dedicated OliOS EFI may have been modified; games and Windows partitions are not targets.\n' >&2
    exit "$status"
}
trap on_error ERR

usage() {
    cat <<'HELP'
OliOS 0.3.10 installer

Run from the official Arch Linux ISO, booted in UEFI mode.
The dedicated EFI partition must already exist as /dev/nvme0n1p3 (512 MiB, FAT32).
The system root is /dev/nvme0n1p2. The main installer does not create or resize partitions.
Run the installer:
  curl -fsSL --retry 5 --retry-all-errors https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/install.sh -o /tmp/olios-install.sh
  bash /tmp/olios-install.sh

Options:
  --dry-run   Run hardware, repository, package and ESP checks without formatting.
  --help      Show this help.

This private profile uses /dev/nvme0n1p2 as root and the existing /dev/nvme0n1p3 as its dedicated 512 MiB EFI partition on PSEJN512GA87EC0.
It does not create, resize, or format the EFI partition. The NTFS games partition and Windows EFI partition are never formatted. Existing Windows boot files are preserved.
HELP
}

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --help|-h) usage; exit 0 ;;
        *) die "Unknown option: $arg" ;;
    esac
done

[[ "$EUID" -eq 0 ]] || die "Run as root from Arch Linux ISO."
[[ -f /etc/arch-release ]] || die "This is not the official Arch Linux live environment."
[[ -d /sys/firmware/efi ]] || die "Boot the live ISO in UEFI mode."
[[ -x /usr/bin/pacman ]] || die "pacman is missing."
mountpoint -q "$MNT" && die "/mnt is already mounted; unmount it before running OliOS."
[[ ! -e "$MNT/var/lib/pacman/local" ]] || die "An installed system already exists in /mnt."

mkdir -p /var/log
exec > >(tee -a "$LOG_FILE") 2>&1

log "OliOS $OLIOS_VERSION — checking UEFI, network and the fixed target."
mkdir -p /sys/firmware/efi/efivars
if ! mountpoint -q /sys/firmware/efi/efivars; then
    mount -t efivarfs efivarfs /sys/firmware/efi/efivars || die "Could not mount efivarfs."
fi
EFIVARS_OPTIONS="$(findmnt -rn -o OPTIONS /sys/firmware/efi/efivars 2>/dev/null || true)"
[[ ",$EFIVARS_OPTIONS," == *,rw,* ]] || die "UEFI NVRAM is not writable."
efibootmgr -v >/tmp/olios-efiboot-before.txt 2>&1 || die "Cannot read UEFI boot entries."
grep -q '^BootCurrent: ' /tmp/olios-efiboot-before.txt || die "BootCurrent is unavailable."
grep -q '^BootOrder: ' /tmp/olios-efiboot-before.txt || die "BootOrder is unavailable."
for var in /sys/firmware/efi/efivars/SecureBoot-*; do
    [[ -f "$var" ]] || continue
    secure_boot="$(od -An -t u1 -j4 -N1 "$var" 2>/dev/null | tr -d ' ')"
    [[ "$secure_boot" != "1" ]] || die "Secure Boot is enabled; disable it in firmware first."
    break
done

timedatectl set-ntp true >/dev/null 2>&1 || true
for _ in {1..15}; do
    [[ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null || true)" == "yes" ]] && break
    sleep 1
done
curl -fsSI --retry 2 --retry-delay 2 --connect-timeout 8 --max-time 30 https://archlinux.org/ >/dev/null \
    || die "Cannot reach archlinux.org. Check the live environment's network and clock."

# Arch ISO stores its writable overlay in RAM-backed cowspace (usually only 256 MiB).
# Pacman's disk-space check sees this live root as "/", so enlarge cowspace before
# updating/installing any live packages. This does not change any disk partition.
COWSPACE="/run/archiso/cowspace"
if mountpoint -q "$COWSPACE"; then
    log "Expanding the Arch ISO RAM overlay to 2 GiB for live package operations."
    mount -o remount,size=2G "$COWSPACE" || die "Could not expand Arch ISO cowspace; refusing to continue with a predictable disk-space failure."
    COWSPACE_AVAILABLE="$(df -B1 --output=avail "$COWSPACE" | tail -n1 | tr -d '[:space:]')"
    [[ "$COWSPACE_AVAILABLE" =~ ^[0-9]+$ ]] || die "Could not measure Arch ISO cowspace after resizing."
    (( COWSPACE_AVAILABLE >= 1024*1024*1024 )) || die "Arch ISO cowspace still has less than 1 GiB available after resizing."
    ok "Arch ISO cowspace has at least 1 GiB available."
else
    die "Arch ISO cowspace mount was not found at $COWSPACE; refusing to run pacman with an undersized live overlay."
fi

log "Updating the live package database and installing preflight tools."
pacman -Syu --needed --noconfirm archlinux-keyring jq efibootmgr dosfstools e2fsprogs curl git rsync gawk libarchive arch-install-scripts util-linux coreutils openssl

# Enable multilib only in the live environment; it is copied to the installed system below.
if ! grep -q '^\[multilib\]' /etc/pacman.conf; then
    cat >> /etc/pacman.conf <<'MULTILIB'

[multilib]
Include = /etc/pacman.d/mirrorlist
MULTILIB
fi

log "Checking x86-64-v3 CPU support for the CachyOS EEVDF kernel."
/lib/ld-linux-x86-64.so.2 --help 2>/dev/null | grep -q 'x86-64-v3 (supported, searched)' \
    || die "The CPU does not advertise x86-64-v3; refusing to install a v3-only kernel."

log "Importing the official CachyOS signing key and adding its signed x86-64-v3 repositories."
pacman-key --recv-keys "$CACHYOS_KEY" --keyserver hkps://keyserver.ubuntu.com \
    || die "Could not retrieve the CachyOS signing key."
CACHYOS_ACTUAL_FINGERPRINT="$(gpg --homedir /etc/pacman.d/gnupg --with-colons --fingerprint "$CACHYOS_KEY" | awk -F: '$1 == "fpr" { print toupper($10); exit }')"
[[ "$CACHYOS_ACTUAL_FINGERPRINT" == "$CACHYOS_FINGERPRINT" ]] || die "CachyOS signing-key fingerprint mismatch; refusing untrusted repository packages."
pacman-key --lsign-key "$CACHYOS_KEY" || die "Could not locally sign the CachyOS key."
pacman-key --export "$CACHYOS_KEY" > "$CACHYOS_KEY_EXPORT"
[[ -s "$CACHYOS_KEY_EXPORT" ]] || die "Could not export the verified CachyOS public key."
# Stock Arch pacman must explicitly accept CachyOS x86_64_v3 packages.
# Keep x86_64 for ordinary Arch packages and prioritize signed v3 repositories.
if grep -Eq '^[[:space:]]*Architecture[[:space:]]*=' /etc/pacman.conf; then
    sed -i -E 's|^[[:space:]]*Architecture[[:space:]]*=.*|Architecture = x86_64 x86_64_v3|' /etc/pacman.conf
else
    grep -q '^\[options\]$' /etc/pacman.conf || die "Pacman configuration has no [options] section."
    sed -i '/^\[options\]$/a Architecture = x86_64 x86_64_v3' /etc/pacman.conf
fi

PACMAN_CONF_TMP="$(mktemp /tmp/olios-pacman-conf.XXXXXX)"
if ! awk -v cachyos_base="$CACHYOS_REPO_BASE" '
    BEGIN { skip_repo = 0; inserted = 0 }
    /^\[[^]]+\]$/ {
        section = $0
        if (section == "[cachyos-v3]" || section == "[cachyos-core-v3]" || section == "[cachyos-extra-v3]" || section == "[cachyos]") {
            skip_repo = 1
            next
        }
        skip_repo = 0
        if (section == "[core]" && !inserted) {
            print "[cachyos-v3]"
            print "Server = " cachyos_base "/cachyos-v3"
            print "SigLevel = Required DatabaseOptional"
            print ""
            print "[cachyos-core-v3]"
            print "Server = " cachyos_base "/cachyos-core-v3"
            print "SigLevel = Required DatabaseOptional"
            print ""
            print "[cachyos-extra-v3]"
            print "Server = " cachyos_base "/cachyos-extra-v3"
            print "SigLevel = Required DatabaseOptional"
            print ""
            inserted = 1
        }
    }
    !skip_repo { print }
    END { if (!inserted) exit 42 }
' /etc/pacman.conf > "$PACMAN_CONF_TMP"; then
    rm -f "$PACMAN_CONF_TMP"
    die "Could not place CachyOS repositories before [core] in pacman.conf."
fi
install -m 0644 "$PACMAN_CONF_TMP" /etc/pacman.conf
rm -f "$PACMAN_CONF_TMP"

log "Synchronizing Arch and CachyOS v3/stable package databases."
pacman -Sy --noconfirm || die "Could not synchronize Arch and CachyOS package databases."
log "Clearing cached live-ISO packages before staging large external downloads."
pacman -Scc --noconfirm || die "Could not clear the Arch ISO package cache."
COWSPACE_AVAILABLE="$(df -B1 --output=avail "$COWSPACE" | tail -n1 | tr -d '[:space:]')"
[[ "$COWSPACE_AVAILABLE" =~ ^[0-9]+$ ]] || die "Could not re-check free Arch ISO cowspace."
(( COWSPACE_AVAILABLE >= 800*1024*1024 )) || die "Less than 800 MiB remains in Arch ISO cowspace for verified external app downloads."

TARGET="$(readlink -f "$TARGET_DEFAULT")"
[[ -b "$TARGET" ]] || die "The fixed target $TARGET_DEFAULT does not exist."
[[ "$(lsblk -dnro TYPE "$TARGET" | tr -d '[:space:]')" == "part" ]] || die "$TARGET is not a partition."
TARGET_FS="$(lsblk -dnro FSTYPE "$TARGET" | tr -d '[:space:]')"
[[ "${TARGET_FS,,}" == "ext4" ]] || die "Expected existing ext4 filesystem on $TARGET; found '${TARGET_FS:-none}'."
TARGET_EXISTING_UUID="$(blkid -s UUID -o value "$TARGET")"
[[ -n "$TARGET_EXISTING_UUID" ]] || die "Could not read the existing target root filesystem UUID."
TARGET_BYTES="$(lsblk -dnro SIZE -b "$TARGET" | tr -d '[:space:]')"
[[ "$TARGET_BYTES" =~ ^[0-9]+$ ]] || die "Cannot read the target size."
(( TARGET_BYTES >= 75*1024*1024*1024 && TARGET_BYTES <= 100*1024*1024*1024 )) \
    || die "Target size is outside the expected 75–100 GiB range."

partition_is_mounted() {
    local wanted source resolved
    wanted="$(readlink -f "$1")"
    while IFS= read -r source; do
        [[ -n "$source" ]] || continue
        source="${source%%\[*}"
        resolved="$(readlink -f "$source" 2>/dev/null || true)"
        [[ -n "$resolved" && "$resolved" == "$wanted" ]] && return 0
    done < <(findmnt -rn -o SOURCE 2>/dev/null || true)
    return 1
}
partition_is_mounted "$TARGET" && die "The target partition is already mounted."

DISK_NAME="$(lsblk -dnro PKNAME "$TARGET" | tr -d '[:space:]')"
[[ -n "$DISK_NAME" ]] || die "Cannot identify the target's parent disk."
DISK="/dev/$DISK_NAME"
[[ "$(lsblk -dnro PTTYPE "$DISK" | tr -d '[:space:]')" == "gpt" ]] || die "The target disk is not GPT."
[[ "$(lsblk -dnro RM "$DISK" | tr -d '[:space:]')" == "0" ]] || die "The target disk is removable."
[[ "$(lsblk -dnro TRAN "$DISK" | tr -d '[:space:]')" == "nvme" ]] || die "The target disk is not NVMe."
DISK_MODEL="$(lsblk -dnro MODEL "$DISK" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
[[ "$DISK_MODEL" == "$EXPECTED_DISK_MODEL" ]] \
    || die "Wrong physical disk: expected $EXPECTED_DISK_MODEL, found '${DISK_MODEL:-unknown}'."

# Verify the other large NTFS partition on the same NVMe. This prevents a stale
# /dev/nvme0n1p2 name from silently selecting another drive after hardware changes.
SIBLING_NTFS_OK=0
while IFS= read -r part; do
    [[ -b "$part" && "$part" != "$TARGET" ]] || continue
    fs="$(lsblk -dnro FSTYPE "$part" | tr -d '[:space:]')"
    [[ "${fs,,}" == "ntfs" ]] || continue
    bytes="$(lsblk -dnro SIZE -b "$part" | tr -d '[:space:]')"
    [[ "$bytes" =~ ^[0-9]+$ ]] || continue
    if (( bytes >= 300*1024*1024*1024 && bytes <= 420*1024*1024*1024 )); then
        SIBLING_NTFS_OK=1
        break
    fi
done < <(lsblk -lnpo PATH "$DISK" | tail -n +2)
(( SIBLING_NTFS_OK == 1 )) || die "The expected large NTFS data partition beside OliOS was not found on $DISK."

log "Discovering the existing Windows EFI System Partition."
ESP_GUID="c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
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

while IFS= read -r part; do
    [[ -b "$part" ]] || continue
    [[ "$(lsblk -dnro PARTTYPE "$part" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" == "$ESP_GUID" ]] || continue
    [[ "$(lsblk -dnro FSTYPE "$part" | tr -d '[:space:]')" == "vfat" ]] || continue
    if esp_has_windows_bootloader "$part"; then
        parent="$(lsblk -dnro PKNAME "$part" | tr -d '[:space:]')"
        if [[ "$parent" == "$DISK_NAME" ]]; then ESP_SAME_DISK+=("$part"); else ESP_OTHER_DISK+=("$part"); fi
    fi
done < <(lsblk -lnpo PATH,TYPE | awk '$2 == "part" {print $1}')

if (( ${#ESP_SAME_DISK[@]} == 1 )); then
    ESP="${ESP_SAME_DISK[0]}"
elif (( ${#ESP_SAME_DISK[@]} > 1 )); then
    die "Multiple Windows EFI partitions exist on the OliOS disk. No automatic choice is safe."
elif (( ${#ESP_OTHER_DISK[@]} == 1 )); then
    ESP="${ESP_OTHER_DISK[0]}"
elif (( ${#ESP_OTHER_DISK[@]} > 1 )); then
    die "Multiple external Windows EFI partitions exist. No automatic choice is safe."
else
    die "No EFI System Partition containing Windows Boot Manager was found."
fi
ESP_PARTNUM="$(lsblk -dnro PARTN "$ESP" | tr -d '[:space:]')"
ESP_DISK_NAME="$(lsblk -dnro PKNAME "$ESP" | tr -d '[:space:]')"
ESP_DISK="/dev/$ESP_DISK_NAME"
[[ -n "$ESP_PARTNUM" && -b "$ESP_DISK" ]] || die "Cannot identify the Windows EFI disk/partition number."
[[ "$(lsblk -dnro PTTYPE "$ESP_DISK" | tr -d '[:space:]')" == "gpt" ]] || die "The Windows EFI disk is not GPT."
[[ "$(lsblk -dnro RM "$ESP_DISK" | tr -d '[:space:]')" == "0" ]] || die "The Windows EFI disk is removable."

WINDOWS_ESP="$ESP"
WINDOWS_ESP_UUID="$(blkid -s UUID -o value "$WINDOWS_ESP")"
[[ -n "$WINDOWS_ESP_UUID" ]] || die "Could not read the Windows EFI UUID."
# Use the dedicated existing OliOS EFI partition; never format or resize it here.
ESP="${DISK}p3"
[[ -b "$ESP" ]] || die "Dedicated EFI $ESP is missing. Run create-efi.sh first."
ESP_TYPE="$(lsblk -dnro PARTTYPE "$ESP" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
[[ "$ESP_TYPE" == "$ESP_GUID" ]] || die "p3 is not an EFI System Partition."
ESP_BYTES="$(blockdev --getsize64 "$ESP")"
(( ESP_BYTES >= 511*1024*1024 && ESP_BYTES <= 513*1024*1024 )) || die "p3 is not approximately 512 MiB."
ESP_FS="$(lsblk -dnro FSTYPE "$ESP" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
[[ "$ESP_FS" == "vfat" ]] || die "p3 is not FAT32. Run create-efi.sh first."
ESP_UUID="$(blkid -s UUID -o value "$ESP")"
[[ -n "$ESP_UUID" ]] || die "Could not read the dedicated OliOS EFI UUID."
[[ "$(readlink -f "$WINDOWS_ESP")" != "$(readlink -f "$ESP")" ]] \
    || die "The dedicated OliOS EFI is also the Windows EFI partition; refusing to write to it."
partition_is_mounted "$ESP" && die "Dedicated OliOS EFI $ESP is already mounted; unmount it before running OliOS."
ok "Dedicated OliOS EFI verified: $ESP (512 MiB, existing and not mounted)."

WORK_DIR="$(mktemp -d /tmp/olios-installer.XXXXXX)"
WORK_FREE_BYTES="$(df -B1 --output=avail "$WORK_DIR" | tail -n1 | tr -d '[:space:]')"
[[ "$WORK_FREE_BYTES" =~ ^[0-9]+$ ]] || die "Could not measure temporary download space."
(( WORK_FREE_BYTES >= 800*1024*1024 )) || die "Less than 800 MiB is available for the verified external app downloads; no partition has been formatted."
log "Downloading and verifying Happ and Arduino IDE before formatting."

HAPP_STAGE="$WORK_DIR/Happ.linux.x64.pkg.tar.zst"
curl -fL --retry 3 --connect-timeout 15 --max-time 900 "$HAPP_URL" -o "$HAPP_STAGE" \
    || die "Could not download Happ. No partition has been formatted."
HAPP_ACTUAL_SHA256="$(sha256sum "$HAPP_STAGE" | awk '{print $1}')"
[[ "$HAPP_ACTUAL_SHA256" == "$HAPP_SHA256" ]] || die "Happ SHA-256 mismatch. No partition has been formatted."
bsdtar -tf "$HAPP_STAGE" > "$WORK_DIR/happ-package-files.txt" || die "Could not inspect the Happ package archive."
HAPP_PKGINFO_ENTRY="$(awk '/(^|\/)\.PKGINFO$/ {print; exit}' "$WORK_DIR/happ-package-files.txt")"
[[ -n "$HAPP_PKGINFO_ENTRY" ]] || die "The Happ package has no .PKGINFO metadata."
bsdtar -xOf "$HAPP_STAGE" "$HAPP_PKGINFO_ENTRY" > "$WORK_DIR/happ.PKGINFO" \
    || die "Could not read the Happ package metadata."
HAPP_PKG_NAME="$(sed -n 's/^pkgname = //p' "$WORK_DIR/happ.PKGINFO" | head -n1)"
HAPP_PKG_ARCH="$(sed -n 's/^arch = //p' "$WORK_DIR/happ.PKGINFO" | head -n1)"
[[ "$HAPP_PKG_NAME" =~ ^[a-z0-9][a-z0-9@._+-]*$ && ( "$HAPP_PKG_ARCH" == "x86_64" || "$HAPP_PKG_ARCH" == "any" ) ]] \
    || die "The downloaded Happ archive is not a valid x86_64 Arch package."
HAPP_DEPENDENCIES=()
while IFS= read -r dependency; do
    package="${dependency%%[<=>]*}"
    [[ "$package" =~ ^[a-zA-Z0-9@._+-]+$ ]] || die "Invalid Happ dependency in package metadata."
    HAPP_DEPENDENCIES+=("$package")
done < <(sed -n 's/^depend = //p' "$WORK_DIR/happ.PKGINFO")
if (( ${#HAPP_DEPENDENCIES[@]} )); then
    mapfile -t HAPP_DEPENDENCIES < <(printf '%s\n' "${HAPP_DEPENDENCIES[@]}" | LC_ALL=C sort -u)
fi

ARDUINO_IDE_STAGE="$WORK_DIR/Arduino-IDE.AppImage"
curl -fL --retry 3 --connect-timeout 15 --max-time 1200 "$ARDUINO_IDE_URL" -o "$ARDUINO_IDE_STAGE" \
    || die "Could not download Arduino IDE. No partition has been formatted."
ARDUINO_IDE_ACTUAL_SHA256="$(sha256sum "$ARDUINO_IDE_STAGE" | awk '{print $1}')"
[[ "$ARDUINO_IDE_ACTUAL_SHA256" == "$ARDUINO_IDE_SHA256" ]] \
    || die "Arduino IDE SHA-256 mismatch. No partition has been formatted."
[[ "$(od -An -t x1 -N4 "$ARDUINO_IDE_STAGE" | tr -d '[:space:]')" == "7f454c46" ]] \
    || die "Arduino IDE download is not an ELF AppImage."
chmod 0755 "$ARDUINO_IDE_STAGE"

# Current Arch and CachyOS kernels depend on the virtual package "initramfs".
# Arch mkinitcpio 42.x no longer advertises it, so create a minimal provider.
# Register it in the live DB for preflight; install it in the target before kernels.
PROVIDER_ROOT="$WORK_DIR/olios-provider-root"
PROVIDER_PKG="$WORK_DIR/olios-initramfs-provider-1.0-3-any.pkg.tar.zst"
mkdir -p "$PROVIDER_ROOT"
cat > "$PROVIDER_ROOT/.PKGINFO" <<PKGINFO
pkgname = olios-initramfs-provider
pkgbase = olios-initramfs-provider
pkgver = 1.0-3
pkgdesc = Local virtual initramfs dependency provider for OliOS kernels
url = https://github.com/Oliray-ka/FOR-ME
builddate = $(date +%s)
packager = OliOS
size = 0
arch = any
license = custom
provides = initramfs
PKGINFO
bsdtar -cf - -C "$PROVIDER_ROOT" .PKGINFO | zstd -q -T0 -19 -o "$PROVIDER_PKG" \
    || die "Could not build the local initramfs provider package."
pacman -U --noconfirm "$PROVIDER_PKG" \
    || die "Could not register the initramfs provider in the live pacman database."
pacman -Qi olios-initramfs-provider | grep -Eq '^Provides[[:space:]]*:[[:space:]]*initramfs$' \
    || die "The live pacman database does not show the initramfs provider."

log "Preflighting the exact OliOS package set before formatting."
KERNEL_PACKAGES=(
    linux linux-headers linux-cachyos
)
PACKAGES=(
    base base-devel mkinitcpio efibootmgr linux-firmware-amdgpu linux-firmware-realtek intel-ucode archlinux-keyring
    sudo git curl wget rsync ca-certificates python python-pip python-pipx python-virtualenv desktop-file-utils
    networkmanager iwd
    telegram-desktop discord
    plasma-desktop plasma-workspace plasma-nm plasma-pa plasma-systemmonitor
    kwin polkit-kde-agent
    sddm sddm-kcm dolphin dolphin-plugins ark konsole systemsettings xdg-desktop-portal xdg-desktop-portal-kde
    qt6-wayland xorg-xwayland
    grub breeze-grub flatpak
    pipewire pipewire-alsa pipewire-pulse pipewire-jack wireplumber pavucontrol
    mesa libva vulkan-radeon vulkan-icd-loader lib32-mesa lib32-libva lib32-vulkan-radeon lib32-vulkan-icd-loader
    xdg-utils xdg-user-dirs noto-fonts noto-fonts-emoji tzdata
    ttf-jetbrains-mono-nerd ttf-material-symbols-variable ttf-cascadia-code-nerd
    cmake ninja ccache pkgconf extra-cmake-modules qt6-tools qt6-base qt6-declarative qt6-shadertools qt6-svg qt6-5compat qt6-multimedia qt6-imageformats
    kglobalaccel kglobalacceld kguiaddons kcoreaddons kconfig kwindowsystem kpipewire krunner baloo networkmanager-qt
    pulseaudio-qt libpipewire aubio libqalculate lm_sensors fftw libx11 protobuf openssl libpulse libsecret ksshaskpass
    wl-clipboard cliphist wl-clip-persist inotify-tools trash-cli jq power-profiles-daemon ffmpeg sdl3 shaderc fontconfig
    quickshell matugen fish foot eza fastfetch starship btop fuzzel swappy satty spectacle slurp grim brightnessctl
    imagemagick ripgrep lazygit pciutils print-manager kde-gtk-config papirus-icon-theme adw-gtk-theme
    ydotool avahi sndio bluez bluez-utils cups fuse2
    breeze-cursors mangohud lib32-mangohud android-tools android-udev libepoxy kcmutils vulkan-headers
    platformio-core platformio-core-udev esptool arduino-cli avrdude openocd
    usbutils picocom steam-devices sdl2 hidapi evtest libinput xkeyboard-config alsa-utils hwdata
)
PACKAGES+=("${HAPP_DEPENDENCIES[@]}")
ALL_PACKAGES=("${PACKAGES[@]}" "${KERNEL_PACKAGES[@]}")
pacman -Sp --print-format '%n' -- "${ALL_PACKAGES[@]}" > /tmp/olios-package-plan.txt \
    || die "One or more packages are unavailable/signature resolution failed. Target has not been formatted."
(( $(wc -l < /tmp/olios-package-plan.txt) > 0 )) || die "Arch returned an empty package plan."

# Do not pre-download packages into the Arch ISO overlay: it is RAM-backed and
# can fill up long before the NVMe root partition does. pacstrap will download
# directly into the target filesystem through a temporary bind mount below.

log "Downloading the pinned Thorium AVX2 AppImage before formatting."
THORIUM_STAGE="$WORK_DIR/Thorium.AppImage"
curl -fL --retry 3 --connect-timeout 15 --max-time 900 "$THORIUM_URL" -o "$THORIUM_STAGE" || die "Could not download Thorium. No partition has been formatted."
THORIUM_ACTUAL_SHA256="$(sha256sum "$THORIUM_STAGE" | awk '{print $1}')"
[[ "$THORIUM_ACTUAL_SHA256" == "$THORIUM_SHA256" ]] || die "Thorium AppImage SHA-256 mismatch. No partition has been formatted."
[[ "$(od -An -t x1 -N4 "$THORIUM_STAGE" | tr -d '[:space:]')" == "7f454c46" ]] || die "Thorium download is not an ELF AppImage."
chmod 0755 "$THORIUM_STAGE"

COMPONENT_SCRIPT="$WORK_DIR/install-components.sh"
curl -fsSL --retry 3 "$REPO_RAW/olios-components/install-from-live.sh" -o "$COMPONENT_SCRIPT" \
    || die "Could not fetch the OliOS component orchestrator. Nothing has been formatted."
chmod 700 "$COMPONENT_SCRIPT"

log "Hardware profile verified."
printf '  Target root : %s (%s)\n' "$TARGET" "$(numfmt --to=iec --suffix=B "$TARGET_BYTES")"
printf '  Parent disk : %s (%s)\n' "$DISK" "$DISK_MODEL"
printf '  Windows EFI : %s on %s (untouched)\n' "$WINDOWS_ESP" "$ESP_DISK"
printf '  OliOS EFI   : %s (512 MiB, existing and verified)\n' "$ESP"
printf '  Root FS     : ext4\n  Bootloader : GRUB + Breeze theme\n'
printf '  Cachy kernel: EEVDF x86-64-v3 + Arch linux fallback\n  Thorium     : M%s AVX2 AppImage (SHA-256 verified)\n' "$THORIUM_VERSION"
printf '  Disk table  : existing p2 and p3; main installer makes no partition-table changes\n'
printf '  Windows EFI : will not be formatted\n'

if (( DRY_RUN )); then
    ok "All preflight checks passed. Dry run: no partitions were changed."
    exit 0
fi

USERNAME="$EXPECTED_USER"
TIMEZONE="$EXPECTED_TIMEZONE"
[[ -f "/usr/share/zoneinfo/$TIMEZONE" ]] || die "Timezone $TIMEZONE was not found."
[[ "$USERNAME" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid configured username."

log "Formatting only $TARGET as ext4."
wipefs --all --force "$TARGET"
mkfs.ext4 -F -L OliOS -O ^64bit,^metadata_csum,^metadata_csum_seed,^orphan_file "$TARGET"
TARGET_UUID="$(blkid -s UUID -o value "$TARGET")"
[[ -n "$TARGET_UUID" ]] || die "Could not read the new root filesystem UUID after formatting."
ok "New root filesystem UUID captured after formatting."
# Mount root before creating its EFI mountpoint: mounting /mnt hides
# any /mnt/efi directory created in the live environment.
mkdir -p "$MNT"
mount "$TARGET" "$MNT"
TARGET_MOUNTED_BY_SCRIPT=1
MOUNTED_ROOT_SOURCE="$(findmnt -rn -T "$MNT" -o SOURCE | head -n1)"
[[ -n "$MOUNTED_ROOT_SOURCE" && "$(readlink -f "$MOUNTED_ROOT_SOURCE")" == "$(readlink -f "$TARGET")" ]] || die "The root mount does not point to the verified OliOS target partition."
mkdir -p "$ESP_MNT"
# pacstrap -c reads the live pacman cache path. Redirect it to the NVMe root
# filesystem so package archives never fill the Arch ISO's RAM-backed overlay.
mkdir -p "$MNT/var/cache/pacman/pkg" /var/cache/pacman/pkg
mount --bind "$MNT/var/cache/pacman/pkg" /var/cache/pacman/pkg
CACHE_BIND_MOUNTED=1
mount "$ESP" "$ESP_MNT"
MOUNTED_ESP_SOURCE="$(findmnt -rn -T "$ESP_MNT" -o SOURCE | head -n1)"
[[ -n "$MOUNTED_ESP_SOURCE" && "$(readlink -f "$MOUNTED_ESP_SOURCE")" == "$(readlink -f "$ESP")" ]] || die "EFI mount verification failed: $ESP_MNT is not the new $ESP partition."
ESP_DEVICE_BYTES="$(blockdev --getsize64 "$ESP")"
(( ESP_DEVICE_BYTES >= 512*1024*1024 )) || die "The mounted OliOS EFI device is smaller than 512 MiB."
# Default pacstrap seeds the target with the live system signing keys and mirrorlist.
# This includes the CachyOS key verified and trusted above.
pacstrap -c "$MNT" "${PACKAGES[@]}"

log "Verifying GRUB and Breeze package contents from the NVMe cache."
GRUB_PACKAGE="$(find "$MNT/var/cache/pacman/pkg" -maxdepth 1 -type f -name 'grub-*.pkg.tar.*' ! -name '*.sig' -print -quit)"
BREEZE_GRUB_PACKAGE="$(find "$MNT/var/cache/pacman/pkg" -maxdepth 1 -type f -name 'breeze-grub-*.pkg.tar.*' ! -name '*.sig' -print -quit)"
[[ -n "$GRUB_PACKAGE" && -n "$BREEZE_GRUB_PACKAGE" ]] || die "GRUB or Breeze GRUB theme is missing from the target cache."
bsdtar -tf "$GRUB_PACKAGE" > "$WORK_DIR/grub-package-files.txt" || die "Could not inspect GRUB package."
bsdtar -tf "$BREEZE_GRUB_PACKAGE" > "$WORK_DIR/breeze-grub-package-files.txt" || die "Could not inspect Breeze GRUB package."
grep -Fxq 'usr/bin/grub-install' "$WORK_DIR/grub-package-files.txt" || die "GRUB package is incomplete."
grep -Fxq 'usr/share/grub/themes/breeze/theme.txt' "$WORK_DIR/breeze-grub-package-files.txt" || die "Breeze GRUB theme package is incomplete."

log "Installing verified Thorium AppImage."
install -d -m 0755 "$MNT/opt/thorium" "$MNT/usr/share/applications" "$MNT/usr/local/bin"
install -m 0755 "$THORIUM_STAGE" "$MNT/opt/thorium/Thorium.AppImage"
ln -sfn /opt/thorium/Thorium.AppImage "$MNT/usr/local/bin/thorium"
cat > "$MNT/usr/share/applications/thorium.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Thorium
GenericName=Web Browser
Comment=Thorium Chromium-based web browser
Exec=/opt/thorium/Thorium.AppImage %U
TryExec=/opt/thorium/Thorium.AppImage
Icon=web-browser
Terminal=false
StartupNotify=true
StartupWMClass=thorium-browser
Categories=Network;WebBrowser;
MimeType=text/html;application/xhtml+xml;application/xml;image/webp;x-scheme-handler/http;x-scheme-handler/https;
DESKTOP
chmod 0644 "$MNT/usr/share/applications/thorium.desktop"

log "Installing official Arduino IDE 2 AppImage."
install -d -m 0755 "$MNT/opt/arduino-ide" "$MNT/usr/share/applications" "$MNT/usr/local/bin"
install -m 0755 "$ARDUINO_IDE_STAGE" "$MNT/opt/arduino-ide/Arduino-IDE.AppImage"
ln -sfn /opt/arduino-ide/Arduino-IDE.AppImage "$MNT/usr/local/bin/arduino-ide"
cat > "$MNT/usr/share/applications/arduino-ide.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Arduino IDE 2
GenericName=Arduino Development Environment
Comment=Develop for Arduino-compatible boards
Exec=/opt/arduino-ide/Arduino-IDE.AppImage %U
TryExec=/opt/arduino-ide/Arduino-IDE.AppImage
Icon=applications-development
Terminal=false
StartupNotify=true
Categories=Development;Electronics;IDE;
MimeType=text/x-arduino;
DESKTOP
chmod 0644 "$MNT/usr/share/applications/arduino-ide.desktop"
# Package archives are already on the target through the cache bind mount.
mkdir -p "$MNT/var/lib/pacman/sync"
cp -a /var/lib/pacman/sync/. "$MNT/var/lib/pacman/sync/"
install -m 0600 "$CACHYOS_KEY_EXPORT" "$MNT/root/olios-cachyos-key.asc"
install -m 0600 "$PROVIDER_PKG" "$MNT/root/olios-initramfs-provider.pkg.tar.zst"
SESSION_FILE="$(find "$MNT/usr/share/wayland-sessions" -maxdepth 1 -type f -name 'plasma*.desktop' -print 2>/dev/null | sort | head -n1)"
[[ -n "$SESSION_FILE" ]] || die "No Plasma Wayland session file was installed."
SESSION_ID="$(basename "$SESSION_FILE" .desktop)"
ESP_UUID="$(blkid -s UUID -o value "$ESP")"
[[ -n "$ESP_UUID" ]] || die "Could not read the new OliOS EFI UUID."
cp /etc/pacman.conf "$MNT/etc/pacman.conf"
cp /etc/pacman.d/mirrorlist "$MNT/etc/pacman.d/mirrorlist"
install -m 0600 "$HAPP_STAGE" "$MNT/root/olios-happ.pkg.tar.zst"

log "Generating fstab; the dedicated OliOS EFI partition is mounted at /efi."
genfstab -U "$MNT" > "$MNT/etc/fstab"
grep -Eq "^UUID=${TARGET_UUID}[[:space:]]+/[[:space:]]" "$MNT/etc/fstab" || die "The verified root UUID is missing from fstab at /."
grep -Eq "^UUID=${ESP_UUID}[[:space:]]+/efi[[:space:]]" "$MNT/etc/fstab" || die "The verified dedicated EFI UUID is missing from fstab at /efi."
sed -i -E '/[[:space:]]\/efi[[:space:]]/ { s/(^|,)fmask=[^,]+/\1fmask=0077/; s/(^|,)dmask=[^,]+/\1dmask=0077/; }' "$MNT/etc/fstab"

# Generate a one-time password for the autologin account. SDDM logs in automatically,
# but sudo still requires a real password. The user-owned file is mode 0600.
INITIAL_PASSWORD="$(openssl rand -base64 24 | tr -d '\n')"
INITIAL_PASSWORD_HASH="$(printf '%s' "$INITIAL_PASSWORD" | openssl passwd -6 -stdin)"
[[ "$INITIAL_PASSWORD_HASH" == '$6$'* ]] || die "Could not generate the initial password hash."

log "Configuring locale, accounts, Wayland session and essential services."
arch-chroot "$MNT" /bin/bash -s -- "$USERNAME" "$TIMEZONE" "$INITIAL_PASSWORD_HASH" "$SESSION_ID" "$ESP_UUID" "$WINDOWS_ESP_UUID" <<'CHROOT'
set -Eeuo pipefail
USERNAME="$1"
TIMEZONE="$2"
PASSWORD_HASH="$3"
SESSION_ID="$4"
ESP_UUID="$5"
WINDOWS_ESP_UUID="$6"

ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc
sed -i 's/^#ru_RU.UTF-8 UTF-8/ru_RU.UTF-8 UTF-8/' /etc/locale.gen
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
cat > /etc/locale.conf <<'LOCALE'
LANG=ru_RU.UTF-8
LC_MESSAGES=ru_RU.UTF-8
LOCALE
cat > /etc/vconsole.conf <<'VCONSOLE'
KEYMAP=us
VCONSOLE
echo 'olios' > /etc/hostname
cat > /etc/olios-release <<'RELEASE'
NAME="OliOS"
PRETTY_NAME="OliOS (Arch Linux base)"
ID=olios
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="1;33"
HOME_URL="https://github.com/Oliray-ka/FOR-ME"
SUPPORT_URL="https://github.com/Oliray-ka/FOR-ME/issues"
BUG_REPORT_URL="https://github.com/Oliray-ka/FOR-ME/issues"
RELEASE
cat > /etc/hosts <<'HOSTS'
127.0.0.1 localhost
::1 localhost
127.0.1.1 olios.localdomain olios
HOSTS

getent group wheel >/dev/null || groupadd wheel
useradd --create-home --groups wheel --shell /bin/bash "$USERNAME"
usermod --password "$PASSWORD_HASH" "$USERNAME"
passwd --lock root
install -d -m 0755 /etc/sudoers.d
printf '%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers.d/10-wheel
chmod 0440 /etc/sudoers.d/10-wheel
visudo -cf /etc/sudoers.d/10-wheel

# Use NetworkManager with iwd as its Wi-Fi backend. The iwd service is enabled.
install -d /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/20-wifi-backend.conf <<'IWD'
[device]
wifi.backend=iwd
IWD

# Register the virtual initramfs provider in the target before installing kernels.
pacman-key --init
pacman-key --populate archlinux
pacman-key --import /root/olios-cachyos-key.asc
pacman-key --lsign-key F3B607488DB35A47
rm -f /root/olios-cachyos-key.asc
pacman -U --noconfirm /root/olios-initramfs-provider.pkg.tar.zst
rm -f /root/olios-initramfs-provider.pkg.tar.zst
pacman -S --needed --noconfirm linux linux-headers linux-cachyos
mkinitcpio -P
[[ -s /boot/vmlinuz-linux && -s /boot/initramfs-linux.img ]] || { echo "The Arch fallback kernel or initramfs is missing." >&2; exit 1; }
[[ -s /boot/vmlinuz-linux-cachyos && -s /boot/initramfs-linux-cachyos.img ]] || { echo "The CachyOS kernel or initramfs is missing." >&2; exit 1; }
pacman -U --noconfirm /root/olios-happ.pkg.tar.zst
rm -f /root/olios-happ.pkg.tar.zst

systemctl enable sddm.service
systemctl enable NetworkManager.service
systemctl enable iwd.service
systemctl enable systemd-timesyncd.service
systemctl enable fstrim.timer
systemctl enable power-profiles-daemon.service
systemctl enable bluetooth.service
systemctl enable cups.service
systemctl enable avahi-daemon.service
systemctl set-default graphical.target

install -d -m 0755 /etc/sddm.conf.d
cat > /etc/sddm.conf.d/10-olios-autologin.conf <<EOF
[Autologin]
User=$USERNAME
Session=$SESSION_ID
Relogin=false
EOF
cat > /etc/sddm.conf.d/20-olios-cursor.conf <<'SDDM'
[Theme]
CursorTheme=breeze_cursors
CursorSize=24
SDDM

# GRUB installs to the new OliOS ESP; Windows is chainloaded from its untouched ESP.
set_grub_default() {
    local key="$1" value="$2"
    if grep -q "^$key=" /etc/default/grub; then
        sed -i "/^$key=/c\\$key=$value" /etc/default/grub
    else
        printf '%s=%s\n' "$key" "$value" >> /etc/default/grub
    fi
}
set_grub_default GRUB_DEFAULT '"0"'
set_grub_default GRUB_TIMEOUT '8'
set_grub_default GRUB_TIMEOUT_STYLE 'menu'
set_grub_default GRUB_DISTRIBUTOR '"OliOS"'
set_grub_default GRUB_GFXMODE 'auto'
set_grub_default GRUB_GFXPAYLOAD_LINUX 'keep'
set_grub_default GRUB_THEME '"/usr/share/grub/themes/breeze/theme.txt"'
set_grub_default GRUB_DISABLE_OS_PROBER 'true'
set_grub_default GRUB_PRELOAD_MODULES '"part_gpt fat"'

cat >> /etc/grub.d/40_custom <<EOF

menuentry 'Windows Boot Manager' --class windows --class os {
    insmod part_gpt
    insmod fat
    search --no-floppy --fs-uuid --set=root $WINDOWS_ESP_UUID
    chainloader /EFI/Microsoft/Boot/bootmgfw.efi
}
EOF

if [[ -L /efi/EFI/OliOS ]]; then
    echo "EFI/OliOS is a symlink; refusing to remove or write through it." >&2
    exit 1
fi
if [[ -e /efi/EFI/OliOS && ! -d /efi/EFI/OliOS ]]; then
    echo "EFI/OliOS exists but is not a directory." >&2
    exit 1
fi

# The previous installer duplicated the old OliOS payload on the tiny Windows
# ESP before writing GRUB. Remove only OliOS-owned paths; never touch Microsoft
# or any other vendor directory. The old Linux root is intentionally reformatted.
echo "Removing stale OliOS-only EFI files to make room for the fresh GRUB install."
rm -rf -- /efi/EFI/OliOS
shopt -s nullglob
OLD_OLIOS_EFI_BACKUPS=(/efi/EFI/OliOS-backup-*)
for old_backup in "${OLD_OLIOS_EFI_BACKUPS[@]}"; do
    [[ -d "$old_backup" && ! -L "$old_backup" ]] || {
        echo "Unexpected non-directory OliOS EFI backup: $old_backup" >&2
        exit 1
    }
    rm -rf -- "$old_backup"
done
shopt -u nullglob

EFI_MOUNT_SOURCE="$(findmnt -rn -T /efi -o SOURCE | head -n1)"
EXPECTED_EFI_DEVICE="$(blkid -U "$ESP_UUID" 2>/dev/null || true)"
[[ -n "$EFI_MOUNT_SOURCE" && -n "$EXPECTED_EFI_DEVICE" && "$(readlink -f "$EFI_MOUNT_SOURCE")" == "$(readlink -f "$EXPECTED_EFI_DEVICE")" ]] || {
    echo "FATAL: /efi is not mounted from the dedicated OliOS EFI UUID. Refusing to run GRUB." >&2
    exit 1
}
EFI_TOTAL_BYTES="$(df -PB1 /efi | awk 'END {print $2}')"
[[ "$EFI_TOTAL_BYTES" =~ ^[0-9]+$ ]] && (( EFI_TOTAL_BYTES >= 500*1024*1024 )) || {
    echo "FATAL: /efi is smaller than the dedicated 512 MiB OliOS EFI. Refusing to run GRUB." >&2
    exit 1
}
ESP_FREE_AFTER_CLEANUP="$(df -PB1 /efi | awk 'END {print $4}')"
[[ "$ESP_FREE_AFTER_CLEANUP" =~ ^[0-9]+$ ]] || { echo "Cannot measure free EFI space after cleanup." >&2; exit 1; }
(( ESP_FREE_AFTER_CLEANUP >= 64*1024*1024 )) || {
    echo "Less than 64 MiB remains on the dedicated OliOS EFI after cleanup." >&2
    exit 1
}

# Remove obsolete Linux boot entries before installing a fresh GRUB entry.
while IFS=$'\t' read -r old_id old_label; do
    [[ "$old_id" =~ ^[0-9A-Fa-f]{4}$ ]] || continue
    case "${old_label,,}" in
        *furros*|*furos*|*olios\ refind*|*olios\ grub*|olios)
            efibootmgr --bootnum "$old_id" --delete-bootnum
            ;;
    esac
done < <(efibootmgr | sed -nE 's/^Boot([0-9A-Fa-f]{4})\*?[[:space:]]+(.*)$/\1\t\2/p')

grub-install --target=x86_64-efi --efi-directory=/efi --bootloader-id=OliOS --compress=xz --recheck
grub-mkconfig -o /boot/grub/grub.cfg
grep -Fq 'Windows Boot Manager' /boot/grub/grub.cfg
grep -Fq 'linux-cachyos' /boot/grub/grub.cfg
grep -Fq 'vmlinuz-linux' /boot/grub/grub.cfg

# No ZRAM, passwordless sudo, empty account password, or unrelated hardware drivers.
CHROOT

# Copy only saved Wi-Fi profiles with root-only permissions. Both sources are optional.
if [[ -d /var/lib/iwd ]]; then
    shopt -s nullglob
    IWD_PROFILES=(/var/lib/iwd/*.psk /var/lib/iwd/*.open /var/lib/iwd/*.8021x)
    if (( ${#IWD_PROFILES[@]} )); then
        install -d -m 0700 -o root -g root "$MNT/var/lib/iwd"
        for profile in "${IWD_PROFILES[@]}"; do
            [[ -f "$profile" ]] && install -m 0600 -o root -g root "$profile" "$MNT/var/lib/iwd/$(basename "$profile")"
        done
    fi
    shopt -u nullglob
fi
if [[ -d /etc/NetworkManager/system-connections ]]; then
    shopt -s nullglob
    NM_PROFILES=(/etc/NetworkManager/system-connections/*.nmconnection)
    if (( ${#NM_PROFILES[@]} )); then
        install -d -m 0700 -o root -g root "$MNT/etc/NetworkManager/system-connections"
        for profile in "${NM_PROFILES[@]}"; do
            [[ -f "$profile" ]] && install -m 0600 -o root -g root "$profile" "$MNT/etc/NetworkManager/system-connections/$(basename "$profile")"
        done
    fi
    shopt -u nullglob
fi

log "Verifying the GRUB UEFI entry created by grub-install."
GRUB_BOOT_ID="$(efibootmgr | sed -nE 's/^Boot([0-9A-Fa-f]{4})\*?[[:space:]]+OliOS$/\1/p' | tail -n1)"
[[ "$GRUB_BOOT_ID" =~ ^[0-9A-Fa-f]{4}$ ]] || die "grub-install did not create an OliOS UEFI entry."
CURRENT_BOOT_ORDER="$(efibootmgr | sed -n 's/^BootOrder: //p' | tr -d '[:space:]')"
[[ -n "$CURRENT_BOOT_ORDER" ]] || die "Cannot read BootOrder after creating the OliOS entry."
NEW_BOOT_ORDER="$GRUB_BOOT_ID"
IFS=',' read -r -a ORDER_ENTRIES <<<"$CURRENT_BOOT_ORDER"
for entry in "${ORDER_ENTRIES[@]}"; do
    [[ -n "$entry" && "${entry^^}" != "${GRUB_BOOT_ID^^}" ]] || continue
    NEW_BOOT_ORDER+=",$entry"
done
efibootmgr --bootorder "$NEW_BOOT_ORDER"

printf 'OliOS initial password: %s\n\nChange it after first login with: passwd\n' "$INITIAL_PASSWORD" \
    > "$MNT/home/$USERNAME/OLIOS-INITIAL-PASSWORD.txt"
chown "$USERNAME:$USERNAME" "$MNT/home/$USERNAME/OLIOS-INITIAL-PASSWORD.txt"
chmod 0600 "$MNT/home/$USERNAME/OLIOS-INITIAL-PASSWORD.txt"
unset INITIAL_PASSWORD INITIAL_PASSWORD_HASH

log "Installing the prebuilt OliOS components and scheduling Caelestia first-login setup."
if ! OLIOS_INSTALL_MAYONNAISE=1 MAYONNAISE_JOBS=2 OLIOS_INSTALL_BOTTLES=1 \
    bash "$COMPONENT_SCRIPT" "$MNT" "$USERNAME"; then
    die "A required desktop component failed. The system was not rebooted; inspect $MNT/var/log/olios-components.log."
fi

mkdir -p "$MNT/var/log"
cp "$LOG_FILE" "$MNT/var/log/olios-install.log" || true
sync
if (( CACHE_BIND_MOUNTED )); then
    umount /var/cache/pacman/pkg
    CACHE_BIND_MOUNTED=0
fi
umount -R "$MNT"
TARGET_MOUNTED_BY_SCRIPT=0
sync

ok "OliOS $OLIOS_VERSION installation completed."
printf '\nSystem     : OliOS\nUser       : %s\nRoot       : %s (ext4)\nEFI        : %s (existing dedicated OliOS EFI, 512 MiB)\nWindows EFI: %s (untouched)\nBootloader : GRUB + Breeze\nKernel     : linux-cachyos EEVDF + Arch linux fallback\nThorium    : M%s AVX2 AppImage\nPassword   : ~/OLIOS-INITIAL-PASSWORD.txt (mode 0600)\nLog        : /var/log/olios-install.log\n' "$USERNAME" "$TARGET" "$ESP" "$WINDOWS_ESP" "$THORIUM_VERSION"
printf '\n[OliOS] Rebooting into OliOS.\n'
sync
reboot
