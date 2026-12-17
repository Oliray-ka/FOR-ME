#!/usr/bin/env bash
# Continue an interrupted OliOS installation after GRUB has been installed.
# Never formats, repartitions, or reinstalls the base system.
set -Eeuo pipefail
export LANG=C LC_ALL=C
ROOT_PART=/dev/nvme0n1p2
ESP_PART=/dev/nvme0n1p3
MNT=/mnt
REPO_RAW=https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main
LOG=/tmp/olios-resume.log
ROOT_MOUNTED_BY_SCRIPT=0
ESP_MOUNTED_BY_SCRIPT=0
log(){ printf '\n[OliOS resume] %s\n' "$*" | tee -a "$LOG"; }
die(){ printf '\n[OliOS resume] ERROR: %s\n' "$*" | tee -a "$LOG" >&2; exit 1; }
cleanup(){
  sync || true
  if (( ESP_MOUNTED_BY_SCRIPT )); then umount "$MNT/efi" || true; fi
  if (( ROOT_MOUNTED_BY_SCRIPT )); then umount "$MNT" || true; fi
}
trap cleanup EXIT
[[ "$EUID" -eq 0 ]] || die 'Run from the Arch ISO terminal as root.'
[[ -d /sys/firmware/efi/efivars ]] || die 'Arch ISO was not booted in UEFI mode.'
command -v efibootmgr >/dev/null 2>&1 || die 'efibootmgr is missing.'
command -v genfstab >/dev/null 2>&1 || die 'genfstab is missing.'
[[ "$(lsblk -dnro FSTYPE "$ROOT_PART" 2>/dev/null)" == ext4 ]] || die "$ROOT_PART is not ext4; refusing to touch another partition."
[[ "$(lsblk -dnro FSTYPE "$ESP_PART" 2>/dev/null)" == vfat ]] || die "$ESP_PART is not FAT; refusing to touch another partition."
mkdir -p "$MNT"
if mountpoint -q "$MNT"; then
  [[ "$(readlink -f "$(findmnt -rn -T "$MNT" -o SOURCE | head -n1)")" == "$(readlink -f "$ROOT_PART")" ]] || die "/mnt is mounted from another device."
else
  mount "$ROOT_PART" "$MNT"
  ROOT_MOUNTED_BY_SCRIPT=1
fi
[[ -f "$MNT/etc/os-release" && -d "$MNT/home/oliray" ]] || die 'Existing OliOS root/user not found on p2.'
[[ -s "$MNT/boot/grub/grub.cfg" ]] || die 'GRUB configuration is missing; refusing to reinstall it.'
[[ -s "$MNT/boot/vmlinuz-linux" && -s "$MNT/boot/vmlinuz-linux-cachyos" ]] || die 'Expected Arch and CachyOS kernels are missing.'
mkdir -p "$MNT/efi"
if mountpoint -q "$MNT/efi"; then
  [[ "$(readlink -f "$(findmnt -rn -T "$MNT/efi" -o SOURCE | head -n1)")" == "$(readlink -f "$ESP_PART")" ]] || die "/mnt/efi is mounted from another device."
else
  mount "$ESP_PART" "$MNT/efi"
  ESP_MOUNTED_BY_SCRIPT=1
