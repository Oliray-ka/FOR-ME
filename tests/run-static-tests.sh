#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }
pass() { printf '[PASS] %s\n' "$*"; }

FILES=(
    "$ROOT/install.sh"
    "$ROOT/create-efi.sh"
    "$ROOT/olios-components/install-from-live.sh"
    "$ROOT/olios-components/olios-caelestia-first-login.sh"
    "$ROOT/olios-components/install-rounded-corners.sh"
    "$ROOT/olios-components/install-bottles-integration.sh"
    "$ROOT/mayonnaise-ru-overlay/install-from-live.sh"
    "$ROOT/mayonnaise-ru-overlay/install-arch.sh"
    "$ROOT/packages/paru-bin/PKGBUILD"
)
for file in "${FILES[@]}"; do
    [[ -f "$file" ]] || fail "Missing file: $file"
    bash -n "$file" || fail "Bash syntax error: $file"
done
bash -n "$ROOT/tests/run-static-tests.sh" || fail "Test runner syntax error"
pass "Bash syntax for installer, standalone EFI creator, components, Mayonnaise, Bottles and PKGBUILD"

python3 - "$ROOT" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
for path in (
    root / "mayonnaise-ru-overlay/tools/apply-russian.py",
    root / "mayonnaise-ru-overlay/tools/translate-source.py",
):
    compile(path.read_text(encoding="utf-8"), str(path), "exec")
print("[PASS] Python syntax for Mayonnaise localization tools")
PY

HELP_OUTPUT="$(bash "$ROOT/install.sh" --help)"
grep -q 'OliOS 0.3.8 installer' <<<"$HELP_OUTPUT" || fail "Installer help did not run"
pass "Installer help path works without root or hardware"

