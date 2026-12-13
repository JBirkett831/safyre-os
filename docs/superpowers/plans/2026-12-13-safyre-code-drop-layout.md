# Safyre Code — drop layout, any AI, minimize — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Safyre Code lay out inside meniscus's real drop outline (start drop + project window), replace the Claude-only panel with an "AI" panel for any terminal AI tool, and let the AI panel minimize to a bead.

**Architecture:** Port SafNet's outline/shape modules; a pure, tested `layout` module turns (outline, surface size, pane sizes, flags) into rectangles for bar, panes, terminal and the minimized bead; the GTK windows place widgets from those rects (custom `gtk::LayoutManager` or `gtk::Fixed` overlay — implementer's choice, recorded). `claude.rs` becomes `ai.rs` with a tool registry.

**Tech Stack:** as Safyre Code (Rust 2024, gtk4 0.11, sourceview5, vte4, webkit6).

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-13-safyre-code-drop-layout-design.md` (amends `2026-12-13-safyre-code-design.md`).

## Global Constraints

- Repo `~/safyre-code`, branch `layout` from main 76aa4f9; merge to main + push at the end.
- Outline protocol exactly as `~/safnet/src/shape.rs` / `outline.rs` (copy with a header comment naming the source); no socket → `Outline::inscribed(w, h)`.
- Nothing visible may lie outside the outline shrunk by a 14 px margin (SafNet `MARGIN`).
- UI word for the panel: **AI**; header shows the tool name. No other place says "Claude" except the tool's own name in the menu.
- AI tools, detection order: `claude` (Claude Code), `codex` (Codex), `gemini` (Gemini CLI), `aider` (Aider), `opencode` (opencode), `ollama` (Ollama: `ollama run <model>`), then Other… (free command). Detect with `command -v` where the project lives.
- Install offers only with the tool's official install command, verified against the tool's own docs at build time (record source URL in a code comment); show the command before running it. Tools with no verified command get no Install button.
- Server AI tmux session name `safyre-ai-<id>` (was `safyre-claude-<id>`).
- `projects.json` stays backward compatible: new fields `#[serde(default)]`; old `claude` pane size key still read (serde alias).
- Minimized bead pulses while the AI terminal changed in the last 2 s.
- Same build limits as before: `CARGO_INCREMENTAL=0 CARGO_BUILD_JOBS=2`, one build at a time, debug only, `cargo clean` at end; don't kill the owner's session or apps.

## Review Focus

1. **Small or near-circular drop** (window resized small, meniscus rounds it toward a circle): panes collapse in a set order (files, then terminal, then AI → bead) rather than overlapping or going negative → Task 1 test `small_drop_collapses_in_order`.
2. **Outline changes while running** (resize, puddle/maximise): layout recomputes on every `shape` message without losing pane sizes → Task 2 manual + Task 1 test `user_sizes_clamped_not_lost`.
3. **Chosen AI tool uninstalled later / Other… command fails at once**: panel shows "<tool> isn't available here" with the menu, no respawn loop → Task 3 test `missing_choice_falls_back_to_menu`, `quick_exit_does_not_loop`.
4. **Old projects.json from 0.1 build** (has `claude` key, no `ai`): loads, keeps sizes, default AI picked → Task 3 test `old_store_loads`.
5. **Many tabs in the bar**: beads pack then scroll like SafNet; the selected file's name always visible → Task 1 test `many_tabs_pack_then_scroll`.

---

### Task 1: Outline + pure layout

**Files:** Create `src/outline.rs`, `src/shape.rs` (ported), `src/layout.rs`. Modify `src/lib.rs`.

**Interfaces — Produces:**
- `shape::connect(on_shape: impl Fn(usize, Outline) + 'static) -> Rc<Link>` and whatever window-number mapping SafNet uses (port it).
- `layout::ProjectInput { w: f64, h: f64, outline: Outline, files_w: f64, ai_w: f64, term_h: f64, files: bool, ai: AiState, term: bool, tabs: usize, selected: Option<usize> }`, `enum AiState { None, Shown, Hidden, Minimized }`.
- `layout::project(&ProjectInput) -> ProjectLayout { bar: Rect, tab_beads: Vec<Circle>, files: Option<Rect>, code: Rect, ai: Option<Rect>, ai_bead: Option<Circle>, term: Option<Rect> }`.
- `layout::start(w, h, outline, beads: usize) -> StartLayout { title: Rect, search: Rect, beads: Vec<Circle>, buttons: Rect, scroll: bool }`.
- [ ] **Step 1: Failing tests:** `everything_inside_outline` (several outlines incl. n=2 circle, n=4, wide oval; every rect corner and bead rim inside outline shrunk by 14), `side_panes_pulled_in_where_curve_narrows`, `terminal_narrower_than_middle_row`, `minimized_ai_gives_code_the_space` (code.w grows by ≥ ai_w − bead), `small_drop_collapses_in_order`, `user_sizes_clamped_not_lost`, `many_tabs_pack_then_scroll`, `start_items_inside_outline`, `no_socket_uses_inscribed`.
- [ ] **Step 2:** FAIL → implement → PASS, clippy clean. **Step 3:** Commit `layout: place everything inside the drop's outline`.

