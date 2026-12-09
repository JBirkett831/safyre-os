#!/usr/bin/env bash
# Prepares the sources for the safnet-search package (run by `make srpms`).
#
# safnet-search is SearXNG (github.com/searxng/searxng) run locally for
# SafNet's search page. This downloads a pinned commit and the Python wheels
# Fedora doesn't have, and checks each against a known checksum, so the RPM
# build itself needs no network access. To update: change commit and sha256
# (and the commit, Version and Release in the spec); for a wheel, change its
# line below and its Source line in the spec.
#
# To build from a local SearXNG git checkout instead, set
# SAFNET_SEARCH_LOCAL_SRC to it: the tarball is then made from that checkout
# (no checksum check).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

commit=41017942909eb759cf3f0ed820d7b8001582ef0a
# Checksum of the GitHub archive of the pinned commit.
sha256=326f52e4cf86b60771c19d005a0e9b8ed921be3d62e472942259eb852edc86c3
# Wheels to bundle, one per architecture: "<sha256> <PyPI URL>".
# curl_cffi (SearXNG's HTTP client) isn't packaged in Fedora.
wheels=(
  "ad88837e627896f794ab77c5d61245f5fbc0da1e86a39043404b94bef45e98ef https://files.pythonhosted.org/packages/b9/81/4562d29ee38fc71864ce1157a620024dd6d91bed50542ee944abd8d51e64/curl_cffi-0.17.0-cp315-abi3.abi3t-manylinux2014_aarch64.manylinux_2_17_aarch64.whl"
  "2dac9c915a0ee7d7cc4285203d210816bb187c8deb5c20ee21e0613639c2a8bf https://files.pythonhosted.org/packages/e0/c1/3790bbfd5051ead4d00bb8c3beefa985c071b0630e2ed0c03afcb3247e5a/curl_cffi-0.17.0-cp315-abi3.abi3t-manylinux2014_x86_64.manylinux_2_17_x86_64.whl"
)
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/searxng-$commit.tar.gz"

mkdir -p "$out"

for line in "${wheels[@]}"; do
  read -r sum url <<<"$line"
  wheel="$out/${url##*/}"
  if ! { [ -f "$wheel" ] && echo "$sum  $wheel" | sha256sum -c --quiet - 2>/dev/null; }; then
    curl -fsSL --retry 3 -o "$wheel" "$url"
    echo "$sum  $wheel" | sha256sum -c --quiet -
  fi
done

if [ -n "${SAFNET_SEARCH_LOCAL_SRC:-}" ]; then
  git -C "$SAFNET_SEARCH_LOCAL_SRC" archive --prefix="searxng-$commit/" "$commit" | gzip -n >"$tarball"
elif ! { [ -f "$tarball" ] && echo "$sha256  $tarball" | sha256sum -c --quiet - 2>/dev/null; }; then
  curl -fsSL --retry 3 -o "$tarball" \
    "https://github.com/searxng/searxng/archive/$commit.tar.gz"
  echo "$sha256  $tarball" | sha256sum -c --quiet -
fi
