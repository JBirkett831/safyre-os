# Safyre Code Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Safyre Code — a drop-style code editor for websites, VPS work and Discord bots: projects local or over SSH, GtkSourceView editor with autosave, VTE terminals, a Claude Code panel, ▶ Run (tmux on servers) and a live WebKit ⟳ Preview.

**Architecture:** A new Rust GTK4 app in its own repo `~/safyre-code`, styled like SafNet. A pure, unit-tested core (project store, locations, SSH command building and quoting, file access trait with local + SSH implementations, change detection, conflict and recovery rules, search/fuzzy, run/preview detection, LSP framing) sits under a thin GTK layer (start drop, project window, editor tabs, panels, preview drop). All server file access goes through one OpenSSH ControlMaster connection per host using plain POSIX shell commands.

**Tech Stack:** Rust 2024; `gtk4` 0.11 (`v4_14`), `sourceview5` 0.11, `vte4` 0.10, `webkit6` 0.6 (`v2_52`); `serde`/`serde_json`, `anyhow`, `similar` (line diff for the glow); `tempfile` (dev). Fedora: `gtksourceview5`, `vte291-gtk4`, `webkitgtk6.0`, `openssh-clients`, `git`.

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-13-safyre-code-design.md`

## Global Constraints

- Name `Safyre Code`; binary/package `safyre-code`; app id `org.safyre.Code` (SafNet is `org.safyre.SafNet`); repo GitHub `JBirkett831/safyre-code`, public, MIT. `unsafe_code = "deny"`.
- If `vte4` 0.10 or `sourceview5` 0.11 resolve to a different `gtk4` than 0.11, pick ONE gtk4 version all three agree on (`cargo tree -d` shows no duplicate `gtk4`/`glib`) and record it in the README — Task 1 decides, later tasks follow.
- Data: `~/.local/share/safyre-code/projects.json` (recent projects) and `~/.local/share/safyre-code/recovery/<host or "local">/<absolute path>` (unsaved text). ControlMaster sockets in `$XDG_RUNTIME_DIR/safyre-code/`.
- Skip-list everywhere (tree, search, Ctrl+P, change polling): `.git`, `node_modules`, `__pycache__`, `.venv`, `dist`, `build`.
- Autosave ~1 s after typing stops, on tab switch, on focus loss, on close; Ctrl+S / Super+S saves. Writes are atomic (temp in the same folder + rename) and keep the file's existing mode (and owner, on servers).
- Never overwrite either side of a conflict automatically: bar *Changed outside — Keep mine / Use the new version*.
- Keys: in editor both Ctrl and Super; inside terminals and the Claude panel, Ctrl goes to the terminal and app shortcuts work with Super only. Super+B/J/L toggle files/terminal/Claude; Super+P file jump; Super+F / Super+H find/replace; Super+Shift+F project search.
- No `claude` on PATH locally → no Claude panel, no toggle, no AI wording anywhere. Safyre never installs Claude locally.
- Server Run and server Claude run in tmux sessions `safyre-run-<id>` / `safyre-claude-<id>` (`<id>` = first 8 hex of a hash of `host:path`); they survive the drop closing.
- Owner logs in to servers as root: no sudo path; unwritable files show read-only.
- No passwords or keys stored by Safyre Code; first connection to a host runs interactively in a terminal drop.
- Look: Safyre drop look (meniscus draws the outer drop; no title bar, as SafNet `window.rs`), beads, Inter UI font, Safyre colours, light/dark follow the system. Code font: Fedora's default monospace via fontconfig `monospace`.
- Disk/memory are tight: `CARGO_INCREMENTAL=0 CARGO_BUILD_JOBS=2`, one build at a time, `cargo clean` at the end. Don't reboot/log out the owner.

## Review Focus

1. **File names with spaces, quotes, `$`, backticks or a leading `-` on a server** — every SSH command quotes them correctly; nothing runs that wasn't meant to → Task 3 test `quote_survives_hostile_names` (round-trip through `sh -c` locally) and `remote_write_hostile_name` (gated integration).
2. **Opening a binary or huge file** (image, `.so`, 50 MB log): not loaded into the editor; tab shows "Can't show this file here" (binary = NUL in first 8 KiB; huge = > 5 MB) → Task 2 test `classify_binary_and_huge`.
3. **Non-UTF-8 text** (Latin-1 config file): shown lossy and read-only until edited; never silently re-encoded on autosave without a change → Task 2 test `non_utf8_is_read_only_until_edited`, Task 7 honours the flag.
4. **Connection drops mid-save / SSH prompts later** (host key changed, agent gone): save reports failure, text stays unsaved + in recovery, drop shows *Reconnecting…*; a changed host key reopens the interactive first-connect drop instead of looping → Task 3 test `classify_ssh_failure`, Task 5 test `failed_save_keeps_recovery`.
5. **Project folder deleted or moved while open / recent project gone**: start-drop bead shows "Not found" and only offers Remove from list; an open window shows the files gone without crashing → Task 4 test `missing_project_marked`, Task 6 handles the tree root vanishing.

---

### Task 1: Scaffold, app shell, look

**Files:**
- Create: `~/safyre-code/Cargo.toml`, `LICENSE`, `README.md`, `src/main.rs`, `src/lib.rs`, `src/app.rs`, `src/style.css`, `src/style.rs`, `data/org.safyre.Code.desktop`, `data/safyre-code.svg` (placeholder until Task 13), `data/safyre-code.xml` (GtkSourceView style scheme "safyre" light+dark variants)

**Interfaces:**
- Produces: `app::run()`; `style::install(display: &gdk::Display)` (loads CSS + registers the scheme search path); `app::APP_ID = "org.safyre.Code"`. Single instance via `gtk::Application` (second launch → `activate` brings the start drop forward).

- [ ] **Step 1:** `cargo new`, deps per Tech Stack; `cargo tree -d | grep -E "gtk4|glib "` → empty. Resolve per Global Constraints if not.
- [ ] **Step 2:** `app::run()` opens an empty start window (meniscus-drawn drop as SafNet: copy SafNet's window decoration setup and CSS approach, Inter, colours; keep a header comment naming the source file).
- [ ] **Step 3:** `cargo build`; run `safyre-code` under meniscus, `grim` a screenshot, look at it next to SafNet; second `safyre-code` focuses the first.
- [ ] **Step 4:** Commit `scaffold: app shell, Safyre look, single instance`; create the public GitHub repo and push.

### Task 2: Locations and local file access

**Files:**
- Create: `src/location.rs`, `src/fs/mod.rs`, `src/fs/local.rs`, `src/fs/classify.rs`

**Interfaces:**
- Produces:
  - `enum Location { Local(PathBuf), Remote { host: String, path: String } }` with `display_name(&self) -> String` (folder name), `host(&self) -> Option<&str>`, `id(&self) -> String` (8 hex, stable), serde.
  - `trait ProjectFs { fn list(&self, dir: &str) -> Result<Vec<Entry>>; fn read(&self, path: &str) -> Result<Loaded>; fn write(&self, path: &str, bytes: &[u8]) -> Result<Stamp>; fn create_dir(&self, path: &str) -> Result<()>; fn rename(&self, from: &str, to: &str) -> Result<()>; fn remove(&self, path: &str) -> Result<()>; fn changed_since(&self, root: &str, since: Stamp) -> Result<(Vec<String>, Stamp)>; fn stamp(&self, path: &str) -> Result<Option<Stamp>>; }` — paths are absolute strings within the project.
  - `Entry { name: String, is_dir: bool }`; `Stamp` = mtime ns + size (Ord, serde); `Loaded { text: String, kind: Kind, stamp: Stamp }`; `enum Kind { Text, Lossy, Binary, Huge }`; `const SKIP: [&str; 6]`.
  - `LocalFs` impl: `remove` = `gio trash`; `write` atomic, keeps mode; `changed_since` walks with SKIP (used only as fallback; Task 8 uses GIO monitors locally).
- [ ] **Step 1: Failing tests** (`tempfile`): `list_sorts_dirs_first`, `write_is_atomic_and_keeps_mode` (0o600 stays 0o600), `classify_binary_and_huge`, `non_utf8_is_read_only_until_edited` (Kind::Lossy), `changed_since_skips_skiplist`, `location_id_is_stable`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS, clippy clean. **Step 5:** Commit `fs: locations and local file access`.

### Task 3: SSH connection and remote file access

**Files:**
- Create: `src/ssh/config.rs`, `src/ssh/conn.rs`, `src/ssh/quote.rs`, `src/fs/remote.rs`

**Interfaces:**
- Consumes: Task 2 `ProjectFs`, `Location`.
- Produces:
  - `config::hosts(text: &str) -> Vec<String>` (Host entries, no `*`/`?`/`!` patterns, follows nothing); `config::block(name, address, user, key: Option<&str>) -> String`; `config::append(path: &Path, block: &str) -> Result<()>`.
  - `quote::sh(s: &str) -> String` (single-quote POSIX quoting).
  - `Conn::new(host: &str) -> Conn`; `Conn::master_args(&self) -> Vec<String>` (`-o ControlMaster=auto -o ControlPath=$XDG_RUNTIME_DIR/safyre-code/%C -o ControlPersist=10m`); `Conn::is_up(&self) -> bool` (`ssh -O check`); `Conn::run(&self, script: &str, stdin: Option<&[u8]>) -> Result<Output, SshError>` (BatchMode=yes, never prompts); `Conn::interactive_argv(&self, remote_cmd: Option<&str>) -> Vec<String>` (for VTE, `-t`); `Conn::forward(&self, local: u16, remote: u16) -> Result<()>` (`-O forward -L`).
  - `enum SshError { NeedsLogin, HostKeyChanged, Down, Remote(String) }`; `classify(stderr: &str, code: i32) -> SshError`.
  - `RemoteFs::new(conn: Conn) -> RemoteFs` implementing `ProjectFs`: `write` = `cat > tmp` then `chmod --reference`/`chown --reference` then `mv`; read-only if not writable (`test -w`); `remove` = `rm -rf` (UI confirms first); `changed_since` = `find <root> \( -name .git -o … \) -prune -o -newermt @<secs> -print` + new stamp from remote `date +%s.%N`; `read` uses `head -c` probe for binary/huge before `cat`.
- [ ] **Step 1: Failing tests:** `hosts_skips_patterns`, `block_format` (exact text `Host <name>\n  HostName <address>\n  User <user>\n[  IdentityFile <key>\n]`), `quote_survives_hostile_names` (names `a b`, `it's`, `$(x)`, `` `x` ``, `-rf`, newline → `sh -c "printf %s <quoted>"` echoes them back), `classify_ssh_failure` (stderr samples: `Permission denied (publickey)` → NeedsLogin, `REMOTE HOST IDENTIFICATION HAS CHANGED` → HostKeyChanged, `Connection timed out`/`Broken pipe`/code 255 → Down), `remote_script_shapes` (golden strings for read/write/list/changed_since).
- [ ] **Step 2:** Gated integration tests (run only when `SAFYRE_CODE_SSH_TEST=<host>` is set; skip otherwise): `remote_roundtrip` (list/read/write/rename/remove in a temp dir), `remote_write_hostile_name`, `remote_write_keeps_mode`, `remote_changed_since`. Run them against `localhost` if `sshd` can be started (ask the owner before enabling sshd; else mark them run-later).
- [ ] **Step 3:** FAIL → implement → PASS, clippy clean. **Step 4:** Commit `ssh: shared connection and remote file access`.

