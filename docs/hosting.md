# Releases and hosting

KaadzOS has no servers. GitHub Actions builds and validates the image, GitHub
Releases carries the canonical ISO assets, Cloudflare Pages serves the website
and the `iso.kaadzos.pages.dev` download host, and Cloudflare R2 mirrors release
assets and hosts the optional signed APT archive under `apt/`.

---

## Cutting a release

A release is a tag, nothing else. Push an annotated tag and CI does the rest:

```sh
git tag -a v0.1.0 -m "KaadzOS v0.1.0 — first bootable image" <commit>
git push origin v0.1.0
```

`build.yml` then runs the whole validation matrix for that commit:

| Job | What it proves |
| --- | --- |
| `pack-test` | Every pack resolves against trixie; the CLI's dry-run, gating and idempotency paths work |
| `build` | The ISO builds from scratch and the checksum file matches |
| `boot-test (bios)` / `boot-test (uefi)` | The exact ISO boots to a working Sway session under Syslinux and GRUB/OVMF, with no `swaynag` warning |
| `install-test (bios)` / `install-test (uefi)` | Calamares installs that ISO unattended and the installed disk boots |
| `repo-test` | A throwaway signed APT repository builds and apt installs from it in a trixie container |
| `apt-repo` | (tags only) The real signed archive is built from the tagged pack definitions and published to R2 |

Only when the ISO, pack and repository tests pass does the `release` job run.
It verifies the checksum again, publishes the ISO, its SHA-256, the signed
checksum and the public key as a GitHub release, and mirrors them to R2 if R2
credentials are configured. If the release already exists, assets are replaced
(`--clobber`) and the notes are refreshed, so re-running a tag is safe.

A re-run uses the workflow file from the tag's commit. It does not pick up jobs
added later on `main`; to publish a new job such as `apt-repo`, cut a new tag
from current `main`. Moving an existing release tag is not supported.

Release notes come from `docs/release-notes/<tag>.md`. A tag without a matching
notes file falls back to GitHub's generated notes.

Useful commands:

```sh
# Cut a new release from current main (required to pick up new jobs)
tag=v0.2.0
git switch main && git pull --ff-only
git tag -a "$tag" -m "KaadzOS ${tag#v}"
git push origin "$tag"

# Re-run the whole matrix using the workflow from a tag's commit
gh workflow run build.yml --ref v0.1.0

# Inspect the published release
gh release view "$tag" --json url,assets

# Withdraw a bad release (the git tag is kept)
gh release delete "$tag" --yes
```

---

## Cloudflare Pages (website)

| Item | Value |
| --- | --- |
| Project | `kaadzos` |
| Production branch | `main` |
| URL | https://kaadzos.pages.dev |
| ISO host | https://iso.kaadzos.pages.dev (preview branch `iso`) |
| Workflow | `.github/workflows/site.yml` |
| Source | `site/` (React/Vite, builds to `site/dist/`) and `iso-site/` (advanced-mode Worker) |

Cloudflare assigns the `pages.dev` subdomain when a project is created and does
not support renaming it. The active project is named `kaadzos` in the account
selected by `CLOUDFLARE_ACCOUNT_ID` and now owns https://kaadzos.pages.dev. The
temporary suffixed subdomain existed only because the previous account's
`kaadzos` project still held the name; after that project was deleted, the
active project was deleted and recreated under the same name to claim the
unsuffixed URL. No custom domain is required.

The same Pages project exposes the exact hostname
**https://iso.kaadzos.pages.dev** as a preview **branch alias** on branch `iso`
(Cloudflare preview aliases use the form
`<branch>.<project>.pages.dev`). `site.yml` deploys `iso-site/` with
`--branch iso`; that directory contains a static landing page and
`iso-site/_worker.js`. Pages runs the file in advanced mode, so the Worker
handles every request on this hostname: `/` serves the static landing page,
`/health` reports whether the R2 binding is present, and every other path maps
directly to an R2 key (`/releases/<tag>/...`, `/apt/...`). The production
`site/` has no `_worker.js` and no `functions/`, so
https://kaadzos.pages.dev stays purely static and Worker-free.

