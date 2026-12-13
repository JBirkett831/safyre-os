#!/usr/bin/env bats
# scripts/mac-publish.sh + mac-rollback.sh with stub gh/curl (no network), the
# install page bootstrap (site/install) against the vendored Asahi
# bootstrap-prod.sh, images/mac/platform-hash.sh and the page wording.
#
# The gh stub serves $fix/releases.json for the release list, $fix/asset-<id>
# for asset downloads, and on `release edit TAG --draft=false` marks TAG
# published (tag URL instead of untagged-). The curl stub answers HEAD with
# HEAD_STATUS (default 200) and HEAD_LEN (default: the zip's size; "none"
# leaves the header out), after one 302 like GitHub's.

repo=JBirkett831/safyre-os

setup() {
  root="$BATS_TEST_DIRNAME/../.."
  fix=$BATS_TEST_TMPDIR/fix
  bin=$BATS_TEST_TMPDIR/bin
  export SAFYRE_SITE=$BATS_TEST_TMPDIR/site LOG=$BATS_TEST_TMPDIR/log FIX=$fix
  mkdir -p "$fix" "$bin" "$SAFYRE_SITE"
  : >"$LOG"
  echo '[]' >"$fix/releases.json"
  printf '{"os_list": []}\n' >"$SAFYRE_SITE/installer_data.json"
  cat >"$bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >>"$LOG"
case "$1 $2" in
  "api --paginate") cat "$FIX/releases.json" ;;
  "api -H") id=${4##*/}; cat "$FIX/asset-$id" ;;
  "release edit")
    jq --arg t "$3" 'map(if .tag_name == $t then .draft = false | .published_at = "2026-12-20T00:00:00Z"
      | .assets |= map(.browser_download_url |= sub("/untagged-[a-z0-9]+/"; "/" + $t + "/")) else . end)' \
      "$FIX/releases.json" >"$FIX/r.tmp" && mv "$FIX/r.tmp" "$FIX/releases.json" ;;
  *) echo "gh stub: unexpected $*" >&2; exit 9 ;;
esac
STUB
  cat >"$bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "curl $*" >>"$LOG"
printf 'HTTP/2 302\r\nlocation: https://release-assets.example/x\r\ncontent-length: 0\r\n\r\n'
printf 'HTTP/2 %s\r\n' "${HEAD_STATUS:-200}"
[ "${HEAD_LEN:-}" = none ] || printf 'content-length: %s\r\n' "${HEAD_LEN:-1395212144}"
printf '\r\n'
STUB
  chmod +x "$bin/gh" "$bin/curl"
  PATH="$bin:$PATH"
}

# mkrel TAG DRAFT PUBLISHED_AT PLATFORM [PACKAGE]: adds a Mac release with the
# zip, installer_data.json (package = PACKAGE, default the zip name) and
# platform.sha256 (content PLATFORM). Asset ids: <date>1..3.
mkrel() {
  local tag=$1 draft=$2 at=$3 platform=$4 d=${1#mac-} base
  local zip=Safyre-OS-$d-mac.zip
  if [ "$draft" = true ]; then base=https://github.com/$repo/releases/download/untagged-abc123
  else base=https://github.com/$repo/releases/download/$tag; fi
  jq -n --arg p "${5:-$zip}" --arg r "${d}B" '{os_list: [{name: "Safyre OS", default_os_name: "Safyre OS",
    package: $p, partitions: [{name: "Root", size: $r, expand: true, image: "root.img"}]}]}' >"$fix/asset-${d}2"
  printf '%s\n' "$platform" >"$fix/asset-${d}3"
  jq --arg t "$tag" --argjson dr "$draft" --arg at "$at" --arg b "$base" --arg z "$zip" --arg d "$d" '. + [{
    tag_name: $t, draft: $dr, published_at: (if $dr then null else $at end), assets: [
      {id: ($d + "1" | tonumber), name: $z, size: 1395212144, browser_download_url: ($b + "/" + $z)},
      {id: ($d + "2" | tonumber), name: "installer_data.json", size: 400, browser_download_url: ($b + "/installer_data.json")},
      {id: ($d + "3" | tonumber), name: "platform.sha256", size: 90, browser_download_url: ($b + "/platform.sha256")}]}]' \
    "$fix/releases.json" >"$fix/r.tmp"
  mv "$fix/r.tmp" "$fix/releases.json"
}

