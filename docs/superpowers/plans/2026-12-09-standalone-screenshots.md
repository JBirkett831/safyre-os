# Screenshots in meniscus Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Print key takes screenshots in the Safyre session without Spectacle:
Print = the monitor under the pointer, Alt+Print = the focused drop (its shape on a
transparent background). Each one is saved as a PNG, copied to the clipboard,
announced by a mako notice and marked by a brief white flash.

**Architecture:** All of it lives in meniscus. A key press queues a `PendingShot`.
The backends already call `serve_copies(renderer)` whenever screen copies are
waiting (tty, winit, offscreen, headless), so shots ride on that hook: the GPU
render and readback happen there, on the main loop, with the cursor and the flash
left out. For a drop, only the page and that one drop are drawn. A worker thread
then masks the drop, encodes the PNG and writes the file. It hands the bytes back
over a calloop channel, the same way `shell/wallpaper.rs` does. On the main loop
meniscus sets the clipboard itself (it owns `data_device`, so it uses Smithay's
`set_data_device_selection`), spawns `notify-send` and starts the flash. Pure parts
(keys, file names, crop, mask, flash timing) go in `model/screenshot.rs`.

**Tech Stack:** Rust 2024, Smithay 0.7 (GLES renderer, data_device selection),
`png` 0.17 (already a dependency), `jiff` 0.2 (new: the local time for file names),
calloop channel, `notify-send` (libnotify) for the notice. RPM spec + bats
(safyre-os), COPR.

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-09-safyre-standalone-design.md`
(§7.4 Screenshots).

## Global Constraints

- Repos: `~/meniscus` (all code), `~/safyre-os` (packaging, Task 4 only). Work on a
  branch `standalone-screenshots` in each. Nothing is pushed or built on COPR
  without the controller's OK.
- meniscus gate before every commit: `cargo fmt --check`, `cargo clippy
  --all-targets -- -D warnings`, ONE `cargo test` run, check its status.
  safyre-os: `make lint`, `bats tests/scripts`, `make clean && make
  test-packages` (check `git status` for `??` first: test-packages copies
  untracked files).
- `#![deny(unsafe_code)]` stays crate-wide (`src/lib.rs`). The owner approved
  only the five existing scoped exceptions: `EGLDisplay::new` and
  `GlesRenderer::new` in `backend/offscreen.rs` and `backend/tty.rs`, and one
  `slice::from_raw_parts_mut` in `shell/screencopy.rs`. Add **no** new unsafe.
  That also rules out `std::env::set_var` in tests (it is unsafe in edition 2024),
  so tests point meniscus at a folder through a `Headless` command instead.
- Keys: Print = keysym `0xff61` (`XK_Print`). With Alt held, xkb often reports
  `0xff15` (`XK_Sys_Req`) for the same key, so both count. Evdev `KEY_SYSRQ` = 99
  (test keycode `99 + 8`).
- Folder: `$HOME/Pictures/Screenshots`, created if missing. File:
  `Screenshot YYYY-MM-DD HH-MM-SS.png` in local time
  (`Screenshot 2026-12-09 14-03-07.png`). If a file with that name already exists:
  `Screenshot 2026-12-09 14-03-07 (2).png`, then `(3)`, and so on. Create it with
  `File::create_new`, so two shots in the same second never overwrite each
  other, even from two worker threads.
- Copy, exact: notice summary `Screenshot saved`, body = the file name. Failure:
  summary `Screenshot failed`, body = one plain-English reason. `--list-bindings`
  lines: `Print` → `Take a screenshot of the screen`, `Alt+Print` → `Take a
  screenshot of the drop`.
- Notice command: `notify-send --app-name=Screenshots --icon=<full path> "Screenshot
  saved" "<file name>"`, started with `self.spawn` (so tests see it in
  `Snapshot.spawned`).
- Clipboard: one MIME type, `image/png`, holding the same bytes as the file.
  meniscus serves it itself. Do not use `wl-copy`.
- Leave the cursor and the flash out of every screenshot. No screenshots while
  locked (the key goes to the lock screen as today).
- Flash (C): white, alpha 0.8 falling linearly to 0 over 250 ms, on the captured
  area only. Print: the whole monitor. Alt+Print: the drop's shape.
