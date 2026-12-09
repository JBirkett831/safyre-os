#!/usr/bin/env bash
# Moves the safnet-search package to a newer SearXNG commit.
#
# Rewrites commit and sha256 in packages/safnet-search/fetch-sources.sh, and
# the commit, Version and changelog in the spec. Does nothing if the package
# is already at that commit.
#
# Usage: update-safnet-search.sh [<commit>]
#   <commit> defaults to the head of SearXNG's master branch.
#
# For testing: SAFNET_SEARCH_DIR points at another copy of the package, and
# UPDATE_SEARCH_FETCH is a local tarball used instead of downloading.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
dir=${SAFNET_SEARCH_DIR:-$here/../packages/safnet-search}
fetch=$dir/fetch-sources.sh
spec=$dir/safnet-search.spec

commit=${1:-$(git ls-remote https://github.com/searxng/searxng refs/heads/master | cut -f1)}
[[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "not a full commit id: $commit" >&2; exit 1; }

if grep -qx "commit=$commit" "$fetch"; then
  echo "already at $commit"
  exit 0
fi

tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
if [ -n "${UPDATE_SEARCH_FETCH:-}" ]; then
  cp -- "$UPDATE_SEARCH_FETCH" "$tmp/src.tar.gz"
else
  curl -fsSL --retry 3 -o "$tmp/src.tar.gz" \
    "https://github.com/searxng/searxng/archive/$commit.tar.gz"
fi
sum=$(sha256sum "$tmp/src.tar.gz" | cut -d' ' -f1)

version=$(date +%Y.%-m.%-d)
short=${commit:0:7}
stamp=$(LC_ALL=C date '+%a %b %d %Y')

sed -i -e "s/^commit=.*/commit=$commit/" -e "s/^sha256=.*/sha256=$sum/" "$fetch"
sed -i -e "s/^%global commit .*/%global commit $commit/" \
  -e "s/^Version:.*/Version:        $version/" \
  -e "s/^Release:.*/Release:        1.git%{shortcommit}%{?dist}/" "$spec"
printf '* %s Safyre OS contributors - %s-1.git%s\n- Update SearXNG to %s.\n\n' \
  "$stamp" "$version" "$short" "$short" >"$tmp/entry"
sed -i "/^%changelog/r $tmp/entry" "$spec"

echo "safnet-search now at SearXNG $short (sha256 $sum)"
echo "now run: make srpms SPECS=packages/safnet-search/safnet-search.spec, install, then safnet-search-check"
