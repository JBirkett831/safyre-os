#!/usr/bin/env bash
# Prepares the sources for the safyre-terminal package (run by `make srpms`).
#
# safyre-terminal is kitty with Safyre's look and the drop fit
# (github.com/JBirkett831/safyre-terminal). This downloads a pinned commit and
# checks it against a known checksum. To update: change commit and sha256
# (and Version/Release in the spec).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=4ed5527330da7d795998657ba235488b87a0790c
sha256=a2e123c89ae46c58ecf830b3757514e6e4aa6fde9035f1d7bfa954860611a967
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/safyre-terminal-$commit.tar.gz"

mkdir -p "$out"
if [ -f "$tarball" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

curl -fsSL --retry 3 -o "$tarball" \
  "https://github.com/JBirkett831/safyre-terminal/archive/$commit.tar.gz"
echo "$sha256  $tarball" | sha256sum -c --quiet -
