#!/usr/bin/env bats
# The Safyre packages that require each other at %{version}-%{release} must
# share one Version and Release, or dnf can't install them together.

@test "lockstep packages share Version and Release" {
  root="$BATS_TEST_DIRNAME/../.."
  run bash -c "for p in safyre-session safyre-theme safyre-branding safyre-plymouth-theme safyre-desktop safyre-greeter; do grep -E '^(Version|Release):' \"$root/packages/\$p/\$p.spec\" | tr -s ' ' | tr '\n' ' '; echo; done | sort -u"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(echo "$output" | wc -l)" -eq 1 ]
}
