# Safyre Code — drop layout, any AI, minimize — design

_2026-12-13. Status: approved by the owner ("go with A…", then "go ahead").
Amends `2026-12-13-safyre-code-design.md`; where they differ, this wins._

## Why

Owner's first live use: "it doesn't feel like it was designed with the
curved shape of drops in mind." Safyre Code laid out a plain rectangle and
meniscus clipped its corners (start-drop title and search cut off; project
window panes in clipped corners). SafNet avoids this by listening to
meniscus's real outline. The owner also asked not to assume Claude is the AI,
and for a way to minimize the AI panel.

## Approaches

- **A (chosen): one drop, laid out inside the curve, like SafNet.**
- B: split files / AI / terminal into separate wired drops — very Safyre, but
  four windows per project and a bigger rebuild.

## 1. Layout inside the drop

- Use meniscus's outline exactly as SafNet does (`~/safnet/src/shape.rs`,
  `~/safnet/src/outline.rs`: `shape` request on
  `$XDG_RUNTIME_DIR/meniscus-motion.sock`, superellipse `a, b, n`; without
  the socket, lay out for `Outline::inscribed`).
- Project window, top to bottom:
  - a centred **glass bar** (SafNet address-bar style): ● project name
    (host), ▶ Run, ⟳ Preview, and the open files as **tab beads** (name on
    hover/below the selected one; close on middle-click or a small ×);
  - a middle row of **rounded panes**: files | code | AI. Each pane's
    rectangle is the largest one that fits inside the outline (with a
    margin) for its vertical span; side panes are pulled inward where the
    curve narrows;
  - the **terminal** pane at the bottom, narrower, following the bottom curve.
- Panes keep their user sizes (dragging dividers still works) but are
  always clamped inside the outline; nothing is ever drawn in a clipped area.
- **Start drop:** title, search field, project beads and the Open folder… /
  Connect to server… buttons all placed inside the curve; bead rows narrow
  toward the top and bottom.
- Fix: scrollbar slider CSS (GTK warning "min width -2").

## 2. Any AI, not just Claude

- The panel is called **AI** (header shows the chosen tool's name).
- A small menu in the panel header lists AI tools found **where the project
  lives** (this machine, or the server): Claude Code (`claude`), Codex
  (`codex`), Gemini CLI (`gemini`), Aider (`aider`), opencode (`opencode`),
  Ollama (`ollama run <model>`, model picked from `ollama list`), and
  **Other…** (any command typed by the owner).
- Choice remembered per project; default = first tool found in that order.
- No tool found and none set → no AI panel, no toggle, no AI wording (as
  before).
- Server project whose chosen tool isn't on the server: the panel says
  "<tool> isn't on this server". **Install** is offered only for tools with
  an official install command, shown before it runs. Server AI sessions
  still run in tmux (`safyre-ai-<id>`), re-attached after a blip.

## 3. Minimize the AI panel

- A **−** in the AI header shrinks the panel to a small bead on the right
  edge of the drop (inside the curve); the code pane widens.
- The AI keeps running; the bead pulses softly while the AI's terminal is
  producing output (changed in the last ~2 s).
- Click the bead or Super+L → panel back as it was. Super+L from shown still
  hides fully (as before); from minimized it restores.
- Minimized state remembered per project.

## Non-goals

Separate drops per panel; AI provider APIs/keys inside Safyre Code (tools
run as their own terminal programs, with their own logins).
