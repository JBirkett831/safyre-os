# Safyre Battery Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A circular drop full of clear water whose volume is the battery percentage, with the percent in the centre, sloshing when dragged; opened from the wheel, never wired, opening top-left, resizable.

**Architecture:** meniscus (`~/meniscus`) gains "gadgets": one table of app ids whose drops are always perfect circles, are never wired, open top-left, exist once, move on a plain drag, and are told their drop's motion over a Unix socket. A new app, Safyre Battery (`~/safyre-battery`), reads the battery from sysfs, simulates a 1-D water surface driven by that motion, and draws it with GL ES. Packaging in `~/safyre-os`.

**Tech Stack:** Rust 2024. meniscus: Smithay + calloop (existing), `rustix` 1.x (`net` feature) for `SO_PEERCRED`. App: winit 0.30, glutin 0.32, glutin-winit 0.5, glow 0.16, fontdue 0.9 (same versions as `~/safyre-files/Cargo.toml`).

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-07-safyre-battery-design.md`

## Global Constraints

- Gadget app id: `safyre-battery` (window `app_id`, desktop file `safyre-battery.desktop`, binary `safyre-battery`).
- Motion socket: `$XDG_RUNTIME_DIR/meniscus-motion.sock`; one line per changed frame: `<window number> <time ms> <centre x> <centre y> <diameter>` (logical px of the page; window number per connection, 0, 1, … in mapping order).
- Only gadget windows are ever reported on the socket.
- Water volume at rest = `percent / 100` of the circle's area; 0 % = empty.
- Battery: first `/sys/class/power_supply/*` with `type` = `Battery`; `capacity` 0–100; `status` `Charging` → bubbles. Read every 10 s. No battery → "—" over an empty drop.
- Percent change glides over ~2 s.
- Water: clear, colourless glass (no tint), visible through surface line, highlights, refraction.
- Idle (settled, not charging): no drawing; wake only for motion lines or the 10 s battery read.
- Gadget opens top-left: nearest free spot to the top-left corner (`find_free`), keeps its remembered size, never its remembered position. Never covers or pushes another drop.
- A press with the left button anywhere on a gadget drop moves it (no modifier); the app never receives that press.
- meniscus commit gate (from project memory): `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, ONE `cargo test` run, check its exit status. Same gate in `~/safyre-battery`.
- No `unsafe` beyond the glutin context/surface creation, copied from `safyre-files/src/render/gpu.rs` with its SAFETY comments.

## Review Focus

1. **Drop rebuilt elsewhere loses its roundness** (placement, resize, puddle toggle, motion looks, multi-monitor move): the gauge must stay a circle through all of them — Task 1 pins `place`, `find_free`, `scaled`, `resize_by_notches`, `toggle_puddle` and motion `look`.
2. **Second launch while the first gauge is put away as a bead**: expect the bead to come back, one gauge only — Task 3 test.
3. **Motion socket client that stops reading** (app hung or killed): meniscus must never block or grow memory; it drops that client — Task 5 test.
4. **App started where there is no meniscus socket** (other session, socket file stale): the app runs with still water, no error loop — Task 7 test.
5. **Battery read races or garbage** (`capacity` missing, `"101\n"`, empty during resume): clamp to 0–100, keep last good value — Task 6 test.

---

## Part A: meniscus (repo `~/meniscus`, branch `gadgets` off `main`)

### Task 1: Gadget table and drops that stay round

**Files:**
- Modify: `src/model/bindings.rs` (next to `is_terminal`)
- Modify: `src/model/drop.rs` (`Drop`, `exponent`, `roundness`, `scaled`)
- Modify: `src/model/mod.rs` (`Entry`, `find_free`'s `at`, `place`, `Page::link`, new `set_gadget`, `is_gadget`)
- Modify: `src/model/desk.rs` (forward `set_gadget`, `is_gadget`)
- Modify: `src/model/motion.rs` (`squashed`, `grow`, `towards_bead`, `bead_drop` keep the flag)
- Modify: `src/shell/render.rs` (`on` closure keeps the flag)

**Interfaces:**
- Produces: `pub fn is_gadget(app_id: &str) -> bool` in `model::bindings` (true only for `"safyre-battery"`).
- Produces: `Drop { centre, content, pub round: bool }`; `Drop::new` sets `round: false`; `Drop::at(&self, centre: Point) -> Drop` and `Drop::sized(&self, content: Size) -> Drop` keep `round`. When `round`, `exponent()` returns `OVAL_EXPONENT` and `roundness()` returns 1.0 at every size.
- Produces: `Page::set_gadget(&mut self, id: WindowId)` (sets `Entry.gadget = true` and the drop's `round`), `Page::is_gadget(&self, id) -> bool`; `Desk::set_gadget(id)`, `Desk::is_gadget(id) -> bool`. `Page::link` returns false if either end is a gadget.

- [ ] **Step 1: Write the failing tests** (`src/model/drop.rs` tests and `src/model/mod.rs` tests)

```rust
#[test]
fn a_round_drop_is_a_circle_at_every_size() {
    let page = Size::new(1920.0, 1080.0);
    let mut d = Drop::new(Point::new(500.0, 500.0), Size::new(400.0, 400.0));
    d.round = true;
    for w in [40.0, 400.0, Drop::puddle_content(1.0, page).w] {
        let d = d.sized(Size::new(w, w));
        assert_eq!(d.exponent(page), OVAL_EXPONENT);
        assert_eq!(d.roundness(page), 1.0);
        let h = d.inner_half(page);
        assert!((h.w - h.h).abs() < 1e-9);
    }
}

#[test]
fn a_gadget_stays_round_and_unwired_through_page_changes() {
    let mut page = Page::new(Size::new(1920.0, 1080.0));
    page.add(WindowId(1), Size::new(400.0, 400.0));
    page.add(WindowId(2), Size::new(800.0, 600.0));
    page.set_gadget(WindowId(1));
    page.resize_by_notches(WindowId(1), 5.0);
    page.toggle_puddle(WindowId(1));
    page.move_by(WindowId(1), 30.0, 0.0);
    let d = page.drop(WindowId(1)).unwrap();
    page.place_free(WindowId(1), d);
    assert!(page.drop(WindowId(1)).unwrap().round);
    assert!(!page.drop(WindowId(2)).unwrap().round);
    assert!(!page.link(WindowId(1), WindowId(2), WireKind::Opened));
    assert!(!page.link(WindowId(2), WindowId(1), WireKind::Opened));
}
```

Plus in `src/model/motion.rs` tests: a round drop's `look(drop, page, t).drop.round` is true for every `MotionKind` at t = 0, mid, end. Plus in `bindings.rs`: `is_gadget("safyre-battery")`, `!is_gadget("kitty")`.

- [ ] **Step 2: Run them, expect compile failure** — `cargo test --lib round gadget` → errors: no field `round`, no `set_gadget`.
- [ ] **Step 3: Implement.** Add the field and helpers; replace every `Drop::new(c, d.content)`-style rebuild of an existing drop with `d.at(c)` / `d.sized(s)` (call sites listed in Files; `grep -rn "Drop::new(" src` must afterwards show only constructions of brand-new drops). `Entry` gets `gadget: bool` (false in `add`/`place`).
- [ ] **Step 4: Gate** — fmt, clippy, one `cargo test`; all pass.
- [ ] **Step 5: Commit** — `feat(model): gadgets: round drops that are never wired`.

### Task 2: A gadget window opens top-left, unwired, keeping its size

**Files:**
- Modify: `src/shell/mod.rs` (`map_window`)
- Modify: `src/shell/memory.rs` (`recall_drop`: for a gadget use only the remembered content size)
- Modify: `src/shell/signal.rs` (`link_new_window`: for a gadget only consume a matching wheel launch, link nothing)
- Modify: `src/model/mod.rs` (new `Page::place_top_left(&mut self, id: WindowId)`), `src/model/desk.rs` (forward)
- Test: `tests/gadgets.rs` (new)

**Interfaces:**
- Consumes: `is_gadget`, `Desk::set_gadget`, `Desk::is_gadget` (Task 1).
- Produces: `Page::place_top_left(id)`: `find_free` with `prefer = |half| vec![Point::new(PLACE_GAP + half.w, PLACE_GAP + half.h)]`, keeping the drop's current content.

- [ ] **Step 1: Failing integration tests** in `tests/gadgets.rs` (pattern: `tests/monitors.rs`, `Client::mapped_toplevel_with_app_id`):
  - `a_gadget_opens_in_the_top_left`: map `safyre-battery` while the pointer is at page centre → its drop's outline bounds start within `PLACE_GAP + 1` of x = 0 and y = 0.
  - `a_gadget_beside_a_drop_in_the_corner_takes_the_nearest_free_spot`: map a plain window, Alt-drag it to the top-left, then map the gadget → no overlap of bounds; gadget centre is the free spot nearest the corner (its centre distance to the corner is less than to any other corner).
  - `a_gadget_keeps_its_size_but_not_its_place`: use `use_memory_file(tmp)`; map gadget, Alt-scroll to grow, Alt-drag to the middle, close; map again → same content width (±1 px), top-left again.
  - `a_gadget_gets_no_wire_from_its_opener`: client A activates a token, gadget toplevel activates with it (as `tests/signal.rs` does for linked windows) → `snapshot.page.signal()` has no wire touching the gadget.
  - `a_gadget_is_a_circle_even_as_a_puddle`: map gadget (square buffer), focus it, Alt+F → `drop.round` and exponent 2.
- [ ] **Step 2: Run** `cargo test --test gadgets` → fails (drop centred, wired).
- [ ] **Step 3: Implement.** In `map_window`, after `desk.add`: if `app_id.as_deref().is_some_and(is_gadget)` → `desk.set_gadget(id)`, size from memory via `recall_drop`, then `desk.place_top_left(id)`; skip the normal position recall. `link_new_window` returns after consuming the wheel launch for gadgets (no `link_and_focus`, `link_parent`, `link_by_ancestry`). Arrival plays `start_fall` as now.
- [ ] **Step 4: Gate.**
- [ ] **Step 5: Commit** — `feat: gadgets open top-left, keep their size, never wire`.

### Task 3: One gadget of a kind; a plain drag moves it

**Files:**
- Modify: `src/shell/mod.rs` (`map_window`: single instance)
- Modify: `src/shell/input.rs` (pointer button, ~line 715: plain left press on a gadget starts `input.drag`)
- Test: `tests/gadgets.rs`

**Interfaces:**
- Consumes: Task 1–2.
- Produces: nothing new for later tasks.

- [ ] **Step 1: Failing tests:**
  - `a_second_gauge_closes_and_the_first_comes_forward`: map gadget A, map plain window B (focused), map gadget C → C's toplevel receives `close`; snapshot has one gadget drop, A focused.
  - `a_second_gauge_brings_back_a_put_away_one`: map A, Alt+M (put away), map C → A not away, C closed.
  - `a_plain_drag_moves_a_gadget`: press left at gadget centre (no Alt), move +200,+100, release → centre moved by (200,100) ±1; `snapshot.page.signal()` empty; the gadget client's pointer saw no button event (`Client` records `wl_pointer::Event::Button` — add a counter to the test client state if missing).
  - `a_plain_press_on_a_normal_drop_still_goes_to_the_app` (regression).
- [ ] **Step 2: Run** → fail.
- [ ] **Step 3: Implement.** Single instance: in `map_window` when a gadget's app id is already held by another window in `memory.app_ids`, `send_close()` the new toplevel, do not add a drop, and `restore` (if away) + focus the existing one. Plain drag: in the hit branch, `if button == BTN_LEFT && self.desk.is_gadget(id)` → same as the Mod+drag branch (focus, `input.drag = Some(id)`, return) and insert into `focus_only` so the release isn't forwarded.
- [ ] **Step 4: Gate.**
- [ ] **Step 5: Commit** — `feat: one gadget of a kind; gadgets move on a plain drag`.

### Task 4: Motion lines (model)

**Files:**
- Create: `src/model/motion_feed.rs` (+ `pub mod motion_feed;` in `src/model/mod.rs`)

**Interfaces:**
- Produces:
  ```rust
  pub struct MotionFeed { /* last sent (centre, diameter) per window */ }
  impl MotionFeed {
      pub fn new() -> Self;
      /// Lines for this frame: one per window whose centre or diameter moved
      /// more than 0.01 px since the last line for it.
      pub fn lines(&mut self, time_ms: u64, drops: &[(usize, Point, f64)]) -> Vec<String>;
      pub fn forget(&mut self, number: usize);
  }
  ```
  Line format exactly `format!("{number} {time_ms} {:.2} {:.2} {:.2}\n", x, y, d)`.

- [ ] **Step 1: Failing tests:** first call emits a line per window; unchanged second call emits nothing; moved window only emits its own line; exact text `"0 1000 10.00 20.00 30.00\n"`.
- [ ] **Step 2: Run** → fail. **Step 3: Implement.** **Step 4: Gate.**
- [ ] **Step 5: Commit** — `feat(model): motion feed lines for gadgets`.

### Task 5: Motion socket (shell)

**Files:**
- Create: `src/shell/motion_socket.rs` (+ `mod motion_socket;` in `src/shell/mod.rs`)
- Modify: `src/shell/render.rs` (`send_frames` calls `self.feed_motion()`)
- Modify: `src/shell/session.rs` or `src/main.rs` (serve at `$XDG_RUNTIME_DIR/meniscus-motion.sock` on startup for nested and tty sessions; remove a stale file first)
- Modify: `src/backend/none.rs` (new `Headless::serve_motion(&self, path: PathBuf)` command)
- Modify: `Cargo.toml` (`rustix = { version = "1", features = ["net"] }`)
- Test: `tests/gadgets.rs`

**Interfaces:**
- Consumes: `MotionFeed` (Task 4), `window_pid` (`shell/signal.rs`, `pub(crate)`), the drawn-look computation from `render_monitor` (`self.motions.get(&id).map(|m| m.look(drop, page, now)).unwrap_or(Look::at_rest(drop))`) — factor it into `fn drawn_drop(&self, id: WindowId) -> Option<Drop>` in `render.rs` and use it in both places.
- Produces: `MeniscusState::serve_motion(&mut self, path: &Path) -> std::io::Result<()>` (binds, non-blocking listener as a calloop `Generic` source); `fn feed_motion(&mut self)`.

Behaviour: on accept, read the peer pid with `rustix::net::sockopt::socket_peercred`; each subscriber has its own `MotionFeed` and a window-number map (gadget windows of that pid, numbered in mapping order). `feed_motion` writes each subscriber's lines with non-blocking `write`; `WouldBlock` with more than 64 KiB unsent, or any other error, drops the subscriber. Diameter = 2 × `outline_half(page).w` of the drawn drop. Page coordinates are desk coordinates minus the monitor origin.

- [ ] **Step 1: Failing tests:**
  - `a_gadget_hears_its_drop_move`: `serve_motion(tmp/sock)`; connect `UnixStream`; map gadget; plain-drag it +100 px x → read lines until one has centre x larger by 100 ±1; first field `0`.
  - `other_windows_are_never_reported`: same pid maps a plain window and drags it → no line arrives within 300 ms (read with timeout).
  - `a_client_that_stops_reading_is_dropped`: connect, never read, drag the gadget in a loop for 2000 motions → meniscus still answers `snapshot()` promptly (under 1 s).
- [ ] **Step 2: Run** → fail. **Step 3: Implement.** **Step 4: Gate.**
- [ ] **Step 5: Commit** — `feat: motion socket tells gadgets how their drop moves`.

## Part B: Safyre Battery (new repo `~/safyre-battery`, MIT, local git)

### Task 6: Crate and battery reading

**Files:**
- Create: `Cargo.toml` (name `safyre-battery`, edition 2024, deps as Tech Stack; `[lints.rust] unsafe_code = "deny"`), `LICENSE` (MIT, copy from safyre-files), `README.md` (what it is, one paragraph), `src/main.rs`, `src/lib.rs`, `src/battery.rs`, `.gitignore` (`target/`)

**Interfaces:**
- Produces:
  ```rust
  #[derive(Debug, Clone, Copy, PartialEq)]
  pub struct Reading { pub percent: u8, pub charging: bool }
  /// The first supply with type Battery under `dir` (normally
  /// /sys/class/power_supply). None if there is no battery.
  pub fn find(dir: &Path) -> Option<PathBuf>;
  /// Read one battery; `last` is returned for unreadable or garbled files.
  pub fn read(battery: &Path, last: Option<Reading>) -> Option<Reading>;
  ```

- [ ] **Step 1: Failing tests** (temp dirs shaped like sysfs): finds `macsmc-battery` among `macsmc-ac` (type Mains) and a USB-C source; `capacity "58\n"` + `status "Charging\n"` → `Reading { percent: 58, charging: true }`; `"101\n"` → 100; missing `capacity` with `last = Some(r)` → `Some(r)`; `"abc"` with `last = None` → `None`; `Full` / `Discharging` / `Not charging` → `charging: false`.
- [ ] **Step 2: Run** `cargo test` → fail. **Step 3: Implement.** **Step 4: Gate.**
- [ ] **Step 5: Commit** (after `git init`) — `feat: read the battery from sysfs`.

### Task 7: Motion client

**Files:**
- Create: `src/motion.rs`

**Interfaces:**
- Produces:
  ```rust
  #[derive(Debug, Clone, Copy, PartialEq)]
  pub struct Sample { pub t_ms: u64, pub x: f32, pub y: f32, pub diameter: f32 }
  pub fn parse(line: &str) -> Option<Sample>;   // ignores the window number
  /// Acceleration of the drop in diameters per second², from recent samples
  /// (finite differences over the last three, each step at least 4 ms apart;
  /// zero until three exist; samples older than 100 ms are dropped).
  pub struct Kinematics { /* … */ }
  impl Kinematics { pub fn new() -> Self; pub fn push(&mut self, s: Sample); pub fn accel(&self, now_ms: u64) -> (f32, f32); }
  /// Connect to $XDG_RUNTIME_DIR/meniscus-motion.sock in a thread that sends
  /// each parsed sample to `send`; returns false if there is no socket.
  pub fn listen(send: impl Fn(Sample) + Send + 'static) -> bool;
  ```
- [ ] **Step 1: Failing tests:** `parse("0 1000 10.00 20.00 30.00")` → sample; garbage → None; constant velocity → accel ≈ (0,0); x = ½·a·t² with a = 2 diameters/s² → accel.x within 10 %; after 200 ms of no samples → (0,0); `listen` with `XDG_RUNTIME_DIR` pointing at an empty temp dir → returns false without panicking (Review Focus 4).
- [ ] **Step 2: Run** → fail. **Step 3: Implement.** **Step 4: Gate.**
- [ ] **Step 5: Commit** — `feat: hear the drop's motion from meniscus`.

### Task 8: Water

**Files:**
- Create: `src/water.rs`

**Interfaces:**
- Produces:
  ```rust
  pub const COLUMNS: usize = 64;
  /// Height (−1 = bottom, 1 = top of the unit circle) of a flat surface with
  /// `fill` (0..=1) of the circle's area below it.
  pub fn rest_level(fill: f32) -> f32;
  pub struct Water { /* heights[COLUMNS], velocities, level, target_level */ }
  impl Water {
      pub fn new(fill: f32) -> Self;               // already at rest
      pub fn set_fill(&mut self, fill: f32);        // level glides there over ~2 s
      pub fn step(&mut self, dt: f32, accel: (f32, f32));
      pub fn heights(&self) -> &[f32; COLUMNS];
      pub fn settled(&self) -> bool;
  }
  ```
  Model: damped 1-D wave equation on the surface heights around `level`; horizontal acceleration adds a slope (surface rises on the side opposite the acceleration, i.e. `accel.0 > 0` ⇒ left columns rise), vertical acceleration scales effective gravity (wave speed). Each step re-centres the mean of `heights` on `level` (volume conserved). `rest_level` by bisection on circle-segment area `(θ − sin θ) / (2π)`. Sub-step so `dt` up to 50 ms is stable. Constants are the builder's (spec §7); the tests fix behaviour.
- [ ] **Step 1: Failing tests:** `rest_level(0.0) == -1.0`, `rest_level(1.0) == 1.0`, `rest_level(0.5).abs() < 1e-4`, monotonic over 0..1 in 0.01 steps, segment area of `rest_level(0.3)` = 0.3 ±1e-4; a fresh `Water::new(0.58)` is `settled()`; after `step(0.016, (5.0, 0.0))` ×10 the first column is higher than the last; after that, 4 s of `step(0.016, (0,0))` → `settled()`; mean of heights stays `level` ±1e-4 through all of it; `set_fill(0.2)` → level reaches `rest_level(0.2)` ±1e-3 after 2.5 s and is between the two levels at 1 s; heights stay finite and within ±1.5 for 10 s of random accelerations up to ±50.
- [ ] **Step 2: Run** → fail. **Step 3: Implement.** **Step 4: Gate.**
- [ ] **Step 5: Commit** — `feat: water surface that sloshes and keeps its volume`.

### Task 9: Drawing and the app loop

**Files:**
- Create: `src/gpu.rs` (copy of `~/safyre-files/src/render/gpu.rs`, trimmed to what this app uses), `src/draw.rs` (shader + text), `src/app.rs` (winit loop), `src/shaders/water.frag`, `src/shaders/quad.vert`, `safyre-battery.desktop`
- Modify: `src/main.rs`

**Interfaces:**
- Consumes: `battery::{find, read, Reading}`, `motion::{listen, Kinematics, Sample}`, `water::{Water, COLUMNS}`.
- Produces: the binary.

Window: `with_name("safyre-battery", "safyre-battery")`, title "Battery", inner size 220×220 logical, min 64×64, max 400×400 (meniscus honours max size, `src/model/view.rs` `layout_size`, so the app never draws page-sized). Draw: full-window quad; fragment shader clips to the inscribed circle, draws water below the surface (heights in a `uniform float h[64]`, linearly interpolated), a bright 1–2 px surface line, a soft vertical gradient and a specular highlight inside the water, a faint refraction shift of whatever is below (the surface is transparent; colourless — alpha only, white/grey highlights), up to 12 bubbles (`uniform vec3 bubbles[12]`: x, y, radius) while charging. Text: fontdue, `/usr/share/fonts/rsms-inter-fonts/Inter-Regular.ttf` (same as safyre-files), `"{percent}%"` or `"—"`, height 22 % of the window, uploaded as a texture when the string or size changes; white with a dark soft shadow so it reads over water and air. Loop: `ControlFlow::WaitUntil(next battery read)` while settled and not charging; while the water moves or bubbles rise, request a redraw each frame and step the water by the real frame time (cap 50 ms). Motion samples arrive through an `EventLoopProxy` user event and wake the loop. Desktop file: `Name=Battery`, `Exec=safyre-battery`, `Icon=battery`, `Categories=Utility;`, `StartupWMClass=safyre-battery`.

- [ ] **Step 1: Test** (in `src/app.rs`): a pure `fn needs_frames(water: &Water, reading: Option<Reading>) -> bool` → false for a settled water and not charging; true while charging; true after a step with acceleration.
- [ ] **Step 2: Run** → fail. **Step 3: Implement** the app.
- [ ] **Step 4: Gate**, then a live check: `cargo build --release`; with meniscus running (nested `~/meniscus/target/release/meniscus` + `--` app, or the real session), start `target/release/safyre-battery`; screenshot with `grim` (meniscus session) and look: circle, water at the battery level, percent centred; plain-drag it and screenshot mid-drag: surface tilted. Check CPU when still: `top -b -n 3 -p $(pgrep safyre-battery)` shows ~0 %.
- [ ] **Step 5: Commit** — `feat: draw the water drop and run the app`.

## Part C: Ship

### Task 10: Package and pin

**Files:**
- Create: `~/safyre-os/packages/safyre-battery/safyre-battery.spec`, `fetch-sources.sh` (copy the safyre-files pair; Summary "Safyre's water drop battery gauge"; Requires `rsms-inter-fonts`, `libxkbcommon`, `libwayland-client`, `libwayland-egl`; install binary + desktop file)
- Modify: `~/safyre-os/packages/meniscus/{meniscus.spec,fetch-sources.sh}` (pin the merged `gadgets` commit; bump Release; changelog "Gadgets: Safyre Battery's drop is round, unwired, top-left, single, moves on a plain drag, and hears its motion.")
- Modify: `~/safyre-os/packages/safyre-session/*` only if the session needs to `Recommends: safyre-battery` (it should, so the wheel lists it after `dnf upgrade`).

- [ ] **Step 1:** Ask the owner before creating the public GitHub repo `JBirkett831/safyre-battery` (outward-facing) and before pushing meniscus `main`.
- [ ] **Step 2:** Push both; compute sha256 of each GitHub archive tarball; fill `fetch-sources.sh`.
- [ ] **Step 3:** `git status` in `~/safyre-os` shows no `??` files that the package needs; `make clean && make test-packages` passes.
- [ ] **Step 4:** Commit and push `~/safyre-os`; add the COPR package (`copr-cli add-package-scm safyre --name safyre-battery …` with the same SCM settings as safyre-files) and build meniscus, safyre-battery, safyre-session; `copr-cli watch-build` until succeeded.
- [ ] **Step 5:** Owner: `sudo dnf upgrade --refresh`, log out/in, open Battery from the wheel.