- Never block the main loop on PNG encoding or file I/O. The GPU readback stays on
  the main loop (it needs the renderer); everything after it runs on a worker
  thread.
- Unit tests (`--lib`) must not need a GPU, `$HOME`, a time zone or the network:
  COPR's `%check` runs `cargo test -- --lib` in a bare chroot. GPU tests live in
  `tests/` and skip with `eprintln!("skipping: no GPU")` like the existing ones.
- safyre-os: only `packages/meniscus/` changes, so the six lockstep packages are
  not bumped.

## Review Focus

1. **The Mac has no Print key.** The owner's MacBook Pro 13" M2 (Mac14,7) has only
   an "Apple MTP keyboard" and a Touch Bar (`/proc/bus/input/devices`, checked
   2026-12-09). Expected: screenshots still work from the built-in keyboard. So the
   Mac shortcuts **Super+Shift+3** (screen) and **Super+Shift+4** (drop) are added
   too (C, see "Decisions" in the hand-off). With Shift held, xkb reports `#`/`$`,
   so they must match on the unshifted key (Task 1 test, Task 2 wiring).
2. **Alt+Print with no usable drop** (nothing focused, the focused drop put away as
   a bead, or a drop spread full-screen). Expected: the pointer's monitor is taken
   instead, never nothing and never a crash (Task 1 `drop_or_screen` test).
3. **A drop hanging over the monitor's edge.** Expected: the picture is the part on
   its monitor, still cut to the drop's shape. If none of it is on the monitor,
   take the screen instead (Task 1 `crop` tests).
4. **Two presses within one second.** Expected: two files, the second with ` (2)`,
   none overwritten (Task 1 `unique_name`, Task 2 integration test).
5. **Pressed while locked, or while the ring is open.** Locked: nothing is saved
   and the key goes to the lock screen. Ring open: the shot is taken and the ring
   shows in it (Task 2 test for locked).

---

### Task 1: Screenshot rules (meniscus, pure model)

**Files:**
- Create: `src/model/screenshot.rs`
- Modify: `src/model/mod.rs` (`pub mod screenshot;`), `src/model/bindings.rs`
  (`Action::Screenshot`, `keysym::{PRINT, SYS_REQ, THREE, FOUR}`, two
  `SHORTCUTS` rows, `OTHER_KEYS` rows, `screenshot_key`),
  `Cargo.toml` (`jiff = "0.2"`, default features; 0.2.24 is in the local
  registry)
- Test: unit tests in both files

**Interfaces:**
- Produces:
  - `pub enum Shot { Screen, Drop }` (`Debug, Clone, Copy, PartialEq, Eq`), in
    `model::screenshot`
  - `Action::Screenshot(Shot)` (not a wheel action: `for_wheel` returns false)
  - `pub fn screenshot_key(mods: Mods, keysym: u32) -> Option<Shot>`: Print or
    Sys_Req with no modifiers → `Screen`, with only Alt → `Drop`, anything else →
    `None`
  - `pub fn file_stem(t: jiff::civil::DateTime) -> String` →
    `"Screenshot 2026-12-09 14-03-07"`
  - `pub fn unique_name(stem: &str, n: u32) -> String` → n=1 `"{stem}.png"`, n≥2
    `"{stem} ({n}).png"`
  - `pub fn screenshots_dir(home: &std::path::Path) -> std::path::PathBuf` →
    `home/Pictures/Screenshots`
  - `pub struct Crop { pub x: i32, pub y: i32, pub w: i32, pub h: i32 }` (physical px)
  - `pub fn crop(drop: &Drop, page: Size, scale: f64, monitor_px: (i32, i32)) -> Option<Crop>`
    is the drop's outline bounds (`Drop::bounds`) in physical px, rounded outward
    and clipped to the monitor. `None` if nothing is left.
  - `pub fn mask_to_drop(rgba: &mut [u8], crop: Crop, drop: &Drop, page: Size, scale: f64)`
    scales each pixel's alpha by how much of it lies inside the outline
    (`Drop::region != Region::Outside`). RGB stays the same: the source is opaque,
    so the result is straight alpha, which PNG wants. Edge pixels are anti-aliased
    (sub-sample only pixels near the rim, so a Retina-sized drop stays fast).
  - `pub enum ShotTarget { Screen { monitor: String }, Drop { monitor: String, id: WindowId } }`
    and `pub fn drop_or_screen(shot: Shot, pointer_monitor: &str, focused: Option<(WindowId, &str, bool)>) -> ShotTarget`
    where `focused` = (id, its monitor, usable). Usable means on the page, not put
    away and not full-screen. `Screen` or a missing/unusable drop → the pointer's
    monitor.
  - `pub const FLASH_MS: u64 = 250; pub const FLASH_ALPHA: f32 = 0.8;`
    `pub fn flash_alpha(start: u64, now: u64) -> Option<f32>`: linear from
    `FLASH_ALPHA` to 0, `None` once `now >= start + FLASH_MS`.
  - `pub fn notice(path: &std::path::Path) -> Vec<String>` and
    `pub fn failure_notice(reason: &str) -> Vec<String>` (argv from Global
    Constraints)