INSTALLER="$ROOT/install.sh"
grep -Fq 'Oli, Hi!' "$INSTALLER" || fail "Startup greeting is missing"
grep -Fq 'EFI mount verification failed' "$INSTALLER" || fail "Dedicated EFI mount source is not verified"
ROOT_MOUNT_LINE="$(grep -nF 'mount "$TARGET" "$MNT"' "$INSTALLER" | cut -d: -f1)"
EFI_DIR_LINE="$(grep -nF 'mkdir -p "$ESP_MNT"' "$INSTALLER" | tail -n1 | cut -d: -f1)"
EFI_MOUNT_LINE="$(grep -nF 'mount "$ESP" "$ESP_MNT"' "$INSTALLER" | cut -d: -f1)"
[[ -n "$ROOT_MOUNT_LINE" && -n "$EFI_DIR_LINE" && -n "$EFI_MOUNT_LINE" && "$ROOT_MOUNT_LINE" -lt "$EFI_DIR_LINE" && "$EFI_DIR_LINE" -lt "$EFI_MOUNT_LINE" ]] || fail "EFI mountpoint must be created after mounting root"
grep -Fq 'PACKAGES+=("${HAPP_DEPENDENCIES[@]}")' "$INSTALLER" || fail "Happ dependencies are not added to the target package list"
grep -Fq 'FATAL: /efi is not mounted from the dedicated OliOS EFI UUID' "$INSTALLER" || fail "GRUB can run without verifying the dedicated EFI UUID"
grep -Fq 'TARGET_DEFAULT="/dev/nvme0n1p2"' "$INSTALLER" || fail "Wrong fixed root target"
grep -Fq 'EXPECTED_DISK_MODEL="PSEJN512GA87EC0"' "$INSTALLER" || fail "Missing SSD model guard"
grep -Fq 'EXPECTED_USER="oliray"' "$INSTALLER" || fail "Wrong target username"
grep -Fq 'EXPECTED_TIMEZONE="Europe/Moscow"' "$INSTALLER" || fail "Wrong target timezone"
grep -Fq 'grub breeze-grub flatpak' "$INSTALLER" || fail "GRUB and Breeze theme are not in the package set"
grep -Fq 'grub-install --target=x86_64-efi --efi-directory=/efi --bootloader-id=OliOS --compress=xz --recheck' "$INSTALLER" || fail "Compressed GRUB UEFI installation is missing"
grep -Fq 'Dedicated EFI $ESP is missing. Run create-efi.sh first.' "$INSTALLER" || fail "Installer does not require the separate EFI preparation script"
if grep -Eq 'sfdisk --append|sfdisk --partno|mkfs.fat' "$INSTALLER"; then fail "Installer still modifies the partition table or formats the EFI"; fi
CREATOR="$ROOT/create-efi.sh"
grep -Fq 'EXPECTED_MODEL="PSEJN512GA87EC0"' "$CREATOR" || fail "Standalone EFI creator lacks the target SSD model guard"
grep -Fq 'ESP_SECTORS=$((512 * 1024 * 1024 / SECTOR_SIZE))' "$CREATOR" || fail "Standalone EFI creator does not allocate 512 MiB"
grep -Fq 'sfdisk --append "$DISK"' "$CREATOR" || fail "Standalone EFI creator does not create p3"
grep -Fq 'mkfs.fat -F32 -n OLIOS "$ESP"' "$CREATOR" || fail "Standalone EFI creator does not format p3 as FAT32"
FS_RESIZE_LINE="$(grep -nF 'resize2fs "$ROOT_PART"' "$CREATOR" | cut -d: -f1)"
PART_SHRINK_LINE="$(grep -nF 'sfdisk --partno 2 "$DISK"' "$CREATOR" | cut -d: -f1)"
[[ -n "$FS_RESIZE_LINE" && -n "$PART_SHRINK_LINE" && "$FS_RESIZE_LINE" -lt "$PART_SHRINK_LINE" ]] || fail "ext4 must be resized before p2 partition boundary is moved"
grep -Fq 'e2fsck -f -n "$ROOT_PART"' "$CREATOR" || fail "ext4 is not verified clean before resize"
grep -Fq 'FS_BLOCKS * FS_BLOCK_SIZE <= NEW_ROOT_BYTES' "$CREATOR" || fail "Resized ext4 size is not verified against new partition boundary"
grep -Fq 'p3 exists but is not an EFI System Partition' "$CREATOR" || fail "Standalone EFI creator does not validate existing p3"
grep -Fq 'search --no-floppy --fs-uuid --set=root $WINDOWS_ESP_UUID' "$INSTALLER" || fail "Windows chainloader does not point to the original Windows EFI"
if grep -Fq 'ESP_PROJECTED_FREE_BYTES' "$INSTALLER"; then fail "Obsolete Windows EFI free-space check remains"; fi
grep -Fq 'rm -rf -- /efi/EFI/OliOS' "$INSTALLER" || fail "Stale OliOS EFI directory is not cleaned before GRUB install"
grep -Fq 'OLD_OLIOS_EFI_BACKUPS=(/efi/EFI/OliOS-backup-*)' "$INSTALLER" || fail "Stale OliOS EFI backups are not cleaned"
if grep -Fq 'cp -a /efi/EFI/OliOS' "$INSTALLER"; then fail "Installer must not duplicate stale OliOS files on the small EFI partition"; fi
grep -Fq 'grub-mkconfig -o /boot/grub/grub.cfg' "$INSTALLER" || fail "GRUB configuration generation is missing"
grep -Fq 'GRUB_THEME ' "$INSTALLER" || fail "Breeze GRUB theme is not configured"
grep -Fq 'GRUB_DISABLE_OS_PROBER ' "$INSTALLER" || fail "GRUB os-prober policy is not explicit"
grep -Fq 'chainloader /EFI/Microsoft/Boot/bootmgfw.efi' "$INSTALLER" || fail "Windows Boot Manager chainloader entry is missing"
grep -Fq 'efibootmgr --bootorder "$NEW_BOOT_ORDER"' "$INSTALLER" || fail "GRUB UEFI entry is not made the first boot option"
if grep -Eq 'REFIND_GLASSY_REV|refind_linux.conf|refind_x64.efi|^ *refind([[:space:]]|$)' "$INSTALLER"; then
    fail "Legacy rEFInd installation code remains"
