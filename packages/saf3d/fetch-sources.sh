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

commit=ae2eb92a76edaef4e8a6126a77d435fe426a37d7
# Checksum of the GitHub archive of the pinned commit.
# PLACEHOLDER: the GitHub repo isn't published yet, so this archive doesn't
# exist. Fill in its real sha256 when the commit is pushed, before any
# COPR build (only SAF3D_LOCAL_SRC builds work until then).
sha256=0000000000000000000000000000000000000000000000000000000000000000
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
