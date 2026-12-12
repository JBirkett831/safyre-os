# Safyre First-Start Setup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A brand-new Safyre with no people accounts shows one meniscus drop (Wi-Fi only if offline, then name + password). Enter creates the account through a locked-down root helper and logs straight into the desktop.

**Architecture:** meniscus `--greeter` gains a *setup mode*: a pure state machine (`model::setup`) drawn with the login screen's shapes. A new root binary, `safyre-setup-helper`, is socket-activated by systemd and serves only the `greetd` user, only while there are zero people accounts. After the account is made, the existing greetd login path runs with the new name and password. meniscus also starts following the system keyboard layout everywhere.

**Tech Stack:** Rust (meniscus crate, smithay, serde_json), systemd socket units, SELinux CIL, bash wrapper, bats, RPM specs, COPR.

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-11-safyre-setup-design.md` (safyre-os 1a5b4f7). Read it before every task.

**Repos:** `~/meniscus` (Tasks 1–8) and `~/safyre-os` (Tasks 9–11). Work on branch `setup` in each. Task 12 (ship) is done by the top level only.

## Global Constraints

- The setup screen's only words are `your name`, `password`, `not now`. English only. No other text, no help, no technical words.
- Password is typed once, with a show/hide eye. There is no strength check and no confirm field. Rules: the name needs at least one letter, and the password must not be empty. A failed rule gives a shake with no message.
- The first account gets a home folder and is in `wheel`. The display name goes in GECOS.
- Account name: the first word of the display name, lowercased, accents folded to ASCII, `[a-z0-9]` only. Empty becomes `user`. If the name is taken or reserved, `2`, `3`, … are appended.
- Time zone: one GET of `https://geoip.fedoraproject.org/city`. Its `time_zone` is used only if `/usr/share/zoneinfo/<tz>` exists, and set with `timedatectl set-timezone`. No retry after a success, never after setup, and it never delays the UI.
- Helper: serves only peers with the `greetd` uid (`SO_PEERCRED`), and only while there are zero people accounts, checked on **every** request. There is no "setup done" flag. Commands run with argument lists, never a shell. The password goes over stdin.
- A password never reaches a log: every type carrying it has a hand-written `Debug` that hides it, and it is wiped after use (the `flow.rs` `wipe` pattern).
- Lock mode never enters setup.
- Keyboard precedence: `/etc/safyre/greeter.toml` or the user's settings `[keyboard]` layouts if non-empty, else the system layout, else xkb's default.
- meniscus edition 2024, clippy `-D warnings` clean (`cargo clippy --all-targets -- -D warnings`), `cargo test --lib` green after every task.

## Review Focus

1. **An existing account appears mid-setup** (e.g. a second greeter or a text fallback made one): the helper must refuse `create-account`, and the drop shakes. Test in Task 6.
2. **A name that folds to nothing** ("李雷", "!!!") or **collides with a system account** ("root", "Daemon Smith" → `daemon`): the account name must be `user` or carry a suffix, never a system name. Test in Task 1.
3. **The helper is not running or its socket is missing** (unit failed): setup must not hang. The drop shakes on Enter and the journal says why. Test in Task 5.
4. **A Wi-Fi password is wrong, or the network vanished:** shake, stay on the network list, and "not now" still works. Test in Task 3.
5. **A system layout with several layouts or a variant** (`XkbLayout "us,de"`, `XkbVariant ",nodeadkeys"`): it must parse into matching lists, or meniscus falls back to the default without crashing. Test in Task 7.

---

### Task 1: Account name and input rules (meniscus)

**Files:**
- Create: `src/model/setup/mod.rs` (module root, re-exports), `src/model/setup/account.rs`
- Modify: `src/model/mod.rs` (add `pub mod setup;`)

**Interfaces:**
- Produces:
  - `pub fn account_name(display: &str, taken: impl Fn(&str) -> bool) -> String`
  - `pub fn valid_display(display: &str) -> bool` (at least one alphabetic char after trim)
  - `pub fn valid_password(p: &str) -> bool` (non-empty)
  - `pub const RESERVED: &[&str]` = `["root","admin","administrator","user0","nobody","greetd","daemon","bin","sys","sync","games","man","lp","mail","news","uucp","proxy","www","backup","list","irc","gnats","sudo","wheel","guest"]` (the helper also treats every `/etc/passwd` name as taken)

