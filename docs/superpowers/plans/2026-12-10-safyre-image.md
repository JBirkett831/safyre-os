# Safyre Image Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native drop-style image editor, Safyre Image. It brings pictures in (open, add as layer, paste) and has layers, a connected magic wand that understands fake checkerboards, lasso, brush and eraser, tint/HSB recolour, text with any font, resize/rotate/flip/crop, zoom and pan past the edges, and undo. It saves PNG/JPEG and keeps every picture's layers automatically.

**Architecture:** A new Rust crate `~/safyre-image` built like Safyre Files: winit + glutin + glow, with a hand-drawn scene of beads and pills.
- A pure, unit-tested core (`doc/`, `tools/`, `io/`, `view`, `ui/layout`) holds every pixel operation as CPU code on RGBA8 buffers.
- The renderer uploads layers as GPU textures (dirty-rect updates) and draws them under the view transform.
- `app.rs` turns input into core calls.
- Each picture is one process and one drop. Opening another picture spawns `safyre-image <path>`.

**Tech Stack:** Rust 2024, plus these crates:
- winit 0.30, glutin 0.32, glutin-winit 0.5, glow 0.16, raw-window-handle 0.6 (same as Files)
- png 0.17, zune-jpeg 0.4, image-webp, gif, jpeg-encoder
- cosmic-text (shaping, fontdb, swash rasterising); fontdue is used only for UI labels, as in Files
- serde/serde_json (manifest), zbus 5 (blocking FileChooser portal), anyhow
- dev: tempfile

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-10-safyre-image-design.md` (owner-approved 2026-12-10). Read it with this plan.

## Global Constraints

**Name and look**
- The app name is "Safyre Image". The binary, package and app id are `safyre-image`.
- Chrome is black and white only: `#111`, `#555`, `#f6f6f4`, glass beads and pills. No Pixlr names, icons or artwork.
- Nothing interactive sits in a corner: every bead and pill sits inside the oval `FRAME = 0.94` (Files' constant) of the window.

**Network and dependencies**
- No network use anywhere, and no crate that fetches anything.
- Don't add new git dependencies.

**Code rules**
- `unsafe_code = "deny"`, allowed only in `render/` (GL) as in Files.
- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` and `cargo test` are clean at every commit.

**Limits**
- Pictures up to 16384×16384 px and 100 megapixels. Larger files are refused with the message `This picture is too big to open (largest is 16384 × 16384).`
- Undo keeps at least 50 steps within a 768 MiB budget. Beyond 50 steps or the budget, the oldest step is dropped. Undo history doesn't survive closing.

**Exact copy**
- Picture bead pill, in this order: `New`, `Open…`, `Add as layer…`, `Paste as new`, `Save PNG…`, `Export JPEG…`, `Undo`, `Redo`.
- Layer menu, in this order: `Copy`, `Paste`, `Duplicate`, `Merge down`, `Hide`/`Show`, `Rename`, `Delete`.
- Tool names on hover: `Move`, `Magic wand`, `Lasso`, `Brush`, `Eraser`, `Text`, `Recolour`, `Transform`.

**Shortcuts**
- Tools: V move, W wand, L lasso, B brush, E eraser, T text, R recolour.
- Edit: Ctrl+C/X/V, Delete, Ctrl+J cut to layer, Ctrl+E merge down, Ctrl+Z / Ctrl+Shift+Z.
- Files: Ctrl+Shift+S Save PNG, Ctrl+O Open, Ctrl+N New.
- View: + / − zoom, 0 fit, 1 100 %. Space+drag, middle-drag or two-finger scroll pans. Ctrl+scroll zooms around the pointer.

**Kept pictures**
- They live in `$XDG_DATA_HOME/safyre-image/pictures/<id>/`, with `manifest.json` plus `layer-<n>.png`. They're written atomically (temp dir + rename), 2 s after the last change and on close.
- The recent list is `$XDG_DATA_HOME/safyre-image/recent.json`, newest first, max 24.

**Dev runs**
- Every dev or offscreen run sets `XDG_DATA_HOME`, `XDG_CONFIG_HOME`, `XDG_CACHE_HOME` and `XDG_STATE_HOME` to a scratch dir, so the owner's profile is never touched.

**Git and shipping**
- The repo is `~/safyre-image`, local git only. Create the GitHub repo, push and build in COPR only with the owner's OK.

## Review Focus

1. **A JPEG with a "white" background that's really 250–255 with speckle, around a subject that has pure-white highlights touching the edge.** The wand should take the background and stop at the subject's outline. Highlights not connected to the clicked area stay. (Task 5 `wand_jpeg_speckle_stops_at_outline`.)
2. **A fake checkerboard whose squares are cut off unevenly at the picture's edges, or scaled with blurry square edges.** One click should still take all of it. (Task 5 `wand_checker_offset_and_blurred`.)
3. **Pasting while the clipboard holds text, nothing, or a huge image.** Expect no crash: a quiet note (`The clipboard has no picture`), or the too-big message. (Task 13 `paste_without_image_is_a_note`.)
4. **A crash or kill mid-save of a kept picture.** The previous complete state is what reopens, never a half-written folder. (Task 12 `interrupted_save_keeps_previous`.)
5. **An eraser or brush stroke dragged far outside the layer, or a layer moved partly off the picture.** Nothing panics, and pixels outside the layer's bounds are ignored. (Task 8 `stroke_outside_layer_is_clipped`.)

---

## File map (`~/safyre-image`)

| Path | Responsibility |
|---|---|
| `src/doc/image.rs` | `Image` RGBA8 (premultiplied = **no**; straight alpha), `Rect` |
| `src/doc/mod.rs` | `Doc`, `Layer`, `LayerKind`, layer ops |
| `src/doc/mask.rs` | `Mask` (coverage 0–255), boolean ops, bounds, feather |
| `src/doc/compose.rs` | flatten with straight-alpha "over" |
| `src/doc/history.rs` | undo/redo of rect diffs + structural snapshots |
| `src/tools/wand.rs` | connected wand, pattern detection, remove background |
| `src/tools/lasso.rs` | polygon → anti-aliased mask |
| `src/tools/paint.rs` | brush/eraser dabs along a stroke |
| `src/tools/colour.rs` | tint, hue/saturation/brightness |
| `src/tools/transform.rs` | resize, rotate, flip, crop, canvas size |
| `src/tools/text.rs` | `TextSpec` → `Image` via cosmic-text; installed font list |
| `src/io/load.rs`, `src/io/save.rs` | decode PNG/JPEG/WebP/GIF; encode PNG/JPEG |
| `src/io/store.rs` | kept pictures + recent list |
| `src/io/clip.rs` | clipboard via wl-paste/wl-copy through a `Runner` |
| `src/io/portal.rs` | FileChooser OpenFile/SaveFile over zbus (blocking, on a thread) |
| `src/view.rs` | zoom/pan, screen↔picture, fit in oval |
| `src/ui/layout.rs` | bead/pill positions along the oval, hit targets |
| `src/ui/scene.rs` | `Scene`/`Item`/`Target` (adapted from Files) |
| `src/render/{mod,gpu,text}.rs`, `src/render/shaders/*` | copied from Files, plus a canvas pass |
| `src/render/canvas.rs` | layer textures, checkerboard, marching ants |
| `src/app.rs`, `src/main.rs` | event loop, input → tools, process per picture |
| `safyre-image.desktop` | Open-with entry for image MimeTypes |

---

### Task 1: Scaffold and window

**Files:**
- Create the crate `~/safyre-image`: `Cargo.toml` (deps from Tech Stack, `[lints.rust] unsafe_code = "deny"`, MIT `LICENSE`), `src/main.rs`, `src/lib.rs`, `src/app.rs`, `safyre-image.desktop`, `README.md`, and `.gitignore` (`/target`, `.superpowers/`).
- Copy from `~/safyre-files/src/render/`: `gpu.rs`, `text.rs`, `shaders/quad.vert`, `shaders/shape.frag` and the `Renderer` drawing of `Item::{Bead, Pill, Text}`.
- Copy `~/safyre-files/src/scene.rs`, trimmed to `Item`, `Area`, `Scene`, `FRAME` and `hit`, into `src/ui/scene.rs`.

**Interfaces:**
- Produces:
  - `pub fn run(start: Option<PathBuf>) -> anyhow::Result<()>` in `app.rs`.
  - `main` parses `safyre-image [FILE]`, `--help` and `--version` (prints `safyre-image 0.1.0`).
- Desktop file:
  - `Name=Safyre Image`, `Exec=safyre-image %f`, `Icon=image-x-generic`, `StartupWMClass=safyre-image`
  - `MimeType=image/png;image/jpeg;image/webp;image/gif;`
  - `Categories=Graphics;2DGraphics;RasterGraphics;`

- [ ] **Step 1: Write the test `main_version`.** It's an integration test (`tests/cli.rs`): running the binary with `--version` prints `safyre-image 0.1.0`.
- [ ] **Step 2: Run it and make sure it fails.** Run `cargo test --test cli`. Expected: FAIL (no binary).
- [ ] **Step 3: Implement it.** `main`/`run` open a window titled "Safyre Image" that draws a `#f6f6f4` page. It has no app logic yet.
- [ ] **Step 4: Check it.**
  - Run `cargo test` and clippy. Expected: clean.
  - Take an offscreen screenshot, with XDG dirs pointed at scratch: `~/meniscus/target/release/meniscus --backend offscreen --shot-after 0.5 --scale 2 --out $S/t1.png -- ./target/debug/safyre-image`.
  - Expected: a near-white drop.
- [ ] **Step 5: Commit** (after `git init`) with message `scaffold: Safyre Image window`.

### Task 2: Image, Layer, Doc, compose

**Files:** create `src/doc/{mod,image,compose}.rs`.

**Interfaces:**
- Produces:
  ```rust
  #[derive(Clone, PartialEq)] pub struct Image { pub w: u32, pub h: u32, pub px: Vec<u8> } // RGBA8 straight alpha
  impl Image { pub fn new(w,h)->Image /*transparent*/; pub fn get(&self,x,y)->[u8;4]; pub fn set(&mut self,x,y,[u8;4]); pub fn crop(&self, r: Rect)->Image; pub fn paste(&mut self, src:&Image, x:i32, y:i32) }
  #[derive(Clone, Copy, PartialEq, Debug)] pub struct Rect { pub x: i32, pub y: i32, pub w: u32, pub h: u32 }
  impl Rect { pub fn intersect(self, o: Rect) -> Option<Rect>; pub fn union(self, o: Rect) -> Rect }
  pub enum LayerKind { Raster, Text(crate::tools::text::TextSpec) }
  pub struct Layer { pub name: String, pub image: Image, pub x: i32, pub y: i32, pub visible: bool, pub kind: LayerKind }
  pub struct Doc { pub w: u32, pub h: u32, pub layers: Vec<Layer> /* bottom first */, pub current: usize, pub selection: Option<mask::Mask> }
  impl Doc {
    pub fn new(w: u32, h: u32) -> Doc;          // one transparent layer "Layer 1"
    pub fn from_image(img: Image, name: &str) -> Doc;
    pub fn add_layer(&mut self, l: Layer) -> usize;   // above current, becomes current
    pub fn remove_layer(&mut self, i: usize);         // never leaves zero layers
    pub fn move_layer(&mut self, from: usize, to: usize);
    pub fn duplicate(&mut self, i: usize) -> usize;   // name "<name> copy"
    pub fn merge_down(&mut self, i: usize) -> bool;   // false at bottom
    pub fn next_name(&self) -> String;                // "Layer N"
  }
  pub fn compose::flatten(doc: &Doc) -> Image;        // visible layers, straight-alpha over
  ```
- Ruling for the builder: `LayerKind::Text` needs `TextSpec` from Task 11. Until then, define `pub struct TextSpec` there with its fields (Task 11's Interfaces) and no rendering.

- [ ] **Step 1: Write the failing tests:**
  - `over_half_red_on_blue`: 50 %-alpha red over opaque blue gives `[128,0,127,255]` (±1).
  - `flatten_skips_hidden`
  - `flatten_respects_offsets_and_clips`: a layer at (−2,−2) shows only its in-bounds part.
  - `merge_down_keeps_look`: `flatten` is the same before and after `merge_down`, and the layer count drops by one.
  - `remove_last_layer_keeps_one`
  - `move_layer_reorders_and_tracks_current`
  - `duplicate_names_copy`
  - `rect_intersect_union`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test doc::`.
