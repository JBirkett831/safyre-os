# Safyre OS: distro base (project 5, phase 1) design

Date: 2026-12-05
Status: approved by owner 2026-12-05

## 1. Intent

The owner wants an operating system that is recognizably theirs: its own name,
its own look and its own apps. It is not meant to be a rebrand of an existing
desktop. It should run first on their **13-inch M2 MacBook Pro (Mac14,7, arm64)**
and carry over later to an **x86_64 desktop PC** with little rework.

The owner wants to **build the distro base first** and fill in the custom parts
(drop desktop, apps) over time. So this phase delivers a real, installable,
branded system that is usable every day, with a placeholder desktop that later
projects replace.

It is honest to describe Safyre as "a Linux-based OS built on Fedora". The kernel and
base system are not the owner's work; the name, look, session and apps are.

## 2. The whole vision (context for later projects, not built in this phase)

These decisions came out of brainstorming. This phase must not block them.

- **Look:** flat, near-white page. Strictly black, white and grey. Open apps are
  **water drops** with lens shading: a bright specular highlight, a darker rim,
  a bright caustic on the far side and a soft cast shadow. Depth comes from drops bulging
  off the page. There is no tilt or perspective plane.
- **Arrangement:** the "Signal" layout. Drops are scattered freely, thin black wires link
  related apps, a **half-ring launcher** sits in the bottom-left corner, and
  minimized apps are small **beads**. There are no rectangular windows and no taskbar.
- **Opening:** "Fall" (the drop lands from above, then squash, ripple, swell and
  lens-focus) when launched from the half-ring. "Travel" (a bead runs along
  a wire) when one app opens another. Closing shrinks the drop to a bead that dries,
  leaving a faint ring.
- **Rectangular third-party apps** (browser engines, VS Code, Claude, Discord):
  the rectangle sits *under* the water inside a drop, and can **spread** into a
  near-full-screen puddle with soft edges when the user needs room.
- **Files:** a zoomable file manager where folders are drops containing drops
  and files are beads. Click to zoom; only names one level down are visible.
  **Type-anywhere search** lights matching drops through all layers and flies
  to the chosen one. It should also provide the system file chooser portal.
- **Custom apps:** a chat and call app, a browser (own UI around an existing engine)
  and an IDE (Monaco plus language servers).
- **Chat and calls:** a closed group joined by per-person access codes. **Matrix +
  LiveKit on one server the owner runs**, end-to-end encrypted, with up to 10 people
  in calls and screen streaming.
- **Projects and order:** (1) drop desktop / compositor, (2) chat and calls,
  (3) browser, (4) IDE, (5) distro packaging. The owner chose to start with (5).
  For (1), the recommended route is forking the Niri compositor (Rust/Smithay).
  The owner has not confirmed that yet.

## 3. Goals for this phase

1. **One-command conversion:** on a fresh **Fedora Asahi Remix KDE Plasma edition**
   (the default edition, with Plasma Login Manager) on aarch64,
   one script turns the machine into Safyre OS. The same script works on
   regular **Fedora Workstation/Everything x86_64**.
2. **Safyre branding everywhere the user looks:** boot splash, login screen,
   wallpaper, "about" / `fastfetch` output, and session name at login.
3. **Safyre session (placeholder desktop):** a Wayland session named "Safyre"
   that runs **stock Niri** with a black-and-white Safyre configuration. It is
   swapped later for the drop compositor without changing anything else.
4. **Black-and-white theme:** GTK 3/4 and Qt apps, cursor, icons and fonts
   follow the monochrome style as far as stock theming allows.
5. **Default apps installed:** the owner's current apps where Linux/arm64
   builds exist (see §6.4).
6. **Updates through the normal path:** `sudo dnf upgrade` updates Safyre packages
   along with Fedora's.
7. **Reversible:** an uninstall script returns the machine to stock Fedora Asahi
   Remix. macOS (dual boot) is never touched.

## 4. Non-goals (this phase)

