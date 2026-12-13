# Safyre Notes — design

_2026-12-13. Status: approved by the owner ("that sounds perfect go ahead")._

## Why

Safyre OS ships only Safyre-built apps; Obsidian is on the owner's
replace-list (`~/TODO.md` §2b). Safyre Notes is Safyre's own notes app, in
the drop style, so the ISOs and the Mac image have one. The owner has no
existing notes (Obsidian Flatpak installed, no vaults): nothing to import.

## What the owner approved

- **Start drop:** a soft drop showing notes as small round drops (beads),
  newest first; each shows its first line as the title and a few words
  under it. A "+" drop starts a new note.
- **Writing:** clicking a note opens it as its own drop. Just type; no Save
  button — it saves as you go. Light formatting shows while typing:
  `#` heading, `-` list, `[ ]` tick box you can click, `**bold**`.
- **Finding:** type anywhere on the start drop to search all notes (like
  Settings).
- **Tidying:** right-click a note bead → Pin to top, Rename, Delete.
  Delete moves the file to the Trash.
- **Storage:** plain Markdown files in `~/Documents/Notes`, visible in
  Files, openable by other apps.
- **Delivery:** on the wheel, listed in Saf Store, in the next ISO and Mac
  image.

## Goals

- Writing a note is: open, click "+", type. Nothing else.
- Nothing typed is ever lost (crash, power off, closing the drop).
- Search finds any word in any note as you type.

## Non-goals (could come later)

Links between notes, tags, folders, pictures in notes, sync between
devices, export, multiple note folders.

## Anti-goals (failure even if it works)

- A note's text lost or overwritten (including when the file is changed by
  another app while open).
- Files in a private format, or the folder filled with app clutter.
- Explaining Markdown or file paths to the user; a Save button or dialog.
- Not looking like a Safyre app (drop look, beads, Inter).

## Constraints

- Own repo `~/safyre-notes` (GitHub JBirkett831/safyre-notes, public like
  the other Safyre apps), packaged in `~/safyre-os/packages/safyre-notes/`
  (pinned commit + vendored crates, as the others), `Provides: safyre-app`
  so Saf Store lists it; icon in safyre-app-icons style; meniscus
  `Recommends` + wheel entry like the other apps; added to
  `images/safyre-packages.xml` (shared ISO/Mac list).
- Same stack as Safyre Image / Files / Saf Store: Rust, winit 0.30 + glow,
  fontdue/cosmic-text; Inter (`rsms-inter-fonts`).
- Disk is tight (~5 GB free): `CARGO_INCREMENTAL=0`, one build at a time.
- Don't reboot or log out the owner's session.

## Approaches

- **A. Plain Markdown files, live-styled editor (chosen).** Notes are `.md`
  files; the editor styles the Markdown marks in place. Open format, works
  with Files and any editor; the owner approved it.
- **B. A notes database (SQLite).** Easier search and pinning, but notes
  locked inside the app — fails the "ordinary files" goal.
- **C. Full rendered Markdown with an edit/preview toggle.** More
  formatting, but two modes to explain and more to build; the owner wanted
  "just type".

## Decided details (Claude's calls, correctable)

- Title = first line (leading `#` stripped); file name follows the title
  on rename and on first save of a new note (safe characters, de-duplicated).
- Pins and order are stored in one small hidden file in the notes folder
  (`.safyre-notes.json`), so the `.md` files stay clean.
- Autosave: shortly after typing stops and on close; atomic write (temp file
  + rename). If the file changed on disk since it was opened, keep both
  (save ours as a copy, say so in one short line) rather than overwrite.
- Search: in-memory over all notes (case-insensitive, word starts first).
- Ctrl+N new note, Ctrl+F search, Escape closes a note drop; single
  instance (a second launch brings the start drop forward), as Settings.

## Left to the plan

Window/drop mechanics reused from the sibling apps, how many words show
under a bead, exact debounce timing, how the start drop scrolls when there
are many notes, the icon artwork.