fi
grep -Fq 'CACHY_PACKAGES=(linux-cachyos linux-cachyos-headers)' "$INSTALLER" || fail "Cachy kernel package set missing"
grep -Fq 'Architecture = x86_64 x86_64_v3' "$INSTALLER" || fail "Stock pacman does not accept CachyOS x86_64_v3 packages"
grep -Fq 'print "[cachyos-v3]"' "$INSTALLER" || fail "CachyOS v3 package repository is missing"
grep -Fq 'print "[cachyos-core-v3]"' "$INSTALLER" || fail "CachyOS core v3 repository is missing"
grep -Fq 'print "[cachyos-extra-v3]"' "$INSTALLER" || fail "CachyOS extra v3 repository is missing"
if grep -Fq "[cachyos]" "$INSTALLER"; then fail "CachyOS custom pacman repository must not be enabled"; fi
grep -Fq 'pacman -Sp --print-format' "$INSTALLER" || fail "Package resolution preflight missing"
CACHE_CLEAR_LINE="$(grep -nF 'pacman -Scc --noconfirm' "$INSTALLER" | cut -d: -f1)"
FORMAT_LINE="$(grep -nF 'Formatting only $TARGET as ext4.' "$INSTALLER" | cut -d: -f1)"
[[ -n "$CACHE_CLEAR_LINE" && -n "$FORMAT_LINE" && "$CACHE_CLEAR_LINE" -lt "$FORMAT_LINE" ]] || fail "Live package cache must be cleared before large external downloads and formatting"
grep -Fq 'WORK_FREE_BYTES >= 800*1024*1024' "$INSTALLER" || fail "External download storage is not preflighted"
grep -Fq 'mkinitcpio -P' "$INSTALLER" || fail "Initramfs generation is not explicitly verified"
grep -Fq 'initramfs-linux-cachyos.img' "$INSTALLER" || fail "CachyOS initramfs is not checked"
PACKAGE_BLOCK="$(sed -n '/^PACKAGES=(/,/^)/p' "$INSTALLER")"
if grep -q 'linux-cachyos' <<<"$PACKAGE_BLOCK"; then
    fail "CachyOS kernel must not be installed by pacstrap before its signing key is trusted"
fi
if grep -Eq '(^|[[:space:]])linux-firmware([[:space:]]|$)' <<<"$PACKAGE_BLOCK"; then
    fail "Unnecessary all-vendor linux-firmware meta package found"
fi
if grep -Eq 'nvidia|vulkan-intel|xf86-video-amdgpu|broadcom-wl' <<<"$PACKAGE_BLOCK"; then
    fail "Unrelated GPU/network driver package found"
fi
for required_package in     'linux-firmware-amdgpu linux-firmware-realtek'     'telegram-desktop discord'     'python python-pip python-pipx python-virtualenv'     'fastfetch'     'breeze-cursors'     'mangohud lib32-mangohud'     'android-tools android-udev'     'platformio-core platformio-core-udev esptool arduino-cli avrdude openocd'     'usbutils picocom steam-devices sdl2 hidapi evtest libinput xkeyboard-config alsa-utils hwdata'; do
    grep -Fq "$required_package" <<<"$PACKAGE_BLOCK" || fail "Required OliOS tool/package group missing: $required_package"
done
KEY_LINE="$(grep -nF 'pacman-key --lsign-key "$CACHYOS_KEY"' "$INSTALLER" | head -n1 | cut -d: -f1)"
PACSTRAP_LINE="$(grep -nF 'pacstrap -c "$MNT"' "$INSTALLER" | cut -d: -f1)"
KERNEL_LINE="$(grep -nF 'pacman -S --needed --noconfirm linux-cachyos' "$INSTALLER" | cut -d: -f1)"
[[ -n "$KEY_LINE" && -n "$PACSTRAP_LINE" && -n "$KERNEL_LINE" && "$KEY_LINE" -lt "$PACSTRAP_LINE" && "$PACSTRAP_LINE" -lt "$KERNEL_LINE" ]] || fail "CachyOS key must be trusted before pacstrap and kernel installation"
grep -Fq 'CACHYOS_FINGERPRINT="882DCFE48E2051D48E2562ABF3B607488DB35A47"' "$INSTALLER" || fail "Full CachyOS signing key fingerprint is not pinned"
grep -Fq 'CACHYOS_ACTUAL_FINGERPRINT' "$INSTALLER" || fail "CachyOS signing-key fingerprint is not checked"
grep -Fq 'pacman-key --export "$CACHYOS_KEY" > "$CACHYOS_KEY_EXPORT"' "$INSTALLER" || fail "Verified CachyOS public key is not exported before formatting"
grep -Fq 'cp -a /var/lib/pacman/sync/. "$MNT/var/lib/pacman/sync/"' "$INSTALLER" || fail "Synchronized repository databases are not staged in the target"
grep -Fq 'pacman-key --import /root/olios-cachyos-key.asc' "$INSTALLER" || fail "CachyOS key is not imported from the staged local copy"
if grep -Fq 'pacman-key --recv-keys F3B607488DB35A47' "$INSTALLER"; then fail "CachyOS keyserver must not be required after formatting"; fi
pass "GRUB + Windows dual boot, targeted hardware firmware and developer/peripheral tools"