- [ ] **Step 1: Write failing tests**

```rust
// bindings.rs
#[test]
fn print_takes_the_screen_and_alt_print_the_drop() {
    assert_eq!(screenshot_key(NONE, keysym::PRINT), Some(Shot::Screen));
    assert_eq!(screenshot_key(ALT, keysym::PRINT), Some(Shot::Drop));
    assert_eq!(screenshot_key(ALT, keysym::SYS_REQ), Some(Shot::Drop));
    assert_eq!(screenshot_key(SUPER, keysym::PRINT), None);
    assert_eq!(screenshot_key(Mods { ctrl: true, ..NONE }, keysym::PRINT), None);
    assert_eq!(screenshot_key(NONE, keysym::Q), None);
}

#[test]
fn mac_shortcuts_take_screenshots_too() {
    let b = Bindings::new(Modifier::Super);
    assert_eq!(b.action(SUPER_SHIFT, keysym::THREE), Some(Action::Screenshot(Shot::Screen)));
    assert_eq!(b.action(SUPER_SHIFT, keysym::FOUR), Some(Action::Screenshot(Shot::Drop)));
    assert_eq!(b.action(SUPER, keysym::THREE), None, "needs Shift");
    let list = b.list();
    for (keys, what) in [
        ("Print", "Take a screenshot of the screen"),
        ("Alt+Print", "Take a screenshot of the drop"),
        ("Super+Shift+3", "Take a screenshot of the screen"),
        ("Super+Shift+4", "Take a screenshot of the drop"),
    ] {
        assert!(list.iter().any(|(k, w)| k == keys && *w == what), "{keys}");
    }
}

// screenshot.rs
#[test]
fn names_follow_the_clock_and_never_repeat() {
    let t = jiff::civil::date(2026, 12, 9).at(14, 3, 7, 0);
    assert_eq!(file_stem(t), "Screenshot 2026-12-09 14-03-07");
    assert_eq!(unique_name(&file_stem(t), 1), "Screenshot 2026-12-09 14-03-07.png");
    assert_eq!(unique_name(&file_stem(t), 2), "Screenshot 2026-12-09 14-03-07 (2).png");
    assert_eq!(screenshots_dir(Path::new("/home/a")), Path::new("/home/a/Pictures/Screenshots"));
}

#[test]
fn the_crop_is_the_drop_on_its_monitor() {
    // drop centred (400,300), content 200x100, page 1920x1080, scale 2, monitor 3840x2160:
    // crop == bounds*2 rounded outward; a drop centred at (20,300) starts at x == 0
    // and is narrower; a drop centred at (-500,300) → None.
}

#[test]
fn the_mask_keeps_the_drop_and_clears_the_rest() {
    // opaque grey image of the crop above; after mask_to_drop:
    // centre pixel alpha 255 and RGB unchanged; corner (0,0) alpha 0;
    // along the middle row some pixel has 0 < alpha < 255 (anti-aliased rim).
    // A round gadget drop (round: true) leaves its square crop's corners clear.
}

#[test]
fn alt_print_falls_back_to_the_screen() {
    // drop_or_screen(Drop, "eDP-1", None) == Screen{"eDP-1"};
    // (id, "HDMI-A-1", false) → Screen{"eDP-1"}; (id, "HDMI-A-1", true) → Drop{"HDMI-A-1", id};
    // drop_or_screen(Screen, "eDP-1", Some((id, "HDMI-A-1", true))) == Screen{"eDP-1"}
}

#[test]
fn the_flash_fades_in_a_quarter_second() {
    assert_eq!(flash_alpha(1000, 1000), Some(FLASH_ALPHA));
    let mid = flash_alpha(1000, 1125).unwrap();
    assert!(mid > 0.0 && mid < FLASH_ALPHA);
    assert_eq!(flash_alpha(1000, 1250), None);
}

#[test]
fn the_notice_says_saved_and_shows_the_picture() {
    let argv = notice(Path::new("/h/Pictures/Screenshots/Screenshot 2026-12-09 14-03-07.png"));
    assert_eq!(argv, ["notify-send", "--app-name=Screenshots",
        "--icon=/h/Pictures/Screenshots/Screenshot 2026-12-09 14-03-07.png",
        "Screenshot saved", "Screenshot 2026-12-09 14-03-07.png"]);
    assert_eq!(failure_notice("No room on the disk")[3], "Screenshot failed");
}
```

