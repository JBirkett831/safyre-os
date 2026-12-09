# Settings → Updates Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Settings gets an Updates page (last checked, system + Flatpak updates,
"Update now", "Restart and update"), a once-a-day background check downloads
updates quietly, and one mako notice "Updates are ready" opens Settings → Updates.
This replaces Discover.

**Architecture:** One engine does the work: a third binary in the safyre-settings
crate, `/usr/libexec/safyre-updates <daily|check|apply>`. It drives PackageKit
through `pkcon` (refresh, list, download only, offline update) and Flatpak through
`flatpak`. Everything goes through the crate's `Sys` trait, so it is tested with
`FakeSys`. It writes what it found and what it is doing to a small JSON status file.
systemd user units run it: a timer starts `safyre-updates@daily.service` once a day,
and the page starts `@check` / `@apply`. So the work goes on if Settings is closed,
and the page only reads the status file, lists updates from the cache, and starts
units. "Restart and update" is PackageKit's `Offline.Trigger("reboot")` followed by
`systemctl reboot`. Settings becomes single-instance (a socket in
`$XDG_RUNTIME_DIR`), so clicking the notice brings an open Settings forward on the
Updates page instead of opening a second one.

**Tech Stack:** Rust 2024 (safyre-settings: winit 0.30 + glow, serde_json, std
`File::lock`), PackageKit 1.4.1 (dnf5 backend) via `pkcon`, flatpak 1.18, libnotify
`notify-send`, systemd user units + preset, RPM spec + bats (safyre-os), COPR.

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-09-safyre-standalone-design.md`
(§7.3 Updates; §5 constraints).

## Global Constraints

- Repos: `~/safyre-settings` (engine, page, single instance) and `~/safyre-os`
  (units, packaging, tests). **meniscus is not changed** (checked: a window's
  own xdg-activation token already brings Settings forward, out of its bead
  if put away, with no wire and no travel; see Task 4). Branch `standalone-updates`
  in each repo that changes. Nothing is pushed or built on COPR without the
  controller's OK.
- Each repo's gate before every commit: `cargo fmt --check`, `cargo clippy
  --all-targets -- -D warnings`, ONE `cargo test` run, check its status. safyre-os:
  `make lint`, `bats tests/scripts`, `make clean && make test-packages` (check
  `git status` for `??` first: test-packages copies untracked files).
- safyre-settings keeps `unsafe_code = "deny"`. Pages never touch the computer:
  everything goes through `Sys` in a `Job` (see `src/page.rs`).
- Copy is plain English, sentence case, black/white/grey only. Use the existing
  widget kit; buttons on this page don't glow (`glow: false`), and no `ask()`
  (it glows gold).
- Engine binary: `/usr/libexec/safyre-updates`. Status file:
  `~/.local/state/safyre/updates.json` (`sys.home()` + `.local/state/safyre/updates.json`).
  Lock: `$XDG_RUNTIME_DIR/safyre-updates.lock`. Settings socket:
  `$XDG_RUNTIME_DIR/safyre-settings.sock`.
- Page name "Updates", icon `software-update-available` (Adwaita symbolic; still
  there after Breeze is removed in §7.6). It sits just before About on the ring.
- Never run `dnf` directly and never as root. System packages go only through
  PackageKit's offline update; Flatpaks update live.
- `sudo dnf upgrade --refresh` keeps working; afterwards the page shows nothing
  pending (spec §7.3).
- Release upgrades are text only: no button, no download.
- Facts found on the Mac (2026-12-09): PackageKit 1.4.1, backend `dnf5`; Roles do
  **not** include `get-distro-upgrades`, so a release check has to be our own.
  `pkcon -c -1 -p get-updates` with nothing pending prints `There are no updates
  available at this time.` and **exits 5**. `pkcon -p offline-get-prepared` with
  nothing prepared exits 4. Package lines look like
  `Installed    bash-5.3.15-2.fc45.aarch64 (installed:fedora)`. Flatpaks are in
  the system installation (remote `flathub`; `fedora` too); a user `flathub`
  remote exists with no apps. From a systemd **user** service in the active
  session, `pkcheck` says yes (no password) to `packagekit.system-update`,
  `packagekit.system-sources-refresh`, `Flatpak.app-update` and
  `Flatpak.runtime-update`. `trigger-offline-update` is `allow_active=yes`.
  Power supplies: `macsmc-ac` (Mains), `macsmc-battery` (Battery), two
  `tps6598x-*` (USB). The user manager has `WAYLAND_DISPLAY` (exported by
  `safyre-session`). Discover's notifier is `OnlyShowIn=KDE` and does not run under
  meniscus, so nothing has to be turned off now. `plasma-discover*` is removed with
  Plasma in §7.6.

## Review Focus

1. Updates done by hand (`sudo dnf upgrade --refresh`) after the timer prepared
   them: the page shows nothing pending and offers no "Restart and update", even
   if PackageKit still says `UpdatePrepared = true`.
2. Settings closed, or the page left, in the middle of "Update now": the work keeps
   going (it is a user unit). Reopening shows its progress. A run that died and left
   `busy` with a dead pid doesn't freeze the page on "Downloading…".
3. No network at the catch-up run right after login, or PackageKit failing: no
   notice, no retry loop. The page shows one plain sentence, and the next day's run
   tries again.
4. Unplugged at 25 %: the daily run skips. "Check now" still works. A machine with
   no battery (x86_64 desktop) always runs.
5. The same updates found again the next day: no second notice. New ones: one new
   notice. Clicking the notice while Settings is open brings that window forward on
   Updates (no second Settings window).

---

### Task 1: Update facts and status file (safyre-settings)

**Files:**
- Create: `src/updates/mod.rs` (pure parsers, `Status`, copy helpers)
- Modify: `src/lib.rs` (`pub mod updates;`)
- Test: unit tests in `src/updates/mod.rs`

**Interfaces:**
- Produces (all `pub`, in `crate::updates`):
  - `#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)] struct Pkg { name: String, version: String }`
  - `fn parse_pkcon(text: &str) -> Vec<Pkg>`: the lines after `Results:`; each is
    `<info, may hold a space ("Bug fix")> <nevra> (<repo>)`. Take the last two
    whitespace tokens. Split the NEVRA: `.arch` is the last dot, then
    `name-[epoch:]version-release`. `version` = `version-release` without the epoch.
    Sorted by name, duplicates (same name, other arch) dropped.
  - `fn parse_flatpak(text: &str) -> Vec<Pkg>`: tab-separated
    `name\tapplication\tversion\tbranch`. `name` falls back to `application`,
    `version` falls back to `branch`. Sorted by name.
  - `fn parse_percent(line: &str) -> Option<u8>`: `Percentage:\t42` → 42 (pkcon).
    The last `NN%` in a line → NN (flatpak). Over 100 → `None`.
  - `struct Supply { kind: String, online: Option<bool>, capacity: Option<u8> }`
    and `fn power_ok(s: &[Supply]) -> bool`: true if any `Mains`/`USB` is online,
    or there is no `Battery`, or the highest battery capacity is > 30.
  - `fn ago(then: u64, now: u64) -> String` (unix seconds)
  - `#[derive(Serialize, Deserialize, ...)] enum Busy { Checking, Downloading { percent: Option<u8> }, UpdatingApps { percent: Option<u8> } }`
  - `#[derive(Default, Serialize, Deserialize, ...)] struct Status { checked_at: Option<u64>, system: Vec<Pkg>, apps: Vec<Pkg>, system_ready: bool, apps_ready: bool, release: Option<u32>, busy: Option<(Busy, u32)>, error: Option<String>, notified: Option<String> }`
    (`#[serde(default)]` on every field so old files load)
  - `fn status_path(sys: &dyn Sys) -> PathBuf`, `fn load(sys: &dyn Sys) -> Status`
    (missing or broken file → `Status::default()`),
    `fn save(sys: &dyn Sys, s: &Status) -> std::io::Result<()>` (`write_atomic`)
  - `impl Status { fn fingerprint(&self) -> String; fn ready(&self) -> bool }`.
    `fingerprint` = every `name version` of system then apps, one per line.
    `ready` = something is pending, and `(system.is_empty() || system_ready) && (apps.is_empty() || apps_ready)`.
  - `fn count_text(system: usize, apps: usize) -> String`