The site is intentionally a separate design system rather than a palette
render: pure black and white, oversized fluid typography, a self-hosted Inter
Tight variable font (`site/public/fonts/`, SIL OFL), and hand-authored
`site/style.css`. `site/index.html` carries the editorial content; the palette
governs the OS surfaces, not the website.

Three React Bits accents and one hand-authored canvas are layered on top as
progressive enhancements: `GradientASCII` (an interactive ASCII horizon) sits
below the masthead, `FlowingMenu` drives the sixteen-pack menu, the
hand-authored `WaypointField` canvas sits behind the download chapter, and
`TechText` (a dashed-path `KAADZOS` wordmark) sits above the footer. The React
Bits sources are vendored under `site/src/components/` (MIT + Commons Clause,
Copyright (c) 2026 David Haz; see the licence file there) and mounted by
`site/src/main.jsx`; the manual's heading also mounts the vendored
`FaultyTerminal` from `site/src/docs-terminal.jsx`. All mount points keep
static fallback markup, so the page still reads with JavaScript disabled.

The manual lives at `/docs/` in `site/docs/` and is built as a second Vite
page. It reuses the landing page's tokens, masthead and footer, then adds the
three-column docs layout, search, scrollspy and copy buttons in `docs.css` and
`docs.js`. It also carries the landing page's waypoint scroll rail with five
marks for the manual's chapters (Start, Use, Daily driver, Reference, Build)
and the same 961 px and no-JavaScript fallback; `docs.css` reserves the rail
strip so it does not cover text. `ci/test-site-rail.sh` statically checks the
rail markup, anchors, fallbacks and script wiring for both pages in the site
workflow. Both pages ship their own static HTML; the build is plain React 19 +
Vite with a multi-page input:

```sh
cd site
npm ci
npm run build      # writes site/dist/ and site/dist/docs/
```

`site/public/` holds the files that must land at the deployment root:
`_headers`, `favicon.svg`, `fonts/` and `shots/`. `site/public/_headers` sets
`default-src 'none'`, `script-src 'self'`, `style-src 'self' 'unsafe-inline'`
(the components set inline styles), `font-src 'self'` and `img-src 'self'`
(the screenshots and Open Graph image are served from the site itself), along
with `nosniff`, `no-referrer` and frame denial. The repository ignores
`site/node_modules/` and `site/dist/`; the workflow builds on every run and
deploys only the generated directory.

The deploy workflow is a green no-op when either secret is missing:

```sh
gh secret set CLOUDFLARE_API_TOKEN
gh secret set CLOUDFLARE_ACCOUNT_ID
```

Create an account-owned token under **Manage Account → API Tokens → Create
Token**, with the **Cloudflare Pages: Edit** permission scoped to the account;
account tokens are preferable to personal tokens for CI. The account ID is
under **Workers & Pages → Account details**.

The workflow runs `npm ci` and `npm run build` in `site/` on every run, even
when the credentials are absent, so a broken build fails CI. With credentials
present it creates the Pages project if it is missing, then runs
`wrangler pages deploy site/dist --project-name kaadzos --branch main` and
`wrangler pages deploy iso-site --project-name kaadzos --branch iso`. Pushes
that touch `site/`, `iso-site/`, `docs/` or `ci/test-site-rail.sh` redeploy
automatically; `workflow_dispatch` deploys both on demand.

---

## Cloudflare R2 (ISO mirror and APT archive)

R2 has to be enabled once per account: **Workers & Pages → R2 → Enable R2**.

1. Create the bucket (default name `kaadzos`; override with the `R2_BUCKET`
   repository variable).
