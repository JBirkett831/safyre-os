#!/usr/bin/env bash
# Prepares the sources for the safyre-notes package (run by `make srpms`).
#
# safyre-notes is Safyre Notes, Safyre's notes app (github.com/JBirkett831/safyre-notes).
# This downloads a pinned commit, checks it against a known checksum, and
# bundles ("vendors") the Rust libraries it needs, so the RPM build itself
# needs no network access. To update: change commit and sha256 (and
# Version/Release in the spec).
#
# Before the GitHub repo is published, set SAFYRE_NOTES_LOCAL_SRC to a
# safyre-notes git checkout: the tarball is then made from that checkout (no
# checksum check).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=b8fd7c2574534928e30c75940a78a1a086a51106
# Checksum of the GitHub archive of the pinned commit.
sha256=5f21cc8b2190091e1e472a14bc7e08ecde86f06e629b9170b369dfad2ec2121f
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/safyre-notes-$commit.tar.gz"
vendor="$out/safyre-notes-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -z "${SAFYRE_NOTES_LOCAL_SRC:-}" ] && [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

if [ -n "${SAFYRE_NOTES_LOCAL_SRC:-}" ]; then
  git -C "$SAFYRE_NOTES_LOCAL_SRC" archive --prefix="safyre-notes-$commit/" "$commit" | gzip -n >"$tarball"
else
  curl -fsSL --retry 3 -o "$tarball" \
    "https://github.com/JBirkett831/safyre-notes/archive/$commit.tar.gz"
  echo "$sha256  $tarball" | sha256sum -c --quiet -
fi

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/safyre-notes-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/safyre-notes-$commit" vendor
