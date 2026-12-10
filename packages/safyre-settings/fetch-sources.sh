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

commit=8fe416b7de5ee24bbf66ed465241889e0bcbd845
sha256=a14af273dabab750070988e7feb8d5b2dfb5ec1041e1f685588248f2aac241fd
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