- [ ] **Step 2: Run** `cargo test -q --lib model::` and expect a FAIL (missing
  items).
- [ ] **Step 3: Implement** the items above. In `SHORTCUTS`:
  `shortcut(true, keysym::THREE, "3", Action::Screenshot(Shot::Screen), "Take a screenshot of the screen")`
  and the same for `FOUR`/`Drop`. In `OTHER_KEYS`, after `"Power"`:
  `("Print", "Take a screenshot of the screen")` and
  `("Alt+Print", "Take a screenshot of the drop")`. The existing
  `the_list_matches_what_the_keys_do` must still pass.
- [ ] **Step 4: Run** the gate, then
  `cargo run -q -- --list-bindings | grep -P '^(Alt\+)?Print\t'` and expect the two
  lines.
- [ ] **Step 5: Commit** "Screenshot rules: keys, names, crop, mask, flash".

### Task 2: Take and save the shot (meniscus shell)

**Files:**
- Create: `src/shell/screenshot.rs`
- Modify: `src/shell/mod.rs` (fields `shots: Vec<PendingShot>`,
  `shots_dir: Option<PathBuf>`, `pub mod screenshot;`), `src/shell/render.rs`
  (`Show`), `src/shell/screencopy.rs` (`has_copies`, `serve_copies`,
  `render_for_copy` take shots and `Show`), `src/shell/input.rs` (key wiring),
  `src/backend/none.rs` (`ShotsDir` command, `Headless::set_shots_dir`)
- Test: `tests/session.rs` (GPU, next to the screen-copy tests)

**Interfaces:**
- Consumes: Task 1 (`Shot`, `ShotTarget`, `drop_or_screen`, `crop`,
  `mask_to_drop`, `file_stem`, `unique_name`, `screenshots_dir`).
