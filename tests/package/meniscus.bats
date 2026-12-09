#!/usr/bin/env bats
# meniscus: Safyre's compositor, built from source with bundled crates.

setup() {
  load ../helpers/package
}

@test "meniscus is installed and answers --help" {
  [ -x /usr/bin/meniscus ]
  run meniscus --help
  # --help prints the usage and exits 2 (no backend started).
  [ "$status" -eq 2 ]
  [[ "$output" == *"--backend winit|tty"* ]]
}

@test "meniscus has the login screen mode (--greeter)" {
  run meniscus --help
  [ "$status" -eq 2 ]
  [[ "$output" == *"--greeter"* ]]
}

@test "without a GPU it fails cleanly instead of crashing" {
  # No GPU in the container: the offscreen backend must fail cleanly, not crash.
  run meniscus --backend offscreen --scene one --out /tmp/x.png
  [ "$status" -ne 0 ]
  [[ "$output" != *"panicked"* ]]
  [[ "$output" != *"crashed"* ]]
}

@test "the fonts and cursors it draws with are installed" {
  [ -f /usr/share/fonts/rsms-inter-fonts/Inter-Regular.ttf ]
  [ -d /usr/share/icons/Adwaita/cursors ]
}

@test "bundled crate licences are shipped" {
  [ -f /usr/share/licenses/meniscus/LICENSE.dependencies ]
}

@test "no file owned by another package" {
  assert_only_owned_by meniscus
}

@test "Print takes screenshots: listed, and the notice tool is there" {
  run meniscus --list-bindings
  [ "$status" -eq 0 ]
  [[ "$output" == *$'Print\tTake a screenshot of the screen'* ]]
  [[ "$output" == *$'Alt+Print\tTake a screenshot of the drop'* ]]
  rpm -q --requires meniscus | grep -qx libnotify
  [ -x /usr/bin/notify-send ]
}
