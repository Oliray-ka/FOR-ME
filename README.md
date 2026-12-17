# OliOS 0.3.14

OliOS is a private Arch Linux installation profile for one desktop PC. This is **not** a general-purpose installer.

## Target hardware

- Motherboard: MSI B360M PRO-VH
- CPU: Intel Core i5-8400 (x86-64-v3)
- GPU: AMD Radeon RX 570
- RAM: 8 GB
- Root target: `/dev/nvme0n1p2`, expected SSD model `PSEJN512GA87EC0`, ext4, approximately 87.5 GiB
- Expected sibling data partition: large NTFS partition on the same NVMe device

The installer checks the device model, filesystem, partition size, GPT layout, sibling NTFS partition, dedicated OliOS EFI partition and existing Windows Boot Manager before it formats anything. The main installer never repartitions the disk: it formats only the existing ext4 root partition `/dev/nvme0n1p2`. It mounts `/dev/nvme0n1p3` as EFI without formatting it and never writes to the NTFS games partition or Windows SSD.

## Install

Boot the official Arch Linux ISO in UEFI mode, disable Secure Boot, establish an internet connection, then run:

```bash
curl -fsSL --retry 5 --retry-all-errors https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/install.sh -o /tmp/olios-install.sh && bash /tmp/olios-install.sh
```

The install is intentionally non-interactive. It formats **only** `/dev/nvme0n1p2` as ext4, mounts the existing `/dev/nvme0n1p3` EFI partition without formatting, and automatically reboots after success. Do not run it on a different computer or after changing the disk layout.

To perform the complete package, network, CPU and EFI preflight without formatting:

```bash
curl -fsSL --retry 5 --retry-all-errors https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/install.sh -o /tmp/olios-install.sh && bash /tmp/olios-install.sh --dry-run
```

The preflight refreshes package databases and installs only missing live tools (it does not upgrade the entire RAM-backed Arch ISO), resolves the complete pacman package set, and downloads the checksum-pinned Happ, Thorium and Arduino installers before the target partition is erased. Pacman package archives are downloaded by pacstrap after the root partition is formatted; pacstrap seeds the target with the already-verified Arch and CachyOS signing keys from the live environment.

## Included system

- Arch Linux x86_64 with KDE Plasma 6 on Wayland and KWin.
- `linux-cachyos` EEVDF as the primary kernel, plus Arch `linux` as fallback. Arch `linux-headers` are included for out-of-tree modules; CachyOS kernel headers are intentionally omitted because no DKMS modules are used and their LLVM toolchain is not needed for this hardware. Signed CachyOS `x86_64_v3` repositories are placed before Arch `core` and `extra`, while `Architecture = x86_64 x86_64_v3` keeps ordinary Arch packages available. The installer checks the full CachyOS signing-key fingerprint and keeps the stock Arch `pacman`; it does not enable the CachyOS custom-pacman repository.
- GRUB with the Breeze theme. GRUB is installed in `EFI/OliOS` on the dedicated 512 MiB OliOS EFI partition `/dev/nvme0n1p3`; the Windows EFI partition is only inspected to obtain its UUID and is never formatted or changed. Windows Boot Manager is added as a manual GRUB chainload entry, and unrelated UEFI entries are preserved.
- Caelestia KDE port, including its wallpaper pack, shell, lock-screen greeter, KWin integration, on-screen keyboard service and Quick Share/Avahi setup, configured automatically at the first Plasma login. The pinned checkout can use the upstream prebuilt only when it matches the actual upstream release/main revision; otherwise it builds from source with at most two jobs. Its CAVA SDK is fetched only with a matching upstream SHA-256. It stays inside the existing Plasma/KWin session and does not install a Hyprland session.
- Russian-localized Mayonnaise application suite as a native pacman package; its Mayo Task Manager is the default macOS-style process monitor and opens with `Ctrl+Shift+Esc`. `MAYO_LANGUAGE=ru` is set in the user environment.
- Desktop apps: Telegram Desktop and Discord from Arch Extra; Happ 4.8.17 from the upstream x86_64 Arch package with a pinned SHA-256; Thorium; and Arduino IDE 2.3.11 from the official AppImage with a pinned SHA-256.
- Visual Studio Code (Microsoft binaries) is installed from the community Flathub package. Its integrated terminal uses host Bash so it can access OliOS Python and PlatformIO; the Flatpak packaging is unofficial and not supported by Microsoft.
- KWin Rounded Corners shader effect, pinned to an upstream commit and configured with 36/34 px squircle corners. Blur remains disabled by default. A conditional one-shot rebuild is queued only after KWin upgrades; no permanent background watcher runs.
- Development and device tools: rolling Arch Python (with pip/pipx/virtualenv), Android Platform Tools (ADB/Fastboot), PlatformIO, esptool, Arduino CLI, AVRDUDE, OpenOCD and serial/USB diagnostics. PlatformIO's ESP32 platform/toolchain is fetched per project rather than preloading every embedded toolchain.
- Fastfetch and MangoHud (including 32-bit overlay support) are installed.
- Breeze cursors are configured for SDDM, Plasma and GTK applications.

- Bottles Flatpak integration and `paru` AUR helper. No other AUR packages are installed automatically.
- Flatpak and Flathub are configured by a retrying first-boot system service after D-Bus and network are available; that service then installs Bottles. It does not try to use Flatpak's system helper inside `arch-chroot`.
- Caelestia input/Quick Share support uses `ydotool`, an access-controlled `uinput` udev rule, and Avahi. It does not install or enable a firewall service just to open a port.
- Hardware support is deliberately limited to this PC: in-kernel `amdgpu` + AMD firmware and Mesa/Vulkan for the RX 570, Intel microcode, and Realtek firmware for onboard networking. PipeWire/ALSA + BlueZ cover audio and Bluetooth headphones; generic Linux HID/libinput handles keyboards, mice and most gamepads, with Steam udev rules and SDL/HIDAPI support. Displays use the RX 570's AMDGPU display stack rather than a separate monitor driver.

ZRAM is not enabled and Firefox is not installed. Thorium M158.0.8127.41 AVX2 is preinstalled as an AppImage from collaborator `gz83`'s Linux beta release (not the stable release channel). Its exact SHA-256 is pinned and checked before any partition is formatted; `fuse2` provides the AppImage runtime. The stale AUR M138 package is not used.

## Account and password

The account is `oliray`, with SDDM automatic login. `sudo` is **not** passwordless. The installer generates an initial random password and stores it in `~/OLIOS-INITIAL-PASSWORD.txt` with mode `0600`. Change it after first login with `passwd`, then delete the file.

## Logs

- Live installer: `/var/log/olios-install.log`
- Target install copy: `/var/log/olios-install.log`
- Component installation: `/var/log/olios-components.log`
- Mayonnaise build: `/var/log/olios-mayonnaise-install.log`
- First-login Caelestia build: `~/.local/state/olios/caelestia-first-login.log`

## Verification boundaries

Static Bash syntax and repository-wiring tests are provided in `tests/run-static-tests.sh`. The script's actual destructive path, pacman package resolution, boot, Plasma startup, Caelestia build and Bottles GUI integration still require a real run on the target machine. A passing static test is not a claim that the desktop has been boot-tested.
