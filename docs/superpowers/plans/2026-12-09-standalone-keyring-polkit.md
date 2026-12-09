# Keyring + Safyre password prompt Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Saved passwords work in the Safyre session, and the password prompt for
`pkexec` is a Safyre-made drop instead of KDE's polkit agent.

**Architecture:** Keyring = Fedora's gnome-keyring, unlocked by greetd's existing
PAM lines (`/usr/lib/pam.d/greetd` already has `-auth optional pam_gnome_keyring.so`
and `-session optional pam_gnome_keyring.so auto_start`; only the package is
missing). Password prompt = a second binary in the safyre-settings crate,
`safyre-polkit-agent`: a polkit authentication agent on the system bus (zbus,
blocking API) that talks to polkit's helper and shows one round drop drawn with
Settings' existing renderer. meniscus gives that drop "prompt" rules and starts the
agent instead of KDE's.

**Tech Stack:** Rust 2024, zbus 5 (blocking), winit 0.30 + glow (existing Settings
renderer), Smithay (meniscus), RPM specs + bats (safyre-os), COPR.

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-09-safyre-standalone-design.md`
(§7.1 keyring, §7.2 password prompt).

## Global Constraints

- Repos: `~/safyre-os` (packaging, tests), `~/safyre-settings` (agent),
  `~/meniscus` (rules + start). Work on a branch `standalone-auth` in each repo
  that changes; nothing is pushed or built on COPR without the controller's OK.
- Each repo's gate before every commit: `cargo fmt --check`, `cargo clippy
  --all-targets -- -D warnings`, ONE `cargo test` run, check its status. safyre-os:
  `make lint`, `bats tests/scripts`, `make clean && make test-packages` (check
  `git status` for `??` first: test-packages copies untracked files).
- safyre-settings keeps `unsafe_code = "deny"` (GL code in `render` is the existing
  exception; add no new unsafe).
- Copy is plain English, sentence case, black/white/grey only.
- The agent binary installs to `/usr/libexec/safyre-polkit-agent`; Wayland app_id
  `safyre-polkit-agent`.
- Never log or print a typed password; clear the typed buffer after sending it.
- Lockstep six safyre-os packages (session, theme, branding, plymouth-theme,
  desktop, greeter) must share Version-Release (`tests/scripts/lockstep.bats`).
- Mac: Fedora 45 aarch64, polkit 127 (agent helper reached through
  `/run/polkit/agent-helper.socket`, fallback `/usr/lib/polkit-1/polkit-agent-helper-1`).

## Review Focus

1. Wrong password, then the right one: each try needs a fresh helper session (the
   helper exits after FAILURE); the second try must succeed.
2. The asking app gives up (`CancelAuthentication`) while the drop is open: the drop
   closes, the next request still works.
3. Two requests at once (e.g. two `pkexec` in a row): one drop at a time, the second
   waits and then shows.
4. Esc, or the drop closed with Super+Q: the app gets polkit's "cancelled" error,
   nothing hangs.
5. Passwords with spaces, non-ASCII, and an empty Enter: sent byte-exact; empty
   Enter does nothing.

---

### Task 1: Keyring (safyre-os)

**Files:**
- Modify: `packages/safyre-session/safyre-session.spec` (Requires, %changelog)
- Modify: the other five lockstep specs (Release 6 → 7, changelog line "Rebuilt in
  step with safyre-session 0.1.0-7 (keyring).")
- Test: `tests/package/session.bats`

- [ ] **Step 1: Write the failing test** in `tests/package/session.bats`

```bash
@test "saved passwords work: gnome-keyring is installed and greetd's login unlocks it" {
  rpm -q --requires safyre-session | grep -qx gnome-keyring
  rpm -q --requires safyre-session | grep -qx gnome-keyring-pam
  [ -f /usr/lib64/security/pam_gnome_keyring.so ] || [ -f /usr/lib/security/pam_gnome_keyring.so ]
  grep -Eq '^-?auth +optional +pam_gnome_keyring\.so' /usr/lib/pam.d/greetd
  grep -Eq '^-?session +optional +pam_gnome_keyring\.so +auto_start' /usr/lib/pam.d/greetd
  [ -f /usr/share/dbus-1/services/org.freedesktop.secrets.service ]
}
```

(If the container doesn't install greetd with safyre-session, add `greetd` to the
test's install line the way `tests/in-container.sh` does for other tested packages.)

- [ ] **Step 2: Run** `make clean && make test-packages`. Expected: this test FAILS
  (no such requires).
- [ ] **Step 3: Add** `Requires: gnome-keyring` and `Requires: gnome-keyring-pam`
  to safyre-session with the comment "Saved passwords (Secret Service), unlocked by
  the login password through greetd's PAM file." Bump the six lockstep Releases to 7;
  changelog "Apps can save passwords: gnome-keyring, unlocked when you log in."
- [ ] **Step 4: Run** `bats tests/scripts && make lint && make clean && make test-packages`.
  Expected: all pass.
- [ ] **Step 5: Commit** "Saved passwords: gnome-keyring, unlocked at login".

Owner live check after ship (controller writes it in the hand-off, not a code step):
log out/in, `secret-tool store --label=test safyre test` (type a value), then
`secret-tool lookup safyre test` prints it; `busctl --user status org.freedesktop.secrets` shows gnome-keyring-daemon.

### Task 2: Helper session (safyre-settings)

**Files:**
- Create: `src/polkit/mod.rs`, `src/polkit/helper.rs`
- Modify: `src/lib.rs` (`pub mod polkit;`)
- Test: unit tests in `src/polkit/helper.rs`; fake helper script in `tests/fake-helper.sh`

**Interfaces:**
- Produces:
  - `pub enum HelperLine { Ask { echo: bool, text: String }, Error(String), Info(String), Success, Failure }`
  - `pub fn parse_line(line: &str) -> Option<HelperLine>`
  - `pub struct HelperSession` with
    `pub fn start(user: &str, cookie: &str) -> std::io::Result<HelperSession>`,
    `pub fn next(&mut self) -> std::io::Result<HelperLine>` (blocks for the next line;
    EOF = `Failure`), `pub fn answer(&mut self, reply: &str) -> std::io::Result<()>`
  - Env override for tests: `SAFYRE_POLKIT_HELPER` = path of a program to spawn
    instead (skips the socket).

- [ ] **Step 1: Read polkit 127's `src/polkitagent/polkitagentsession.c`** (and
  `polkitagenthelperprivate.c`) from the polkit source (`dnf download --source polkit`
  or github.com/polkit-org/polkit tag 127). Write down in `helper.rs`'s module doc the
  exact handshake for (a) the socket (what is written after connecting: user name,
  cookie, order, newlines) and (b) the spawned helper (argv user name, cookie on
  stdin), and the reply format (one line per answer). The code must match this.
- [ ] **Step 2: Write failing tests**

```rust
#[test]
fn parses_every_helper_line() {
    assert_eq!(parse_line("PAM_PROMPT_ECHO_OFF Password: "),
        Some(HelperLine::Ask { echo: false, text: "Password:".into() }));
    assert_eq!(parse_line("PAM_PROMPT_ECHO_ON Login: "),
        Some(HelperLine::Ask { echo: true, text: "Login:".into() }));
    assert_eq!(parse_line("PAM_ERROR_MSG Account locked"), Some(HelperLine::Error("Account locked".into())));
    assert_eq!(parse_line("PAM_TEXT_INFO Touch the key"), Some(HelperLine::Info("Touch the key".into())));
    assert_eq!(parse_line("SUCCESS"), Some(HelperLine::Success));
    assert_eq!(parse_line("FAILURE"), Some(HelperLine::Failure));
    assert_eq!(parse_line("garbage"), None);
}

