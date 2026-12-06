# meniscus: the drop desktop (project 1, phase 2) design

Date: 2026-12-06
Status: approved by owner 2026-12-06

## 1. Intent

Phase 1 delivered the Safyre base: packages, branding, the login screen, and a
placeholder session running stock Niri. Phase 2 replaces the placeholder with the
**drop desktop** from the vision (see the base design, §2): a desktop where open
apps are water drops on a near-white page, linked by wires, launched from a
half-ring in the corner. No rectangular windows, no taskbar.

The drop desktop is a new Wayland compositor named **meniscus** (the curved
surface of water). At login the session is still called "Safyre".

## 2. Decisions taken

- **Built from scratch on Smithay** (Rust), not a fork of Niri. The owner chose
  this knowing it takes longer before it is usable every day: the low-level
  parts Niri already has (GPU, input, monitors, protocols) must be written again.
- **The whole Signal layout ships in this phase:** drops, wires, the half-ring,
  beads and the animations. Internal milestones (§7) keep it testable along the way.
- **Own repository:** `JBirkett831/meniscus` (MIT, like safyre-os). safyre-os
  gains one package spec that builds it in the `safyre/safyre` COPR.
- **Stock Niri stays installed** as a fallback session, "Safyre (Niri)", until
  meniscus is accepted on the Mac.

## 3. Goals

1. A Wayland compositor that runs as the Safyre session on the M2 MacBook Pro
   (Fedora Asahi Remix, aarch64) and on Fedora x86_64.
2. Every app window shown inside a drop, usable in place (§4).
3. The Signal layout: wires, half-ring launcher, beads, remembered positions (§5).
4. The motion from the vision: Fall, Travel, and closing to a dried ring (§5.4).
5. Enough of the usual desktop plumbing to use it all day (§6).

## 4. Drops

### 4.1 Shape

- A drop is an **oval or circle**, never a square.
- The app **fills the drop**: its window is clipped to the drop's shape, so its
  rectangular corners are never seen. The owner chose this over keeping the
  whole app visible (2026-12-06): corner content is cut off on ovals, and less
  and less as the drop spreads, until a puddle shows nearly all of it.
- Around the app is a thin ring of **water** (the part you scroll on to resize),
  drawn with lens
  shading: a bright specular highlight, a darker rim, a bright caustic on the far
  side and a soft cast shadow on the page. There is no tilt or perspective.
- Strictly black, white and grey.

### 4.2 Size: one continuous scale

- Size runs continuously from a **tiny droplet** to a **near-full-screen puddle**.
- As a drop gets large, its outline turns gradually from an oval into a
  soft-edged rectangle. At the top of the scale it is the puddle: near full-screen,
  rectangular, soft edges. Spreading and shrinking are just moves along this scale.
- **Resizing:**
  - scroll or two-finger swipe over the **water ring** resizes the drop;
  - Super + scroll resizes from anywhere on the drop;
  - scroll over the **app content** goes to the app, as normal;
  - a drop too small to show usable content resizes from anywhere.
- **Down to the app's minimum size**, the app really resizes and re-lays itself
  out. **Below it**, the drop shows a live, scaled-down picture of the app
  ("mini view"). It keeps updating but is not usable until the drop grows again.

### 4.3 Placement and focus

- Drops sit anywhere on the page. Drag to move.
- Click to focus. The focused drop rises to the top.
- Each monitor is its own page. Drops can be dragged between monitors.

## 5. The Signal layout

### 5.1 Wires

- Thin black wires link related drops.
- **Automatic:** when one app opens another, a wire links them. The link is found
  through the xdg-activation token the opening app hands to the new one.
- **Manual:** drag from one drop's rim to another to draw a wire. A wire can be cut.

### 5.2 Half-ring launcher

- A half-ring in the bottom-left corner, listing apps from installed `.desktop` files.
- Opens with Super+Space or by clicking the corner.

### 5.3 Beads

- A bead is an app **put away** (minimized). It is different from a tiny droplet:
  a droplet stays on the page and shows the app live; a bead shows no content,
  sits on its wire (or in the corner if it has none) and saves power.
- Clicking a bead brings the drop back.

### 5.4 Motion

- **Fall:** launched from the half-ring, the drop lands from above, then squash,
  ripple, swell and lens-focus.
- **Travel:** when one app opens another, a bead runs along the wire and swells
  into the new drop.
- **Close:** the drop shrinks to a bead that dries, leaving a faint ring that fades.

### 5.5 Memory

Drop positions and sizes are remembered per app between sessions.

## 6. Plumbing needed for daily use

- DRM/KMS + GBM rendering with OpenGL ES (works with the Asahi GPU driver),
  udev, libinput, logind sessions.
- Multiple monitors and hotplug.
- Wayland protocols: xdg-shell, xdg-decoration (apps draw no title bars; the
  drop is the frame), xdg-activation, layer-shell (mako notifications), session
  lock, idle notify, screencopy / the screencast portal (screen sharing, needed by
  the calls project), primary selection and data device, fractional scale.
- X11 apps through **xwayland-satellite**.
- The page background is drawn by meniscus itself, so swaybg is no longer needed.

## 7. Milestones (checkpoints inside this phase)

1. **Skeleton:** meniscus runs as a window inside Plasma (Smithay's winit
   backend), so testing never risks the real login. Apps show as plain rectangles.
2. **Drops:** shape, shading, the size scale, resizing, dragging, mini view.
3. **Signal:** wires, half-ring, beads, remembered positions.
4. **Motion:** Fall, Travel, close.
5. **On the hardware:** a real session on the Mac (§6), the `meniscus` COPR
   package, and the Safyre session switched to meniscus with Niri kept as fallback.

## 8. Default keys

| Key | Action |
|---|---|
| Super+Space | Open the half-ring |
| Super+Return | Open a terminal (kitty) |
| Super+arrows | Focus the nearest drop in that direction |
| Super+F | Spread to puddle / back |
| Super+M | Put away as a bead |
| Super+Q | Close |
| Super + scroll | Resize the drop under the pointer |

## 9. Non-goals (this phase)

- The custom login screen (the Safyre-made greetd greeter). It comes next, reusing
  meniscus's drop drawing code.
- The file manager, chat, browser and IDE (later projects).
- Touch screens and tablet input beyond what libinput gives for free.
- A taskbar or bar of any kind.

## 10. Anti-goals

- Anything from the base design's anti-goals: touching Asahi's kernel, boot chain
  or firmware, or overwriting Fedora-owned files.
- Removing the fallback session before meniscus is accepted on the Mac.
- Colour anywhere in meniscus's own drawing.

## 11. Done when

On the Mac: logging in to "Safyre" starts meniscus, apps open as drops via the
half-ring with the Fall animation, wires and beads work, resizing and puddles
work, notifications, screen lock, X11 apps and screen sharing work, and the owner
can use it all day. "Safyre (Niri)" still works as a fallback.

## 12. Risks

- **Time:** writing a compositor from scratch is the largest piece of Safyre.
  Milestone 1 keeps testing safe inside Plasma; the Niri session covers daily use
  until milestone 5.
- **Shaders on the Asahi GPU:** the lens shading must run smoothly on its OpenGL ES
  driver. Milestone 2 measures frame time on the Mac early.
- **Apps opening apps:** not every app passes an activation token, so some
  automatic wires will be missing. Manual wires cover the gap.