- [ ] **Step 1: Write failing tests** (fixtures as consts in the test module)

```rust
const PKCON: &str = "Transaction:\tGetting updates\nStatus: \tFinished\nResults:\n\
Security     firefox-146.0-1.fc45.aarch64 (updates)\n\
Bug fix      bash-completion-1:2.18-2.fc45.noarch (updates)\n\
Normal       kernel-16k-7.3.5-402.asahi.fc45.aarch64 (copr:copr.fedorainfracloud.org:group_asahi:kernel)\n";

#[test]
fn reads_pkcon_updates() {
    assert_eq!(parse_pkcon(PKCON), vec![
        Pkg { name: "bash-completion".into(), version: "2.18-2.fc45".into() },
        Pkg { name: "firefox".into(), version: "146.0-1.fc45".into() },
        Pkg { name: "kernel-16k".into(), version: "7.3.5-402.asahi.fc45".into() },
    ]);
    assert!(parse_pkcon("Results:\nThere are no updates available at this time.\n").is_empty());
}

#[test]
fn reads_flatpak_updates() {
    let t = "Vesktop\tdev.vencord.Vesktop\t1.5.8\tstable\n\torg.freedesktop.Platform.GL.default\t\t25.08\n";
    assert_eq!(parse_flatpak(t), vec![
        Pkg { name: "org.freedesktop.Platform.GL.default".into(), version: "25.08".into() },
        Pkg { name: "Vesktop".into(), version: "1.5.8".into() },
    ]);
}

#[test]
fn reads_progress() {
    assert_eq!(parse_percent("Percentage:\t42"), Some(42));
    assert_eq!(parse_percent("Updating 1/3… ████ 67%  1.2 MB/s"), Some(67));
    assert_eq!(parse_percent("Status:\tDownloading"), None);
    assert_eq!(parse_percent("Percentage:\t101"), None);
}

#[test]
fn power_rule() {
    let bat = |c| Supply { kind: "Battery".into(), online: None, capacity: Some(c) };
    let ac = |on| Supply { kind: "Mains".into(), online: Some(on), capacity: None };
    assert!(power_ok(&[ac(false), bat(31)]));
    assert!(!power_ok(&[ac(false), bat(30)]));
    assert!(power_ok(&[ac(true), bat(5)]));
    assert!(power_ok(&[Supply { kind: "USB".into(), online: Some(true), capacity: None }, bat(5)]));
    assert!(power_ok(&[]), "no battery: a desktop");
}

#[test]
fn says_when() {
    assert_eq!(ago(1000, 1030), "Just now");
    assert_eq!(ago(1000, 1000 + 60), "1 minute ago");
    assert_eq!(ago(1000, 1000 + 5 * 60), "5 minutes ago");
    assert_eq!(ago(1000, 1000 + 3 * 3600), "3 hours ago");
    assert_eq!(ago(1000, 1000 + 30 * 3600), "Yesterday");
    assert_eq!(ago(1000, 1000 + 4 * 86400), "4 days ago");
    assert_eq!(ago(2000, 1000), "Just now", "clock went back");
}

#[test]
fn status_round_trips_and_survives_a_broken_file() {
    let sys = FakeSys::new();
    assert_eq!(load(&sys), Status::default());
    let s = Status { checked_at: Some(5), system: vec![pkg("a", "1")], busy: Some((Busy::Downloading { percent: Some(3) }, 77)), ..Status::default() };
    save(&sys, &s).unwrap();
    assert_eq!(status_path(&sys), PathBuf::from("/fake/home/.local/state/safyre/updates.json"));
    assert_eq!(load(&sys), s);
    sys.file(status_path(&sys), "{not json");
    assert_eq!(load(&sys), Status::default());
}

#[test]
fn ready_and_fingerprint() {
    let mut s = Status { system: vec![pkg("a", "1")], apps: vec![pkg("B", "2")], ..Status::default() };
    assert!(!s.ready());
    s.system_ready = true; assert!(!s.ready());
    s.apps_ready = true; assert!(s.ready());
    assert_eq!(s.fingerprint(), "a 1\nB 2");
    assert!(!Status::default().ready(), "nothing pending is never ready");
}

#[test]
fn counts_in_words() {
    assert_eq!(count_text(1, 0), "1 system update");
    assert_eq!(count_text(3, 2), "3 system updates and 2 app updates");
    assert_eq!(count_text(0, 1), "1 app update");
}
```

