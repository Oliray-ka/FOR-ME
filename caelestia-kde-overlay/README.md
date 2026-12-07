# OliOS Caelestia KDE integration

This module stages the official Caelestia KDE setup for the first graphical login. It does not run the upstream desktop installer inside chroot: Caelestia configures a live Plasma session and starts user services, so doing that before the first login would be incorrect.

## What happens

1. The Arch installer stages the first-run launcher and OliOS lockscreen overlay.
2. On the first KDE Plasma 6 Wayland login, Konsole opens the official Caelestia setup wizard as the target user.
3. The wizard installs the full Caelestia shell, dependencies, panels, launcher, widgets and user services.
4. The OliOS Lock Screen overlay is copied into the upstream lockscreen package before setup. Its package ID remains `caelestia.desktop`, so Caelestia's own lockscreen selection and self-healing continue to work.
5. The first-run autostart entry is removed after a successful setup.

Upstream currently documents Arch-based systems, KDE Plasma 6 on Wayland and Qt 6.9+ as requirements. Its Arch setup uses yay/AUR for some dependencies. The wizard runs as the normal user and may ask for sudo authorization.

## Installation from the OliOS Arch live installer

The main component dispatcher calls:

```bash
OLIOS_CAELESTIA_USER="$TARGET_USER" bash /root/olios-install-caelestia-kde.sh
```

The module is independent of the standalone lockscreen package. The standalone package remains available as a fallback if the full-shell setup is skipped or fails.

## Manual retry

After booting into KDE Plasma 6 Wayland:

```bash
/usr/local/bin/olios-caelestia-first-run
```

## Important

- This stages the integration during OS installation; the full shell is installed at first graphical login.
- The upstream setup wizard controls optional packages and desktop configuration. Review its choices, especially optional KDE applications and the SDDM theme. rEFInd remains OliOS's boot manager; SDDM is only the graphical login manager.
- The upstream Caelestia shell is a full Plasma customization and replaces the normal panel/launcher experience.
- CI can verify shell staging and scripts, but only a real Plasma Wayland session can verify Quickshell startup, panels, widgets, lock/unlock and authentication.
- Upstream source is pinned to `b6ec5e56e9ecc8c6b7fea44bb0b1c74265a3a259` (Caelestia 2.7.6).

Upstream: https://github.com/caelestia-kde/caelestia