- [ ] **Step 3: Implement it.** Merge-down bakes a text layer to raster.
- [ ] **Step 4: Run the tests.** Run `cargo test doc::`. Expected: PASS.
- [ ] **Step 5: Commit** with message `doc: images, layers, flatten`.

### Task 3: Loading and saving files

**Files:** create `src/io/{mod,load,save}.rs` and `tests/fixtures/` (tiny files: rgba.png, gray.png, indexed.png, photo.jpg, a.webp, anim.gif, huge-header.png with a 20000×10 header only).

**Interfaces:**
- `pub fn load::open(path: &Path) -> Result<Image, LoadError>` and `pub fn load::decode(bytes: &[u8]) -> Result<Image, LoadError>`. The format is sniffed by magic bytes, not by extension.
- `pub enum LoadError { TooBig, NotAPicture, Broken(String) }`. `Display` for `TooBig` is the exact copy from Global Constraints, `NotAPicture` is `That file isn't a picture Safyre Image can open.`, and `Broken` is `This picture couldn't be read.`
- `pub fn save::png(img: &Image) -> Vec<u8>` and `pub fn save::jpeg(img: &Image, quality: u8) -> Vec<u8>`. JPEG flattens onto white. Quality is 90 by default.
- `pub fn save::write_atomic(path: &Path, bytes: &[u8]) -> io::Result<()>` writes a temp file in the same dir, fsyncs it, then renames it.