- [ ] **Step 2: Run** `cargo test updates::`. Expected: FAIL (module missing).
- [ ] **Step 3: Implement** the items above in `src/updates/mod.rs`. `ago`
  thresholds: < 60 s "Just now"; < 1 h "N minute(s) ago"; < 24 h "N hour(s) ago";
  < 48 h "Yesterday"; else "N days ago".
- [ ] **Step 4: Run** the gate. Expected: PASS.
- [ ] **Step 5: Commit** "updates: read pkcon and flatpak, keep a status file".

### Task 2: The engine and `safyre-updates` (safyre-settings)

**Files:**
- Create: `src/updates/engine.rs`, `src/bin/safyre-updates.rs`
- Modify: `src/updates/mod.rs` (`pub mod engine;`), `Cargo.toml` (`[[bin]] name = "safyre-updates" path = "src/bin/safyre-updates.rs"`)
- Test: unit tests in `src/updates/engine.rs`

**Interfaces:**
- Consumes: Task 1 (all of it); `crate::pages::bus::{props, call}`; `Sys::run`,
  `Sys::run_lines`, `Sys::read`, `Sys::list`, `Sys::is_dir`.
- Produces (in `crate::updates::engine`):
  - `enum Mode { Daily, Check, Apply }`, `fn Mode::parse(s: &str) -> Option<Mode>` (`daily`/`check`/`apply`)
  - `fn pkcon_result(out: Result<String, Failure>, lines: &str) -> Result<String, Failure>`:
    `Ok` if the run worked, or if `lines` holds `Results:` (pkcon exits 5 when
    nothing is pending, so a "failure" that printed results is not one).
  - `fn pending(sys: &dyn Sys, cached: bool) -> Result<(Vec<Pkg>, Vec<Pkg>), Failure>`
    (system, apps)
  - `fn system_prepared(sys: &dyn Sys) -> bool`
  - `fn supplies(sys: &dyn Sys) -> Vec<Supply>` (reads `/sys/class/power_supply/*/{type,online,capacity}`)
  - `fn release_after(sys: &dyn Sys) -> Option<u32>`
  - `fn alive(sys: &dyn Sys, pid: u32) -> bool` (`sys.is_dir("/proc/<pid>")`)
  - `enum Outcome { Skipped(&'static str), Done { notice: Option<String> }, Failed(String) }`
  - `fn run(sys: &dyn Sys, mode: Mode, now: u64, pid: u32) -> Outcome`
  - `fn restart(sys: &dyn Sys) -> Result<(), Failure>` (used by the page)
  - Exact commands (FakeSys keys; `pkcon` and long `flatpak` steps go through
    `run_lines` so progress is seen):
    - online (daily only): `nm-online -q -t 120`
    - refresh: `pkcon -p refresh`; daily adds `-n` → `pkcon -p -n refresh` (timeout 30 min)
    - list system: `pkcon -p -c -1 get-updates` (cache only; through `pkcon_result`)
    - list apps: `flatpak remote-ls --system --updates --columns=name,application,version,branch`
      then the same with `--user`; `cached` adds `--cached` after `--updates`. A
      failing `--user` list counts as empty.
    - download system: `pkcon -p -y --only-download update` (daily: `pkcon -p -n -y --only-download update`), timeout 6 h
    - download apps: `flatpak update -y --noninteractive --no-deploy`, timeout 6 h
    - apply apps: `flatpak update -y --noninteractive`, timeout 6 h
    - prepared: `bus::props(sys, "org.freedesktop.PackageKit", "/org/freedesktop/PackageKit", "org.freedesktop.PackageKit.Offline", &["UpdatePrepared"])`
    - restart: `bus::call(sys, "org.freedesktop.PackageKit", "/org/freedesktop/PackageKit", "org.freedesktop.PackageKit.Offline", "Trigger", "s", &["reboot"])` then `systemctl reboot`
    - release: from `/etc/os-release` read `ID` and `VERSION_ID`, and the arch from
      `uname -m`; n = VERSION_ID + 1. Run `curl -fsSI --max-time 15 <url>` for
      `https://download.copr.fedorainfracloud.org/results/safyre/safyre/fedora-{n}-{arch}/repodata/repomd.xml`
      and, when `ID=fedora-asahi-remix`, also
      `https://download.copr.fedorainfracloud.org/results/@asahi/fedora-remix-branding/fedora-{n}-{arch}/repodata/repomd.xml`.
      All must answer → `Some(n)`. (C) Reason: PackageKit's dnf5 backend can't
      report release upgrades. "New Safyre version" means Safyre's own COPR has
      built for n, and on the Mac Asahi has its release package for n. So the
      owner decides when it shows, by adding the COPR chroot.

