#!/usr/bin/env bats
# safyre-branding: wallpaper, logo and fastfetch config.

setup() {
  load ../helpers/package
}

@test "wallpaper is a 3840x2400 PNG" {
  run file /usr/share/safyre/wallpaper.png
  [ "$status" -eq 0 ]
  [[ "$output" == *"PNG image data"* ]]
  [[ "$output" == *"3840 x 2400"* ]]
}

@test "logo is an SVG" {
  run file /usr/share/safyre/logo.svg
  [[ "$output" == *"SVG"* ]]
}

@test "fastfetch shows Safyre" {
  run fastfetch -c /usr/share/safyre/fastfetch/config.jsonc --pipe
  [ "$status" -eq 0 ]
  [[ "$output" == *"Safyre"* ]]
}

@test "no file owned by another package" {
  assert_only_owned_by safyre-branding
}
