# Safyre Notes title field Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A note's title is its file name, edited in a field at the top of the note drop; the text is separate.
**Architecture:** `NoteDrop` gains `title: String` + `editing_title: bool`; leaving the field renames the file via `Folder::retitle` (rename + pins). Start drop, search and Rename read the title from the file name.
**Tech Stack:** Rust, existing safyre-notes crate (~/safyre-notes).
**Spec:** docs/superpowers/specs/2026-12-13-safyre-notes-title-design.md

## Global Constraints
- Title = file stem; empty/unnamed new note → "New note" (`title::NEW_NOTE`), de-duplicated "New note 2".
- File names via `title::file_stem_for` (safe chars, ≤80); never replace another file (`Folder::rename` hard link).
- Note text is never rewritten by a rename.

## Review Focus
- Title typed then drop closed with Escape/Ctrl+W/Ctrl+Q/logout → rename still happens (leave_title in every exit path).
- Rename collides with an existing note → "<title> 2", field shows the real name.
- Rename fails (folder read-only) → title reverts, notice shown, text kept.
- Title typed on a new note with no text → note is still saved (empty file).
- Pasting multi-line text into the title → only the first line is used.

---

### Task 1: title model in NoteDrop + Folder
**Files:** Modify `src/title.rs`, `src/note_drop.rs`, `src/notes.rs`
**Interfaces — Produces:** `title::title_of_path(&Path) -> String`; `NoteDrop { pub title: String, pub editing_title: bool }`; `NoteDrop::type_title(&mut self, &str)`, `title_backspace(&mut self)`, `edit_title(&mut self)`, `leave_title(&mut self, &Folder, Instant) -> bool` (true if the file moved); `NoteDrop::title()` returns `title` or `NEW_NOTE`. `title::title_of` removed; the 39a09d8 follows-title logic removed.
- [ ] Tests (note_drop): `new_note_starts_in_the_title`, `title_names_the_file_and_text_stays_separate` (title "Shopping", text "# Heading\n- milk" → Shopping.md holds the text), `untitled_note_is_new_note`, `title_only_note_is_saved`, `renaming_an_open_note_moves_file_and_pin`, `empty_title_goes_back`, `taken_title_gets_a_number` ("Shopping 2"), `failed_rename_keeps_old_title_and_says_so`, `pasted_lines_use_first_line_only`.
- [ ] Run, see fail; implement; run `cargo test`; commit.

### Task 2: start drop, search, rename
**Files:** Modify `src/home.rs`, `src/home_view.rs`, `src/search.rs`
- [ ] Tests: bead/search use file stem (`search_ranks_file_name_title`), Rename renames only (`rename_keeps_the_text`), snippet starts at line 1.
- [ ] Implement; remove `home::retitle`; `cargo test`; commit.

### Task 3: drop UI + keys
**Files:** Modify `src/note_view.rs`, `src/app.rs`
- Title drawn at top; while editing: caret bar after it, faint "Title" placeholder when empty. Click in band above `text_rect` top → `edit_title`; click in text → `leave_title`.
- Keys while editing: text → `type_title`; Backspace; Enter/Tab/Down/Escape → `leave_title` (stay open); Ctrl+V → first line of paste; Ctrl+W/Q/N/F as before.
- `leave_title` called from `close`, `save_all`, focus lost; home refreshed when the file moved.
- [ ] `cargo clippy --all-targets`, `cargo test`, launch smoke; commit.
