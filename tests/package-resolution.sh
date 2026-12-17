#!/usr/bin/env bash
# Resolve the exact OliOS package list against live Arch and CachyOS repositories.
# This runs only inside an ephemeral Arch container; it never installs to a disk.
set -Eeuo pipefail
export LANG=C LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
die() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }
ok() { printf '[PASS] %s\n' "$*"; }

[[ -f /etc/arch-release ]] || die "Run this check inside an Arch Linux environment."
[[ "$(id -u)" -eq 0 ]] || die "Run this check as root inside the container."

log() { printf '\n[PackageResolution] %s\n' "$*"; }
log "Initializing Arch keyring and installing resolver tools."
pacman-key --init
pacman-key --populate archlinux
pacman -Syu --needed --noconfirm archlinux-keyring curl libarchive ca-certificates

CACHYOS_KEY="F3B607488DB35A47"
CACHYOS_FINGERPRINT="882DCFE48E2051D48E2562ABF3B607488DB35A47"
CACHYOS_REPO_BASE="https://mirror.cachyos.org/repo/x86_64_v3"
CACHYOS_STABLE_REPO_BASE="https://mirror.cachyos.org/repo/x86_64/cachyos"
log "Fetching and verifying the official CachyOS signing key."
pacman-key --recv-keys "$CACHYOS_KEY" --keyserver hkps://keyserver.ubuntu.com
CACHYOS_ACTUAL_FINGERPRINT="$(gpg --homedir /etc/pacman.d/gnupg --with-colons --fingerprint "$CACHYOS_KEY" | awk -F: '$1 == "fpr" { print toupper($10); exit }')"
[[ "$CACHYOS_ACTUAL_FINGERPRINT" == "$CACHYOS_FINGERPRINT" ]] || die "CachyOS key fingerprint mismatch."
pacman-key --lsign-key "$CACHYOS_KEY"

log "Configuring stock pacman for x86_64 and x86_64_v3."
if grep -Eq '^[[:space:]]*Architecture[[:space:]]*=' /etc/pacman.conf; then
    sed -i -E 's|^[[:space:]]*Architecture[[:space:]]*=.*|Architecture = x86_64 x86_64_v3|' /etc/pacman.conf
else
    grep -q '^\[options\]$' /etc/pacman.conf || die "Pacman configuration has no [options] section."
    sed -i '/^\[options\]$/a Architecture = x86_64 x86_64_v3' /etc/pacman.conf
fi
if ! grep -q '^\[multilib\]' /etc/pacman.conf; then
    printf '\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n' >> /etc/pacman.conf
fi

PACMAN_CONF_TMP="$(mktemp /tmp/olios-pacman-conf.XXXXXX)"
if ! awk -v cachyos_base="$CACHYOS_REPO_BASE" -v cachyos_stable_base="$CACHYOS_STABLE_REPO_BASE" '
    BEGIN { skip_repo = 0; inserted = 0 }
    /^\[[^]]+\]$/ {
        section = $0
        if (section == "[cachyos-v3]" || section == "[cachyos-core-v3]" || section == "[cachyos-extra-v3]" || section == "[cachyos]") {
            skip_repo = 1
            next
        }
        skip_repo = 0
        if (section == "[core]" && !inserted) {
            print "[cachyos-v3]"
            print "Server = " cachyos_base "/cachyos-v3"
            print "SigLevel = Required DatabaseOptional"
            print ""
            print "[cachyos-core-v3]"
            print "Server = " cachyos_base "/cachyos-core-v3"
            print "SigLevel = Required DatabaseOptional"
            print ""
            print "[cachyos-extra-v3]"
            print "Server = " cachyos_base "/cachyos-extra-v3"
            print "SigLevel = Required DatabaseOptional"
            print ""
            print "[cachyos]"
            print "Server = " cachyos_stable_base
            print "SigLevel = Required DatabaseOptional"
            print ""
            inserted = 1
        }
    }
    !skip_repo { print }
    END { if (!inserted) exit 42 }
' /etc/pacman.conf > "$PACMAN_CONF_TMP"; then
    rm -f "$PACMAN_CONF_TMP"
    die "Could not place CachyOS repositories before [core]."
fi
install -m 0644 "$PACMAN_CONF_TMP" /etc/pacman.conf
rm -f "$PACMAN_CONF_TMP"

log "Synchronizing current Arch, multilib and CachyOS databases."
pacman -Sy --noconfirm

