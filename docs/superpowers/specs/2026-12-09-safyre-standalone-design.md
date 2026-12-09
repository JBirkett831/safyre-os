# Safyre stands on its own (step 2): design

Date: 2026-12-09
Status: draft, waiting for the owner's approval (builder check done)
Owner's choices so far: **Plasma is removed** from the machine (option A, not "kept
installed but unused"); **identity = Asahi's plain `-basic` package** for now; **meniscus itself draws the login screen** (option B, not a
separate greeter app). Calls marked **(C)** are Claude's, open to correction.

## 1. Intent

Safyre today is "Fedora Asahi Remix KDE, plus Safyre on top": Plasma is still
installed, still protected by the system, and still does jobs for the Safyre session
(password prompts, updates, screenshots, background KDE services). The login screen
is ReGreet with Safyre's CSS.

The owner wants **their own operating system**. After this step, from power-on to the
desktop, everything you see and use is Safyre, and Plasma is gone from the Mac.

Success: on the owner's Mac, Plasma is removed; the owner logs in on a login screen
drawn by meniscus, saved passwords work, the password prompt, updates and screenshots
are Safyre's, nothing KDE runs in the background, `dnf upgrade` still works, and
`uninstall.sh` can still bring the machine back to stock Fedora Asahi KDE.

## 2. Goals

1. **Keyring:** apps can save passwords (Secret Service) in the Safyre session,
   unlocked automatically at login.
2. **Password prompt:** a Safyre-made polkit agent in the drop style replaces KDE's.
3. **Updates:** a Settings → Updates page and a quiet "updates ready" notice replace
   Discover.
4. **Screenshots:** the Print key works without Spectacle.
5. **Login screen:** meniscus in a greeter mode, run by greetd, replaces ReGreet,
   with an automatic fallback to ReGreet if it fails.
6. **System identity + Plasma removal:** Asahi's plain identity package
   (`-basic`) replaces its KDE identity (which protects Plasma), then a removal step lists
   exactly what goes and removes Plasma and its KDE helpers.

## 3. Non-goals

- Install images, an ISO or an Asahi installer entry (step 4).
- Custom kernel, bootloader, firmware, Apple boot logo.
- Chat app, IDE (step 5).
- Replacing the lock screen (swaylock) with a meniscus-drawn one. Natural follow-up
  once greeter mode exists, but not in this step. (C)
- Replacing KDE *apps* that aren't part of the desktop and that Safyre has no
  replacement for (e.g. Okular, Gwenview, Kate if installed). They may stay. (C)

## 4. Anti-goals (failure even if it "works")

- **The owner can't log in.** Every login-screen change must have a working fallback.
- **Saved passwords or user data lost.** Nothing in `$HOME` is deleted.
- **dnf / Fedora upgrades break** (wrong `$releasever`, Asahi tooling confused).
- **One-way change:** uninstall must still restore stock Fedora Asahi KDE.
- Removing something without showing the owner first.

## 5. Constraints and facts found

- `fedora-asahi-remix-release-identity-kde-desktop` owns `/usr/lib/os-release`, the
  KDE systemd presets, and `/etc/dnf/protected.d/plasma-desktop.conf`. dnf refuses to
  remove Plasma while it is installed. It provides `fedora-asahi-remix-release-identity`
  (= 45-0.17) and `fedora-release-identity-kde-desktop`.
- Under meniscus today these KDE things run from `/etc/xdg/autostart`: kdeconnectd,
  kalendarac → Akonadi (+ its own MySQL), kunifiedpush, xwaylandvideobridge,
  problems applet, geoclue demo agent. meniscus starts `polkit-kde-authentication-agent-1`.
- No Secret Service runs under meniscus (`org.freedesktop.secrets` has no owner);
  kwallet6 and gnome-keyring are not installed.
- greetd runs `/usr/share/safyre/greetd/config.toml` (drop-in
  `greetd.service.d/safyre.conf`); ReGreet remembers user/session in
  `/var/lib/regreet/state.toml`.
- greetd's protocol: the greeter authenticates over `$GREETD_SOCK` (JSON), sends
  `start_session`, then must exit; greetd then starts the session. So there is always a
  short gap between the login screen and the desktop.
- meniscus already has: tty backend with libseat, screencopy, mako/swayidle/swaylock
  management, settings file, media keys, text drawing, wallpaper.
- Hardware: Apple Silicon M2 MacBook Pro (Asahi), Fedora 45 aarch64. Also must not
  block x86_64 Fedora.
- Packaging: safyre-os repo, COPR `safyre/safyre`, lockstep six packages share
  Version-Release (tests/scripts/lockstep.bats).

