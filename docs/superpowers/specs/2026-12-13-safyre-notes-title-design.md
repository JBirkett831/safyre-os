# Safyre Notes: a title separate from the note's text

Approved by the owner 2026-12-13 ("that sounds right go ahead").

## Why
The note's first line was doing two jobs: the note's name and the start
of the note. The owner wants a heading for the note, like the top of a
paper page, and the text underneath free to start however they like.

## Approaches
- **Title = file name, edited in a field at the top of the drop (chosen).**
  Notes stay plain `.md` any app can read; same as Obsidian.
- Title stored inside the file (front matter): puts Safyre-only lines in
  every note other apps would show. Rejected.
- Title in the pins/sidecar file: a renamed or copied file loses its
  title. Rejected.

## Design
- A note's title is its file name without `.md`.
- The top of the note drop is an editable title field. Click it to type;
  Enter or Tab (or clicking the text) moves into the note. Leaving the
  field renames the file (safe characters, never replaces another note,
  pins follow). An empty title on leaving goes back to the old one.
- A new note opens with the caret in an empty title field. If nothing is
  typed there, the note is named "New note" ("New note 2"…) on first save.
- The text is all the person's own: a first `#` line is just a heading.
- The start drop beads, search and Rename use the title (file name).
  Rename only renames the file; it no longer rewrites the text.
- Existing notes: title = their file name; their text is unchanged.
- Replaces the earlier "file name follows the first line" behaviour
  (safyre-notes 39a09d8, never shipped).

## Non-goals
No change to autosave, conflict copies, styling or the Trash.
