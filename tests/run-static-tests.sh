#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALLER="$ROOT/install.sh"
CREATOR="$ROOT/create-efi.sh"
fail() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }
pass() { printf '[PASS] %s\n' "$*"; }

bash -n "$INSTALLER" || fail "Installer Bash syntax"
bash -n "$CREATOR" || fail "EFI creator Bash syntax"
pass "Active installer and EFI creator syntax"

HELP_OUTPUT="$(bash "$INSTALLER" --help)"
grep -Fq 'OliOS 0.3.5 installer' <<<"$HELP_OUTPUT" || fail "Installer help version"
grep -Fq 'Oli, Hi!' "$INSTALLER" || fail "Startup greeting missing"
grep -Fq 'OLIOS_VERSION="0.3.5"' "$INSTALLER" || fail "Installer version mismatch"
pass "Installer greeting, version and help"

grep -Fq 'TARGET_DEFAULT="/dev/nvme0n1p2"' "$INSTALLER" || fail "Wrong fixed root target"
grep -Fq 'EXPECTED_DISK_MODEL="PSEJN512GA87EC0"' "$INSTALLER" || fail "SSD model guard missing"
grep -Fq 'EXPECTED_USER="oliray"' "$INSTALLER" || fail "Configured username missing"
grep -Fq 'EXPECTED_TIMEZONE="Europe/Moscow"' "$INSTALLER" || fail "Configured timezone missing"
grep -Fq 'pacstrap -K -c "$MNT" "${PACKAGES[@]}"' "$INSTALLER" || fail "Core package installation missing"
grep -Fq 'grub-install --target=x86_64-efi --efi-directory=/efi --bootloader-id=OliOS --compress=xz --recheck' "$INSTALLER" || fail "GRUB UEFI installation missing"
grep -Fq 'search --no-floppy --fs-uuid --set=root $WINDOWS_ESP_UUID' "$INSTALLER" || fail "Windows EFI chainload target missing"
grep -Fq 'chainloader /EFI/Microsoft/Boot/bootmgfw.efi' "$INSTALLER" || fail "Windows Boot Manager entry missing"
grep -Fq 'efibootmgr --bootorder "$NEW_BOOT_ORDER"' "$INSTALLER" || fail "OliOS boot priority missing"
if grep -Eq 'sfdisk --append|sfdisk --partno|mkfs\.fat' "$INSTALLER"; then fail "Main installer modifies or formats the EFI partition"; fi
pass "Fixed target guards, UEFI installation and Windows preservation"

PACKAGE_BLOCK="$(sed -n '/^PACKAGES=(/,/^)/p' "$INSTALLER")"
for required in 'plasma-desktop plasma-workspace' 'networkmanager iwd' 'linux-firmware-amdgpu linux-firmware-realtek' 'pipewire pipewire-alsa pipewire-pulse' 'mesa libva vulkan-radeon'; do
    grep -Fq "$required" <<<"$PACKAGE_BLOCK" || fail "Missing core package group: $required"
done
if grep -Eiq 'telegram|discord|arduino|platformio|bottles|thorium|happ|flatpak|mangohud|android-tools|quickshell|matugen|breeze-grub' <<<"$PACKAGE_BLOCK"; then
    fail "Optional application or third-party desktop package remains in the core package list"
fi
if grep -Eq 'pacman -Sp|ALL_PACKAGES|ARDUINO_IDE|COMPONENT_SCRIPT|install-components\.sh|olios-caelestia-first-login' "$INSTALLER"; then
    fail "Package resolution preflight or optional app installer remains active"
fi
grep -Fq 'pacman -S --needed --noconfirm linux-cachyos linux-cachyos-headers' "$INSTALLER" || fail "CachyOS kernel installation missing"
pass "Minimal KDE package set; no optional app installs or package-resolution preflight"

if grep -Eq 'zram-generator|NOPASSWD|passwd[[:space:]]+-d' "$INSTALLER"; then
    fail "Forbidden ZRAM or passwordless-account configuration found"
fi
grep -Fq 'OLIOS-INITIAL-PASSWORD.txt' "$INSTALLER" || fail "Initial password handoff file missing"
grep -Fq 'chmod 0600' "$INSTALLER" || fail "Initial password file permissions missing"
pass "No ZRAM or passwordless account; initial password protected"

printf '\nStatic tests passed. No Arch install, hardware boot or GUI runtime was exercised.\n'
