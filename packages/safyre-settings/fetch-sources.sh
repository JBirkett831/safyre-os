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

commit=9e1ae67b0d7efc15d6a927908bbc0cfe738d8731
sha256=87ada6c57ae101833b513aa257b618ed095f912c7845aebaf7b9b2355c0fa761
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
