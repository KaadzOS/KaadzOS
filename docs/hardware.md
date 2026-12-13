# Hardware reports

The image is built and verified in QEMU on both firmwares, and the session
wrapper has a documented fallback for VirtualBox, VMware and Parallels. These
are the machines that have been checked so far.

**No physical-machine report has been published yet.** If you install KaadzOS on
real hardware, run `kaadzos-report`, open a hardware report issue and paste the
block. Reports that name a failure are more useful than reports that do not.

## Virtual machines

| Machine | Firmware | Graphics | Result | Notes |
|---|---|---|---|---|
| QEMU (CI) | Syslinux BIOS | `virtio-gpu`, pixman | boot + install pass | Every image-changing push; screenshot and serial log kept as CI artifacts. |
| QEMU (CI) | GRUB / OVMF UEFI | `virtio-gpu`, pixman | boot + install pass | Same run as BIOS. |
| VirtualBox | BIOS or UEFI | VMSVGA, 3D off | supported baseline | 2 CPUs, 4 GB RAM. Other controllers are not tested. |
| VMware | BIOS or UEFI | software renderer | expected, not in CI | The wrapper detects the DMI string and forces pixman. |
| Parallels | UEFI | software renderer | expected, not in CI | Same fallback as VMware. |

## Physical machines

| Machine | CPU / GPU | Wi-Fi | Firmware | Result | Report |
|---|---|---|---|---|---|
| _(none yet)_ | | | | | |

## What a report should contain

- The `kaadzos-report` block. It redacts the serial number, MAC addresses and
  hostname unless you pass `--full`.
- Live session, installed system, or both.
- What worked: boot, Wi-Fi join, Bluetooth device, audio, external display,
  suspend and resume, battery, printer.
- What did not work, and whether it stopped the install.

## Known hardware behaviour

- **Suspend.** logind suspends on lid close and `swayidle` locks the session
  before sleep. Hibernation is not configured.
- **NVIDIA.** The open kernel module is what Debian ships; Sway needs a working
  GBM/EGL stack. If the session fails to start, set `WLR_RENDERER=pixman` to
  confirm the driver is the cause, then report it.
- **Secure Boot.** Disable it for the live USB. The installed system supports it.
