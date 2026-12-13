# Security policy

## Supported versions

The latest release only. Fixes ship in a new release; older images are not
patched. Check the version on a running system with:

    cat /etc/os-release

## Reporting a vulnerability

Use GitHub's private vulnerability reporting on the repository:
**Security → Report a vulnerability**. Do not open a public issue.

Include what you did, what happened and what you expected, plus the output of
`kaadzos-report` when the problem is in the desktop layer. Redact secrets.

There is no bug bounty. The target is an initial reply within seven days.

## How fixes reach a system

- **Debian packages.** The security archive patches them.
  `unattended-upgrades` is part of the base image, and
  `/etc/apt/apt.conf.d/52kaadzos-unattended-upgrades` limits it to
  `label=Debian-Security`. Automatic reboot is off, so a kernel update waits for
  you. The live session never upgrades itself in RAM.
- **Pack definitions.** The signed archive at
  https://iso.kaadzos.pages.dev/apt carries `kaadzos-pack-defs`; verify it with
  the keyring shipped in the image.
- **The KaadzOS layer itself** — helpers, theme, installer glue — is files
  copied into the image, not a package. It changes only when you install a new
  release.

## What this project does not do

- It does not run its own CVE triage or kernel. It inherits Debian's.
- It does not sign the live image. The installed system boots with Secure Boot
  on through Debian's signed shim and GRUB; the live USB needs Secure Boot
  disabled.
- It does not sandbox optional software. Packs install upstream packages, and
  `kaadzos add opencode` installs an agent that can read and write the directory
  you approve. The base image has no telemetry and no network service of its
  own.
- It does not hide the live session's passwordless sudo. That rule is
  intentional so packs install without a prompt, and the installer removes it
  from the target system.

## Scope notes

Reports about third-party packages belong upstream unless the packaging here is
at fault. Reports about the pack hooks, the helpers, the installer glue, the CI
workflows or the hosted site are in scope.
