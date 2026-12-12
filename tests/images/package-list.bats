#!/usr/bin/env bats
# The live ISO and the Mac image share ONE Safyre app list
# (images/safyre-packages.xml, pulled in by kiwi's <include>). Resolve both
# descriptions the way kiwi does and compare.

setup() {
  I="$BATS_TEST_DIRNAME/../../images"
  command -v xmllint >/dev/null || skip "xmllint missing"
  resolve() { python3 -I "$BATS_TEST_DIRNAME/../helpers/kiwi-resolve.py" "$1"; }  # as kiwi's include step
  names() { # kind(package|ignore) type(image|bootstrap), reads XML on stdin
    xmllint --xpath "//packages[@type='$2']/$1/@name" - | grep -o 'name="[^"]*"' | cut -d'"' -f2 | sort -u
  }
  ISO=$(mktemp -d "$BATS_TEST_TMPDIR/iso.XXXX"); MAC=$(mktemp -d "$BATS_TEST_TMPDIR/mac.XXXX")
  resolve "$I/safyre-live.kiwi" >"$ISO/x"
  resolve "$I/mac/config.xml" >"$MAC/x"
  [ -s "$ISO/x" ] && [ -s "$MAC/x" ]
}

# Everything the shared file defines, from the resolved description.
shared() { names package image <"$1/x" | grep -Fxf <(grep -o '<package name="[^"]*"' "$I/safyre-packages.xml" | cut -d'"' -f2); }

@test "both descriptions contain the whole shared Safyre app list" {
  want=$(grep -o '<package name="[^"]*"' "$I/safyre-packages.xml" | cut -d'"' -f2 | sort -u)
  [ "$(echo "$want" | wc -l)" -ge 16 ]
  [ "$(shared "$ISO")" = "$want" ]
  [ "$(shared "$MAC")" = "$want" ]
}

@test "the Safyre app sets match (the only differences are identity and live/installer bits)" {
  safy() { names package image <"$1/x" | grep -E '^(safyre|safnet|saf3d|meniscus)' | grep -vE '^safyre-(release-identity|install)'; }
  [ "$(safy "$ISO")" = "$(safy "$MAC")" ]
}

@test "the apps are listed only in the shared file, not repeated per image" {
  ! grep -q '<package name="meniscus"' "$I/safyre-live.kiwi" "$I/mac/components/safyre.xml" "$I/mac/config.xml"
}

@test "Mac image: Asahi identity, no installer/live bits" {
  all=$( (names package image <"$MAC/x"; names package bootstrap <"$MAC/x") | sort -u)
  echo "$all" | grep -Fxq safyre-release-identity
  ! echo "$all" | grep -Fxq safyre-release-identity-fedora
  for p in safyre-install anaconda-core anaconda-tui anaconda-live livesys-scripts dracut-live rsync; do
    ! echo "$all" | grep -Fxq "$p"
  done
  ! echo "$all" | grep -Eq '^(plasma|kde)'
}

@test "ISO: Fedora identity, installer bits present" {
  all=$( (names package image <"$ISO/x"; names package bootstrap <"$ISO/x") | sort -u)
  echo "$all" | grep -Fxq safyre-release-identity-fedora
  ! echo "$all" | grep -Fxq safyre-release-identity
  echo "$all" | grep -Fxq safyre-install
}

@test "check-image.sh reads the shared list" {
  grep -q 'safyre-packages.xml' "$I/check-image.sh"
}
