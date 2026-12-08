# OliOS Caelestia KDE integration

This module stages the official Caelestia KDE setup for the first graphical login. It does not run the upstream desktop installer inside chroot: Caelestia configures a live Plasma session and starts user services, so doing that before the first login would be incorrect.

## What happens

1. The Arch installer stages the first-run launcher and OliOS lockscreen bridge.
2. On the first KDE Plasma 6 Wayland login, Konsole opens the official Caelestia setup wizard as the target user.
3. The upstream wizard installs the full Caelestia shell, dependencies, panels, launcher, widgets and user services.
4. Before setup runs, OliOS lockscreen files are copied into the exact upstream package source tree. The package ID is verified as `caelestia.desktop`.
5. The upstream shell setup installs the modified package into the user's Plasma shell directory and selects `caelestia.desktop`.
6. The IPC bridge uses the real `caelestia-shell-ipc` supplied by the full shell. It falls back to empty notifications/media only when the bridge is tested without the shell.
7. The first-run autostart entry is removed after success. On failure, it is disabled to prevent a repeated window on every login; the log and manual retry command remain available.

Upstream currently documents Arch-based systems, KDE Plasma 6 on Wayland and Qt 6.9+ as requirements. Its Arch setup installs `yay` and may build AUR packages. The wizard runs as the normal user and may ask for sudo authorization.

## Installation from the OliOS Arch live installer

The main component dispatcher calls:

```bash
OLIOS_CAELESTIA_USER="$TARGET_USER" bash /root/olios-install-caelestia-kde.sh
```

The standalone `olios-caelestia.desktop` package is installed and selected first as a fallback **KDE ScreenLocker greeter only**. KDE's `kscreenlocker_greet` reads `ShellPackage` from `plasmashellrc`; this does not replace the ordinary Plasma desktop shell or its panels. When the full Caelestia setup succeeds, it installs the same OliOS QML overlay inside the complete upstream greeter package `caelestia.desktop` and changes the greeter selection to that package. If full setup fails or is cancelled, the standalone OliOS greeter remains usable.

## Manual retry

After booting into KDE Plasma 6 Wayland:

```bash
/usr/local/bin/olios-caelestia-first-run
```

Log file:

```text
~/.local/state/olios/caelestia-first-run.log
```

## Important

- This stages the integration during OS installation; the full shell is installed at first graphical login.
- The upstream setup wizard controls optional packages and desktop configuration. Review its choices, especially optional KDE applications and the SDDM theme. rEFInd remains OliOS's boot manager; SDDM is only the graphical login manager.
- The upstream Caelestia shell is a full Plasma customization and replaces the normal panel/launcher experience.
- CI verifies staging, the pinned upstream file layout, lockscreen overlay wiring and IPC delegation. Only a real Plasma Wayland session can verify Quickshell startup, panels, widgets, lock/unlock and authentication. The lock-screen setting is a ScreenLocker greeter setting, not a replacement for Plasma's desktop shell.
- Upstream source is pinned to `b6ec5e56e9ecc8c6b7fea44bb0b1c74265a3a259` (Caelestia 2.7.6).

Upstream: https://github.com/caelestia-kde/caelestia
