#!/usr/bin/env bats
# safyre-greeter: the wrapper greetd runs. It starts meniscus as the login
# screen and falls back to ReGreet if meniscus fails. meniscus, logger and
# dbus-run-session are stubs here.

WRAPPER="$BATS_TEST_DIRNAME/../../scripts/session/safyre-greeter"
REGREET_LINE='dbus-run-session cage -s -mlast -d -- regreet --config /usr/share/safyre/regreet/regreet.toml --style /usr/share/safyre/regreet/regreet.css'

setup() {
  load ../helpers/stubs
  stubs_init
  stub dbus-run-session 0
  stub logger 0
  export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR"
  export SAFYRE_GREETER_MENISCUS="$STUB_BIN/meniscus"
  export SAFYRE_GREETER_READY_TIMEOUT=2
  export SAFYRE_GREETER_RETRY_WINDOW=60
  export SAFYRE_GREETER_STOP_GRACE=1
  export SAFYRE_GREETER_USE_REGREET="$BATS_TEST_TMPDIR/no-such-marker"
  export SAFYRE_GREETER_SETUP="$STUB_BIN/safyre-setup-helper"
  export SAFYRE_GREETER_XKB_CONF="$BATS_TEST_TMPDIR/no-such-keyboard.conf"
  unset XKB_DEFAULT_LAYOUT XKB_DEFAULT_VARIANT XKB_DEFAULT_OPTIONS XKB_DEFAULT_MODEL
  COUNT="$BATS_TEST_TMPDIR/runs"
  : >"$COUNT"
  # Shared stub prelude: find the FIFO after --ready, count the run.
  PRELUDE='
f=; while [ $# -gt 0 ]; do [ "$1" = --ready ] && f=$2; shift; done
echo run >>"'"$COUNT"'"
echo "XDG_STATE_HOME=$XDG_STATE_HOME" >>"$STUB_LOG"
hang() { trap "kill \$s 2>/dev/null; exit 0" TERM; sleep 30 >/dev/null 2>&1 </dev/null & s=$!; wait; }
'
}

teardown() {
  pkill -f "$STUB_BIN/meniscus" 2>/dev/null || true
}

runs() { wc -l <"$COUNT" | tr -d ' '; }

@test "a meniscus that is ready and starts a session: exit 0, no ReGreet" {
  stub_script meniscus "$PRELUDE"'echo ready >"$f"; echo started >"$f"; exit 0'
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  refute_called dbus-run-session
  [ "$(runs)" -eq 1 ]
}

@test "meniscus is started for the tty with --greeter, --ready and the log folder" {
  stub_script meniscus "$PRELUDE"'echo ready >"$f"; echo started >"$f"; exit 0'
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  assert_called "meniscus --backend tty --greeter --ready"
  assert_called "XDG_STATE_HOME=/var/log/safyre-greeter"
}

@test "never ready: killed after the timeout, then ReGreet" {
  stub_script meniscus "$PRELUDE"'hang'
  start=$SECONDS
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  [ $((SECONDS - start)) -lt 8 ]
  run pgrep -f "$STUB_BIN/meniscus"
  [ "$status" -ne 0 ]
  assert_called "$REGREET_LINE"
  assert_called "logger -t safyre-greeter"
}

@test "exits before ready (old meniscus, exit 2): ReGreet at once, meniscus run once" {
  stub_script meniscus "$PRELUDE"'exit 2'
  start=$SECONDS
  run "$WRAPPER"
  [ $((SECONDS - start)) -lt 2 ]
  [ "$(runs)" -eq 1 ]
  assert_called "$REGREET_LINE"
}

@test "the fallback keeps stderr (greetd sends it to the journal)" {
  stub_script meniscus "$PRELUDE"'exit 2'
  stub_script dbus-run-session 'echo FALLBACK-STDERR >&2'
  run "$WRAPPER"
  [[ "$output" == *FALLBACK-STDERR* ]]
}

@test "meniscus not installed: ReGreet" {
  export SAFYRE_GREETER_MENISCUS=/nonexistent/meniscus
  run "$WRAPPER"
  assert_called "$REGREET_LINE"
}

@test "crash after ready is retried once; a second crash within the window: ReGreet" {
  stub_script meniscus "$PRELUDE"'echo ready >"$f"; exit 1'
  run "$WRAPPER"
  [ "$(runs)" -eq 2 ]
  assert_called "$REGREET_LINE"
}

@test "crash after ready, then a good run: no ReGreet" {
  stub_script meniscus "$PRELUDE"'
if [ "$(wc -l <"'"$COUNT"'")" -eq 1 ]; then echo ready >"$f"; exit 1; fi
echo ready >"$f"; echo started >"$f"; exit 0'
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  [ "$(runs)" -eq 2 ]
  refute_called dbus-run-session
}

@test "started, then meniscus hangs: killed after the grace time, exit 0" {
  stub_script meniscus "$PRELUDE"'echo ready >"$f"; echo started >"$f"; trap "" TERM; sleep 30 >/dev/null 2>&1 </dev/null & wait'
  start=$SECONDS
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  [ $((SECONDS - start)) -lt 6 ]
  refute_called dbus-run-session
  run pgrep -f "$STUB_BIN/meniscus"
  [ "$status" -ne 0 ]
}

@test "the marker file forces ReGreet without starting meniscus" {
  touch "$SAFYRE_GREETER_USE_REGREET"
  stub_script meniscus "$PRELUDE"'exit 0'
  run "$WRAPPER"
  [ "$(runs)" -eq 0 ]
  refute_called meniscus
  assert_called "$REGREET_LINE"
}

@test "ReGreet runs with exactly today's command" {
  export SAFYRE_GREETER_MENISCUS=/nonexistent/meniscus
  run "$WRAPPER"
  assert_called "$REGREET_LINE"
}

@test "greetd stopping the wrapper stops meniscus too" {
  stub_script meniscus "$PRELUDE"'echo ready >"$f"; hang'
  "$WRAPPER" >/dev/null 2>&1 &
  pid=$!
  sleep 1
  pgrep -f "$STUB_BIN/meniscus"
  kill -TERM "$pid"
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    pgrep -f "$STUB_BIN/meniscus" >/dev/null || break
    sleep 0.2
  done
  run pgrep -f "$STUB_BIN/meniscus"
  [ "$status" -ne 0 ]
  wait "$pid"
  refute_called dbus-run-session
}

@test "--check passes when ReGreet's pieces exist and names what is missing" {
  for c in cage regreet; do stub "$c" 0; done
  d="$BATS_TEST_TMPDIR/regreet"
  mkdir -p "$d"
  export SAFYRE_GREETER_REGREET_DIR="$d"
  touch "$d/regreet.toml"
  run "$WRAPPER" --check
  [ "$status" -eq 1 ]
  [[ "$output" == "ReGreet fallback missing: "*regreet.css* ]]
  touch "$d/regreet.css"
  run "$WRAPPER" --check
  [ "$status" -eq 0 ]
  [ "$output" = "ReGreet fallback ready" ]
  # Hide the real cage too: only the stubs (minus cage) and basic tools.
  rm "$STUB_BIN/cage"
  PATH="$STUB_BIN:/nonexistent-bin" run /usr/bin/bash "$WRAPPER" --check
  [ "$status" -eq 1 ]
  [[ "$output" == "ReGreet fallback missing: "*cage* ]]
}

@test "no people + meniscus fails: text setup runs, then ReGreet" {
  stub_script meniscus "$PRELUDE"'exit 1'
  stub safyre-setup-helper 0 0
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  assert_called "safyre-setup-helper --people"
  assert_called "safyre-setup-helper --text"
  assert_call_order "safyre-setup-helper --text" "$REGREET_LINE"
}

@test "after the text setup the terminal is put back with stty sane, before ReGreet" {
  stub_script meniscus "$PRELUDE"'exit 1'
  stub safyre-setup-helper 1 0
  stub stty 0
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  # The call right after the prompt is stty sane, then ReGreet.
  [ "$(grep -A2 -x 'safyre-setup-helper --text' "$STUB_LOG" | tail -n 2)" = "stty sane
$REGREET_LINE" ]
}

@test "the text setup starts with stty sane too (typing may be hidden from a killed run)" {
  stub_script meniscus "$PRELUDE"'exit 1'
  stub safyre-setup-helper 0 0
  stub stty 0
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  assert_call_order "stty sane" "safyre-setup-helper --text"
}

@test "Ctrl-C during the text setup: the terminal is put back before the wrapper exits" {
  stub_script meniscus "$PRELUDE"'exit 1'
  # --people answers 0; --text sends the wrapper SIGINT, as Ctrl-C would.
  stub_script safyre-setup-helper 'case $1 in --people) echo 0 ;; --text) kill -INT "$PPID" ;; esac; exit 0'
  stub stty 0
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  refute_called dbus-run-session
  # One before the prompt, one from the signal handler after it.
  [ "$(grep -c '^stty sane$' "$STUB_LOG")" -eq 2 ]
  [ "$(sed -n '$p' "$STUB_LOG")" = "stty sane" ]
}

@test "ReGreet gets the system keyboard (layout, variant, options, model) from 00-keyboard.conf" {
  stub_script meniscus "$PRELUDE"'exit 2'
  stub_script dbus-run-session 'echo "XKB=${XKB_DEFAULT_LAYOUT-unset}|${XKB_DEFAULT_VARIANT-unset}|${XKB_DEFAULT_OPTIONS-unset}|${XKB_DEFAULT_MODEL-unset}" >>"$STUB_LOG"'
  cat >"$SAFYRE_GREETER_XKB_CONF" <<'CONF'
# Written by systemd-localed(8), read by systemd-localed and Xorg. It's
# probably wise not to edit this file manually.
Section "InputClass"
        Identifier "system-keyboard"
        MatchIsKeyboard "on"
        Option "XkbLayout" "de,us"
        Option "XkbModel" "pc105"
        Option "XkbVariant" "nodeadkeys,"
        Option "XkbOptions" "grp:alt_shift_toggle"
EndSection
CONF
  run "$WRAPPER"
  assert_called "XKB=de,us|nodeadkeys,|grp:alt_shift_toggle|pc105"
}

@test "only the keyboard values in the file are set; no file: none set, ReGreet still runs" {
  stub_script meniscus "$PRELUDE"'exit 2'
  stub_script dbus-run-session 'echo "XKB=${XKB_DEFAULT_LAYOUT-unset}|${XKB_DEFAULT_VARIANT-unset}|${XKB_DEFAULT_OPTIONS-unset}|${XKB_DEFAULT_MODEL-unset}" >>"$STUB_LOG"'
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  assert_called "XKB=unset|unset|unset|unset"
  : >"$STUB_LOG"
  printf 'Section "InputClass"\n  Option "XkbLayout" "fr"\n  Option "XkbVariant" ""\nEndSection\n' >"$SAFYRE_GREETER_XKB_CONF"
  run "$WRAPPER"
  assert_called "XKB=fr|unset|unset|unset"
}

@test "--people says something other than 0 or fails: ReGreet only, no --text" {
  stub_script meniscus "$PRELUDE"'exit 1'
  stub safyre-setup-helper 1 3
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  refute_called "safyre-setup-helper --text"
  assert_called "$REGREET_LINE"
}

@test "people exist + meniscus fails: ReGreet only" {
  stub_script meniscus "$PRELUDE"'exit 1'
  stub safyre-setup-helper 0 2
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  assert_called "safyre-setup-helper --people"
  refute_called "safyre-setup-helper --text"
  assert_called "$REGREET_LINE"
}

@test "no helper + meniscus fails: straight to ReGreet" {
  stub_script meniscus "$PRELUDE"'exit 1'
  run "$WRAPPER"
  [ "$status" -eq 0 ]
  assert_called "$REGREET_LINE"
}
