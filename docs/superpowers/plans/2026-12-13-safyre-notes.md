# Safyre Notes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Safyre Notes — a drop-style notes app: a start drop of note beads, each note its own drop, plain Markdown files in `~/Documents/Notes`, autosave, type-to-search.

**Architecture:** A new Rust app in its own repo `~/safyre-notes`, built from Saf Store's pieces (winit + glutin + glow quad renderer, Scene/hit model, single-instance socket, fontdue text) with cosmic-text for the editor. A pure core (notes folder, titles, pins, search, Markdown line styling) is unit-tested without a GPU; two window kinds (start drop, note drop) share one event loop. Packaged in `~/safyre-os/packages/safyre-notes/` like Saf Store.

**Tech Stack:** Rust 2024, winit 0.30, glutin 0.32, glow 0.16, fontdue 0.9.5, cosmic-text 0.19 (as Safyre Image), serde/serde_json, tempfile (dev). Inter font.

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-13-safyre-notes-design.md`

## Global Constraints

- App name `Safyre Notes`; binary/package `safyre-notes`; app id `safyre-notes`; repo GitHub `JBirkett831/safyre-notes`, public, MIT.
- Notes folder `~/Documents/Notes` (`$XDG_DOCUMENTS_DIR/Notes` if set), created on first save; notes are `*.md` files; pins/order in `~/Documents/Notes/.safyre-notes.json` only. No other files in the folder.
- Title = first line with leading `#`s and spaces stripped; empty note title shows as "New note".
- No Save button or dialog; autosave ~1 s after typing stops and on close; atomic write (temp file in the same folder + rename).
- If the file changed on disk since it was loaded, never overwrite it: save ours as `<name> (copy).md` (de-duplicated) and show one short line in the note drop.
- Delete = move to the freedesktop Trash (`gio trash`), never unlink.
- Formatting shown in place while typing: `# `/`## `/`### ` headings, `- ` list, `- [ ] `/`- [x] ` clickable tick box, `**bold**`. The marks stay in the text.
- Look: Safyre drop look, Inter (`/usr/share/fonts/rsms-inter-fonts/Inter-Regular.ttf`), beads like Saf Store/Files; never explain Markdown or paths to the user.
- Keys: Ctrl+N new note, Ctrl+F search, Escape closes a note drop; typing on the start drop searches. A second launch brings the start drop forward.
- `unsafe_code = "deny"` except in the GL renderer module (as Saf Store).
- Disk is tight: `CARGO_INCREMENTAL=0`, one build at a time, `cargo clean` at the end. Don't reboot/log out the owner.

## Review Focus