- Produces:
  - `pub enum Show { All, Shot, Drop(WindowId) }` in `shell/render.rs`.
    `render_monitor(renderer, name, scale)` keeps its signature and calls
    `render_monitor_as(renderer, name, scale, Show::All)`. `Show::Shot` is `All`
    minus the cursor and the flash. `Show::Drop(id)` is the page elements
    (wallpaper, under the drop's frost) plus that one drop, and nothing else: no
    cursor, ring, layers, ghosts, beads or other drops.
  - `impl MeniscusState { pub fn take_screenshot(&mut self, shot: Shot) }` resolves
    the target with `drop_or_screen` (pointer monitor = `desk.monitor_at(pointer)`,
    else the first monitor; focused = `desk.focused()` with `desk.local(id)`,
    usable = `!is_away && !is_full`), pushes a `PendingShot { target }` and sets
    `needs_redraw`. Does nothing while locked.
  - `pub(crate) fn serve_shots(&mut self, renderer: Option<&mut GlesRenderer>)`,
    called first in `serve_copies`. `has_copies()` is true when shots are waiting.
    No renderer, or no pixels → failure notice "Could not draw the screen". Else
    hand `(target, w, h, rgba, crop)` to a worker thread named `screenshot`. The
    worker masks for a drop, encodes with `png` (RGBA 8-bit), creates the folder,
    writes with `File::create_new` (trying `unique_name(stem, 1..)` on
    `AlreadyExists`), and sends `Result<(PathBuf, Arc<[u8]>), String>` back on a
    calloop channel. The reason is plain English, e.g. "Could not write to
    Pictures/Screenshots".
  - `pub(crate) fn shot_done(&mut self, result: Result<(PathBuf, Arc<[u8]>), String>, target: ShotTarget)`.
    In this task it only logs. Task 3 fills it in.
  - Folder: `self.shots_dir`, else `screenshots_dir($HOME)`. No `$HOME` → failure
    notice. Time: `jiff::Zoned::now().datetime()`, read on the worker thread.
  - Headless: `Command::ShotsDir(PathBuf)`, `pub fn set_shots_dir(&self, dir: PathBuf)`.
  - Key wiring in `key()`'s filter: after the `is_locked()` check and before the
    ring check, take `raw = keysym.raw_syms().first()`. If `screenshot_key(mods, raw)`
    matches, swallow the key and return a new `KeyOutcome::Screenshot(Shot)`. For
    the Mac shortcuts, when `bindings.action(mods, sym)` is `None`, retry with
    `keysym.raw_latin_sym_or_raw_current_sym()`. `run_action(Action::Screenshot(s))`
    calls `take_screenshot(s)`.

- [ ] **Step 1: Write failing tests** in `tests/session.rs` (each starts with the
  "skipping: no GPU" guard; `const KEY_SYSRQ: u32 = 99 + 8;`; decode with
  `png::Decoder`; temp dirs under `std::env::temp_dir()` with a unique name;
  `eventually` with its 2 s deadline)

```rust
#[test]
fn print_saves_the_pointers_monitor_as_a_png() {
    // set_shots_dir(tmp); add_monitor("HDMI-A-1", 1280, 720, 1.0);
    // move the pointer onto HDMI-A-1; key(KEY_SYSRQ) down/up.
    // Exactly one file "Screenshot *.png" appears; it decodes to 1280x720, RGBA,
    // every sampled pixel alpha 255.
}

#[test]
fn alt_print_saves_the_focused_drop_on_transparent() {
    // set_motion(false); one mapped toplevel (drop A); KEY_LEFTALT down, KEY_SYSRQ
    // down/up, KEY_LEFTALT up. The PNG's size == crop(drop, page, 1.0, SIZE) w x h;
    // pixel (0,0) alpha 0; the centre pixel alpha 255 and not the page colour.
}

#[test]
fn alt_print_with_no_drop_takes_the_screen() { /* no windows: PNG is SIZE */ }

#[test]
fn two_shots_in_a_second_keep_both() {
    // press Print twice back to back: eventually exactly 2 distinct .png files,
    // both decode (a same-second pair is named "<stem>.png" and "<stem> (2).png").
}

#[test]
fn locked_print_takes_nothing() {
    // client.lock_session(); key(KEY_SYSRQ); barrier; sleep 300 ms; folder empty or absent.
}
```

- [ ] **Step 2: Run** `cargo test -q --test session print` and expect a FAIL.
- [ ] **Step 3: Implement** the items above. Factor `render_monitor`'s per-drop
  loop body into a helper only if `Show::Drop` needs it. Keep the stacking order
  and `drop_cache` use unchanged for `Show::All`. The existing screen-copy and
  drawing tests prove that.
- [ ] **Step 4: Run** the gate. Expect PASS, including all the existing
  `a_screen_copy_*` and `tests/drawing.rs` tests.
- [ ] **Step 5: Commit** "Print saves a screenshot; Alt+Print saves the drop".

### Task 3: Clipboard, notice and flash (meniscus shell)

**Files:**
- Modify: `src/shell/handlers.rs` (`SelectionHandler`), `src/shell/screenshot.rs`
  (`shot_done`, `Flash`), `src/shell/render.rs` (flash elements),
  `src/shell/motion.rs` (`motion_tick`/`is_animating` count the flash),
  `src/backend/none.rs` (`Snapshot.clipboard_png: Option<usize>`)
- Test: `tests/session.rs`

**Interfaces:**
- Consumes: Task 2 `shot_done`, `Show`; Task 1 `notice`, `failure_notice`,
  `flash_alpha`, `FLASH_MS`.
- Produces:
  - `type SelectionUserData = Option<Arc<[u8]>>`. Clients' own selections use
    `None` as before. `send_selection(.., mime_type, fd, .., data)`: if
    `mime_type == "image/png"` and `data` is `Some`, write the bytes into
    `File::from(fd)` on a short-lived thread (a slow reader must not stall the
    loop). Otherwise just drop the fd.
  - `shot_done` Ok → `set_data_device_selection(&self.dh, &self.seat,
    vec!["image/png".into()], Some(bytes))`, `self.spawn(&notice(&path))`,
    `self.flash = Some(Flash { target, start: self.motion_now() })`,
    `needs_redraw`. Err(reason) → `self.spawn(&failure_notice(&reason))`, no flash.
  - `pub(crate) struct Flash { pub target: ShotTarget, pub start: u64 }`. While
    `flash_alpha` is `Some`, `Show::All` draws it on the target's monitor, above
    everything but the cursor. Screen: a white `SolidColorRenderElement` over the
    monitor. Drop: `shaders.fake_app(&outline_drop, page, scale, 1.0, alpha)`,
    where `outline_drop = drop.sized(content + 2 × ring)`, so the white covers the
    water ring too. `motion_tick` clears it once finished.
  - `Snapshot.clipboard_png` = the byte length of the compositor-set selection
    (`current_data_device_selection_userdata`), `None` otherwise.

- [ ] **Step 1: Write failing tests**

```rust
#[test]
fn a_shot_goes_to_the_clipboard_and_says_so() {
    // Print → eventually snapshot.clipboard_png == Some(len of the saved file);
    // snapshot.spawned has notify-send with "Screenshot saved" and the file name.
}

#[test]
fn the_flash_is_brief_and_not_in_the_picture() {
    // set_clock(10_000); Print; eventually clipboard set → snapshot.animating;
    // set_clock(10_000 + 300) → !animating. The saved PNG's middle pixel is the
    // page colour #fbfbfa (no white flash in it).
}
```

- [ ] **Step 2: Run** `cargo test -q --test session shot` and expect a FAIL.
- [ ] **Step 3: Implement** the items above.
- [ ] **Step 4: Run** the gate. Then do a nested live check: `cargo build
  --release`, then `HOME=/tmp/claude-1000/shots-home ./target/release/meniscus
  --backend winit -- kitty` (the throwaway HOME keeps the owner's Pictures
  untouched). Press Print with the pointer inside the window, and expect a file in
  `/tmp/claude-1000/shots-home/Pictures/Screenshots`. In the nested kitty, `wl-paste
  --list-types` must print `image/png`. Report what was seen. If the host grabs
  Print, say so and rely on the tests.
- [ ] **Step 5: Commit** "Screenshots go to the clipboard, say so, and flash".

### Task 4: Package and ship (safyre-os)

**Files:**
- Modify: `packages/meniscus/meniscus.spec` (`commit`, Release
  `0.24.<YYYYMMDD>git%{shortcommit}`, `Requires: libnotify` with the comment
  "notify-send: the "Screenshot saved" notice.", changelog),
  `packages/meniscus/fetch-sources.sh` (commit + sha256),
  `tests/package/meniscus.bats`

- [ ] **Step 1: Write the failing test** in `tests/package/meniscus.bats`

```bash
@test "Print takes screenshots: listed, and the notice tool is there" {
  run meniscus --list-bindings
  [ "$status" -eq 0 ]
  [[ "$output" == *$'Print\tTake a screenshot of the screen'* ]]
  [[ "$output" == *$'Alt+Print\tTake a screenshot of the drop'* ]]
  rpm -q --requires meniscus | grep -qx libnotify
  [ -x /usr/bin/notify-send ]
}
```

- [ ] **Step 2: Run** `make clean && make test-packages` with the spec still old.
  Expect this test to FAIL.
- [ ] **Step 3: Controller only (needs push):** merge `standalone-screenshots` to
  main in meniscus and push. Pin that commit in `fetch-sources.sh` (recompute the
  sha256) and in the spec, and update the spec as listed. Changelog:
  "- Print saves a screenshot of the screen under the pointer, Alt+Print one of the
  focused drop (Super+Shift+3 / Super+Shift+4 on a Mac keyboard), in
  ~/Pictures/Screenshots, also copied to the clipboard." Check the licence line:
  `cargo tree -e normal --prefix none --format '{l}' | sort -u` in ~/meniscus, and
  confirm every expression is already in the spec's `License:` (jiff is
  `Unlicense OR MIT`, which is listed).