# point_site TAG: the page currently points at TAG's zip.
point_site() { jq -n --arg u "$(url "$1")" '{os_list: [{name: "Safyre OS", package: $u}]}' >"$SAFYRE_SITE/installer_data.json"; }
site_pkg() { jq -r '.os_list[0].package' "$SAFYRE_SITE/installer_data.json"; }
url() { echo "https://github.com/$repo/releases/download/$1/Safyre-OS-${1#mac-}-mac.zip"; }
empty_site() { [ "$(jq -c . "$SAFYRE_SITE/installer_data.json")" = '{"os_list":[]}' ]; }

# ---- publish ----------------------------------------------------------------

@test "publish: draft is published (not Latest) and the page points at its zip" {
  mkrel mac-20261219 true "" "p1"
  run "$root/scripts/mac-publish.sh" mac-20261219
  echo "$output"
  [ "$status" -eq 0 ]
  grep -qx "gh release edit mac-20261219 --repo $repo --draft=false --latest=false" "$LOG"
  [ "$(site_pkg)" = "$(url mac-20261219)" ]
  # The release's own entry (its partition sizes) is what gets written.
  [ "$(jq -r '.os_list[0].partitions[0].size' "$SAFYRE_SITE/installer_data.json")" = 20261219B ]
  grep -q "curl -sSIL --max-time 60 $(url mac-20261219)" "$LOG"
}

@test "publish: an absolute package URL as built is kept" {
  mkrel mac-20261219 false 2026-12-19T10:00:00Z "p1" "$(url mac-20261219)"
  run "$root/scripts/mac-publish.sh" mac-20261219
  [ "$status" -eq 0 ]
  [ "$(site_pkg)" = "$(url mac-20261219)" ]
  ! grep -q "release edit" "$LOG"
}

@test "publish: refuses when HEAD is not 200, page unchanged" {
  mkrel mac-20261219 true "" "p1"
  HEAD_STATUS=404 run "$root/scripts/mac-publish.sh" mac-20261219
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"status 404, not 200"* ]]
  empty_site
}

@test "publish: refuses without a Content-Length" {
  mkrel mac-20261219 true "" "p1"
  HEAD_LEN=none run "$root/scripts/mac-publish.sh" mac-20261219
  [ "$status" -eq 1 ]
  [[ $output == *"no Content-Length"* ]]
  empty_site
}

@test "publish: refuses when Content-Length is not the asset's size" {
  mkrel mac-20261219 true "" "p1"
  HEAD_LEN=1234 run "$root/scripts/mac-publish.sh" mac-20261219
  [ "$status" -eq 1 ]
  [[ $output == *"Content-Length 1234, the asset is 1395212144 bytes"* ]]
  empty_site
}

@test "publish: refuses when the built JSON names another zip" {
  mkrel mac-20261219 true "" "p1" "https://example.com/Other.zip"
  run "$root/scripts/mac-publish.sh" mac-20261219
  [ "$status" -eq 1 ]
  [[ $output == *"names 'https://example.com/Other.zip'"* ]]
  empty_site
}

@test "publish: unknown tag and bad tag names are refused" {
  run "$root/scripts/mac-publish.sh" mac-20261219
  [ "$status" -eq 1 ]
  [[ $output == *"no release mac-20261219"* ]]
  run "$root/scripts/mac-publish.sh" iso-20261219
  [ "$status" -eq 2 ]
}

# ---- rollback ---------------------------------------------------------------