- [ ] **Step 1: Write the failing tests:**
  - `decodes_each_format_to_rgba`: right sizes; the indexed and gray PNGs expand to RGBA.
  - `gif_takes_first_frame`
  - `sniffs_not_extension`: a PNG named `.jpg` still opens.
  - `refuses_too_big_before_allocating`: huge-header.png gives `TooBig`.
  - `text_file_is_not_a_picture`
  - `png_round_trip_keeps_alpha`
  - `jpeg_flattens_on_white`: a transparent pixel comes out as roughly 255,255,255.
  - `write_atomic_replaces_whole`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test io::`.
- [ ] **Step 3: Implement it.** Check header dimensions against the limits before decoding pixels.
- [ ] **Step 4: Run the tests.** Run `cargo test io::`. Expected: PASS.
- [ ] **Step 5: Commit** with message `io: open PNG/JPEG/WebP/GIF, save PNG/JPEG`.

### Task 4: View (zoom, pan, fit in the oval)

**Files:** create `src/view.rs`.

**Interfaces:**
```rust
pub struct View { pub zoom: f32, pub pan: (f32, f32) } // picture px → screen: screen = pic*zoom + pan
impl View {
  pub fn fit(pic: (u32,u32), win: (f32,f32)) -> View;   // largest zoom placing the picture inside the open middle of the window oval (FRAME), centred
  pub fn to_pic(&self, s: (f32,f32)) -> (f32,f32);
  pub fn to_screen(&self, p: (f32,f32)) -> (f32,f32);
  pub fn zoom_at(&mut self, factor: f32, anchor: (f32,f32)); // keeps the picture point under anchor fixed; zoom clamped to [0.02, 64]
  pub fn pan_by(&mut self, d: (f32,f32), pic: (u32,u32), win: (f32,f32)); // clamp: at least 48 screen px of the picture stays on screen; otherwise free
}
```
- **"Open middle":** the largest axis-aligned rectangle with the picture's aspect ratio that fits inside the ellipse with radii `FRAME*w/2, FRAME*h/2`, shrunk by the bead band (`BAND = 56` logical px on the left and right, 40 at the top). Fit centres the picture in that rectangle.

- [ ] **Step 1: Write the failing tests:**
  - `fit_corners_inside_oval`: all four picture corners on screen lie inside the ellipse (for square, wide and tall pictures).
  - `round_trip_screen_pic`
  - `zoom_at_keeps_anchor`
  - `zoom_clamped`
  - `pan_lets_any_edge_reach_centre`: for each picture corner there's a pan that puts it at the window centre (owner: covered parts must be reachable).
  - `pan_keeps_48px_visible`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test view::`.