- [ ] **Step 4: Run** `bats tests/scripts && make lint && make clean && make test-packages`
  and expect all to pass.
- [ ] **Step 5: Commit, push, COPR** (controller): meniscus only. It must succeed.

Owner live check after ship (the controller puts it in the hand-off, not a code
step): upgrade, log out and back in. Press Super+Shift+3: a white flash, then the
notice "Screenshot saved", and the file in Pictures/Screenshots. Paste into an app
(e.g. a SafNet text box or an image editor) to get the picture. Press
Super+Shift+4 with a drop focused: a PNG of only the drop, with transparent
corners. Do the same with Print/Alt+Print on an external keyboard if one is
around.

### Task 5: Touch Bar screenshot button (safyre-os) — added 2026-12-09 at owner's request

The owner asked for a screenshot button on the Touch Bar as well. tiny-dfr sends
evdev keys from its config; `Action = "Sysrq"` sends `KEY_SYSRQ` (99), which xkb
maps to `Print`, so meniscus takes a screen shot (Task 2 wiring). No meniscus
change.

**Files:**
- Modify: `config/tiny-dfr/config.toml` (safyre-session)
- Create: `config/tiny-dfr/screenshot.svg` (our own drawing: white strokes on
  transparent, 24×24 viewBox like the Material icons beside it — a screen outline
  with corner brackets; no copied artwork)
