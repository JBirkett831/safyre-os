#!/usr/bin/env bats
# safyre-release-identity: the os-release rewrite and the source fetcher.

DIR="$BATS_TEST_DIRNAME/../../packages/safyre-release-identity"
FIXTURE="$BATS_TEST_DIRNAME/fixtures/asahi-os-release"

@test "make-os-release sets the visible name" {
  run "$DIR/make-os-release.sh" "$FIXTURE"
  [ "$status" -eq 0 ]
  for l in 'NAME="Safyre OS"' 'PRETTY_NAME="Safyre OS"' 'LOGO=safyre-logo-icon' \
    'DEFAULT_HOSTNAME="safyre"' 'ANSI_COLOR="0;38;2;255;255;255"' \
    'HOME_URL="https://github.com/JBirkett831/safyre-os"' \
    'DOCUMENTATION_URL="https://github.com/JBirkett831/safyre-os"' \
    'SUPPORT_URL="https://github.com/JBirkett831/safyre-os"' \
    'BUG_REPORT_URL="https://github.com/JBirkett831/safyre-os/issues"'; do
    echo "$output" | grep -qxF "$l" || { echo "missing: $l"; return 1; }
  done
}

@test "make-os-release keeps hidden fields" {
  run "$DIR/make-os-release.sh" "$FIXTURE"
  [ "$status" -eq 0 ]
  want=$(grep -E '^(ID|ID_LIKE|VERSION_ID|CPE_NAME|RELEASE_TYPE|REDHAT_[A-Z_]*)=' "$FIXTURE")
  [ -n "$want" ]
  while IFS= read -r l; do
    echo "$output" | grep -qxF "$l" || { echo "missing: $l"; return 1; }
  done <<<"$want"
}

@test "make-os-release drops VERSION and VERSION_CODENAME" {
  run "$DIR/make-os-release.sh" "$FIXTURE"
  [ "$status" -eq 0 ]
  if echo "$output" | grep -q '^VERSION='; then return 1; fi
  if echo "$output" | grep -q '^VERSION_CODENAME='; then return 1; fi
}

@test "no visible line mentions Fedora" {
  run "$DIR/make-os-release.sh" "$FIXTURE"
  [ "$status" -eq 0 ]
  run grep -iE '^(NAME|PRETTY_NAME|VERSION|LOGO|[A-Z_]*_URL)=.*fedora' <<<"$output"
  [ -z "$output" ]
}

@test "make-os-release carries unknown new fields" {
  cp "$FIXTURE" "$BATS_TEST_TMPDIR/os"
  echo 'FOO_BAR="x"' >>"$BATS_TEST_TMPDIR/os"
  run "$DIR/make-os-release.sh" "$BATS_TEST_TMPDIR/os"
  [ "$status" -eq 0 ]
  echo "$output" | grep -qxF 'FOO_BAR="x"'
}

@test "fetch-sources fails without network or rpm" {
  out="$BATS_TEST_TMPDIR/out"
  SAFYRE_IDENTITY_UPSTREAM_RPM=/nonexistent run "$DIR/fetch-sources.sh" "$out"
  [ "$status" -ne 0 ]
  [ ! -e "$out/upstream-vr" ]
  [ ! -e "$out/os-release" ]
}

@test "fedora flavour: fetch-sources builds os-release from fedora-release-identity-basic" {
  # SAFYRE_FEDORA_IDENTITY_RPM_DIR may point at a directory that already has
  # the rpm; otherwise it is downloaded from Fedora's updates repo.
  dir=${SAFYRE_FEDORA_IDENTITY_RPM_DIR:-$BATS_FILE_TMPDIR/rpm}
  if ! ls "$dir"/fedora-release-identity-basic-*.rpm >/dev/null 2>&1; then
    dnf download --repofrompath=f,https://dl.fedoraproject.org/pub/fedora/linux/updates/45/Everything/aarch64/ \
      --repo=f --destdir="$dir" fedora-release-identity-basic >&2
  fi
  rpm=$(ls "$dir"/fedora-release-identity-basic-*.rpm | head -n1)
  out="$BATS_TEST_TMPDIR/out"
  SAFYRE_IDENTITY_UPSTREAM_RPM=$rpm run "$BATS_TEST_DIRNAME/../../packages/safyre-release-identity-fedora/fetch-sources.sh" "$out"
  echo "$output"
  [ "$status" -eq 0 ]
  grep -qxF 'NAME="Safyre OS"' "$out/os-release"
  grep -qxF 'PRETTY_NAME="Safyre OS"' "$out/os-release"
  grep -qxF 'ID=fedora' "$out/os-release"
  [ "$(cat "$out/upstream-vr")" = "$(rpm -qp --qf '%{VERSION}-%{RELEASE}' "$rpm")" ]
}
