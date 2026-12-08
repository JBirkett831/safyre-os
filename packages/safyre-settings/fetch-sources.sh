#!/usr/bin/env bash
# Prepares the sources for the safyre-settings package (run by `make srpms`).
#
# safyre-settings is Safyre's settings app (github.com/JBirkett831/safyre-settings). This
# downloads a pinned commit, checks it against a known checksum, and bundles
# ("vendors") the Rust libraries it needs, so the RPM build itself needs no
# network access. To update: change commit and sha256 (and Version/Release
# in the spec).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=2c1187ecd4fc204e4d79733d7dbfa739f7dd0690
sha256=a44d00431f369fd2dbcd8f3ca7703ad32d7349c105414c27c86d209cad804887
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/safyre-settings-$commit.tar.gz"
vendor="$out/safyre-settings-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

curl -fsSL --retry 3 -o "$tarball" \
  "https://github.com/JBirkett831/safyre-settings/archive/$commit.tar.gz"
echo "$sha256  $tarball" | sha256sum -c --quiet -

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/safyre-settings-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/safyre-settings-$commit" vendor