## 6. Approaches considered

**Plasma's fate**
- A. Remove it (chosen by owner). Frees disk/memory; Safyre truly standalone; needs an
  identity swap and an uninstall that reinstalls Plasma.
- B. Keep installed, unused. Safest, but not "own OS".

**Login screen**
- A. A separate small greeter app in cage, borrowing meniscus drawing code
  (Claude's recommendation: most reliable, isolated from meniscus bugs).
- B. meniscus draws it in a `--greeter` mode (chosen by owner): one system, one look,
  login and desktop share code. Risk handled by an automatic ReGreet fallback (§7.5).

**Keyring** (C): gnome-keyring (secrets component only, mature, PAM unlock) over
KWallet (KDE, being removed) and oo7 (newer, less proven).

**Updates** (C): PackageKit (what Discover used; offline updates applied at restart,
the Fedora-recommended way for system packages) over driving dnf directly as root.

## 7. Design

Ship order: 7.1 → 7.6. Each ships on its own and gets an owner live test; removal (7.6)
ships last, only after 7.1–7.5 are live-tested.

### 7.1 Keyring
- `safyre-session` requires `gnome-keyring` (+ `gnome-keyring-pam`). The meniscus
  session starts the secrets daemon (Fedora's user socket/service or meniscus spawns
  `gnome-keyring-daemon --start --components=secrets`; builder's choice).
- greetd's PAM stack gets `pam_gnome_keyring.so` (auth optional; session optional
  auto_start) so the login password unlocks the "login" keyring. Done with a
  Safyre-owned PAM file for greetd, not by editing Fedora's. (C)
- If the keyring is locked (e.g. autologin later), apps get the normal unlock prompt
  (gcr prompter). Acceptable for now. (C)
- Test: `secret-tool store/lookup` works in the session after a fresh login.

### 7.2 Password prompt (`safyre-polkit-agent`)
- New Rust program built in the **safyre-settings repo** as a second binary
  (`safyre-polkit-agent`), shipped in the safyre-settings package (C): it shares the
  drop drawing code with Settings, and needs no new public repo. Registers as the session's polkit authentication agent and
  answers through polkit's helper (`polkit-agent-helper-1`), like every agent does.
- Look (C): one drop centred on screen, appears with the normal open motion: the
  request's message (e.g. "Install Discord.rpm"), the user's name, a password field
  whose typed characters show as small beads; wrong password = ring ripple + "Try
  again"; Enter = confirm, Esc = cancel. Black/white/grey like the rest.
- meniscus starts it instead of polkit-kde; niri config too. `polkit-kde` no longer
  required.
- Test: Files → install an RPM; `pkexec true`; cancel and wrong-password paths.

### 7.3 Updates
- Settings gets an **Updates** page: last checked, list of updates (system + Flatpak),
  "Update now". System packages use PackageKit offline update ("Restart and update");
  Flatpaks update live. (C)
- A small user timer (once a day, on AC or >30 % battery) refreshes metadata and
  downloads updates in the background; when something is ready, one mako notice
  "Updates are ready" that opens Settings → Updates. (C)
- `sudo dnf upgrade --refresh` keeps working; the page just shows nothing pending.
- Fedora release upgrades (45 → 46) are out of scope; shown as "a new Safyre
  version is available" text only. (C)

### 7.4 Screenshots
- meniscus binds **Print** = whole screen (all monitors stitched or the pointer's
  monitor — pointer's monitor (C)), **Alt+Print** = the focused drop (its shape on
  transparent background) (C). Saved to `~/Pictures/Screenshots/Screenshot
  YYYY-MM-DD HH-MM-SS.png`, also copied to the clipboard, mako notice "Screenshot
  saved". Brief white flash on the captured area. (C)
- Listed in `meniscus --list-bindings` (so Settings → Keyboard shows it).

### 7.5 Login screen (meniscus `--greeter`)
- greetd's `default_session.command` becomes `safyre-greeter` (a small wrapper script
  in safyre-greeter): runs `meniscus --backend tty --greeter`. If meniscus exits with
  an error without having started a session, or fails twice in 60 s, the wrapper runs
  the current ReGreet-in-cage command instead (fallback). ReGreet stays installed for
  this. (C)