#[test]
fn a_session_asks_takes_the_answer_byte_exact_and_succeeds() {
    // tests/fake-helper.sh: prints PAM_PROMPT_ECHO_OFF Password: , reads one line,
    // writes it to $FAKE_OUT, prints SUCCESS if it equals "pä ss word" else FAILURE.
    // SAFYRE_POLKIT_HELPER points at it; FAKE_OUT at a tempfile.
    let mut s = HelperSession::start("safyre", "cookie-1").unwrap();
    assert!(matches!(s.next().unwrap(), HelperLine::Ask { echo: false, .. }));
    s.answer("pä ss word").unwrap();
    assert_eq!(s.next().unwrap(), HelperLine::Success);
    // fake helper also records argv and the cookie it got: assert "safyre" and "cookie-1"
}

#[test]
fn a_helper_that_dies_counts_as_failure() { /* fake helper exits early → next() == Failure */ }
```

  (Tests that set `SAFYRE_POLKIT_HELPER` must not run in parallel with each other:
  use one test fn or a `static Mutex`.)
- [ ] **Step 3: Run** `cargo test polkit::helper`. Expected: FAIL (module missing).
- [ ] **Step 4: Implement** `parse_line` (strip the prefix and trailing whitespace)
  and `HelperSession` (socket first, then the setuid helper; `SAFYRE_POLKIT_HELPER`
  forces spawn of that program). Never `eprintln!` an answer.
- [ ] **Step 5: Run** the gate. Expected: PASS.
- [ ] **Step 6: Commit** "polkit: talk to polkit's helper".

### Task 3: The agent on D-Bus (safyre-settings)

**Files:**
- Create: `src/polkit/agent.rs`, `src/polkit/queue.rs`
- Modify: `Cargo.toml` (add `zbus = { version = "5", default-features = false, features = ["blocking-api", "async-io"] }`)

**Interfaces:**
- Consumes: Task 2 `HelperSession`, `HelperLine`.
- Produces:
  - `pub struct Request { pub cookie: String, pub message: String, pub user: String }`
  - `pub enum Outcome { Done, Cancelled }`
  - `pub fn pick_user(identities: &[(String, std::collections::HashMap<String, zbus::zvariant::OwnedValue>)], my_uid: u32) -> Option<u32>`
    — the current user's uid if it is a `unix-user` in the list, else the first
    `unix-user`; `None` if there is none.
  - `pub struct Queue` (pure): `push(Request) -> bool` (true = show now),
    `cancel(cookie: &str) -> CancelEffect { CloseShown, DropWaiting, Unknown }`,
    `finish() -> Option<Request>` (next to show), `shown() -> Option<&Request>`.
  - `pub fn register(ui: std::sync::mpsc::Sender<UiEvent>) -> anyhow::Result<zbus::blocking::Connection>`
    with `pub enum UiEvent { Show(Request), Close { cookie: String } }`, and
    the UI answers through `pub fn reply(cookie: &str, outcome: Outcome)`
    (a process-wide map of cookie → `std::sync::mpsc::Sender<Outcome>`).
  - Object path `/org/safyre/PolicyKit1/AuthenticationAgent`; locale from `LANG`
    (default `en_US.UTF-8`); subject = `("unix-session", {"session-id": <XDG_SESSION_ID>})`,
    falling back to logind's `GetSessionByPID(own pid)` if unset.

- [ ] **Step 1: Write failing tests**

```rust
#[test]
fn picks_me_when_i_am_listed_else_the_first_user() { /* [(unix-group..),(unix-user 1001),(unix-user 1000)], my 1000 → Some(1000); my 5 → Some(1001); groups only → None */ }

