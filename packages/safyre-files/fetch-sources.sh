#!/usr/bin/env bash
# Prepares the sources for the safyre-files package (run by `make srpms`).
#
# safyre-files is Safyre's file manager (github.com/JBirkett831/safyre-files). This
# downloads a pinned commit, checks it against a known checksum, and bundles
# ("vendors") the Rust libraries it needs, so the RPM build itself needs no
# network access. To update: change commit and sha256 (and Version/Release
# in the spec).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=7dee85a9f5e70beb09296f36ad4b4792500697fb
sha256=dfd491357b087386b4f618412198193e53f7e3d98b0bb885c654e578862b0f7f
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/safyre-files-$commit.tar.gz"
vendor="$out/safyre-files-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

curl -fsSL --retry 3 -o "$tarball" \
  "https://github.com/JBirkett831/safyre-files/archive/$commit.tar.gz"
echo "$sha256  $tarball" | sha256sum -c --quiet -

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/safyre-files-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/safyre-files-$commit" vendor