@test "rollback: rewrites only the JSON, to the given tag's own entry" {
  mkrel mac-20261212 false 2026-12-12T10:00:00Z "p1"
  mkrel mac-20261219 false 2026-12-19T10:00:00Z "p1"
  "$root/scripts/mac-publish.sh" mac-20261219
  [ "$(site_pkg)" = "$(url mac-20261219)" ]
  : >"$LOG"
  run "$root/scripts/mac-rollback.sh" mac-20261212
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(site_pkg)" = "$(url mac-20261212)" ]
  [ "$(jq -r '.os_list[0].partitions[0].size' "$SAFYRE_SITE/installer_data.json")" = 20261212B ]
  ! grep -q "release edit" "$LOG"
  [ "$(ls "$SAFYRE_SITE")" = installer_data.json ]
}

@test "rollback: refuses a draft" {
  mkrel mac-20261219 true "" "p1"
  run "$root/scripts/mac-rollback.sh" mac-20261219
  [ "$status" -eq 1 ]
  [[ $output == *"is a draft"* ]]
  ! grep -q "release edit" "$LOG"
  empty_site
}

@test "rollback: refuses when the old zip is gone (HEAD 404)" {
  mkrel mac-20261212 false 2026-12-12T10:00:00Z "p1"
  HEAD_STATUS=404 run "$root/scripts/mac-rollback.sh" mac-20261212
  [ "$status" -eq 1 ]
  empty_site
}

# ---- --auto (weekly scheduled builds) --------------------------------------

@test "auto: no published Mac release yet -> stays a draft" {
  mkrel mac-20261219 true "" "p1"
  run "$root/scripts/mac-publish.sh" --auto mac-20261219
  [ "$status" -eq 0 ]
  [[ $output == *"stays a draft"* ]]
  ! grep -q "release edit" "$LOG"
  empty_site
}

@test "auto: platform changed -> stays a draft" {
  mkrel mac-20261212 false 2026-12-12T10:00:00Z "fedora-release 45"
  mkrel mac-20261219 true "" "fedora-release 46"
  point_site mac-20261212
  run "$root/scripts/mac-publish.sh" --auto mac-20261219
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"Platform changed since mac-20261212"* ]]
  ! grep -q "release edit" "$LOG"
  [ "$(site_pkg)" = "$(url mac-20261212)" ]
}

@test "auto: same platform as the last published -> published + page updated" {
  mkrel mac-20261205 false 2026-12-05T10:00:00Z "old"
  mkrel mac-20261212 false 2026-12-12T10:00:00Z "fedora-release 45"
  mkrel mac-20261219 true "" "fedora-release 45"
  point_site mac-20261212
  run "$root/scripts/mac-publish.sh" --auto mac-20261219
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"as mac-20261212: publishing"* ]]
  grep -q "release edit mac-20261219" "$LOG"
  [ "$(site_pkg)" = "$(url mac-20261219)" ]
}

@test "auto: same platform but HEAD fails -> page unchanged, exit 1" {
  mkrel mac-20261212 false 2026-12-12T10:00:00Z "fedora-release 45"
  mkrel mac-20261219 true "" "fedora-release 45"
  point_site mac-20261212
  HEAD_STATUS=403 run "$root/scripts/mac-publish.sh" --auto mac-20261219
  [ "$status" -eq 1 ]
  [ "$(site_pkg)" = "$(url mac-20261212)" ]
}

@test "auto: rollback active (page on an older release) -> stays a draft, rollback kept" {
  mkrel mac-20261205 false 2026-12-05T10:00:00Z "fedora-release 45"
  mkrel mac-20261212 false 2026-12-12T10:00:00Z "fedora-release 45"
  mkrel mac-20261219 true "" "fedora-release 45"
  point_site mac-20261205
  run "$root/scripts/mac-publish.sh" --auto mac-20261219
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"not the last published release mac-20261212 (rollback active?): mac-20261219 stays a draft"* ]]
  ! grep -q "release edit" "$LOG"
  [ "$(site_pkg)" = "$(url mac-20261205)" ]
}

@test "auto: page still empty but a release is published -> stays a draft" {
  mkrel mac-20261212 false 2026-12-12T10:00:00Z "fedora-release 45"
  mkrel mac-20261219 true "" "fedora-release 45"
  run "$root/scripts/mac-publish.sh" --auto mac-20261219
  [ "$status" -eq 0 ]
  [[ $output == *"stays a draft"* ]]
  ! grep -q "release edit" "$LOG"
  empty_site
}