2. Expose it at **https://iso.kaadzos.pages.dev** without a custom domain. The
   `iso` preview branch of the Pages project runs `iso-site/_worker.js` in
   advanced mode, and the project has an `R2_BUCKET` binding to this bucket.
   Keep **Public Access** disabled and do not attach an R2 custom domain; the
   Worker reads the private bucket through the binding. Store the origin as
   `R2_PUBLIC_URL`.
3. Create upload credentials under **R2 → Manage R2 API Tokens → Create API
   Token**, with **Object Read & Write** limited to the bucket. It returns an
   Access Key ID and a Secret Access Key.
4. Store the credentials in the repository:

   ```sh
   gh secret set CLOUDFLARE_ACCOUNT_ID
   gh secret set R2_ACCESS_KEY_ID
   gh secret set R2_SECRET_ACCESS_KEY
   gh variable set R2_BUCKET --body kaadzos              # optional
   gh variable set R2_PUBLIC_URL --body https://iso.kaadzos.pages.dev
   ```

`R2_PUBLIC_URL` is the base for both the release mirror and the APT archive:
the workflows append `/releases/<tag>/` and `/apt/`. The mirror host is a
preview deployment, so Pages adds `x-robots-tag: noindex`; downloads are
unaffected. The Worker streams `GET`, `HEAD` and range requests, and R2 Public
Access stays disabled. The Workers free plan allows 100,000 requests/day, and
the CDN cache limit is 512 MB, so the 1.4 GB ISO is streamed rather than
edge-cached; a custom R2 domain can replace this path later if download volume
outgrows it.

The release job then uploads, over the S3-compatible endpoint
`https://<account-id>.r2.cloudflarestorage.com`:

```
releases/<tag>/KaadzOS-trixie-amd64.iso
releases/<tag>/KaadzOS-trixie-amd64.iso.sha256
releases/<tag>/KaadzOS-trixie-amd64.iso.sha256.asc   # when signing is enabled
releases/<tag>/kaadzos-archive-keyring.asc           # when signing is enabled
```

The `apt-repo` job writes the signed archive to `apt/` in the same bucket for
`v*` tags; a manual `workflow_dispatch` of `build.yml` on `main` can refresh it
between releases, while the `release` job stays tag-only. It also needs a
dedicated GPG signing key:

```sh
gh secret set APT_GPG_PRIVATE_KEY < kaadzos-archive-private.asc
gh secret set APT_GPG_PASSPHRASE
```

Without those secrets the mirror and archive steps log a notice and exit
cleanly, so releases still publish to GitHub while the R2 credentials and
signing key are being added. The full archive layout, key generation and
verification steps are in
[`apt-repository.md`](apt-repository.md).

---

## Current state

- Prepared release: `v0.5.4` is on `main` with the version bump,
  `docs/release-notes/v0.5.4.md` and the site plate marked prepared with the
  tag pending. Push tag `v0.5.4` from the prepared commit to run the matrix
  and publish the ISO, its checksum, `kaadzos-pack-defs` 0.5.4,
  `kaadzos-security-updates` 0.5.4 and `kaadzos-desktop` 0.5.4 (the desktop
  update channel, so an installed 0.5.3 system gets the new desktop with apt
  and no ISO). Then replace the pending date, size and
  SHA-256 fields on the site plate and in `site/docs/index.html` with the
  published values. `v0.5.3` remains the latest published release until then.

