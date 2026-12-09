#!/usr/bin/env bats
# update-safnet-search.sh moves the safnet-search package to a given SearXNG
# commit, using a fake tarball instead of the network.

setup() {
  root="$BATS_TEST_DIRNAME/../.."
  work=$(mktemp -d)
  cp -r "$root/packages/safnet-search" "$work/pkg"
  echo fake searxng >"$work/src.txt"
  tar -czf "$work/fake.tar.gz" -C "$work" src.txt
  new=1111111222222233333334444444555555566666
  export SAFNET_SEARCH_DIR="$work/pkg" UPDATE_SEARCH_FETCH="$work/fake.tar.gz"
}

teardown() { rm -r -- "$work"; }

@test "rewrites commit, sha256, spec commit and Version" {
  run "$root/scripts/update-safnet-search.sh" "$new"
  echo "$output"
  [ "$status" -eq 0 ]
  sum=$(sha256sum "$work/fake.tar.gz" | cut -d' ' -f1)
  grep -qx "commit=$new" "$work/pkg/fetch-sources.sh"
  grep -qx "sha256=$sum" "$work/pkg/fetch-sources.sh"
  grep -qx "%global commit $new" "$work/pkg/safnet-search.spec"
  grep -qx "Version:        $(date +%Y.%-m.%-d)" "$work/pkg/safnet-search.spec"
  grep -qx "Release:        1.git%{shortcommit}%{?dist}" "$work/pkg/safnet-search.spec"
  grep -q "^\* .* - $(date +%Y.%-m.%-d)-1.git1111111$" "$work/pkg/safnet-search.spec"
  [[ "$output" == *"now run: make srpms SPECS=packages/safnet-search/safnet-search.spec"* ]]
}

@test "is a no-op when already at that commit" {
  "$root/scripts/update-safnet-search.sh" "$new" >/dev/null
  cp -r "$work/pkg" "$work/before"
  run "$root/scripts/update-safnet-search.sh" "$new"
  [ "$status" -eq 0 ]
  diff -r "$work/before" "$work/pkg"
}
