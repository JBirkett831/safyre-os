# Safyre Code — design

_2026-12-13. Status: approach and design approved by the owner in chat
("it looks right proceed"); this document writes them down._

## Why

Safyre OS ships only Safyre-built apps. VS Code is on the owner's
replace-list (`~/TODO.md` §2b) and is already gone from the ISOs and from
`install.sh`, so a fresh Safyre machine has no code editor at all.

The owner's real use of VS Code: **making websites, working on cloud
servers (VPS), and Discord bots — JS/TS/Python — mostly by asking AI to do
it.** They said outright that VS Code extensions are not needed. So Safyre
Code is not a VS Code clone: it is a good home for *AI + terminal + a
server*, with a solid text editor alongside.

## What the owner approved

- **Start drop:** recent projects as beads (local and server ones), plus
  **Open folder…** and **Connect to server…**.
- **Project window** (one drop per project):

```
╭──────────────────────────────────────────────────────────╮
│ ● my-bot  (vps-1)                       ▶ Run   ⟳ Preview │
├──────────┬──────────────────────────────┬────────────────┤
│ files    │  bot.py   index.js ×         │  Claude        │
│  src/    │  1  import discord           │  > add a /ping │
│  bot.py  │  2  ...                      │    command     │
│  .env    │                              │  ✎ edited      │
│          │                              │    bot.py      │
├──────────┴──────────────────────────────┴────────────────┤
│ terminal  $ python bot.py                                 │
╰──────────────────────────────────────────────────────────╯
```

- **Editing:** tabs; highlighting for HTML/CSS/JS/TS/Python/JSON/Markdown/
  shell; find/replace across the project; Ctrl+P to jump to a file;
  autosave. Error underlines and autocomplete from the standard language
  servers when they are installed. When Claude changes a file, the editor
  reloads it and the changed lines glow briefly.
- **AI:** Claude Code runs in the right panel, on the owner's existing
  login, working in the open project. On a server project it runs on the
  server.
- **Websites:** ⟳ Preview opens a drop using SafNet's engine, showing
  `index.html` or the running dev server's address, reloading on save.
- **Servers:** Connect to server… lists the hosts in `~/.ssh/config` (and
  can add one). The project opens over SSH; file tree, editing, terminal and
  Claude all work on the server. ▶ Run runs a per-project command set once
  (e.g. `python bot.py`, `systemctl restart mybot`).
- **Delivery:** own GitHub repo, COPR, Saf Store, ISOs and Mac image; VS
  Code removed from the Mac afterwards.

## Goals

- Open a project (local or on a server) and be talking to Claude about it
  in two clicks.
- Seeing what Claude changed is immediate: open files update by themselves
  and the changes glow.
- A Discord bot on a VPS can be edited, restarted and its output watched
  without leaving the drop.
- A website can be previewed and reloads on save.
- Nothing typed is ever lost.

## Non-goals (could come later)

VS Code extensions or any plugin system; a debugger; a Git UI (Git is done
in the terminal or by Claude); Windows/macOS builds; other AI providers;
multi-cursor beyond what GtkSourceView gives for free; settings beyond the
few listed here; collaborative editing.

## Anti-goals (failure even if it works)

- **Losing or overwriting text** — the owner's edits or Claude's — in
  either direction, local or remote.
- A server connection that silently shows stale files or saves to the wrong
  place.
- Not looking like a Safyre app (drop look, beads, Inter, Safyre colours).
- Asking the owner for things they never think about (file encodings,
  language-server paths, SSH options) in normal use.
- Storing passwords or keys itself. SSH keys / agent / `~/.ssh/config`
  stay the only source.

## Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **A (chosen)** | **GTK4 in Rust, like SafNet**: GtkSourceView 5 for the editor, VTE for terminals, WebKit (`webkit6`) for preview | Proven editing/terminal parts from Fedora, live preview for free, styled the way SafNet already is. GTK shows underneath if you look closely. |
| B | From scratch on the Notes/Image renderer (winit + glow) | Every pixel Safyre, but terminal, highlighting, find/replace, multi-cursor all hand-built: weeks more and shakier. |
| C | Fork Zed (Rust editor with SSH + AI) | Most features fastest, but huge, hard to restyle into drops, painful to keep updated, not really Safyre-built. |
| (dropped) | Code-OSS / VSCodium restyled | Only worth it for VS Code extensions, which the owner doesn't need. |

Owner picked **A**.

## Design

### Stack and repo

- Repo `~/safyre-code`, public GitHub `JBirkett831/safyre-code`, MIT,
  binary `safyre-code`, app id `org.safyre.Code` (match the existing apps'
  id pattern if it differs).
