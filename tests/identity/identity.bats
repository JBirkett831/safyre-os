#!/usr/bin/env bats
# Upgrade paths of safyre-release-identity (see `make test-identity`).
# Runs as root in a throwaway Fedora Asahi Remix container that has Asahi's
# basic identity, like the Mac. tests/in-container.sh built the repos in
# /work/repos; the tests enable them one by one and run in file order, sharing
# the container. Only Fedora's dnf defaults are used.

bats_require_minimum_version 1.5.0

setup() {
  # shellcheck source=/dev/null
  . /work/packages/safyre-release-identity/upstream.env
  # START_VR (Asahi as installed) and NEXT_VR (the fake bump) come from
  # tests/in-container.sh.
  : "${START_VR:?}" "${NEXT_VR:?}"
}

# add_repo <name>: enables /work/repos/<name>.
add_repo() {
  printf '[%s]\nname=%s\nbaseurl=file:///work/repos/%s\ngpgcheck=0\n' "$1" "$1" "$1" \
    >"/etc/yum.repos.d/$1.repo"
}

os_name() { (. /etc/os-release && printf '%s\n' "$NAME"); }

assert_safyre() {
  rpm -q safyre-release-identity
  run rpm -q "$UPSTREAM_IDENTITY"
  [ "$status" -ne 0 ]
  [ "$(os_name)" = "Safyre OS" ]
}

@test "start: Asahi's basic identity at the release-common version" {
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$UPSTREAM_IDENTITY")" = "$START_VR" ]
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$UPSTREAM_COMMON")" = "$START_VR" ]
  [ "$(os_name)" != "Safyre OS" ]
}

@test "(a) upgrade alone keeps basic (vendor policy); swap moves it" {
  # Fedora's allow_vendor_change=False stops dnf replacing Asahi's package
  # (vendor "Fedora Copr - group @asahi") with ours through Obsoletes.
  add_repo safyre-local
  run dnf -y upgrade
  echo "$output"
  [ "$status" -eq 0 ]
  rpm -q "$UPSTREAM_IDENTITY"
  run rpm -q safyre-release-identity
  [ "$status" -ne 0 ]
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$UPSTREAM_COMMON")" = "$START_VR" ]
  [ "$(os_name)" != "Safyre OS" ]
}

@test "(a2) swap moves basic to Safyre (the install.sh way)" {
  run dnf -y swap "$UPSTREAM_IDENTITY" safyre-release-identity
  echo "$output"
  [ "$status" -eq 0 ]
  assert_safyre
}

@test "(b) Asahi bump without ours holds back" {
  add_repo asahi-bump
  run dnf -y upgrade
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$UPSTREAM_COMMON")" = "$START_VR" ]
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' safyre-release-identity)" = "$START_VR.s1" ]
  assert_safyre
  [ "$(rpm -q --qf '%{VERSION}' safyre-test-dummy)" = 2 ]
}

@test "(b-pk) same through PackageKit" {
  # Back to dummy 1, so PackageKit has an update it must install.
  run dnf -y downgrade safyre-test-dummy
  [ "$status" -eq 0 ]
  [ "$(rpm -q --qf '%{VERSION}' safyre-test-dummy)" = 1 ]
  mkdir -p /run/dbus
  # Closed fds: bats waits for anything holding its output (fd 3) open.
  [ -S /run/dbus/system_bus_socket ] || dbus-daemon --system --fork >/dev/null 2>&1 3>&-
  run pkcon -p refresh force
  echo "$output"
  [ "$status" -eq 0 ]
  run pkcon -p get-updates
  echo "$output"
  run pkcon -p -y update
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$UPSTREAM_COMMON")" = "$START_VR" ]
  assert_safyre
  [ "$(rpm -q --qf '%{VERSION}' safyre-test-dummy)" = 2 ]
}

@test "(c) our rebuild for the next release arrives" {
  add_repo safyre-bump
  run dnf -y upgrade
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$UPSTREAM_COMMON")" = "$NEXT_VR" ]
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' safyre-release-identity)" = "$NEXT_VR.s1" ]
  assert_safyre
}

@test "swap back to basic works" {
  # Name the version: by name alone dnf picks our package instead (it
  # obsoletes basic), reinstalls it and exits 0 without swapping.
  run dnf -y swap safyre-release-identity "$UPSTREAM_IDENTITY-$NEXT_VR"
  echo "$output"
  [ "$status" -eq 0 ]
  run rpm -q safyre-release-identity
  [ "$status" -ne 0 ]
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$UPSTREAM_IDENTITY")" = "$NEXT_VR" ]
  [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$UPSTREAM_COMMON")" = "$NEXT_VR" ]
  [ "$(os_name)" != "Safyre OS" ]
  [[ "$(os_name)" == Fedora* ]]
}