log "Downloading only Happ metadata to include its real runtime dependencies."
TEMP_DIR="$(mktemp -d /tmp/olios-package-resolution.XXXXXX)"
trap 'rm -rf -- "$TEMP_DIR"' EXIT
HAPP_URL="https://github.com/Happ-proxy/happ-desktop/releases/download/4.8.17/Happ.linux.x64.pkg.tar.zst"
HAPP_SHA256="368182f972e385f37627a16c1259be747d8bd23896eb37b88a564c537eb0fcf1"
curl -fL --retry 5 --retry-all-errors --connect-timeout 15 --max-time 900 "$HAPP_URL" -o "$TEMP_DIR/happ.pkg.tar.zst"
[[ "$(sha256sum "$TEMP_DIR/happ.pkg.tar.zst" | awk '{print $1}')" == "$HAPP_SHA256" ]] || die "Happ package checksum mismatch."
HAPP_PKGINFO_ENTRY="$(bsdtar -tf "$TEMP_DIR/happ.pkg.tar.zst" | awk '/(^|\/)\.PKGINFO$/ { print; exit }')"
[[ -n "$HAPP_PKGINFO_ENTRY" ]] || die "Happ package has no .PKGINFO."
bsdtar -xOf "$TEMP_DIR/happ.pkg.tar.zst" "$HAPP_PKGINFO_ENTRY" > "$TEMP_DIR/happ.PKGINFO"
HAPP_DEPENDENCIES=()
while IFS= read -r dependency; do
    package="${dependency%%[<=>]*}"
    [[ "$package" =~ ^[a-zA-Z0-9@._+-]+$ ]] || die "Invalid Happ dependency: $dependency"
    HAPP_DEPENDENCIES+=("$package")
done < <(sed -n 's/^depend = //p' "$TEMP_DIR/happ.PKGINFO")
if (( ${#HAPP_DEPENDENCIES[@]} )); then
    mapfile -t HAPP_DEPENDENCIES < <(printf '%s\n' "${HAPP_DEPENDENCIES[@]}" | LC_ALL=C sort -u)
fi

log "Resolving the exact package array from install.sh; CachyOS mkinitcpio is the initramfs provider."
mapfile -t PACKAGES < <(sed -n '/^PACKAGES=(/,/^)/p' "$ROOT/install.sh" | sed '1d;$d' | tr '[:space:]' '\n' | sed '/^$/d')
(( ${#PACKAGES[@]} > 0 )) || die "Could not extract PACKAGES array from install.sh."
PACKAGES+=("${HAPP_DEPENDENCIES[@]}")
CACHY_PACKAGES=(linux-cachyos linux-cachyos-headers)
if ! pacman --debug -Sp --print-format '%n' -- "${PACKAGES[@]}" "${CACHY_PACKAGES[@]}" > "$TEMP_DIR/package-plan.txt" 2> "$TEMP_DIR/package-resolution.err"; then
    printf '\\n[PackageResolution] pacman reported the following resolver output:\\n' >&2
    cat "$TEMP_DIR/package-resolution.err" >&2
    printf '\\n[PackageResolution] Requested package tokens:\\n' >&2
    printf '  %s\\n' "${PACKAGES[@]}" "${CACHY_PACKAGES[@]}" >&2
    die "pacman could not resolve the complete OliOS package set."
fi
(( $(wc -l < "$TEMP_DIR/package-plan.txt") > 0 )) || die "pacman returned an empty package plan."

MKINITCPIO_INFO="$(pacman -Si mkinitcpio)"
grep -Eq '^Repository[[:space:]]*:[[:space:]]*cachyos
grep -Eq '^Repository[[:space:]]*:[[:space:]]*cachyos-v3$' <<<"$KERNEL_INFO" || die "linux-cachyos did not resolve from the CachyOS v3 repository."
grep -Eq '^Architecture[[:space:]]*:[[:space:]]*x86_64_v3$' <<<"$KERNEL_INFO" || die "linux-cachyos is not the x86_64_v3 build."
ok "Resolved $(wc -l < "$TEMP_DIR/package-plan.txt" | tr -d '[:space:]') packages; mkinitcpio provides initramfs and linux-cachyos is the signed x86_64_v3 build."
printf '\nPackage resolution passed. Nothing was installed or written to a disk.\n' <<<"$MKINITCPIO_INFO" || die "mkinitcpio did not resolve from the CachyOS stable repository."
grep -Eq '^Provides[[:space:]]*:[[:space:]]*initramfs
grep -Eq '^Repository[[:space:]]*:[[:space:]]*cachyos-v3$' <<<"$KERNEL_INFO" || die "linux-cachyos did not resolve from the CachyOS v3 repository."
grep -Eq '^Architecture[[:space:]]*:[[:space:]]*x86_64_v3$' <<<"$KERNEL_INFO" || die "linux-cachyos is not the x86_64_v3 build."
ok "Resolved $(wc -l < "$TEMP_DIR/package-plan.txt" | tr -d '[:space:]') packages; linux-cachyos is the signed x86_64_v3 build."
printf '\nPackage resolution passed. Nothing was installed or written to a disk.\n' <<<"$MKINITCPIO_INFO" || die "Selected mkinitcpio package does not provide the required initramfs virtual dependency."
KERNEL_INFO="$(pacman -Si linux-cachyos)"
grep -Eq '^Repository[[:space:]]*:[[:space:]]*cachyos-v3$' <<<"$KERNEL_INFO" || die "linux-cachyos did not resolve from the CachyOS v3 repository."
grep -Eq '^Architecture[[:space:]]*:[[:space:]]*x86_64_v3$' <<<"$KERNEL_INFO" || die "linux-cachyos is not the x86_64_v3 build."
ok "Resolved $(wc -l < "$TEMP_DIR/package-plan.txt" | tr -d '[:space:]') packages; linux-cachyos is the signed x86_64_v3 build."
printf '\nPackage resolution passed. Nothing was installed or written to a disk.\n'