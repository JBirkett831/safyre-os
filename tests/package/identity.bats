#!/usr/bin/env bats
# safyre-release-identity is for the Mac only: a PC install never gets it.

@test "PC untouched: safyre-release-identity is not installed" {
  run rpm -q safyre-release-identity
  [ "$status" -ne 0 ]
  ! grep -q '^NAME="Safyre OS"' /etc/os-release
}
