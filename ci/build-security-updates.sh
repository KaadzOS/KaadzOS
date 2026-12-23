#!/usr/bin/env bash
# Build the kaadzos-security-updates .deb.
#
# Usage:
#   ci/build-security-updates.sh <version> <output-dir>
#
# The package arms the automatic Debian security updates that v0.5.2 ships on
# an installed system from an older ISO (0.5.0 or 0.5.1), without a reinstall.
# It depends on unattended-upgrades from Debian, installs the KaadzOS policy
# and the installed-only systemd drop-ins, and adds the trixie-security suite
# to the APT sources when the system does not have it yet.
set -euo pipefail

version=${1:?usage: build-security-updates.sh <version> <output-dir>}
out=${2:?usage: build-security-updates.sh <version> <output-dir>}

case "$version" in
  ''|*[!0-9A-Za-z.+:~-]*)
    echo "error: invalid Debian version: $version" >&2
    exit 1
    ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
conf="$root/config/includes.chroot/etc"
mkdir -p "$out"
out=$(cd "$out" && pwd)
pkg="$out/kaadzos-security-updates"

rm -rf "$pkg"
mkdir -p "$pkg/DEBIAN" \
  "$pkg/etc/apt/apt.conf.d" \
  "$pkg/etc/systemd/system/apt-daily.service.d" \
  "$pkg/etc/systemd/system/apt-daily-upgrade.service.d" \
  "$pkg/etc/systemd/system/unattended-upgrades.service.d"

# The same canonical files the ISO ships. The policy file also arms the
# periodic jobs, so a system that never had 20auto-upgrades is still covered.
install -m 0644 "$conf/apt/apt.conf.d/52kaadzos-unattended-upgrades" \
  "$pkg/etc/apt/apt.conf.d/52kaadzos-unattended-upgrades"
for unit in apt-daily apt-daily-upgrade unattended-upgrades; do
  install -m 0644 \
    "$conf/systemd/system/$unit.service.d/kaadzos-installed-only.conf" \
    "$pkg/etc/systemd/system/$unit.service.d/kaadzos-installed-only.conf"
done

cat > "$pkg/DEBIAN/postinst" <<'POSTINST'
#!/bin/sh
# Add the Debian security suite the security-only policy needs, unless the
# system already has it. KAADZOS_ROOT is a test hook; real installs use /.
set -eu

root=${KAADZOS_ROOT:-}

if ! grep -Eqs 'debian-security|trixie-security' \
    "$root/etc/apt/sources.list" "$root"/etc/apt/sources.list.d/* 2>/dev/null; then
  mkdir -p "$root/etc/apt/sources.list.d"
  cat > "$root/etc/apt/sources.list.d/kaadzos-security.list" <<'EOF'
# Added by kaadzos-security-updates: the security-only unattended-upgrades
# policy can match only Debian security, so the suite must be configured.
deb http://security.debian.org/debian-security trixie-security main contrib non-free-firmware
EOF
  echo "kaadzos-security-updates: added the trixie-security suite"
fi

if [ -z "$root" ] && [ -d /run/systemd/system ]; then
  systemctl daemon-reload >/dev/null 2>&1 || true
fi

exit 0
POSTINST

cat > "$pkg/DEBIAN/postrm" <<'POSTRM'
#!/bin/sh
# Drop the suite file the postinst may have added. The conffiles under /etc
# follow the normal dpkg rules (kept on remove, deleted on purge).
set -eu

if [ "${1:-}" = remove ] || [ "${1:-}" = purge ]; then
  rm -f "${KAADZOS_ROOT:-}/etc/apt/sources.list.d/kaadzos-security.list"
fi

if [ -z "${KAADZOS_ROOT:-}" ] && [ -d /run/systemd/system ]; then
  systemctl daemon-reload >/dev/null 2>&1 || true
fi
POSTRM

chmod 0755 "$pkg/DEBIAN/postinst" "$pkg/DEBIAN/postrm"

# dpkg-deb does not derive conffiles on its own; list the shipped /etc files.
cat > "$pkg/DEBIAN/conffiles" <<'CONFFILES'
/etc/apt/apt.conf.d/52kaadzos-unattended-upgrades
/etc/systemd/system/apt-daily.service.d/kaadzos-installed-only.conf
/etc/systemd/system/apt-daily-upgrade.service.d/kaadzos-installed-only.conf
/etc/systemd/system/unattended-upgrades.service.d/kaadzos-installed-only.conf
CONFFILES

installed_size=$(du -sk "$pkg/etc" | cut -f1)

cat > "$pkg/DEBIAN/control" <<EOF
Package: kaadzos-security-updates
Version: $version
Architecture: all
Depends: unattended-upgrades
Maintainer: KaadzOS <kaadzos@users.noreply.github.com>
Section: admin
Priority: optional
Installed-Size: $installed_size
Description: Arm automatic Debian security updates on an existing KaadzOS install
 v0.5.2 arms unattended-upgrades in the ISO and in the installer. This
 package brings the same configuration to installed 0.5.0 and 0.5.1
 systems: it depends on unattended-upgrades, installs the security-only
 policy and the installed-only systemd drop-ins, and adds the
 trixie-security suite to the APT sources when it is missing.
EOF

# Fixed timestamps keep the .deb reproducible for a given input tree.
find "$pkg" -exec touch -h -d '2026-01-01 00:00:00 UTC' {} +

dpkg-deb --build --root-owner-group "$pkg" \
  "$out/kaadzos-security-updates_${version}_all.deb"

echo "built $out/kaadzos-security-updates_${version}_all.deb"