1. **Two drops for the same note** (opening a note that's already open): bring the open drop forward, never a second editor on one file → Task 5 test `open_twice_focuses_existing`.
2. **Quit / close mid-typing** (Escape or window close within the debounce): the pending text is written before the drop goes → Task 4 test `close_flushes_pending_save`.
3. **Two notes with the same title** (e.g. two "Shopping"): distinct files, neither overwritten, rename to a taken name de-duplicates → Task 1 test `new_note_same_title_gets_unique_file`.
4. **Odd note files in the folder** (empty file, non-UTF-8 bytes, huge file, hidden files, subfolders): listed or skipped without crashing; non-UTF-8 is shown lossy but never saved over unless edited → Task 1 tests `list_skips_hidden_and_dirs`, `non_utf8_note_is_read_only_until_edited`.
5. **Notes folder missing or not writable**: start drop shows "No notes yet" / a one-line "Can't save notes here" instead of crashing; nothing typed is dropped from memory → Task 1 test `save_into_unwritable_folder_errors`, Task 4 shows the line.

---

### Task 1: Repo scaffold + notes folder store

**Files:**
- Create: `~/safyre-notes/Cargo.toml`, `LICENSE` (MIT), `src/lib.rs`, `src/notes.rs`, `src/title.rs`, `src/main.rs` (prints `safyre-notes: not yet` for now)
- Test: unit tests in `src/notes.rs`, `src/title.rs`

**Interfaces:**
- Produces:
  - `title::title_of(text: &str) -> String` (first line, `#`s/spaces stripped; `""` → `"New note"`)
  - `title::file_stem_for(title: &str) -> String` (replace `/ \ : * ? " < > |` and control chars with space, trim, max 80 chars, `""` → `"New note"`)
  - `notes::Folder { root: PathBuf }`, `Folder::default_root() -> PathBuf` (XDG documents dir via `xdg-user-dir DOCUMENTS` fallback `~/Documents`, + `Notes`)
  - `notes::NoteFile { path: PathBuf, text: String, modified: SystemTime, lossy: bool }`
  - `Folder::list(&self) -> io::Result<Vec<NoteFile>>` (only regular `*.md`, not hidden; newest modified first; missing folder → empty)
  - `Folder::unique_path(&self, stem: &str, except: Option<&Path>) -> PathBuf` (`stem.md`, then `stem 2.md`, `stem 3.md`…)
  - `Folder::save(&self, path: &Path, text: &str, loaded_mtime: Option<SystemTime>) -> Result<Saved, SaveError>`; `enum Saved { Written(PathBuf, SystemTime), Conflict { copy: PathBuf, mtime: SystemTime } }`; creates the folder; atomic temp+rename; on mtime mismatch writes `<stem> (copy).md` via `unique_path`.
  - `Folder::rename(&self, path: &Path, new_title: &str) -> io::Result<PathBuf>`
  - `Folder::trash(&self, path: &Path) -> io::Result<()>` (runs `gio trash <path>`)

- [ ] **Step 1: Write failing tests** (tempfile dirs): `title_strips_hashes` (`"## Plan\nx"` → `"Plan"`), `empty_title_is_new_note`, `file_stem_replaces_slashes` (`"a/b: c"` → `"a b c"` with spaces collapsed), `list_newest_first`, `list_skips_hidden_and_dirs`, `new_note_same_title_gets_unique_file` (`Shopping.md` exists → `Shopping 2.md`), `save_is_atomic_and_creates_folder`, `save_conflict_writes_copy` (change file on disk after load → `Saved::Conflict`, original bytes unchanged, copy has our text), `non_utf8_note_is_read_only_until_edited` (`lossy == true`), `save_into_unwritable_folder_errors` (chmod 0o500 → `Err`), `rename_dedupes`.
- [ ] **Step 2:** `cargo test` → FAIL (missing items).
- [ ] **Step 3:** Implement `title.rs` and `notes.rs` as specified. `trash` is not unit-tested (shells out); test only that a missing `gio` returns `Err`.
- [ ] **Step 4:** `CARGO_INCREMENTAL=0 cargo test` → all PASS; `cargo clippy --all-targets -- -D warnings` clean.
- [ ] **Step 5:** `git init`, commit `notes: folder, titles, atomic save with conflict copies`; create public GitHub repo `JBirkett831/safyre-notes` (`gh repo create JBirkett831/safyre-notes --public --source . --push`).

### Task 2: Pins and search

**Files:**
- Create: `src/pins.rs`, `src/search.rs`

**Interfaces:**
- Consumes: `notes::NoteFile`, `title::title_of`
- Produces:
  - `pins::Pins { pinned: Vec<String> }` (file names, pin order), `Pins::load(root: &Path) -> Pins` (missing/garbled JSON → empty, never an error), `Pins::save(&self, root: &Path) -> io::Result<()>` (atomic, file `.safyre-notes.json`, JSON `{"pinned": [...]}`), `toggle(&mut self, name: &str)`, `rename(&mut self, old: &str, new: &str)`, `forget(&mut self, name: &str)`
  - `pins::order(notes: &mut Vec<NoteFile>, pins: &Pins)` — pinned first (pin order), then newest first
  - `search::matches(notes: &[NoteFile], query: &str) -> Vec<usize>` — case-insensitive over title + text; empty query → all in current order; notes whose title has a word starting with the query rank first, then other title hits, then body hits

- [ ] **Step 1: Failing tests:** `pins_roundtrip`, `garbled_pins_file_is_empty`, `pinned_first_then_newest`, `rename_keeps_pin`, `search_case_insensitive`, `search_title_word_start_ranks_first` (query `"sho"`: "Shopping" before a note whose body says "shop"), `empty_query_returns_all`.
- [ ] **Step 2:** `cargo test` → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `cargo test` PASS, clippy clean.
- [ ] **Step 5:** Commit `pins and search`.

### Task 3: Markdown line styling (pure)

**Files:**
- Create: `src/markup.rs`

**Interfaces:**
- Produces:
  - `enum LineKind { Plain, Heading(u8 /*1..=3*/), Bullet, Task { done: bool } }`
  - `struct Span { range: Range<usize> /*byte range in the line*/, style: Style }`, `enum Style { Mark /*the # / - / [ ] / ** chars, drawn faint*/, Bold, Heading(u8), Checkbox { done: bool } }`
  - `markup::line(line: &str) -> (LineKind, Vec<Span>)`
  - `markup::toggle_task(line: &str) -> Option<String>` (`- [ ] x` ↔ `- [x] x`; `- [X]` counts as done)
  - `markup::continue_line(line: &str) -> Option<String>` (Enter at end of a bullet/task line → next line prefix `"- "` / `"- [ ] "`; on an empty bullet/task line → `Some("")` meaning "end the list")

- [ ] **Step 1: Failing tests:** `heading_levels` (`"# A"`→H1, `"### A"`→H3, `"#### A"`→Plain, `"#A"`→Plain), `bullet`, `task_open_and_done`, `bold_spans` (`"a **b** c"` → Mark 2..4, Bold 4..5, Mark 5..7), `unclosed_bold_is_plain`, `toggle_task_roundtrip`, `continue_bullet`, `empty_bullet_ends_list`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS, clippy clean.
- [ ] **Step 5:** Commit `markup: live styling for headings, lists, tick boxes, bold`.

### Task 4: Note drop (editor window)

**Files:**
- Create: `src/render/` (copy `gpu.rs`, `mod.rs` quad renderer from `~/saf-store/src/render/`, keep its header noting the origin), `src/scene.rs` (from Saf Store), `src/text.rs` (fontdue, Inter first), `src/editor.rs` (cosmic-text `Editor` wrapper), `src/note_drop.rs`
- Modify: `src/lib.rs`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces:
  - `editor::NoteEditor::new(text: &str, width: f32) -> NoteEditor`; methods `key(&mut self, ev: &KeyEvent, mods: ModifiersState) -> bool /*changed*/`, `click(&mut self, x: f32, y: f32) -> Click` (`enum Click { Caret, ToggledTask }`), `text(&self) -> String`, `draw(&mut self, scale: f32) -> Raster` (RGBA, styled via `markup::line` per line: headings larger, marks faint, bold, tick box drawn as a small circle filled when done)
  - `note_drop::NoteDrop { path: Option<PathBuf>, editor, loaded_mtime, dirty_since: Option<Instant>, notice: Option<String> }`; `NoteDrop::tick(&mut self, now: Instant, folder: &Folder) -> Option<Saved>` (saves when `dirty_since` ≥ 1 s old); `NoteDrop::flush(&mut self, folder: &Folder) -> Option<Saved>` (saves now if dirty)
  - A new note has `path: None`; its first save picks `folder.unique_path(file_stem_for(title_of(text)))`. An empty never-typed new note is not saved.

- [ ] **Step 1: Failing tests** (no GPU; editor driven through `key`/`text`): `typing_marks_dirty_and_tick_saves_after_1s`, `close_flushes_pending_save`, `empty_new_note_is_not_saved`, `first_save_names_file_from_title`, `conflict_sets_notice` (notice text `"Saved as a copy — this note was changed elsewhere."`), `unwritable_folder_sets_notice_and_keeps_text` (notice `"Can't save notes here."`), `enter_continues_list`, `click_tick_box_toggles_and_saves`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement; window from winit with `with_name("safyre-notes", "safyre-notes")`, title = note title, size 520×640 logical; Escape → flush then close; window close → flush. Follow `~/safyre-image/src/tools/text.rs` for cosmic-text 0.19 usage.
- [ ] **Step 4:** Tests PASS, clippy clean. Manual: an example `examples/note_drop.rs` (`SAFYRE_NOTES_DIR=<tempdir> cargo run --example note_drop`) opens one note drop under meniscus; type a heading, a list, a tick box, bold; screenshot with `grim` and look at it.
- [ ] **Step 5:** Commit `note drop: editor with live styling and autosave`.

### Task 5: Start drop, single instance, app wiring

**Files:**
- Create: `src/start_drop.rs`, `src/single.rs` (from Saf Store, socket `safyre-notes.sock`/lock `safyre-notes.lock`), `src/app.rs` (one event loop, many windows)
- Modify: `src/main.rs`

**Interfaces:**
- Consumes: Tasks 1–4.
- Produces: `app::run(dir: Option<PathBuf>) -> anyhow::Result<()>` (`SAFYRE_NOTES_DIR` env overrides the folder, for tests and trying it out); `App::open(&mut self, path: Option<PathBuf>, el: &ActiveEventLoop)` focuses an existing drop for that path or creates one.

Start drop: beads (round, Saf Store style) in rows, pinned first (a small pin dot), each with title + first ~8 words under it; "+" bead first; empty state "No notes yet"; type-to-search shows the query in a field at the top and filters live; Escape clears the search; Ctrl+F focuses the search, Ctrl+N opens a new note drop (from either drop); right-click a bead → small menu Pin to top / Unpin, Rename (inline title edit on the bead, Enter commits via `Folder::rename` + `Pins::rename`), Delete (→ `Folder::trash` + `Pins::forget`); scroll wheel scrolls rows. The list refreshes when a note drop saves and when the drop gains focus.

- [ ] **Step 1: Failing tests** (model-level, no GPU): `open_twice_focuses_existing`, `new_note_bead_opens_empty_drop`, `search_filters_beads`, `rename_updates_file_and_pin`, `delete_moves_to_trash_and_forgets_pin` (stub `gio` on PATH in the test), `second_launch_shows_first` (single-instance socket, as Saf Store's test).
- [ ] **Step 2:** FAIL. **Step 3:** Implement; window 640×560 logical, title `Safyre Notes`.
- [ ] **Step 4:** Tests PASS, clippy clean. Manual under meniscus with `SAFYRE_NOTES_DIR=<tempdir>`: create 3 notes, pin one, search, rename, delete; second `safyre-notes` brings the drop forward; `grim` screenshots of the start drop and a note drop, look at them.
- [ ] **Step 5:** Commit `start drop: beads, search, pin/rename/delete, single instance`.

### Task 6: Desktop entry, icon, README

**Files:**
- Create: `data/safyre-notes.desktop` (`Name=Safyre Notes`, `Comment=Write things down`, `Exec=safyre-notes`, `Icon=safyre-notes`, `Categories=Office;Utility;`, `Keywords=notes;text;write;todo;`, `MimeType=` none), `data/safyre-notes.svg` (round glass drop like `~/safyre-os/packages/safyre-app-icons` icons, with a few lines of text in it), `README.md` (short, plain; what it does, where notes live)
- Modify: `~/safyre-os/art/apps/` — add `safyre-notes.svg` in the safyre-app-icons style (check how `art/apps/*.svg` are drawn and match).

- [ ] **Step 1:** `desktop-file-validate data/safyre-notes.desktop` → no errors; render the SVGs to PNG (`rsvg-convert` or resvg) and look at them next to two existing app icons.
- [ ] **Step 2:** Commit both repos (`desktop entry, icon, README` / `art: Safyre Notes icon`), push.

### Task 7: Package and ship (top level)

**Files:**
- Create: `~/safyre-os/packages/safyre-notes/safyre-notes.spec`, `fetch-sources.sh` (copy Saf Store's pattern: pinned commit + sha256, vendored crates; `Requires: rsms-inter-fonts`, `Requires: glib2` (for `gio`), `Provides: safyre-app = 1`, store summary line as the other apps)
- Modify: `packages/meniscus/meniscus.spec` (`Recommends: safyre-notes`, Release bump + changelog), `packages/safyre-app-icons/safyre-app-icons.spec` (Release bump for the new icon), `images/safyre-packages.xml` (add `safyre-notes`), COPR package `safyre-notes` (SCM, make_srpm, like saf-store)

- [ ] **Step 1:** `make lint` clean; local `rpmbuild` via the repo's usual `make srpms` path for safyre-notes succeeds.
- [ ] **Step 2:** Commit + push safyre-os main; `copr-cli add-package-scm` for safyre-notes (same settings as saf-store), build safyre-notes, then safyre-app-icons, then meniscus; all succeed.
- [ ] **Step 3:** `sudo` is the owner's: ask them to `sudo dnf upgrade --refresh`, log out/in, open Safyre Notes from the wheel; add the test list to `~/TODO.md` §1; update memory.