### Task 4: Project store and recovery store

**Files:**
- Create: `src/projects.rs`, `src/recovery.rs`, `src/conflict.rs`

**Interfaces:**
- Consumes: `Location`, `Stamp`.
- Produces:
  - `Project { location: Location, last_opened: u64, run_command: Option<String>, open_tabs: Vec<String>, panes: Panes }`, `Panes { files: i32, terminal: i32, claude: i32, shown: [bool; 3] }`; `Store::load(path) -> Store`, `Store::touch(&mut self, loc) -> &mut Project`, `recent(&self) -> Vec<&Project>` (newest first), `remove(&mut self, loc)`, `save(&self) -> Result<()>` (atomic); a corrupt file → empty store, old file kept as `projects.json.bad`.
  - `Recovery::new(root: PathBuf)`; `put(&self, loc: &Location, path: &str, text: &str)`, `take(&self, loc, path)`, `list(&self, loc) -> Vec<(String, String)>`.
  - `conflict::decide(dirty: bool, disk: Option<Stamp>, loaded: Stamp) -> Action` with `enum Action { Nothing, Reload, AskKeepOrUse, MarkDeleted }` (disk None → MarkDeleted; same stamp → Nothing; changed & clean → Reload; changed & dirty → AskKeepOrUse).
- [ ] **Step 1: Failing tests:** `recent_newest_first`, `touch_existing_keeps_run_command`, `corrupt_store_is_kept_aside`, `missing_project_marked` (`Store::exists(&Project, &dyn Fn(&Location)->bool)` → false shows "Not found"), `recovery_roundtrip_and_take`, `recovery_paths_are_separate_per_host`, `decide_table` (all four rows).
- [ ] **Step 2:** FAIL → implement → PASS. **Step 3:** Commit `projects, recovery and conflict rules`.

