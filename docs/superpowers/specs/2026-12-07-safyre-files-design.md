# Safyre Files: the drop file manager (design)

Date: 2026-12-07
Status: owner asked to proceed without questions (2026-12-07, "do as much as possible without asking me anything"); Claude's calls are marked and open to change

## 1. Intent

The owner wants files to feel **less cluttered and confusing**: to always know
where everything is, instead of searching through folders, and never to lose
track of something after downloading it. Two moments hurt most today:

- a download lands somewhere and then has to be hunted for;
- other apps' "choose a folder" windows (Claude's app granting folder access, Roblox
  Studio) make it hard to find the folders Claude recently created.

Success: the owner never has to ask "where did that go?", and picking a folder
Claude just made takes one click.

This is the **Files** item of the base vision (base design §2): folders are drops
containing drops, files are beads, click to zoom, type-anywhere search, and it
provides the system file chooser.

## 2. Goals

1. A file manager app, **Safyre Files**, that runs in its own drop under meniscus
   (launched from the half-ring like any app; can be made a puddle or full screen).
2. You can always tell where you are: **rings around you** (§4.2).
3. New things are easy to spot: **glow** that fades over three days (§4.4).
4. Moving things with **toggle selection**, never holding a key (§5).
5. An **Applications** drop with every app on the computer, plus installing and
   uninstalling (§6).
6. A **Recent** drop with what was made or changed lately, anywhere in Home,
   including by Claude (§7).
7. The same app is the system **Open / Save / Choose folder picker** for other
   apps (§8).

## 3. Non-goals and anti-goals

Non-goals (not now):

- Network places (SMB, SFTP, cloud drives), tagging, file previews beyond §9's Peek.
- Changing how Wine apps (e.g. Roblox Studio under Wine) draw their own pickers:
  Wine does not ask the system for a picker, so it keeps its own. Stated to owner.
- Running under sessions other than meniscus (it may run, but is not tuned there).

Anti-goals (would make it a failure even if it works):

- **Hidden magic:** nothing is auto-sorted, renamed or moved without the owner
  doing it. Hidden moves recreate the "where did it go" problem.
- **Overwriting without asking**, or deleting for good without a 30-day Trash.
- Holding a key down through a multi-step action.
- Clutter: walls of tiny labels, toolbars, rectangles. Strictly black, white and
  grey, same water look as meniscus.

## 4. Looking around

### 4.1 Drops and beads

- The folder you are in fills the middle of the app's drop.
- Each **subfolder is a drop**. Inside it, faintly, the names of what it holds
  (one level down only, the first few, then "…").