- Modify: `packages/safyre-session/safyre-session.spec` (install the svg to
  `%{_datadir}/tiny-dfr/screenshot.svg`; Requires stays), lockstep Release bump of
  the six packages, changelog "Touch Bar: a screenshot button."
- Test: `tests/package/session.bats`

**Facts:** tiny-dfr 0.3.7 merges `/etc/tiny-dfr/config.toml` over
`/usr/share/tiny-dfr/config.toml` key by key, so an array key replaces the whole
array: the Safyre file must list all 13 media buttons. Icons are looked up by name
in `/usr/share/tiny-dfr/`. Check whether tiny-dfr reloads its config on change; if
not, `%post` runs `systemctl try-restart tiny-dfr.service` (guarded, never fails the
transaction).

- [ ] **Step 1: Failing bats test** `"Touch Bar has a screenshot button"`: the
  config's `MediaLayerKeys` contains `{ Icon = "screenshot", Action = "Sysrq" }`
  right after the `search` button, still contains all 12 stock media buttons in
  their order, and `/usr/share/tiny-dfr/screenshot.svg` exists and is valid XML
  (`xmllint --noout`).
- [ ] **Step 2: Implement.** Media layer order: brightness_low, brightness_high,
  mic_off, search, **screenshot**, backlight_low, backlight_high, fast_rewind,
  play_pause, fast_forward, volume_off, volume_down, volume_up. Keep
  `MediaLayerDefault = true` and the file's comment header (update it to mention
  the button).
- [ ] **Step 3: Run** `bats tests/scripts && make lint && make clean && make
  test-packages`; expect PASS. Also validate the TOML parses
  (`python3 -c 'import tomllib,sys;tomllib.load(open(sys.argv[1],"rb"))' config/tiny-dfr/config.toml`).
- [ ] **Step 4: Commit** "Touch Bar: a screenshot button". Shipped together with
  Task 4 (controller).

Owner live check: tap the new Touch Bar button → same as Print.