### Task 5: Editor tabs

**Files:**
- Create: `src/editor/mod.rs` (tab model, GTK-free), `src/editor/view.rs` (sourceview5), `src/editor/glow.rs`, `src/keys.rs`

**Interfaces:**
- Consumes: `ProjectFs`, `Recovery`, `conflict::decide`.
- Produces:
  - `TabModel { path, text, loaded: Stamp, kind: Kind, dirty_since: Option<Instant>, state: TabState }`, `enum TabState { Normal, Conflict, Deleted, ReadOnly, CantShow, Unsaved /*save failed*/ }`; `TabModel::edited(&mut self, now)`; `due(&self, now) -> bool` (≥ 1 s); `save(&mut self, fs: &dyn ProjectFs, rec: &Recovery, loc) -> Result<()>` (writes recovery first, removes it on success; on failure state Unsaved and recovery kept); `external(&mut self, disk: Option<Stamp>, fs) -> Action` (uses `conflict::decide`; Reload returns new text).
  - `glow::changed_lines(old: &str, new: &str) -> Vec<Range<usize>>` (via `similar`); view fades a `glow` tag over ~1.5 s.
  - `view::EditorTabs` widget: notebook of `sourceview5::View`s; language by `LanguageManager::guess_language`; scheme "safyre" (dark variant when system dark); search/replace via `SearchContext`; info bar for Conflict (*Changed outside — Keep mine / Use the new version*), Deleted ("Deleted"), ReadOnly ("Read-only here"), CantShow ("Can't show this file here"), Unsaved ("Not saved yet — reconnecting…").
  - `keys::Shortcut` table and `keys::route(in_terminal: bool, key, mods) -> Option<Shortcut>` (in terminals only Super chords map).
