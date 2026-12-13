#!/usr/bin/env bash
# mac-publish.sh [--auto | --rollback] TAG
# mac-publish.sh --check-site
# mac-publish.sh --is-published TAG
#
# Points the install page at the Safyre OS Mac release TAG (mac-YYYYMMDD):
#   1. publishes the release if it is still a draft (gh release edit
#      --draft=false --latest=false: the ISO release keeps "Latest");
#   2. takes the release's own installer_data.json asset (its partition sizes
#      and supported_fw belong to that zip) and sets "package" to the zip's
#      public download URL;
#   3. checks that URL answers HEAD with 200 and a Content-Length equal to
#      the asset's size (after redirects). Otherwise it stops and writes
#      nothing: the page must never point at a missing or draft zip;
#   4. writes site/installer_data.json (SAFYRE_SITE, default: this repo's
#      site/). Committing it to main deploys the page (pages.yml); the
#      bootstrap's INSTALLER_DATA_ALT reads the same file from main directly.
#
# --auto      the weekly scheduled build: publish only if TAG's
#             platform.sha256 equals the last published Mac release's (same
#             Fedora release + platform bits) AND site/installer_data.json
#             points at that last published release (no rollback active).
#             Else (platform changed, no published release yet, or the site
#             rolled back / pinned to an older one) leave TAG a draft and
#             exit 0 without writing. A rollback therefore holds until the
#             next manual publish.
# --rollback  (scripts/mac-rollback.sh) point the page back at an already
#             published TAG; never publishes anything. One JSON change.
# --check-site  check site/installer_data.json before a Pages deploy: valid,
#             at least one entry, every "package" answers HEAD 200 with a
#             Content-Length.
# --is-published  prints "published" if TAG is a published (non-draft)
#             release, else "unpublished" (exit 0; errors exit non-zero). The
#             workflow skips tag-push builds of published releases with it.
#
# Env: SAFYRE_REPO (default JBirkett831/safyre-os), GH_TOKEN for gh.
# Needs: gh, jq, curl.
set -euo pipefail

repo=${SAFYRE_REPO:-JBirkett831/safyre-os}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
site=${SAFYRE_SITE:-$here/../site}
mode=publish
die() { echo "mac-publish.sh: $*" >&2; exit 1; }
usage() { echo "usage: mac-publish.sh [--auto | --rollback | --is-published] mac-YYYYMMDD | --check-site" >&2; exit 2; }

case ${1:-} in
  --auto) mode=auto; shift ;;
  --rollback) mode=rollback; shift ;;
  --check-site) mode=check-site; shift ;;
  --is-published) mode=is-published; shift ;;
esac
tag=${1:-}
if [ "$mode" = check-site ]; then [ -z "$tag" ] || usage; else [[ $tag =~ ^mac-[0-9]{8}$ ]] || usage; fi
for c in gh jq curl; do command -v "$c" >/dev/null || die "needs $c"; done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# head_ok URL [SIZE]: HEAD (following redirects) ends in 200 with a
# Content-Length (equal to SIZE when given).
head_ok() {
  local url=$1 want=${2:-} status len
  curl -sSIL --max-time 60 "$url" >"$tmp/head" 2>"$tmp/head.err" || {
    echo "  HEAD $url failed: $(cat "$tmp/head.err")" >&2; return 1; }
  # The last response block (after any redirects) is the one that counts.
  status=$(tr -d '\r' <"$tmp/head" | awk '/^HTTP\// { s = $2 } END { print s }')
  len=$(tr -d '\r' <"$tmp/head" | awk 'tolower($0) ~ /^http\// { l = "" } tolower($1) == "content-length:" { l = $2 } END { print l }')
  [ "$status" = 200 ] || { echo "  HEAD $url: status ${status:-none}, not 200" >&2; return 1; }
  [[ $len =~ ^[0-9]+$ ]] && [ "$len" -gt 0 ] || { echo "  HEAD $url: no Content-Length" >&2; return 1; }
  [ -z "$want" ] || [ "$len" = "$want" ] || { echo "  HEAD $url: Content-Length $len, the asset is $want bytes" >&2; return 1; }
  echo "  HEAD $url: 200, $len bytes"
}

if [ "$mode" = check-site ]; then
  json=$site/installer_data.json
  n=$(jq '.os_list | length' "$json" 2>/dev/null) || die "$json is not valid installer data"
  [ "$n" -gt 0 ] || die "$json has no entries (nothing published yet)"
  while IFS= read -r url; do
    [[ $url =~ ^https:// ]] || die "package '$url' is not an https URL"
    head_ok "$url" || die "package $url is not downloadable"
  done < <(jq -r '.os_list[].package' "$json")
  echo "site/installer_data.json OK ($n entries)"
  exit 0
fi

# release TAG -> JSON object (drafts included: they have no tag yet, so the
# list is the only way to find them). Exactly one, or stop.
release() {
  gh api --paginate "repos/$repo/releases?per_page=100" | jq -s --arg t "$1" '[add[]? | select(.tag_name == $t)]' >"$tmp/rel"
  case $(jq length "$tmp/rel") in
    1) jq '.[0]' "$tmp/rel" ;;
    0) die "no release $1 in $repo" ;;
    *) die "more than one release with tag $1 in $repo (delete the stale drafts)" ;;
  esac
}
# asset REL NAME OUT: download a release asset by id (works for drafts too).
asset() {
  local id
  id=$(jq -r --arg n "$2" '.assets[] | select(.name == $n) | .id' <<<"$1")
  [ -n "$id" ] || die "release $(jq -r .tag_name <<<"$1") has no asset $2"
  gh api -H 'Accept: application/octet-stream' "repos/$repo/releases/assets/$id" >"$3" || die "cannot download $2"
}

