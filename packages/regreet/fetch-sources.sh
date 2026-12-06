#!/usr/bin/env bash
# Prepares the sources for the regreet package (run by `make srpms`).
#
# ReGreet is not packaged by Fedora, so Safyre builds the official release.
# This downloads that release, checks it against a known checksum, and bundles
# ("vendors") the Rust libraries it needs, so the RPM build itself needs no
# network access.
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

version=0.5.0
sha256=7e26799dffdede183fc62d12aedbda5fea92d7d9802a180755d8a1d1fd93f2f7
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/regreet-$version.tar.gz"
vendor="$out/regreet-$version-vendor.tar.xz"

mkdir -p "$out"
if [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

curl -fsSL --retry 3 -o "$tarball" \
  "https://github.com/rharish101/ReGreet/archive/refs/tags/$version.tar.gz"
echo "$sha256  $tarball" | sha256sum -c --quiet -

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/ReGreet-$version" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/ReGreet-$version" vendor
