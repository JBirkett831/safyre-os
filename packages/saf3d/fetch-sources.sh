#!/usr/bin/env bash
# Prepares the sources for the saf3d package (run by `make srpms`).
#
# saf3d is Safyre's 3D designer (github.com/JBirkett831/saf3d).
# This downloads a pinned commit, checks it against a known checksum, and
# bundles ("vendors") the Rust libraries it needs, so the RPM build itself
# needs no network access. To update: change commit and sha256 (and
# Version/Release in the spec).
#
# Before the GitHub repo is published, set SAF3D_LOCAL_SRC to a
# saf3d git checkout: the tarball is then made from that checkout (no
# checksum check).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=ff38b5467f11888e162e2ea4090836bf11612abd
# Checksum of the GitHub archive of the pinned commit.
sha256=19103b27a0eb32c8d496db89531d343745e6ae67c50396caab78c72336e25ece
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/saf3d-$commit.tar.gz"
vendor="$out/saf3d-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -z "${SAF3D_LOCAL_SRC:-}" ] && [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

if [ -n "${SAF3D_LOCAL_SRC:-}" ]; then
  git -C "$SAF3D_LOCAL_SRC" archive --prefix="saf3d-$commit/" "$commit" | gzip -n >"$tarball"
else
  curl -fsSL --retry 3 -o "$tarball" \
    "https://github.com/JBirkett831/saf3d/archive/$commit.tar.gz"
  echo "$sha256  $tarball" | sha256sum -c --quiet -
fi

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/saf3d-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/saf3d-$commit" vendor
