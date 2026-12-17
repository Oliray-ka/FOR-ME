#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }
pass() { printf '[PASS] %s\n' "$*"; }

FILES=(
    "$ROOT/install.sh"
    "$ROOT/olios-components/install-from-live.sh"
    "$ROOT/olios-components/olios-caelestia-first-login.sh"
    "$ROOT/packages/paru-bin/PKGBUILD"
)
for file in "${FILES[@]}"; do
    [[ -f "$file" ]] || fail "Missing file: $file"
    bash -n "$file" || fail "Bash syntax error: $file"
done
pass "Bash syntax for installer, orchestrator, first-login setup and PKGBUILD"

HELP_OUTPUT="$(bash "$ROOT/install.sh" --help)"
grep -q 'OliOS 0.2.0 installer' <<<"$HELP_OUTPUT" || fail "Installer help did not run"
pass "Installer help path works without root or hardware"

grep -Fq 'TARGET_DEFAULT="/dev/nvme0n1p2"' "$ROOT/install.sh" || fail "Wrong fixed root target"
grep -Fq 'EXPECTED_DISK_MODEL="PSEJN512GA87EC0"' "$ROOT/install.sh" || fail "Missing SSD model guard"
grep -Fq 'linux-cachyos' "$ROOT/install.sh" || fail "CachyOS kernel missing"
grep -Fq 'linux linux-headers' "$ROOT/install.sh" || fail "Arch fallback kernel missing"
grep -Fq 'REFIND_GLASSY_REV=' "$ROOT/install.sh" || fail "Pinned Glassy theme missing"
pass "Private hardware, kernel and bootloader profile checks"

if grep -Eq 'zram-generator|NOPASSWD|passwd[[:space:]]+-d' "$ROOT/install.sh"; then
    fail "Forbidden ZRAM or passwordless-account configuration found"
fi
grep -Fq 'OLIOS-INITIAL-PASSWORD.txt' "$ROOT/install.sh" || fail "Initial password handoff file missing"
grep -Fq 'mode 0600' "$ROOT/install.sh" || fail "Password file protection note missing"
pass "No ZRAM, empty password or NOPASSWD sudo; password handoff present"

[[ -f "$ROOT/olios-components/olios-caelestia-first-login.sh" ]] || fail "Caelestia first-login script missing"
[[ -f "$ROOT/olios-components/install-from-live.sh" ]] || fail "Component orchestrator missing"
[[ -f "$ROOT/packages/paru-bin/PKGBUILD" ]] || fail "paru PKGBUILD missing"
grep -Fq 'MAYONNAISE_JOBS' "$ROOT/olios-components/install-from-live.sh" || fail "Mayonnaise integration missing"
grep -Fq 'install-bottles-integration.sh' "$ROOT/olios-components/install-from-live.sh" || fail "Bottles integration missing"
grep -Fq 'f2c96d603adc5edd20a993570bbae74d614b5655' "$ROOT/olios-components/olios-caelestia-first-login.sh" || fail "Caelestia commit is not pinned"
pass "Mayonnaise, Bottles, paru and pinned Caelestia wiring"

PKGBUILD_SHA="$(grep -oE "dca66fdd2b7c8e0ceff1133dbf5ba552cfa486af88f807170dd9b6ca0909d745" "$ROOT/packages/paru-bin/PKGBUILD" || true)"
[[ -n "$PKGBUILD_SHA" ]] || fail "paru-bin upstream SHA-256 is missing"
pass "paru-bin pinned release checksum is present"

printf '\nStatic tests passed. No Arch install, hardware boot or GUI runtime was exercised.\n'
