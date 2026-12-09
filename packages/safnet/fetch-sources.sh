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

commit=570e41c414ac4f3c9a620e2cc9e5a740635b6dcc
# Checksum of the GitHub archive of the pinned commit.
sha256=e644e225292286079189bd7004482c6e59e8c3c6befb53bf1e5c52923c4def24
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
