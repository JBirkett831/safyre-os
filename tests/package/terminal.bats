#!/usr/bin/env bats
# safyre-terminal: kitty with Safyre's look and the drop fit.

setup() {
  load ../helpers/package
}

@test "safyre-terminal is installed and finds its config under /usr/share" {
  [ -x /usr/bin/safyre-terminal ]
  for f in safyre.conf dropfit.py drop_watcher.py drop_fit.py; do
    [ -f "/usr/share/safyre-terminal/$f" ]
  done
}

@test "the launcher runs kitty as its own app with Safyre's config and watcher" {
  # A stand-in kitty that prints its arguments instead of opening a window.
  fake="$BATS_TEST_TMPDIR/kitty"
  printf '#!/bin/sh\nprintf "%%s\\n" "$@"\n' > "$fake"
  chmod +x "$fake"
  run env SAFYRE_TERMINAL_KITTY="$fake" HOME="$BATS_TEST_TMPDIR" safyre-terminal
  [ "$status" -eq 0 ]
  [[ "$output" == *"--class"*"safyre-terminal"* ]]
  [[ "$output" == *"/share/safyre-terminal/safyre.conf"* ]]
  [[ "$output" == *"/share/safyre-terminal/drop_watcher.py"* ]]
}

@test "the desktop entry is valid and opens safyre-terminal" {
  desktop-file-validate /usr/share/applications/safyre-terminal.desktop
  grep -qx 'Exec=safyre-terminal' /usr/share/applications/safyre-terminal.desktop
}

@test "safyre-terminal overwrites no Fedora file" {
  assert_only_owned_by safyre-terminal
}
