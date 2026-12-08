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

commit=7fe627dae27ebf92c5163f97d3be0ec6a497cf56
sha256=29b340bc97dbd8ffda912d7c0a364592b9370a16465881d929d094b894d04889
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
