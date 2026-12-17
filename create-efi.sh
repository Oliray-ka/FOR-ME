#!/usr/bin/env bash
# OliOS standalone EFI partition creator 0.1.1
# Run from the official Arch ISO as root. This script only prepares nvme0n1p3.
set -Eeuo pipefail
export LANG=C LC_ALL=C

DISK="/dev/nvme0n1"
ROOT_PART="/dev/nvme0n1p2"
GAMES_PART="/dev/nvme0n1p1"
EXPECTED_MODEL="PSEJN512GA87EC0"
ESP_GUID="c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
SECTOR_SIZE=512
ESP_SECTORS=$((512 * 1024 * 1024 / SECTOR_SIZE))
ALIGN_SECTORS=$((1024 * 1024 / SECTOR_SIZE))

printf '\nOliOS EFI partition creator 0.1.1\n'
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }
ok()  { printf '[OK] %s\n' "$*"; }
log() { printf '[OliOS EFI] %s\n' "$*"; }

[[ "$EUID" -eq 0 ]] || die "Run as root."
[[ -b "$DISK" && -b "$ROOT_PART" && -b "$GAMES_PART" ]] || die "Expected NVMe disk or partitions are missing."
[[ "$(lsblk -dnro MODEL "$DISK" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')" == "$EXPECTED_MODEL" ]] || die "Wrong NVMe model; refusing to modify this disk."
[[ "$(lsblk -dnro PTTYPE "$DISK" | tr -d '[:space:]')" == "gpt" ]] || die "Target disk is not GPT."
[[ "$(lsblk -dnro TRAN "$DISK" | tr -d '[:space:]')" == "nvme" ]] || die "Target is not NVMe."
[[ "$(lsblk -dnro FSTYPE "$GAMES_PART" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')" == "ntfs" ]] || die "p1 is not the expected NTFS games partition."
[[ "$(lsblk -dnro FSTYPE "$ROOT_PART" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')" == "ext4" ]] || die "p2 is not the expected ext4 OliOS partition."

is_mounted() {
    local wanted source
    wanted="$(readlink -f "$1")"
    while IFS= read -r source; do
        source="${source%%\[*}"
        [[ -n "$source" && "$(readlink -f "$source" 2>/dev/null || true)" == "$wanted" ]] && return 0
    done < <(findmnt -rn -o SOURCE 2>/dev/null || true)
    return 1
}
is_mounted "$ROOT_PART" && die "p2 is mounted. Reboot into Arch ISO and try again."
is_mounted "$GAMES_PART" && die "p1 is mounted. Unmount it before continuing."

PART_DUMP="$(sfdisk --dump "$DISK")" || die "Cannot read GPT."
PART_COUNT="$(grep -Ec "^$DISK"'p[0-9]+[[:space:]]*:' <<<"$PART_DUMP" || true)"
# Read p2 geometry directly from the kernel; do not parse sfdisk's
# whitespace-sensitive human-readable output.
ROOT_START="$(blockdev --getstartsector "$ROOT_PART")" || die "Cannot read p2 start sector."
ROOT_SIZE="$(blockdev --getsz "$ROOT_PART")" || die "Cannot read p2 size."
[[ "$ROOT_START" =~ ^[0-9]+$ && "$ROOT_SIZE" =~ ^[0-9]+$ ]] || die "Invalid p2 geometry."
DISK_SECTORS="$(blockdev --getsz "$DISK")"
(( $(blockdev --getss "$DISK") == SECTOR_SIZE )) || die "Unexpected logical sector size."

if (( PART_COUNT == 3 )); then
    ESP="${DISK}p3"
    [[ -b "$ESP" ]] || die "GPT has p3 but its device node is missing."
    [[ "$(lsblk -dnro PARTTYPE "$ESP" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" == "$ESP_GUID" ]] || die "p3 exists but is not an EFI System Partition. No changes made."
    ESP_BYTES="$(blockdev --getsize64 "$ESP")"
    (( ESP_BYTES >= 511*1024*1024 && ESP_BYTES <= 513*1024*1024 )) || die "Existing p3 is not approximately 512 MiB."
    ESP_FS="$(lsblk -dnro FSTYPE "$ESP" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
    if [[ "$ESP_FS" == "vfat" ]]; then
        ok "The 512 MiB EFI partition already exists and is FAT32: $ESP"
        exit 0
    fi
    [[ -z "$ESP_FS" ]] || die "Existing p3 has unexpected filesystem '$ESP_FS'; refusing to format it."
    log "Formatting the existing empty EFI partition as FAT32."
    mkfs.fat -F32 -n OLIOS "$ESP"
    ok "EFI partition ready: $ESP (512 MiB)."
    exit 0
fi

(( PART_COUNT == 2 )) || die "Expected exactly p1 and p2; found $PART_COUNT partitions. No changes made."

CURRENT_END=$((ROOT_START + ROOT_SIZE))
NEW_ESP_START=$(((CURRENT_END + ALIGN_SECTORS - 1) / ALIGN_SECTORS * ALIGN_SECTORS))
NEW_ROOT_SIZE="$ROOT_SIZE"
RESIZE_ROOT=0
if (( NEW_ESP_START + ESP_SECTORS > DISK_SECTORS - 34 )); then
    RESERVE_SECTORS=$((513 * 1024 * 1024 / SECTOR_SIZE))
    NEW_ROOT_SIZE=$((ROOT_SIZE - RESERVE_SECTORS))
    NEW_ESP_START=$(((ROOT_START + NEW_ROOT_SIZE + ALIGN_SECTORS - 1) / ALIGN_SECTORS * ALIGN_SECTORS))
    RESIZE_ROOT=1
fi
(( NEW_ROOT_SIZE > 0 && NEW_ESP_START + ESP_SECTORS <= DISK_SECTORS - 34 )) || die "Not enough free space for the 512 MiB EFI partition."

if (( RESIZE_ROOT )); then
    log "Free space is insufficient. Shrinking only the disposable OliOS p2 partition."
    printf '%s, %s\n' "$ROOT_START" "$NEW_ROOT_SIZE" | sfdisk --no-act --partno 2 "$DISK"
    printf '%s, %s\n' "$ROOT_START" "$NEW_ROOT_SIZE" | sfdisk --partno 2 "$DISK"
    partx -u "$DISK"
    udevadm settle
else
    log "There is already enough unallocated space after p2; no shrink needed."
fi

log "Creating the 512 MiB EFI partition as p3."
sfdisk --append "$DISK" <<EOF
start=$NEW_ESP_START, size=$ESP_SECTORS, type=$ESP_GUID, name="OliOS EFI"
EOF
partx -u "$DISK"
udevadm settle
ESP="${DISK}p3"
[[ -b "$ESP" ]] || die "p3 device node did not appear. Do not rerun blindly; inspect the partition table."
[[ "$(lsblk -dnro PARTTYPE "$ESP" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" == "$ESP_GUID" ]] || die "New p3 has the wrong partition type."
ESP_BYTES="$(blockdev --getsize64 "$ESP")"
(( ESP_BYTES >= 511*1024*1024 && ESP_BYTES <= 513*1024*1024 )) || die "New p3 is not approximately 512 MiB."
mkfs.fat -F32 -n OLIOS "$ESP"
ok "Created and formatted $ESP (512 MiB). No other partition was formatted."
