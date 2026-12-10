# shellcheck shell=bash
# Test helpers for bats: fake ("stub") system commands.
#
# A stub is a tiny script placed in a folder at the front of PATH, so the code
# under test runs it instead of the real command. Every stub writes one line,
# "<cmd> <args>", to $STUB_LOG. Tests then check that log with assert_called,
# refute_called and assert_call_order. Nothing real (dnf, systemctl, ...) runs.

# Call from setup(): makes a fresh stub folder and an empty log for each test.
stubs_init() {
  STUB_BIN="$BATS_TEST_TMPDIR/bin"
  STUB_LOG="$BATS_TEST_TMPDIR/stub.log"
  STUB_HELPERS="${BASH_SOURCE[0]}"
  export STUB_BIN STUB_LOG STUB_HELPERS
  mkdir -p "$STUB_BIN"
  : >"$STUB_LOG"
  case ":$PATH:" in
    *":$STUB_BIN:"*) ;;
    *) PATH="$STUB_BIN:$PATH" ;;
  esac
  export PATH
}

# stub <cmd> [exit-code] [stdout]
# Fake <cmd>: it logs its call, prints [stdout] (if given) and exits [exit-code].
stub() {
  local cmd=$1 code=${2:-0} out=${3-}
  local body
  if [ -n "$out" ]; then
    printf '%s\n' "$out" >"$STUB_BIN/.$cmd.out"
    body="cat \"\$STUB_BIN/.$cmd.out\"; exit $code"
  else
    body="exit $code"
  fi
  stub_script "$cmd" "$body"
}

# stub_script <cmd> <bash-code>
# Fake <cmd> with custom logic. The code sees the call's arguments as "$@"
# and runs after the call is logged. Exits 0 unless the code exits otherwise.
stub_script() {
  local cmd=$1 code=$2
  {
    printf '#!/usr/bin/env bash\n'
    # shellcheck disable=SC2016  # $* and $STUB_LOG must expand when the stub runs
    printf 'printf "%%s\\n" "%s${*:+ $*}" >>"$STUB_LOG"\n' "$cmd"
    printf '%s\n' "$code"
  } >"$STUB_BIN/$cmd"
  chmod +x "$STUB_BIN/$cmd"
}

# Line number of the first logged call matching <expected>, or nothing.
# A call matches if it equals <expected> or starts with "<expected> ".
_stub_find() {
  local expected=$1 n=0 line
  while IFS= read -r line; do
    n=$((n + 1))
    if [ "$line" = "$expected" ] || [ "${line#"$expected "}" != "$line" ]; then
      echo "$n"
      return 0
    fi
  done <"$STUB_LOG"
  return 1
}

_stub_show_log() {
  echo "--- calls made ($STUB_LOG) ---" >&2
  cat "$STUB_LOG" >&2
}

# assert_called '<cmd> <args>': fails unless some call equals it or starts with it.
assert_called() {
  if ! _stub_find "$1" >/dev/null; then
    echo "expected a call to: $1" >&2
    _stub_show_log
    return 1
  fi
}

# refute_called '<cmd> <args-prefix>': fails if any call equals it or starts with it.
refute_called() {
  local n
  if n=$(_stub_find "$1"); then
    echo "did not expect a call to: $1 (log line $n)" >&2
    _stub_show_log
    return 1
  fi
}

# assert_call_order '<first>' '<second>': both were called, first one earlier.
assert_call_order() {
  local a b
  a=$(_stub_find "$1") || { echo "never called: $1" >&2; _stub_show_log; return 1; }
  b=$(_stub_find "$2") || { echo "never called: $2" >&2; _stub_show_log; return 1; }
  if [ "$a" -ge "$b" ]; then
    echo "expected '$1' (line $a) before '$2' (line $b)" >&2
    _stub_show_log
    return 1
  fi
}

# ---- dnf swap that rpm sees ---------------------------------------------------
# A dnf stub and an rpm stub are separate processes. For code that checks with
# rpm what a `dnf swap` did, the dnf stub records each swap and the rpm stub
# applies them to its list of installed names:
#   dnf stub body:  . "$STUB_HELPERS"; stub_record_swap "$@"
#   rpm stub body:  . "$STUB_HELPERS"; INSTALLED=$(stub_installed "$INSTALLED")

# stub_record_swap <dnf args>: for "swap -y <from> <to>", remembers that <from>
# went and <to> (its name, version dropped) came. Other calls are ignored.
stub_record_swap() {
  [ "${1-}" = swap ] || return 0
  local to=${4-}
  to=$(sed -E 's/-[0-9][^-]*-[^-]+$//' <<<"$to")
  printf '%s %s\n' "$3" "$to" >>"$STUB_BIN/.swaps"
}

# stub_installed "<names>": prints the names with the recorded swaps applied.
stub_installed() {
  local inst=" $1 " from to
  if [ -f "$STUB_BIN/.swaps" ]; then
    while read -r from to; do
      inst=${inst// $from / }
      [[ "$inst" == *" $to "* ]] || inst="$inst$to "
    done <"$STUB_BIN/.swaps"
  fi
  printf '%s\n' "$inst"
}
