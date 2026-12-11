#!/usr/bin/env bash
# Prepares the sources for the safyre-image package (run by `make srpms`).
#
# safyre-image is Safyre's image editor (github.com/JBirkett831/safyre-image).
# This downloads a pinned commit, checks it against a known checksum, and
# bundles ("vendors") the Rust libraries it needs, so the RPM build itself
# needs no network access. To update: change commit and sha256 (and
# Version/Release in the spec).
#
# Before the GitHub repo is published, set SAFYRE_IMAGE_LOCAL_SRC to a
# safyre-image git checkout: the tarball is then made from that checkout (no
# checksum check).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=41e6ae8a1d4d403c7a9b02f3b9d2b9870f2a5cab
# Checksum of the GitHub archive of the pinned commit (set when published).
sha256=unpublished
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/safyre-image-$commit.tar.gz"
vendor="$out/safyre-image-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -z "${SAFYRE_IMAGE_LOCAL_SRC:-}" ] && [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

if [ -n "${SAFYRE_IMAGE_LOCAL_SRC:-}" ]; then
  git -C "$SAFYRE_IMAGE_LOCAL_SRC" archive --prefix="safyre-image-$commit/" "$commit" | gzip -n >"$tarball"
else
  curl -fsSL --retry 3 -o "$tarball" \
    "https://github.com/JBirkett831/safyre-image/archive/$commit.tar.gz"
  echo "$sha256  $tarball" | sha256sum -c --quiet -
fi

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/safyre-image-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/safyre-image-$commit" vendor
