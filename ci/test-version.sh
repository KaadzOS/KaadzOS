#!/bin/sh
# Fail when a copy of the release version disagrees with ./VERSION.
#
# The image files are committed instead of rendered at build time, so this is
# the only thing that stops the ISO, the README and the site from naming
# different releases. build and pack-test both call it.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

fail=0
bad() {
  echo "version check: $*" >&2
  fail=1
}

if [ ! -r VERSION ]; then
  echo "VERSION file is missing" >&2
  exit 1
fi
version=$(sed -n '1s/[[:space:]]*$//p' VERSION)
case "$version" in
  ''|*[!0-9.]*|.*|*.)
    echo "VERSION is not X.Y.Z: $version" >&2
    exit 1
    ;;
esac

# has FILE TEXT LABEL — LABEL is what a human reads in the error.
has() {
  if [ ! -r "$1" ]; then
    bad "missing file $1"
    return
  fi
  grep -qF -- "$2" "$1" || bad "$1 does not say ${3:-$2}"
}

# The shipped identity and helper copies.
has config/includes.chroot/usr/local/bin/kaadzos \
  "VERSION=\"$version\"" "VERSION=\"$version\""
has config/includes.chroot/usr/lib/os-release \
  "VERSION=\"$version (trixie)\"" "VERSION=\"$version (trixie)\""
has config/includes.chroot/usr/lib/os-release \
  "VERSION_ID=\"$version\"" "VERSION_ID=\"$version\""
has config/includes.chroot/usr/lib/os-release \
  "PRETTY_NAME=\"KaadzOS $version (trixie)\"" "PRETTY_NAME=\"KaadzOS $version (trixie)\""
has config/includes.chroot/etc/issue \
  "KaadzOS $version (trixie)" "the release name"
has config/includes.chroot/etc/motd \
  "Welcome to KaadzOS $version (trixie)" "the release name"
has config/includes.chroot/usr/local/bin/kaadzos-welcome-terminal \
  "os_name=\"KaadzOS $version (trixie)\"" "the fallback release name"

# The release notes the tag body comes from.
if [ ! -r "docs/release-notes/v$version.md" ]; then
  bad "docs/release-notes/v$version.md is missing"
fi

# The README names the current release; the site derives it from release.json.
has README.md "releases/tag/v$version" "the current release link"
has README.md "kaadzos-pack-defs\` $version" "the pack-defs version"
has site/index.html '{{RELEASE_VERSION}}' "the release version token"
has site/index.html '{{RELEASE_TAG}}' "the release tag token"
has site/index.html '{{SHA256}}' "the checksum token"
has site/docs/index.html '{{RELEASE_VERSION}}' "the release version token"
has site/docs/index.html '{{RELEASE_TAG}}' "the release tag token"

# The site reports the latest published release. Its facts only exist after
# the tag run, so between a bump and the tag it may lag VERSION. It must still
# name a release that has notes, and keep a usable checksum and date.
site_version=$(sed -n 's/.*"version": "\([0-9][0-9.]*\)".*/\1/p' site/release.json)
case "$site_version" in
  ''|*[!0-9.]*|.*|*.)
    bad "site/release.json has no X.Y.Z version"
    ;;
  *)
    if [ ! -r "docs/release-notes/v$site_version.md" ]; then
      bad "site/release.json names $site_version, which has no release notes"
    fi
    if [ "$site_version" != "$version" ]; then
      echo "version check: the site still names the published $site_version;" \
        "update site/release.json after v$version is tagged"
    fi
    ;;
esac
sha=$(sed -n 's/.*"sha256": "\([0-9a-f]*\)".*/\1/p' site/release.json)
if [ "${#sha}" -ne 64 ]; then
  bad "site/release.json sha256 is not 64 hex characters"
fi
if ! grep -qE '"date": "[0-9]{4}-[0-9]{2}-[0-9]{2}"' site/release.json; then
  bad "site/release.json date is not YYYY-MM-DD"
fi

if [ "$fail" -ne 0 ]; then
  echo "run: ci/set-version.sh $version   (then fix what it lists)" >&2
  exit 1
fi
echo "all copies say $version"