grep -Fq 'HAPP_VERSION="4.8.17"' "$INSTALLER" || fail "Pinned Happ release missing"
grep -Fq 'HAPP_SHA256="368182f972e385f37627a16c1259be747d8bd23896eb37b88a564c537eb0fcf1"' "$INSTALLER" || fail "Happ SHA-256 is not pinned"
grep -Fq 'pacman -U --noconfirm /root/olios-happ.pkg.tar.zst' "$INSTALLER" || fail "Happ package install is missing"
grep -Fq 'ARDUINO_IDE_VERSION="2.3.11"' "$INSTALLER" || fail "Pinned Arduino IDE release missing"
grep -Fq 'ARDUINO_IDE_SHA256="f243f8f894ebec50cbdf0e4decc4f31dd16f22254250de6243eab80ed83d3a90"' "$INSTALLER" || fail "Arduino IDE SHA-256 is not pinned"
grep -Fq 'Exec=/opt/arduino-ide/Arduino-IDE.AppImage %U' "$INSTALLER" || fail "Arduino IDE desktop launcher missing"
grep -Fq 'telegram-desktop discord' <<<"$PACKAGE_BLOCK" || fail "Telegram and Discord are not installed"
pass "Telegram, Discord, verified Happ package and official Arduino IDE AppImage"





if grep -Eq 'zram-generator|NOPASSWD|passwd[[:space:]]+-d' "$INSTALLER"; then
    fail "Forbidden ZRAM or passwordless-account configuration found"
fi
grep -Fq 'OLIOS-INITIAL-PASSWORD.txt' "$INSTALLER" || fail "Initial password handoff file missing"
grep -Fq 'chmod 0600' "$INSTALLER" || fail "Password file protection missing"
pass "No ZRAM, empty password or NOPASSWD sudo"

