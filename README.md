<div align="center">
  <img src="https://raw.githubusercontent.com/KaadzOS/.github/main/assets/kaadzoslogo.png" alt="KaadzOS" width="100%">
</div>
<p align="center">
  <sub>DEBIAN 13 &nbsp;·&nbsp; SWAY / WAYLAND &nbsp;·&nbsp; AMD64</sub>
</p>

<p align="center">
  <strong>A Debian 13 live and installable image with a Sway desktop.</strong><br>
  1.4 GB ISO. Black theme. Built, booted and installed in CI before release.
</p>

<p align="center">
  <a href="https://kaadzos.pages.dev">Website</a> &nbsp;·&nbsp;
  <a href="https://kaadzos.pages.dev/docs/">Manual</a> &nbsp;·&nbsp;
  <a href="https://github.com/KaadzOS/KaadzOS/releases/latest">Download</a> &nbsp;·&nbsp;
  <a href="https://iso.kaadzos.pages.dev">ISO mirror</a>
</p>


<p align="center">
  <a href="https://github.com/KaadzOS/KaadzOS/actions/workflows/build.yml"><img src="https://github.com/kaadzos/kaadzos/actions/workflows/build.yml/badge.svg" alt="Build ISO"></a>
</p>


<p align="center">
  <a href="https://github.com/KaadzOS">Organization</a> &nbsp;·&nbsp;
  <a href="https://github.com/KaadzOS/kaadzos-brand">Brand kit</a> &nbsp;·&nbsp;
  <a href="https://github.com/KaadzOS/kaadzos-archive-keyring">Archive keyring</a>
</p>

---

