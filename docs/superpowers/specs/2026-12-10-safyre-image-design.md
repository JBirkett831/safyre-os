# Safyre Image — design

_2026-12-10. Owner-requested; layout and wand behaviour chosen by the owner in
brainstorming. Mockup: scratchpad `editor-mockups/layout.html`, option B._

## Why
The owner uses Pixlr Express for quick hands-on edits of pictures found
online and wants the same abilities as a native Safyre OS app. Last real
use: recolouring a character's eyes by cutting them onto their own layer and
changing the tint. What they value: pasting images straight from the web,
one-click background removal, layers, drawing/erasing, recolouring, text,
resize/rotate/flip, saving PNG.

## Goals
An app called **Safyre Image** that can:
- **Get pictures in (owner: "files can be uploaded too, not just copy
  pasted"):** open image files through the Files picker (Open = new
  picture; **Add as layer** = the file becomes a new layer in the open
  picture), "Open with" from Safyre Files, and paste from the clipboard
  (SafNet "Copy image", screenshots, other apps). PNG / JPEG / WebP / GIF
  (first frame). Pasting into an open picture makes a new layer; with
  nothing open it makes a new picture. Dragging images in comes later
  (Claude's call from review: needs new work in Files and SafNet).
- **Magic wand (owner's rule):** one click removes the *whole* background
  the user clicked, when it is
  - a mostly solid colour (tolerating JPEG speckle and gentle shading), or
  - a repeating pattern, especially the fake grey-and-white checkerboard
    many "transparent" web PNGs have drawn in (both square colours are
    treated as one background), and any simple two-colour repeating
    pattern (stripes, dots). Busy textures (wood, photo backdrops) are not
    promised; lasso/eraser handle those. (Claude's proposal; the owner
    didn't object.)
  Only what is **connected** to the clicked spot is taken (owner chose):
  same-coloured areas inside the subject (e.g. the whites of the eyes)
  stay; an enclosed gap (inside an arm) is removed with its own click.
  Shift+click adds to the selection. Cut edges are smoothed (anti-aliased,
  slightly feathered) so the subject isn't jagged. Tolerance is adjustable.
  The wand makes a *selection*; Delete removes it, "Cut to layer" moves it
  to a new layer, "Copy" copies it. A "Remove background" button in the
  wand's pill does click-free removal by sampling the picture's border.
- **Layers:** add, delete, hide/show, rename, reorder (drag), copy, paste,
  duplicate, merge down, cut selection to new layer.
- **Tools:** move (layer), magic wand, lasso selection (freehand, for parts
  the wand can't find), brush, eraser, text, recolour/tint, transform.
  - Brush and eraser: size, hardness, opacity; colour picker for the brush.
  - Recolour/tint: on the current layer or selection: tint toward a chosen
    colour with a strength, plus hue / saturation / brightness sliders.
  - Text: any installed font, size, colour; text stays editable as a text
    layer until merged.
  - Transform: resize, rotate (free + 90° steps), flip horizontal/vertical,
    for a layer or the whole picture; crop and canvas size for the picture.
- **Zoom and move the view (owner: anything covered must be reachable):**
  zoom with Ctrl+scroll and keys (+ / − / 0 = fit / 1 = 100 %); move the
  picture around by two-finger scroll, middle-drag, or Space+drag (and by
  dragging with the move tool on empty canvas). The view can be pushed
  well past the picture's edges so any part hidden under a bead or by the
  oval's curve can be brought to the open middle. "Fit" fits the picture
  inside the oval's open middle, not the drop's square. Beads fade to
  faint while the pointer paints or drags near them. Pinch-to-zoom comes
  later (needs meniscus gesture support).
- **Undo/redo** (Ctrl+Z / Ctrl+Shift+Z), at least 50 steps.
- **Save:** PNG with transparency (the main format); JPEG export for photos
  (no transparency, flattened on white). Save PNG asks where the first time
  (Files picker) and never silently overwrites the file the picture came
  from; later saves go to the same place.
- **Layers kept automatically (owner chose):** every picture's layers are
  kept by the app in its data folder; the owner never handles project
  files. Opening Safyre Image with nothing loaded shows recent pictures as
  beads to pick up where they left off (remove one with ×). Saved
  continuously (after each change, debounced) so a crash loses nothing.
- Copy the current layer/selection to the clipboard as an image, so it can be
  pasted into other apps.

## Non-goals
- AI tools (owner doesn't use them), templates, stickers, collages, effects
  galleries, filters beyond the recolour sliders.
- Opening/saving PSD, Pixlr files, animated GIF editing.
- Being GIMP: no curves, masks, blend modes beyond normal (unless added
  later), no colour management.

## Anti-goals
- Copying Pixlr's name, look, icons or artwork.
- Losing work: a crash or close must not lose layers (autosave the project).
- Corner-placed controls (the drop clips the app's corners).
- Any network use. The app never fetches anything; pictures come from the
  clipboard, drags, or files.

## Constraints
- Runs inside a meniscus drop: the app fills an oval/circle and its corners
  are clipped; nothing important in the corners.
- Same stack and look as Safyre Files / Settings: Rust, winit + glutin +
  glow (OpenGL), hand-drawn drop UI, black-and-white chrome (#111 / #555 /
  #f6f6f4), glass beads and pills.
- M2 MacBook Pro, 8 GB RAM, Asahi GPU driver (OpenGL 4.x / GLES). Pictures
  up to at least 4000×4000 with ~10 layers must stay smooth.
- Packaged in safyre-os, built in the owner's COPR; public GitHub repo
  JBirkett831/safyre-image (owner's pattern; create only with owner OK).

## Approaches (owner picked A)
- **A. Built like Files/Settings (picked).** Rust + winit/glow, layers as GPU
  textures, wand/flood-fill on the CPU. Reuses Files' window, drawing,
  image loading and drop look; needs a proper font stack for the text tool
  and an image clipboard path. Most hand-building, but the only one that
  gives option B's look natively and matches the other Safyre apps.
- B. GTK (like SafNet): faster plumbing, but GNOME-looking parts that would
  have to be redrawn to look like option B.
- C. Reskin an existing editor (e.g. Pinta): features on day one, but a large
  foreign codebase built around the column layout the owner passed over.

## The look (owner chose mockup option B)
- The picture fills the drop, on a checkerboard where see-through.
- **Tool beads:** glass beads float around the inside left edge (moving with
  the oval's curve, never in a corner). The chosen tool's bead is dark.
- **Tool pill:** the chosen tool's settings appear in a small glass pill next
  to its bead (wand tolerance + "Remove background"; brush size/hardness/
  opacity/colour; tint colour + strength + H/S/B; font/size/colour; transform
  buttons).
- **Layer beads:** on the inside right edge, one per layer, top layer on
  top. A bead shows a tiny view of its layer; a dark ring marks the current
  layer; hovering shows the name. Click picks; drag up/down reorders;
  right-click: copy, paste, duplicate, merge down, hide, rename, delete;
  a small "+" bead adds a layer.
- The selection shows as marching ants.
- **Picture bead (owner chose):** one bead at the top middle of the drop
  opens a pill with New, Open, Add as layer, Paste as new, Save PNG,
  Export JPEG, Undo, Redo.
- One picture per drop: opening another picture opens a new Safyre Image
  drop (Claude's call; matches the drop desktop).
- Shortcuts for everything common (V move, W wand, L lasso, B brush,
  E eraser, T text, R recolour, Ctrl+C/X/V, Delete, Ctrl+J cut to layer,
  Ctrl+E merge down, Ctrl+S save project, Ctrl+Shift+S save PNG).

## Files and system
- Appears under "Open with" in Safyre Files for images (not the default
  opener; Files' Peek stays the quick viewer — Claude's call from review).
  Files' picker is used for Open/Save dialogs (the portal).
- Kept pictures: one folder per picture under the app's data dir
  (Claude's call: one PNG per layer + a small JSON manifest), so they're
  inspectable and robust.
- Clipboard: images via `wl-paste --type image/png` (falling back to other
  image types) / `wl-copy --type image/png`, the same tool family Files uses
  for text.

## Left to the builder
- Undo history isn't kept across closing (claude's call).
- Exact wand algorithm: flood fill from the click in a perceptual colour
  space with tolerance; checkerboard detection (two alternating colours in
  regular square tiles) treated as one region; edge smoothing method.
- GPU vs CPU split for tint/brush; tile size for big pictures; undo storage
  (per-tile diffs is the expected way to stay within memory).
- Font stack (e.g. fontdb + a shaping/rasterising crate) and the font picker
  pill's design within the bead/pill style.
- Bead/pill sizes and spacing; the placement curve along the oval.
- Build order (a sensible first slice: open/paste, layers, wand, eraser,
  save PNG; then tint, brush, text, transform).
