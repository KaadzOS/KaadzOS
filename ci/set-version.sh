#!/bin/sh
# Write the current release version into every tracked copy.
#
# Usage: ci/set-version.sh 0.5.2
#
# The image files are committed, so the build can stage them unchanged; this
# script keeps them in step with ./VERSION, and ci/test-version.sh fails CI when
# they drift. Run this first, then finish the release by hand (release notes,
# site/release.json date and checksum) and run the tests.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

new=${1:-}
case "$new" in
  '')
    echo "usage: ci/set-version.sh X.Y.Z" >&2
    exit 2
    ;;
  *[!0-9.]*|.*|*.)
    echo "not a version: $new" >&2
    exit 2
    ;;
esac

old=$(tr -d '[:space:]' < VERSION 2>/dev/null || true)
if [ -z "$old" ]; then
  echo "cannot read the previous version from VERSION" >&2
  exit 1
fi

printf '%s\n' "$new" > VERSION

# The shipped helpers and identity files.
sed -i "s|^VERSION=\"[0-9][0-9.]*\"\$|VERSION=\"$new\"|" \
  config/includes.chroot/usr/local/bin/kaadzos
sed -i \
  -e "s|^VERSION=\"[0-9][0-9.]* (trixie)\"\$|VERSION=\"$new (trixie)\"|" \
  -e "s|^VERSION_ID=\"[0-9][0-9.]*\"\$|VERSION_ID=\"$new\"|" \
  -e "s|^PRETTY_NAME=\"KaadzOS [0-9][0-9.]* (trixie)\"\$|PRETTY_NAME=\"KaadzOS $new (trixie)\"|" \
  config/includes.chroot/usr/lib/os-release
sed -i "s|^KaadzOS [0-9][0-9.]* (trixie)|KaadzOS $new (trixie)|" \
  config/includes.chroot/etc/issue
sed -i "s|Welcome to KaadzOS [0-9][0-9.]* (trixie)|Welcome to KaadzOS $new (trixie)|" \
  config/includes.chroot/etc/motd
sed -i "s|os_name=\"KaadzOS [0-9][0-9.]* (trixie)\"|os_name=\"KaadzOS $new (trixie)\"|" \
  config/includes.chroot/usr/local/bin/kaadzos-welcome-terminal

# The user-facing pages that name the current release. Only the previous
# version string is rewritten, so the history table keeps its own numbers.
sed -i \
  -e "s|releases/tag/v$old|releases/tag/v$new|g" \
  -e "s|releases/v$old/|releases/v$new/|g" \
  -e "s|\`kaadzos-pack-defs\` $old|\`kaadzos-pack-defs\` $new|" \
  -e "s|\[v$old\]|\\[v$new\\]|" \
  README.md

# site/release.json is not touched here. It reports the latest *published*
# release, and the new checksum, size and date only exist after the tag run.
echo "version set to $new"
echo "still manual:"
echo "  - docs/release-notes/v$new.md"
echo "  - README release paragraph and the site release-history row"
echo "  - after the tag run: site/release.json version, date, dateShort, dateLong,"
echo "    verifiedDate, sha256, size, jobs"
echo "then run: sh ci/test-version.sh"
