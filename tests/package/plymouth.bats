#!/usr/bin/env bats
# safyre-plymouth-theme: the boot splash.

setup() {
  load ../helpers/package
  THEME=/usr/share/plymouth/themes/safyre
}

@test "theme is listed" {
  run plymouth-set-default-theme --list
  [ "$status" -eq 0 ]
  [[ "$output" == *safyre* ]]
}

@test "images are PNGs" {
  for img in drop.png ring.png bead.png; do
    [ -f "$THEME/$img" ]
    file "$THEME/$img" | grep -q 'PNG image data'
  done
}

@test "theme uses the script plugin" {
  grep -qx 'ModuleName=script' "$THEME/safyre.plymouth"
}

@test "script defines refresh and password callbacks" {
  grep -q 'Plymouth.SetRefreshFunction' "$THEME/safyre.script"
  grep -q 'Plymouth.SetDisplayPasswordFunction' "$THEME/safyre.script"
}

@test "package does not make itself the default theme" {
  run plymouth-set-default-theme
  [ "$output" != "safyre" ]
}

@test "no file owned by another package" {
  assert_only_owned_by safyre-plymouth-theme
}
