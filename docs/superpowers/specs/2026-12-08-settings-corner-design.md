# Settings corner bead: design (short)

2026-12-08. Owner request: "a half circle menu in the bottom right corner that
expands into the settings app; in the centre of the settings app, instead of
'Settings', show the current time."

## Intent
A permanent way into Settings that lives in the drop desktop itself, mirroring
the app wheel in the opposite corner, and a Settings home screen that doubles
as a clock.

## What the owner decided
- The corner holds **one larger plain glass bead** (no clock or status in it).
- Parked (put-away, unwired) beads line up **to its left** along the bottom
  edge instead of in the corner.
- Clicking the bead makes it **swell into the Settings drop**.
- **Approach A:** meniscus owns and always draws the bead; Settings runs only
  while in use.
- Settings home shows the **current time** where it says "Settings" today.

## Approaches
- **A. meniscus owns the corner bead (picked).** Always drawn; click launches
  `safyre-settings` (or restores/focuses it) with the bead→drop swell.
  Settings costs nothing while closed; the bead survives a Settings crash.
- **B. Settings always running, put away as the corner bead.** Slightly
  faster open, but ~80 MB resident and Super+Q would make the bead vanish
  unless meniscus relaunches it.
- (Dropped) a layer-shell widget drawn by Settings: wouldn't match drops/beads.

## Behaviour
- Bead: same frosted-glass look as other beads, ~1.6× their radius, in the
  bottom-right corner of the first monitor's page (like the wheel). (C)
- Click on the bead, or **Super+,** (C):
  - Settings not running → launch it; its drop plays the bring-back swell
    starting from the corner bead.
  - Settings put away → bring it back (swell from the corner bead).
  - Settings on screen → focus it / bring it forward.
- Settings' drop is never wired to the wheel or anything else when opened
  from the corner, and never becomes a separate parked bead: putting it away
  or closing it shrinks it into the corner bead. (C)
- Parked beads: the first one sits left of the corner bead with the usual
  spacing, the rest continue left (existing test
  `an_unwired_bead_goes_to_the_bottom_right_corner` changes accordingly).
- Settings home: big title = current time, 12-hour like "3:42 PM" (C: the
  system is en_US and Settings has no 12/24 option), redrawn when the minute
  changes. "Type to search" stays underneath.

## Non-goals
- No quick toggles or status in the bead.
- No clock anywhere else on the desktop.

## Left to the builder
Exact bead radius/margins, the swell duration (reuse bring-back timing), how
meniscus recognises the Settings window (app_id `safyre-settings`).

(C) = Claude's call, open to correction.