![KaadzOS live session, captured by CI](https://raw.githubusercontent.com/kaadipranav/kaadipranav/refs/heads/main/assets/f84bd038-16d9-4fa7-a4ac-e4fd3750237c.png)

---

## What it is

KaadzOS is a small Debian derivative: kernel, firmware, NetworkManager, Bluetooth, Sway, Waybar, foot, fuzzel, mako, and enough tooling to be a working desktop — a 1.47 GB hybrid ISO that boots on BIOS and UEFI and uses about 320 MiB of RAM at idle in QEMU. The 1.47 GB is small for a full desktop, but it is not small next to a Debian netinst or a bare Sway install: most of the size is the kernel, firmware, the Calamares installer and its runtime. Everything heavier (AI tooling, Android apps, Windows apps, dev toolchains) is installable afterwards from declarative "packs" instead of being baked into the image.

It is an operating system I actually boot, not a config-file collection: the repository contains the live-build configuration, the theme generator, the pack manager, a Calamares installer, and the CI harness that proves the image reaches a running compositor and installs to disk.

## The constraints shaped the design

Most of the interesting decisions here are forced by the environment, and that is the point:

- **No Hyprland.** It is not in Debian stable, and this image builds from the archive with `--apt-recommends false`. Sway is in trixie, so Sway is what the desktop is built around.
- **The pack manager is POSIX `sh`, not Python or Go.** The CLI only orchestrates `apt`, `dpkg`, `curl`, and `systemctl`; the base carries `python3` and `python3-toml` solely because Calamares and the install finaliser need them. A compiled binary or an interpreter for the pack manager would add payload to a 1 GB image to do work the shell already does.
- **Nothing is assumed about the build machine.** The ISO cannot be built or booted on the development machine, so the build, the package-resolution test, the boot test, and the install test all run in GitHub Actions against `debian:trixie`.
- **The theme has one source of truth.** `theme/palette` holds the colours; `theme/generate.sh` renders Sway, Waybar, foot, fuzzel, mako, swaylock, GTK3/4, Qt6ct, the wallpaper, the console palette, the Plymouth splash, and the Calamares branding from it. The boot-menu artwork and overrides are hand-authored from the same values. Changing a colour is a one-file edit. The OS uses a true-black AMOLED palette with a white default accent that the user can change to green, yellow, orange or blue in Settings, mirroring the website's black-and-white editorial design. The desktop now ships seven wallpapers: the default orbital artwork by Kaadz and six dark Unsplash photographs (`02-alley`, `03-leaves`, `04-fuji`, `05-lamp`, `06-train`, `07-city`). Credits are in `/usr/share/doc/kaadzos-desktop/wallpaper-credits.md`. The old plain `wallpaper.png` and `wallpaper.svg` remain for compatibility.
- **Third-party software is opt-in and signed.** The Android pack adds Waydroid's repository and key; the Cloudflare pack fetches an architecture-matched static binary. Neither is in the base image.

## How the image is verified

The build job produces `KaadzOS-trixie-amd64.iso` plus a SHA-256 file. A separate matrix job then boots that exact ISO twice, once under Syslinux/BIOS and once under GRUB/OVMF UEFI, using QEMU with KVM when available and TCG otherwise.

The boot test does not stop at "the kernel printed something":

1. It drives the Debian live boot menu over the QEMU monitor and waits for `KAADZOS_SWAY_READY` on the serial console, which is emitted only after a successful `swaymsg` IPC query.
2. It waits for the guest's diagnostics block to finish, then dumps the framebuffer.
3. **It fails the run if `swaynag` is running.** A red warning bar means the Sway config emitted an error or a shadowed binding, so an image that merely boots is not accepted.

Both firmware screenshots and serial logs are committed to the `ci-artifacts/bios` and `ci-artifacts/uefi` branches on every run, which is why the image at the top of this file is always current.

A second job, `pack-test`, resolves every pack inside a trixie container — apt names, third-party repository fields, hook syntax — and exercises the pack manager's dry-run, dependency gating, idempotency, and error paths without building an ISO. A broken pack fails in about a minute instead of at the end of a six-minute image build.

Both container jobs run `ci/test-helpers.sh`: `dash -n` and `shellcheck` over every shipped helper, then the functional suites for search, Thunar file actions, control-centre absence paths, settings persistence, fake apt (including the passwordless-sudo fallback) and the OpenCode dry-run/secret scan. The guest also emits `KAADZOS_LAUNCHER_OK`, which the boot and install gates require; it proves the helper binaries, desktop entries, Sway launcher bindings and default MIME applications are all present live and after installation.

## Tested hardware

Every check in this repository runs in a virtual machine. The project has no compatibility list, and no physical machine has been tested yet. Do not read "tested" anywhere in this README as "tested on real hardware".

| Environment | Firmware | What runs there |
|---|---|---|
| QEMU with KVM (TCG fallback) | Syslinux BIOS | live boot, unattended install, first boot, every push |
| QEMU with KVM (TCG fallback) | GRUB under OVMF UEFI | live boot, unattended install, first boot, every push |
| VirtualBox with VMSVGA, 3D off, 2 CPUs, 4 GB RAM | BIOS or UEFI | documented baseline, not run in CI |
| VMware and Parallels guests | either | detected by DMI string, software renderer forced |

Physical machines are untested. If you boot the ISO on one, please open an issue with the make and model, the firmware mode, the graphics adapter and the result. That report is how this table gets its first real rows.

Known issue: on some machines the kernel floods the console with `PCIe Bus Error` messages and the boot loops. Both live boot menus have a **Live system (safe boot)** entry for this. Pick it instead of the default entry; it adds `pcie_aspm=off pci=noaer`. After installing, add both flags to `GRUB_CMDLINE_LINUX_DEFAULT` and run `update-grub`.

## The pack system

Packs are plain `key=value` files in `packs/`, staged into the image at build time and read at runtime by `/usr/local/bin/kaadzos`.

| Pack | What it installs | Size |
|---|---|---|
| `admin` | Synaptic, `pkexec`, `gvfs-backends` and the polkit agent | ~45 MB |
| `ai` | Ollama, whisper.cpp, Piper voice helpers | ~5 GB |
| `android` | Waydroid (signed third-party repo) | ~3 GB |
| `cloudflare` | `cloudflared` static binary | ~60 MB |
| `creative` | Image, vector and 3D studio (GIMP, Inkscape, Krita, Blender) | ~3 GB |
| `dev` | Git, compilers, editors, Node, Python | ~900 MB |
| `fonts` | Noto core, emoji and monospace families | ~55 MB |
| `gaming` | Wine, winetricks, GameMode, MangoHud | ~2 GB |
| `hardware` | Firmware, disks, partitioning, SMART and sensors | ~300 MB |
| `input` | fcitx5 with GTK/Qt and Chinese frontends | ~20 MB |
| `network` | VPN plugins, WireGuard and the NetworkManager tray applet | ~40 MB |
| `opencode` | Pinned upstream OpenCode coding agent (opt-in) | ~250 MB |
| `printing` | CUPS, printer drivers, scanning and mDNS discovery | ~250 MB |
| `privacy` | Tor, Unbound, MAC randomisation | ~150 MB |
| `security` | `ufw` and `gufw` firewall configuration | ~10 MB |
| `windows` | Wine and Bottles (i386 multiarch) | ~4 GB |

```sh
kaadzos list              # show packs and whether they are installed
kaadzos add dev           # install, idempotent
kaadzos remove dev
kaadzos --dry-run add ai  # print every command without running it
```

`$mod+a` opens the same list as a fuzzel menu. State lives in `/var/lib/kaadzos/installed`, so `add` and `remove` are safe to repeat.

**Base versus packs.** The base ISO carries the session, theming, installer, portals, Bluetooth stack, Thunar and its safe actions, settings/search/package helpers, default lean applications, zram and the CLI. Hardware-dependent and heavy pieces are optional: printing/scanning, firmware/disk/SMART tools, VPN plugins and firewall configuration, fonts, input methods, Synaptic, local AI, Android, Windows compatibility, creative/gaming/dev stacks, and OpenCode. Bluetooth, backlight, night light, battery and Wi-Fi are hardware-dependent even in the base: the helpers probe commands and services and hide or explain an item when the machine lacks the device. Wi-Fi and display arrangement are graphical in the base, not terminal-only. The empty desktop is no longer empty: a bottom dock carries terminal, files, browser, Settings and the Control Centre, with the date and time on its right (a left click on the clock opens the app menu). The dock is a second Waybar instance with its own config and stylesheet, so it needs no extra package, reserves its strip with Waybar's exclusive zone (no overlap with the top bar, no window covered) and takes the accent colour on hover. The top bar's first item is an **Apps** button that opens the same menu, and it carries no clock of its own: the dock clock is the only time in the bar. A centered analog clock sits on the desktop itself: thin white hour marks, three thin accent hands, a small accent center dot and a lowercase date line (`sun 27 dec`), with no numbers. It is part of the same GTK 3 + gtk-layer-shell client as the shortcut icons, draws on the bottom layer, and sets an empty cairo input region, so it never eats a click. Three shortcut icons for Terminal, Files and Browser sit on the left of the empty desktop. The client reserves no space; only the icon tiles take pointer input, so the wallpaper click still opens the app menu and an icon click starts the app without opening the menu. The tiles take the accent colour on hover.

A small black rounded popup at the bottom center shows volume and brightness while they change. A thin accent bar fills to the level; the popup fades in, holds for two seconds and fades out. `kaadzos-control` calls `kaadzos-osd` after every key, slider and Waybar scroll, and the popup daemon re-reads the accent on each show. It also sets an empty input region, so it cannot take a click.

## Bluetooth

BlueZ and Blueman are part of the base image. `bluetooth.service` is enabled at build time, and Debian's unit carries `ConditionPathIsDirectory=/sys/class/bluetooth`: a machine with no adapter skips the service instead of failing it, and udev pulls `bluetooth.target` in when an adapter appears. The install and boot tests assert that the unit is enabled and not failed with no adapter present.

Waybar's Bluetooth module is part of the generated bar. It is muted when Bluetooth is off or unavailable, white when powered on or connected, shows the connected device name (and battery percentage when BlueZ exposes it), and underlines itself while the adapter is discovering. Left-click opens Blueman; right-click toggles adapter power; `Super+X` opens Blueman from the keyboard. The shared helper is `kaadzos-bluetooth [manager|toggle|on|off|status]`.

mako already provides `notification-daemon`, so Blueman does not pull a second notification daemon into the image. `dconf-gsettings-backend` and `libglib2.0-bin` are explicit because the image builds with `--apt-recommends false`.

## Network

`kaadzos-network` is the graphical network front end: one POSIX-sh + zenity helper over `nmcli`. It lists nearby Wi-Fi networks with signal and security, marks the connected one, collapses duplicate BSSIDs to the strongest AP, prompts for WPA passwords, supports hidden networks, and refuses empty, leading-dash and control-character SSIDs. Ethernet needs no interaction because NetworkManager connects it automatically. The helper bounds every `nmcli` probe with `timeout`, so a missing or wedged NetworkManager cannot freeze the desktop or the installer.

The same helper is wired to the Waybar network module (left-click opens it, right-click shows status), `$mod+n`, the **Wi-Fi & Network** desktop entry, the control centre network row, Settings → Network and search. `nm-connection-editor` is in the base image for static addresses, VPNs, hidden/enterprise networks and other advanced connections, and `wdisplays` is the base Sway-compatible output-management GUI behind Settings → Display. The optional `network` pack adds the full `nm-applet` tray applet and VPN plugins; the applet starts on the next login when installed, while the base picker works without it.

`kaadzos-install` opens the same network list before Calamares starts, with an **Install offline** button instead of Cancel. The install never needs a network: the image installs without one, and the picker is skipped when Ethernet or Wi-Fi is already connected or when no Wi-Fi adapter exists. Calamares has no native Wi-Fi page, so this preflight is the graphical equivalent. The target chroot purges the live packages with `dpkg` and bounded offline apt options, so an offline install cannot wait on an unreachable mirror. Each cleanup and finalize step prints a `KAADZOS_INSTALL_STEP` begin/end marker with its elapsed seconds to the serial console, and the CI install driver runs Calamares with verbose logging and relays that log live, so an install that stalls shows the step it is in.

The live and installed session gates require `KAADZOS_NETWORK_OK` and fail on `KAADZOS_NETWORK_MISSING`; `ci/test-network.sh` exercises secure/open/hidden/cancelled connections, duplicate SSIDs, the no-adapter path, the installer connect/offline/connected/no-Wi-Fi paths, status, toggle and the advanced editor with fake `nmcli` and `zenity`.

## Control centre

`kaadzos-control` is a GTK 3 application window behind the Waybar gear, `$mod+Shift+s` and the **Control Centre** desktop entry. A title bar with the window title and a close button sits above a left sidebar of pages and grouped rows on the right, with real switches and sliders that show their current state. It is written in Python 3 with PyGObject and plain GTK 3, both of which the image already ships (`python3-gi` and `gir1.2-gtk-3.0`), so no new package or toolkit is added. The window is pure black with Inter Tight and white text, and it takes the accent colour from `~/.config/kaadzos/theme.conf` for the selected sidebar row, the switches and the sliders. Sway floats it at a fixed size in the centre.

The pages are Wi-Fi & network (one click to the `kaadzos-network` list and its password prompt), network status and the advanced editor, Sound (a volume slider, mute and the Pavucontrol mixer), Display (a brightness slider and the night light switch), Bluetooth (Blueman and the adapter switch), Power (battery panel, a radio list of the three power profiles and the session actions), printers and hardware, and the session page (lock, log out, restart, shut down). Reboot and shut down ask for confirmation.

Behind the window, `kaadzos-control` is still one POSIX-sh helper, so a binding, a script or a terminal calls the same path: `kaadzos-control volume-set 35`, `brightness-set 45`, `power-profile-set performance`, `state` for the values the window draws. Every optional command is probed before use: a missing tool disables one row with a notification instead of breaking the window. Reboot and power off ask for confirmation in a GTK dialog; the window passes `--force` only after its own dialog, so a script still gets exactly one question. Night light starts `wlsunset`; when the compositor does not offer gamma control the helper reports it and leaves the rest of the session untouched.

The generated Waybar now also carries `backlight`, `power-profiles-daemon` and `idle_inhibitor` modules. Battery left-click opens the power section, and the network module opens `kaadzos-network` on left-click and network status on right-click. `upower`, `power-profiles-daemon`, `wlsunset` and `zenity` (still used by the welcome window, packages and the Wi-Fi picker) are base packages; the control centre itself adds no daemon, and its window needs only the GTK 3 packages that are already there.

## Settings

`kaadzos-settings` is the themed settings window behind `$mod+comma` and the **Settings** desktop entry. It is the same GTK 3 application as the Control Centre in its settings mode: a sidebar of thirteen pages, grouped rows, GTK switches and sliders, a real wallpaper grid, a **Choose file** fallback and the five accent swatches. The sections are Appearance (seven wallpapers, wallpaper file, accent colour, night light, dark/light style, interface font and icon theme), Input (keyboard layout and touchpad tap), Display, Network, Printers, Hardware, Bluetooth, Sound, Power, Packages, OpenCode, Defaults and About. Appearance shows all seven thumbnails in a four-column grid; one click applies the wallpaper immediately and persists it. The same page opens from the **Wallpaper** desktop entry and `$mod+Shift+w`. The About page uses the K mark when the asset is installed. It adds no daemon and no toolkit of its own.

Wallpaper, keyboard and touchpad changes are applied immediately with `swaymsg` and persisted as overrides in `~/.config/sway/config.d/`; the generated Sway config ends with `include ~/.config/sway/config.d/*.conf`, so the theme generator can keep owning the base file. Preferences live in `~/.config/kaadzos/settings.conf`. Wallpaper paths go through `kaadzos-file-action`, which validates the path and writes the override atomically instead of interpolating a filename into a shell command.

Optional tools are probed per row: `nwg-displays`, then `wdisplays`, then `wlr-randr` for displays; `kaadzos-network`, then `nm-connection-editor`, then `nmcli` for network; Blueman for Bluetooth; `pavucontrol` for sound; and `gsettings`/`xdg-settings`/`xdg-mime` for the desktop defaults. A missing tool disables that section with a notification rather than breaking the application. The boot and install tests require `KAADZOS_SETTINGS_OK`, which now also checks that the base display GUI is present.

## Lock, borders and notifications

Sway keeps `swaylock` for the password field and the PAM path. Plain swaylock 1.8.2 in trixie cannot draw an analog clock or dim its own image, so `kaadzos-lock` adds only the background: it caches a dimmed copy of the current wallpaper in `~/.cache/kaadzos/lock-wallpaper.png`, passes it with `-i`, and falls back to the raw wallpaper or the black card when the cache is not ready. The lock still runs immediately; no image work can block it. The accent colours the password focus ring, the key-press highlight and the underline. The background is black and the field has no bright card.

Focused windows get a 2px accent border; unfocused and focused-inactive windows get the faint `#141414` edge. Mako notifications are black cards with rounded 12px corners, white text and a 2px accent border. Mako in trixie cannot colour only the left edge, so the accent is a full thin border rather than a left stripe. Foot keeps `alpha=0.9` so the dark wallpaper shows through without making text hard to read.

Plymouth stays black and uses the K mark with one thin white line beneath it; the boot splash cannot read a user's accent, so white is the accent default. Greetd/tuigreet keeps the same black field, a small `KAADZOS` wordmark and the white theme line. Neither path changes the bootloader, the partition table or the kernel.

## Files

Thunar keeps its native context menu and gains safe actions from `/etc/skel/.config/Thunar/uca.xml`: **Open Terminal Here**, **Copy Path**, **Set as Wallpaper**, **Open as Administrator**, **Install Local Package** and **Open Settings**. Each command calls `kaadzos-file-action` and passes the selected path as one argv; the helper refuses names containing control characters, `$` or backticks and names beginning with `-`, and it never evaluates a filename. Thunar quotes `%f` itself, so the `uca.xml` commands leave field codes unquoted.

Archive create/extract is provided by `thunar-archive-plugin` with `xarchiver`, the lean backend that ships its own plugin tap; `7zip`, `zip`, `tar`, `gzip` and `xz-utils` are already in the base. `wl-clipboard` backs Copy Path. `gvfs`, `gvfs-fuse`, `udisks2`, `thunar-volman` and `tumbler` add trash, removable media and thumbnails, and `lxpolkit` is the session polkit agent. **Open as Administrator** uses Thunar's polkit-backed `admin://` location and requires the `admin` pack's `gvfs-backends`; install that pack before relying on the action, and log out and back in if gvfs was already running so it discovers the new backend. **Install Local Package** warns that maintainer scripts run as root, asks for confirmation, and uses `pkexec` (or live passwordless `sudo`), so it also needs the admin pack on an installed system.

The boot and install tests require `KAADZOS_FILE_ACTIONS_OK` and `KAADZOS_POLKIT_AGENT_OK`; `ci/test-file-actions.sh` exercises spaces, quotes, Unicode, symlinks, newline/`$`/backtick/leading-dash rejection, every action and the `uca.xml` wiring, and `ci/test-packages.sh` covers the local `.deb` path.

## Search

`kaadzos-search` is one POSIX-sh helper behind `$mod+d`. It builds a single fuzzel list from desktop entries, recent files in `$XDG_DATA_HOME/recently-used.xbel`, the 200 newest files from a bounded `find` over `$HOME` (depth 6, 2 s timeout), a bounded text-content index, settings pages, `kaadzos list` packs and a small fixed command map, then dispatches the exact selected value: `gio launch` for applications, `xdg-open` for files, `kaadzos-settings <section>` for settings, `kaadzos add <pack>` in a foot terminal for packs, and fixed commands for lock, control centre, reload and install. `$mod+Shift+d` keeps the plain fuzzel launcher.

The content index lives in `~/.cache/kaadzos/search-content.tsv` and is built lazily with `ripgrep`: at most 2,000 text files, depth 6, 1 MiB per file, 40 words per file. When fuzzel returns raw input because nothing matched, the helper makes one bounded `rg -F` pass; if that also finds nothing it opens DuckDuckGo Lite in `w3m` inside foot. `KAADZOS_SEARCH_NO_INDEX=1` disables the index, `KAADZOS_SEARCH_WEB=0` disables the web fallback, and `KAADZOS_SEARCH_WEB_URL` overrides the DuckDuckGo Lite prefix.

Scanned homes skip `.ssh`, `.gnupg`, keyrings, browser profiles, trash, caches, `node_modules`, `.git`, `.env`, `*.pem`, `*.key` and `id_rsa*`; control-character and newline names stay out of the line-oriented list; leading-dash values and queries are refused; web queries are URL-encoded with the base `python3`; and a filename is never evaluated as shell. Recent files are listed before the home scan, so they win when the scan is capped. `ci/test-search.sh` covers spaces, Unicode, recent-file decoding, missing recent state, excluded directories, content indexing, raw-input web fallback, URL encoding, cancellation and the no-`eval` rule in both container jobs.

## Packages

`kaadzos-packages` is the base zenity front page behind `$mod+Shift+p`, the Waybar box and the **Packages** desktop entry; it is also reachable from Settings. It opens Synaptic when the `admin` pack is installed, offers to install that pack, refreshes the apt lists, lists the optional packs and explains the signed archive at https://iso.kaadzos.pages.dev/apt. The `admin` pack supplies `synaptic`, `pkexec` and `gvfs-backends` (the admin:// and network/camera backends); the base image already has `zenity`, `polkitd`, `lxpolkit` and `sudo`.

Privileged front-page actions validate the package name and pass it as one argv to `apt-get` through `pkexec` (or passwordless `sudo` in the live session). A locked dpkg and an unreachable archive get distinct messages, and remove asks for confirmation with a cancel default. `kaadzos-packages install-deb PATH` backs the Thunar **Install Local Package** action: it requires an absolute readable `.deb`, warns that maintainer scripts run as root and asks for confirmation before apt sees the file. `ci/test-packages.sh` stubs apt, pkexec, zenity and Synaptic to cover refresh, install/remove confirmation, local `.deb` install, lock, offline, invalid names, pack listing and archive information without installing anything.

## Upgrading from an older release

The base image, the installer, the boot loader and the kernel still need a fresh install: Ubuntu-style in-place base upgrades are not supported, because the installer copies the live squashfs to the target and the live-only package purge is tied to the image it came from. Back up your home directory before you install.

What does update without a reinstall: the signed APT archive at https://iso.kaadzos.pages.dev/apt. It carries the pack definitions, the automatic security-update policy and, since 0.5.4, the desktop itself as `kaadzos-desktop`. Debian security updates arrive the same way (see below).

An installed 0.5.3 system gets the 0.5.4 desktop from the archive, with no ISO and no bootloader step:

```sh
sudo apt update
sudo apt install kaadzos-desktop
# then log out and back in
```

`kaadzos-desktop` ships the same files the ISO ships, copied from the same `config/includes.chroot` tree: the generated Sway config, the Waybar bar and bottom dock, the per-user theme output, the seven wallpapers and the K mark, the fonts, the application menu, `kaadzos-accent`, the analog clock and desktop shortcuts, the volume/brightness popup, the lock wrapper, the boot-splash line, `kaadzos-welcome` and the desktop entries. It depends on the three icon packages (`python3-gi`, `gir1.2-gtk-3.0`, `gir1.2-gtklayershell-0.1`) and on the applications the desktop starts, so apt pulls in anything that is missing. It installs the defaults to `/etc/skel` for new accounts and refreshes an existing account's copies on an installed system, keeping the previous file as `<name>.kaadzos-old`; your overrides in `~/.config/sway/config.d/*.conf`, `~/.config/kaadzos/settings.conf` and `theme.conf` are left alone. It starts no process and restarts no unit, so the new desktop appears at the next login. In a live session it changes nothing.

What does not: the base image, the installer, the kernel and the boot loader. `kaadzos-desktop` never touches grub, the partitions or `/etc/kaadzos/installed`.

## Updates

Installed systems apply Debian security updates automatically. `unattended-upgrades` is part of the base image, the periodic apt jobs are armed in `/etc/apt/apt.conf.d/20auto-upgrades`, and the policy in `52kaadzos-unattended-upgrades` is security-only (the stock Debian policy also matches plain stable point releases) with automatic reboot off, and the installer ensures the `trixie-security` suite is in the installed system's APT sources. The apt-daily units carry `ConditionPathExists=/etc/kaadzos/installed`, so the live session never upgrades itself in RAM. The live and installed gates require `KAADZOS_UPDATES_OK`, and `ci/test-desktop.sh` validates the policy and the drop-ins.

Installed 0.5.0 and 0.5.1 systems can get the same automatic updates without a reinstall. From the signed archive, `sudo apt update && sudo apt install kaadzos-security-updates` pulls in `unattended-upgrades`, installs the security-only policy and the installed-only unit drop-ins, and adds the `trixie-security` suite when it is missing. The package is built by `ci/build-security-updates.sh` and tested by `ci/test-security-updates.sh` in `repo-test`.

## OpenCode

OpenCode is optional and never in the base image. `kaadzos add opencode` downloads a pinned v2.3.2 archive from upstream GitHub releases, checks its SHA-256 against the value committed in `packs/hooks/opencode.sh`, then installs the CLI under `/usr/local/bin/opencode` and a desktop entry that is absent until the pack is added. amd64 and arm64 are supported; any other architecture fails before the download. Updating is an explicit pack change, never a silent background upgrade, and no apt repo or signing key is added.

The desktop entry and the Settings **OpenCode** row (also in search) run `kaadzos-opencode [DIR]`. The first run for a directory asks through zenity, names the directory in full, and states that the agent can read and write there and run commands as the user, with no automatic sudo or credentials. Consent is recorded per directory in `~/.config/kaadzos/opencode-consent`; cancellation changes nothing. The helper validates the path, never evaluates it as shell, and opens the agent in a foot terminal in that directory. See [`docs/opencode.md`](docs/opencode.md) for the pinned digests, update policy and security boundaries; `ci/test-opencode.sh` runs in both container jobs.

## Portals and session integration

`xdg-desktop-portal`, `xdg-desktop-portal-gtk` and `xdg-desktop-portal-wlr` are base packages. `/etc/xdg/xdg-desktop-portal/portals.conf` sends the general desktop interfaces to the GTK backend and `ScreenCast`/`Screenshot` to the wlroots backend, which is the Wayland-native path for Sway. This is what makes file pickers and screen sharing work instead of failing with "org.freedesktop.portal.Desktop was not provided by any .service files".

The live and installed sessions run Sway under a private `dbus-run-session` bus. The generated Sway config therefore calls `dbus-update-activation-environment` for both that bus and the systemd user manager, passing `WAYLAND_DISPLAY`, `XDG_CURRENT_DESKTOP=sway`, `XDG_SESSION_TYPE`, `XDG_SESSION_DESKTOP` and `XDG_RUNTIME_DIR`. The boot and install tests activate `org.freedesktop.portal.Desktop` with a bounded `gdbus` Ping and require `KAADZOS_PORTAL_OK`.

## The installer

Phase 5 adds a Calamares installer. It does not debootstrap: it unpacks the live squashfs onto the target, then repairs the copy in place. The ordering is the hard part — `live-config` diverts `update-initramfs`, so the live-only packages have to be purged *before* the initramfs is generated, and live-only NOPASSWD sudo has to be removed before the installed system boots.

On the live desktop, launch it from the **Install** button in Waybar, with `$mod+i`, or by running `kaadzos-install` in a terminal. The wrapper first offers the graphical Wi-Fi picker, but the prompt is optional and an offline install is fully supported. Do not run the raw `calamares` binary: it refuses to run as a normal user, and `sudo calamares` bypasses the wrapper that supplies `-c /etc/calamares` and preserves the Wayland environment.

The installer chrome is generated from the same palette as the desktop: true-black fields, square controls, hairline borders, Inter Tight labels, muted sidebar steps with a white current step and a white primary action. Selection uses the white accent with black text on every page — partition rows, checked choices, the sidebar step and focused controls — while the build hook makes the self-painted partition bars a separated grey ramp, the partition labels white/light grey and the selected bar segment solid white. Forms, menus, tables and scrollbars have explicit AMOLED states, and the launcher uses the KaadzOS mark rather than Calamares' generic icon.

`install-test` runs the whole thing unattended in QEMU: it creates a sparse 12 GB disk, drives Calamares with synthetic Sway clicks and `wtype`, powers off, then boots the installed disk *without* the ISO and asserts the markers that matter — `KAADZOS_MODE installed`, `KAADZOS_FIRSTBOOT_DONE`, `KAADZOS_LIVE_SUDOERS_ABSENT`, `KAADZOS_CALAMARES_ABSENT` — plus the same `swaynag` gate as the live boot.

The installed login is greetd plus tuigreet. `kaadzos-install-finalize` pins VT 7, keeps the AMOLED white/grey theme, adds the `KaadzOS` greeting and uses the same `%a %d %b  %H:%M` clock format as Waybar. tuigreet draws in the Linux VT font, so Inter Tight cannot be used there; a proportional font would need a compositor greeter, and the image deliberately keeps the smaller TUI path. The install test requires `KAADZOS_GREETER_OK`.

The installer is verified end to end in CI on both BIOS and UEFI.

## The optional archive

Phase 8 adds a signed APT repository on Cloudflare R2, published by CI for
`v*` tags (a manual `workflow_dispatch` of `build.yml` on `main` can refresh
it between releases). It carries `kaadzos-pack-defs`, the canonical pack
definitions and their hooks, so an installed system can receive new packs with
`apt upgrade` instead of a new ISO; since v0.5.2 it also carries
`kaadzos-security-updates`, which arms automatic Debian security updates on
existing 0.5.0 and 0.5.1 installs; and since v0.5.4 it carries
`kaadzos-desktop`, the desktop and theme files, so an installed system gets
the desktop work with plain apt. The archive is live at
https://iso.kaadzos.pages.dev/apt.
The base image does not need it: publishing is credential-gated, and the ISO
only enables the archive when the R2 credentials and signing key exist at build
time.

The repository is built and consumed by `repo-test` in every ISO matrix run
with an ephemeral key, so the signing path is tested even without Cloudflare.
The setup checklist and the user-facing source stanza are in
[`docs/apt-repository.md`](docs/apt-repository.md).

## What actually broke

The boot test was written because the first themed image passed every check and still looked wrong. Two Sway bindings both claimed `$mod+Shift+l` — `lock` was shadowed by `move right` — so `swaynag` painted a red error bar across an otherwise finished desktop, and nothing in the build output mentioned it.

Two changes came out of that: the lock binding moved to `$mod+Shift+x`, and the boot test gained the `swaynag` gate. A theme regression now fails CI with the framebuffer attached, instead of shipping.

## Base image contents

The base image is deliberately small. It contains the kernel and firmware, NetworkManager with the graphical `kaadzos-network` picker, `nm-connection-editor`, BlueZ and Blueman, the control centre (upower, power-profiles-daemon, wlsunset and zenity), the settings helper with the `wdisplays` output GUI, the Thunar context actions with archive/clipboard support and gvfs/udisks/thumbnail integration, the desktop portals (xdg-desktop-portal with GTK and WLR backends), Sway and its companion tools, Waybar, foot, fuzzel, ripgrep, w3m, mako, the Calamares installer and its runtime dependencies, greetd/tuigreet, the lean default applications (GNOME Web, Thunar, Mousepad, imv, zathura), Plymouth, zram, unattended security updates, and an explicit core command-line baseline (`bash`, `dash`, `zsh`, `coreutils`, `util-linux`, `findutils`, `grep`, `gawk`, `tar`, `gzip`, `xz-utils`, `zstd`, `e2fsprogs`, `fdisk`, `file`, `less`, `man-db`, `manpages`, `rsync`, `tree`, `pciutils`, `usbutils`, `procps`, `lsof`, `7zip`, `unzip`, `zip`, and others). Heavier features (AI, Android, Windows, dev toolchains, printing, scanners, VPNs, hardware tools, fonts, input methods, firewall configuration, GUI package management, and OpenCode) are optional packs installed with `kaadzos add`. The dock and clock are part of the base image, not a pack.

## Build it yourself

Requires Docker (or any Debian trixie host with `live-build`) and ~10 GB of disk.

```sh
./auto/config
mkdir -p config/includes.chroot/usr/share/kaadzos
cp -r packs config/includes.chroot/usr/share/kaadzos/packs
sudo lb build
sha256sum *.iso
```

Boot the result in QEMU, exactly as CI does:

```sh
sudo apt install qemu-system-x86 ovmf socat netpbm
bash ci/test-boot.sh bios KaadzOS-trixie-amd64.iso boot-results
bash ci/test-boot.sh uefi KaadzOS-trixie-amd64.iso boot-results
```

The latest ISO and its SHA-256 are published on the [Releases](https://github.com/kaadzos/kaadzos/releases/latest) page by CI, and every run also keeps the ISO, both boot screenshots and both install logs as [Actions](https://github.com/kaadzos/kaadzos/actions/workflows/build.yml) artifacts.

Pushing a `v*` tag reruns the whole matrix for that commit and only then publishes the ISO, so a release cannot contain an image that was not booted and installed. The website is a small React/Vite build in `site/` (published from `site/dist/`) on Cloudflare Pages, and the ISO mirror host is a Pages branch alias that streams the private R2 bucket.

## Layout

```
auto/config                  live-build invocation (trixie, amd64, hybrid ISO, zstd squashfs)
config/package-lists/        base package set, no recommends
config/includes.chroot/      everything that lands in the image
  usr/local/bin/kaadzos      pack manager (POSIX sh)
  usr/local/bin/kaadzos-*    installer driver, network, cleanup, finalize, session readiness
  etc/calamares/             installer profile, modules, palette-generated branding
  etc/skel/.config/          Sway, Waybar, foot, fuzzel, mako, swaylock, Qt
  usr/share/fonts/truetype/kaadzos/
                             bundled Inter Tight (OFL)
config/hooks/live/           build-time hooks (permissions, CI profile, Calamares palette)
packs/                       declarative pack definitions and their hooks
theme/                       AMOLED palette + generators for every themed surface and artwork
site/                        black-and-white editorial site (React/Vite, builds to site/dist)
  docs/                      hand-authored documentation page (/docs/)
iso-site/                    advanced-mode Pages Worker for iso.kaadzos.pages.dev
ci/test-boot.sh              QEMU boot validation (BIOS + UEFI)
ci/test-install.sh           unattended install + installed-disk boot validation
ci/test-packs.sh             pack resolution and CLI behaviour tests
ci/test-helpers.sh           syntax, shellcheck and functional helper suites
ci/build-apt-repo.sh         signed APT repository builder (Phase 8)
ci/test-apt-repo.sh          apt consumes a throwaway signed repository
```

## Status

| Phase | State |
|---|---|
| 1 — base ISO | done |
| 2 — automated BIOS/UEFI boot testing | done |
| 3 — session and theming | done |
| 4 — pack manager and on-demand packs | done |
| 5 — installer (Calamares, install to disk) | done |
| 6 — boot polish and identity | done |
| 7 — releases and hosting | done |
| 8 — optional APT repository | done |
| 9 — installer hotfix release | done |
| 10 - AMOLED visual release | done |
| 11 - daily driver (v0.4.0) | done |
| 12 — search v2 and editorial installer (v0.5.0) | done |
| 13 — graphical network and display (v0.5.1) | done |
| 14 — automatic security updates (v0.5.2) | done |
| 15 — installer partition clarity (v0.5.3) | done |
| 16 — desktop (v0.5.4) | prepared · tag pending |

The next release, v0.5.4, is prepared on `main` and awaits its `v0.5.4` tag. It is the desktop release: the wallpaper, boot art and installer art are one plain true-black field; `kaadzos-accent` adds a per-user highlight colour (white, green, yellow, orange or blue); a left click on the empty workspace opens the fuzzel application menu; the top bar gains an **Apps** button; a bottom dock (a second Waybar instance) carries terminal, files, browser, Settings and the Control Centre, with the date and time on its right; Terminal, Files and Browser icons sit on the left of the empty desktop (a small GTK layer-shell client on the bottom layer, so a window covers them); and an installed system shows one welcome window per user. The 0.5.3 ISO predates all of this and the installer partition screen of v0.5.3 is kept. Pushing the tag runs the full matrix, publishes the ISO, `kaadzos-pack-defs` 0.5.4, `kaadzos-security-updates` 0.5.4 and `kaadzos-desktop` 0.5.4, and gives the site release plate its date and SHA-256. `kaadzos-desktop` is the desktop update channel: an installed 0.5.3 system gets this release's desktop with `sudo apt install kaadzos-desktop` and one logout, with no ISO and no bootloader step.

The next release, v0.5.5, is prepared on `main` and awaits its `v0.5.5` tag. It fixes two things from the v0.5.4 desktop: the top bar no longer shows a clock (the bottom dock keeps the only clock, on its right), and Settings and the Control Centre are real GTK 3 application windows instead of zenity dialog chains. `VERSION_ID` in `os-release` is 0.5.5, so a manual `Build ISO` workflow run on `main` publishes `kaadzos-desktop` 0.5.5 to the signed archive; an installed 0.5.4 system then runs `sudo apt update && sudo apt install kaadzos-desktop` and logs out and back in.

The latest published release, [v0.5.3](https://github.com/kaadzos/kaadzos/releases/tag/v0.5.3), is the installer clarity release (24 Dec 2026). It fixes the Calamares partition page so the chosen install option, the selected partition row, the current sidebar step and the selected partition bar segment stand out in white on black, with readable white/light-grey labels, separated grey bar fills and clear hover and focus states. It also publishes `kaadzos-security-updates` in the signed APT archive and replaces the landing page scrollbar with a waypoint rail on wide screens; the documentation page gained the same rail in a follow-up commit on `main`. The 0.5.2 ISO predates the partition styling fix. The release ships `KaadzOS-trixie-amd64.iso` (1,474,953,216 bytes, SHA-256 `0515c0ebafc364479015a13a7878c22214c18e4142aaf4907afa77538ccee50a`), its checksum, a signed checksum and the archive keyring as GitHub release assets, and mirrors them to Cloudflare R2 under `releases/v0.5.3/`. Tag run [51524718448](https://github.com/KaadzOS/KaadzOS/actions/runs/51524718448) passed 9/9 jobs. The signed APT archive at https://iso.kaadzos.pages.dev/apt carries `kaadzos-pack-defs` 0.5.3 and `kaadzos-security-updates` 0.5.3.

The previous release, [v0.5.2](https://github.com/kaadzos/kaadzos/releases/tag/v0.5.2), is the automatic security updates release. Installed systems now apply Debian security updates on their own through `unattended-upgrades`: the package joins the base image, the policy keeps only Debian security origins and disables automatic reboot, and the systemd units run only on an installed system. The 0.5.2 installer adds the `trixie-security` suite; the 0.5.1 ISO predates this and does not arm automatic updates, but the archive's `kaadzos-security-updates` package brings the same setup to existing 0.5.0 and 0.5.1 installs. v0.5.2 also adds PCIe/AER safe-boot entries to both live menus and bumps the image version strings to 0.5.2. Earlier releases remain available. Releases are cut by pushing a `v*` tag; see [`docs/hosting.md`](docs/hosting.md) for the tag flow and the Cloudflare setup, and [`docs/apt-repository.md`](docs/apt-repository.md) for the optional signed package archive.

## Community

- [Contributing](https://github.com/KaadzOS/.github/blob/main/CONTRIBUTING.md) · [Code of conduct](https://github.com/KaadzOS/.github/blob/main/CODE_OF_CONDUCT.md) · [Support](https://github.com/KaadzOS/.github/blob/main/SUPPORT.md) · [Security policy](https://github.com/KaadzOS/.github/blob/main/SECURITY.md)
- Bug reports and feature requests use the shared [issue forms](https://github.com/KaadzOS/.github/tree/main/.github/ISSUE_TEMPLATE); pull requests use the [review checklist](https://github.com/KaadzOS/.github/blob/main/PULL_REQUEST_TEMPLATE.md).
- Stable addresses: [website](https://github.com/KaadzOS/kaadzos-website) · [manual](https://github.com/KaadzOS/kaadzos-docs) · [pack definitions](https://github.com/KaadzOS/kaadzos-pack-defs) · [packages](https://github.com/KaadzOS/kaadzos-packages) · [awesome list](https://github.com/KaadzOS/kaadzos-awesome).

## Licence

Debian components retain their own licences. The build configuration, theme generator, pack manager, installer glue, CI harness and documentation in this repository are MIT; the full text is in [`LICENSE`](LICENSE). The [brand kit](https://github.com/KaadzOS/kaadzos-brand) and [archive keyring](https://github.com/KaadzOS/kaadzos-archive-keyring) repositories carry their own copies. Inter Tight is bundled under the SIL Open Font License; the vendored React Bits accents in `site/src/components/` are MIT + Commons Clause (full notice in `site/src/components/LICENSE.md`); OpenCode is upstream MIT-licensed software fetched only by the opt-in pack. No non-free runtime dependency is added to the ISO.
