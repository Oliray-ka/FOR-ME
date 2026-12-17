#!/usr/bin/env bash
# OliOS standalone EFI partition preparer
# Run from the official Arch ISO as root. It creates p3 and only shrinks p2 when safely required.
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

printf '\nHello, Oli!\n'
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
# lsblk provides the start sector; blockdev --getsz provides the size in sectors.
ROOT_START="$(lsblk -dnro START "$ROOT_PART" | tr -d '[:space:]')" || die "Cannot read p2 start sector."
ROOT_SIZE="$(blockdev --getsz "$ROOT_PART")" || die "Cannot read p2 size."
[[ "$ROOT_START" =~ ^[0-9]+$ && "$ROOT_SIZE" =~ ^[0-9]+$ ]] || die "Invalid p2 geometry."
DISK_SECTORS="$(blockdev --getsz "$DISK")"
(( $(blockdev --getss "$DISK") == SECTOR_SIZE )) || die "Unexpected logical sector size."

if (( PART_COUNT == 3 )); then
    ESP="${DISK}p3"
    [[ -b "$ESP" ]] || die "GPT has p3 but its device node is missing."
    is_mounted "$ESP" && die "p3 is already mounted. Unmount it before preparing EFI."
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
    log "Free space is insufficient. Shrinking the ext4 filesystem before its partition."
    printf '%s, %s\n' "$ROOT_START" "$NEW_ROOT_SIZE" | sfdisk --no-act --partno 2 "$DISK"

    # Shrink ext4 offline first. Never move a partition boundary inward while
    # the filesystem still extends beyond that boundary.
    if e2fsck -f -p "$ROOT_PART"; then
        FSCK_STATUS=0
    else
        FSCK_STATUS=$?
    fi
    (( FSCK_STATUS == 0 || FSCK_STATUS == 1 || FSCK_STATUS == 2 )) || die "ext4 consistency check failed (e2fsck status $FSCK_STATUS); partition table was not changed."
    e2fsck -f -n "$ROOT_PART" || die "ext4 is not clean after its repair check; partition table was not changed."

    NEW_ROOT_BYTES=$((NEW_ROOT_SIZE * SECTOR_SIZE))
    NEW_ROOT_MIB=$((NEW_ROOT_BYTES / 1048576 - 16))
    (( NEW_ROOT_MIB >= 1024 )) || die "The proposed root partition would be too small to resize safely."
    resize2fs "$ROOT_PART" "${NEW_ROOT_MIB}M" || die "Could not shrink the ext4 filesystem; partition table was not changed."

    FS_HEADER="$(dumpe2fs -h "$ROOT_PART" 2>/dev/null)" || die "Could not read the resized ext4 filesystem header."
    FS_BLOCKS="$(awk -F: '/^Block count:/ {gsub(/[[:space:]]/, "", $2); print $2; exit}' <<<"$FS_HEADER")"
    FS_BLOCK_SIZE="$(awk -F: '/^Block size:/ {gsub(/[[:space:]]/, "", $2); print $2; exit}' <<<"$FS_HEADER")"
    [[ "$FS_BLOCKS" =~ ^[0-9]+$ && "$FS_BLOCK_SIZE" =~ ^[0-9]+$ ]] || die "Could not verify the resized ext4 filesystem."
    (( FS_BLOCKS * FS_BLOCK_SIZE <= NEW_ROOT_BYTES )) || die "Resized ext4 filesystem still exceeds the planned root partition."

    printf '%s, %s\n' "$ROOT_START" "$NEW_ROOT_SIZE" | sfdisk --partno 2 "$DISK"
    partx -u "$DISK"
    udevadm settle
    [[ "$(blockdev --getsz "$ROOT_PART")" == "$NEW_ROOT_SIZE" ]] || die "Kernel did not accept the new p2 size."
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
is_mounted "$ESP" && die "New p3 unexpectedly appeared mounted; refusing to format it."
[[ "$(lsblk -dnro PARTTYPE "$ESP" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" == "$ESP_GUID" ]] || die "New p3 has the wrong partition type."
ESP_BYTES="$(blockdev --getsize64 "$ESP")"
(( ESP_BYTES >= 511*1024*1024 && ESP_BYTES <= 513*1024*1024 )) || die "New p3 is not approximately 512 MiB."
mkfs.fat -F32 -n OLIOS "$ESP"
ok "Created and formatted $ESP (512 MiB). No other partition was formatted."
