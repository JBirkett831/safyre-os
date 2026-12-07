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

commit=3ec9c57bf782179fb58a1899385a888980d48cf4
sha256=30d9345a414540bc246792319bdfb07fe58b11e2cae96c96695c7a5164075201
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