- [ ] **Step 1: Write failing tests** in `account.rs`:
  - `account_name("Joëlle Smith", |_| false) == "joelle"`
  - `account_name("  Ana  ", |_| false) == "ana"`
  - `account_name("李雷", |_| false) == "user"` and `account_name("!!!", |_| false) == "user"`
  - `account_name("Root Beer", |n| RESERVED.contains(&n)) == "root2"`
  - `account_name("ana", |n| n == "ana" || n == "ana2") == "ana3"`
  - `account_name("Ana-Maria", |_| false) == "anamaria"`
  - `account_name("Øyvind", |_| false) == "oyvind"`
  - `valid_display("  ") == false`, `valid_display("4") == false`, `valid_display("Al") == true`
  - `valid_password("") == false`, `valid_password(" ") == true`
- [ ] **Step 2:** `cargo test --lib model::setup::account` → FAIL (not defined).
- [ ] **Step 3: Implement.** Folding uses a hand-written table for Latin-1 Supplement and Latin Extended-A (à→a, ß→ss, æ→ae, ø→o, đ→d, ł→l, œ→oe, …). It adds no new crate. Characters outside the table are dropped. The result is cut to 32 chars before any suffix.
- [ ] **Step 4:** Tests PASS, clippy clean.
- [ ] **Step 5:** Commit `feat(setup): account names and input rules`.

### Task 2: Helper protocol (meniscus)

**Files:**
- Create: `src/model/setup/protocol.rs`

**Interfaces:**
- Produces (serde JSON, one object per line, `#[serde(tag="type", rename_all="snake_case")]`):
  - `pub enum SetupRequest { Status, WifiList, WifiJoin { ssid: String, password: Option<String> }, CreateAccount { display: String, password: String } }`
  - `pub enum SetupResponse { Status { online: bool }, Networks { list: Vec<Network> }, Joined, Created { account: String }, Refused { why: String } }`
  - `pub struct Network { pub ssid: String, pub secured: bool, pub signal: u8 }` (signal 0–100)
  - `pub const SOCKET: &str = "/run/safyre/setup.sock";`
  - `pub fn encode(r: &SetupRequest) -> String` (JSON + `\n`) and `pub fn decode_response(line: &str) -> Result<SetupResponse, String>`. The helper side uses `decode_request` / `encode_response`, with the same shape.
- [ ] **Step 1: Tests:** round-trip each variant, and `format!("{:?}", CreateAccount{password:"hunter2"..})` and `WifiJoin{password:Some("hunter2")}` do not contain `hunter2`. Unknown `type` gives `Err`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement, with a hand-written `Debug` for `SetupRequest`, following `greeter/protocol.rs`. **Step 4:** PASS. **Step 5:** Commit `feat(setup): helper protocol`.

### Task 3: Setup state machine (meniscus)

**Files:**
- Create: `src/model/setup/flow.rs`