- [ ] **Step 1: Failing tests** (model, no GTK): `tick_saves_after_1s`, `failed_save_keeps_recovery`, `clean_tab_reloads_on_external_change`, `dirty_tab_asks_on_external_change`, `deleted_then_saved_recreates`, `lossy_not_saved_unless_edited`, `changed_lines_simple`, `route_ctrl_l_in_terminal_goes_to_terminal`, `route_super_l_toggles_claude_everywhere`.
- [ ] **Step 2:** FAIL → implement → PASS, clippy clean.
- [ ] **Step 3:** Manual (example `examples/editor.rs <file>`): type, wait, file saved; `echo x >> file` from a terminal → reloads with glow; edit and immediately change file outside → bar appears. Screenshot and look.
- [ ] **Step 4:** Commit `editor: tabs, autosave, outside changes, glow`.

### Task 6: Project window and file tree

**Files:**
- Create: `src/window.rs`, `src/tree.rs`

**Interfaces:**
- Consumes: Tasks 2–5.
- Produces: `ProjectWindow::open(app, project: &Project, fs: Rc<dyn ProjectFs>) -> ProjectWindow` (header row: ● name (host), ▶ Run, ⟳ Preview placeholders wired in Task 10; files | tabs | Claude placeholder (Task 9) over terminal placeholder (Task 9), `gtk::Paned`s; sizes/visibility saved to `Project.panes` on change); `ProjectWindow::present()`. Tree: lazy `gtk::ListView` + `TreeListModel` over `ProjectFs::list`, SKIP hidden unless "show hidden" toggle; right-click New file / New folder / Rename / Delete (local → Trash; server → confirm dialog then `remove`); click opens in tabs; tree root vanishing → empty tree with "Folder not found".
- On open: restore `open_tabs`, then offer recovered edits (`Recovery::list`) as Unsaved tabs. On close: flush all tabs; if any server tab can't save → dialog *Keep trying* / *Close anyway (kept for next time)*.
- [ ] **Step 1:** Manual checks (GTK, no unit tests beyond Tasks 2–5): open a local folder, create/rename/delete files from the tree, hide/show panes with Super+B/J/L, close and reopen → sizes and tabs restored. Screenshot and look.
- [ ] **Step 2:** Commit `project window and file tree`.

