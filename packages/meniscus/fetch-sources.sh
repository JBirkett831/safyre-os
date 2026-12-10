#!/usr/bin/env bash
# Prepares the sources for the meniscus package (run by `make srpms`).
#
# meniscus is Safyre's own compositor (github.com/JBirkett831/meniscus). This
# downloads a pinned commit, checks it against a known checksum, and bundles
# ("vendors") the Rust libraries it needs, so the RPM build itself needs no
# network access. To update: change commit and sha256 (and Version/Release
# in the spec).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=ae6c5fa6960254144532f512456046e121b35a14
sha256=19f26544c2f52a9cdf8060c279bb1f76c6dea477c1c3d07968aaa768afd4c326
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/meniscus-$commit.tar.gz"
vendor="$out/meniscus-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

curl -fsSL --retry 3 -o "$tarball" \
  "https://github.com/JBirkett831/meniscus/archive/$commit.tar.gz"
echo "$sha256  $tarball" | sha256sum -c --quiet -

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/meniscus-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/meniscus-$commit" vendor