COMPONENTS="$ROOT/olios-components/install-from-live.sh"
CAELESTIA="$ROOT/olios-components/olios-caelestia-first-login.sh"
grep -Fq 'MAYONNAISE_JOBS' "$COMPONENTS" || fail "Mayonnaise integration missing"
grep -Fq 'install-bottles-integration.sh' "$COMPONENTS" || fail "Bottles integration missing"
grep -Fq 'olios-firstboot-flatpak.service' "$COMPONENTS" || fail "Bottles first-boot service missing"
grep -Fq 'flatpak install --system --noninteractive -y flathub com.visualstudio.code' "$COMPONENTS" || fail "Visual Studio Code Flatpak install is missing"
grep -Fq 'flatpak override --system --talk-name=org.freedesktop.Flatpak com.visualstudio.code' "$COMPONENTS" || fail "VS Code host shell permission is missing"
grep -Fq 'X-KDE-Shortcuts=Ctrl+Shift+Esc' "$COMPONENTS" || fail "Mayo Task Manager Ctrl+Shift+Esc shortcut is missing"
grep -Fq 'flatpak remote-add --if-not-exists --system flathub' "$COMPONENTS" || fail "Flathub first-boot setup missing"
grep -Fq 'olios-uinput.conf' "$COMPONENTS" || fail "uinput module autoload missing"
grep -Fq 'CAELESTIA_TAG="v2.8.0"' "$CAELESTIA" || fail "Caelestia release tag is not pinned"
grep -Fq 'f2c96d603adc5edd20a993570bbae74d614b5655' "$CAELESTIA" || fail "Caelestia commit is not pinned"
grep -Fq 'refs/tags/$CAELESTIA_TAG:refs/tags/$CAELESTIA_TAG' "$CAELESTIA" || fail "Caelestia release tag is not fetched explicitly"
grep -Fq '03a-wallpapers.sh' "$CAELESTIA" || fail "Caelestia wallpaper pack not staged"
grep -Fq 'Nice=0' "$CAELESTIA" || fail "Caelestia service priority override missing"
grep -Fq 'scripts/06-services.sh' "$CAELESTIA" || fail "Caelestia service integration missing"
grep -Fq '.appearance.blur = false' "$CAELESTIA" || fail "Caelestia blur must default to off until hardware performance is verified"
grep -Fq "kwin4_effect_shapecornersEnabled true" "$CAELESTIA" || fail "Rounded Corners effect is not enabled"
grep -Fq -- "--key Size 36" "$CAELESTIA" || fail "Large rounded corner radius is not configured"
grep -Fq -- "--key UseSquircleShape true" "$CAELESTIA" || fail "Squircle corner shape is not configured"
grep -Fq '"bash (Host)"' "$CAELESTIA" || fail "VS Code host shell profile is not configured"
grep -Fq 'kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled false' "$CAELESTIA" || fail "KWin blur must default to off"
if grep -Fq 'AnimationDurationFactor 0' "$CAELESTIA"; then fail "Caelestia animations must not be disabled by the blur safeguard"; fi
grep -Fq 'systemctl enable bluetooth.service' "$INSTALLER" || fail "Bluetooth service from the previous OliOS profile missing"
grep -Fq 'systemctl enable cups.service' "$INSTALLER" || fail "CUPS printing service from the previous OliOS profile missing"
grep -Fq 'install_cava_sdk arch' "$CAELESTIA" || fail "Verified CAVA SDK integration missing"
grep -Fq 'source "$BUNDLE_DIR/scripts/lib/toolchain.sh"' "$CAELESTIA" || fail "Caelestia build toolchain not loaded"
grep -Fq 'ydotool avahi sndio' "$INSTALLER" || fail "Caelestia input/network/audio dependencies missing"
grep -Fq 'CursorTheme=breeze_cursors' "$INSTALLER" || fail "SDDM Breeze cursor theme missing"
grep -Fq 'cursorTheme breeze_cursors' "$CAELESTIA" || fail "Plasma Breeze cursor theme missing"
grep -Fq 'MAYO_LANGUAGE=ru' "$CAELESTIA" || fail "Russian Mayonnaise environment is not enabled"
grep -Fq '50-olios-mayonnaise.conf' "$CAELESTIA" || fail "Russian Mayonnaise locale is not persistent"
if grep -Eq 'ttf-rubik-vf|app2unit|skwd-wall-v2-bin|plasma6-applets-audio-visualizer' "$INSTALLER"; then
    fail "AUR-only Caelestia extras found in official Arch package preflight"
fi
if grep -Fq 'CAELESTIA_FORCE_BUILD_SHELL=true' "$CAELESTIA"; then
    fail "Caelestia is forced to compile even when a compatible verified prebuilt exists"
fi
pass "Mayonnaise, Bottles, first-login Caelestia KDE and wallpaper wiring"

ROUNDED="$ROOT/olios-components/install-rounded-corners.sh"
grep -Fq 'SOURCE_COMMIT="f6a0864e4fdb2ad237e53a7c96bee91cc7ad7c91"' "$ROUNDED" || fail "Pinned Rounded Corners revision missing"
grep -Fq 'bash "$ROUNDED_HELPER" install "$TARGET_ROOT" "$USERNAME"' "$COMPONENTS" || fail "Rounded Corners installer mode or target arguments are wrong"
grep -Fq 'Target = kwin' "$ROUNDED" || fail "KWin upgrade rebuild hook is missing"
grep -Fq 'IOSchedulingClass=idle' "$ROUNDED" || fail "Rounded Corners rebuild is not low priority"
grep -Fq 'ConditionPathExists=/var/lib/olios/rounded-corners-rebuild-required' "$ROUNDED" || fail "Rounded Corners rebuild service is not conditional"
pass "Shader-based rounded windows without a resident background watcher"

