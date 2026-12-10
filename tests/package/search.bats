#!/usr/bin/env bats
# safnet-search: SearXNG run locally on a user socket, for SafNet's search page.
# These checks need no network: they only ask the service about itself.

RUN=/usr/libexec/safnet-search/run
SETTINGS=/usr/share/safnet-search/settings.yml

setup() {
  load ../helpers/package
  export XDG_STATE_HOME=$BATS_TEST_TMPDIR/state
  export XDG_CACHE_HOME=$BATS_TEST_TMPDIR/cache
  sock=$BATS_TEST_TMPDIR/s.sock
  pid=
}

teardown() {
  stop_service
}

# The TCP ports anything listens on, one per line.
tcp_listeners() {
  ss -ltnH | awk '{print $4}' | sort
}

# Waits up to 60 s for the service to answer on $sock.
wait_for_service() {
  for _ in $(seq 120); do
    curl -fsS --unix-socket "$sock" http://l/config >/dev/null 2>&1 && return 0
    kill -0 "$pid" 2>/dev/null || return 1
    sleep 0.5
  done
  return 1
}

# Runs the wrapper on $sock (it binds the socket itself).
start_service() {
  SAFNET_SEARCH_SOCKET=$sock "$RUN" 3>&- &
  pid=$!
  wait_for_service
}

stop_service() {
  [ -n "$pid" ] || return 0
  kill "$pid" 2>/dev/null || :
  wait "$pid" 2>/dev/null || :
  pid=
}

@test "safnet-search is installed with a user socket, enabled by preset" {
  rpm -q safnet-search
  unit=/usr/lib/systemd/user/safnet-search.socket
  [ -f "$unit" ]
  grep -qx 'ListenStream=%t/safnet-search.sock' "$unit"
  grep -qx 'SocketMode=0600' "$unit"
  grep -qx 'ExecStart=/usr/libexec/safnet-search/run' /usr/lib/systemd/user/safnet-search.service
  grep -qx 'enable safnet-search.socket' /usr/lib/systemd/user-preset/80-safnet-search.preset
}

@test "the enabled engines are exactly the keep_only list" {
  start_service
  curl -fsS --unix-socket "$sock" http://l/config >"$BATS_TEST_TMPDIR/config.json"
  python3 - "$SETTINGS" "$BATS_TEST_TMPDIR/config.json" <<'EOF'
import json, sys, yaml
want = sorted(yaml.safe_load(open(sys.argv[1]))["use_default_settings"]["engines"]["keep_only"])
got = sorted(e["name"] for e in json.load(open(sys.argv[2]))["engines"] if e["enabled"])
assert got == want, f"enabled {got}, wanted {want}"
EOF
}

@test "place search engines (openstreetmap, photon) are on, in category map" {
  start_service
  curl -fsS --unix-socket "$sock" http://l/config >"$BATS_TEST_TMPDIR/config.json"
  python3 - "$BATS_TEST_TMPDIR/config.json" <<'EOF2'
import json, sys
engines = {e["name"]: e for e in json.load(open(sys.argv[1]))["engines"]}
for name in ("openstreetmap", "photon"):
    assert engines[name]["enabled"], name
    assert "map" in engines[name]["categories"], (name, engines[name]["categories"])
EOF2
  grep -q 'map' /usr/bin/safnet-search-check
}

@test "it only answers JSON, single-user settings" {
  start_service
  curl -fsS --unix-socket "$sock" http://l/config >"$BATS_TEST_TMPDIR/config.json"
  python3 - "$BATS_TEST_TMPDIR/config.json" <<'EOF'
import json, sys
c = json.load(open(sys.argv[1]))
assert c["limiter"]["enabled"] is False
assert c["public_instance"] is False
assert c["safe_search"] == 0
EOF
  # format=html is refused: only json is allowed.
  run curl -s -o /dev/null -w '%{http_code}' --unix-socket "$sock" 'http://l/search?q=x&format=html'
  [ "$output" = 403 ]
}

