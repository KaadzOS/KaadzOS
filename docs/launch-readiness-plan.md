# Launch readiness plan

Status at the time of writing: `main` is at `b9954ae` and green
([48939073661](https://github.com/KaadzOS/KaadzOS/actions/runs/48939073661)).
The published release is `v0.5.1` (`46eb34a`, 5 Dec 2026), so `main` is
**10 commits ahead of the newest ISO**. Every item below exists because a
reader of the launch thread can check it in under a minute.

The order matters. Phase A makes the release match the documentation. Phase B
answers the three questions that decide the thread. Phase C is the launch
itself. Phase D is a list of decisions to record, not code to write now.

## Done so far

- **A1** — `VERSION`, `ci/set-version.sh`, `ci/test-version.sh`; the gate runs in
  `build` and `pack-test`.
- **A2** — `site/release.json` plus a Vite plugin; both pages render the version,
  date, checksum, job count and size from it, and the build fails on an unknown
  token. The tag-job step that writes the file is still open.
- **A4** — README now has "Why this exists" and a "Known limits" table.
- **B2 (partial)** — `docs/hardware.md` exists with the virtual-machine rows and
  a request for physical reports; the issue template is still open.
- **A3 (prepared)** — `VERSION` and every image copy say `0.5.2`,
  `docs/release-notes/v0.5.2.md` is written with a **Known limitations** section,
  and the README names the next release. `site/release.json` still reports
  `0.5.1`, because the new date and checksum only exist after the tag run; the
  gate prints a notice until then. Tag push still needs approval.
- **B5** — `SECURITY.md`.

Open from Phase A: the `v0.5.2` tag push, then `site/release.json` and the site
release-history row from the tag run.

Conventions used here:

- **Gate** — a check that fails CI, so the claim cannot rot again.
- **Done when** — the observable result, not the effort.

---

## Phase A — Release hygiene (blocker; about one day)

### A1. One version source, checked by CI

**Problem.** The version string is written by hand in at least eight places:
`/usr/local/bin/kaadzos`, `os-release`, `/etc/issue`, `/etc/motd`,
`kaadzos-welcome-terminal`, `README.md`, `site/index.html`,
`site/docs/index.html`. Nothing compares them. A release cut today would leave
the site and the ISO disagreeing.

**Work.**

1. Add a repo-root `VERSION` file (`0.5.2`).
2. Make the image files read it. `kaadzos`, `os-release`, `issue`, `motd` and
   `kaadzos-welcome-terminal` are all created or staged during the build, so a
   build hook can render them from `VERSION` instead of hardcoding. Keep the
   committed copies as the current values.
3. Add `ci/test-version.sh`:
   - every image copy of the version equals `VERSION`;
   - `docs/release-notes/v$(cat VERSION).md` exists;
   - README, `site/index.html` and `site/docs/index.html` mention the same
     version;
   - no file mentions a version that is neither `VERSION` nor a historical
     release.
4. Call it from `build` and `pack-test`, like `ci/test-base-list.sh`.

**Gate.** `ci/test-version.sh` in both container jobs.
**Done when.** Bumping `VERSION` alone, without touching anything else, fails CI
with the exact list of files that still say the old number.

### A2. Release facts on the site come from one file

**Problem.** `site/index.html` hardcodes version, publish date, size, checksum,
job count and "Last verified". `site/docs/index.html` hardcodes the version and
"Updated" date twice more. These are correct today and will be wrong at the next
tag.

**Work.**

1. Add `site/release.json`: `tag`, `date`, `size_bytes`, `sha256`, `jobs_passed`,
   `jobs_total`, `verified_date`, `release_url`.
2. Add `site/scripts/apply-release.mjs` that reads it and rewrites the marked
   spans (`<!-- release:version -->…<!-- /release:version -->`), then run it
   before `vite build`.
3. Add the tag job step that writes `release.json` from the run itself
   (`gh release view --json`, asset size, `sha256sum`) before deploying the
   site. That makes the page a report, not a copy.
4. Extend `ci/test-desktop.sh` (or a new `ci/test-site.sh`) to fail when the
   rendered HTML still contains an older tag than the one in `release.json`.

**Gate.** Site build fails on a stale fact.
**Done when.** A tag run publishes a site that names that tag, date and
checksum, with no hand edit.

### A3. Cut v0.5.2 from current `main`

**Why.** `v0.5.1` ships none of `7a8b054` (automatic security updates),
`9472466` (installed system keeps the security suite), `b40a451` (graphical
control centre) or `b9954ae` (installer step timing). README on `main` already
documents the security updates, so the shipped ISO contradicts the repository.
That is the single most checkable and most damaging mismatch.

**Work.**

1. Bump `VERSION` to `0.5.2`, run A1/A2.
2. Write `docs/release-notes/v0.5.2.md` with a **Known limitations** section
   (the 0.5.x notes dropped it; 0.1/0.2 had it). Copy from the limitations in
   this document once B3 is done.
3. Tag and let the matrix run. Do not move the tag.

**Gate.** The tag matrix: `pack-test`, `repo-test`, `build`, two boots, two
installs, `apt-repo`, `release`.
**Done when.** The release page, the site plate and `uname`-level version
strings all say `0.5.2`, and the ISO contains
`/etc/apt/apt.conf.d/52kaadzos-unattended-upgrades`.

### A4. README front matter: why, and what it does not do

**Problem.** The first 400 words decide the thread. Today they describe the
build. The two objections — "why not Debian" and "what breaks" — are answered at
line 206 and in the release notes.

**Work.** Restructure the top of `README.md` only:

1. One sentence: what it is and who it is for.
2. One short "Why this exists" block: reproducible image, CI that boots and
   installs, packs instead of a fat ISO. Then the honest counter-line: it is a
   Debian derivative, not a new distribution, and it inherits Debian's archive
   and security team.
3. A "Known limits" table, above the fold:

| Limit | Today |
|---|---|
| Upgrade | fresh install per release; `/home` survives only if it is its own partition |
| Hardware | verified in QEMU (BIOS/UEFI) and VirtualBox/VMware/Parallels; physical-machine reports tracked in `docs/hardware.md` |
| Secure Boot | installed system yes; live image needs it disabled |
| Live session | passwordless sudo by design; installer removes it |
| Architecture | amd64 only |
| Hibernation | not configured; suspend works through logind |
| Accessibility | no screen reader in the base; see docs |

**Done when.** A reader who stops after the first screen knows the scope, the
limits and where the evidence is.

---

## Phase B — Credibility (the three questions; two to three days)

### B1. `kaadzos-report` — a hardware report a stranger can trust

**Why.** Every proof today is QEMU plus synthetic clicks. "Does it run on my
laptop" has no answer, so the thread supplies its own.

**Work.**

1. Add `config/includes.chroot/usr/local/bin/kaadzos-report`, POSIX sh like the
   other helpers. It prints Markdown, not a wall of `dmesg`:
   - DMI: vendor, product, BIOS version and date;
   - CPU model and core count, RAM total;
   - GPU and the DRM driver in use;
   - Wi-Fi and Bluetooth chip IDs, and whether firmware loaded;
   - kernel, Debian package version, `os-release`;
   - session markers from `kaadzos-session-ready` (Sway, portal, network,
     Bluetooth, settings, launcher, file actions, greeter, updates);
   - last suspend/resume result from the journal, when present;
   - the pack list.
   Redact the serial number, MAC addresses and hostname by default;
   `--full` keeps them.
2. Bound every probe with `timeout`, as the other helpers do.
3. `ci/test-report.sh`: fake `dmidecode`/`lsusb`/`lspci`/`journalctl` on `PATH`,
   assert the Markdown shape, the redaction and the `--full` path.

**Gate.** `kaadzos help` lists it; `ci/test-report.sh` runs in both container
jobs; the helper passes `dash -n` and `shellcheck` in `ci/test-helpers.sh`.
**Done when.** `kaadzos-report` run on a real machine produces a block that can
be pasted into an issue unchanged.

### B2. Hardware table and report template

**Work.**

1. `docs/hardware.md`: one row per machine — model, CPU/GPU, firmware, Wi-Fi,
   what works, what does not, kernel, release, link to the report. Start with
   the two machines from B3 and the VirtualBox baseline.
2. `.github/ISSUE_TEMPLATE/hardware-report.yml`: asks for the `kaadzos-report`
   block, what broke, and whether it was live or installed.
3. Link the table from README "Known limits" and the docs requirements chapter.

**Done when.** The table has at least two real rows and the template is the only
way a hardware issue gets opened.

### B3. One real install, recorded

**Work.** Install the `0.5.2` ISO on physical hardware. Record: boot, Wi-Fi join,
Bluetooth device, suspend and resume, battery, external display, audio, printer
through the pack, and one pack install. Note every failure and whether it
blocked the install. Add the rows to `docs/hardware.md` and the limitations
section.

**Done when.** There is a dated paragraph and a report block for a machine that
is not QEMU. This is the single most valuable item in the plan and cannot be
done in CI.

### B4. Suspend, lid and session behaviour

**Work.**

1. Document the current behaviour: logind suspends on lid close, `swayidle`
   locks before sleep and after 600 s idle, hibernation is not configured.
2. Add a logind drop-in only if B3 shows the default is wrong; do not add
   policy speculatively.
3. Add a troubleshooting row for "resume shows a black screen" (GPU driver),
   with the `WLR_RENDERER` and kernel parameter escape hatches.
4. Record a `KAADZOS_SUSPEND` line in `kaadzos-report` only; do not add a boot
   gate that QEMU cannot satisfy.

**Done when.** A laptop user can find the suspend answer without asking.

### B5. `SECURITY.md`

**Work.** Supported versions (latest release only), how to report a
vulnerability (private advisory, not a public issue), what KaadzOS patches
(Debian security through `unattended-upgrades`, security-only policy, no
automatic reboot), and what it does not (no signed live image, no custom kernel,
no CVE triage of its own shell helpers — though `shellcheck` and the secret scan
run in CI). Add one line to README.

**Done when.** The "who patches this" comment has a link as its answer.

### B6. Moving between releases

**Problem.** "No upgrade path" is true, and it is currently one sentence deep in
the docs. Reviewers treat that as a hard fail. It stays true; it must stop being
a surprise, and losing your setup must stop being the cost.

**Work.**

1. `kaadzos backup [FILE]`: writes a tarball with the pack list, the
   `kaadzos` state, `~/.config/kaadzos`, the Sway `config.d` overrides, the
   chosen wallpaper, and a manifest of manually installed packages
   (`apt-mark showmanual` minus the base list).
2. `kaadzos restore FILE`: verifies the tarball, reinstalls the packs, restores
   the configs, and prints the extra packages to reinstall. No `eval`, paths
   validated like `kaadzos-file-action`.
3. Docs chapter "Moving to a new release": back up, install, restore; keep
   `/home` on its own partition; the archive only carries pack definitions.
4. `ci/test-backup.sh`: round-trip with a fake state directory.

**Gate.** `ci/test-backup.sh` in both container jobs; the commands appear in
`kaadzos help` and the docs.
**Done when.** A user on `0.5.2` can move to `0.6` and keep packs and settings
in three commands.

### B7. Shell completion and a man page

Cheap, and their absence reads as unfinished to a CLI audience.

1. `config/includes.chroot/usr/share/bash-completion/completions/kaadzos` and a
   zsh `_kaadzos`, completing the command list and pack names from
   `/usr/share/kaadzos/packs`.
2. Add `bash-completion` to the base list (small, no daemon) or ship the
   completion files only and document it.
3. `man/kaadzos.1` generated from the help text at build time, so it cannot
   drift; install through the existing hook.

**Done when.** `kaadzos <TAB>` lists commands and `man kaadzos` exists.

---

## Phase C — Launch mechanics (about one day)

### C1. Contribution surface

Add `CONTRIBUTING.md` (how to build, how CI works, what a good patch looks
like, the package-verification rule), `CODE_OF_CONDUCT.md` (Contributor
Covenant), `.github/ISSUE_TEMPLATE/bug.yml` and `config.yml`, and
`.github/PULL_REQUEST_TEMPLATE.md` that asks for the CI run link.

**Done when.** The Issues tab offers "Bug" and "Hardware report", nothing else.

### C2. Public roadmap

`docs/roadmap.md`, short and dated: next release theme, accepted work, and the
decisions in Phase D with their reasons. Link it from README. This turns "is
this abandoned" into a checkable list.

### C3. Site performance budget

The landing page ships React plus several animated accents. Measure the built
`site/dist` (JS, CSS, fonts, largest image) and assert a budget in the site
workflow. Web-font preload and the AVIF/WebP `picture` are already right; the
budget stops the next accent from doubling it.

**Done when.** `site.yml` fails if the JS bundle or the page weight crosses the
recorded number.

### C4. Launch post and FAQ

Draft `docs/launch/show-hn.md` and `docs/launch/reddit.md`.

- Title states the concrete thing: "I built a Debian/Sway image that CI boots
  and installs on every push". Not "a new operating system".
- Body: the two screenshots, the CI matrix, the packs, the limits, the hardware
  table, and the ask (try it on a spare machine and post a report).
- FAQ with short answers: why not Debian, why Sway, why not Hyprland, who
  patches it, why 1.4 GB, is this AI-written, why no upgrade path, why no
  Flathub, will it run on my laptop.
- Reddit: disclose authorship, one subreddit, no cross-post at the same time.
- Be present for the first three hours. The "no upgrade path" and "never on real
  hardware" comments will arrive early; both now have a link.

---

## Phase D — Decisions to record, not build now

Write each as a dated entry in `docs/roadmap.md` with the reason. Do not
implement before the launch.

| Topic | Decision to record |
|---|---|
| In-place upgrade | Not supported. The installer copies a rootfs; there is no base metapackage to upgrade. Revisit only with a `kaadzos-base` package. |
| Signed live image | Not supported. The installed system uses Debian's signed shim and GRUB; signing the live ISO is out of scope. |
| Flatpak / Flathub | Declined for now: Debian archive plus packs. |
| ARM | Declined: live-build config, CI runners and the Calamares path are amd64 only. |
| Hibernation | Not configured; zram covers low-memory cases, resume is not wired. |
| Accessibility | No screen reader in the base. Say so; a `kaadzos add accessibility` pack (Orca, espeak) is the honest next step. |
| Telemetry | None, by design. Say it once, in README. |
| Package ownership | The KaadzOS layer is files copied by live-build, not a package. A `kaadzos-base` metapackage is the prerequisite for upgrades and for `apt` to see the layer. |

---

## Order and effort

| Step | Effort | Blocks the launch |
|---|---|---|
| A1 version gate | 2 h | yes |
| A2 release facts | 3 h | yes |
| A3 v0.5.2 tag | 1 h + CI | yes |
| A4 README limits | 2 h | yes |
| B1 `kaadzos-report` | 4 h | strongly |
| B2 hardware docs/template | 2 h | strongly |
| B3 real install | 3 h, needs a machine | strongly |
| B4 suspend docs | 1 h | no |
| B5 SECURITY.md | 1 h | yes for HN |
| B6 backup/restore | 5 h | no, but it removes the top objection |
| B7 completion/man | 3 h | no |
| C1–C4 launch surface | 6 h | yes |

Sequencing: A1, A2, A4 in one change; A3 when the matrix is green; then B1, B2,
B5 in parallel with B3; B6 and B7 after the launch if time is tight. Do not post
before A3 and B3.

## What this plan deliberately does not do

- It does not claim KaadzOS is a distribution with its own archive and security
  team. It is a reproducible Debian image with a curated layer.
- It does not add features to win an argument. Every item either removes a
  contradiction or makes a claim checkable.
- It does not promise hardware support it has not seen.