- Pages project `kaadzos` exists in the active account; the site is live at
  https://kaadzos.pages.dev, deployed from `main` by
  `.github/workflows/site.yml` using the configured `CLOUDFLARE_API_TOKEN` and
  `CLOUDFLARE_ACCOUNT_ID` secrets. The project was deleted and recreated under
  the exact `kaadzos` name after the previous account's project was deleted, so
  the temporary `kaadzos-7z2.pages.dev` URL no longer serves the site. The
  workflow has been green for the React/Vite site through commit `6d2d433`
  (run [47657164208](https://github.com/KaadzOS/KaadzOS/actions/runs/47657164208)).
- The ISO host https://iso.kaadzos.pages.dev is live as the `iso` preview
  branch alias of the same project. The project has an `R2_BUCKET` binding to
  the `kaadzos` bucket for both production and preview; `iso-site/_worker.js`
  serves `/` from static assets, `/health` from the Worker, and every other
  path from R2; object misses at a directory-style prefix return a generated
  index of the files and subdirectories beneath it. R2 Public Access is
  disabled.
- GitHub Releases: `v0.5.3` (24 Dec 2026), the installer clarity release
  published by CI from tag `v0.5.3` at commit `a2f3a6c` after the full
  validation matrix (run
  [51524718448](https://github.com/KaadzOS/KaadzOS/actions/runs/51524718448),
  9/9 jobs). The ISO is 1,474,953,216 bytes with SHA-256
  `0515c0ebafc364479015a13a7878c22214c18e4142aaf4907afa77538ccee50a`.
  Exact run and asset evidence is recorded in `AGENTS.md`.
  Assets: the ISO, its checksum, a detached signature and the archive public
  keyring; the ISO is mirrored under `releases/v0.5.3/`.
  `v0.5.2` (23 Dec 2026, 1,474,953,216 bytes, SHA-256
  `71deb3cdb9065aebe0669c084573c55e483671c10705a2d04c70562de60072a4`), `v0.5.1`
  (6 Dec 2026, 1,473,511,424 bytes, SHA-256
  `69121fa2ffd8b6b6779551dfe6481e986c3939be997537508796a49d666baa89`), `v0.5.0`,
  `v0.4.0`, `v0.3.0`, `v0.2.1`, `v0.2.0` and `v0.1.0` remain available.
- The optional APT archive is live at https://iso.kaadzos.pages.dev/apt for
  `trixie main amd64`. It carries `kaadzos-pack-defs` 0.5.3 (`.deb` SHA-256
  `a36cd6aebb2e09854e9d7af24056b28b4c6759c68746992a2457d370cefd089a`) and
  `kaadzos-security-updates` 0.5.3 (`.deb` SHA-256
  `9a10c273f11af93e6b8ae2c162744ec5b9f241712ec1000bd060afc568e85a0b`); the
  `Packages` index SHA-256 is
  `1591f0b6871355f2a54d34fddda97a5b35b4c1d71460665633b9cc95dbaa9d87`, and the
  publication evidence is recorded in `AGENTS.md`. `kaadzos-security-updates`
  arms automatic security updates on existing 0.5.0 and 0.5.1 installs. The
  `InRelease` signature verifies against the archive key
  (fingerprint `7FC3 1B27 E931 570B 2D8C 3E42 9A4F 8D9E 9D5B 0C7A`). The
  keyring, source stanza, and package are all served by the Worker; no user
  action remains for publishing.
- The site builds with React 19 + Vite: `site.yml` runs `npm ci` and
  `npm run build` in `site/` on pushes that touch `site/**`, `iso-site/**`,
  `docs/**`, `ci/test-site-rail.sh` or the workflow file, and deploys
  `site/dist/`. The editorial landing page keeps
  its hand-authored design; `site/src/main.jsx` mounts vendored React Bits
  accents (`GradientASCII` below the masthead, `ScrollExpand` for the live
  screenshot, `FlowingMenu` for the sixteen packs, `TechText` above the footer
  and `GradualBlur` at the page edge) plus the hand-authored `WaypointField`
  canvas behind the download chapter. The proof chapter uses `ProofReel` around
  the vendored `FlexCarousel` with six local CI screenshots and a static
  no-JS/no-WebGL grid, and `site/src/docs-terminal.jsx` mounts the vendored
  `FaultyTerminal` behind the manual's heading. The documentation page at `/docs/` is the second Vite
  input (`site/docs/` → `site/dist/docs/`) and reuses the landing tokens and
  chrome with a docs-specific layout. The CSP permits `script-src 'self'` and
  `style-src 'self' 'unsafe-inline'`.