- [ ] **Step 3: Implement it.** The fit rect is closed-form: for aspect `a`, half-size `(s·a, s)` with `(s·a/rx)² + (s/ry)² = 1`, then minus the band.
- [ ] **Step 4: Run the tests.** Run `cargo test view::`. Expected: PASS.
- [ ] **Step 5: Commit** with message `view: fit in oval, zoom, pan past edges`.

### Task 5: Magic wand

**Files:** create `src/doc/mask.rs` and `src/tools/{mod,wand}.rs`, plus test pictures built in code (no binary fixtures needed).

**Interfaces:**
```rust
pub struct Mask { pub w: u32, pub h: u32, pub a: Vec<u8> }   // coverage 0..=255, picture-sized
impl Mask { pub fn new(w,h)->Mask; pub fn union(&mut self,o:&Mask); pub fn bounds(&self)->Option<Rect>; pub fn invert(&mut self); pub fn count(&self)->usize /* a>=128 */ }
pub struct WandOpts { pub tolerance: u8 /* 0..=100, default 32 */, pub smooth: bool /* default true */ }
pub fn wand(img: &Image, x: u32, y: u32, o: WandOpts) -> Mask;
pub fn remove_background(img: &Image, o: WandOpts) -> Mask;  // click-free: union of wand from border seeds whose region is "background-like"
```
- **Colour distance:** Euclidean distance in Oklab, scaled so tolerance 32 is about ΔE_ok 0.08. Alpha must also be within tolerance. The builder confirms the scale against the tests.
- **Pattern rule:** at the seed, look at a 32×32 window. If ≥90 % of its pixels fall into two colour clusters that alternate on a regular grid (square size 4–64 px, found by autocorrelation along x and y), then the region's "matching colour" is either cluster, and the fill is flood-connected across both. Otherwise use single-colour flood with tolerance against the seed colour **and** against the neighbour it came from (so gentle shading flows).
- **Connected:** 4-connected flood fill (scanline stack) from the seed only.
- **Smooth:** after the fill, the mask edge gets 1 px anti-aliasing. Edge pixels get partial coverage from their colour distance between the background colour and the nearest inside colour, then a 1 px box blur only on boundary pixels.
- **remove_background:** seeds are every border pixel every 8 px. A seed's region counts if it touches the border on ≥ 2 sides or covers ≥ 15 % of the picture. The result is the union of those regions.

- [ ] **Step 1: Write the failing tests** (pictures drawn in code):
  - `wand_solid_takes_connected_only`: a white bg with a black ring that has a white centre. Clicking the bg takes the bg; the white centre stays unselected.
  - `wand_jpeg_speckle_stops_at_outline`: bg noise 245–255, subject a solid 80-grey disk with 255 highlights inside. The bg is selected; the disk and highlights aren't.
  - `wand_gentle_gradient_flows`: a vertical gradient from 200 to 255 over 200 px is all taken in one click at tolerance 32.
  - `wand_checker_takes_both_colours`: an 8 px #ccc/#fff checker with a red square subject. All checker is taken, no red.
  - `wand_checker_offset_and_blurred`: a checker of 10 px squares starting at offset (3,7), with 1 px blurred edges. All of it is taken.
  - `wand_stripes_two_colour`: 6 px blue/white stripes are taken in one click.
  - `wand_tolerance_zero_exact`
  - `smooth_edge_has_partial_coverage`: some edge pixels are strictly between 0 and 255.
  - `remove_background_border_seeded`: the same as clicking the bg for the checker and the solid cases. A picture that's all subject (no uniform border) gives an empty mask.
  - `wand_4000px_under_one_second`: a 4000×4000 solid bg with a centre square takes under 1 s in release. Mark it `#[ignore]` and run it in Step 4 with `--release --ignored`.
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test tools::wand`.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests.** Run `cargo test tools::wand && cargo test --release tools::wand -- --ignored`. Expected: PASS.
- [ ] **Step 5: Commit** with message `wand: connected fill, checkerboard and stripes, smooth edges`.

### Task 6: Selection operations and lasso

**Files:** create `src/tools/lasso.rs` and `src/doc/select.rs`.

**Interfaces:**
- `pub fn lasso(points: &[(f32,f32)], w: u32, h: u32) -> Mask`: even-odd polygon, 4× vertical supersampling for anti-aliasing.
- In `Doc` (`select.rs`):
  - `pub fn delete_selection(&mut self) -> Option<Rect>`: clears covered pixels of the current layer by alpha × (1 − coverage), and returns the changed rect in picture coordinates.
  - `pub fn copy_selection(&self) -> Option<Image>`: the current layer's covered pixels with alpha scaled, cropped to the mask bounds.
  - `pub fn cut_to_layer(&mut self) -> Option<usize>`: copy, delete, then add the copy as a layer named `"<name> cut"` at the bounds' position.
  - `pub fn copy_to_layer(&mut self) -> Option<usize>`

- [ ] **Step 1: Write the failing tests:**
  - `lasso_square_covers_inside`
  - `lasso_edges_antialiased`
  - `lasso_self_intersecting_even_odd`
  - `delete_selection_partial_coverage`: 50 % coverage halves alpha.
  - `cut_to_layer_keeps_look`: `flatten` is unchanged and the new layer sits at the bounds.
  - `selection_respects_layer_offset`: the mask is in picture coordinates and the layer is offset.
  - `no_selection_is_none`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test lasso select`.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** with message `select: lasso, delete, copy, cut to layer`.

