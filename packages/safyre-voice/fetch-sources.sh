#!/usr/bin/env bash
# Prepares the sources for the safyre-voice package (run by `make srpms`).
#
# safyre-voice is Safyre's live voice changer (github.com/JBirkett831/safyre-voice).
# This downloads a pinned commit, checks it against a known checksum, and
# bundles ("vendors") the Rust libraries it needs, so the RPM build itself
# needs no network access. To update: change commit and sha256 (and
# Version/Release in the spec).
#
# Before the GitHub repo is published, set SAFYRE_VOICE_LOCAL_SRC to a
# safyre-voice git checkout: the tarball is then made from that checkout (no
# checksum check).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=a89b605a8fe695ff08bfc211a127e8cde8af29be
# Checksum of the GitHub archive of the pinned commit.
sha256=5ac46e644d156bd5ca6f741d37cf6dc1cdbc85b1d64ab51ad9c9dfa1a989621f
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/safyre-voice-$commit.tar.gz"
vendor="$out/safyre-voice-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -z "${SAFYRE_VOICE_LOCAL_SRC:-}" ] && [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

if [ -n "${SAFYRE_VOICE_LOCAL_SRC:-}" ]; then
  git -C "$SAFYRE_VOICE_LOCAL_SRC" archive --prefix="safyre-voice-$commit/" "$commit" | gzip -n >"$tarball"
else
  curl -fsSL --retry 3 -o "$tarball" \
    "https://github.com/JBirkett831/safyre-voice/archive/$commit.tar.gz"
  echo "$sha256  $tarball" | sha256sum -c --quiet -
fi

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/safyre-voice-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/safyre-voice-$commit" vendor
