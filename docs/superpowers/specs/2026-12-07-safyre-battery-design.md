# Safyre Battery: the water drop battery gauge (design)

Date: 2026-12-07
Status: approach approved by the owner (option 1: separate app + meniscus rules);
the short design below was shown to the owner before approval. Claude's own calls
are marked *(Claude's call)*.

## 1. Intent

A battery gauge that is itself a drop on the meniscus desktop: a perfect circle
filled with water. The water's volume is the battery percentage, so the drop
visibly drains as the battery runs down, and the percentage is written in the
centre. Dragging the drop around makes the water slosh like a real liquid. It
fits the drop desktop's water theme: the battery is "how much water is left".

Success: the owner opens it from the wheel, it lands top-left, shows the right
percentage, sloshes convincingly when dragged, and drains over a day's use.

## 2. Goals

1. **Safyre Battery**, a small app (own repo `~/safyre-battery`, MIT, Rust).
2. Its window is drawn as a **perfect circle at every size** (meniscus rule).
3. The **water volume = battery %**: the area of the circle below the water
   surface (at rest) is `percent / 100` of the circle's area. At 0 % it is empty.
4. The **percentage as text** in the centre, always readable over water or air.
5. **Fluid motion**: dragging the drop (or any motion of the drop: falling in,
   being moved) tilts the water surface and sets off waves that settle.
6. Opened **from the wheel** (a normal desktop entry); **no wire** to the wheel or
   anything else, ever.
7. **Opens in the top-left** of the page, every time it is opened (owner chose
   top-left; "every time" rather than "where you left it" is Claude's proposal
   in the approved short design).
8. **Resizable** like any drop (scroll on the ring / Mod+scroll).
9. **Bubbles rise while charging** (Claude's proposal in the approved short
   design; easy to remove).
10. Packaged in the Safyre COPR like Safyre Files, so `dnf upgrade` installs it
    and the wheel lists it.

## 3. Non-goals and anti-goals

- Not a power manager: no settings, no power profiles, no notifications.
- No time-remaining estimate (not asked for).
- Anti-goal: **it must not drain the battery it measures.** When the water is
  at rest it draws nothing and wakes only to re-read the battery; it never
  spins at 60 fps while nothing moves.
- Anti-goal: meniscus must not get app-specific hacks scattered around. The
  three rules live in one place and are keyed by app id, so later gadgets can
  use them.

## 4. Constraints (from the existing system)

- meniscus (Smithay, `~/meniscus`) decides window shape, placement and wires.
  A drop's outline is a superellipse: a square app is a circle while small, but
  above `SPREAD_START` on the size scale drops spread toward a rounded rectangle
  (`model/drop.rs` `exponent`, `roundness`, `inner_half`).
- Every window started from the wheel is wired to it (`shell/signal.rs`
  `link_to_wheel`), and other windows may be wired by ancestry or activation
  (`link_new_window`).
- First placement comes from drop memory (`shell/memory.rs` `recall_drop`) or the
  pointer's page (`model/desk.rs` `add`).
- meniscus keeps one layout size per drop and scales the app's buffer when the
  drop is resized (no reconfigure): the app draws at one size and is scaled.
- A Wayland client cannot know where its window is or how it moves; only
  meniscus knows the drop's motion.
- The battery is `/sys/class/power_supply/macsmc-battery` (`type` = Battery,
  `capacity` 0–100, `status` Charging/Discharging/Full/Not charging).
- Safyre Files is the model for the app's stack: winit + glutin + glow +
  fontdue, packaged via `packages/safyre-files` in `~/safyre-os`.

## 5. Approaches considered

1. **Separate app + meniscus rules + motion channel** (chosen by the owner).
   Normal app behaviour (Super+Q closes it, Super+M puts it away, a crash can't
   take the desktop down); the rules can serve future gadgets. Cost: a small
   channel from meniscus to the app; water reacts one frame after the drop moves.
2. Built into meniscus, water drawn by a compositor shader. Smoothest motion,
   but puts a toy inside the process that must never crash, and it wouldn't be
   a normal app. Rejected.

## 6. Design

### 6.1 meniscus: gadget rules

One table in the model, like `is_terminal`: `gadget(app_id) -> Option<Gadget>`,
with one entry, `safyre-battery`. A gadget window:

- **is always a perfect circle**: its drop keeps exponent 2 and roundness 1 at
  every size (the app's window is square, so the circle shows all of it);
- **is never wired**: none of `link_new_window`'s steps link it, and the wheel
  launch it came from is consumed so no other window gets that wire. A manual
  Shift+Mod+drag wire to it is refused too *(Claude's call: "not have any
  wires")*;
- **opens in the top-left** of the page under the pointer, a margin in from the
  corner *(margin: builder's call, match the page's existing edge spacing)*.
  Drop memory still supplies its **size** (a resize is remembered), but never
  its position *(Claude's call)*. Mod+Shift+T also reopens it top-left. If
  another drop already sits there, the gauge takes the nearest free spot to
  the corner, as all new drops do; nothing is pushed aside or covered
  *(Claude's call, consistent with the owner's earlier "no overlap when
  opening" feedback)*. It plays the normal arrival animation (fall), not the
  wheel launch animation (no wire to run along);
- **moves on a plain drag** (owner's choice): a left press anywhere on a
  gadget drop, the app or its ring, moves it like Mod+drag does; it never
  starts a wire. The app gets no pointer input from that press *(the gauge has
  nothing to click; Claude's call)*. Mod+drag and scroll-to-resize work as on
  any drop;
- **is single**: when a second window with the same gadget app id appears,
  meniscus closes the new one and brings back the existing drop (focus; if it
  was put away as a bead, return it) *(Claude's call)*.

### 6.2 meniscus: motion channel

meniscus serves a Unix socket at `$XDG_RUNTIME_DIR/meniscus-motion.sock`. A
client connects; meniscus finds its windows by the peer's process id
(`SO_PEERCRED`, the same kernel-checked pid meniscus already uses). For each of
that client's windows, meniscus sends a line whenever the drop's on-screen
centre or size changed since the last frame:

```
<window number> <time ms> <centre x> <centre y> <diameter>
```

in logical pixels of the page, at most once per drawn frame. Any motion counts
(dragging, falling in, being pushed aside), because it is read from where the
drop is drawn. The app derives velocity and acceleration itself. Only gadget
windows are served *(Claude's call: no reason to expose other apps' positions)*.
The window number is per connection (0, 1, … in the order the client's
windows appeared); a Wayland client can't see meniscus's own window ids.
Safyre Battery has one window and ignores it.

### 6.3 Safyre Battery: the app

- One square window (default size: builder's call, a small droplet-sized gauge).
  meniscus lays apps out near page size and scales them down to the drop
  (`model/view.rs` `layout_size`), so the app must keep its own drawing size
  small and square whatever size it is configured to, or it would render a
  page-sized square while sloshing,
  app id `safyre-battery`, transparent outside nothing (meniscus clips to the
  circle).
- **Battery**: find the first `/sys/class/power_supply/*` with `type` Battery;
  read `capacity` and `status` every 10 s. No battery: show "—" over an empty
  drop.
- **Water**: a 1-D height field across the circle (about 64 columns) with a
  damped wave equation. The drop's horizontal acceleration (from the motion
  channel) tilts the surface the opposite way; vertical acceleration changes
  the effective gravity (a sudden lift squashes, a drop splashes). Volume is
  conserved: the rest level is solved so the circle segment below it has area
  `percent × circle area`, and the height field is kept at that mean. When the
  percentage changes, the rest level glides to the new value over about 2 s.
- **Drawing**: **clear, glassy water** (owner's choice): colourless, like the
  rest of meniscus's black/white/grey glass, made visible by its surface line,
  highlights and refraction rather than a tint. A fragment shader draws air,
  water and bubbles; text drawn with fontdue in the centre, coloured to stay readable
  where water is behind it (exact treatment: builder's call).
- **Charging**: a few small bubbles rise from the bottom while `status` is
  Charging.
- **Power**: animate at display rate only while the water moves or bubbles rise;
  once the surface settles below a threshold, stop drawing until the next
  motion line or battery read. Bubbles while charging are allowed to animate
  continuously (charging means wall power) *(Claude's call)*.
- Without the motion channel (another compositor, socket missing) it still
  works: water at rest, no sloshing.

### 6.4 Install

- Desktop entry "Battery" (Safyre Battery), so the wheel lists it.
- New package `packages/safyre-battery` in `~/safyre-os`, built the same way as
  safyre-files; meniscus bumped with the gadget rules and motion channel.

## 7. Left to the builder

Default window size, page margin for top-left placement, exact glass look of
the water (within "clear, colourless"), text colour treatment,
wave constants, column count, how quickly the surface is considered settled.