### Task 7: Start drop and servers

**Files:**
- Create: `src/start.rs`, `src/servers.rs`

**Interfaces:**
- Consumes: `Store`, `config`, `Conn`, `ProjectWindow::open`.
- Produces: start drop with project beads (newest first; server beads show the host; "Not found" beads), type-to-filter, right-click → Remove from list; **Open folder…** (`gtk::FileDialog::select_folder`); **Connect to server…** → host list from `~/.ssh/config` + **Add server…** form (name, address, user, optional key file; shows the block before appending) → pick host → if `!conn.is_up()` open a small VTE drop running `ssh <master_args> <host> true` interactively, continue when it exits 0 → remote folder picker (list via `RemoteFs`, starts at `~`) → open project. Opening an already-open project presents its window. `SshError::HostKeyChanged`/`NeedsLogin` anywhere later reopens this interactive drop.
- [ ] **Step 1: Failing test:** `filter_matches_name_and_host`.
- [ ] **Step 2:** Implement; manual: open local project from the drop; Add server writes the exact block (check `~/.ssh/config` backup made first as `config.safyre-code.bak`); connect to `localhost` if sshd is available. Screenshot and look.
- [ ] **Step 3:** Commit `start drop, recent projects, connect to server`.

### Task 8: Watching for outside changes

**Files:**
- Create: `src/watch.rs`

**Interfaces:**
- Consumes: `ProjectFs::changed_since`, `EditorTabs`, tree.
- Produces: `Watcher::local(root) ` (GIO `FileMonitor` recursive over non-SKIP dirs, debounced 200 ms) and `Watcher::remote(fs, root)` (poll `changed_since` every 2 s on a worker thread, results back via `glib::MainContext` channel); both emit `Vec<String>` changed paths → open tabs call `TabModel::external`, tree refreshes that folder. Remote poll failures switch the window to *Reconnecting…* and retry with backoff (2, 4, 8 … max 30 s).
- [ ] **Step 1: Failing test:** `debounce_merges_bursts` (pure debounce helper).
- [ ] **Step 2:** Implement; manual: `touch`/edit from the terminal → open tab glows within ~1 s locally, ~3 s remotely.
- [ ] **Step 3:** Commit `watch: local monitors, remote polling`.

### Task 9: Terminals and the Claude panel

**Files:**
- Create: `src/term.rs`, `src/claude.rs`