### Task 2: Windows use the layout; glass bar with tab beads; scrollbar fix

**Files:** Modify `src/window.rs`, `src/start.rs`, `src/editor/view.rs` (tabs move from notebook tabs to bar beads; notebook tabs hidden), `src/style.css`.
**Interfaces — Consumes:** Task 1.
- Project window: glass bar (SafNet address-bar look) with ● name (host), ▶, ⟳, tab beads; rounded panes with soft glass edges; divider drags update `Project.panes` and re-run `layout::project`; re-layout on `shape` messages and size changes.
- Start drop: placed from `layout::start`.
- Fix scrollbar slider CSS so GTK no longer warns "min width -2".
- [ ] **Step 1:** Implement; `cargo test` still green (existing 139 + Task 1).
- [ ] **Step 2:** Live check under meniscus (owner's screen should be unlocked now): open start drop and a project; `grim`; Read the PNG; nothing cut by the curve; resize the drop small and large, screenshot again. No GTK "min width -2" warnings in stderr.
- [ ] **Step 3:** Commit `drop layout: glass bar, tab beads, panes inside the curve`.

### Task 3: AI panel for any tool

**Files:** Rename `src/claude.rs` → `src/ai.rs`; modify `src/window.rs`, `src/projects.rs`, `src/keys.rs` (names only).
**Interfaces — Produces:**
- `ai::Tool { id: &'static str, name: &'static str, bin: &'static str, install: Option<&'static str> }`, `ai::TOOLS: [Tool; 6]` (order per Global Constraints).
- `enum AiChoice { Tool(String /*id*/), Ollama { model: String }, Other { command: String } }` (serde); `Project.ai: Option<AiChoice>`, `Panes.ai_min: bool` (`#[serde(default)]`), `Panes.ai` with `#[serde(alias = "claude")]`.
- `ai::check_script() -> String` (one `command -v` per tool + tmux; `ollama list` names); `ai::parse_check(out) -> Found { tools: Vec<&'static str>, tmux: bool, ollama_models: Vec<String> }`; `ai::default_choice(found) -> Option<AiChoice>`; `ai::argv(choice, loc, conn) -> Vec<String>` (server: tmux `safyre-ai-<id>`).
- Header: tool name + menu (found tools, Ollama models submenu, Other… dialog) + − button (Task 4 wires it).
- [ ] **Step 1: Failing tests:** `default_is_first_found_in_order`, `no_tools_no_panel`, `ollama_argv_uses_model`, `other_command_quoted_on_server`, `server_argv_uses_safyre_ai_session`, `missing_choice_falls_back_to_menu`, `quick_exit_does_not_loop` (exit < 2 s after start → no auto re-attach), `old_store_loads`.
- [ ] **Step 2:** FAIL → implement → PASS. Manual: with PATH holding only a stub `codex` script, panel says Codex and runs it; Other… with `bash` works; no tools → no panel.
- [ ] **Step 3:** Commit `AI panel: any terminal AI tool, chosen per project`.

### Task 4: Minimize to a bead

**Files:** Modify `src/window.rs`, `src/ai.rs`, `src/keys.rs`, `src/style.css`.
- − → `AiState::Minimized`; bead at `layout.ai_bead`; click or Super+L restores; Super+L when shown hides (as before), when hidden shows. Pulse: CSS class toggled while VTE `contents-changed` fired in the last 2 s (pure helper `ai::active(last_change: Instant, now) -> bool`). Saved to `Panes.ai_min`.
- [ ] **Step 1: Failing tests:** `super_l_cycle` (Shown→Hidden→Shown; Minimized→Shown), `active_window_two_seconds`.
- [ ] **Step 2:** FAIL → implement → PASS. Live: minimize, run something in the AI terminal → bead pulses; restore → same session, scrollback intact; screenshot and look.
- [ ] **Step 3:** Commit `AI panel minimizes to a bead`.

### Task 5: Wrap-up

- [ ] `cargo test`, `cargo clippy -- -D warnings`; README updated (AI panel wording, tools list); merge `layout` → main (no squash), push; `cargo clean`. Rebuild debug binary at the very end so the owner can run `~/safyre-code/target/debug/safyre-code` (do this after `cargo clean`).