**Interfaces:**
- Consumes: Task 1 rules, Task 2 types, `greeter::flow::Key`.
- Produces:
  - `pub enum Field { Name, Password }`
  - `pub enum Stage { Waiting, Wifi { networks: Vec<Network>, chosen: Option<usize> }, Name { field: Field, show: bool }, Creating, Created { account: String } }`
    - `Waiting`: asked `Status` and has no answer yet. It draws the empty page.
  - `pub enum SetupEffect { Send(SetupRequest), Shake(ShakeWhat), LogIn { account: String, password: String } }` with a hand-written `Debug` hiding the password
  - `pub enum ShakeWhat { Field(Field), Network }`
  - `pub enum SetupTarget { Network(usize), NotNow, Eye, Finish, Field(Field) }` (for clicks; power beads stay the greeter's `Target::Power`)
  - `pub struct Setup { pub stage: Stage, pub shake: Option<(ShakeWhat, u64)>, /* name, password, wifi_password: private, wiped */ }`
  - `impl Setup { pub fn new() -> (Setup, Vec<SetupEffect>) /* sends Status */; pub fn key(&mut self, k: Key, now: u64) -> Vec<SetupEffect>; pub fn click(&mut self, t: SetupTarget, now: u64) -> Vec<SetupEffect>; pub fn reply(&mut self, r: SetupResponse, now: u64) -> Vec<SetupEffect>; pub fn helper_gone(&mut self, now: u64); pub fn name_len(&self) -> usize; pub fn shown_name(&self) -> &str; pub fn password_len(&self) -> usize; pub fn shown_password(&self) -> Option<&str> /* Some only when show */; pub fn wifi_password_len(&self) -> usize; pub fn animating(&self, now: u64) -> bool }`
  - `pub const SHAKE_MS: u64 = 600;` (same as `WRONG_MS`)
- Transitions:
  - `Status{online:true}` → `Name`
  - `Status{online:false}` → sends `WifiList`, then `Networks` → `Wifi`
  - `Wifi`:
    - click `Network(i)`, secured: `chosen=Some(i)`; typing goes to `wifi_password`, and Enter sends `WifiJoin`
    - click `Network(i)`, open: sends `WifiJoin` at once
    - `Joined` → `Name`
    - `Refused` → `Shake(Network)`, then wipe the Wi-Fi password and set `chosen=None`
    - `NotNow` or Escape with nothing chosen → `Name`
  - `Name`:
    - Enter or Tab on Name → Password
    - Enter on Password, or `Finish`: if invalid → `Shake(Field(the bad one))`, else → `Creating` + `Send(CreateAccount)`
  - `Creating`:
    - `Created{account}` → `Created` + `LogIn{account,password}`, then wipe
    - `Refused` → back to `Name{Password}` + `Shake(Field(Name))`
  - `helper_gone` in `Waiting` → `Name` (the screen still shows). In `Creating` → `Name` + shake. In `Wifi` → `Name`.
- [ ] **Step 1: Tests** (one per transition above). Also:
  - `wifi_wrong_password_shakes_and_keeps_list`
  - `not_now_always_reaches_name`
  - `creating_ignores_keys`
  - `escape_in_name_clears_nothing`
  - `debug_hides_passwords`
  - `max 512 chars per field` (reuse `MAX_TYPED`)
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Commit `feat(setup): setup flow`.

### Task 4: Setup look and offscreen scenes (meniscus)

**Files:**
- Create: `src/model/setup/look.rs`
- Modify: `src/model/greeter/look.rs` (make `Shape`, `drop_centre`, `DROP_SIDE` and the power-bead layout `pub(crate)` if not already), `src/shell/greeter/draw.rs`, `src/backend/offscreen.rs` (`render_greeter` gains a setup variant)

**Interfaces:**
- Consumes: `Setup` (Task 3), greeter `Shape`.
- Produces:
  - `pub fn scene(s: &Setup, page: Size, now: u64) -> Vec<Shape>`
  - `pub fn hit(s: &Setup, p: Point, page: Size) -> Option<SetupTarget>`
  - offscreen: `pub fn render_setup(stage_keys: &str, online: bool, networks: Vec<Network>, out: &Path, scale: f64) -> Result<(), String>`, which runs a fake helper in-process (no socket)
- Look:
  - The name drop is the login drop (same `DROP_SIDE` and centre). Two lines hold the placeholder words, drawn faint when empty. Typed name text, password beads (the login screen's typed beads), the eye at the right of the password line, and a `→` finish mark.
  - Wi-Fi networks are small drops in a row (wrapping), each with its name plus `🔒` drawn as a small lock glyph when secured, ordered by signal. A chosen secured network grows into a field. `not now` is faint text under the row.
  - Shake uses the login screen's wrong-password motion on the target. Power beads are as on the login screen.
- [ ] **Step 1: Tests:** `hit` finds each target at the point where `scene` draws it, `scene` is empty for `Stage::Created` after `SWELL_MS + FADE_MS`, and a shake offsets only the shaken thing.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5:** Render shots: `cargo run -- --backend offscreen --scene setup-name --out /tmp/setup-name.png`, plus `setup-wifi`, `setup-typed` and `setup-shake`. Add the scene names to `cli.rs`'s scene list. Save the PNGs to `.superpowers/sdd/2026-12-11-setup/shots/` for the owner.
- [ ] **Step 6:** Commit `feat(setup): setup look and scenes`.

### Task 5: Setup mode in the greeter shell (meniscus)

**Files:**
- Create: `src/shell/greeter/setup.rs` (client thread + glue)
- Modify: `src/shell/greeter/mod.rs`, `src/model/greeter/mod.rs`

**Interfaces:**
- Consumes: Tasks 2–4, the existing `GreeterMode`.
- Produces:
  - `Greeter::login_now(user: User, sessions: Vec<Session>, password: String) -> Option<(Greeter, Vec<Effect>)>`. It builds a greeter with only that user, puts `password` in the flow and presses Enter. The effects are greetd `CreateSession` + the answer, so the normal flow starts the `safyre` session.
  - `GreeterMode.setup: Option<SetupMode>`, where `SetupMode { setup: Setup, to_helper: Option<mpsc::Sender<SetupRequest>> }`
  - `shell::greeter::setup::spawn_client(path: PathBuf, replies: channel::Sender<SetupReply>) -> mpsc::Sender<SetupRequest>` with `enum SetupReply { Response(SetupResponse), Gone(String) }`. Connecting fails → `Gone`.
  - `GreeterPaths.setup_socket: PathBuf` (default `protocol::SOCKET`)
- Behaviour:
  - In `start_greeter`, when `users.is_empty()` and not locking and sessions exist: start setup instead of failing. Keys, clicks and redraws route to setup while `setup` is `Some`.
  - `SetupEffect::LogIn` → re-read users, find the account, and call `login_now`. Setup is set to `None` once the greeter takes over. `ready` and `started` tell the wrapper as today.
  - Every effect sent to a missing helper → `helper_gone`.
- [ ] **Step 1: Tests (model):**
  - `login_now_sends_create_then_answer` (effects equal `[Send(CreateSession{username}), …]` after the `Secret` prompt reply)
  - `login_now_none_without_sessions`
- [ ] **Step 2: Test (shell, with a temp socket):** `setup_client_reports_gone_when_no_socket` returns `Gone` within 1 s.
- [ ] **Step 3:** Implement. **Step 4:** PASS. Also run `cargo run -- --backend offscreen --greeter` with a temp passwd that has no users, via the `render_greeter` paths, and check that it shows the setup scene and doesn't exit.
- [ ] **Step 5:** Commit `feat(setup): setup mode in the login screen`.

### Task 6: `safyre-setup-helper` (meniscus)

**Files:**
- Create: `src/bin/safyre-setup-helper.rs` (thin main), `src/setup_helper/mod.rs`, `src/setup_helper/system.rs`
- Modify: `src/lib.rs` (`pub mod setup_helper;`), `Cargo.toml` (add a `[[bin]]` for it)

**Interfaces:**
- Consumes: Task 1 (`account_name`, `RESERVED`, validation), Task 2 protocol, `model::greeter::users::{login_range, parse_passwd}`.
- Produces:
  - `pub trait System { fn people(&self) -> Vec<User>; fn passwd_names(&self) -> Vec<String>; fn online(&self) -> bool; fn wifi_list(&self) -> Result<Vec<Network>, String>; fn wifi_join(&self, ssid: &str, password: Option<&str>) -> Result<(), String>; fn add_account(&self, account: &str, display: &str, password: &str) -> Result<(), String>; fn timezone_lookup(&self) -> Option<String>; fn set_timezone(&self, tz: &str) -> Result<(), String>; fn zone_exists(&self, tz: &str) -> bool; }`
  - `pub fn handle(sys: &dyn System, peer_uid: u32, greetd_uid: u32, req: SetupRequest) -> SetupResponse`
  - `pub fn timezone_once(sys: &dyn System)`
  - `pub struct RealSystem` (in `system.rs`), with these commands:
    - `nmcli -t -f CONNECTIVITY general` (`full` = online)
    - `nmcli -t -f SSID,SECURITY,SIGNAL device wifi list --rescan yes`
    - `nmcli --wait 20 device wifi connect <ssid> [password <pw>]`. Pass the password by `--ask` on stdin, never argv.
    - `useradd -m -G wheel -c <display> <account>`, then `chpasswd` with `account:password` on stdin
    - `curl -fsS --max-time 8 https://geoip.fedoraproject.org/city`, parsing `time_zone`
    - `timedatectl set-timezone <tz>`
  - `main` behaviour:
    - Takes the listening fd from systemd (`LISTEN_FDS`), so it is socket activated.
    - Looks up the `greetd` uid in `/etc/passwd`.
    - Spawns `timezone_once` on a thread. It polls `online()` every 2 s for up to 10 min, makes one lookup, then stops.
    - Accepts connections one at a time and reads `SO_PEERCRED` uid.
    - Exits once `people()` is non-empty after a `Created`, after waiting for the time-zone thread (max 10 s).
    - Logs to stderr with the tag `safyre-setup`, never the password.
- Rules in `handle`:
  - The peer is not greetd → `Refused{why:"not the login screen"}`.
  - `people()` is non-empty → `Refused{why:"setup is done"}` for every request.
  - `CreateAccount` validation: invalid display or password → `Refused`.
  - The account name is computed with `taken = RESERVED ∪ passwd_names()`.
- [ ] **Step 1: Tests with a `FakeSystem`:**
  - `refuses_other_peers`
  - `refuses_everything_once_someone_exists` (covers Review Focus 1)
  - `creates_with_derived_name_and_reserved_suffix`
  - `refuses_empty_password`
  - `timezone_sets_only_known_zone`
  - `timezone_lookup_happens_once` (call count = 1 even when called twice)
  - `offline_timezone_never_called`
  - `wifi_join_error_is_refused`
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5:** `cargo build --release --bin safyre-setup-helper`. Commit `feat(setup): root helper`.

### Task 7: Keyboard follows the system layout (meniscus)

**Files:**
- Create: `src/model/system_keyboard.rs`
- Modify: `src/model/mod.rs`, `src/model/settings.rs` (`Keyboard::xkb_with`), `src/shell/mod.rs:290` (initial keyboard), `src/shell/settings.rs:146-170`

**Interfaces:**
- Produces:
  - `pub struct SystemLayout { pub layouts: Vec<String>, pub variants: Vec<String>, pub options: String, pub model: String }`
  - `pub fn parse_xorg_keyboard(text: &str) -> Option<SystemLayout>`. It reads the `XkbLayout`, `XkbVariant`, `XkbOptions` and `XkbModel` options from the `00-keyboard.conf` `InputClass` section.
  - `pub fn system_layout() -> Option<SystemLayout>`. It reads `/etc/X11/xorg.conf.d/00-keyboard.conf`, the file `localectl` writes. No file → `None`.
  - `Keyboard::xkb_with(&self, system: Option<&SystemLayout>) -> (String, String, Option<String>)`: the user's layouts if non-empty, else the system's, else `("", "", None)`.
- Behaviour:
  - `MeniscusState` keeps `system_keyboard: Option<SystemLayout>`, read once at start.
  - The initial `add_keyboard` uses `xkb_with`.
  - `apply_settings` compares and applies through `xkb_with`. On an xkb failure it keeps the previous layout, as today.
- [ ] **Step 1: Tests:**
  - parse Fedora's real file (`Section "InputClass"` … `Option "XkbLayout" "us,de"` / `"XkbVariant" ",nodeadkeys"`) → `layouts ["us","de"]`, `variants ["","nodeadkeys"]` (Review Focus 5)
  - a missing variant gives an empty variants list
  - garbage → `None`
  - `xkb_with` precedence: user first, then system, then empty
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5:** Commit `feat: keyboard follows the system layout when none is set`.

### Task 8: meniscus version and packaging hook (meniscus)

**Files:**
- Modify: `Cargo.toml` (version stays 0.1.0), `README.md` (one paragraph: setup mode + helper), `docs/` if a greeter doc exists

- [ ] **Step 1:** `cargo test --lib`, `cargo clippy --all-targets -- -D warnings`, `cargo build --release` all green.
- [ ] **Step 2:** Commit `docs: setup mode`. The branch `setup` is ready for the whole-branch review.

### Task 9: Units, SELinux and package (safyre-os)

**Files:**
- Create: `config/setup/safyre-setup.socket`, `config/setup/safyre-setup.service`, `config/setup/80-safyre-setup.preset`, `config/setup/safyre-setup.cil`
- Modify: `packages/safyre-greeter/safyre-greeter.spec` (install and enable the units, load the CIL, `Requires: meniscus >= <Task 12 version>`, `Requires: NetworkManager shadow-utils curl`), `packages/meniscus/meniscus.spec` (install `target/rpm/safyre-setup-helper` to `%{_libexecdir}/safyre-setup-helper`), `tests/package/greeter.bats`
- Units:
  - socket: `ListenStream=/run/safyre/setup.sock`, `SocketUser=root`, `SocketGroup=greetd`, `SocketMode=0660`, `RuntimeDirectory=` is not used (a socket unit creates the parent), `Accept=no`, `WantedBy=sockets.target`
  - service: `ExecStart=/usr/libexec/safyre-setup-helper`, `Type=simple`, `ProtectHome=read-only`, `PrivateTmp=yes`, `NoNewPrivileges=yes`, `SyslogIdentifier=safyre-setup`. No `User=`: it runs as root.
  - preset: `enable safyre-setup.socket`
- SELinux CIL: allow the login screen (`xdm_t`) to write the socket file and connect to the helper (`unconfined_service_t`): `(allow xdm_t var_run_t (sock_file (write)))` and `(allow xdm_t unconfined_service_t (unix_stream_socket (connectto)))`. **Confirm on the VM** (Task 11) with `ausearch -m avc -ts recent` and widen only to what is denied.
- [ ] **Step 1: Bats tests** in `tests/package/greeter.bats`:
  - the socket unit is installed and preset-enabled
  - the socket mode is 0660 with group greetd
  - the helper is at `/usr/libexec/safyre-setup-helper`
- [ ] **Step 2:** `make lint` green. `make test-packages` builds and installs in the container and the new bats pass.
- [ ] **Step 3:** Commit `packaging: setup helper units and policy`.

### Task 10: Text fallback in the wrapper (safyre-os + meniscus)

**Files:**
- Modify: `scripts/session/safyre-greeter` (meniscus failed and no people → text setup, then ReGreet), `tests/scripts/greeter.bats`
- Modify (meniscus): `src/bin/safyre-setup-helper.rs` adds `--text` client mode. It runs unprivileged as greetd and talks to the socket. It asks `your name` then `password` (no echo) on the terminal, sends `CreateAccount`, and prints nothing else except a shake as `\a` and re-asking.
- Wrapper rule: in `fallback()`, if `safyre-setup-helper --people` prints `0`, run `/usr/libexec/safyre-setup-helper --text` on the VT first, then exec ReGreet as today. `--people` is a tiny read-only mode: the count of people accounts from `/etc/passwd` + `login.defs`.
- [ ] **Step 1: Bats tests** (stubbed binaries via the existing `SAFYRE_GREETER_*` variables, adding `SAFYRE_GREETER_SETUP=<stub>`):
  - `no people + meniscus fails → text setup runs, then ReGreet`
  - `people exist + meniscus fails → ReGreet only`
- [ ] **Step 2: Rust test:** `--people` counts using a temp passwd (add a `--passwd PATH` testing flag).
- [ ] **Step 3:** FAIL → implement → PASS. Commit in both repos: `feat(setup): text fallback`.

### Task 11: End-to-end on a VM (owner's Mac, KVM)

**Files:**
- Create: `tests/vm/README.md` (how to make and run the test VM), `tests/vm/make-vm.sh`
- `make-vm.sh`:
  - Downloads the Fedora 45 aarch64 Cloud Base image (qcow2), checksum verified.
  - Uses cloud-init only to install Safyre packages from local RPMs (`build/`), set `graphical.target`, then remove the cloud user. That leaves zero people.
  - Boots with `qemu-system-aarch64 -accel kvm -M virt -cpu host -device virtio-gpu-pci -display gtk`.
  - meniscus uses llvmpipe if no GL. Record what works.
- [ ] **Step 1:** Build all RPMs locally (`make srpms` + container rebuilds as in the safyre-voice packaging) and make the VM.
- [ ] **Step 2:** Boot. Expected: the name drop, or Wi-Fi first if the VM has no network (test both by starting with `-nic none`). Type a name and password and press Enter → the desktop. Check:
  - `id <account>` shows `wheel`
  - `getent passwd <account>` GECOS is the display name
  - `timedatectl` shows the geo zone if online, else UTC
  - `journalctl -t safyre-setup` has no password
  - a reboot shows the normal login screen
- [ ] **Step 3:** Fallback check on a fresh VM: `touch /etc/safyre/greeter-use-regreet` (forces the wrapper's `fallback()`) → text setup on the VT, then the ReGreet login with the new account works.
- [ ] **Step 4:** Record results and AVC denials in the ledger. Fix the CIL (Task 9) if needed. Commit `tests: setup VM check`.

### Task 12: Ship (top level only)

- [ ] **Step 1:** Merge `setup` to main in meniscus. Push. Pin the commit and GitHub tarball sha256 in `packages/meniscus/fetch-sources.sh` (re-hash GitHub's tarball, not a local archive). Bump the meniscus Release to `0.34`, plus a changelog line.
- [ ] **Step 2:** In safyre-os: merge `setup`, bump `safyre-greeter` (lockstep rules in the spec), push.
- [ ] **Step 3:** COPR: build meniscus, then safyre-greeter. Wait for both to succeed.
- [ ] **Step 4:** Update `~/TODO.md` (owner test: nothing changes on the existing Mac, because setup never shows when an account exists) and memory.
