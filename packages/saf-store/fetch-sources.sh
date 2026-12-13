#!/usr/bin/env bash
# Prepares the sources for the saf-store package (run by `make srpms`).
#
# saf-store is Saf Store, Safyre's app store (github.com/JBirkett831/saf-store).
# This downloads a pinned commit, checks it against a known checksum, and
# bundles ("vendors") the Rust libraries it needs, so the RPM build itself
# needs no network access. To update: change commit and sha256 (and
# Version/Release in the spec).
#
# Before the GitHub repo is published, set SAF_STORE_LOCAL_SRC to a
# saf-store git checkout: the tarball is then made from that checkout (no
# checksum check).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=475b32af90be81359d6117792860c614431ace7b
# Checksum of the GitHub archive of the pinned commit.
sha256=e42d9563e84f3aecbfa6c5cedddc130eec5690ac12e5019068c19a4076212ff7
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/saf-store-$commit.tar.gz"
vendor="$out/saf-store-$commit-vendor.tar.xz"

mkdir -p "$out"
if [ -z "${SAF_STORE_LOCAL_SRC:-}" ] && [ -f "$tarball" ] && [ -f "$vendor" ] &&
  echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; then
  exit 0
fi

if [ -n "${SAF_STORE_LOCAL_SRC:-}" ]; then
  git -C "$SAF_STORE_LOCAL_SRC" archive --prefix="saf-store-$commit/" "$commit" | gzip -n >"$tarball"
else
  curl -fsSL --retry 3 -o "$tarball" \
    "https://github.com/JBirkett831/saf-store/archive/$commit.tar.gz"
  echo "$sha256  $tarball" | sha256sum -c --quiet -
fi

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT
tar -xzf "$tarball" -C "$work"
(cd "$work/saf-store-$commit" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
tar -cJf "$vendor" -C "$work/saf-store-$commit" vendor