if [ "$mode" = is-published ]; then
  rels=$(gh api --paginate "repos/$repo/releases?per_page=100" | jq -s -c 'add // []') || die "cannot list releases of $repo"
  if jq -e --arg t "$tag" 'any(.[]; .tag_name == $t and .draft == false)' <<<"$rels" >/dev/null; then
    echo published
  else
    echo unpublished
  fi
  exit 0
fi

rel=$(release "$tag")
draft=$(jq -r .draft <<<"$rel")

if [ "$mode" = auto ]; then
  last=$(gh api --paginate "repos/$repo/releases?per_page=100" | jq -s --arg t "$tag" '
    [add[]? | select(.draft == false and (.tag_name | test("^mac-[0-9]{8}$")) and .tag_name != $t)]
    | sort_by(.published_at) | last // empty')
  if [ -z "$last" ]; then
    echo "No published Mac release yet: $tag stays a draft (the first release is published by hand after the KVM test)."
    exit 0
  fi
  last_tag=$(jq -r .tag_name <<<"$last")
  last_url=$(jq -r '.assets[] | select(.name | test("^Safyre-OS-[0-9]{8}-mac\\.zip$")) | .browser_download_url' <<<"$last")
  site_url=$(jq -r '.os_list[0].package // empty' "$site/installer_data.json" 2>/dev/null || :)
  if [ -z "$last_url" ] || [ "$site_url" != "$last_url" ]; then
    echo "The page points at '${site_url:-nothing}', not the last published release $last_tag (rollback active?): $tag stays a draft. Publish by hand to resume: scripts/mac-publish.sh $tag"
    exit 0
  fi
  asset "$rel" platform.sha256 "$tmp/new.platform"
  asset "$last" platform.sha256 "$tmp/old.platform"
  if ! cmp -s "$tmp/old.platform" "$tmp/new.platform"; then
    echo "Platform changed since $(jq -r .tag_name <<<"$last"): $tag stays a draft (needs the Mac KVM test, then scripts/mac-publish.sh $tag)."
    diff "$tmp/old.platform" "$tmp/new.platform" || :
    exit 0
  fi
  echo "Same Fedora release + platform bits as $(jq -r .tag_name <<<"$last"): publishing $tag."
fi

if [ "$draft" = true ]; then
  [ "$mode" != rollback ] || die "$tag is a draft; rollback only goes back to a published release"
  echo "Publishing release $tag"
  gh release edit "$tag" --repo "$repo" --draft=false --latest=false >/dev/null || die "cannot publish $tag"
  rel=$(release "$tag")
  [ "$(jq -r .draft <<<"$rel")" = false ] || die "$tag is still a draft"
fi

zips=$(jq -r '.assets[].name | select(test("^Safyre-OS-[0-9]{8}-mac\\.zip$"))' <<<"$rel")
[ "$(grep -c . <<<"$zips")" = 1 ] || die "release $tag needs exactly one Safyre-OS-<date>-mac.zip asset (has: ${zips:-none})"
zip=$zips
[ "$zip" = "Safyre-OS-${tag#mac-}-mac.zip" ] || die "$zip does not match tag $tag"
url=$(jq -r --arg n "$zip" '.assets[] | select(.name == $n) | .browser_download_url' <<<"$rel")
size=$(jq -r --arg n "$zip" '.assets[] | select(.name == $n) | .size' <<<"$rel")
[ "$url" = "https://github.com/$repo/releases/download/$tag/$zip" ] || die "unexpected download URL for $zip: $url"

asset "$rel" installer_data.json "$tmp/built.json"
jq -e '(.os_list | length) == 1 and .os_list[0].name == "Safyre OS"' "$tmp/built.json" >/dev/null \
  || die "the release's installer_data.json is not one Safyre OS entry"
built=$(jq -r '.os_list[0].package' "$tmp/built.json")
[ "$built" = "$url" ] || [ "$built" = "$zip" ] || die "the release's installer_data.json names '$built', not $zip"

echo "Checking $zip is downloadable"
head_ok "$url" "$size" || die "$url is not downloadable as a $size-byte file: site/installer_data.json unchanged"

mkdir -p "$site"
jq --arg u "$url" '.os_list[0].package = $u' "$tmp/built.json" >"$tmp/out.json"
mv "$tmp/out.json" "$site/installer_data.json"
echo "Wrote $site/installer_data.json -> $tag ($zip)."
echo "Commit it to main to update the install page (pages.yml deploys site/)."