- Hangs count too (C): meniscus tells the wrapper it is ready (a line on a pipe once
  the first frame is shown and keyboard input is live). No ready line within 20 s →
  the wrapper kills it and starts ReGreet. Last resort: a text-console login with
  Ctrl+Alt+F2 (logind's automatic consoles, already on the Mac; checked 2026-12-09).
- Greeter mode is meniscus with no apps, no wheel, no corner bead, no settings
  socket; it runs as user `greetd`, reads only system files.
- Look (C), from the original vision ("water-drop password field, ripple
  animations"): the Safyre wallpaper page; in the middle one drop holding the user's
  name and a password field (typed characters = beads inside the ring); clock above
  it. Wrong password: the drop ripples and shakes once. Right password: the drop
  swells to fill the screen and fades to the bare wallpaper; then the session starts on
  the same wallpaper.
- Several users: one bead per user along the bottom; click/arrow keys choose. One
  user: no beads. (C)
- Session choice: a small bead row in the bottom-left corner (where the wheel lives)
  listing sessions from `/usr/share/wayland-sessions` (after removal: Safyre, Safyre
  (Niri)); default = last used, else Safyre. (C)
- Power: sleep / restart / shut down as three small beads bottom-right (where the
  Settings bead lives). Power key = sleep as in the session. Media/brightness keys work
  as in the session.
- Remembers last user and session in `/var/lib/safyre-greeter/state.toml`; first run
  imports ReGreet's `state.toml`. (C)
- Keyboard layout / scale: from a system-wide file Safyre Settings writes when the
  owner changes them (`/etc/safyre/greeter.toml`, via pkexec), defaulting to US and
  the screen's native scale. (C)
- Talks greetd's JSON protocol over `$GREETD_SOCK`; handles multi-step PAM
  (e.g. "password expired" messages shown as text in the drop).
- Test: offscreen screenshot; a nested run against a fake greetd socket; live on the
  Mac from a text console with a stub, then for real (owner).

### 7.6 Identity + Plasma removal
- **Owner's choice (2026-12-09): use Asahi's own plain identity,
  `fedora-asahi-remix-release-identity-basic`**, instead of a Safyre-made one. It
  provides the identity the release package requires (exact version, kept in step by
  Asahi) and does not protect Plasma. A Safyre-named identity (os-release says
  "Safyre OS") moves to step 3, together with an automatic rebuild that follows
  Asahi's release version, because the release package requires an exact match.
- What the KDE identity did and Safyre must now do itself (in safyre-greeter or
  safyre-desktop; builder's choice): a systemd preset keeping greetd enabled and
  Plasma Login Manager disabled, and `/etc/dnf/protected.d/safyre.conf` (protects
  `safyre-desktop`, `meniscus`, `regreet` fallback).
- The Safyre name keeps showing where Safyre draws things: Settings → About, login
  screen, boot splash, fastfetch's Safyre logo. `/usr/lib/os-release` stays Fedora
  Asahi Remix's for now.
- Removal: `install.sh` gains a step (and runs it on an already-converted Mac when
  re-run): swap identity (`dnf swap` kde-desktop → basic), then compute the removal (the KDE desktop group
  + Plasma Login Manager + Discover, Spectacle, Dolphin, Konsole, KDE Connect,
  Akonadi/KDE PIM, Baloo, PowerDevil, polkit-kde, xwaylandvideobridge, and whatever
  then becomes unneeded), **print the full list** and ask y/N before removing. A keep
  list (Okular, Gwenview, etc. if installed) is never removed. (C)
- Nothing in `$HOME` is touched (KDE config files stay; harmless).
- Before removal, check the replacements exist: safyre-polkit-agent, keyring,
  Settings Updates, greeter fallback working (`safyre-greeter --check`).
- `uninstall.sh`: swaps the identity back to the KDE one (basic → kde-desktop), reinstalls the KDE desktop
  group and Plasma Login Manager, then does what it does today.
- **Mac only** (C): the identity swap and removal run only on Fedora Asahi Remix KDE.
  On x86_64 (any edition) `install.sh` skips them and keeps working as today; full PC
  parity belongs with step 4 (installable images), when a PC is actually tested.
- Test: in the Fedora container, the dnf transaction resolves and the list is what's
  expected; uninstall transaction resolves. Live only on owner OK.

## 8. Left to the builder

- Exact way the keyring daemon is started; exact PAM lines.
- polkit agent internals (D-Bus library, helper protocol, drawing via meniscus-style
  shaders or simpler); how it gets keyboard focus over other drops (layer-shell
  overlay with exclusive keyboard is fine).
- How greeter mode is structured inside meniscus (feature flags vs a separate shell),
  as long as the user session's behaviour does not change.
- PackageKit client choice (D-Bus directly vs `pkcon`).
- Exact removal package list, computed from the real machine and container.
- Tests per repo, following each repo's gate (fmt, clippy -D warnings, tests).
