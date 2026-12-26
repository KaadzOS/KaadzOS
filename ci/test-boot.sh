#!/usr/bin/env bash
set -Eeuo pipefail

firmware=${1:?usage: test-boot.sh <bios|uefi> <iso> <output-directory>}
iso=$(realpath "${2:?missing ISO path}")
output_dir=$(realpath -m "${3:?missing output directory}")

if [[ "$firmware" != "bios" && "$firmware" != "uefi" ]]; then
  echo "Unsupported firmware: $firmware" >&2
  exit 2
fi

mkdir -p "$output_dir"
serial_log="$output_dir/$firmware-serial.log"
qemu_log="$output_dir/$firmware-qemu.log"
monitor="$output_dir/$firmware-monitor.sock"
screenshot_ppm="$output_dir/$firmware.ppm"
screenshot_png="$output_dir/$firmware.png"

acceleration=(-accel tcg,thread=multi -cpu max)
if [[ -c /dev/kvm && -r /dev/kvm && -w /dev/kvm ]]; then
  acceleration=(-accel kvm -cpu host)
fi

qemu_args=(
  -name "KaadzOS-$firmware"
  -machine q35
  -m 2048
  -smp 2
  "${acceleration[@]}"
  -device virtio-vga
  -display none
  -serial "file:$serial_log"
  -monitor "unix:$monitor,server=on,wait=off"
  -no-reboot
  -boot order=d,menu=on
  -drive "file=$iso,media=cdrom,readonly=on"
)

if [[ "$firmware" == "uefi" ]]; then
  code=/usr/share/OVMF/OVMF_CODE_4M.fd
  vars=/usr/share/OVMF/OVMF_VARS_4M.fd

  if [[ ! -f "$code" || ! -f "$vars" ]]; then
    code=/usr/share/OVMF/OVMF_CODE.fd
    vars=/usr/share/OVMF/OVMF_VARS.fd
  fi

  if [[ ! -f "$code" || ! -f "$vars" ]]; then
    echo "OVMF firmware files were not found" >&2
    exit 1
  fi

  vars_copy="$output_dir/OVMF_VARS.fd"
  cp "$vars" "$vars_copy"
  qemu_args+=(
    -drive "if=pflash,format=raw,readonly=on,file=$code"
    -drive "if=pflash,format=raw,file=$vars_copy"
  )
fi

qemu-system-x86_64 "${qemu_args[@]}" >"$qemu_log" 2>&1 &
qemu_pid=$!

capture_screenshot() {
  if [[ -S "$monitor" && ! -f "$screenshot_png" ]]; then
    printf 'screendump %s\n' "$screenshot_ppm" | socat - "UNIX-CONNECT:$monitor" || true
    if [[ -s "$screenshot_ppm" ]]; then
      pnmtopng "$screenshot_ppm" > "$screenshot_png" || true
    fi
  fi
}

cleanup() {
  capture_screenshot
  kill "$qemu_pid" 2>/dev/null || true
  wait "$qemu_pid" 2>/dev/null || true
  rm -f "$monitor"
}

# The job log needs a token to read, but the check-run annotations are public.
# Mirror the guest markers there, so a failed boot is diagnosable from the run
# page without downloading the artifact.
annotate_guest_markers() { # <serial log>
  local file=$1 line
  [[ -s "$file" ]] || return 0
  grep -E 'KAADZOS_[A-Z_]+' "$file" 2>/dev/null | tail -n 30 | \
    while IFS= read -r line; do
      printf '::error::%s\n' "$line" >&2
    done
  sed -n '/=== desktop elements ===/,/^=== /p' "$file" 2>/dev/null | head -n 20 | \
    while IFS= read -r line; do
      printf '::error::%s\n' "$line" >&2
    done
  tail -n 40 "$file" 2>/dev/null | \
    while IFS= read -r line; do
      printf '::error::serial: %s\n' "$line" >&2
    done
}

annotate_failure() {
  local rc=$?
  if (( rc != 0 )); then
    echo "::error::the $firmware boot test failed (exit $rc)" >&2
    annotate_guest_markers "$serial_log"
  fi
  return "$rc"
}
trap 'annotate_failure; cleanup' EXIT

# Debian Live boot menus wait for input, so select their default live entry.
for _ in {1..3}; do
  sleep 5
  if [[ -S "$monitor" ]]; then
    printf 'sendkey ret\n' | socat - "UNIX-CONNECT:$monitor" >/dev/null
  fi
done

