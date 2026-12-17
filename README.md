# OliOS 0.2.0

OliOS is a private Arch Linux installation profile for one desktop PC. This is **not** a general-purpose installer.

## Target hardware

- Motherboard: MSI B360M PRO-VH
- CPU: Intel Core i5-8400 (x86-64-v3)
- GPU: AMD Radeon RX 570
- RAM: 8 GB
- Root target: `/dev/nvme0n1p2`, expected SSD model `PSEJN512GA87EC0`, ext4, approximately 81 GiB
- Expected sibling data partition: large NTFS partition on the same NVMe device

The installer checks the device model, filesystem, partition size, GPT layout, sibling NTFS partition and existing Windows Boot Manager before it formats anything. If the current layout does not match, it stops. It never repartitions the disk and never formats the Windows EFI partition.

## Install

Boot the official Arch Linux ISO in UEFI mode, disable Secure Boot, establish an internet connection, then run:

```bash
curl -fL --retry 3 https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/install.sh -o /tmp/olios-install.sh && bash /tmp/olios-install.sh
```

The install is intentionally non-interactive. It formats **only** `/dev/nvme0n1p2` as ext4 and automatically reboots after success. Do not run it on a different computer or after changing the disk layout.

To perform the complete package, network, CPU and EFI preflight without formatting:

```bash
curl -fL --retry 3 https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/install.sh -o /tmp/olios-install.sh && bash /tmp/olios-install.sh --dry-run
```

The preflight resolves and downloads the complete target package set (including the signed CachyOS kernel) and the pinned Thorium AppImage before the target partition is erased. The CachyOS key is then imported into the new system before its kernel package is installed.

## Included system

- Arch Linux x86_64 with KDE Plasma 6 on Wayland and KWin.
- `linux-cachyos` EEVDF as the primary kernel, plus Arch `linux` as fallback. Signed CachyOS x86-64-v3 repositories are added for the optimized kernel; Arch remains the primary package source and its `pacman` is not replaced.
- rEFInd with the pinned Glassy theme. The existing Windows EFI files are backed up where needed and retained; existing unrelated UEFI entries are preserved.
- Caelestia KDE port, including its wallpaper pack, shell, lock-screen greeter, KWin integration, on-screen keyboard service and Quick Share/Avahi setup, configured automatically at the first Plasma login. The pinned checkout can use the upstream prebuilt only when it matches the actual upstream release/main revision; otherwise it builds from source with at most two jobs. Its CAVA SDK is fetched only with a matching upstream SHA-256. It stays inside the existing Plasma/KWin session and does not install a Hyprland session.
- Russian Mayonnaise application suite as a native pacman package.
- Bottles Flatpak integration and `paru` AUR helper. No other AUR packages are installed automatically.
- Flatpak and Flathub are configured by a retrying first-boot system service after D-Bus and network are available; that service then installs Bottles. It does not try to use Flatpak's system helper inside `arch-chroot`.
- Caelestia input/Quick Share support uses `ydotool`, an access-controlled `uinput` udev rule, and Avahi. It does not install or enable a firewall service just to open a port.
- PipeWire, NetworkManager+iwd, AMD Mesa/Vulkan stack, Intel microcode, Bluetooth, CUPS printing, Avahi, fstrim and power-profiles-daemon.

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
