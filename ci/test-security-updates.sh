#!/usr/bin/env bash
# Build and inspect kaadzos-security-updates without credentials or a network.
# Runs in the repo-test container as root; nothing is installed system-wide.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "== build the package =="
bash "$root/ci/build-security-updates.sh" 0.5.2 "$tmp/debs"
deb="$tmp/debs/kaadzos-security-updates_0.5.2_all.deb"
test -f "$deb"

echo "== check the control metadata =="
test "$(dpkg-deb -f "$deb" Package)" = kaadzos-security-updates
test "$(dpkg-deb -f "$deb" Version)" = 0.5.2
test "$(dpkg-deb -f "$deb" Architecture)" = all
dpkg-deb -f "$deb" Depends | grep -q 'unattended-upgrades' \
  || { echo "error: the package must depend on unattended-upgrades" >&2; exit 1; }

echo "== check the shipped configuration matches the ISO =="
dpkg-deb -x "$deb" "$tmp/root"
conf="$root/config/includes.chroot/etc"
policy="$tmp/root/etc/apt/apt.conf.d/52kaadzos-unattended-upgrades"
cmp "$conf/apt/apt.conf.d/52kaadzos-unattended-upgrades" "$policy"
for unit in apt-daily apt-daily-upgrade unattended-upgrades; do
  cmp "$conf/systemd/system/$unit.service.d/kaadzos-installed-only.conf" \
    "$tmp/root/etc/systemd/system/$unit.service.d/kaadzos-installed-only.conf"
done
grep -q 'APT::Periodic::Update-Package-Lists "1"' "$policy" \
  || { echo "error: the policy must arm the periodic package lists" >&2; exit 1; }
grep -q 'APT::Periodic::Unattended-Upgrade "1"' "$policy" \
  || { echo "error: the policy must arm unattended upgrades" >&2; exit 1; }
grep -q 'label=Debian-Security' "$policy" \
  || { echo "error: the policy must be security-only" >&2; exit 1; }
dpkg-deb -I "$deb" conffiles \
  | grep -qx '/etc/apt/apt.conf.d/52kaadzos-unattended-upgrades' \
  || { echo "error: the policy must be a conffile" >&2; exit 1; }

echo "== postinst adds the security suite once =="
dpkg-deb -e "$deb" "$tmp/ctl"
mkdir -p "$tmp/root/etc/apt"
: > "$tmp/root/etc/apt/sources.list"
list="$tmp/root/etc/apt/sources.list.d/kaadzos-security.list"
KAADZOS_ROOT="$tmp/root" sh "$tmp/ctl/postinst" configure
grep -q 'debian-security trixie-security' "$list" \
  || { echo "error: postinst did not add the security suite" >&2; exit 1; }
first=$(cat "$list")
KAADZOS_ROOT="$tmp/root" sh "$tmp/ctl/postinst" configure
test "$(cat "$list")" = "$first"

echo "== postinst leaves an existing security suite alone =="
rm -f "$list"
printf 'deb http://security.debian.org/debian-security trixie-security main contrib non-free-firmware\n' \
  > "$tmp/root/etc/apt/sources.list"
KAADZOS_ROOT="$tmp/root" sh "$tmp/ctl/postinst" configure
test ! -e "$list"

echo "== postinst adds the suite beside a deb822 Debian source without security =="
: > "$tmp/root/etc/apt/sources.list"
cat > "$tmp/root/etc/apt/sources.list.d/debian.sources" <<'EOF'
Types: deb
URIs: http://deb.debian.org/debian
Suites: trixie trixie-updates
Components: main
EOF
KAADZOS_ROOT="$tmp/root" sh "$tmp/ctl/postinst" configure
grep -q 'debian-security trixie-security' "$list"

echo "== postrm removes the suite file it may have added =="
KAADZOS_ROOT="$tmp/root" sh "$tmp/ctl/postrm" remove
test ! -e "$list"

echo "== security updates package test passed =="