# ---- --is-published (tag-push builds of published releases are skipped) ----

@test "is-published: published, draft, missing" {
  mkrel mac-20261212 false 2026-12-12T10:00:00Z "p"
  mkrel mac-20261219 true "" "p"
  run "$root/scripts/mac-publish.sh" --is-published mac-20261212
  [ "$status" -eq 0 ] && [ "$output" = published ]
  run "$root/scripts/mac-publish.sh" --is-published mac-20261219
  [ "$status" -eq 0 ] && [ "$output" = unpublished ]
  run "$root/scripts/mac-publish.sh" --is-published mac-20261226
  [ "$status" -eq 0 ] && [ "$output" = unpublished ]
  run "$root/scripts/mac-publish.sh" --is-published nope
  [ "$status" -eq 2 ]
}

@test "is-published: gh failure is an error, not 'unpublished'" {
  printf '#!/bin/sh\nexit 1\n' >"$BATS_TEST_TMPDIR/bin/gh"
  run "$root/scripts/mac-publish.sh" --is-published mac-20261212
  [ "$status" -ne 0 ]
  [[ $output != *unpublished* ]]
}

# ---- --check-site (before every Pages deploy) -------------------------------

@test "check-site: empty list fails, a downloadable package passes, 404 fails" {
  run "$root/scripts/mac-publish.sh" --check-site
  [ "$status" -eq 1 ]
  [[ $output == *"no entries"* ]]
  jq -n --arg u "$(url mac-20261212)" '{os_list: [{name: "Safyre OS", package: $u}]}' >"$SAFYRE_SITE/installer_data.json"
  run "$root/scripts/mac-publish.sh" --check-site
  [ "$status" -eq 0 ]
  HEAD_STATUS=404 run "$root/scripts/mac-publish.sh" --check-site
  [ "$status" -eq 1 ]
}

@test "check-site: the committed site/installer_data.json is valid" {
  jq -e '.os_list | type == "array"' "$root/site/installer_data.json"
}

# ---- bootstrap (site/install) -----------------------------------------------
# Vendored: images/mac/upstream/bootstrap-prod.sh =
# https://github.com/AsahiLinux/asahi-installer/blob/ba24e80b74ad292a1008f4e2032fadd4707543fc/scripts/bootstrap-prod.sh
upstream_commit=ba24e80b74ad292a1008f4e2032fadd4707543fc