**Interfaces:**
- Consumes: `Conn::interactive_argv`, `keys::route`, `Location::id`.
- Produces: `term::spawn(vte: &vte4::Terminal, argv: Vec<String>, cwd: Option<&Path>)`; bottom terminal tabs (+ button; local = `$SHELL -l` in the folder; server = `ssh -t host 'cd <q> && exec $SHELL -l'`); Safyre terminal colours. `claude::local_available() -> bool` (PATH lookup, checked at window open); `claude::argv(loc: &Location, conn) -> Vec<String>` (local `claude` in folder; server `ssh -t host 'cd <q> && tmux new -A -s safyre-claude-<id> claude'`); `claude::server_check_script()` (`command -v claude; command -v tmux`); install offer runs `curl -fsSL https://claude.ai/install.sh | bash` in the panel then `claude`; tmux missing → offer `dnf -y install tmux || apt-get install -y tmux`. Panel re-attaches when its process exits because of a connection drop (`SshError::Down`).
- [ ] **Step 1: Failing tests:** `server_claude_argv_uses_tmux_and_quotes`, `no_local_claude_hides_panel` (window config builder returns no Claude pane and no toggle when `local_available` is false).
- [ ] **Step 2:** Implement; key routing per Global Constraints (VTE gets Ctrl; Super chords handled by the window). Manual: Claude panel runs, Ctrl+L clears it, Super+L hides it; with `PATH` lacking `claude`, the panel and toggle are gone.
- [ ] **Step 3:** Commit `terminals and Claude panel`.

### Task 10: ▶ Run and ⟳ Preview

**Files:**
- Create: `src/run.rs`, `src/preview.rs`

**Interfaces:**
- Consumes: `Project.run_command`, `Conn`, `term::spawn`, watcher save events.
- Produces:
  - `run::suggest(files: &[String], package_json: Option<&str>) -> Option<String>` (order: `npm run dev`, `npm start`, `python bot.py`, `python main.py`, `node index.js`).
  - `run::server_argv(conn, loc, cmd) -> Vec<String>` (`tmux new -A -s safyre-run-<id> -c <q dir> <q cmd>`); restart = `tmux respawn-pane -k -t safyre-run-<id> <q cmd>`; stop = `tmux kill-session -t …`; reopen = attach if `tmux has-session` succeeds (button shows running). Local Run = VTE tab running `sh -c cmd` in the folder, ends with the window.
  - `preview::find_url(output: &str) -> Option<(String, u16)>` (last `http://localhost:<port>`/`127.0.0.1:<port>`/`0.0.0.0:<port>` in Run output; VTE text read via `text_range`/contents-changed).
  - Preview drop: `webkit6::WebView` (no SafNet chrome); source = dev URL (server: `Conn::forward(free local port, port)`), else `index.html` (local `file://`; server `python3 -m http.server <free port> --bind 127.0.0.1` in tmux `safyre-prev-<id>` + forward); reload 300 ms after the last save; navigation to other hosts → `safnet <url>` and cancel.
- [ ] **Step 1: Failing tests:** `suggest_prefers_package_json_dev`, `suggest_python_bot`, `server_run_argv_shape`, `find_url_last_wins`, `find_url_ignores_other_hosts`.
- [ ] **Step 2:** FAIL → implement → PASS.
- [ ] **Step 3:** Manual: a local static site (save → preview reloads); `python3 -m http.server` as Run → Preview uses its URL; right-click Run → Change command / Stop. Screenshot and look.
- [ ] **Step 4:** Commit `run and preview`.

### Task 11: Project search and file jump

**Files:**
- Create: `src/search.rs`, `src/jump.rs`

**Interfaces:**
- Consumes: `ProjectFs` (local runs commands directly, remote via `Conn::run`), `EditorTabs`.
- Produces: `search::command(is_git: bool, query: &str, regex: bool, case: bool) -> String` (`git grep -n -I --untracked …` / `grep -rnI --exclude-dir=… `); `search::parse(out: &str) -> Vec<Hit>` (`Hit { path, line, text }`); `search::replace_all(...)` shows "Replace N matches in M files?" first, applies via open tabs or `ProjectFs` read/modify/write (goes through normal save rules). `jump::files_command(is_git)`; `jump::rank(query: &str, paths: &[String]) -> Vec<usize>` (subsequence fuzzy, basename hits first). Super+P / Ctrl+P popover; Super+Shift+F results panel in the files pane.
- [ ] **Step 1: Failing tests:** `parse_grep_lines_with_colons_in_text`, `command_quotes_query`, `rank_basename_first`, `rank_subsequence`.
- [ ] **Step 2:** FAIL → implement → PASS. Manual on a local repo. **Step 3:** Commit `project search and file jump`.