### Task 7: Undo and redo

**Files:** create `src/doc/history.rs`.

**Interfaces:**
```rust
pub enum Step { Pixels { layer: usize, rect: Rect, before: Image, after: Image }, Layers { before: Vec<Layer>, before_current: usize, after: Vec<Layer>, after_current: usize, before_size: (u32,u32), after_size: (u32,u32) } }
pub struct History { /* past, future, bytes */ }
impl History {
  pub fn new(budget: usize) -> History;      // 768 * 1024 * 1024 in app
  pub fn record(&mut self, s: Step);          // clears redo; drops oldest beyond 50 steps AND over budget (keep >=50 when under budget; never keep a step larger than the whole budget)
  pub fn undo(&mut self, doc: &mut Doc) -> bool;
  pub fn redo(&mut self, doc: &mut Doc) -> bool;
}
pub fn Doc::snapshot_rect(&self, layer: usize, r: Rect) -> Image;  // helper for callers before an edit
```
- Callers record a `Pixels` step for painting, erasing, delete, tint and wand deletes. They record a `Layers` step for layer add/remove/reorder/merge/transform/text edits and for picture size changes. Structural steps store only the layers that changed when possible; that's the builder's call.

- [ ] **Step 1: Write the failing tests:**
  - `undo_redo_pixels`
  - `undo_redo_layers`
  - `new_edit_clears_redo`
  - `keeps_at_least_50_when_small`
  - `budget_drops_oldest`
  - `undo_on_empty_is_false`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test history`.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** with message `history: undo and redo within a memory budget`.

### Task 8: Brush and eraser

**Files:** create `src/tools/paint.rs`.

**Interfaces:**
```rust
pub struct BrushOpts { pub size: f32 /* px diameter, 1..=500, default 12 */, pub hardness: f32 /* 0..=1, default 0.8 */, pub opacity: f32 /* 0..=1, default 1 */, pub colour: [u8;4] }
pub enum PaintMode { Brush, Eraser }
pub struct Stroke { /* last point, spacing remainder, touched rect */ }
impl Stroke {
  pub fn begin(layer: &mut Layer, p: (f32,f32), o: &BrushOpts, m: PaintMode, sel: Option<&Mask>) -> Stroke; // p in picture coords
  pub fn to(&mut self, layer: &mut Layer, p: (f32,f32), o: &BrushOpts, m: PaintMode, sel: Option<&Mask>);
  pub fn touched(&self) -> Option<Rect>;    // picture coords
}
```
- A dab is a radial falloff: 1 inside `hardness·r`, smoothstep to 0 at `r`. Spacing is 0.15·size.
- Within one stroke, opacity caps instead of building up: track the per-pixel max dab coverage in a stroke buffer.
- The selection limits the effect when present.
- The eraser lowers alpha by coverage·opacity.
- Text layers are baked to raster on the first paint.

- [ ] **Step 1: Write the failing tests:**
  - `dab_hard_centre_soft_edge`
  - `stroke_spacing_continuous`: no gaps along a 200 px line.
  - `opacity_caps_within_stroke`: crossing over itself doesn't exceed the set opacity.
  - `eraser_reduces_alpha`
  - `selection_limits_paint`
  - `stroke_outside_layer_is_clipped`: a stroke from (−500,−500) to (5000,5000) on a 100×100 layer at offset (20,20) doesn't panic and only changes pixels in bounds.
  - `touched_rect_covers_changes`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test paint`.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** with message `paint: brush and eraser strokes`.

### Task 9: Recolour

**Files:** create `src/tools/colour.rs`.

**Interfaces:**
- `pub fn tint(img: &mut Image, area: Option<(&Mask, i32, i32)>, colour: [u8;3], strength: f32)`.
  - The area is the mask plus the layer offset.
  - Tint keeps each pixel's lightness and moves its hue and chroma toward `colour` by `strength` (0–1) in Oklch. So tinting the eyes from teal to violet keeps the shading.
