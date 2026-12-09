# Login screen (meniscus `--greeter`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** greetd runs a login screen drawn by meniscus (one drop with the user's
name and a bead password field, clock above, sessions bottom-left, power
bottom-right), and if it fails in any way the owner gets today's ReGreet instead.

**Architecture:** Two layers, built in this order. (1) `safyre-greeter`, a bash
wrapper in the safyre-greeter package, is what greetd runs: it starts `meniscus
--backend tty --greeter --ready <fifo>`, reads `ready` / `started` lines from the
FIFO, and runs today's ReGreet-in-cage command on any failure. It ships and is
tested before meniscus learns `--greeter`. (2) meniscus greeter mode: pure logic in
`src/model/greeter/` (greetd message types, users, sessions, remembered state, the
login flow, the look), and I/O in `src/shell/greeter/` (greetd socket client on a
worker thread, system files, drawing). `MeniscusState` gains `greeter:
Option<GreeterMode>`. Every greeter branch is behind `if let Some(..) =
self.greeter`, so with `None` (every session start) nothing changes. greetd is
switched to the wrapper in the very last commit.

**Tech Stack:** Rust 2024, Smithay 0.7 (existing tty/winit/offscreen/headless
backends, `DropShaders`, `Text`, `Wallpaper`), serde 1 + serde_json 1 (new; greetd's
JSON), jiff 0.2 (the clock; added by the screenshots work), calloop channels, bash +
bats (wrapper), RPM specs, SELinux CIL, COPR.

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-09-safyre-standalone-design.md`
(§7.5 Login screen; §4 anti-goals; §7.6 uses `safyre-greeter --check`).

## Global Constraints

- Repos: `~/safyre-os` (Tasks 1, 8) and `~/meniscus` (Tasks 2–7). Work on a branch
  `standalone-greeter` in each. meniscus: branch from `main` **after** the
  screenshots work (§7.4, `standalone-screenshots`) is merged, so `input.rs` and
  the jiff dependency are already there. Nothing is pushed or built on COPR
  without the controller's OK.
- Gates before every commit. meniscus: `cargo fmt --check`, `cargo clippy
  --all-targets -- -D warnings`, ONE `cargo test` run, check its status.
  safyre-os: `make lint`, `bats tests/scripts`, `make clean && make
  test-packages` (check `git status` for `??` first: test-packages copies
  untracked files).
- `#![deny(unsafe_code)]` stays (owner approved only the five existing scoped
  exceptions). Add no new unsafe. No `std::env::set_var` in tests (unsafe in
  edition 2024): tests pass paths and options in, never through the environment.
- Unit tests (`--lib`) must not read `/etc/passwd`, `/usr/share/wayland-sessions`,
  `/var/lib/...`, the time zone or a GPU: COPR's `%check` runs `cargo test -- --lib`
  in a bare chroot. Parsers take strings; file reading lives in `shell::greeter`.
- **Do not use the `greetd_ipc` crate**: it is GPL-3.0-only and meniscus is MIT.
  meniscus has its own ~100-line codec (Task 2).
- greetd 0.10.3 protocol (greetd-ipc(7)): each message = 32-bit length in native
  byte order + UTF-8 JSON. Requests `create_session{username}`,
  `post_auth_message_response{response?}`, `start_session{cmd, env}`,
  `cancel_session`. Replies `success`, `error{error_type: auth_error|error,
  description}`, `auth_message{auth_message_type: visible|secret|info|error,
  auth_message}`. Socket path in `$GREETD_SOCK`.
- Never log, print or `Debug`-format a typed password. Overwrite the typed buffer
  and the encoded message bytes with zeros after sending (safe code: take the
  `String`, `into_bytes()`, fill with 0).
- Greeter mode is meniscus with **no** Wayland socket for apps (`listen = false`),
  no motion socket, no drop memory file, no `~/.config/safyre/settings.toml`, no
  `outputs.json`, no wheel / resting ring, no corner (Settings) bead, no
  `start_session` helpers (mako, swayidle, xwayland, polkit agent), no startup
  command. It runs as user `greetd` and reads only system files.
- System paths (exact): users `/etc/passwd` + `/etc/login.defs`; sessions
  `/usr/share/wayland-sessions/*.desktop`; remembered state
  `/var/lib/safyre-greeter/state.toml`; ReGreet's state `/var/lib/regreet/state.toml`;
  layout/scale/wallpaper `/etc/safyre/greeter.toml` (same format and sections as
  meniscus's `settings.toml`: `[keyboard]`, `[display."<name>"]`, `[touchpad]`,
  `[look]`); default wallpaper `/usr/share/safyre/wallpaper.png`; meniscus log
  `/var/log/safyre-greeter/meniscus/meniscus.log` (wrapper sets
  `XDG_STATE_HOME=/var/log/safyre-greeter`); force-ReGreet marker
  `/etc/safyre/greeter-use-regreet`.