### Task 12: Language servers

**Files:**
- Create: `src/lsp/mod.rs`, `src/lsp/rpc.rs`, `src/lsp/servers.rs`

**Interfaces:**
- Consumes: `Conn::run`-style spawn over ssh stdio (`ssh -T host 'cd <q> && <server>'`), `EditorTabs`.
- Produces: `rpc::encode(&Value) -> Vec<u8>` / `rpc::Decoder::push(&mut self, &[u8]) -> Vec<Value>` (Content-Length framing); `servers::for_language(id: &str) -> &[&str]` (js/ts → `typescript-language-server --stdio`; python → `pylsp`, `pyright-langserver --stdio`; html/css/json → `vscode-{html,css,json}-language-server --stdio`); first one found (`command -v`) is started once per project+language. Features: `didOpen/didChange/didSave`, diagnostics → error/warning underline tags + hover tooltip text, completion → `sourceview5::CompletionProvider`. Nothing shown when no server is found.
- [ ] **Step 1: Failing tests:** `framing_roundtrip`, `decoder_handles_split_and_joined_messages`, `diagnostics_to_ranges` (UTF-16 columns → char offsets, incl. emoji).
- [ ] **Step 2:** FAIL → implement → PASS. Manual with `pylsp` if installable (`pip --user` only with owner OK; otherwise note untested). **Step 3:** Commit `language servers: errors, hover, completion`.

### Task 13: Desktop entry, icon, README, final pass

**Files:**
- Modify: `data/org.safyre.Code.desktop` (`Name=Safyre Code`, `Comment=Write code, here or on a server`, `Exec=safyre-code`, `Icon=safyre-code`, `Categories=Development;IDE;TextEditor;`, `Keywords=code;editor;ssh;server;website;`, `StartupWMClass=org.safyre.Code`), `data/safyre-code.svg` (round glass drop with `</>`, safyre-app-icons style), `README.md`
- Modify: `~/safyre-os/art/apps/` add `safyre-code.svg` matching the others.

- [ ] **Step 1:** `desktop-file-validate` clean; render icons next to two existing app icons and look.
- [ ] **Step 2:** `cargo test`, `cargo clippy -- -D warnings`, full manual walk-through of Goals in the spec (local site + preview; Claude edits a file → glow; server project via localhost if available: edit, Run survives closing the drop). Screenshot each, look.
- [ ] **Step 3:** Commit + push both repos.

### Task 14: Package and ship (top level)

**Files:**
- Create: `~/safyre-os/packages/safyre-code/safyre-code.spec`, `fetch-sources.sh` (as safyre-notes: pinned commit + sha256, vendored crates; BuildRequires `pkgconfig(gtksourceview-5)`, `pkgconfig(vte-2.91-gtk4)`, `pkgconfig(webkitgtk-6.0)`; Requires `gtksourceview5`, `vte291-gtk4`, `webkitgtk6.0`, `openssh-clients`, `git`, `rsms-inter-fonts`, `glib2`; Recommends only Fedora-packaged language servers that exist (check `dnf repoquery`); `Provides: safyre-app = 1`; Summary `Safyre Code: write code, here or on a server`; `%check` runs `--lib` tests)
- Modify: `packages/meniscus/meniscus.spec` (`Recommends: safyre-code`, Release bump), `packages/safyre-app-icons/safyre-app-icons.spec` (bump), `images/safyre-packages.xml` (add `safyre-code`); COPR package `safyre-code` (SCM, make_srpm, project `safyre`).

- [ ] **Step 1:** `make lint` clean; local srpm/rpm build succeeds.
- [ ] **Step 2:** Commit + push safyre-os; COPR builds safyre-code, safyre-app-icons, meniscus — all succeed.
- [ ] **Step 3:** Owner steps → `~/TODO.md` §1 (upgrade, log out/in, open from wheel, try a local site, try their VPS, then `sudo dnf remove code` when happy); update memory.