# Allowed changes (owner decision 2026-12-12, review I3: Safyre-only
# bootstrap): INSTALLER_DATA (our Pages JSON), INSTALLER_DATA_ALT (our JSON on
# main via raw.githubusercontent.com, so a Pages failure never shows Asahi's OS
# menu) and REPORT/REPORT_TAG blanked (asahi-installer's reporting.report()
# returns before the "Help us improve Asahi Linux!" prompt when either is
# empty, so nothing goes to stats.asahilinux.org). Nothing else may differ.
@test "bootstrap: differs from Asahi's bootstrap-prod.sh only in INSTALLER_DATA, _ALT and REPORT*" {
  run diff "$root/images/mac/upstream/bootstrap-prod.sh" "$root/site/install"
  echo "$output"
  [ "$status" -eq 1 ]
  [ "$output" = "26,27c26,27
<     export INSTALLER_DATA=https://github.com/AsahiLinux/asahi-installer-data/raw/prod/data/installer_data.json
<     export INSTALLER_DATA_ALT=https://alx.sh/installer_data.json
---
>     export INSTALLER_DATA=https://jbirkett831.github.io/safyre-os/installer_data.json
>     export INSTALLER_DATA_ALT=https://raw.githubusercontent.com/JBirkett831/safyre-os/main/site/installer_data.json
29,30c29,30
<     export REPORT=https://stats.asahilinux.org/report
<     export REPORT_TAG=alx-prod
---
>     export REPORT=
>     export REPORT_TAG=" ]
  sh -n "$root/site/install"
  ! grep -qE 'alx\.sh|stats\.asahilinux|asahi-installer-data' "$root/site/install"
}

@test "bootstrap: INSTALLER_DATA_ALT is the main-branch copy the publish job commits" {
  alt=$(sed -n 's/^ *export INSTALLER_DATA_ALT=//p' "$root/site/install")
  [ "$alt" = "https://raw.githubusercontent.com/$repo/main/site/installer_data.json" ]
  # Both bootstrap URLs end in installer_data.json (curl -O saves by name).
  [ "${alt##*/}" = installer_data.json ]
  # The publish job (schedule = default branch main) commits exactly that file,
  # and mac-publish.sh writes it there by default.
  wf=$root/.github/workflows/mac-image.yml
  grep -q "git commit .* -- site/installer_data.json" "$wf"
  grep -q "git push" "$wf"
  grep -q "if: github.event_name == 'schedule'" "$wf"
  grep -q 'site=${SAFYRE_SITE:-$here/../site}' "$root/scripts/mac-publish.sh"
  [ -f "$root/site/installer_data.json" ]
  git -C "$root" ls-files --error-unmatch site/installer_data.json >/dev/null
}

@test "bootstrap: vendored copy is upstream's at the recorded commit (SAFYRE_NET_TESTS=1)" {
  [ "${SAFYRE_NET_TESTS:-0}" = 1 ] || skip "network test (SAFYRE_NET_TESTS=1)"
  command -v curl >/dev/null || skip "no curl"
  PATH=${PATH#"$BATS_TEST_TMPDIR/bin:"}
  curl -fsSL "https://raw.githubusercontent.com/AsahiLinux/asahi-installer/$upstream_commit/scripts/bootstrap-prod.sh" >"$BATS_TEST_TMPDIR/up.sh"
  cmp "$BATS_TEST_TMPDIR/up.sh" "$root/images/mac/upstream/bootstrap-prod.sh"
}

@test "bootstrap: upstream URL + commit recorded in images/mac/README.md" {
  grep -q "asahi-installer.*$upstream_commit" "$root/images/mac/README.md"
}

# ---- the page --------------------------------------------------------------

@test "page: install line, preview note, built on Fedora Asahi Remix, Safyre issues" {
  p=$root/site/index.html
  grep -qF 'curl -L https://jbirkett831.github.io/safyre-os/install | sh' "$p"
  grep -qF 'Preview: tested in a virtual machine only.' "$p"
  grep -qF 'built on Fedora Asahi Remix' "$p"
  grep -qF 'https://github.com/JBirkett831/safyre-os/issues' "$p"
  ! grep -qiE 'supported by (the )?asahi|asahi[- ]supported|official asahi' "$p"
}

# ---- platform manifest ------------------------------------------------------

@test "platform-hash: changes with platform bits and the Fedora release, not with the app list" {
  cp -a "$root/images/mac" "$BATS_TEST_TMPDIR/mac"
  rm -f "$BATS_TEST_TMPDIR/mac/safyre-packages.xml"
  h=$BATS_TEST_TMPDIR/mac/platform-hash.sh
  a=$("$h")
  [[ $a == "fedora-release 45"* ]]
  [ "$("$h")" = "$a" ]
  echo '<!-- x -->' >"$BATS_TEST_TMPDIR/mac/safyre-packages.xml"
  echo '<!-- x -->' >>"$BATS_TEST_TMPDIR/mac/components/safyre.xml"
  [ "$("$h")" = "$a" ]
  echo '<!-- x -->' >>"$BATS_TEST_TMPDIR/mac/components/boot.xml"
  b=$("$h")
  [ "$b" != "$a" ]
  sed -i 's:<release-version>45<:<release-version>46<:' "$BATS_TEST_TMPDIR/mac/config.xml"
  [[ $("$h") == "fedora-release 46"* ]]
  echo x >>"$BATS_TEST_TMPDIR/mac/root/usr/libexec/safyre-root-uuid"
  sed -i 's:<release-version>46<:<release-version>45<:' "$BATS_TEST_TMPDIR/mac/config.xml"
  [ "$("$h")" != "$b" ]
}