- The fallback command, byte-exact (today's greetd command):
  `dbus-run-session cage -s -mlast -d -- regreet --config /usr/share/safyre/regreet/regreet.toml --style /usr/share/safyre/regreet/regreet.css`
- Wrapper timings (C): ready within **20 s**; a second failure within **60 s** of
  the first falls back; after `started`, meniscus gets **5 s** to exit before it is
  killed.
- Ready-line protocol: meniscus opens `--ready <path>` for writing once and writes
  `ready\n` when the first frame is on screen **and** a keyboard device is live,
  then `started\n` only after greetd answered `success` to `start_session`. Write
  errors are ignored (the reader may be gone).
- Copy (sentence case, black/white/grey only): wrong password `Try again`; greetd
  unreachable `The login service isn't answering`; start failed `Couldn't start
  <session name>`; power names `Sleep`, `Restart`, `Shut down`; armed power bead
  `Restart?` / `Shut down?` / `Sleep?`.
- Out of scope (C): Safyre Settings *writing* `/etc/safyre/greeter.toml` (via
  pkexec) is a small follow-up in the safyre-settings repo. Reason: it is another
  repo with its own root-write path and UI, and the defaults (US layout, the
  screen's native scale, the Safyre wallpaper) already match the owner's setup
  (their `settings.toml` sets no layout or scale). meniscus reads the file from
  day one, so the follow-up touches Settings only.
- No idle blanking or locking on the login screen (ReGreet has none either) (C).
  The greeter shows on the first (built-in) monitor; others show the wallpaper.
- Lockstep six safyre-os packages share Version-Release
  (`tests/scripts/lockstep.bats`). ReGreet, cage and dbus-daemon stay required
  (they are the fallback).

## Review Focus

1. **Wrong password, then the right one.** greetd allows one session under
   configuration at a time; after `auth_error` the greeter must `cancel_session`
   before the next `create_session`, or the second try fails with "a session is
   already being configured". The fake greetd enforces this (Task 2), and
   `wrong_then_right_password_logs_in` (Task 6) pins it.
2. **Slow PAM.** A wrong password takes ~2 s (pam_faildelay). The screen must keep
   drawing and the pointer moving meanwhile (greetd I/O on a worker thread), and
   keys typed during the check are ignored, not queued into the next try. Pinned
   by `slow_pam_does_not_block_and_ignores_keys` (Task 6).
3. **Switching user or session, or Esc, mid-conversation** (e.g. at a "New
   password:" prompt): the open greetd session is cancelled and the field is
   cleared. Pinned by `escape_and_user_switch_cancel_the_open_session` (Task 6).
4. **meniscus dies or hangs in odd places**: before ever touching the FIFO (binary
   missing, old meniscus that rejects `--greeter` with exit 2), hangs before
   ready, crashes after ready, or writes `started` and then hangs. Each has a
   wrapper test with a stub (Task 1); none may leave the owner without a login
   screen.
5. **Passwords with spaces, non-ASCII and an empty Enter**: sent byte-exact; empty
   Enter does nothing; nothing reaches the log. Pinned by
   `password_is_sent_byte_exact_and_never_shown` (Task 4) and
   `request_debug_hides_the_password` (Task 2).

---

### Task 1: Fallback wrapper `safyre-greeter` (safyre-os) — built and tested first

The wrapper is installed by this task but greetd does **not** run it yet.

**Files:**
- Create: `scripts/session/safyre-greeter` (bash; already in `SHELL_FILES` and in
  every package tarball via `scripts/session`)
- Create: `config/greeter/safyre-greeter-tmpfiles.conf`,
  `config/greeter/safyre-greeter.cil`
- Modify: `packages/safyre-greeter/safyre-greeter.spec` (install, `%files`,
  `%post`/`%postun`, Requires)
- Test: `tests/scripts/greeter.bats` (new), `tests/package/greeter.bats`

**Interfaces:**
- Produces: `/usr/bin/safyre-greeter` (no args: run the login screen),
  `safyre-greeter --check` (exit 0 and print `ReGreet fallback ready` when
  `dbus-run-session`, `cage`, `regreet` are on PATH and both ReGreet files are
  readable; else exit 1 and print `ReGreet fallback missing: <what>`). §7.6 relies
  on `--check`.
- Test-only environment overrides (defaults in brackets):
  `SAFYRE_GREETER_MENISCUS` [`meniscus`], `SAFYRE_GREETER_READY_TIMEOUT` [20],
  `SAFYRE_GREETER_RETRY_WINDOW` [60], `SAFYRE_GREETER_STOP_GRACE` [5],
  `SAFYRE_GREETER_USE_REGREET` [`/etc/safyre/greeter-use-regreet`],
  `SAFYRE_GREETER_REGREET_DIR` [`/usr/share/safyre/regreet`].

Behaviour (the rules the tests pin):
1. Marker file exists → log, exec the fallback. meniscus is not started.
2. Make a FIFO in a fresh `mktemp -d` under `${XDG_RUNTIME_DIR:-/tmp}`; open it
   read-write on fd 4 (`exec 4<>"$fifo"`, so opening never blocks even if
   meniscus never opens it). Start `XDG_STATE_HOME=/var/log/safyre-greeter
   "$SAFYRE_GREETER_MENISCUS" --backend tty --greeter --ready "$fifo"` in the
   background.
3. Poll with `read -r -t 1 -u 4`: note `ready` / `started`; check `kill -0` for
   exit; enforce the deadlines.
4. No `ready` within READY_TIMEOUT → TERM, 2 s, KILL; fallback.
5. Exit before `ready` (any status, including "not found" 127 and usage 2) →
   fallback at once.
6. `started` seen → wait up to STOP_GRACE for meniscus to exit (then KILL); exit 0.
7. Exit after `ready` without `started` → a failure. If an earlier failure in this
   run was less than RETRY_WINDOW ago → fallback; else start meniscus again (go to 2).
8. TERM/INT/HUP to the wrapper (greetd stopping) → TERM meniscus, wait, exit 0.
9. Fallback = remove the FIFO dir, `logger -t safyre-greeter "<reason>; starting
   ReGreet"`, then `exec` the byte-exact command from Global Constraints.

- [ ] **Step 1: Write the failing tests** in `tests/scripts/greeter.bats` (load
  `../helpers/stubs`; stub `dbus-run-session`, `logger`; the stub meniscus is a
  `stub_script` that finds the path after `--ready` and writes lines to it; set
  READY_TIMEOUT=2, RETRY_WINDOW=60, STOP_GRACE=1). Tests:

```bash
@test "a meniscus that is ready and starts a session: exit 0, no ReGreet"           # status 0; refute_called dbus-run-session
@test "meniscus is started for the tty with --greeter, --ready and the log folder"  # assert_called "meniscus --backend tty --greeter --ready"; stub records XDG_STATE_HOME=/var/log/safyre-greeter
@test "never ready: killed after the timeout, then ReGreet"                         # stub sleeps 30; finishes in < 8 s; no stub meniscus process left (pgrep -f); exact ReGreet line called
@test "exits before ready (old meniscus, exit 2): ReGreet at once, meniscus run once"
@test "meniscus not installed: ReGreet"                                             # SAFYRE_GREETER_MENISCUS=/nonexistent
@test "crash after ready is retried once; a second crash within the window: ReGreet" # stub counts runs in a file: 2 runs, then dbus-run-session called
@test "crash after ready, then a good run: no ReGreet"
@test "started, then meniscus hangs: killed after the grace time, exit 0"
@test "the marker file forces ReGreet without starting meniscus"
@test "ReGreet runs with exactly today's command"                                   # assert_called "dbus-run-session cage -s -mlast -d -- regreet --config /usr/share/safyre/regreet/regreet.toml --style /usr/share/safyre/regreet/regreet.css"
@test "greetd stopping the wrapper stops meniscus too"                              # run wrapper in background, kill -TERM it, stub meniscus gone within 3 s
@test "--check passes when ReGreet's pieces exist and names what is missing"        # SAFYRE_GREETER_REGREET_DIR=tmp with/without regreet.css
```

- [ ] **Step 2: Run** `bats tests/scripts/greeter.bats`. Expected: all FAIL
  (no such script).
- [ ] **Step 3: Write** `scripts/session/safyre-greeter` to the rules above
  (`set -u`, no `set -e` around the child's status; ShellCheck clean; a header
  comment saying what it is, that greetd runs it, and how to force ReGreet:
  `sudo touch /etc/safyre/greeter-use-regreet`).
- [ ] **Step 4: Run** `bats tests/scripts/greeter.bats && make lint`. Expected: PASS.
- [ ] **Step 5: Package it (still unused).** Files:
  `safyre-greeter-tmpfiles.conf`: `d /var/lib/safyre-greeter 0750 greetd greetd - -`
  and `d /var/log/safyre-greeter 0750 greetd greetd - -`.
  `safyre-greeter.cil` (copy the comment style of `packages/regreet/regreet.cil`):
  `/var/lib/safyre-greeter(/.*)?` → `xdm_var_lib_t`, `/var/log/safyre-greeter(/.*)?`
  → `xdm_log_t` (greetd runs the greeter in `xdm_t`). Spec: install the script to
  `%{_bindir}/safyre-greeter` (0755), tmpfiles to `%{_tmpfilesdir}/safyre-greeter.conf`,
  CIL to `%{_datadir}/selinux/packages/targeted/safyre-greeter.cil`; `%post` /
  `%postun` exactly like regreet.spec's (`semodule -n -X 200 -i|-r`, `load_policy`,
  `%tmpfiles_create`, `restorecon -R` both folders); `%dir %{_sysconfdir}/safyre`;
  `%dir %attr(0750, greetd, greetd)` both folders; `Requires: util-linux-core`
  (logger), `Requires(post): policycoreutils`; changelog line "The fallback
  wrapper for the coming meniscus login screen (not used yet)". No Release bump
  here (Task 8 bumps the six together).
- [ ] **Step 6: Add package tests** to `tests/package/greeter.bats`:
  `[ -x /usr/bin/safyre-greeter ]`; `safyre-greeter --check` exits 0 and prints
  `ReGreet fallback ready`; both folders owned by greetd, mode 750;
  `semodule -l | grep -qx safyre-greeter`; `matchpathcon -n
  /var/lib/safyre-greeter/state.toml` contains `:xdm_var_lib_t:` and
  `/var/log/safyre-greeter/meniscus/meniscus.log` contains `:xdm_log_t:`. The
  existing "greeter command runs ReGreet" test stays unchanged (greetd still runs
  ReGreet).
- [ ] **Step 7: Run** the safyre-os gate. Expected: all pass.
- [ ] **Step 8: Commit** "safyre-greeter: a fallback wrapper for the meniscus login
  screen (not used yet)".

### Task 2: greetd messages and socket client (meniscus)

**Files:**
- Create: `src/model/greeter/mod.rs`, `src/model/greeter/protocol.rs`,
  `src/shell/greeter/mod.rs`, `src/shell/greeter/ipc.rs`,
  `tests/common/fake_greetd.rs`, `examples/fake-greetd.rs`
- Modify: `src/model/mod.rs` (`pub mod greeter;`), `src/shell/mod.rs`
  (`pub mod greeter;`), `Cargo.toml` (`serde = { version = "1", features =
  ["derive"] }`, `serde_json = "1"`), `tests/common/mod.rs` (`pub mod fake_greetd;`)

**Interfaces:**
- Produces (`model::greeter::protocol`, serde with `#[serde(tag = "type",
  rename_all = "snake_case")]`):
  - `pub enum Request { CreateSession { username: String }, PostAuthMessageResponse { response: Option<String> }, StartSession { cmd: Vec<String>, env: Vec<String> }, CancelSession }`
    with a hand-written `Debug` that prints `PostAuthMessageResponse { response: <hidden> }`.
  - `pub enum AuthMessageType { Visible, Secret, Info, Error }`, `pub enum ErrorType { AuthError, Error }`
  - `pub enum Response { Success, Error { error_type: ErrorType, description: String }, AuthMessage { auth_message_type: AuthMessageType, auth_message: String } }`
- Produces (`shell::greeter::ipc`):
  - `pub fn write_message<W: Write>(w: &mut W, req: &Request) -> io::Result<()>`
    (length `u32::to_ne_bytes` + JSON; zeroes its own byte buffer afterwards)
  - `pub fn read_message<R: Read>(r: &mut R) -> io::Result<Response>` (length
    above 65 536 → `InvalidData`)
  - `pub struct Client` with `pub fn connect(path: &Path) -> io::Result<Client>`,
    `pub fn request(&mut self, req: &Request) -> io::Result<Response>`
  - `pub enum Reply { Response(Response), Failed(String) }`
  - `pub fn spawn_worker(path: PathBuf, replies: calloop::channel::Sender<Reply>) -> std::sync::mpsc::Sender<Request>`
    (thread "greetd": connects once, then one request → one reply, in order;
    any I/O error → `Reply::Failed` and the thread ends)
- Produces (`tests/common/fake_greetd.rs`, used by Task 6 and by the example):
  `pub struct FakeGreetd { pub path: PathBuf, pub log: Arc<Mutex<Vec<String>>> }`,
  `pub fn start(dir: &Path, opts: FakeOptions) -> FakeGreetd`,
  `pub struct FakeOptions { pub password_delay_ms: u64 }`. Script: any
  `create_session` → `auth_message secret "Password:"`; `create_session` while one
  is open → `error error "a session is already being configured"`; password
  `hunter2` → `success`, except user `expired`: `hunter2` → `auth_message info "Your
  password has expired."`, then (after an empty response) `auth_message secret
  "New password:"`, then any non-empty → `success`; any other password → `error
  auth_error "Authentication failed"` (session closed); `start_session` →
  `success`; `cancel_session` → `success` (session closed). Log lines:
  `create_session <user>`, `response <exact text or "none">`, `start_session
  <cmd joined by space> | <env joined by space>`, `cancel_session`.
  `examples/fake-greetd.rs` = `#[path = "../tests/common/fake_greetd.rs"] mod`
  plus a `main` that takes a socket path, prints the log as it grows, and runs
  until killed (for nested and offscreen runs).

- [ ] **Step 1: Write failing tests** (unit tests in `ipc.rs`; no real greetd)

```rust
#[test] fn requests_encode_as_greetd_expects() {
    // CreateSession{username:"me"} → 4-byte ne length 44, then exactly the JSON object
    // {"type":"create_session","username":"me"} (compare parsed serde_json::Value)
    // CancelSession → {"type":"cancel_session"}; PostAuthMessageResponse{None} → "response": null
}
#[test] fn every_reply_kind_decodes() { /* success; error auth_error; auth_message secret/visible/info/error */ }
#[test] fn an_oversized_or_cut_reply_is_an_error() { /* length 1_000_000 → InvalidData; length 10 then EOF → UnexpectedEof */ }
#[test] fn request_debug_hides_the_password() {
    let s = format!("{:?}", Request::PostAuthMessageResponse { response: Some("pä ss".into()) });
    assert!(!s.contains("pä")); assert!(s.contains("<hidden>"));
}
#[test] fn the_worker_answers_in_order_and_reports_a_lost_socket() {
    // a UnixListener in a temp dir answers 2 requests then closes;
    // worker gives Response, Response, then Failed(_) for the 3rd
}
```

- [ ] **Step 2: Run** `cargo test greeter`. Expected: FAIL (modules missing).
- [ ] **Step 3: Implement** the types, codec, client and worker; then the fake
  greetd and the example (`cargo build --example fake-greetd` must succeed).
- [ ] **Step 4: Run** the gate. Expected: PASS.
- [ ] **Step 5: Commit** "greeter: speak greetd's protocol".

### Task 3: Users, sessions, remembered choices (meniscus, pure)

**Files:**
- Create: `src/model/greeter/users.rs`, `src/model/greeter/sessions.rs`,
  `src/model/greeter/memory.rs`

**Interfaces:**
- Consumes: `model::desktop::split_exec(exec, name) -> Option<Vec<String>>`; Task 2 `Request`.
- Produces:
  - `pub struct User { pub name: String, pub display: String, pub uid: u32 }`
  - `pub fn login_range(login_defs: &str) -> (u32, u32)` — `UID_MIN`/`UID_MAX`,
    default `(1000, 60000)`
  - `pub fn parse_passwd(passwd: &str, range: (u32, u32)) -> Vec<User>` — uid in
    range, shell not ending in `nologin` or `false`, sorted by uid; `display` =
    GECOS up to the first `,` if non-empty, else `name`
  - `pub struct Session { pub id: String, pub name: String, pub argv: Vec<String>, pub desktop_names: String }`
  - `pub fn parse_session(id: &str, text: &str) -> Option<Session>` — `[Desktop
    Entry]` only; skips `Hidden=true`, `NoDisplay=true`, missing `Exec`;
    `desktop_names` = `DesktopNames` with `;` → `:`, trailing `:` dropped
  - `pub fn order_sessions(found: Vec<Session>) -> Vec<Session>` — `safyre` first,
    then by `name`; duplicate ids keep the first
  - `impl Session { pub fn start_request(&self) -> Request }` — `cmd = argv`,
    `env = ["XDG_SESSION_TYPE=wayland", "XDG_SESSION_DESKTOP=<id>", "XDG_CURRENT_DESKTOP=<desktop_names>"]`
    (the last omitted when empty)
  - `#[derive(Default)] pub struct Remembered { pub last_user: Option<String>, pub sessions: BTreeMap<String, String> }` (user → session id)
  - `pub fn parse_state(text: &str) -> Remembered` (format: `last_user = "safyre"`
    then `[last_session]` table `safyre = "safyre"`; garbage → default),
    `pub fn state_text(r: &Remembered) -> String` (round-trips),
    `pub fn import_regreet(text: &str, sessions: &[Session]) -> Remembered`
    (ReGreet's `last_user` + `[user_to_last_sess]` user → session **Name**, mapped
    to our id by name; unknown names dropped)

- [ ] **Step 1: Write failing tests**

```rust
#[test] fn people_not_system_accounts() {
    let passwd = "root:x:0:0:root:/root:/bin/bash\ngreetd:x:974:974:greetd daemon:/var/lib/greetd:/usr/sbin/nologin\n\
                  safyre:x:1000:1000:Safyre,,,:/home/safyre:/bin/bash\nguest:x:1001:1001::/home/guest:/bin/false\nana:x:1002:1002:Ana:/home/ana:/bin/zsh\n";
    let users = parse_passwd(passwd, (1000, 60000));
    assert_eq!(users.iter().map(|u| (&*u.name, &*u.display)).collect::<Vec<_>>(), [("safyre", "Safyre"), ("ana", "Ana")]);
}
#[test] fn login_defs_range_and_default() { /* "UID_MIN 500\nUID_MAX 6000" → (500,6000); "" → (1000,60000); comments ignored */ }
#[test] fn the_installed_sessions_parse() {
    // the five real files' texts copied from this Mac (safyre, safyre-niri, niri, plasma, meniscus-dev):
    // safyre → argv ["/usr/bin/safyre-session"], desktop_names "meniscus";
    // safyre-niri → ["/usr/bin/safyre-session","--niri"], "niri"; plasma → "KDE"
    // order_sessions puts "safyre" first; a NoDisplay=true file is skipped
}
#[test] fn starting_a_session_tells_greetd_the_command_and_desktop() {
    // safyre-niri.start_request() == StartSession{cmd:["/usr/bin/safyre-session","--niri"],
    //   env:["XDG_SESSION_TYPE=wayland","XDG_SESSION_DESKTOP=safyre-niri","XDG_CURRENT_DESKTOP=niri"]}
}
#[test] fn our_state_round_trips_and_garbage_is_empty() {}
#[test] fn regreet_state_is_imported_by_session_name() {
    // exact text from /var/lib/regreet/state.toml on the Mac:
    // "last_user = \"safyre\"\n\n[user_to_last_sess]\nsafyre = \"Safyre\"\n" → last_user safyre, sessions{safyre:"safyre"}
    // "Safyre (Niri)" → "safyre-niri"; "Gone" → dropped
}
```

- [ ] **Step 2: Run** `cargo test --lib greeter`. Expected: FAIL.
- [ ] **Step 3: Implement.** Use the `toml` crate already in Cargo.toml for both
  state formats.
- [ ] **Step 4: Run** the gate. Expected: PASS.
- [ ] **Step 5: Commit** "greeter: users, sessions and what was used last".

### Task 4: The login flow and greeter model (meniscus, pure)

**Files:**
- Create: `src/model/greeter/flow.rs`
- Modify: `src/model/greeter/mod.rs` (the `Greeter` model)

**Interfaces:**
- Consumes: Task 2 `Request`, `Response`; Task 3 `User`, `Session`, `Remembered`.
- Produces (`flow.rs`):
  - `pub enum Phase { Typing, Checking, Prompt { echo: bool, text: String }, Starting, Started }`
  - `pub enum Key { Char(char), Backspace, Enter, Escape, Left, Right, Tab }`
  - `pub struct Flow` with `pub phase: Phase`, `pub note: Option<String>`, private
    `typed: String`, `first_answer: Option<String>`, `open: bool`,
    `awaiting: VecDeque<Sent>` (`enum Sent { Create, Answer, Start, Cancel }`)
  - `impl Flow { pub fn new() -> Flow; pub fn key(&mut self, k: Key, user: &str) -> Vec<Effect>; pub fn reply(&mut self, r: Response, session: &Session) -> Vec<Effect>; pub fn cancel(&mut self) -> Vec<Effect>; pub fn typed_len(&self) -> usize; pub fn shown_text(&self) -> Option<&str> }`
- Produces (`mod.rs`):
  - `pub enum PowerAction { Sleep, Restart, ShutDown }`, `pub fn power_command(a: PowerAction) -> [&'static str; 2]` (`systemctl suspend|reboot|poweroff`)
  - `pub enum Target { User(usize), Session(usize), Power(PowerAction) }`
  - `pub enum Effect { Send(Request), Wrong, Started, Power(PowerAction), Exit { after_ms: u64, code: i32 } }`
  - `pub struct Clock { pub time: String, pub date: String }`, `pub fn clock_at(z: &jiff::Zoned) -> Clock` (`"3:42 PM"` 12-hour, no leading zero, like Settings' home screen; date `"Wednesday 9 December"`)
  - `pub struct Greeter { pub users: Vec<User>, pub user: usize, pub sessions: Vec<Session>, pub session: usize, pub flow: Flow, pub wrong_at: Option<u64>, pub started_at: Option<u64>, pub armed: Option<(PowerAction, u64)>, pub hover: Option<Target>, pub clock: Clock }`
  - `impl Greeter { pub fn new(users: Vec<User>, sessions: Vec<Session>, remembered: &Remembered) -> Option<Greeter>; pub fn key(&mut self, k: Key, now: u64) -> Vec<Effect>; pub fn choose(&mut self, t: Target, now: u64) -> Vec<Effect>; pub fn reply(&mut self, r: Response, now: u64) -> Vec<Effect>; pub fn remembered(&self, previous: &Remembered) -> Remembered; pub fn animating(&self, now: u64) -> bool }`
  - Constants (C): `MAX_TYPED = 512`, `ARM_MS = 3000`, `WRONG_MS = 600`, `SWELL_MS = 500`, `FADE_MS = 300`.

Rules (the ones tests can't make obvious):
- `Greeter::new` → `None` if there are no users or no sessions (the shell then
  exits with an error and the wrapper falls back to ReGreet, which lets you type a
  user name). Initial user = `remembered.last_user` if listed, else the first;
  session = remembered one for that user, else `safyre`, else the first.
- Typing: `Char` appends (up to MAX_TYPED); `Backspace` pops; empty `Enter` does
  nothing; `Enter` → Checking: `[Send(CancelSession)]` first if `open`, then
  `Send(CreateSession{user})`; the typed text moves to `first_answer`.
- Every `Send` pushes onto `awaiting`; every reply pops one. Replies to `Cancel`
  are ignored whatever they say.
- `AuthMessage secret|visible` with `first_answer` present → answer it
  (`PostAuthMessageResponse{Some}`); without → `Phase::Prompt{echo, text}`, keys
  type into the field, `Enter` answers. `info|error` → `note = text`, answer
  `None`, stay. `Success` after create/answer → Starting, `Send(session.start_request())`.
  `Success` after start → Started, `[Started, Exit{after_ms: SWELL_MS + FADE_MS, code: 0}]`.
- `Error auth_error` → `open = false`, `[Send(CancelSession), Wrong]`, Typing, note
  `Try again`. `Error error` → same but note = description; during Starting note
  `Couldn't start <session name>`.
- Keys are ignored in Checking, Starting, Started. `Escape` in Typing clears the
  field; in Prompt it cancels (`Send(CancelSession)`), clears, back to Typing.
  `Left`/`Right` choose the previous/next user (only with 2+ users), `Tab` the next
  session; either one in Typing/Prompt cancels an open session and clears the
  field. Changing user picks that user's remembered session.
- Power: the first `choose(Power(a))` arms it (`armed = (a, now)`); the same one
  again within ARM_MS → `[Power(a)]`; otherwise it re-arms. Any key disarms.

- [ ] **Step 1: Write failing tests** (in `flow.rs` / `mod.rs`)

```rust
#[test] fn password_is_sent_byte_exact_and_never_shown() {
    // type "pä ss" → typed_len 5, shown_text None; Enter → [Send(CreateSession{"safyre"})];
    // reply AuthMessage secret "Password:" → [Send(PostAuthMessageResponse{Some("pä ss")})]; typed_len 0
}
#[test] fn empty_enter_does_nothing() {}
#[test] fn right_password_starts_the_chosen_session_then_exits() {
    // ... Success → [Send(StartSession{..safyre..})]; Success → [Started, Exit{after_ms:800, code:0}]
}
#[test] fn wrong_password_cancels_and_says_try_again() {
    // Error auth_error → contains Send(CancelSession) and Wrong; phase Typing; note "Try again";
    // next Enter sends CreateSession WITHOUT another cancel; the reply to the cancel is ignored
}
#[test] fn expired_password_takes_more_steps() {
    // info "Your password has expired." → note set, Send(PostAuthMessageResponse{None});
    // secret "New password:" → Phase::Prompt{echo:false, text:"New password:"}; type, Enter → answer
}
#[test] fn a_visible_prompt_shows_what_is_typed() {}
#[test] fn keys_during_checking_are_ignored() {}
#[test] fn escape_at_a_prompt_cancels_and_clears() {}
#[test] fn switching_user_mid_conversation_cancels_and_uses_their_session() {
    // remembered {ana:"safyre-niri"}; at a Prompt, Right → Send(CancelSession), user ana, session safyre-niri, typed_len 0
}
#[test] fn last_user_and_session_are_preselected_and_saved() { /* new() + remembered(); default "safyre" */ }
#[test] fn no_users_or_no_sessions_is_no_greeter() {}
#[test] fn power_needs_a_second_click_within_three_seconds() {
    // choose(Power(Restart), 0) → []; choose(Power(Restart), 2000) → [Power(Restart)];
    // choose at 0 then 3500 → [] (re-armed); power_command(ShutDown) == ["systemctl","poweroff"]
}
#[test] fn the_clock_reads_like_settings() { /* 2026-12-09T15:42 → "3:42 PM", "Wednesday 9 December"; 00:05 → "12:05 AM" */ }
```

- [ ] **Step 2: Run** `cargo test --lib greeter`. Expected: FAIL.
- [ ] **Step 3: Implement** to the rules above.
- [ ] **Step 4: Run** the gate. Expected: PASS.
- [ ] **Step 5: Commit** "greeter: the login conversation".

### Task 5: The look (meniscus, pure)

**Files:**
- Create: `src/model/greeter/look.rs`

**Interfaces:**
- Consumes: Task 4 `Greeter`, `Target`; `model::{Drop, Point, Size, BEAD_SIZE}`,
  `model::motion::{Ring, ease_in, ease_out}`.
- Produces:
  - `pub enum Shape { Drop { drop: Drop, alpha: f32 }, Bead { at: Point, size: f64, alpha: f32 }, Ring(Ring), Text { text: String, size: f64, grey: f32, centre: Point, outlined: bool, alpha: f32 } }`
  - `pub fn scene(g: &Greeter, page: Size, now: u64) -> Vec<Shape>` — bottom to top
  - `pub fn target_point(g: &Greeter, t: Target, page: Size) -> Point`
  - `pub fn hit(g: &Greeter, p: Point, page: Size) -> Option<Target>` (within
    `BEAD_SIZE` of a bead's centre)

Layout (C), logical px on the first monitor's page:
- Drop: round, content `300 × 300`, centre `(w/2, h/2 + 40)`.
- Clock: time 64 px grey 0.0 centred at `y = drop_top − 96`; date 20 px grey 0.35
  at `y = drop_top − 44`.
- Inside the drop: display name 22 px grey 0.1 at `centre.y − 48`; the field at
  `centre.y + 8`: one bead per typed character (size 0.8, 14 px apart, centred,
  at most 16 drawn), or the typed text at 18 px for a visible prompt; the prompt
  text (Phase::Prompt) 15 px grey 0.4 at `centre.y − 18`; `note` 15 px grey 0.4 at
  `centre.y + 56`.
- Users (only with 2+): beads at `y = h − 48`, 40 px apart, centred; chosen one
  size 1.6, others 1.0; the hovered one's name above it, outlined (like the
  put-away bead's hover name).
- Sessions: beads from `(36, h − 36)` going right, 28 px apart; chosen size 1.4;
  its name 14 px grey 0.35 to the right of the row; hover name outlined.
- Power: three beads ending at `(w − 36, h − 36)`, 28 px apart, left to right
  Sleep, Restart, Shut down; hover shows the name, armed shows `Restart?` etc.
  and size 1.6.
- Wrong (from `wrong_at`): drop x offset `14 · sin(6π t) · (1 − t)`, t over 450 ms;
  plus one `Ring` from the drop's rim outward 120 px, strength 1 → 0, over WRONG_MS.
- Started (from `started_at`): over SWELL_MS (ease_in) the drop grows until its
  circle covers the page's corners (diameter = page diagonal + 40); everything
  else fades out in the first 200 ms; then over FADE_MS the drop's alpha goes
  1 → 0, leaving the bare wallpaper.

- [ ] **Step 1: Write failing tests**

```rust
#[test] fn one_drop_in_the_middle_with_the_name_and_clock_above() {
    // page 1920x1080, one user: exactly one Shape::Drop, round, centre (960, 580); Text "Safyre" inside it;
    // the time text's centre.y < drop top; no user beads
}
#[test] fn typed_characters_are_beads_not_letters() { /* 5 typed → 5 Bead shapes inside the drop; no Text containing them */ }
#[test] fn many_users_get_beads_along_the_bottom() { /* 3 users → 3 beads at y 1032; chosen size 1.6 */ }
#[test] fn sessions_sit_bottom_left_and_power_bottom_right() { /* hit(target_point(Session(1))) == Session(1); Power(ShutDown) x == 1884 */ }
#[test] fn wrong_password_shakes_and_ripples_then_rests() { /* at wrong_at+100: drop.x != 960 and one Ring; at +700: x == 960, no Ring */ }
#[test] fn right_password_swells_then_fades_to_nothing() { /* +250: diameter > 300, clock alpha 0; +800: no Drop or alpha 0 */ }
#[test] fn animating_until_the_motion_ends() { /* g.animating(wrong_at+300) true, +700 false */ }
```

- [ ] **Step 2: Run** `cargo test --lib greeter::look`. Expected: FAIL.
- [ ] **Step 3: Implement** `scene`, `target_point`, `hit`.
- [ ] **Step 4: Run** the gate. Expected: PASS.
- [ ] **Step 5: Commit** "greeter: how the login screen looks".

### Task 6: Greeter mode in the shell, against a fake greetd (meniscus)

**Files:**
- Modify: `src/cli.rs` (`--greeter`, `--ready PATH`), `src/shell/mod.rs`
  (`pub greeter: Option<greeter::GreeterMode>` field, `None` in `new`),
  `src/shell/greeter/mod.rs`, `src/shell/input.rs` (key, button, motion, axis
  routing; power key), `src/backend/none.rs` (`Headless::start_greeter`,
  `Snapshot.greeter`)
- Test: `tests/greeter.rs`, unit tests in `cli.rs`

**Interfaces:**
- Consumes: Tasks 2–5.
- Produces:
  - `Args { .., pub greeter: bool, pub ready: Option<String> }`; `parse` rejects
    `--greeter` together with `--session` or a startup command, and `--ready`
    without `--greeter`; usage gains `meniscus [--backend tty|winit|offscreen]
    --greeter [--ready PATH]`.
  - `pub struct GreeterPaths { pub passwd: PathBuf, pub login_defs: PathBuf, pub session_dirs: Vec<PathBuf>, pub state: PathBuf, pub regreet_state: PathBuf, pub config: PathBuf, pub wallpaper: PathBuf }`
    with `pub fn system() -> GreeterPaths` (the exact paths in Global Constraints).
  - `pub struct GreeterOptions { pub paths: GreeterPaths, pub greetd_sock: PathBuf, pub ready: Option<PathBuf>, pub hardware: bool }`
    (`hardware`: hold logind's power-key lock with `systemd-inhibit
    --what=handle-power-key --who=safyre-greeter --why="the login screen puts the
    computer to sleep instead" --mode=block sleep infinity`, and run power
    commands; `false`: log them only)
  - `impl MeniscusState { pub fn start_greeter(&mut self, o: GreeterOptions) -> Result<(), String>; pub fn greeter_frame_shown(&mut self); pub fn greeter_keyboard_ready(&mut self); pub fn greeter_result(&self) -> Result<(), String>; pub fn stop_greeter(&mut self) }`
  - `GREETD_SOCK` is read once in the backends (not in `start_greeter`); unset →
    `Err("GREETD_SOCK is not set: --greeter runs under greetd")`.
  - `Headless::start_greeter(o: GreeterOptions) -> Result<Headless, String>`
    (frame shown and keyboard ready at once); `Snapshot.greeter:
    Option<GreeterSnapshot>` with `user`, `session`, `users`, `sessions`, `typed`,
    `phase` (`"typing"|"checking"|"prompt"|"starting"|"started"`), `note`,
    `listening: bool`, `motion_socket: bool`, `settings_file: Option<PathBuf>`,
    `helpers: usize`.

What `start_greeter` does: load users (`login_range` + `parse_passwd`), sessions
(read every `*.desktop` in `session_dirs`, `parse_session`, skip a `TryExec` that
isn't runnable via `launcher::program_exists`, `order_sessions`), remembered
(`state` if it exists, else `import_regreet` of `regreet_state` if readable);
`Greeter::new` → `None` is `Err("no users or sessions to log in to")`;
`watch_settings_at(config)`; wallpaper `settings.look.wallpaper` or else
`paths.wallpaper`; connect `spawn_worker` with a calloop channel source that feeds
`Greeter::reply`; a 10 s calloop timer refreshes `clock_at(&Zoned::now())`; with
`hardware`, start the inhibit helper.

Effects in the shell: `Send` → worker; `Wrong` → redraw; `Started` → save
`state_text(remembered)` atomically (temp file + rename in the same folder; a
failure is logged, never fatal), write `started` to the ready file; `Power` →
`power_command` on a thread when `hardware`, else log; `Exit{after_ms, code}` →
calloop timer, then `greeter_result` = Ok (code 0) and `quit()`. `Reply::Failed`
→ `greeter_result` = `Err("The login service isn't answering")`, quit at once.

Input routing (greeter `Some` only; the session path is untouched): in `key()`
keep, in this order, Ctrl+Alt+F-key console switch, the power key (now
`self.session.is_some() || greeter holds the power-key lock` → Sleep) and media
keys; then every other key is intercepted and mapped to `flow::Key` (Return/KP_Enter,
Escape, BackSpace, Left, Right, Tab, else `key_char()`), never forwarded.
`pointer_motion` → move pointer, `hover = hit(..)`, redraw. Left button press →
`hit` → `choose`. Axis → ignored.

- [ ] **Step 1: Write failing tests**. `cli.rs`: `greeter_options_parse` (`--greeter
  --ready /x` → greeter true, ready Some; `--greeter --session` err; `--greeter kitty`
  err; `--ready /x` alone err). `tests/greeter.rs` (temp dir with a passwd, a
  login.defs, a sessions folder holding the Mac's `safyre.desktop` and
  `safyre-niri.desktop` texts, a state path, `fake_greetd::start`; helper
  `type_text(&Headless, &str)` with US evdev codes + 8; `eventually` for waits):

```rust
#[test] fn right_password_starts_the_remembered_session() {
    // state.toml: last_user safyre, [last_session] safyre = "safyre-niri"
    // type "hunter2", Enter → fake log == ["create_session safyre", "response hunter2",
    //   "start_session /usr/bin/safyre-session --niri | XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=safyre-niri XDG_CURRENT_DESKTOP=niri"]
    // ready file == "ready\nstarted\n"; meniscus thread ends within 2 s; state.toml says last_user safyre
}
#[test] fn wrong_then_right_password_logs_in() { /* "nope" → note "Try again", typed 0; log has cancel_session before the 2nd create_session; then "hunter2" → started */ }
#[test] fn slow_pam_does_not_block_and_ignores_keys() {
    // password_delay_ms 1500; Enter; a snapshot answers within 200 ms with phase "checking";
    // typing "abc" during the check leaves typed 0 afterwards
}
#[test] fn expired_password_is_asked_for_again() { /* user "expired": note "Your password has expired.", phase "prompt"; type, Enter → started */ }
#[test] fn escape_and_user_switch_cancel_the_open_session() { /* two users; at the "New password:" prompt Right → "cancel_session" logged, user changed, typed 0 */ }
#[test] fn first_run_imports_regreet_and_saves_its_own() { /* no state.toml; ReGreet file says "Safyre (Niri)" → session "safyre-niri"; after login state.toml exists */ }
#[test] fn nobody_to_log_in_is_an_error_and_never_ready() { /* passwd with only root/greetd → start_greeter Err; ready file empty */ }
#[test] fn greeter_mode_serves_no_apps_and_reads_only_system_files() {
    // GreeterSnapshot: listening false, motion_socket false, settings_file == Some(<config path>), helpers 0 (hardware false)
}
#[test] fn the_session_never_has_a_greeter() { /* Headless::start() snapshot greeter None; parse(["--session"]).greeter false */ }
#[test] fn power_beads_need_two_clicks_and_are_only_logged_here() { /* click Restart twice via target_point: no process run, greeter still up */ }
```

  The whole existing test suite must keep passing unmodified (that is the "the
  session's behaviour does not change" proof).
- [ ] **Step 2: Run** `cargo test --test greeter`. Expected: FAIL.
- [ ] **Step 3: Implement** to the interfaces above.
- [ ] **Step 4: Run** the gate. Expected: PASS, with no existing test changed.
- [ ] **Step 5: Commit** "greeter mode: log in through greetd".

### Task 7: Drawing it, on the real screen and offscreen (meniscus)

**Files:**
- Create: `src/shell/greeter/draw.rs`
- Modify: `src/shell/render.rs` (`render_monitor`: greeter branch, like the
  locked branch, before the ring), `src/backend/tty.rs`, `src/backend/winit.rs`,
  `src/backend/offscreen.rs` (`live`), `src/main.rs` (pass `--greeter` on; exit 1
  on `Err`), `README.md` (a "Login screen (greeter mode)" section: what it is, the
  nested run below, the force-ReGreet marker)
- Test: `tests/greeter_drawing.rs` (GPU; skips without one like `tests/drawing.rs`)

**Interfaces:**
- Consumes: Task 5 `scene`, Task 6 `start_greeter` & friends; `DropShaders::{under, over, fake_app, bead, ripple}`, `Text::element`, the bead hover-name drawing in `render.rs`, `Wallpaper::element`.
- Produces: `impl MeniscusState { pub(crate) fn greeter_elements(&mut self, renderer: &mut GlesRenderer, shaders: &DropShaders, page: Size, scale: f64) -> Vec<MeniscusElement> }`
  — topmost first: cursor, then `scene` reversed (Drop = `over` + `fake_app` grey
  0.98 + `under`, each with the shape's alpha; Bead = `bead`; Ring = `ripple`;
  Text = `Text::element`, outlined ones like the bead hover name), then the
  wallpaper. Other monitors: cursor + wallpaper only.

Backends in greeter mode:
- tty: `MeniscusState::new(.., listen = !args.greeter)`; skip `use_memory_file`,
  `serve_motion_default`, `watch_settings`, `publish_outputs_to`,
  `start_session`, startup spawn; `start_greeter(GreeterOptions { paths:
  GreeterPaths::system(), greetd_sock, ready, hardware: true })?` before the loop;
  first `queue_frame` `Ok` → `greeter_frame_shown()`; `DeviceAdded` whose device
  has the keyboard capability → `greeter_keyboard_ready()`; after the loop
  `stop_greeter()` then return `greeter_result()`.
- winit (nested, for looking at it): same calls with `hardware: false`; keyboard
  ready at once.
- offscreen `live`: same with `hardware: false`; and, for screenshots only,
  `MENISCUS_GREETER_KEYS` (read in `offscreen::live` only): its characters are fed
  as keys at start, `\n` = Enter.

- [ ] **Step 1: Write the failing GPU test** `tests/greeter_drawing.rs`:
  `the_login_drop_is_drawn_in_the_middle_over_the_wallpaper` — render the greeter
  scene for one user at 1× on 1920×1080 with a plain test wallpaper; the pixel at
  the drop centre (960, 580) is near white (each channel ≥ 0xf0), a pixel 400 px
  left of it equals the wallpaper, and a typed-bead position is darker than the
  drop centre.
- [ ] **Step 2: Run** `cargo test --test greeter_drawing`. Expected: FAIL (or
  "skipping: no GPU" — then rely on Step 5's screenshots).
- [ ] **Step 3: Implement** `greeter_elements` and the render branch.
- [ ] **Step 4: Implement** the backend changes above.
- [ ] **Step 5: Run** the gate, then screenshots (SP = this session's scratchpad):

```bash
cargo build --release --example fake-greetd
./target/release/examples/fake-greetd $SP/greetd.sock & 
for keys in "" "hunt" "nope\n" "hunter2\n"; do
  GREETD_SOCK=$SP/greetd.sock MENISCUS_GREETER_KEYS="$keys" ./target/release/meniscus \
    --backend offscreen --greeter --ready $SP/ready --shot-after 0.25 --scale 2 --out "$SP/greeter-${keys%\\n}.png"
done
```

  Expected: idle (drop, name, clock, session row, power beads, Safyre wallpaper);
  4 beads; mid-shake with a ripple and "Try again"; mid-swell. The last run's
  `$SP/ready` reads `ready` then `started`. Look at each PNG and describe it in
  the report. Then a nested look: `GREETD_SOCK=$SP/greetd.sock
  ./target/release/meniscus --greeter` inside the current session (winit), type
  a wrong then the right password, click the power beads once (nothing runs).
- [ ] **Step 6: Commit** "greeter mode: draw the login screen".

### Task 8: Package, bump, then switch greetd (safyre-os) — last

**Files:**
- Modify: `packages/meniscus/meniscus.spec`, `packages/meniscus/fetch-sources.sh`,
  `packages/safyre-greeter/safyre-greeter.spec`, the other five lockstep specs,
  `config/greeter/greetd-config.toml`, `tests/package/greeter.bats`,
  `tests/package/meniscus.bats`, `scripts/lib/safyre.sh`
  (`safyre_remove_state`), `tests/scripts/uninstall.bats`

- [ ] **Step 1: Update tests** (still failing against the old specs):
  meniscus.bats `meniscus --help` output (stderr, exit 2) contains `--greeter`;
  greeter.bats `rpm -q --requires safyre-greeter` has `meniscus >=` the new
  release; uninstall.bats: uninstall removes `/var/lib/safyre-greeter/state.toml`
  (stubbed `rm -f` call, same style as the ReGreet state line).
- [ ] **Step 2: Run** `make clean && make test-packages` and `bats tests/scripts`.
  Expected: those tests FAIL.
- [ ] **Step 3: Controller only (needs push):** merge meniscus
  `standalone-greeter` to main, push; pin the commit in `meniscus.spec` +
  `fetch-sources.sh` (recompute sha256 as for earlier releases); Release = next
  number at that time (`0.25.<date>git<short>` if screenshots shipped as 0.24);
  changelog "A login screen mode (--greeter) run by greetd: one drop with your
  name and a bead password field, the clock above, sessions bottom-left, sleep /
  restart / shut down bottom-right." Rebuild the `License:` tag from
  `%cargo_license_summary` if serde_json's dependencies added a licence.
- [ ] **Step 4: Package**: safyre-greeter `Requires: meniscus >= 0.1.0-<that
  release>`, Summary "Safyre login screen (meniscus, with ReGreet as fallback)",
  description rewritten to say the same; `safyre_remove_state` also removes
  `/var/lib/safyre-greeter/state.toml`; the six lockstep Releases +1 with changelog
  "Rebuilt in step with safyre-greeter (meniscus login screen)". **greetd config
  unchanged in this step.**
- [ ] **Step 5: Run** the safyre-os gate. Expected: all pass.
- [ ] **Step 6: Commit** "Package the meniscus login screen (greetd still runs ReGreet)".
- [ ] **Step 7: The switch, alone in its own commit.** Change only
  `config/greeter/greetd-config.toml`: `command = "/usr/bin/safyre-greeter"`, and
  rewrite its header comment (greetd runs safyre-greeter, which runs meniscus and
  falls back to ReGreet by itself; to force ReGreet: `sudo touch
  /etc/safyre/greeter-use-regreet`). Change only the matching test in
  greeter.bats: the command is `/usr/bin/safyre-greeter`, which is executable, and
  `safyre-greeter --check` passes.
- [ ] **Step 8: Run** the safyre-os gate. Expected: all pass.
- [ ] **Step 9: Commit** "Login screen: meniscus, falling back to ReGreet".
  Revert in one step: `git revert <this commit>` (plus the usual Release bump to
  ship it); on the Mac, without any rebuild: `sudo touch
  /etc/safyre/greeter-use-regreet`.

Shipping (controller, not a task step): COPR order meniscus, then the six
lockstep packages; all must succeed.

## Owner / controller live checks (not task steps)

Text consoles on Fedora are drawn by kmscon, so meniscus can't take the screen
from one (README). So the stub run goes through the login screen instead:
1. Before shipping Task 8, as a dev session: a `/usr/share/wayland-sessions/greeter-test.desktop`
   whose Exec runs `fake-greetd` on a socket in `$XDG_RUNTIME_DIR` and then
   `GREETD_SOCK=<that socket> meniscus --backend tty --greeter --ready <file>`.
   Log in to it from ReGreet: the login drop appears on the real screen; wrong
   password shakes; right one swells and exits back to ReGreet. Remove the file
   afterwards.
2. After upgrading to the switched package: reboot; the meniscus login screen
   appears; log in to Safyre. Then test the fallback for real: `sudo touch
   /etc/safyre/greeter-use-regreet`, log out → ReGreet; `sudo rm` it, log out →
   meniscus. Last resort if both fail: Ctrl+Alt+F2 text console login.
   Logs: `/var/log/safyre-greeter/meniscus/meniscus.log`, `journalctl -t safyre-greeter`.