- `pub fn hsb(img: &mut Image, area: Option<(&Mask, i32, i32)>, hue_deg: f32, sat: f32 /* -1..1 */, bright: f32 /* -1..1 */)`
- Both leave alpha untouched and scale their effect by mask coverage.

- [ ] **Step 1: Write the failing tests:**
  - `tint_full_strength_takes_hue_keeps_lightness`: Oklab L within 0.01.
  - `tint_zero_strength_noop`
  - `tint_respects_mask_coverage`
  - `hue_rotate_180_red_to_cyanish`
  - `saturation_minus_one_is_grey`
  - `alpha_untouched`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test colour`.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** with message `colour: tint and hue/saturation/brightness`.

### Task 10: Transform

**Files:** create `src/tools/transform.rs`.

**Interfaces:**
- `pub fn resize(img: &Image, w: u32, h: u32) -> Image`: bilinear when enlarging, area-average when shrinking.
- `pub fn rotate(img: &Image, deg: f32) -> Image`: the output grows to hold the rotated picture, and new space is transparent. Multiples of 90 are exact (no resampling).
- `pub fn flip_h(img: &mut Image)` and `pub fn flip_v(img: &mut Image)`
- In `Doc`:
  - `pub fn crop(&mut self, r: Rect)`: layers shift by −r.x/−r.y.
  - `pub fn canvas_size(&mut self, w: u32, h: u32, anchor: (f32,f32))`
  - `pub fn resize_picture(&mut self, w: u32, h: u32)`: scales every layer and its offset.
- Layer-level transforms apply to the current layer and keep its centre.

- [ ] **Step 1: Write the failing tests:**
  - `resize_dims_and_mean_colour`
  - `rotate_90_exact`
  - `rotate_45_grows_and_transparent_corners`
  - `flip_twice_identity`
  - `crop_shifts_layers`
  - `canvas_size_anchor_centre`
  - `resize_picture_scales_offsets`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test transform`.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** with message `transform: resize, rotate, flip, crop, canvas size`.

### Task 11: Text layers

**Files:** create `src/tools/text.rs`.

**Interfaces:**
```rust
#[derive(Clone, PartialEq, Debug)] pub struct TextSpec { pub text: String, pub family: String, pub size: f32 /* px */, pub colour: [u8;4], pub bold: bool, pub italic: bool }
pub struct Fonts { /* cosmic_text::FontSystem */ }
impl Fonts {
  pub fn load() -> Fonts;                      // system fonts via fontdb
  pub fn families(&self) -> Vec<String>;       // sorted, deduped
  pub fn render(&mut self, t: &TextSpec) -> Image; // tight bounds + 2 px pad; multi-line on '\n'; unknown family → "Inter" → any sans
}
```
- A text layer is `LayerKind::Text(spec)` with its rendered `image`. Editing re-renders it and keeps the layer's top-left.

- [ ] **Step 1: Write the failing tests:**
  - `renders_nonempty_with_colour`: some pixels equal the colour at full alpha.
  - `bigger_size_bigger_image`
  - `newline_makes_taller`
  - `unknown_family_falls_back`
  - `families_nonempty_sorted`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test text`.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests.** Expected: PASS. The machine has Inter, since Files requires `rsms-inter-fonts`.
- [ ] **Step 5: Commit** with message `text: text layers with any installed font`.

### Task 12: Kept pictures and recent list

**Files:** create `src/io/store.rs`.

**Interfaces:**
```rust
pub struct Store { root: PathBuf }               // $XDG_DATA_HOME/safyre-image
impl Store {
  pub fn new(root: PathBuf) -> Store; pub fn default() -> Store;
  pub fn create(&self, origin: Option<&Path>) -> Id;     // new picture id (timestamp+random hex)
  pub fn save(&self, id: &Id, doc: &Doc, origin: Option<&Path>) -> io::Result<()>; // atomic: write pictures/<id>.tmp/ then rename over pictures/<id>/ (old moved aside then removed)
  pub fn load(&self, id: &Id) -> io::Result<(Doc, Option<PathBuf>)>;
  pub fn recent(&self) -> Vec<Recent>;   // newest first, max 24, skips missing/broken
  pub fn forget(&self, id: &Id);        // removes from recent and deletes the folder
  pub fn thumb(&self, id: &Id) -> Option<Image>;  // 128 px flattened preview saved alongside
}
pub struct Recent { pub id: Id, pub name: String, pub changed: SystemTime }
```
- `manifest.json` holds `{version:1, w, h, current, origin, layers:[{name, x, y, visible, file, text: TextSpec?}]}`.

- [ ] **Step 1: Write the failing tests** (in a tempdir):
  - `save_load_round_trip_layers_and_text`
  - `recent_newest_first_max_24`
  - `forget_removes`
  - `interrupted_save_keeps_previous`: simulate a leftover `<id>.tmp`. `load` returns the last complete save, and the next save cleans up.
  - `broken_manifest_skipped_in_recent`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test store`.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** with message `store: keep pictures' layers, recent list`.

### Task 13: Clipboard and file picker

**Files:** create `src/io/clip.rs` and `src/io/portal.rs`.