grep -Fq 'THORIUM_VERSION="158.0.8127.41"' "$INSTALLER" || fail "Thorium M158 release missing"
grep -Fq 'THORIUM_SHA256="370d3e540569c0a3ef67a3e8a66f3f1a0625f77582c2efb25aa5180c66138615"' "$INSTALLER" || fail "Thorium release digest missing"
grep -Fq 'THORIUM_ACTUAL_SHA256' "$INSTALLER" || fail "Thorium checksum is not verified"
grep -Fq '$MNT/opt/thorium/Thorium.AppImage' "$INSTALLER" || fail "Thorium AppImage install path missing"
grep -Fq 'Exec=/opt/thorium/Thorium.AppImage %U' "$INSTALLER" || fail "Thorium desktop launcher missing"
grep -Fq 'fuse2' "$INSTALLER" || fail "Thorium AppImage FUSE runtime missing"
grep -Fq 'dca66fdd2b7c8e0ceff1133dbf5ba552cfa486af88f807170dd9b6ca0909d745' "$ROOT/packages/paru-bin/PKGBUILD" || fail "paru-bin checksum missing"
pass "Pinned paru-bin release checksum"

printf '\nStatic tests passed. No Arch install, hardware boot or GUI runtime was exercised.\n'
 "$INSTALLER"; then fail "CachyOS custom pacman repository must not be enabled"; fi
grep -Fq 'pacstrap -c "$MNT" "${PACKAGES[@]}"' "$INSTALLER" || fail "pacstrap must seed the target with the trusted live keyring"
if grep -Eq '^[[:space:]]*pacstrap[[:space:]]+-K([[:space:]]|$)' "$INSTALLER"; then fail "pacstrap -K would initialize an empty keyring and reject CachyOS packages"; fi
grep -Fq 'pacman -Sp --print-format' "$INSTALLER" || fail "Package resolution preflight missing"
PACKAGE_BLOCK="$(sed -n '/^PACKAGES=(/,/^)/p' "$INSTALLER")"
if grep -q 'linux-cachyos' <<<"$PACKAGE_BLOCK"; then
    fail "CachyOS kernel must not be installed by pacstrap before its signing key is trusted"
fi
if grep -Eq '(^|[[:space:]])linux-firmware([[:space:]]|$)' <<<"$PACKAGE_BLOCK"; then
    fail "Unnecessary all-vendor linux-firmware meta package found"
fi
if grep -Eq 'nvidia|vulkan-intel|xf86-video-amdgpu|broadcom-wl' <<<"$PACKAGE_BLOCK"; then
    fail "Unrelated GPU/network driver package found"
fi
for required_package in     'linux-firmware-amdgpu linux-firmware-realtek'     'telegram-desktop discord'     'python python-pip python-pipx python-virtualenv'     'fastfetch'     'breeze-cursors'     'mangohud lib32-mangohud'     'android-tools android-udev'     'platformio-core platformio-core-udev esptool arduino-cli avrdude openocd'     'usbutils picocom steam-devices sdl2 hidapi evtest libinput xkeyboard-config alsa-utils hwdata'; do
    grep -Fq "$required_package" <<<"$PACKAGE_BLOCK" || fail "Required OliOS tool/package group missing: $required_package"
done
KEY_LINE="$(grep -nF 'pacman-key --lsign-key F3B607488DB35A47' "$INSTALLER" | tail -n1 | cut -d: -f1)"
KERNEL_LINE="$(grep -nF 'pacman -S --needed --noconfirm linux-cachyos' "$INSTALLER" | cut -d: -f1)"
[[ -n "$KEY_LINE" && -n "$KERNEL_LINE" && "$KEY_LINE" -lt "$KERNEL_LINE" ]] || fail "CachyOS signing key is not imported before kernel installation"
grep -Fq 'pacman-key --export "$CACHYOS_KEY" > "$CACHYOS_KEY_EXPORT"' "$INSTALLER" || fail "Verified CachyOS public key is not exported before formatting"
grep -Fq 'cp -a /var/lib/pacman/sync/. "$MNT/var/lib/pacman/sync/"' "$INSTALLER" || fail "Synchronized repository databases are not staged in the target"
grep -Fq 'pacman-key --import /root/olios-cachyos-key.asc' "$INSTALLER" || fail "CachyOS key is not imported from the staged local copy"
if grep -Fq 'pacman-key --recv-keys F3B607488DB35A47' "$INSTALLER"; then fail "CachyOS keyserver must not be required after formatting"; fi
pass "GRUB + Windows dual boot, targeted hardware firmware and developer/peripheral tools"