@test "the tracker_url_remover plugin is off (it downloads rule lists at start)" {
  start_service
  curl -fsS --unix-socket "$sock" http://l/config >"$BATS_TEST_TMPDIR/config.json"
  python3 - "$BATS_TEST_TMPDIR/config.json" <<'EOF2'
import json, sys
plugins = {p["name"]: p["enabled"] for p in json.load(open(sys.argv[1]))["plugins"]}
assert "calculator" in plugins, plugins  # the list is really there
assert "tracker_url_remover" not in plugins, plugins
EOF2
}

@test "starting makes no network connection (only a search does)" {
  # Every outgoing request goes to a local proxy that counts connections.
  port_file=$BATS_TEST_TMPDIR/port count_file=$BATS_TEST_TMPDIR/count
  python3 -c '
import socket, sys
s = socket.socket(); s.bind(("127.0.0.1", 0)); s.listen()
open(sys.argv[1], "w").write(str(s.getsockname()[1]))
n = 0
while True:
    c, _ = s.accept(); c.close(); n += 1
    open(sys.argv[2], "w").write(str(n))
' "$port_file" "$count_file" 3>&- &
proxy_pid=$!
  for _ in $(seq 20); do [ -s "$port_file" ] && break; sleep 0.2; done
  proxy=http://127.0.0.1:$(cat "$port_file")
  https_proxy=$proxy http_proxy=$proxy HTTPS_PROXY=$proxy HTTP_PROXY=$proxy ALL_PROXY=$proxy \
    start_service || { kill "$proxy_pid"; false; }
  sleep 3
  count=$(cat "$count_file" 2>/dev/null || echo 0)
  kill "$proxy_pid"
  [ "$count" -eq 0 ]
}

@test "it listens on its socket, private to the user, and opens no TCP port" {
  before=$(tcp_listeners)
  start_service
  [ "$(stat -c %a "$sock")" = 700 ]
  [ "$(tcp_listeners)" = "$before" ]
}

@test "GUNICORN_CMD_ARGS from the environment can't add a TCP bind" {
  before=$(tcp_listeners)
  GUNICORN_CMD_ARGS="--bind 127.0.0.1:8899" start_service
  [ "$(tcp_listeners)" = "$before" ]
  [ -z "$(ss -ltnH | grep ':8899 ' || :)" ]
  stop_service
  systemd-socket-activate -l "$sock" env GUNICORN_CMD_ARGS="--bind 127.0.0.1:8899" "$RUN" 3>&- &
  pid=$!
  wait_for_service
  [ "$(tcp_listeners)" = "$before" ]
}

@test "GUNICORN_CMD_ARGS from the environment is ignored entirely" {
  log=$BATS_TEST_TMPDIR/gunicorn.log
  GUNICORN_CMD_ARGS="--error-logfile $log" start_service
  [ ! -e "$log" ]
}

@test "without a socket to use it refuses to start (never falls back to TCP)" {
  run env -u SAFNET_SEARCH_SOCKET -u LISTEN_FDS "$RUN"
  [ "$status" -ne 0 ]
  [[ "$output" == *socket* ]]
}

@test "it works when systemd hands it the socket" {
  systemd-socket-activate -l "$sock" "$RUN" 3>&- &
  pid=$!
  wait_for_service
}

@test "searches are never logged" {
  # SearXNG logs a failed engine request with its URL (the search words) as
  # a warning, and engine errors as errors; the app gunicorn runs drops both.
  run env SEARXNG_SECRET=x SEARXNG_SETTINGS_PATH="$SETTINGS" \
    PYTHONPATH=/usr/lib/safnet-search:/usr/lib/safnet-search/vendor \
    python3 -c 'import logging, safnet_search
logging.getLogger("searx.network.google").warning("HTTP Request failed: GET /search?q=zebraquokka")
logging.getLogger("searx.webapp").error("zebraquokka")'
  [ "$status" -eq 0 ]
  [[ "$output" != *zebraquokka* ]]
  grep -qx '.* safnet_search:app' "$RUN"
}

@test "the secret is made once, private, and reused" {
  start_service
  secret=$XDG_STATE_HOME/safnet-search/secret
  [ "$(stat -c %a "$secret")" = 600 ]
  first=$(cat "$secret")
  [ ${#first} -ge 40 ]
  stop_service
  start_service
  [ "$(cat "$secret")" = "$first" ]
}

@test "no file owned by another package" {
  assert_only_owned_by safnet-search
}