**Interfaces:**
- Clipboard:
  - `pub trait Runner { fn output(&self, prog: &str, args: &[&str]) -> io::Result<(bool, Vec<u8>)>; fn input(&self, prog: &str, args: &[&str], data: &[u8]) -> io::Result<bool>; }` with `SystemRunner`.
  - `pub fn clip::paste_image(r: &dyn Runner) -> Result<Image, PasteError>`:
    - Run `wl-paste --list-types`.
    - Pick, in order: `image/png`, then `image/webp`, `image/jpeg`, `image/gif`, any `image/*`, and finally `text/uri-list` with a single `file://` local image (decode that file).
    - Run `wl-paste --type <t>` and decode it with Task 3.
  - `pub enum PasteError { NoPicture, TooBig, Broken }`. `NoPicture` displays `The clipboard has no picture`.
  - `pub fn clip::copy_image(r: &dyn Runner, img: &Image) -> io::Result<()>` runs `wl-copy --type image/png`.
- File picker:
  - `pub fn portal::open_file(title: &str, multiple: bool) -> Option<Vec<PathBuf>>` and `pub fn portal::save_file(title: &str, name: &str, folder: Option<&Path>) -> Option<PathBuf>`.
  - Both call `org.freedesktop.portal.FileChooser` and wait for the `Response` signal. They're blocking, so the app calls them on a thread.
  - The Open filters are "Pictures" plus the 4 MIME types.

- [ ] **Step 1: Write the failing tests** (a fake runner):
  - `paste_prefers_png`
  - `paste_falls_back_to_jpeg`
  - `paste_uri_list_local_file`
  - `paste_remote_uri_refused`: an `https://` entry gives `NoPicture` (no network).
  - `paste_without_image_is_a_note`: text only, or nothing, gives `NoPicture`.
  - `copy_sends_png`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test clip`.
- [ ] **Step 3: Implement it.** The portal is checked live in Task 16.
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** with message `io: clipboard images and the file picker`.

### Task 14: Bead and pill layout

**Files:** create `src/ui/layout.rs`.

**Interfaces:**
```rust
pub enum Tool { Move, Wand, Lasso, Brush, Eraser, Text, Recolour, Transform }
pub const TOOLS: [Tool; 8];
pub fn tool_beads(win: (f32,f32)) -> Vec<(Tool, (f32,f32))>;          // spaced along the left inner arc between 30° above and below the horizontal… evenly by arc length, all inside FRAME oval by ≥ BEAD_R+6
pub fn layer_beads(win: (f32,f32), n: usize) -> Vec<(f32,f32)>;      // right inner arc, top layer highest; if n > fits, a scroll offset param: layer_beads_scrolled(win, n, first) and "more" arrows
pub fn picture_bead(win: (f32,f32)) -> (f32,f32);                     // top middle, inside the oval
pub fn pill_at(anchor: (f32,f32), size: (f32,f32), win: (f32,f32)) -> (f32,f32); // centre for a pill next to a bead, pushed inward until its 4 corners are inside the FRAME oval
```
- `BEAD_R = 15` (larger than Files' 11, since these are tools).
- Beads fade to alpha 0.25 when the pointer is painting or dragging within 60 px of them. That's applied in the scene, not in the layout.

- [ ] **Step 1: Write the failing tests:**
  - `beads_inside_oval_at_sizes`: windows of 400×300, 800×600, 1600×1000, 500×800 and 300×300.
  - `no_bead_in_corners`: every bead is more than 15 % of the width/height away from each corner.
  - `beads_do_not_overlap`
  - `layer_order_top_highest`
  - `many_layers_scroll`: 40 layers stay inside and give arrows.
  - `pill_corners_inside_oval`
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test layout`.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** with message `ui: bead and pill layout inside the drop`.

### Task 15: Canvas rendering

**Files:** create `src/render/canvas.rs` and `src/render/shaders/canvas.frag`. Modify `src/render/mod.rs`.

