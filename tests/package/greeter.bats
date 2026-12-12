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

@test "greeter command is safyre-greeter (meniscus, ReGreet as fallback)" {
  run python3 -c 'import tomllib,sys;print(tomllib.load(open(sys.argv[1],"rb"))["default_session"]["command"])' "$CONFIG"
  [ "$output" = "/usr/bin/safyre-greeter" ]
  [ -x /usr/bin/safyre-greeter ]
  run safyre-greeter --check
  echo "$output"
  [ "$status" -eq 0 ]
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

@test "safyre-greeter wrapper is installed and the ReGreet fallback is ready" {
  [ -x /usr/bin/safyre-greeter ]
  run safyre-greeter --check
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"ReGreet fallback ready"* ]]
}

@test "safyre-greeter's state and log folders belong to greetd, mode 750" {
  for d in /var/lib/safyre-greeter /var/log/safyre-greeter; do
    [ "$(stat -c '%U:%G %a' "$d")" = "greetd:greetd 750" ]
  done
}

@test "safyre-greeter SELinux labels are loaded" {
  run bash -c 'semodule -l | grep -qx safyre-greeter'
  [ "$status" -eq 0 ]
  run matchpathcon -n /var/lib/safyre-greeter/state.toml
  [[ "$output" == *":xdm_var_lib_t:"* ]]
  run matchpathcon -n /var/log/safyre-greeter/meniscus/meniscus.log
  [[ "$output" == *":xdm_log_t:"* ]]
}

@test "logger comes from util-linux-core" {
  [ "$(rpm -qf --qf '%{NAME}' "$(command -v logger)")" = util-linux-core ]
  rpm -q --requires safyre-greeter | grep -qx util-linux-core
}

@test "safyre-greeter needs a meniscus with the login screen" {
  run bash -c "rpm -q --requires safyre-greeter | grep '^meniscus '"
  echo "$output"
  [ "$output" = "meniscus >= 0.1.0-0.34" ]
}

@test "first-start setup socket is installed and preset-enabled" {
  [ -f /usr/lib/systemd/system/safyre-setup.socket ]
  [ -f /usr/lib/systemd/system/safyre-setup.service ]
  grep -qx 'enable safyre-setup.socket' /usr/lib/systemd/system-preset/80-safyre-setup.preset
  run systemctl is-enabled safyre-setup.socket
  echo "$output"
  [ "$output" = "enabled" ]
  run systemd-analyze verify --man=no safyre-setup.socket safyre-setup.service
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "setup socket is /run/safyre/setup.sock, mode 0660, group greetd" {
  unit=/usr/lib/systemd/system/safyre-setup.socket
  grep -qx 'ListenStream=/run/safyre/setup.sock' "$unit"
  grep -qx 'SocketUser=root' "$unit"
  grep -qx 'SocketGroup=greetd' "$unit"
  grep -qx 'SocketMode=0660' "$unit"
  grep -qx 'Accept=no' "$unit"
  getent group greetd
}

@test "setup helper is at /usr/libexec/safyre-setup-helper and only runs from its socket" {
  [ -x /usr/libexec/safyre-setup-helper ]
  [ "$(rpm -qf --qf '%{NAME}' /usr/libexec/safyre-setup-helper)" = meniscus ]
  grep -qx 'ExecStart=/usr/libexec/safyre-setup-helper' /usr/lib/systemd/system/safyre-setup.service
  # Without systemd's socket (LISTEN_FDS) it refuses to start and does nothing.
  run /usr/libexec/safyre-setup-helper
  echo "$output"
  [ "$status" -eq 1 ]
  [[ "$output" == *"safyre-setup.socket"* ]]
}

@test "setup SELinux rules are loaded" {
  run bash -c 'semodule -l | grep -qx safyre-setup'
  [ "$status" -eq 0 ]
}