grep -Fq 'HAPP_VERSION="4.8.17"' "$INSTALLER" || fail "Pinned Happ release missing"
grep -Fq 'HAPP_SHA256="368182f972e385f37627a16c1259be747d8bd23896eb37b88a564c537eb0fcf1"' "$INSTALLER" || fail "Happ SHA-256 is not pinned"
grep -Fq 'pacman -U --noconfirm /root/olios-happ.pkg.tar.zst' "$INSTALLER" || fail "Happ package install is missing"
grep -Fq 'ARDUINO_IDE_VERSION="2.3.11"' "$INSTALLER" || fail "Pinned Arduino IDE release missing"
grep -Fq 'ARDUINO_IDE_SHA256="f243f8f894ebec50cbdf0e4decc4f31dd16f22254250de6243eab80ed83d3a90"' "$INSTALLER" || fail "Arduino IDE SHA-256 is not pinned"
grep -Fq 'Exec=/opt/arduino-ide/Arduino-IDE.AppImage %U' "$INSTALLER" || fail "Arduino IDE desktop launcher missing"
grep -Fq 'telegram-desktop discord' <<<"$PACKAGE_BLOCK" || fail "Telegram and Discord are not installed"
pass "Telegram, Discord, verified Happ package and official Arduino IDE AppImage"





if grep -Eq 'zram-generator|NOPASSWD|passwd[[:space:]]+-d' "$INSTALLER"; then
    fail "Forbidden ZRAM or passwordless-account configuration found"
fi
grep -Fq 'OLIOS-INITIAL-PASSWORD.txt' "$INSTALLER" || fail "Initial password handoff file missing"
grep -Fq 'chmod 0600' "$INSTALLER" || fail "Password file protection missing"
pass "No ZRAM, empty password or NOPASSWD sudo"

COMPONENTS="$ROOT/olios-components/install-from-live.sh"
CAELESTIA="$ROOT/olios-components/olios-caelestia-first-login.sh"
grep -Fq 'MAYONNAISE_JOBS' "$COMPONENTS" || fail "Mayonnaise integration missing"
grep -Fq 'install-bottles-integration.sh' "$COMPONENTS" || fail "Bottles integration missing"
grep -Fq 'olios-firstboot-flatpak.service' "$COMPONENTS" || fail "Bottles first-boot service missing"
grep -Fq 'flatpak install --system --noninteractive -y flathub com.visualstudio.code' "$COMPONENTS" || fail "Visual Studio Code Flatpak install is missing"
grep -Fq 'flatpak override --system --talk-name=org.freedesktop.Flatpak com.visualstudio.code' "$COMPONENTS" || fail "VS Code host shell permission is missing"
grep -Fq 'X-KDE-Shortcuts=Ctrl+Shift+Esc' "$COMPONENTS" || fail "Mayo Task Manager Ctrl+Shift+Esc shortcut is missing"
grep -Fq 'flatpak remote-add --if-not-exists --system flathub' "$COMPONENTS" || fail "Flathub first-boot setup missing"
grep -Fq 'olios-uinput.conf' "$COMPONENTS" || fail "uinput module autoload missing"
grep -Fq 'CAELESTIA_TAG="v2.8.0"' "$CAELESTIA" || fail "Caelestia release tag is not pinned"
grep -Fq 'f2c96d603adc5edd20a993570bbae74d614b5655' "$CAELESTIA" || fail "Caelestia commit is not pinned"
grep -Fq 'refs/tags/$CAELESTIA_TAG:refs/tags/$CAELESTIA_TAG' "$CAELESTIA" || fail "Caelestia release tag is not fetched explicitly"
grep -Fq '03a-wallpapers.sh' "$CAELESTIA" || fail "Caelestia wallpaper pack not staged"
grep -Fq 'Nice=0' "$CAELESTIA" || fail "Caelestia service priority override missing"
grep -Fq 'scripts/06-services.sh' "$CAELESTIA" || fail "Caelestia service integration missing"
grep -Fq '.appearance.blur = false' "$CAELESTIA" || fail "Caelestia blur must default to off until hardware performance is verified"
grep -Fq "kwin4_effect_shapecornersEnabled true" "$CAELESTIA" || fail "Rounded Corners effect is not enabled"
grep -Fq -- "--key Size 36" "$CAELESTIA" || fail "Large rounded corner radius is not configured"
grep -Fq -- "--key UseSquircleShape true" "$CAELESTIA" || fail "Squircle corner shape is not configured"
grep -Fq '"bash (Host)"' "$CAELESTIA" || fail "VS Code host shell profile is not configured"
grep -Fq 'kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled false' "$CAELESTIA" || fail "KWin blur must default to off"
if grep -Fq 'AnimationDurationFactor 0' "$CAELESTIA"; then fail "Caelestia animations must not be disabled by the blur safeguard"; fi
grep -Fq 'systemctl enable bluetooth.service' "$INSTALLER" || fail "Bluetooth service from the previous OliOS profile missing"
grep -Fq 'systemctl enable cups.service' "$INSTALLER" || fail "CUPS printing service from the previous OliOS profile missing"
grep -Fq 'install_cava_sdk arch' "$CAELESTIA" || fail "Verified CAVA SDK integration missing"
grep -Fq 'source "$BUNDLE_DIR/scripts/lib/toolchain.sh"' "$CAELESTIA" || fail "Caelestia build toolchain not loaded"
grep -Fq 'ydotool avahi sndio' "$INSTALLER" || fail "Caelestia input/network/audio dependencies missing"
grep -Fq 'CursorTheme=breeze_cursors' "$INSTALLER" || fail "SDDM Breeze cursor theme missing"
grep -Fq 'cursorTheme breeze_cursors' "$CAELESTIA" || fail "Plasma Breeze cursor theme missing"
grep -Fq 'MAYO_LANGUAGE=ru' "$CAELESTIA" || fail "Russian Mayonnaise environment is not enabled"
grep -Fq '50-olios-mayonnaise.conf' "$CAELESTIA" || fail "Russian Mayonnaise locale is not persistent"
if grep -Eq 'ttf-rubik-vf|app2unit|skwd-wall-v2-bin|plasma6-applets-audio-visualizer' "$INSTALLER"; then
    fail "AUR-only Caelestia extras found in official Arch package preflight"