**Interfaces:**
- `pub struct Canvas`, which holds one GL texture per layer, keyed by layer identity (`u64` ids kept in `Layer` from this task on; add `pub id: u64` to `Layer`).
- `pub fn Canvas::sync(&mut self, gl, doc: &Doc, dirty: &[(u64, Rect)])` uploads only dirty rects with `tex_sub_image_2d`. Layers that are new or resized get a full upload; removed layers are freed.
- `pub fn Canvas::draw(&self, gl, doc: &Doc, view: &View, win, phys, time: f32)` draws:
  - the checkerboard behind the picture area (8 logical px, #ddd/#fff)
  - visible layers in order at their offsets (straight-alpha blending, `SRC_ALPHA, ONE_MINUS_SRC_ALPHA` per layer over the page)
  - the selection mask as marching ants (a mask texture R8; the shader draws a 1 px moving dash on the 50 % contour)
- Sampling is nearest when zoom ≥ 2, linear otherwise.

- [ ] **Step 1: Write the failing test.** `dirty_rects_merge` is a pure helper `merge_dirty(Vec<(u64,Rect)>) -> Vec<(u64,Rect)>`: it unions the rects per layer, and a layer with more than 16 rects becomes one bounding rect.
- [ ] **Step 2: Run it and make sure it fails.** Run `cargo test merge_dirty`.
- [ ] **Step 3: Implement the canvas and the helper.**
- [ ] **Step 4: Check it.**
  - Run the tests. Expected: PASS.
  - Offscreen screenshot of `safyre-image tests/fixtures/rgba.png`: the picture is fitted inside the oval over the checkerboard.
- [ ] **Step 5: Commit** with message `render: canvas, checkerboard, marching ants`.

### Task 16: App wiring — first usable slice

**Files:** modify `src/app.rs` and add `src/ui/scene.rs` building (tools, layers, pills, menus, notes).

**Behaviour (the decisions):**
- **Start:**
  - `safyre-image FILE` opens the file as a new kept picture with origin = FILE.
  - With no args, it shows the start screen: a "New" bead, an "Open…" bead, a "Paste" bead, and recent pictures as beads (thumb inside, name on hover, × on hover to forget).
  - Clicking a recent bead loads that kept picture.
- **Second picture:** New, Open or Paste as new while a picture is open spawns `safyre-image` (with `--kept <id>`, a path, or `--paste`) as a new process, so it becomes a new drop. Add as layer and Paste both add layers to this picture.
- **Tools:** every tool from Tasks 5–11, wired to pointer input in picture coordinates via `View::to_pic`. Each edit records a `History` step and marks dirty rects.
  - The move tool drags the current layer. On empty space (outside all layers) it pans.
  - The transform tool's pill has: rotate 90° left/right, a free-rotate slider, flip H/V, a resize field (W×H, aspect lock), crop (drag a rect, then Apply), and canvas size.
- **Pills:** the chosen tool's pill shows next to its bead (Task 14 `pill_at`) with that tool's settings (spec "Tool pill").
  - The wand pill has tolerance, smooth on/off, `Remove background`, `Delete`, `Cut to layer` and `Copy`.
  - Numbers change by dragging or scrolling on them. Colours open a small swatch pill (12 swatches plus hue/lightness sliders and a hex field).
- **Layers:** click picks, drag up/down reorders, right-click opens the layer menu (exact copy), a "+" bead adds a layer, and a double-click renames.
- **Saving:**
  - Kept-picture autosave is debounced 2 s after the last change, plus on close.
  - Save PNG asks via the portal the first time, with the suggested name from the origin plus `.png`. The default folder is the origin's folder. It never reuses the origin path without asking. Later saves go to the same place with no dialog.
  - Export JPEG always asks.
- **Notes:** short messages (the paste note, load errors, `Saved`) show in a pill at the bottom middle for 3 s.
- **Painting fade:** beads within 60 px of the pointer fade while a stroke or drag is under way.

- [ ] **Step 1: Write the failing tests** (pure helpers the wiring uses, in `app.rs`/`ui/scene.rs`):
  - `shortcut_table`: every shortcut in Global Constraints maps to its action.
  - `save_png_never_overwrites_origin_without_asking`: the save-target logic returns `Ask` when no saved target exists, even if an origin exists.
  - `start_screen_lists_recent`
  - `second_picture_spawns_process`: `New`/`Open`/`Paste as new` with a picture open give `Spawn`, not a replace.
- [ ] **Step 2: Run them and make sure they fail.** Run `cargo test app ui::scene`.
- [ ] **Step 3: Implement the wiring.**
- [ ] **Step 4: Check it.**
  - Run the tests and clippy. Expected: clean.
  - Live check in the offscreen backend, with XDG dirs in scratch:
    - open the checkerboard test picture
    - wand click: the offscreen backend can't send input, so a debug-build-only flag `--demo <script>` (e.g. `wand:12,12;delete` or `wand:40,40;tint:8a2be2,1.0`) runs those actions through the same app code at start
    - screenshot it
  - The background must show as see-through checker with the subject intact.
  - Do the same for tint on a selection.
  - Record the screenshots in the ledger.
- [ ] **Step 5: Commit** with message `app: tools, layers, saving, start screen`.

### Task 17: Packaging (ship gated)

**Files:**
- In `~/safyre-image`: `README.md` (what it does and the shortcuts).
- In `~/safyre-os`:
  - `packages/safyre-image/{safyre-image.spec,fetch-sources.sh}`, modelled on `packages/safyre-files`.
  - Requires: `rsms-inter-fonts`, `wl-clipboard`, `xdg-desktop-portal`.
  - It installs the desktop file. `safyre-desktop` or `meniscus` gets `Recommends: safyre-image`; choose whichever lists the other Safyre apps.

- [ ] **Step 1: Check the desktop file.** Run `desktop-file-validate safyre-image.desktop` on the desktop file. Expected: no errors.
- [ ] **Step 2: Build an RPM locally.**
  - Use `SAFYRE_IMAGE_LOCAL_SRC=~/safyre-image` (local-source mode, like SafNet's pre-GitHub mode), then `rpmbuild` (or `make srpms`, then mock if that's set up).
  - Expected: the package builds.
  - Install it in a scratch root with `rpm -qlp` (listing only).
- [ ] **Step 3: Commit in safyre-os** on branch `safyre-image` with message `packaging: safyre-image 0.1 (local source)`.
- [ ] **Step 4: STOP.** Report to the owner with screenshots and a test list, and ask to create the public GitHub repo, push, and start the COPR build. Don't do any of those without the OK.
