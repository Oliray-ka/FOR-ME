#!/usr/bin/env bash
set -Eeuo pipefail

cat >&2 <<'MESSAGE'
OliOS: standalone lockscreen activation is intentionally disabled.

KDE's ShellPackage setting selects the WHOLE Plasma shell, not just the lock screen.
The standalone OliOS package contains only lock-screen QML and must never be selected
as ShellPackage; doing so can leave Plasma without its normal desktop UI.

The supported path is to install the full Caelestia KDE shell. The OliOS lock screen
overlay is merged into that complete shell by:
  /usr/local/bin/olios-caelestia-first-run

After the full Caelestia setup succeeds, upstream configures ShellPackage=caelestia.desktop.
MESSAGE
exit 1
