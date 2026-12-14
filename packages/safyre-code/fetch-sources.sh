#!/usr/bin/env bash
# Prepares the sources for the safyre-code package (run by `make srpms`).
#
# safyre-code is Safyre Code, Safyre's code editor (github.com/JBirkett831/safyre-code).
# This downloads a pinned commit, checks it against a known checksum, and
# bundles ("vendors") the Rust libraries it needs, so the RPM build itself
# needs no network access. To update: change commit and sha256 (and
# Version/Release in the spec).
#
# Before the GitHub repo is published, set SAFYRE_CODE_LOCAL_SRC to a
# safyre-code git checkout: the tarball is then made from that checkout (no
# checksum check).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=3a20e83c915f01e3b7bf679096feff149ac0c90f
# Checksum of the GitHub archive of the pinned commit.
sha256=1c588e4098e4bb9db85e6394f02380967226f34faf83a6acf3d863c8b12cfc94
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/safyre-code-$commit.tar.gz"
vendor="$out/safyre-code-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -z "${SAFYRE_CODE_LOCAL_SRC:-}" ] && [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

if [ -n "${SAFYRE_CODE_LOCAL_SRC:-}" ]; then
  git -C "$SAFYRE_CODE_LOCAL_SRC" archive --prefix="safyre-code-$commit/" "$commit" | gzip -n >"$tarball"
else
  curl -fsSL --retry 3 -o "$tarball" \
    "https://github.com/JBirkett831/safyre-code/archive/$commit.tar.gz"
  echo "$sha256  $tarball" | sha256sum -c --quiet -
fi

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/safyre-code-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/safyre-code-$commit" vendor
