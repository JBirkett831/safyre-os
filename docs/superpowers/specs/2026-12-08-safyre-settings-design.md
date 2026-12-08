# Safyre Settings — design

Date: 2026-12-08. Owner request: "a stylized settings app that matches the drop
theme while retaining all the essential settings functions", "purely for
functionality to replace the built in plasma one". Owner picked approach **A
(all native)** and said "one shot the settings" — every call below not quoted
from the owner is **Claude's call**, marked (C).

## Why

Plasma's System Settings looks nothing like the drop desktop, and its display,
input and look pages write Plasma config that meniscus ignores. Safyre needs
one settings app that actually controls a meniscus session.

## Goals

- A native app `safyre-settings` (repo `~/safyre-settings`, Rust, same stack
  and structure as safyre-files / safyre-battery: winit + glutin + glow +
  fontdue, `state` (pure) → `scene` (items) → `render`; `unsafe_code = "deny"`
  outside the GL module).
- Every page in the list below works for real on the owner's MacBook Pro
  13" M2 (Fedora Asahi, aarch64, meniscus session).
- meniscus learns a settings file and applies it live.

## Non-goals / anti-goals

- Not built: Plasma-only pages (window rules, effects, activities, KRunner,
  Plasma/global themes, splash), software updates (Discover/dnf stay).
- Anti-goal: a page that shows a control which silently does nothing. If a
  backend is missing, the page says so in plain words.
- Anti-goal: needing a terminal for anything on the list.

## Approaches (owner chose A)

- **A. All native** (chosen): every page hand-built, drop-styled.
- B. Native for common pages, `kcmshell6` handoff for rare ones (Claude's
  recommendation; not chosen).
- C. Qt/QML reskin of Plasma's modules (ruled out: other stack, glass can't be
  matched, still writes Plasma config).

## Pages and backends

| Page | Does | Backend (C unless stated) |
|---|---|---|
| Wi‑Fi & Network | radio on/off, list + join (password), forget, hidden network, wired status, VPN import (.ovpn/.conf), VPN up/down | `nmcli` |
| Bluetooth | power, scan, pair, connect/disconnect, forget; passkey shown when asked | BlueZ via `bluetoothctl` (or zbus) |
| Sound | output + input device choice, volume + mute each, per-app volume | `wpctl`, `pactl -f json` |
| Display | brightness; per monitor: resolution/refresh, scale, on/off, arrangement; night light (warmth + on/off/schedule) | brightness `brightnessctl`; rest meniscus settings |
| Battery & Power | %, state, time left, health; power profile; charge limit (80 % / 100 %); lock-after and sleep-after times | UPower D-Bus, net.hadess.PowerProfiles (tuned-ppd), sysfs `charge_control_end_threshold` (via `pkexec` or KDE's chargethresholdhelper), meniscus settings |
| Keyboard | layouts (add/remove/order, variants), repeat delay + rate, shortcuts **list (view only)** (C) | meniscus settings; `meniscus --list-bindings` |
| Touchpad & Mouse | tap-to-click, scroll direction (content vs. fingers), pointer speed, disable-while-typing; mouse speed + direction | meniscus settings |
| Wallpaper & Look | wallpaper picture or plain colour; light/dark preference for apps; text size; cursor size | meniscus settings; `gsettings` (color-scheme, text-scaling-factor, cursor-size) |
| Notifications | do-not-disturb; per-app off | `makoctl mode`; user mako config including Safyre's |
| Lock & Users | lock timeout (shared with Power); change password; real name; picture | accountsservice D-Bus; password via `pkexec chpasswd` or `passwd` driven on a pty |
| Date & Time | timezone (search), automatic time, manual time; 24 h clock | `timedatectl`; 24 h = meniscus settings (if meniscus shows a clock) |
| Language & Region | system language, formats region | `localectl`, `~/.config/locale.conf` |
| Default & Startup Apps | browser, mail, files, terminal, pictures, music, video, PDF, text; login apps add/remove/toggle | `xdg-mime`, `~/.config/autostart`; meniscus `--session` starts `xdg-desktop-autostart.target` |
| Printers | list, add (driverless discovery), remove, default, test page | CUPS `lpstat`, `lpadmin -m everywhere`, `ippfind`/`lpinfo` |
| About | model, chip, memory, storage, Fedora + kernel + Safyre package versions, rename computer | `/proc`, `/sys`, `rpm -q`, `hostnamectl` |

Missing tools or failed commands become a plain sentence on the page; pkexec
prompts come from meniscus's polkit agent.

## meniscus side (branch `settings`)

- File `$XDG_CONFIG_HOME/safyre/settings.toml` (C). meniscus reads it at
  start and re-reads it when it changes (inotify or 1 s poll); bad values are
  logged and the default kept. Every key optional. Sections: `[display."<connector>"]`
  (mode, scale, enabled, position), `[night_light]`, `[keyboard]` (layouts,
  variants, options, repeat_delay, repeat_rate), `[touchpad]`, `[mouse]`,
  `[look]` (wallpaper path or colour, cursor size), `[power]` (lock_after,
  sleep_after seconds; 0 = never), `[clock]`.
- meniscus writes what the app needs to show: connected outputs with their
  modes to `$XDG_RUNTIME_DIR/meniscus/outputs.json` (C), and
  `meniscus --list-bindings` prints the shortcut list.
- `--session` also starts `xdg-desktop-autostart.target` so login apps run.
- Night light (C): meniscus has no gamma support; done as a warm tint in its
  own final draw if that is cheap, otherwise the page says "not yet".
- The settings app writes the file atomically (temp + rename) and keeps keys
  it doesn't know.

## Look (C)

- The app is a drop like any other (meniscus clips it). Near-white page
  (0.97), dark text, IBM Plex like mako, golden glow (0.98,0.72,0.18) only
  for "needs you" (e.g. a password asked).
- **Home**: the page beads sit on a ring round a centre "Settings" title; each
  bead has its icon + name. Typing anywhere searches pages and settings
  (Files convention); results replace the ring; Enter opens the first.
- **A page**: click a bead → zoom into it. Title at top, controls in one
  centred column that follows the oval (rows narrower near top/bottom),
  scrolls, fades out at the oval edge like Files. Esc, the back bead, or
  clicking the outer ring goes home.
- **Controls**: switch = a bead that fills with water when on; slider = a
  glass tube with a water level (drag or scroll); choice = row of pills, the
  chosen one filled; list row = pill with name + small action beads; text
  field = pill with caret; button = dark pill.
- Changes apply at once (no Apply button), except display mode changes, which
  revert after 15 s unless "Keep" is clicked.

## Packaging

`packages/safyre-settings` in safyre-os, COPR like safyre-battery. Desktop
entry Name=Settings. meniscus bumped with the settings file. Public GitHub repo
needs the owner's OK (as before).

## Left to the builder

Widget metrics, icon choice (system icon theme names), exact file schema
spellings, whether to use zbus or CLI per backend, how test doubles fake the
backends (all backends behind a trait; state tests never run real commands).