- The drop desktop / custom compositor (project 1).
- Chat, browser, IDE apps (projects 2–4). Element is installed as the stand-in chat client.
- A standalone installer, disk images or an Asahi installer entry (approach C).
- Image-based / bootc delivery (approach B).
- A custom kernel, bootloader or firmware handling. (So the Apple startup screen and
  Asahi's m1n1 logo shown before Linux starts stay as they are.)
- A fully custom login app. Phase 1 themes ReGreet with CSS. A Safyre-made greetd
  greeter (water-drop password field, ripple animations) comes later, alongside the drop
  desktop (project 1), since it can reuse its drawing code.
- Running Roblox / Roblox Studio (not possible on Linux arm64).

## 5. Anti-goals (failure even if it "works")

- Anything that changes or replaces Asahi's kernel, boot chain (m1n1, U-Boot),
  firmware handling or `asahi-*` packages, or risks making Linux or macOS unbootable.
- Overwriting files owned by Fedora packages, or diverging so that a routine
  `dnf upgrade` or a Fedora release upgrade breaks the system.
- Using Fedora's name or logos as Safyre's own branding.
- A taskbar or bar along a screen edge in the placeholder session. The owner
  dislikes recolored taskbars, so the placeholder leaves them out.

## 6. Design

### 6.1 Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **A (chosen)** | Layer on a stock Fedora Asahi Remix install: a COPR package repo + meta-package + conversion script | Works on the Mac today with fully supported installs, ships as normal RPMs, same layer on x86. Not a standalone installer. |
| B | Image-based (bootc / Fedora Atomic), one recipe built for ARM and x86 | Atomic updates and rollback. Asahi support is not official as far as known, so risky on the Mac now. Revisit later, desktop first. |
| C | Own disk images + own Asahi installer entry | Most "real" install experience, but means owning the boot chain, firmware and images. Last. |

The owner picked **A**.

### 6.2 Repository

One git repository, `safyre-os`, holds:

- `packages/<name>/<name>.spec` plus sources: RPM specs (§6.3).
- `config/`: files that end up in packages (Niri config, themes, wallpaper,
  Plymouth theme, greeter CSS, fastfetch logo).
- `install.sh` / `uninstall.sh`: the conversion scripts (§6.5).
- `docs/`: this design and later ones.

### 6.3 Packages (built in a Fedora COPR repo named `safyre`)

Most packages are `noarch` (configs, themes, art), so one build serves aarch64 and
x86_64. COPR chroots: `fedora-<current>-aarch64` and `fedora-<current>-x86_64`.

| Package | Contents |
|---|---|
| `safyre-branding` | Wallpaper (flat near-white page), Safyre logo (SVG/PNG), fastfetch logo + config, `/usr/share/safyre/` art. |
| `safyre-plymouth-theme` | Black-and-white boot splash: a single drop that ripples. |
| `safyre-theme` | GTK 3/4 + Qt (via `qt6ct`/Kvantum or equivalent) monochrome settings, cursor theme choice, icon theme choice (monochrome), fonts (serif for content, monospace for system text). |
| `safyre-session` | `/usr/share/wayland-sessions/safyre.desktop` that launches Niri with `/usr/share/safyre/niri/config.kdl`. Includes launcher (fuzzel), notifications (mako) and wallpaper (swaybg), all themed. No bar. |
| `safyre-greeter` | Login via **greetd + ReGreet** themed with Safyre CSS, defaulting to the Safyre session. |
| `safyre-desktop` | Meta-package: requires all of the above plus default apps available as RPMs. |

**os-release:** phase 1 keeps the distribution's `/etc/os-release` unchanged
(on Fedora Asahi Remix that is `ID=fedora-asahi-remix`, `ID_LIKE=fedora`;
on Fedora x86_64 it is `ID=fedora`). Safyre's scripts treat a system as Fedora
when `ID=fedora` or `ID_LIKE` contains `fedora`. Leaving it unchanged means `dnf`, `$releasever`, Asahi tooling and Fedora upgrades keep working.
The Safyre name appears in the session, greeter, splash and fastfetch. Changing
system identity (`VARIANT`, or a replacement release package) is deferred to a
later phase.

**Logos and licensing (builder's call, settled):** COPR repos are public, so publishing
`safyre-*` there counts as distribution. Those packages contain only Safyre's own
configs, scripts and art. They never repackage Fedora binaries or logos, which users get
from Fedora's own repos. So:
- all Safyre art is original, and Safyre's own files are licensed MIT (code/config) and
  CC BY-SA 4.0 (art);
- any third-party font, icon or cursor theme is pulled as a Fedora package
  dependency, not bundled, or else its license must allow redistribution and is recorded
  in the spec;
- the repository's source is public on GitHub (it is already public via COPR SRPMs);
- system-wide `fedora-logos` -> `generic-logos` swap stays deferred. It touches Asahi Remix
  branding packages and is only needed for a full rebrand (approach C);
- the COPR lives under the **owner's own Fedora account** (FAS). The owner creates it.

**Fallback session (builder's call, settled):** Plasma stays installed and selectable in
ReGreet as a fallback session. If Niri fails, the owner logs into Plasma.

### 6.4 Default apps

Installed by `install.sh`: RPM where Fedora/COPR has aarch64 builds, otherwise
Flatpak from Flathub.

- Browser: Firefox (Fedora default). Vivaldi if its Linux arm64 RPM is
  available.
- Code: VS Code (Microsoft's RPM repo, aarch64).
- Chat stand-in: Element (Flatpak).
- Notes: Obsidian (Flatpak/AppImage, arm64).
- Terminals: kitty (Fedora); Ghostty if an aarch64 package is available.
- Creative: Blender (Fedora), MuseScore (Flatpak, if arm64 exists).
- Steam: only via Asahi's supported route (`steam` with FEX/muvm), opt-in, not default.

Not available on Linux arm64 (documented, not installed): Roblox, Roblox Studio,
Voicemod, Muse Hub/Muse Sounds, Safari, TestFlight. Zoom and ChatGPT/Claude
desktop apps are replaced by their websites.

### 6.5 install.sh / uninstall.sh

`install.sh` (run once as a normal user with sudo):

1. Check: Fedora (Asahi Remix or x86_64), supported release, network.
2. Enable the `safyre` COPR, Flathub, and Microsoft's VS Code repo.
3. `dnf install safyre-desktop`, then Flatpak apps.
4. Switch the display manager to greetd (disable the previous one, e.g. Plasma Login Manager on the Asahi KDE edition, SDDM or GDM elsewhere, and record which one it was).
5. Set the Plymouth theme and rebuild the initramfs using the
   distribution's standard tool. No changes to kernel or boot packages.
6. Print a summary; reboot prompt.

It must be **idempotent** (safe to run twice) and log to `/var/log/safyre-install.log`.

**Theming is session-scoped (builder's call, settled):** the Safyre session wrapper sets
`XDG_CONFIG_DIRS=/usr/share/safyre/xdg:...` plus theme environment variables (GTK theme,
icon and cursor theme, `QT_QPA_PLATFORMTHEME`) **only inside the Safyre session**. Nothing
is written to the owner's `~/.config`, and Plasma keeps its own look.

`uninstall.sh` reverses steps 2–5: re-enables the recorded display manager (Plasma Login Manager on the Mac),
restores the default Plymouth theme, rebuilds the initramfs, and removes `safyre-*`
packages and the `safyre` COPR. **Apps installed in step 3** (VS Code + its repo,
Flatpaks, kitty, Blender, niri, greetd) **are kept**, and the script lists them with the
command to remove each. User files are never touched.

### 6.6 Dev and test

- **The owner chose to build and test directly on the Mac (no VM).**
- **Owner-only prerequisite steps**, in this order:
  1. Run a full Time Machine backup of macOS.
  2. Run the official Asahi installer from macOS. Choose Fedora Asahi Remix KDE Plasma and
     give Linux about 50–60 GB of the ~79 GB free. macOS stays installed (dual boot).
  3. Finish Fedora's first-boot setup (user account, network).
- Packages can be written and built in COPR before Asahi is installed. `install.sh` is
  first run on the Mac after the steps above.
- **Phase 1 is done when**, on the Mac: `install.sh` completes, and after a reboot the
  Safyre splash shows, ReGreet offers Safyre (default) and Plasma, and the Safyre session
  starts Niri with the Safyre wallpaper, launcher and notifications, and the default apps
  open. Then `uninstall.sh` returns the machine to the Plasma Login Manager + Plasma login and default
  splash, and running `install.sh` again works (idempotent).
- x86_64: the script must run on Fedora x86_64 and is tested in an x86 VM. Real desktop
  hardware (including NVIDIA's proprietary driver) is out of scope for this phase.

## 7. Constraints

- Apple Silicon Linux = Asahi only. M2 is supported. Asahi uses a 16K-page kernel,
  and some software assumes 4K pages. Steam/x86 apps run via FEX + muvm.
- Asahi has (as far as known) no hardware video encode. This matters for later streaming, not this phase.
- Fedora trademark rules (§6.3 logos) and GPL source obligations apply only if Safyre is
  distributed.
- The owner's skill level: new to Linux internals. Scripts and docs should explain
  what each step does, in plain words.

## 8. Left to the builder

- Exact Fedora release targeted (current stable at build time).
- Icon theme, cursor theme and font picks within "monochrome; serif content,
  monospace system".
- Plymouth theme implementation details (script vs two-step).
- Niri keybindings and window rules for the placeholder session.
- Whether Qt theming uses qt6ct or Kvantum.
- Exact COPR setup and spec details.
- The art itself (logo, wallpaper, splash): simple, black-and-white,
  drop/water motif, original.

## Phase 1 result

2026-12-06: passed. The owner ran the on-Mac acceptance checks (install, Safyre
splash, ReGreet login, Safyre session, apps, Plasma untouched, uninstall and
reinstall) on Fedora 45 Asahi. The install log has no failures and the kernel
and Asahi packages are unchanged.
