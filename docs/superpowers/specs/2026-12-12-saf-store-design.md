# Saf Store — design

_2026-12-12. Status: draft for owner approval (builder check done)._

## Why

Safyre OS ships only Safyre-built apps, and the owner plans to build many
more (see the replace-list in `~/TODO.md` §2b). Saf Store is where people
get those apps back after removing them, and where new Safyre apps arrive.
Today every Safyre app is preinstalled (ISO kiwi list; meniscus
`Recommends`), and that stays so: the owner will decide on an "essentials
only" install later, when there are enough apps to need it.

## What the owner asked for

- An app store called **Saf Store**.
- It lists **only Safyre-made apps**, each with a brief description.
- **One click on Install** installs the app, smoothly.
- Apps are **searchable**.
- Mainly for **reinstalls and future apps**; everything stays preinstalled
  for now.
- How the store learns about apps: **option B** (each app's package marks
  itself as a Safyre app; the store asks Safyre's repo).

## Goals

- One drop window, Safyre's drop look (same family as Settings).
- Every Safyre app appears with its name, icon and a one-line description;
  a new app appears as soon as its package is built on COPR, with no store
  update.
- Install / Open / Remove with one click each, with live progress.
- Search as you type, over names and descriptions.

## Non-goals

- Updates (Settings → Updates already does them).
- Ratings, reviews, screenshots, categories, paid apps.
- Flatpaks or any non-Safyre software.
- Deciding which apps are essential, or changing what is preinstalled.

## Anti-goals (failure even if it works)

- Anything not built by Safyre appearing in the list.
- Needing a terminal, or more than one click plus (at most) a password.
- Feeling slow or stuck: no progress, a frozen window, a silent failure.
- Explaining Linux things ("PackageKit", "repository", "RPM") to the user.

## Constraints

- Own repo `~/saf-store` (GitHub JBirkett831/saf-store, public like the
  other Safyre apps), packaged in `~/safyre-os/packages/` on main. Nothing
  in `~/safyre-os-mac` or its `mac` branch.
- Disk is tight (~4–6 GB free; the Mac-image VM test needs a few GB):
  `CARGO_INCREMENTAL=0`, one build at a time, `cargo clean` after.
- Don't reboot or log out the owner's session.
- Runs under meniscus on Safyre OS (Fedora 45 Asahi, aarch64 and x86_64).

## Approaches considered

- **A. A list built into the store.** Simplest, works offline; but every
  new app means also changing and reshipping the store, which is easy to
  forget with many apps coming.
- **B. Each app marks itself (chosen by the owner).** Each Safyre app's
  package carries `Provides: safyre-app`; the store asks the package system
  for everything that provides it, from Safyre's COPR only. Shipping the app
  is the only step.
- **C. AppStream metadata.** Richest (screenshots, long pages) and what
  GNOME Software uses, but depends on COPR's AppStream generation and needs
  more files per app than a one-line description warrants.

## Design

### What the person sees

```
╭──────────────── Saf Store ────────────────╮
│  ⌕ Search Safyre apps                     │
│                                           │
│  ◉ Saf3D         Design 3D scenes  [Open] │
│                                   Remove  │
│  ◉ SafNet        Private web browser [Open]│
│  ◉ Safyre Voice  Change your voice live   │
│                                [ Install ]│
╰───────────────────────────────────────────╯
```

- One row per app: icon, name, one-line description, one button.
- **Install** → the button fills like water with the download/install
  progress → becomes **Open**; the app is then on the wheel. For an admin
  (the first account is one) there is no password: Fedora's PackageKit
  polkit rule allows `wheel` to install/remove. Anyone else gets Safyre's
  own password drop once (the existing polkit agent).
- **Open** launches the app (the same way the wheel launches it).
- **Remove** (small, under an installed app's button) asks once —
  "Remove Saf3D? Your files stay." — then removes it. Essential apps show no
  Remove: `meniscus`-related system pieces aren't listed at all, and
  **Safyre Settings, Safyre Files and Saf Store** can't be removed from the
  store.
- **Search**: a field at the top; the list narrows on each keystroke,
  matching case-insensitively anywhere in the name, the one-liner or the
  longer description. No match: "No Safyre app matches that."
- Order: by name.
- **Offline**: the list still shows (from the package system's cache), the
  Install buttons are greyed, and a line says "Connect to the internet to
  install apps."
- **Errors** in one plain sentence on the row ("Couldn't install Saf3D.
  Try again."), the button back to Install. Details go to the journal.
- Only one Saf Store window: starting it again brings the open one forward
  (as Settings does).

### How apps are found (option B)

- Each Safyre app's spec in `~/safyre-os/packages/` gets
  `Provides: safyre-app`. Initially: safnet, safyre-files, safyre-settings,
  safyre-terminal, safyre-battery, safyre-image, saf3d, safyre-voice, and
  saf-store itself. Not tagged: meniscus, safnet-search, themes, greeter,
  identity, session and other system pieces.
- The store asks PackageKit what provides `safyre-app` and keeps only
  packages whose origin is Safyre's COPR
  (`copr:copr.fedorainfracloud.org:safyre:safyre`, or the same with an
  `installed:` prefix). Anything else is dropped, so another repo can't
  add an app by copying the tag.
- **Name and one-liner** come from the package `Summary`, written as
  `<Name>: <one line>` (e.g. `Saf3D: design 3D scenes`); the store splits
  at the first `": "`. A summary without one shows the package name and the
  whole summary. The specs' summaries are rewritten to this form.
- **Longer description** (searched, and shown when a row is opened — see
  below) is the package `%description`.
- **Icons**: a small `safyre-app-icons` package (built from `~/safyre-os`,
  required by saf-store) holds each listed app's icon as
  `/usr/share/saf-store/icons/<package>.svg`, so apps that aren't installed
  still show their real icon. A package with no icon there shows a plain
  Safyre drop: a new app works without touching the icon package, and gets
  its real icon the next time that package is rebuilt.
- Clicking a row (not its button) opens it in place to show the longer
  description; clicking again closes it.

### Packaging and shipping

- `~/safyre-os/packages/saf-store/` (pinned commit + vendored crates, like
  the other apps) and `packages/safyre-app-icons/`.
- New COPR packages `saf-store` and `safyre-app-icons`; rebuild every
  tagged app's package so the tag and new summary reach the repo.
- `meniscus` gains `Recommends: saf-store` (as it does for the other apps)
  and the ISO kiwi list gains `saf-store` — both on safyre-os **main**; the
  owner will reconcile with the `mac` branch at the Mac-image merge.

## Known risk: does an update bring a removed app back?

meniscus `Recommends` most apps. libsolv (under dnf5 and PackageKit) is
expected not to reinstall a weak dependency the user removed when the
recommending package is upgraded, but this is unverified here. The build
plan tests it early (remove an app, upgrade meniscus through PackageKit,
see whether it returns). If it does come back, stop and bring the owner the
choice: move the apps from meniscus `Recommends` to the ISO list only
(Claude's pick), or accept that apps return. No dnf-exclude writing (that
would need a new privileged helper).

## Calls made by Claude (owner can override)

- Built like Safyre Settings: Rust, winit + glutin + glow, its own drawing,
  zbus for D-Bus; PackageKit for listing/installing/removing (D-Bus API or
  `pkcon`, builder's choice), no new privileged helper.
- Remove exists (reinstall needs it) and asks once; Settings, Files and the
  store itself can't be removed.
- `Summary` convention `<Name>: <one line>` to carry the display name.
- `safyre-app-icons` package for icons of not-installed apps. Safyre
  Battery has no icon of its own today (`Icon=battery`): a water-drop
  battery icon is drawn for it.
- Remove also removes what was installed only for that app (PackageKit
  autoremove), so removing SafNet doesn't leave its search service behind.
- English only; US spelling.

## Left to the builder

- PackageKit via D-Bus vs `pkcon`, how progress is read, caching and
  refresh timing (fast first paint from cache, then a refresh).
- How Open launches an app (match the wheel's way).
- Exact drop sizes, fonts, animation, colours — match Settings.
- Tests: a fake package system (like Settings' `FakeSys`) for listing,
  origin filtering, summary splitting, search, offline and error states;
  a live check on this Mac by removing and reinstalling one app
  (e.g. Safyre Battery) through the store.