- Each **file is a bead** with its name under it.
- **Clicks** *(Claude's call, settling a reviewer question)*:
  - click inside a **drop** → zoom into it;
  - click a **drop's name** → select / unselect it;
  - click a **bead** → select / unselect it;
  - **double-click a bead** (or Enter on it) → open it with its default app; the
    double-click leaves its selection as it was before.
  The zoom-in / zoom-out motion is the mockup's.
- Dot files are hidden; Ctrl+H shows them. *(Claude's call.)*

### 4.2 Rings around you (owner chose this over a trail of drops on a wire)

- Each folder you came through stays as a faint **ring** around the current one,
  named on its top edge. Clicking a ring zooms back out to it.
- **More than four rings:** the four nearest are shown; everything further out
  merges into one thicker outer ring labelled with the path ("Home › Projects ›
  …"); clicking it lists those folders to jump to. *(Claude's proposal, not
  objected to.)*
- Mockup the owner picked: https://claude.ai/artifact/Wfz6Hy633imozuNi94dVPF
  (option B).

### 4.3 Home

Home shows the real home folder's contents plus three special drops at the front:
**Recent** (§7), **Downloads** (the real `~/Downloads`) and **Applications** (§6).
**Trash** (§9) sits at Home too.

### 4.4 Glow (owner's rule)

- Something new **glows fully when it arrives**, then dims each day (about ⅔ on
  day 2, ⅓ on day 3) and is gone after **72 hours**.
- **Opening it or moving it ends the glow at once.** Looking at it does not.
- The glow shows through outer drops (Home's Documents drop glows faintly if a
  new file is somewhere inside), fading the same way.
- "Arrived" = the file's birth time (`statx` btime; fall back to ctime).
  "Opened/moved" = through Safyre Files or its picker (other apps' opens are not
  reliably visible: `relatime`). *(Claude's call.)*
- New apps in Applications glow the same way.

## 5. Moving things (owner's design)

- **Selecting is a toggle:** click a bead or drop to select, click again to
  unselect. Any number, from any folders. Folders can be selected too.
- **Unselect all:** a "let go of everything" control and Esc.
- **The selection travels with you** while you go anywhere (zoom out, through
  rings, into other folders). It sits as a small **cluster of beads at the edge of
  the app drop with a count**; clicking one bead in the cluster unselects just that
  item. Selected items keep a dark ring at their original spot. *(Claude's
  proposals, not objected to.)*
- **Placing** — click an empty spot in the current folder: a small bubble offers
  - **One by one:** each item lands here individually;
  - **As one drop…:** a new folder is made here containing all of them (you name it);
  - **Copy here:** copies instead of moving *(Claude's proposal)*.
- **Placing onto an existing drop:** while carrying, each drop shows a small
  **"put in"** spot on its lower rim; clicking it puts everything **inside it
  individually**, never as a folder within the folder. Clicking the drop itself
  still zooms in, so you can keep travelling while carrying. *(Claude's call:
  the owner's "place it on top of another drop" as a target that does not clash
  with zooming.)*
- **Name clash:** ask "Replace, Keep both, Skip" (with "for all"). Never silent.
- Moves within one filesystem are renames; across filesystems copy-then-delete,
  with progress shown on the cluster.

## 6. Applications

- The **Applications drop shows every app on the computer** (owner's choice):
  system apps, `dnf` installs, Flatpaks, AppImages — everything with a visible
  `.desktop` entry in the XDG data dirs (including Flatpak exports). App beads show
  the app's icon in greyscale. Clicking launches it.
- It is a **special drop, not a real folder**. You can **group apps into your own
  drops inside it** ("Games", "Art") with the normal select-and-place moves; the
  grouping is stored in Safyre Files' config. Apps **cannot be moved out** of
  Applications ("Apps stay in Applications"). *(Claude's proposals, not objected to.)*
- **Installing:** an installer file shows an **Install** action:
  - AppImage → made executable, kept in a Safyre-managed folder, given a
    `.desktop` entry + icon; nothing system-wide changes;
  - `.flatpakref` → `flatpak install --user`;
  - `.rpm` → system install, asks for the password (polkit).
  After a successful install the installer bead becomes an app bead in
  Applications (glowing), and it appears in meniscus's half-ring. The leftover
  installer is removed (asked once, remembered).
- **Uninstalling:** select an app bead → "Uninstall". Never as a side effect of a
  move. Offered only for what is safe to remove alone *(Claude's call)*: AppImages,
  `--user` Flatpaks, and RPMs / Flatpaks installed through Safyre Files. System
  apps (anything else, including Safyre's own) say "Part of the system" instead,
  so one click can never take the desktop's dependencies with it.
- **Downloads go to Downloads or Applications** (owner): browsers' automatic
  saves go to `~/Downloads`. When the browser asks where to save (§8), the picker
  suggests **Applications** for installer types and **Downloads** for everything
  else; you can pick any drop instead. Installers saved to Applications are kept
  in a real folder `~/Applications` and shown in the Applications drop as dim
  "not installed" beads with Install. *(Claude's call to make "save into
  Applications" mean something real.)*
- Safyre sets browsers to **always ask where to save** by default, so the picker
  appears on every download. *(Claude's proposal; how, per browser, is left to the
  builder: Firefox on the Mac is the RPM; Vivaldi needs it too.)*

## 7. Recent

- A **Recent** drop at Home holds folders and files **made or changed in the
  last 3 days anywhere in Home**, by anything (Claude included), newest first,
  glowing with the usual fade.
- Each item shows its real place as a short trail ("Home › meniscus").
- Skipped: dot folders, and noisy build/cache trees (`target`, `node_modules`,
  `.git`, `__pycache__`, …).
- **What stands for a burst of changes** *(Claude's call)*:
  - a **folder created** in the last 3 days shows as itself, unless its parent
    is also new (then only the outermost new one shows): Claude making
    `~/projects/new-game/` or `~/meniscus/docs/new-plan/` shows that folder;
  - **files changed** (not new folders) roll up to the nearest project folder
    (one containing `.git`, `Cargo.toml`, `package.json`, `pyproject.toml`, …),
    else to the top folder under Home: Claude editing 40 files in `~/meniscus`
    shows `meniscus` once;
  - new single files outside a project show as themselves (a download).
  - at most 40 items, newest first.
- How it is found (a scan when opened plus watching while running, or a small
  background service) is left to the builder, within: opens in under 300 ms on this
  Mac's home folder.

## 8. The picker (file chooser portal)

- Safyre Files is the backend for `org.freedesktop.impl.portal.FileChooser`
  (OpenFile, SaveFile, SaveFiles) in the meniscus session (`XDG_CURRENT_DESKTOP=
  meniscus`), so Flatpak apps, Electron apps (Claude's app) and portal-aware GTK/Qt
  apps get the drop picker.
- It opens as a drop using the same rings, glow and moves. A wire to the app
  that asked needs xdg-foreign in meniscus (the portal starts the picker, not
  the app); that is a later meniscus change, so the picker ships first without
  the wire. *(Claude's call: no compositor changes while meniscus acceptance is
  running.)*
- **Choose folder / Open:** opens on **Recent**. Click to pick, Enter or a "Choose"
  control to confirm; multiple when the app allows.
- **Save:** opens on the suggested drop (§6), name field pre-filled; Enter saves.
- The session currently ships only `xdg-desktop-portal-wlr` (no file chooser), so
  pickers today come from KDE/GTK. safyre-session gains a portals config routing
  FileChooser to Safyre's backend.

## 9. Everyday actions

- **Rename:** select one item in the current folder, press F2 or click "Rename"
  in the selection's menu, and type the new name in place. Plain typing is always
  search *(Claude's call: typing never renames something off screen)*; in the
  Save picker the name field has the keyboard.
- **Trash:** a Trash drop at Home using the freedesktop Trash spec
  (`~/.local/share/Trash`), restore from there, emptied of items older than 30 days.
- **Open with…:** choose the app for a file, optionally make it the default
  (mimeapps.list).
- **Peek:** quick look at a picture, PDF or text file without opening an app.
- **New drop:** make an empty folder here.
- **Copy path:** copies the real path (`/home/safyre/meniscus`) of the selection.
- **Type-anywhere search** (base vision): typing lights matching drops through all
  rings and Enter flies to the chosen one. The owner treats it as a backup to
  looking, not the main way around.

## 10. How it is built (approaches)

Considered:

1. **Rust app with its own GL drawing, reusing meniscus's shaders and text
   (fontdue)** — chosen (owner left the how to Claude). Matches the desktop's look
   exactly, same language and skills as meniscus, one binary for app + picker.
2. GTK4 app with custom drawing — easier text and accessibility, but the water
   look would be re-created in a different drawing system and drift.
3. Web UI (Tauri) — fastest to iterate on visuals, but a browser engine in every
   picker window, and the look duplicated in CSS/WebGL.

Decisions *(Claude's calls)*:

- Own repo `JBirkett831/safyre-files` (MIT), packaged in safyre-os and the
  `safyre/safyre` COPR like meniscus. Binary `safyre-files`; the portal backend is
  the same binary in a D-Bus service mode.
- Wayland client (smithay-client-toolkit) + EGL/GLES. Drop/bead/ring shaders
  copied from meniscus at first; a shared crate later if the login screen also
  needs them.
- Must run on aarch64 (the M2 Mac) and x86_64 Fedora.
- Owner approved scoped `unsafe` for GPU setup (2026-12-07, meniscus); the same
  rule applies here: denied crate-wide, allowed only where a GPU/FFI call needs it.

## 11. Order (milestones)

- **F1 Look around:** drops, beads, rings, zoom, open files, glow, Home with
  Downloads, Recent, Applications (list + launch).
- **F2 Move:** selection, carry cluster, placing (one by one / as one drop / copy),
  onto-drop, clashes, rename, Trash, new drop, copy path.
- **F3 Picker:** the portal backend + session config.
- **F4 Apps:** install / uninstall, app grouping, installer suggestions.
- **F5 Extras:** Peek, Open with, type-anywhere search.

Each milestone is tried by the owner on the Mac before the next.

## 12. Left to the builder

- Fitting into the drop: meniscus clips the window to a superellipse (an oval when
  small). The app cannot learn its exact drop shape, so rings, the carry cluster
  and bubbles stay inside the inscribed **oval** of the window (the tightest case).

- Layout of many items in one folder (hundreds of files): packing, scrolling or
  zooming within a folder, when labels show.
- How Recent is gathered (within §7's limits) and where glow/opened state is stored.
- Keyboard navigation details beyond those named.
- Polkit: meniscus may not run a polkit authentication agent yet; `.rpm` installs
  need one (check, and add one to the session if missing).
- How "always ask where to save" is set per browser.