- [ ] **Step 1: Write failing tests** (a `fake()` helper answers every command for a
  machine with 2 system and 1 app update, on battery at 81 %)

```rust
#[test]
fn nothing_pending_is_not_a_failure() {
    let lines = "Results:\nThere are no updates available at this time.\n";
    let e = Failure::Failed { program: "pkcon".into(), said: "Transaction:".into() };
    assert!(pkcon_result(Err(e.clone()), lines).is_ok());
    assert!(pkcon_result(Err(e), "Transaction:\tGetting updates\n").is_err());
}

#[test]
fn daily_refreshes_downloads_and_asks_for_one_notice() {
    let sys = fake();
    let Outcome::Done { notice: Some(body) } = run(&sys, Mode::Daily, 1000, 77) else { panic!() };
    assert_eq!(body, "2 system updates and 1 app update");
    let ran = sys.ran();
    for c in ["nm-online -q -t 120", "pkcon -p -n refresh", "pkcon -p -c -1 get-updates",
              "pkcon -p -n -y --only-download update", "flatpak update -y --noninteractive --no-deploy"] {
        assert!(ran.iter().any(|r| r == c), "{c} not run: {ran:?}");
    }
    let s = load(&sys);
    assert_eq!((s.checked_at, s.system.len(), s.apps.len(), s.system_ready, s.apps_ready), (Some(1000), 2, 1, true, true));
    assert_eq!(s.busy, None);
    assert_eq!(s.notified.as_deref(), Some(s.fingerprint().as_str()));
    // Same updates tomorrow: no second notice.
    assert!(matches!(run(&sys, Mode::Daily, 1000 + 86400, 78), Outcome::Done { notice: None }));
}

#[test]
fn daily_skips_on_low_battery_and_without_network_check_does_not() {
    let sys = fake();
    sys.file("/sys/class/power_supply/macsmc-battery/capacity", "25\n");
    assert!(matches!(run(&sys, Mode::Daily, 1000, 77), Outcome::Skipped(_)));
    assert!(!sys.ran().iter().any(|r| r.starts_with("pkcon")));
    assert!(matches!(run(&sys, Mode::Check, 1000, 77), Outcome::Done { notice: None }));
    let sys = fake();
    sys.refuse("nm-online -q -t 120", "");
    assert!(matches!(run(&sys, Mode::Daily, 1000, 77), Outcome::Skipped(_)));
    assert_eq!(load(&sys).error, None, "offline is not an error");
}

#[test]
fn a_failed_refresh_is_one_sentence_and_no_notice() {
    let sys = fake();
    sys.refuse("pkcon -p -n refresh", "Cannot download repomd.xml");
    let Outcome::Failed(why) = run(&sys, Mode::Daily, 1000, 77) else { panic!() };
    assert_eq!(why, "Couldn't look for updates: pkcon didn't work: Cannot download repomd.xml.");
    let s = load(&sys);
    assert_eq!(s.error.as_deref(), Some(why.as_str()));
    assert_eq!(s.busy, None);
}

#[test]
fn apply_updates_apps_live_and_prepares_the_system() {
    let sys = fake();
    run(&sys, Mode::Apply, 1000, 77);
    let ran = sys.ran();
    assert!(ran.contains(&"flatpak update -y --noninteractive".to_string()));
    assert!(ran.contains(&"pkcon -p -y --only-download update".to_string()));
    assert!(!ran.iter().any(|r| r.contains("Trigger") || r.contains("reboot")), "apply never restarts");
}

#[test]
fn a_new_release_needs_both_repos() {
    let sys = fake(); // os-release ID=fedora-asahi-remix VERSION_ID=45, uname -m aarch64, both curls answer
    assert_eq!(release_after(&sys), Some(46));
    sys.refuse("curl -fsSI --max-time 15 https://download.copr.fedorainfracloud.org/results/@asahi/fedora-remix-branding/fedora-46-aarch64/repodata/repomd.xml", "404");
    assert_eq!(release_after(&sys), None);
}

#[test]
fn restart_triggers_then_reboots() {
    let sys = fake();
    restart(&sys).unwrap();
    let ran = sys.ran();
    let t = ran.iter().position(|r| r.ends_with("org.freedesktop.PackageKit.Offline Trigger s reboot")).unwrap();
    let r = ran.iter().position(|r| r == "systemctl reboot").unwrap();
    assert!(t < r);
}
```