fi
GRUB_EFI="$MNT/efi/EFI/OliOS/grubx64.efi"
[[ -s "$GRUB_EFI" ]] || die 'GRUB EFI executable is missing from the dedicated OliOS ESP.'
ROOT_UUID="$(blkid -s UUID -o value "$ROOT_PART")"
ESP_UUID="$(blkid -s UUID -o value "$ESP_PART")"
[[ -n "$ROOT_UUID" && -n "$ESP_UUID" ]] || die 'Could not read root/EFI UUIDs.'
log 'Regenerating fstab from the mounted root and EFI partitions.'
genfstab -U "$MNT" > "$MNT/etc/fstab.resume"
grep -Eq "^UUID=${ROOT_UUID}[[:space:]]+/[[:space:]]" "$MNT/etc/fstab.resume" || die 'fstab does not identify p2 as /.'
grep -Eq "^UUID=${ESP_UUID}[[:space:]]+/efi[[:space:]]" "$MNT/etc/fstab.resume" || die 'fstab does not identify p3 as /efi.'
sed -i -E '/[[:space:]]\/efi[[:space:]]/ { s/(^|,)fmask=[^,]+/\1fmask=0077/; s/(^|,)dmask=[^,]+/\1dmask=0077/; }' "$MNT/etc/fstab.resume"
mv -f "$MNT/etc/fstab.resume" "$MNT/etc/fstab"
log 'Checking the existing OliOS UEFI entry.'
BOOT_ID="$(efibootmgr | sed -nE 's/^Boot([0-9A-Fa-f]{4})\*?[[:space:]]+OliOS([[:space:]].*)?$/\1/p' | tail -n1)"
if [[ ! "$BOOT_ID" =~ ^[0-9A-Fa-f]{4}$ ]]; then
  efibootmgr --create --disk /dev/nvme0n1 --part 3 --label OliOS --loader '\EFI\OliOS\grubx64.efi' || die 'Could not create OliOS UEFI entry.'
  BOOT_ID="$(efibootmgr | sed -nE 's/^Boot([0-9A-Fa-f]{4})\*?[[:space:]]+OliOS([[:space:]].*)?$/\1/p' | tail -n1)"
fi
[[ "$BOOT_ID" =~ ^[0-9A-Fa-f]{4}$ ]] || die 'OliOS UEFI entry is not visible to efibootmgr.'
CURRENT_ORDER="$(efibootmgr | sed -n 's/^BootOrder: //p' | tr -d '[:space:]')"
if [[ -n "$CURRENT_ORDER" ]]; then
  NEW_ORDER="$BOOT_ID"
  IFS=',' read -r -a ORDER_ITEMS <<< "$CURRENT_ORDER"
  for item in "${ORDER_ITEMS[@]}"; do
    if [[ -n "$item" && "${item^^}" != "${BOOT_ID^^}" ]]; then NEW_ORDER+=",${item}"; fi
  done
  efibootmgr --bootorder "$NEW_ORDER" || log 'WARNING: firmware refused BootOrder update; preserving the existing entry.'
fi
log 'Repairing the missing per-user primary group from the interrupted installer.'
arch-chroot "$MNT" /bin/bash -s -- oliray <<'REPAIR_GROUP'
set -Eeuo pipefail
id oliray >/dev/null 2>&1 || { echo "User oliray is missing; refusing to create a replacement account blindly." >&2; exit 1; }
getent group oliray >/dev/null 2>&1 || groupadd oliray
usermod -g oliray oliray
[[ -f /home/oliray/OLIOS-INITIAL-PASSWORD.txt ]] && chown oliray:oliray /home/oliray/OLIOS-INITIAL-PASSWORD.txt
REPAIR_GROUP

log 'Running the remaining OliOS desktop/component stage.'
COMPONENT_SCRIPT=/tmp/olios-components-resume.sh
curl -fsSL --retry 5 --retry-all-errors "$REPO_RAW/olios-components/install-from-live.sh" -o "$COMPONENT_SCRIPT" || die 'Could not download component stage.'
bash -n "$COMPONENT_SCRIPT" || die 'Downloaded component script failed bash syntax validation.'
OLIOS_INSTALL_MAYONNAISE=1 MAYONNAISE_JOBS=2 OLIOS_INSTALL_BOTTLES=1 bash "$COMPONENT_SCRIPT" "$MNT" oliray || die 'Component stage failed; see /mnt/var/log/olios-components.log.'
install -d -m 0755 "$MNT/var/log"
cp "$LOG" "$MNT/var/log/olios-resume.log"
sync
log 'Continuation completed. No partition was formatted and no partition table was changed.'
log "Root: $ROOT_PART | EFI: $ESP_PART | UEFI entry: Boot$BOOT_ID"
log 'You can now reboot.'
