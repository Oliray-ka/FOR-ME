# OliOS installer 0.2.1 — implementation notes

## Safety gates before formatting

1. Requires root, the official Arch live environment, UEFI mode, writable efivarfs, readable `BootCurrent`/`BootOrder`, Secure Boot disabled and a working network.
2. Requires x86-64-v3 support before enabling the CachyOS v3 kernel repository.
3. Targets only `/dev/nvme0n1p2`. Verifies ext4, 75–100 GiB, GPT, non-removable NVMe, exact SSD model `PSEJN512GA87EC0`, and the expected large NTFS sibling partition.
4. Finds a Windows EFI partition by the GPT ESP type and `EFI/Microsoft/Boot/bootmgfw.efi`. It chooses only a unique candidate; ambiguous candidates abort.
5. Checks free space on the EFI partition, resolves and downloads every target package and dependency (including both kernels) to the live cache, verifies the prefetched GRUB and Breeze theme packages, and downloads the pinned Thorium M158 AVX2 AppImage and component orchestrator. Thorium is verified against the GitHub release digest before formatting.
6. Only after these checks does it run `wipefs` and `mkfs.ext4` on the fixed target partition. `pacstrap` installs the Arch base and fallback kernel first; the CachyOS key is imported into the new system before installing the CachyOS kernel from the pre-fetched package cache.

## Boot and account

The existing Windows EFI filesystem is mounted at `/efi` and is never formatted. GRUB installs to `EFI/OliOS`; a backup is made if that directory already exists. The installer removes stale FurrOS and old OliOS Linux entries before GRUB creates a fresh `OliOS` UEFI entry, then moves that entry to the front while retaining Windows Boot Manager and other unrelated entries. GRUB contains an explicit Windows chainloader menu entry. Any old `EFI/refind` directory is left untouched.

The new account gets a random password stored in its home directory with mode `0600`; SDDM autologin is enabled, while wheel `sudo` still requires the password. ZRAM and passwordless sudo are deliberately absent.

## Component staging

- Mayonnaise is built from a pinned upstream revision and installed as a native Arch package. Its Task Manager is exposed as the default process monitor using `Ctrl+Shift+Esc`.
- Telegram Desktop and Discord use signed Arch Extra packages. Happ 4.8.17 is installed from the official upstream Arch package after SHA-256 verification; its dependencies are extracted from `.PKGINFO` and included in the pre-format download plan.
- Arduino IDE 2.3.11 uses the official upstream x86_64 AppImage with SHA-256 verification. Thorium remains the pinned AVX2 AppImage.
- Visual Studio Code uses the proprietary Microsoft binaries packaged by the community Flathub app `com.visualstudio.code`. The host-shell permission is limited to Flatpak host-command execution; the packaging is unofficial and Microsoft does not support it.
- The KWin Rounded Corners effect is built from pinned commit `f6a0864e4fdb2ad237e53a7c96bee91cc7ad7c91`, with 36/34 px squircle corners. A pacman hook queues a low-priority one-shot rebuild after a `kwin` package upgrade; the service runs only when its marker exists, with no resident watcher.
- Caelestia KDE is cloned at release tag `v2.8.0` and verified against pinned commit `f2c96d603adc5edd20a993570bbae74d614b5655` and configured on first Plasma Wayland login. Its wallpaper pack, KDE settings, lock-screen greeter, KWin integration, on-screen keyboard (`ydotool`/`uinput`) and Quick Share support (Avahi) are set up without the upstream AUR installer or a Hyprland session. The explicit tag fetch enables the upstream installer to use its compatible, checksum-checked release prebuilt when available; a source-build fallback is capped at two jobs.
- Bottles uses the previously tested OliOS integration archive with its SHA-256 verification. Flathub and Bottles are installed by a retrying systemd service after first boot, when network and system D-Bus are available; Flatpak's system helper is not invoked inside `arch-chroot`.
- Thorium M158.0.8127.41 is installed from collaborator `gz83`'s AVX2 AppImage release, not the notification-only tag in the primary `Alex313031/thorium` repository. The GitHub release asset SHA-256 is pinned as `370d3e540569c0a3ef67a3e8a66f3f1a0625f77582c2efb25aa5180c66138615`; this is explicitly a beta build. `fuse2` is installed for the AppImage runtime.
- Hardware drivers are limited to the RX 570 AMDGPU firmware, onboard Realtek firmware and Intel microcode. The kernel provides standard USB HID, Bluetooth, HDA audio and display support; generic mice/keyboards/gamepads do not need separate vendor driver packs.
- Development tools include Python from Arch's rolling `python` package plus pip/pipx/virtualenv, Android Platform Tools, PlatformIO with ESP32 udev rules, esptool, Arduino CLI, AVRDUDE, OpenOCD and serial/USB diagnostics. ESP32 platform toolchains are downloaded by PlatformIO when a project needs them.
- Breeze cursors are configured for SDDM, Plasma and GTK. Fastfetch and MangoHud (including its 32-bit library) are preinstalled.
- `paru-bin` is built from a PKGBUILD matching the Arch AUR recipe for version 2.2.1, with the published x86_64 SHA-256. No additional AUR applications are installed.

## Verification status

The shell scripts can be syntax-checked and repository wiring can be statically tested in this environment. No claim is made that the destructive disk operation, Arch package transaction, BIOS/UEFI boot, physical RX 570, live Plasma session, Caelestia runtime, Mayonnaise GUI, or Bottles GUI has been exercised here. Those require the actual target PC.