- Rust 2024, `gtk4` 0.11 (same as SafNet), `sourceview5`, `vte4`,
  `webkit6`; `unsafe_code = "deny"` as SafNet. The builder picks crate
  versions that agree with gtk4 0.11 (if no released `sourceview5`/`vte4`
  match, use the matching git tags of gtk-rs / world.pages — builder's
  call, recorded in the plan).
- Fedora packages it needs: `gtksourceview5`, `vte291-gtk4`,
  `webkitgtk6.0` (Safyre's own WebKit build), `openssh-clients`, `git`.
- Styling the SafNet way (GTK CSS + its drawn drop chrome, Inter, Safyre
  colours) and a Safyre GtkSourceView style scheme. Reuse SafNet's code
  where it fits rather than copying blindly.

### Projects

- A project is a folder: local path, or `host:/path` on a server.
- Recent projects are kept in `~/.local/share/safyre-code/projects.json`:
  name (folder name), location, last opened, Run command, open tabs.
- Start drop: beads newest first (server ones marked with the host name),
  type to filter; right-click a bead → Remove from list (never deletes
  files). Opening a project that is already open brings its drop forward.
- Starting Safyre Code again brings the start drop forward (one instance,
  like Notes).

### Editor

- Tabs; GtkSourceView 5 language detection for the listed languages (and
  anything else GtkSourceView knows).
- **Autosave:** ~1 s after typing stops, on switching tab, on focus loss,
  on close. Ctrl+S also saves. Writes are atomic (temp file + rename;
  remote: same over SSH).
- **Files changed outside** (Claude, the terminal, git):
  - tab has no unsaved edits → reload in place, keep scroll/cursor, changed
    lines glow briefly (diff old vs new text);
  - tab has unsaved edits (only possible in the ~1 s before autosave) →
    don't overwrite either side: a bar says *Changed outside — Keep mine /
    Use the new version*; "Keep mine" saves over, "Use the new version"
    reloads. Neither is chosen automatically.
  - deleted outside → tab shows "Deleted" and keeps its text until closed
    or saved (saving recreates the file).
- Find in file (Ctrl+F), replace (Ctrl+H), find in project (Ctrl+Shift+F,
  results list, replace-all with a count shown first). Ctrl+P fuzzy file
  jump. Search uses `git grep`/`git ls-files` in Git repos, else
  `grep`/`find`; always skips `.git`, `node_modules`, `__pycache__`,
  `.venv`, `dist`, `build`.
- **Language servers (optional):** if a known server is on the machine (or
  the server, for remote projects), start it for that project:
  `typescript-language-server` (JS/TS), `pylsp` or `pyright` (Python),
  `vscode-{html,css,json}-language-server`. Use: error/warning underlines,
  hover message, autocomplete through GtkSourceView's completion. If none is
  installed, nothing is shown — no nagging. Go-to-definition is a nice-to-
  have, builder's call.
- Keys follow Safyre: Super+C/V/X/A/Z as well as Ctrl (as in SafNet 0.10).

### Panels

- Left: file tree (lazy; hides the skip-list folders above by default with a
  "show hidden" toggle; right-click → New file, New folder, Rename, Delete
  → Trash locally / confirm-then-`rm` on a server).
- Bottom: terminal tabs (VTE). Local: login shell in the project folder.
  Server: `ssh -t host 'cd <dir> && exec $SHELL -l'` through the project's
  shared connection.
- Right: **Claude** — a VTE running `claude` in the project folder (local)
  or `ssh -t host 'cd <dir> && claude'` (server). It is the real Claude Code
  with the owner's login; no API key handling in Safyre Code.
  - **No Claude on this machine → no Claude panel at all** _(owner, 12-13)_:
    if `claude` isn't on PATH locally, the panel, its toggle and anything
    mentioning AI are hidden; Safyre Code is then a plain editor. Safyre
    does not ship or install Claude itself (it isn't a Safyre app).
  - If Claude is on this machine but not on a server: the panel offers
    **Install Claude on this server** (runs Anthropic's official install
    command in the panel, then `claude` so the owner logs in there once).
    _My call._
  - On a server, `claude` runs inside a tmux session (as Run does, below)
    so a connection blip doesn't kill it mid-edit; the panel re-attaches.
    _My call, follows the owner's Run answer._
- Super+B / Super+J / Super+L show/hide files / terminal / Claude. Panel
  sizes remembered per project.
- **Keys inside terminals and the Claude panel** _(my call)_: Ctrl+anything
  goes to the terminal (bash, Claude Code's own keys, Ctrl+L clear, Ctrl+C
  stop). App shortcuts always also work with Super (Super+P, Super+F,
  Super+Shift+F, Super+B/J/L…), which is the Safyre habit already. In the
  editor both Ctrl and Super work.

### Servers

- Host list = `Host` entries in `~/.ssh/config` (skip wildcard patterns).
  **Add server…** asks name, address, user (and optional key file), shows
  the block it will add, and appends it to `~/.ssh/config`.
- One OpenSSH ControlMaster connection per server (socket under
  `$XDG_RUNTIME_DIR/safyre-code/`). The **first** connection runs in a
  small terminal drop so the owner can accept a host key or type a
  passphrase/password the normal SSH way; everything else reuses it.
  No passwords are stored.
- **The owner logs in to their VPS as root** _(owner, 12-13)_: no sudo
  path. Writes still keep the file's existing mode and owner (copy them
  onto the temp file before `mv`); a file the login can't write shows as
  read-only rather than failing on save.
- Files over that connection with plain shell tools (`ls`/`find`, `cat`,
  write to temp + `mv`, `rm`), no extra software needed on the server
  beyond a POSIX shell (tmux only for Run/Claude, below). _My call: no sshfs/gvfs (not installed, and
  gvfs-fuse watching is unreliable)._
- Remote change detection: poll every ~2 s for files newer than the last
  check (skip-list folders excluded); local projects use GIO file monitors.
- Lost connection: drop shows *Reconnecting…*, edits stay in the editor and
  are saved when the connection returns; nothing is shown as saved until it
  really is.
- **Recovery copy** _(my call, from the "nothing typed is lost" anti-goal)_:
  any server edit not yet saved is also written locally to
  `~/.local/share/safyre-code/recovery/<host>/<path>`, removed once the
  server save succeeds. Closing the drop with unsaved server edits says so
  and offers *Keep trying* / *Close anyway (kept for next time)*. On
  reopening the project, recovered edits come back as unsaved tabs; if the
  server file changed meanwhile, the normal *Keep mine / Use the new
  version* bar applies. Local projects use the same store for the brief
  pre-autosave window (crash safety).

### ▶ Run and ⟳ Preview

- **▶ Run:** first press asks for the command (suggests one from the
  project: `npm run dev`/`npm start` from `package.json`, `python bot.py`/
  `main.py`, `node index.js`). Runs in a terminal tab named "Run".
  Pressing again while running = restart; right-click → Stop / Change
  command.
  - **Server projects: keeps running** _(owner, 12-13)_ after the drop
    closes or the connection drops. Run starts the command in a tmux
    session on the server (one per project, e.g. `safyre-run-<project>`);
    the Run tab attaches to it. Reopening the project shows it still
    running with its output. Stop kills the session; restart re-runs the
    command in it. If tmux is missing, the first Run offers to install it
    (`dnf`/`apt` as appropriate) — the one exception to "no extra software
    on the server".
  - Local projects: Run stops when the drop closes. _My call._
- **⟳ Preview:** opens a separate drop with a WebKit view (SafNet's engine,
  without SafNet's browser chrome):
  - if the Run output printed a `http://localhost:<port>` /
    `127.0.0.1:<port>` address, show that (server projects: forward the
    port with `ssh -L` over the shared connection);
  - else `index.html` in the project root (server projects: start
    `python3 -m http.server` on a free port on the server, forwarded);
  - reloads ~300 ms after any save in the project.
  - Links to other sites open in SafNet.

### Look

- Same drop look as the other apps (meniscus draws the outer drop); panels
  are soft rounded areas inside it; tabs and the start screen use beads;
  Inter for UI, a monospace code font (JetBrains Mono / Fedora's default
  monospace — builder's call, it must already be in Fedora).
- Light and dark follow the system like the other apps.
- Icon: a round glass drop with `</>` in safyre-app-icons style.

### Delivery

- `~/safyre-os/packages/safyre-code/` like the other apps (pinned commit +
  vendored crates; bump BOTH spec and `fetch-sources.sh` commit+sha256),
  `Provides: safyre-app = 1`, Summary "Safyre Code: <one line>", COPR
  project `safyre`.
- meniscus `Recommends` + wheel entry; safyre-app-icons entry; add to
  `images/safyre-packages.xml` (ISOs + Mac image).
- After the owner has tested it: tell the owner how to remove VS Code
  (`sudo dnf remove code` and its repo) — their step, not automatic.

## Constraints

- Disk is tight (~5 GB free on /home): `CARGO_INCREMENTAL=0`,
  `CARGO_BUILD_JOBS=2` (parallel rustc helped trigger an OOM on 12-13),
  clean `target/debug` when done.
- Don't reboot or log out the owner's session.
- Safyre's WebKit is our own build (`packages/webkitgtk`); Preview just
  uses whatever `webkitgtk6.0` is installed.
- No SSH test server exists here: remote features are tested against
  `localhost` (sshd) or a VM; the owner tests a real VPS.

## Left to the builder

Crate versions and module layout; exact polling/debounce timings; how the
glow diff is computed; LSP client details; which of the optional LSP
servers Fedora packages (Recommends only those that exist); test approach
(unit tests for project store, SSH command building, change detection and
the conflict rules; headless/offscreen checks like SafNet's).