#[test]
fn second_request_waits_until_the_first_finishes() {
    let mut q = Queue::default();
    assert!(q.push(req("a")));
    assert!(!q.push(req("b")));
    assert_eq!(q.shown().unwrap().cookie, "a");
    assert_eq!(q.finish().unwrap().cookie, "b");
    assert!(q.finish().is_none());
}

#[test]
fn cancelling_the_shown_one_closes_it_and_a_waiting_one_is_dropped() {
    // push a, b; cancel("b") == DropWaiting; cancel("a") == CloseShown; cancel("zz") == Unknown
}
```

- [ ] **Step 2: Run** `cargo test polkit`. Expected: FAIL.
- [ ] **Step 3: Implement** `pick_user`, `Queue`, and `register`: zbus blocking
  `Connection::system()`, serve `org.freedesktop.PolicyKit1.AuthenticationAgent`
  (`BeginAuthentication(s action_id, s message, s icon_name, a{ss} details, s cookie,
  a(sa{sv}) identities)` blocks until its `Outcome`; `Done` → return `()`,
  `Cancelled` → D-Bus error `org.freedesktop.PolicyKit1.Error.Cancelled`;
  `CancelAuthentication(s cookie)` → `UiEvent::Close`), then call
  `org.freedesktop.PolicyKit1.Authority.RegisterAuthenticationAgent(subject, locale, path)`.
  uid → name with `rustix`-free std (`/etc/passwd` lookup via `getent passwd <uid>`
  through `std::process::Command`).
- [ ] **Step 4: Run** the gate. Expected: PASS.
- [ ] **Step 5: Commit** "polkit: the agent on D-Bus".

### Task 4: The prompt drop (safyre-settings)

**Files:**
- Create: `src/polkit/prompt.rs` (pure state + scene), `src/bin/safyre-polkit-agent.rs`
- Modify: `src/app.rs` only if a renderer/window helper must become `pub` to share it.

**Interfaces:**
- Consumes: Tasks 2–3; `render::Renderer::{new, set_scale, draw}`, `scene::{Scene, Item, Oval}`.
- Produces:
  - `pub struct Prompt { pub message: String, pub user: String, typed: String, pub state: PromptState, ripple_at: Option<Instant> }`
  - `pub enum PromptState { Typing, Checking, Wrong, Note(String) }`
  - `pub enum Key { Char(char), Backspace, Enter, Escape }`,
    `pub enum Action { None, Submit(String), Cancel }`
  - `impl Prompt { pub fn new(message: &str, user: &str) -> Prompt; pub fn key(&mut self, k: Key) -> Action; pub fn wrong(&mut self, now: Instant); pub fn note(&mut self, text: &str); pub fn scene(&self, w: f32, h: f32, now: Instant) -> Scene }`
  - Window: app_id `safyre-polkit-agent`, title "Password needed", 360×360 logical.

- [ ] **Step 1: Write failing tests**

```rust
#[test]
fn typing_shows_beads_not_letters_and_enter_submits_then_clears() {
    let mut p = Prompt::new("Install Discord.rpm", "safyre");
    for c in "pä ss".chars() { assert_eq!(p.key(Key::Char(c)), Action::None); }
    let s = p.scene(360.0, 360.0, Instant::now());
    assert_eq!(count_beads(&s), 5);
    assert!(!scene_text(&s).contains("pä"));
    assert_eq!(p.key(Key::Enter), Action::Submit("pä ss".into()));
    assert_eq!(p.state, PromptState::Checking);
    assert_eq!(count_beads(&p.scene(360.0, 360.0, Instant::now())), 0);
}