fi
if grep -Fq 'CAELESTIA_FORCE_BUILD_SHELL=true' "$CAELESTIA"; then
    fail "Caelestia is forced to compile even when a compatible verified prebuilt exists"
fi
pass "Mayonnaise, Bottles, first-login Caelestia KDE and wallpaper wiring"

ROUNDED="$ROOT/olios-components/install-rounded-corners.sh"
grep -Fq 'SOURCE_COMMIT="f6a0864e4fdb2ad237e53a7c96bee91cc7ad7c91"' "$ROUNDED" || fail "Pinned Rounded Corners revision missing"
grep -Fq 'bash "$ROUNDED_HELPER" install "$TARGET_ROOT" "$USERNAME"' "$COMPONENTS" || fail "Rounded Corners installer mode or target arguments are wrong"
grep -Fq 'Target = kwin' "$ROUNDED" || fail "KWin upgrade rebuild hook is missing"
grep -Fq 'IOSchedulingClass=idle' "$ROUNDED" || fail "Rounded Corners rebuild is not low priority"
grep -Fq 'ConditionPathExists=/var/lib/olios/rounded-corners-rebuild-required' "$ROUNDED" || fail "Rounded Corners rebuild service is not conditional"
pass "Shader-based rounded windows without a resident background watcher"

grep -Fq 'THORIUM_VERSION="158.0.8127.41"' "$INSTALLER" || fail "Thorium M158 release missing"
grep -Fq 'THORIUM_SHA256="370d3e540569c0a3ef67a3e8a66f3f1a0625f77582c2efb25aa5180c66138615"' "$INSTALLER" || fail "Thorium release digest missing"
grep -Fq 'THORIUM_ACTUAL_SHA256' "$INSTALLER" || fail "Thorium checksum is not verified"
grep -Fq '$MNT/opt/thorium/Thorium.AppImage' "$INSTALLER" || fail "Thorium AppImage install path missing"
grep -Fq 'Exec=/opt/thorium/Thorium.AppImage %U' "$INSTALLER" || fail "Thorium desktop launcher missing"
grep -Fq 'fuse2' "$INSTALLER" || fail "Thorium AppImage FUSE runtime missing"
grep -Fq 'dca66fdd2b7c8e0ceff1133dbf5ba552cfa486af88f807170dd9b6ca0909d745' "$ROOT/packages/paru-bin/PKGBUILD" || fail "paru-bin checksum missing"
pass "Pinned paru-bin release checksum"

printf '\nStatic tests passed. No Arch install, hardware boot or GUI runtime was exercised.\n'
