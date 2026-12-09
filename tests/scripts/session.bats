#!/usr/bin/env bats
# safyre-session wrapper: sets the theme environment, runs meniscus (or niri
# with --niri), cleans up.

NAMES='XDG_CONFIG_DIRS DCONF_PROFILE QT_QPA_PLATFORMTHEME XCURSOR_THEME XCURSOR_SIZE NIRI_CONFIG'

setup() {
  load ../helpers/stubs
  stubs_init
  WRAPPER="$BATS_TEST_DIRNAME/../../scripts/session/safyre-session"
  export SAFYRE_SESSION_ENV="$BATS_TEST_TMPDIR/session.env"
  cat >"$SAFYRE_SESSION_ENV" <<'ENV'
# comment lines and blank lines are skipped

XDG_CONFIG_DIRS=/usr/share/safyre/xdg:/etc/xdg
DCONF_PROFILE=safyre
QT_QPA_PLATFORMTHEME=gtk3
XCURSOR_THEME=Adwaita
XCURSOR_SIZE=24
ENV
  stub systemctl 0
  stub dbus-update-activation-environment 0
  # niri-session records the environment it was started with.
  stub_script niri-session 'env >"$STUB_BIN/../niri-env"'
}

@test "--niri imports exactly the six names into systemd and D-Bus" {
  run "$WRAPPER" --niri
  [ "$status" -eq 0 ]
  assert_called "systemctl --user import-environment $NAMES"
  assert_called "dbus-update-activation-environment --systemd $NAMES"
}

@test "niri-session runs after the import, with the theme environment" {
  run "$WRAPPER" --niri
  assert_call_order "systemctl --user import-environment" "niri-session"
  assert_call_order "dbus-update-activation-environment" "niri-session"
  grep -qx 'NIRI_CONFIG=/usr/share/safyre/niri/config.kdl' "$BATS_TEST_TMPDIR/niri-env"
  grep -qx 'DCONF_PROFILE=safyre' "$BATS_TEST_TMPDIR/niri-env"
  grep -qx 'XDG_CONFIG_DIRS=/usr/share/safyre/xdg:/etc/xdg' "$BATS_TEST_TMPDIR/niri-env"
}

@test "unsets the same six names after niri-session returns" {
  run "$WRAPPER" --niri
  assert_call_order "niri-session" "systemctl --user unset-environment $NAMES"
}

@test "unsets even when niri-session fails, and passes its exit code on" {
  stub_script niri-session 'exit 1'
  run "$WRAPPER" --niri
  [ "$status" -eq 1 ]
  assert_call_order "niri-session" "systemctl --user unset-environment $NAMES"
}

@test "refuses a malformed env file without starting niri" {
  printf 'not a valid line\n' >>"$SAFYRE_SESSION_ENV"
  run "$WRAPPER" --niri
  [ "$status" -ne 0 ]
  refute_called "niri-session"
}

@test "with no option it runs meniscus on the screen as the session, with the theme" {
  stub_script meniscus 'printf "%s\n" "$@" >"$STUB_BIN/../meniscus-args"; env >"$STUB_BIN/../meniscus-env"'
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  refute_called "niri-session"
  [ "$(cat "$BATS_TEST_TMPDIR/meniscus-args")" = "$(printf '%s\n' --backend tty --session)" ]
  grep -qx 'DCONF_PROFILE=safyre' "$BATS_TEST_TMPDIR/meniscus-env"
  ! grep -q '^NIRI_CONFIG=' "$BATS_TEST_TMPDIR/meniscus-env"
  five='XDG_CONFIG_DIRS DCONF_PROFILE QT_QPA_PLATFORMTHEME XCURSOR_THEME XCURSOR_SIZE'
  assert_called "systemctl --user import-environment $five"
  assert_call_order "meniscus" "systemctl --user unset-environment $five"
}

@test "meniscus's exit code is passed on" {
  stub_script meniscus 'exit 3'
  run "$WRAPPER"
  [ "$status" -eq 3 ]
}

@test "--meniscus (the old preview session's option) still runs meniscus" {
  stub_script meniscus 'exit 0'
  run "$WRAPPER" --meniscus
  [ "$status" -eq 0 ]
  assert_called "meniscus --backend tty --session"
  refute_called "niri-session"
}

@test "an unknown option starts nothing" {
  run "$WRAPPER" --bogus
  [ "$status" -eq 2 ]
  refute_called "niri-session"
  refute_called "systemctl"
}