deadline=$((SECONDS + 480))
while (( SECONDS < deadline )); do
  if grep -q 'KAADZOS_SWAY_READY' "$serial_log" 2>/dev/null; then
    # Wait (bounded) for the guest diagnostics so the config-warning marker is
    # present before we judge whether the desktop is acceptable.
    for _ in {1..60}; do
      grep -q 'KAADZOS_DIAG_END' "$serial_log" 2>/dev/null && break
      sleep 1
    done

    # Give the compositor a moment to paint, then capture the framebuffer.
    sleep 8
    capture_screenshot
    if [[ ! -s "$screenshot_png" ]]; then
      echo "Sway became ready but no screenshot was captured under $firmware" >&2
      exit 1
    fi

    # A red swaynag bar means the Sway config emitted errors/warnings; the
    # desktop is not polished, so fail the run.
    if grep -q 'KAADZOS_SWAY_CONFIG_WARNINGS' "$serial_log" 2>/dev/null; then
      echo "Sway reported config warnings (swaynag error bar) under $firmware" >&2
      exit 1
    fi

    # The core command-line baseline must be present in the live image.
    if grep -q 'KAADZOS_COMMANDS_MISSING' "$serial_log" 2>/dev/null; then
      echo "Missing core commands under $firmware:" >&2
      grep 'KAADZOS_COMMANDS_MISSING' "$serial_log" >&2
      exit 1
    fi

    # Bluetooth must be enabled and healthy even though the CI VM has no
    # adapter, Waybar must be running with the Bluetooth module present, the
    # control centre helper/launcher/module, settings/display helper, network
    # picker, Thunar file actions, the polkit agent and portal activation must
    # all pass.
    if grep -Eq 'KAADZOS_BLUETOOTH_(FAILED|DISABLED|MODULE_MISSING)|KAADZOS_WAYBAR_FAILED|KAADZOS_CONTROL_MISSING|KAADZOS_SETTINGS_MISSING|KAADZOS_NETWORK_MISSING|KAADZOS_UPDATES_MISSING|KAADZOS_FILE_ACTIONS_MISSING|KAADZOS_POLKIT_AGENT_MISSING|KAADZOS_PORTAL_FAILED|KAADZOS_LAUNCHER_MISSING|KAADZOS_DESKTOP_DOCK_MISSING|KAADZOS_DESKTOP_ICONS_MISSING' "$serial_log" 2>/dev/null; then
      echo "Bluetooth, Waybar, control centre, settings/display, network, updates, file actions, polkit agent, portal, launchers or desktop elements check failed under $firmware:" >&2
      grep -E 'KAADZOS_BLUETOOTH_|KAADZOS_WAYBAR_|KAADZOS_CONTROL_|KAADZOS_SETTINGS_|KAADZOS_NETWORK_|KAADZOS_UPDATES_|KAADZOS_FILE_ACTIONS_|KAADZOS_POLKIT_AGENT_|KAADZOS_PORTAL_|KAADZOS_LAUNCHER_|KAADZOS_DESKTOP_' "$serial_log" >&2
      exit 1
    fi
    if ! grep -q 'KAADZOS_BLUETOOTH_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_BLUETOOTH_MODULE_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_WAYBAR_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_CONTROL_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_SETTINGS_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_NETWORK_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_UPDATES_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_FILE_ACTIONS_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_POLKIT_AGENT_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_PORTAL_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_LAUNCHER_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_DESKTOP_DOCK_OK' "$serial_log" 2>/dev/null \
      || ! grep -q 'KAADZOS_DESKTOP_ICONS_OK' "$serial_log" 2>/dev/null; then
      echo "Bluetooth/Waybar/control/settings/network/updates/file-actions/polkit/portal/launcher/desktop readiness markers are missing under $firmware" >&2
      grep -E 'KAADZOS_BLUETOOTH_|KAADZOS_WAYBAR_|KAADZOS_CONTROL_|KAADZOS_SETTINGS_|KAADZOS_NETWORK_|KAADZOS_UPDATES_|KAADZOS_FILE_ACTIONS_|KAADZOS_POLKIT_AGENT_|KAADZOS_PORTAL_|KAADZOS_LAUNCHER_|KAADZOS_DESKTOP_' "$serial_log" >&2 || true
      exit 1
    fi

    # Report the idle-RAM diagnostic the guest emitted (non-fatal report).
    ram_line=$(grep 'KAADZOS_IDLE_RAM' "$serial_log" 2>/dev/null | tail -n 1 || true)
    if [ -n "$ram_line" ]; then
      echo "$ram_line"
      if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        {
          echo ""
          echo "### Idle RAM ($firmware)"
          echo '```'
          echo "$ram_line"
          echo '```'
        } >> "$GITHUB_STEP_SUMMARY" || true
      fi
    fi

    echo "KaadzOS reached a running Sway session under $firmware"
    exit 0
  fi

  if ! kill -0 "$qemu_pid" 2>/dev/null; then
    echo "QEMU exited before Sway became ready under $firmware" >&2
    exit 1
  fi

  sleep 5
done

echo "Timed out waiting for Sway under $firmware" >&2
exit 1
