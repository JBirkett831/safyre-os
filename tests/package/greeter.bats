#!/usr/bin/env bats
# safyre-greeter: themed login screen (greetd + ReGreet in cage).

DROPIN=/usr/lib/systemd/system/greetd.service.d/safyre.conf
CONFIG=/usr/share/safyre/greetd/config.toml

setup() {
  load ../helpers/package
}

@test "drop-in overrides ExecStart" {
  run systemd-analyze verify --man=no greetd.service
  echo "$output"
  [ "$status" -eq 0 ]
  # An empty ExecStart= clears Fedora's, then the Safyre one follows.
  run grep -E '^ExecStart=' "$DROPIN"
  [ "${lines[0]}" = "ExecStart=" ]
  [ "${lines[1]}" = "ExecStart=/usr/bin/greetd --config $CONFIG" ]
  [ "${#lines[@]}" -eq 2 ]
}

@test "systemd sees the drop-in extending greetd.service" {
  # systemd-delta reads unit files directly, so no running systemd is needed.
  run systemd-delta --no-pager --type=extended
  echo "$output"
  [[ "$output" == *"greetd.service"*"$DROPIN"* ]]
}

@test "Fedora greetd config untouched" {
  run bash -c "rpm -V greetd | grep /etc/greetd/config.toml"
  [ -z "$output" ]
}

@test "greetd config parses" {
  python3 -c 'import tomllib,sys;tomllib.load(open(sys.argv[1],"rb"))' "$CONFIG"
}

@test "greeter runs as the greetd user" {
  run python3 -c 'import tomllib,sys;print(tomllib.load(open(sys.argv[1],"rb"))["default_session"]["user"])' "$CONFIG"
  [ "$output" = "greetd" ]
  getent passwd greetd
}

@test "greeter command runs ReGreet with Safyre's config and style" {
  run python3 -c 'import tomllib,sys;print(tomllib.load(open(sys.argv[1],"rb"))["default_session"]["command"])' "$CONFIG"
  [ "$output" = "dbus-run-session cage -s -mlast -d -- regreet --config /usr/share/safyre/regreet/regreet.toml --style /usr/share/safyre/regreet/regreet.css" ]
  command -v dbus-run-session cage regreet
}

@test "regreet config parses and uses the Safyre wallpaper" {
  run python3 -c 'import tomllib,sys;print(tomllib.load(open(sys.argv[1],"rb"))["background"]["path"])' /usr/share/safyre/regreet/regreet.toml
  [ "$status" -eq 0 ]
  [ "$output" = /usr/share/safyre/wallpaper.png ]
  [ -f /usr/share/safyre/wallpaper.png ]
  [ -f /usr/share/safyre/regreet/regreet.css ]
}

@test "Safyre and Plasma sessions are both listed" {
  # ReGreet lists every visible .desktop file in /usr/share/wayland-sessions.
  [ -f /usr/share/wayland-sessions/safyre.desktop ]
  [ -f /usr/share/wayland-sessions/plasma.desktop ]
  ! grep -qiE '^(Hidden|NoDisplay)=true' /usr/share/wayland-sessions/plasma.desktop
}

@test "package does not enable greetd" {
  run systemctl is-enabled greetd.service
  [ "$output" != "enabled" ]
}

@test "no file owned by another package" {
  assert_only_owned_by safyre-greeter
}