- [ ] **Step 2: Run** `cargo test updates::engine`. Expected: FAIL.
- [ ] **Step 3: Implement** `run`. Order: (daily: power, then online) →
  `busy = Checking` saved with `pid` → refresh → `pending(cached=true)` →
  `release_after` → if system pending: `busy = Downloading`, download (save the
  percent from `parse_percent` when it changes) → if apps pending (daily/check):
  download apps. Apply: `busy = UpdatingApps`, apply apps → then `pending` again →
  `system_ready = system_prepared()` (and `false` when `system` is empty), set
  `apps_ready`, `checked_at = now`, `error = None`, `busy = None` → save. Daily
  returns `notice: Some(count_text(..))` only when `ready()` and
  `fingerprint() != notified`, and saves `notified` then. Check and Apply never
  return a notice. Any failure: `error = "Couldn't look for updates: <sentence>"`
  (apply: `"Couldn't update: <sentence>"`), `busy = None`, save, return `Failed`.
  The busy status is always cleared on the way out.
- [ ] **Step 4: Implement the binary** `src/bin/safyre-updates.rs`:
  `safyre-updates <daily|check|apply>`; `--help` prints
  `usage: safyre-updates daily|check|apply` and exits 0; anything else exits 2. Open
  `$XDG_RUNTIME_DIR/safyre-updates.lock` (create). Daily uses `File::try_lock`
  (busy → print one line, exit 0). Check and apply use `File::lock`. `now` from
  `SystemTime`, `pid` from `std::process::id()`, `RealSys::from_env()`. On
  `Done { notice: Some(body) }`, run through `run_lines` with a 20 h timeout:
  `notify-send --app-name=Updates --icon=software-update-available-symbolic --expire-time=0 --action=default=Open --wait "Updates are ready" "<body>. Click to see them."`.
  If it prints `default`, spawn (don't wait)
  `systemd-run --user --collect --quiet -- safyre-settings --page updates`.
  It goes through systemd-run because the service's processes are killed when the
  service ends. Exit 1 on `Failed` (one line to stderr, for the journal), else 0.
- [ ] **Step 5: Run** the gate. Expected: PASS. Then
  `cargo build --release && ./target/release/safyre-updates --help` → usage, exit 0.
  (Do not run `daily`/`check`/`apply` on the Mac: they download updates. The owner
  tests that after ship.)
- [ ] **Step 6: Commit** "updates: the engine and safyre-updates".

### Task 3: The Updates page (safyre-settings)

**Files:**
- Create: `src/pages/updates.rs`
- Modify: `src/pages/mod.rs` (`pub mod updates;`, entry before About, test
  `sixteen_pages_all_make` with `ALL.len() == 16`, `find("updates") == Some(14)`),
  `README.md` (sixteen pages, Updates listed, a line on `safyre-updates`)

**Interfaces:**
- Consumes: Task 1 `Status`, `Busy`, `Pkg`, `load`, `ago`; Task 2 `pending`,
  `system_prepared`, `alive`, `restart`.
- Produces: `pub struct Updates` (`Default`), `impl Page for Updates`. Entry
  `Entry { name: "Updates", icon: "software-update-available", make: || Box::new(updates::Updates::default()) }`.
- Widget ids: `CHECK = 1`, `UPDATE = 2`, `RESTART = 3`, `RESTART_NOW = 4`, `NOT_NOW = 5`.
- Jobs: open (and every poll) = `load` + `alive(pid)` + `now` (SystemTime). When not
  busy, also `pending(sys, true)` and `system_prepared`; the fresh lists replace the
  file's. Check: `systemctl --user start --no-block safyre-updates@check.service`.
  Update: `systemctl --user start --no-block safyre-updates@apply.service`. After
  either, poll every 1 s (`wake_at`, only while the page is open) for 5 s, then for
  as long as `busy` is set and its pid is alive.

- [ ] **Step 1: Write failing tests** (`FakeSys` with a status file; `texts(&v)`
  collects every label/text/value of the view)

```rust
#[test]
fn lists_what_is_pending_with_when_it_was_checked() {
    // file: checked_at = now-3h; pkcon cached list = 2 packages; flatpak = 1; UpdatePrepared false
    let v = opened_view(&sys);
    assert!(has(&v, "Last checked") && has(&v, "3 hours ago"));
    assert!(has(&v, "System") && has(&v, "firefox") && has(&v, "146.0-1.fc45"));
    assert!(has(&v, "Apps") && has(&v, "Vesktop"));
    assert_eq!(buttons(&v), vec!["Check now", "Update now"]);
    assert!(has(&v, "Apps that are open update the next time you open them."));
}

#[test]
fn nothing_pending_after_a_manual_dnf_upgrade() {
    // file still lists 2 system updates and system_ready = true; fresh cached list empty; UpdatePrepared true
    let v = opened_view(&sys);
    assert!(has(&v, "Everything is up to date."));
    assert_eq!(buttons(&v), vec!["Check now"]);
}

#[test]
fn prepared_system_updates_offer_a_restart_with_a_second_press() {
    // 2 system pending, UpdatePrepared true, no apps
    assert_eq!(buttons(&v), vec!["Check now", "Restart and update"]);
    assert!(has(&v, "System updates are downloaded. They are installed while your computer restarts."));
    send(&mut p, Event::Click(RESTART), &sys, &cx);
    assert!(has(&p.view(&cx), "Your computer will restart and install 2 updates. Save your work first."));
    assert_eq!(buttons(&p.view(&cx)), vec!["Restart now", "Not now"]);
    assert!(!sys.ran().iter().any(|r| r == "systemctl reboot"), "not before the second press");
    send(&mut p, Event::Click(RESTART_NOW), &sys, &cx);
    assert!(sys.ran().iter().any(|r| r == "systemctl reboot"));
}

#[test]
fn update_now_starts_the_unit_and_shows_progress() {
    send(&mut p, Event::Click(UPDATE), &sys, &cx);
    assert!(sys.ran().contains(&"systemctl --user start --no-block safyre-updates@apply.service".into()));
    // file now busy = Downloading{42} with pid 77, /proc/77 exists
    p.tick(&later); settle(..);
    let v = p.view(&later);
    assert!(has(&v, "Downloading system updates… 42%"));
    assert!(buttons(&v).is_empty(), "no buttons while busy");
    let after_click = sys.ran().iter().skip_while(|r| !r.contains("@apply")).skip(1)
        .any(|r| r.contains("get-updates"));
    assert!(!after_click, "doesn't list while PackageKit is busy");
}

#[test]
fn a_dead_run_does_not_freeze_the_page() {
    // busy = Checking with pid 99 and no /proc/99 → shown as not busy, buttons back
}

#[test]
fn says_errors_and_a_new_release_in_words() {
    // status.error = "Couldn't look for updates: pkcon didn't work: x." → shown as error
    // release = Some(46) → note "A new Safyre version is available (Fedora 46). Moving to it can't be done here yet."
    // pkcon missing → "pkcon isn't installed."
}

#[test]
fn check_now_starts_the_check_unit() { /* Click(CHECK) → "systemctl --user start --no-block safyre-updates@check.service" */ }
```

- [ ] **Step 2: Run** `cargo test pages::updates`. Expected: FAIL.
- [ ] **Step 3: Implement** the page, top to bottom:
  - `error(..)` if there is one (status or job failure, as a `Failure::sentence()`).
  - `info("Last checked", ago or "Never")`.
  - Busy: `info_line` "Looking for updates…" / "Downloading system updates… N%" /
    "Updating apps… N%" (no "N%" when the percent is unknown).
  - Not busy, nothing pending: `info_line("Everything is up to date.")`.
  - `heading("System")` + `info(name, version)` for the first 12, then
    `note("And N more.")`. Same for `heading("Apps")`.
  - The two notes above when they apply. Release note when `release` is set.
  - Buttons (not busy): Check now always. "Update now" when apps are pending, or
    system updates are pending and not prepared. "Restart and update" when system
    updates are pending and prepared. Confirm state replaces the buttons as tested.
    Leaving the page clears it.
  - `words`: `["Software update", "Upgrade", "Flatpak", "Restart and update", "Download"]`.
- [ ] **Step 4: Run** the gate, then a screenshot in the current meniscus session:
  `cargo build --release && ./target/release/safyre-settings --page updates`.
  That only reads (status file + cached lists). Expected: the page draws, "Last
  checked Never" on a fresh account. Report what was seen.
- [ ] **Step 5: Commit** "Updates page: what's pending, update now, restart and update".

### Task 4: One Settings, opened on a page (safyre-settings)

**Files:**
- Create: `src/single.rs`
- Modify: `src/lib.rs` (`pub mod single;`), `src/main.rs` (forward before `app::run`),
  `src/app.rs` (user event enum, listener, raise)

**Interfaces:**
- Produces:
  - `pub fn socket_path(runtime: &Path) -> PathBuf` (`runtime/safyre-settings.sock`)
  - `pub enum Ask { Show, Page(String) }`, `pub fn parse(line: &str) -> Option<Ask>`
    (`show` / `page <name>`; anything else `None`), `pub fn line(a: &Ask) -> String`
  - `pub fn forward(path: &Path, a: &Ask) -> bool`: connect, write one line, true if
    written. Gives up after 1 s.
  - `pub fn listen(path: &Path, on: impl Fn(Ask) + Send + 'static) -> std::io::Result<()>`:
    if `path` exists and nothing answers, remove it; bind (mode 0600); one thread
    reads one line per connection (max 128 bytes).
  - `app.rs`: `EventLoop<UserEvent>` with
    `enum UserEvent { Wake, Open(Option<usize>) }`. `Open(Some(i))` →
    `state.open(i, now)`; then always
    `window.request_user_attention(Some(UserAttentionType::Informational))`.
    On Wayland that is an xdg-activation token for its own surface. meniscus
    (`shell/signal.rs` `activation_requested`) then brings Settings out of its bead
    and focuses it, with no wire (`link` refuses Settings) and no travel
    (`start_travel` returns early for Settings).

- [ ] **Step 1: Write failing tests**

```rust
#[test]
fn lines_round_trip() {
    assert_eq!(parse("page updates"), Some(Ask::Page("updates".into())));
    assert_eq!(parse("show"), Some(Ask::Show));
    assert_eq!(parse("rm -rf"), None);
    assert_eq!(parse(&line(&Ask::Page("updates".into()))), Some(Ask::Page("updates".into())));
}

#[test]
fn a_second_start_reaches_the_first() {
    let d = tempfile::tempdir().unwrap();
    let p = socket_path(d.path());
    assert!(!forward(&p, &Ask::Show), "nobody there yet");
    let (tx, rx) = std::sync::mpsc::channel();
    listen(&p, move |a| { let _ = tx.send(a); }).unwrap();
    assert!(forward(&p, &Ask::Page("updates".into())));
    assert_eq!(rx.recv_timeout(Duration::from_secs(2)).unwrap(), Ask::Page("updates".into()));
}

#[test]
fn a_stale_socket_is_replaced() {
    // bind a UnixListener at p, drop it (file stays) → listen(&p, ..) succeeds and forward works
}
```

- [ ] **Step 2: Run** `cargo test single`. Expected: FAIL.
- [ ] **Step 3: Implement** `single.rs` and wire it. In `main.rs`, when
  `XDG_RUNTIME_DIR` is set: `forward(Page(name))` if `--page`/`SAFYRE_SETTINGS_PAGE`
  was given (an unknown name still exits 2 first), else `forward(Show)`. If it
  worked, exit 0. Otherwise `app::run` starts `listen` and maps
  `Page(name)` → `pages::find(name)` (unknown → `Open(None)`). Keep `--search`
  and `--scroll` local: with them, don't forward.
- [ ] **Step 4: Run** the gate, then live in the meniscus session:
  `./target/release/safyre-settings &`, put it away to its bead, then
  `./target/release/safyre-settings --page updates`. Expected: the second command
  exits at once, and the first window comes back from its bead on the Updates page.
  Only one Settings window. Report what was seen. If it does **not** come forward,
  stop and report to the controller (it would need a small meniscus change). Don't
  work around it here.
- [ ] **Step 5: Commit** "One Settings: a second start opens the page in the first".

### Task 5: Units, package and ship prep (safyre-os)

**Files:**
- Create: `packages/safyre-settings/safyre-updates@.service`,
  `packages/safyre-settings/safyre-updates.timer`,
  `packages/safyre-settings/80-safyre-updates.preset`
  (copied to the sources by `make srpms`, like safnet-search's)
- Modify: `packages/safyre-settings/safyre-settings.spec`,
  `packages/safyre-settings/fetch-sources.sh` (pin), `tests/package/settings.bats`
- No lockstep change: only safyre-settings changes (the six lockstep packages stay
  at Release 8).

Unit contents (exact):

```ini
# safyre-updates@.service
[Unit]
Description=Safyre updates (%i)

[Service]
Type=oneshot
ExecStart=/usr/libexec/safyre-updates %i
Nice=10
IOSchedulingClass=idle
# daily waits on the "Updates are ready" notice until it is clicked or closed.
TimeoutStartSec=20h
```

```ini
# safyre-updates.timer
[Unit]
Description=Look for Safyre updates once a day

[Timer]
OnCalendar=daily
Persistent=true
RandomizedDelaySec=1h
Unit=safyre-updates@daily.service

[Install]
WantedBy=timers.target
```

`80-safyre-updates.preset`: a comment line `# Safyre looks for updates once a day.`
then `enable safyre-updates.timer`.

- [ ] **Step 1: Write failing tests** in `tests/package/settings.bats`

```bash
@test "safyre-updates is installed and answers --help" {
  [ -x /usr/libexec/safyre-updates ]
  run /usr/libexec/safyre-updates --help
  [ "$status" -eq 0 ]
  rpm -qf /usr/libexec/safyre-updates | grep -q '^safyre-settings-'
}

@test "updates are looked for once a day by a user timer, enabled by preset" {
  d=/usr/lib/systemd/user
  [ -f "$d/safyre-updates@.service" ] && [ -f "$d/safyre-updates.timer" ]
  grep -qx 'ExecStart=/usr/libexec/safyre-updates %i' "$d/safyre-updates@.service"
  grep -qx 'OnCalendar=daily' "$d/safyre-updates.timer"
  grep -qx 'Unit=safyre-updates@daily.service' "$d/safyre-updates.timer"
  grep -qx 'enable safyre-updates.timer' /usr/lib/systemd/user-preset/80-safyre-updates.preset
  run systemd-analyze --user verify --man=no "$d/safyre-updates.timer" "$d/safyre-updates@daily.service"
  [ "$status" -eq 0 ]
}

@test "the Updates page has what it talks to" {
  for r in PackageKit libnotify NetworkManager curl; do
    rpm -q --requires safyre-settings | grep -qx "$r"
  done
  rpm -q --recommends safyre-settings | grep -qx flatpak
}
```

  (If `systemd-analyze --user verify` can't run in the container without a user
  manager, use `systemd-analyze verify --man=no` on the copied files, as
  `greeter.bats` does. Say which one in the commit.)
- [ ] **Step 2: Run** `make clean && make test-packages` with the old spec.
  Expected: those three tests FAIL.
- [ ] **Step 3: Controller only (needs push):** merge `standalone-updates` to main
  in safyre-settings and push. Pin that commit in `fetch-sources.sh` (commit +
  sha256 recomputed, as for earlier releases) and in the spec's `%global commit`.
- [ ] **Step 4: Update the spec**: `Release: 0.5.<build date>git%{shortcommit}%{?dist}`;
  `Source2: safyre-updates@.service`, `Source3: safyre-updates.timer`,
  `Source4: 80-safyre-updates.preset`; `BuildRequires: systemd-rpm-macros`;
  `Requires: PackageKit`, `Requires: libnotify`, `Requires: curl`
  (`NetworkManager` and `systemd` are already there), `Recommends: flatpak`, with
  the comment "Updates: PackageKit for system packages (offline, at restart),
  Flatpak live; notify-send for the notice; curl for the new-version check.". Install
  `target/rpm/safyre-updates` → `%{_libexecdir}/safyre-updates`, the two units →
  `%{_userunitdir}/`, the preset → `%{_userpresetdir}/`. Add `%post`
  `%systemd_user_post safyre-updates.timer` and `%preun`
  `%systemd_user_preun safyre-updates.timer`, add `%files` lines, and add the
  description line "and updates". Changelog: "Adds Updates: a page listing system
  and app updates with Update now and Restart and update, and a once-a-day check
  that downloads them and says when they are ready. A second Settings start opens
  the page in the window already open."
- [ ] **Step 5: Run** `bats tests/scripts && make lint && make clean && make test-packages`.
  Expected: all pass.
- [ ] **Step 6: Commit** "Updates: Settings page and a daily check replace Discover".
  Push and COPR (safyre-settings only) are the controller's, after review.

Owner live check after ship (controller writes it in the hand-off, not a code step):
upgrade, log out/in; `systemctl --user list-timers` shows `safyre-updates.timer`.
Settings → Updates shows "Last checked Never". Check now → "Looking for updates…",
then the list. Update now → apps update, system downloads, "Restart and update" →
"Restart now" → the machine restarts into the offline update and comes back
updated. Then `systemctl --user start safyre-updates@daily.service` with something
pending → one notice "Updates are ready", and clicking it opens Settings on Updates.
