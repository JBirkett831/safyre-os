#!/usr/bin/env bash
# Prepares the sources for the safnet package (run by `make srpms`).
#
# SafNet is Safyre's private web browser (github.com/JBirkett831/safnet). This
# downloads a pinned commit, checks it against a known checksum, and bundles
# ("vendors") the Rust libraries it needs, so the RPM build itself needs no
# network access. To update: change commit and sha256 (and Version/Release
# in the spec).
#
# Before the GitHub repo is published, set SAFNET_LOCAL_SRC to a safnet git
# checkout: the tarball is then made from that checkout (no checksum check).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=9f6a23fb02453de5e5287dca54c73c1910c4ee9a
# Checksum of the GitHub archive of the pinned commit.
sha256=d343d8c1b236f6a12d68455f310cd47d8043a3a7d4ed1e2a9b994cc9c6d01bb3
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/safnet-$commit.tar.gz"
vendor="$out/safnet-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -z "${SAFNET_LOCAL_SRC:-}" ] && [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

if [ -n "${SAFNET_LOCAL_SRC:-}" ]; then
  git -C "$SAFNET_LOCAL_SRC" archive --prefix="safnet-$commit/" "$commit" | gzip -n >"$tarball"
else
  curl -fsSL --retry 3 -o "$tarball" \
    "https://github.com/JBirkett831/safnet/archive/$commit.tar.gz"
  echo "$sha256  $tarball" | sha256sum -c --quiet -
fi

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/safnet-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/safnet-$commit" vendor