#[test]
fn empty_enter_does_nothing_and_escape_cancels() { /* Enter on empty → None; Escape → Cancel */ }

#[test]
fn wrong_password_ripples_and_says_try_again() {
    // after wrong(now): state Wrong, scene text contains "Try again", scene.animating at now+100ms, not at now+1s
}

#[test]
fn the_message_and_user_are_shown() { /* scene text contains "Install Discord.rpm" and "safyre" */ }
```

  (`count_beads` / `scene_text` are test helpers over `Scene.items`.)
- [ ] **Step 2: Run** `cargo test polkit::prompt`. Expected: FAIL.
- [ ] **Step 3: Implement** `Prompt` (keys ignored while `Checking`; typed buffer
  overwritten with zeros then cleared on submit/drop) and its scene: one round
  frame (oval with rx == ry), message wrapped at the top, user name, a field row
  where each typed char is a small bead, "Try again" under it when `Wrong`, a ring
  ripple for 600 ms after `wrong`. Reuse Settings' `Item` kinds only.
- [ ] **Step 4: Implement the binary** `src/bin/safyre-polkit-agent.rs`: `register`
  at start (if registering fails because another agent is registered for the
  session, print one line and exit 0); a winit event loop with no window until a
  `UiEvent::Show`; one window per shown request; Enter → run a `HelperSession` on a
  worker thread (answer every `Ask` with the typed password, `Info`/`Error` →
  `note`), `Success` → `reply(cookie, Done)` and close, `Failure` → `wrong()` and
  keep the window (next Enter starts a fresh session); Escape or window close →
  `reply(cookie, Cancelled)`; `UiEvent::Close` → close without replying; after
  closing, show the next queued request. `--help` prints usage.
  `SAFYRE_POLKIT_DEMO=1`: skip D-Bus and show `Prompt::new("Demo: install
  something", <user>)` at once (Enter = `wrong()`, Esc exits) — used for screenshots
  in Task 5.
- [ ] **Step 5: Run** the gate, then a live check inside the current meniscus session:
  `cargo build --release && ./target/release/safyre-polkit-agent & ; pkexec true`
  (stop KDE's agent first: `pkill -f polkit-kde-authentication-agent-1`; restart it
  afterwards). Expected: the drop appears, the right password makes `pkexec true`
  exit 0; Esc makes it exit 126. Report what was seen; a screenshot with
  `spectacle -b -n -f -o /tmp/claude-1000/.../prompt.png` if possible.
- [ ] **Step 6: Commit** "polkit: Safyre's password prompt".

### Task 5: meniscus prompt rules and start-up (meniscus)

**Files:**
- Modify: `src/model/bindings.rs` (new `is_prompt`), `src/model/mod.rs`
  (`place_centre`, prompt can't be put away, never wired), `src/shell/handlers.rs`
  (map-time placement, initial size chosen by the app like gadgets),
  `src/shell/memory.rs` (never remember a prompt's place), `src/shell/session.rs`
  (which agent starts).

**Interfaces:**
- Produces:
  - `pub fn is_prompt(app_id: &str) -> bool` (`== "safyre-polkit-agent"`)
  - `impl Page { pub fn place_centre(&mut self, id: WindowId) }` — round, centred on
    the page, on top, focused (overlap allowed: it is above everything).
  - `pub const POLKIT_AGENTS: &[&str] = &["/usr/libexec/safyre-polkit-agent", "/usr/libexec/kf6/polkit-kde-authentication-agent-1"];`
    and `plan(..., polkit_agent: Option<&str>, ...)` — the first that exists is
    started (session start passes `POLKIT_AGENTS.iter().find(exists)`).

- [ ] **Step 1: Write failing tests**

```rust
#[test] fn the_safyre_prompt_is_a_prompt() { assert!(is_prompt("safyre-polkit-agent")); assert!(!is_prompt("safyre-settings")); }
#[test] fn a_prompt_opens_round_in_the_middle_on_top_and_focused() { /* page 1000x800 with two drops; map prompt → drop.round, centre (500,400), top of stack, focused */ }
#[test] fn a_prompt_gets_no_wire_and_cannot_be_put_away() { /* wire attempt to/from prompt refused; put_away(prompt) leaves it shown */ }
#[test] fn the_safyre_agent_starts_and_kde_s_only_without_it() {
    let p = plan("wayland-1", None, Some(MAKO_CONFIG), Some(POLKIT_AGENTS[0]));
    assert_eq!(p.helpers[1], vec![POLKIT_AGENTS[0]]);
    let p = plan("wayland-1", None, Some(MAKO_CONFIG), None);
    assert!(p.helpers.iter().all(|h| !POLKIT_AGENTS.contains(&h[0].as_str())));
}
```

  Replace the old `the_polkit_agent_starts_when_installed` test with the last one.
- [ ] **Step 2: Run** `cargo test`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement** following how gadgets (`is_gadget`) and Settings
  (`is_settings_app`) are special-cased today; a prompt also skips wheel-launch
  wiring and `memory` saves.
- [ ] **Step 4: Run** the gate, plus an offscreen shot:
  `./target/release/meniscus --backend offscreen --shot-after 3 --scale 2 --out /tmp/claude-1000/.../prompt-meniscus.png -- env SAFYRE_POLKIT_DEMO=1 ~/safyre-settings/target/release/safyre-polkit-agent`
  (demo mode from Task 4).
  Expected: a round drop in the middle of the page.
- [ ] **Step 5: Commit** "Password prompts open round in the middle, on top".

### Task 6: Package and ship (safyre-os)

**Files:**
- Modify: `packages/safyre-settings/safyre-settings.spec` (install
  `target/rpm/safyre-polkit-agent` → `%{_libexecdir}/safyre-polkit-agent`,
  `%files`, `Requires: polkit >= 127`, changelog), `packages/meniscus/meniscus.spec`
  (pin + changelog), `packages/safyre-session/safyre-session.spec`
  (`Requires: safyre-settings >= 0.1.0-0.4`, drop `Requires: polkit-kde`, Release 8
  + the five others), `config/niri/config.kdl` (spawn `/usr/libexec/safyre-polkit-agent`
  instead of KDE's), `tests/package/session.bats`, `tests/package/settings.bats`
  (or whichever file tests safyre-settings).

- [ ] **Step 1: Update tests**: session.bats "a polkit agent starts with the
  session" now greps `spawn-at-startup "/usr/libexec/safyre-polkit-agent"`, requires
  `safyre-settings`, and `! rpm -q --requires safyre-session | grep -qx polkit-kde`;
  settings test: `[ -x /usr/libexec/safyre-polkit-agent ]` and
  `/usr/libexec/safyre-polkit-agent --help` exits 0.
- [ ] **Step 2: Run** `make clean && make test-packages` with the specs still old.
  Expected: those tests FAIL.
- [ ] **Step 3: Controller only (needs push):** push the `standalone-auth` branches
  merged to main in safyre-settings and meniscus; pin both commits in their specs
  (`fetch-sources.sh` sha256 recomputed, as for earlier releases); update the specs
  and niri config as listed.
- [ ] **Step 4: Run** `bats tests/scripts && make lint && make clean && make test-packages`.
  Expected: all pass.
- [ ] **Step 5: Commit, push, COPR**: build order safyre-settings, meniscus, then the
  six lockstep packages; all must succeed.

Owner live check after ship: upgrade, log out/in; Files → install an RPM (or
`pkexec true`): the drop appears in the middle; wrong password ripples; right one
works; Esc cancels.
