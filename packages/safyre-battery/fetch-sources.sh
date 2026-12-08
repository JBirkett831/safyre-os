#!/usr/bin/env bash
# Prepares the sources for the safyre-battery package (run by `make srpms`).
#
# safyre-battery is Safyre's water drop battery gauge (github.com/JBirkett831/safyre-battery). This
# downloads a pinned commit, checks it against a known checksum, and bundles
# ("vendors") the Rust libraries it needs, so the RPM build itself needs no
# network access. To update: change commit and sha256 (and Version/Release
# in the spec).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=662b56d0d7646d065f9fbf7aff4c4ed4e21f8484
sha256=3e520d9f5903c9fe0b6c3b9f9cad65437b1ce0ba7e4c9f902349bb8ffaef7c56
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/safyre-battery-$commit.tar.gz"
vendor="$out/safyre-battery-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

curl -fsSL --retry 3 -o "$tarball" \
  "https://github.com/JBirkett831/safyre-battery/archive/$commit.tar.gz"
echo "$sha256  $tarball" | sha256sum -c --quiet -

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/safyre-battery-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/safyre-battery-$commit" vendor
