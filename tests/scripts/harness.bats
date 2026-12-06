#!/usr/bin/env bats
# Checks the test helpers themselves: fake commands record how they were called.

setup() {
  load ../helpers/stubs
  stubs_init
}

@test "stub logs calls" {
  stub dnf 0
  dnf install x
  assert_called 'dnf install x'
}

@test "stub returns the given exit code and output" {
  stub uname 0 'aarch64'
  run uname -m
  [ "$status" -eq 0 ]
  [ "$output" = "aarch64" ]
  stub false-cmd 7
  run false-cmd
  [ "$status" -eq 7 ]
}

@test "refute_called fails when called" {
  stub dnf 0
  dnf install x
  run refute_called 'dnf install'
  [ "$status" -ne 0 ]
  run refute_called 'flatpak'
  [ "$status" -eq 0 ]
}

@test "assert_called fails when not called" {
  stub dnf 0
  run assert_called 'dnf install x'
  [ "$status" -ne 0 ]
}

@test "prefix match stops at a word boundary" {
  stub systemctl 0
  systemctl enable greetd.service
  assert_called 'systemctl enable'
  run assert_called 'systemctl ena'
  [ "$status" -ne 0 ]
}

@test "stub_script runs custom logic per call" {
  stub_script dnf 'if [ "$1" = install ]; then exit 1; fi'
  run dnf install x
  [ "$status" -eq 1 ]
  run dnf copr enable y
  [ "$status" -eq 0 ]
  assert_called 'dnf install x'
  assert_called 'dnf copr enable y'
}

@test "assert_call_order checks sequence" {
  stub a 0
  stub b 0
  a 1
  b 2
  assert_call_order 'a 1' 'b 2'
  run assert_call_order 'b 2' 'a 1'
  [ "$status" -ne 0 ]
}
