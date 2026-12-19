#!/usr/bin/env bash
# Verify that the built ISO carries the PCIe/AER safe-boot entry in both live
# menus, that the BIOS include order keeps it below the default live entry, and
# that the default syslinux entry is still the only one marked "menu default".
# Usage: test-boot-menu.sh <iso>
set -Eeuo pipefail

iso=$(realpath "${1:?usage: test-boot-menu.sh <iso>}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

if ! command -v xorriso >/dev/null 2>&1; then
  echo "xorriso is required to inspect the ISO" >&2
  exit 1
fi

extract() {
  if ! xorriso -osirrox on -indev "$iso" -extract "$1" "$2" >/dev/null 2>&1; then
    fail "cannot extract $1 from the ISO"
  fi
}

extract /isolinux "$tmp/isolinux"
extract /boot/grub "$tmp/grub"

syslinux_menu=$tmp/isolinux/menu.cfg
syslinux_safe=$tmp/isolinux/safe.cfg
syslinux_live=$tmp/isolinux/live.cfg
grub_cfg=$tmp/grub/grub.cfg

safe_label='label live-amd64-safe'
safe_title='Live system (safe boot, no PCIe ASPM/AER)'
flags='pcie_aspm=off pci=noaer'

# BIOS menu: the entry file, its label, its kernel flags and its include.
if [ ! -f "$syslinux_safe" ]; then
  fail "isolinux/safe.cfg is missing from the ISO"
else
  grep -qx "$safe_label" "$syslinux_safe" ||
    fail "isolinux/safe.cfg has no '$safe_label' label"
  grep -q "$flags" "$syslinux_safe" ||
    fail "isolinux/safe.cfg does not append '$flags'"
  grep -qx '	menu label ^Live system (safe boot, no PCIe ASPM/AER)' "$syslinux_safe" ||
    fail "isolinux/safe.cfg has no safe-boot menu label"
fi

if [ ! -f "$syslinux_menu" ]; then
  fail "isolinux/menu.cfg is missing from the ISO"
else
  live_line=$(grep -n '^include live\.cfg$' "$syslinux_menu" | cut -d: -f1 || true)
  safe_line=$(grep -n '^include safe\.cfg$' "$syslinux_menu" | cut -d: -f1 || true)
  if [ -z "$live_line" ] || [ -z "$safe_line" ]; then
    fail "isolinux/menu.cfg does not include both live.cfg and safe.cfg"
  elif [ "$safe_line" -le "$live_line" ]; then
    fail "isolinux/menu.cfg includes safe.cfg before the default live entry"
  fi
fi

if [ ! -f "$syslinux_live" ]; then
  fail "isolinux/live.cfg is missing from the ISO"
else
  defaults=$(grep -c 'menu default' "$syslinux_live" || true)
  [ "$defaults" -eq 1 ] ||
    fail "isolinux/live.cfg has $defaults 'menu default' entries, expected 1"
fi

# UEFI menu: the entry title, its kernel flags and its position after the
# generated default live entry.
if [ ! -f "$grub_cfg" ]; then
  fail "boot/grub/grub.cfg is missing from the ISO"
else
  grep -qx "menuentry \"$safe_title\" {" "$grub_cfg" ||
    fail "boot/grub/grub.cfg has no '$safe_title' entry"
  if ! grep -A2 -F "menuentry \"$safe_title\"" "$grub_cfg" | grep -q "$flags"; then
    fail "the GRUB safe-boot entry does not use '$flags'"
  fi
  first_entry=$(grep -n '^menuentry ' "$grub_cfg" | head -n 1 | cut -d: -f1 || true)
  safe_entry=$(grep -nF "menuentry \"$safe_title\"" "$grub_cfg" | head -n 1 | cut -d: -f1 || true)
  if [ -z "$first_entry" ] || [ -z "$safe_entry" ]; then
    fail "cannot locate the GRUB live and safe-boot entries"
  elif [ "$safe_entry" -le "$first_entry" ]; then
    fail "the GRUB safe-boot entry is not below the default live entry"
  fi
  if ! grep -q '^set default=0' "$tmp/grub/config.cfg"; then
    fail "boot/grub/config.cfg does not keep the first entry as the default"
  fi
fi

[ "$failed" -eq 0 ] || exit 1
echo "the ISO boot menus carry the PCIe/AER safe-boot entry"
