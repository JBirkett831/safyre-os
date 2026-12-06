# Safyre OS Base (Phase 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A `safyre-os` git repo that builds Safyre's own RPMs in a public COPR. It also provides `install.sh` / `uninstall.sh`, which turn a stock Fedora Asahi Remix KDE install on the owner's M2 MacBook Pro into Safyre OS and back again.

**Architecture:** Six small RPMs (five content packages plus one meta-package). Most are `noarch`, carry only Safyre's own configs, art and scripts, and pull everything else from Fedora as dependencies. Theming is scoped to the Safyre session through an env file the session wrapper loads. The greeter is enabled through a systemd drop-in, so no Fedora-owned file is ever edited. Install and uninstall logic lives in one sourced shell library with bats tests that stub every system command. RPM-level tests run inside a Fedora container that matches the host release.

**Tech Stack:** RPM spec files, COPR (SCM / `make_srpm`), bash, bats, ShellCheck, rpmlint, podman, Niri, greetd + ReGreet + cage, Plymouth script themes, dconf, fuzzel, mako, swaybg, rsvg-convert.

**Spec:** `docs/superpowers/specs/2026-12-05-safyre-os-base-design.md` (approved 2026-12-05). Read it before any task.

## Global Constraints

- Base: **Fedora Asahi Remix, KDE Plasma edition** on aarch64 (M2, Mac14,7). The scripts must also run on Fedora x86_64.
- Fedora release: whatever the installed Asahi Remix reports as `VERSION_ID`. The test container tag is `registry.fedoraproject.org/fedora:${VERSION_ID}`, and `scripts/supported-releases` lists exactly that value.
- Never modify, replace or reconfigure: the kernel, m1n1, U-Boot, firmware, any `asahi-*` package, or macOS.
- Never write to a file owned by another RPM (`rpm -qf <path>` must report only `safyre-*` or "not owned" for every file we create).
- Never write to the user's `~/.config`. Theme settings apply only inside the Safyre session.
- `/etc/os-release` stays as the distribution ships it. Do not ship a replacement release package. Fedora Asahi Remix reports `ID=fedora-asahi-remix` with `ID_LIKE=fedora` (confirmed on the owner's Mac, 2026-12-06), so "is Fedora" means `ID=fedora` **or** `fedora` listed in `ID_LIKE`.
- The KDE edition's display manager is **Plasma Login Manager** (`plasmalogin.service`, package `plasma-login-manager`), not SDDM (confirmed on the owner's Mac, 2026-12-06). Scripts never hard-code it: they record whatever `display-manager.service` points to.
- No Fedora logos in Safyre packages. All art is original: drop or water motif, black, white and grey only.
- Licenses: MIT for code and config, CC BY-SA 4.0 for art. Each spec carries `License:` and ships the license file.
- No bar or taskbar along any screen edge in the Safyre session.
- `install.sh` runs as a normal user and uses `sudo` itself. It refuses to run as root. It is idempotent and logs to `/var/log/safyre-install.log`.
- `uninstall.sh` keeps third-party apps (VS Code and its repo, Flatpaks, kitty, Blender, niri, greetd) and prints how to remove each one. It never touches user files.
- Plasma stays installed and selectable at login as the fallback session.
- Nothing private goes in the repo (COPR and GitHub are public): no tokens, server addresses or access codes.
- Scripts and docs explain each step in plain words, because the owner is new to Linux internals.

## Review Focus

1. **Second run of `install.sh`:** it must not overwrite `/var/lib/safyre/previous-dm` or `previous-plymouth` with Safyre's own values. Otherwise uninstall would "restore" greetd. Tested in Task 9.
2. **No display manager before install** (`/etc/systemd/system/display-manager.service` missing): install records `none`, and uninstall disables greetd, enables nothing, and prints a note on how to log in. Tested in Tasks 9 and 10.
3. **Package install fails mid-way** (no network, dnf exits non-zero): the script stops before touching the display manager or Plymouth, exits non-zero, and the log names the failed step. Tested in Task 9.
4. **Run with `sudo ./install.sh` or as root:** refuse with a plain message and change nothing. Tested in Task 9.
5. **Unsupported system** (neither `ID` nor `ID_LIKE` is Fedora, `VERSION_ID` not in `scripts/supported-releases`, or an arch other than aarch64/x86_64): refuse before any change. Tested in Task 9.

---

## File Structure

```
safyre-os/
  Makefile                         # lint, test-scripts, test-packages, availability, srpms
  .copr/Makefile                   # COPR make_srpm entry point (calls ../Makefile srpms)
  LICENSE                          # MIT
  LICENSE-art                      # CC BY-SA 4.0
  README.md                        # owner guide: what Safyre is, install, uninstall, recovery
  docs/superpowers/{specs,plans}/  # this plan and the spec
  docs/availability.md             # Task 2 output: what exists for aarch64 and the decisions it forces
  art/                             # SVG sources: logo.svg, wallpaper.svg, drop.svg, ring.svg, bead.svg
  config/
    fastfetch/                     # config.jsonc, logo.txt
    plymouth/safyre/               # safyre.plymouth, safyre.script
    theme/                         # session.env, xdg/gtk-3.0/settings.ini, xdg/gtk-4.0/settings.ini,
                                   # dconf/profile-safyre, dconf/00-safyre
    niri/config.kdl
    fuzzel/fuzzel.ini
    mako/config
    session/safyre.desktop
    greeter/                       # greetd-config.toml, regreet.toml, regreet.css, greetd-safyre.conf
  packages/<name>/<name>.spec      # safyre-branding, safyre-plymouth-theme, safyre-theme,
                                   # safyre-session, safyre-greeter, safyre-desktop
  scripts/
    lib/safyre.sh                  # all install/uninstall logic as functions
    install.sh                     # thin: sources lib, calls steps in order
    uninstall.sh                   # thin: sources lib, calls restore steps in order
    supported-releases             # one VERSION_ID per line
    flatpaks.list                  # one Flathub app ID per line
    availability.list              # names Task 2 checks
    check-availability.sh
    session/safyre-session         # session wrapper installed to /usr/bin
  tests/
    in-container.sh                # builds all RPMs, installs them, runs tests/package/*.bats
    helpers/stubs.bash             # PATH stubs that log calls to $STUB_LOG
    scripts/*.bats                 # lib/install/uninstall tests (run on host, no root)
    package/*.bats                 # run inside container after RPM install
```

**Lib interface (Task 9 defines it, Task 10 uses it).** Every function reads these overridable variables so tests can redirect them:

| Variable | Default |
|---|---|
| `SAFYRE_OS_RELEASE` | `/etc/os-release` |
| `SAFYRE_STATE_DIR` | `/var/lib/safyre` |
| `SAFYRE_LOG` | `/var/log/safyre-install.log` |
| `SAFYRE_SUDO` | `sudo` (tests set it to empty) |
| `SAFYRE_COPR` | `<owner-fas>/safyre` (set in Task 8) |
| `SAFYRE_DATA_DIR` | dir containing `supported-releases`, `flatpaks.list` |

---

### Task 1: Owner prerequisites (done by the owner, with Claude's help on macOS)

Claude cannot do these steps: they need the owner's accounts, passwords and physical presence. Claude explains each one and checks the results.

- [x] **Step 1 (macOS, now): seed the repo.** Create a public GitHub repo `safyre-os` under the owner's account. Push the spec and this plan to `docs/superpowers/`. Verify: the repo page shows both files.
- [x] **Step 2: full Time Machine backup.** Verify: Time Machine shows a completed backup dated today.
- [x] **Step 3: install Fedora Asahi Remix KDE Plasma** with the official installer (`curl https://alx.sh | sh`, run in macOS Terminal). Give Linux 50–60 GB and keep macOS. Verify after first boot: `uname -r` contains `asahi`, and `grep VERSION_ID /etc/os-release` prints the release.
- [x] **Step 4: tools.** `sudo dnf install -y git make podman bats ShellCheck rpmlint rpm-build rpmdevtools copr-cli`, then `git clone` the repo, and save `rpm -qa 'asahi*' 'kernel*' | sort > ~/safyre-before.txt` for the Task 11 check. Verify: `podman run --rm registry.fedoraproject.org/fedora:$(rpm -E %fedora) true` exits 0.
- [x] **Step 5: accounts.** Create a Fedora account (FAS) and a COPR project named `safyre` with chroots `fedora-<VERSION_ID>-aarch64` and `fedora-<VERSION_ID>-x86_64`. The owner pastes their COPR API token into `~/.config/copr` themselves. Claude never types or reads it. Verify: `copr-cli whoami` prints the FAS username.
- [x] **Step 6:** run Claude Code on the Mac (Linux) from the repo for Tasks 2–11.

### Task 2: Repo scaffold, test harness, availability report

**Files:**
- Create: `Makefile`, `LICENSE`, `LICENSE-art`, `tests/in-container.sh`, `tests/helpers/stubs.bash`, `scripts/availability.list`, `scripts/check-availability.sh`, `scripts/supported-releases`, `docs/availability.md`

**Interfaces:**
- Produces: `make lint` (ShellCheck on `scripts/**/*.sh`, `scripts/session/*`, `tests/*.sh`, plus rpmlint on `packages/*/*.spec`); `make test-scripts` (bats `tests/scripts`); `make test-packages` (podman: `tests/in-container.sh` in `fedora:$(rpm -E %fedora)` with the repo mounted at `/src`); `make availability`; `make srpms OUT=<dir>` (one SRPM per `packages/*`, sources tarred from `art/ config/ scripts/session/` plus the license files).
- Produces: `stubs.bash` exports `stub <cmd> [exit-code] [stdout]`, which creates an executable in `$BATS_TEST_TMPDIR/bin` (prepended to `PATH`) that appends `<cmd> <args>` to `$STUB_LOG`. Also `assert_called '<cmd> <args>'` and `refute_called '<cmd> <args-prefix>'`.

- [x] **Step 1:** write `tests/scripts/harness.bats` with `@test "stub logs calls"`: `stub dnf 0; dnf install x; assert_called 'dnf install x'`, and `@test "refute_called fails when called"`.
- [x] **Step 2:** `make test-scripts` → FAIL (no stubs.bash).
- [x] **Step 3:** implement `stubs.bash` and `Makefile`.
- [x] **Step 4:** `make test-scripts` → PASS. `make lint` → no findings.
- [x] **Step 5:** write `scripts/availability.list`. It has three kinds of entries: RPM names (`niri greetd regreet cage fuzzel mako swaybg kitty blender plymouth-plugin-script plymouth-scripts librsvg2-tools fastfetch dconf qt6-qtbase-gtk ibm-plex-serif-fonts ibm-plex-mono-fonts adwaita-icon-theme adwaita-cursor-theme ghostty vivaldi-stable`), Flathub IDs (`im.riot.Riot md.obsidian.Obsidian org.musescore.MuseScore`), and the probe lines below. Implement `check-availability.sh` to print a markdown table: name | aarch64 RPM (`dnf repoquery --available --arch aarch64,noarch`) | x86_64 RPM | Flathub aarch64 (`flatpak remote-info --arch=aarch64 flathub <id>`).
- [x] **Step 6: probes.** Answer each one by running the real tool inside the container, and record the answers in `docs/availability.md` under "Decisions":
  - (a) Exact `regreet` flags for a config path and a CSS path (`regreet --help`).
  - (b) The greeter system user Fedora's greetd package creates (`getent passwd` after install).
  - (c) Whether `niri validate -c <file>` exists, and whether niri reads `NIRI_CONFIG`.
  - (d) How ReGreet chooses the preselected session on first boot, and the mechanism that makes "Safyre" the default.
  - (e) Whether `niri-session` imports the environment into the systemd user manager.
  - (f) Which display manager the KDE edition enables (`readlink /etc/systemd/system/display-manager.service`). Already answered on the host: `/usr/lib/systemd/system/plasmalogin.service` from `plasma-login-manager`. Record it; no container run needed.
- [x] **Step 7:** `make availability > docs/availability.md`, then add the Decisions. Any RPM missing for aarch64 is either dropped from later tasks (apps) or blocks this plan (session/greeter parts). Stop and tell the owner if a session or greeter part is missing.
- [x] **Step 8:** commit `chore: scaffold, test harness, aarch64 availability report`.

### Task 3: `safyre-branding`

**Files:**
- Create: `art/logo.svg`, `art/wallpaper.svg`, `config/fastfetch/config.jsonc`, `config/fastfetch/logo.txt`, `packages/safyre-branding/safyre-branding.spec`, `tests/package/branding.bats`

**Interfaces:**
- Produces: `/usr/share/safyre/wallpaper.png` (3840×2400, rendered from `wallpaper.svg` at build time with `rsvg-convert`), `/usr/share/safyre/logo.svg`, `/usr/share/safyre/fastfetch/config.jsonc`, and `/usr/share/safyre/fastfetch/logo.txt`. `noarch`, MIT + CC-BY-SA-4.0.
- Art: the wallpaper is a flat `#fbfbfa` page with at most a very faint paper grain. The logo is a single water drop with highlight, rim and soft shadow, in greyscale.

- [x] **Step 1:** write `branding.bats` with these tests: "wallpaper is a 3840x2400 PNG" (`file /usr/share/safyre/wallpaper.png` contains `3840 x 2400`); "fastfetch shows Safyre" (`fastfetch -c /usr/share/safyre/fastfetch/config.jsonc --pipe` output contains `Safyre`); "no file owned by another package" (each `rpm -ql safyre-branding` path: `rpm -qf` lists only `safyre-branding`, directories excepted).
- [x] **Step 2:** `make test-packages` → FAIL.
- [x] **Step 3:** write the art, the configs and the spec (`BuildRequires: librsvg2-tools`, `Requires: fastfetch`).
- [x] **Step 4:** `make test-packages` → PASS. `make lint` → clean.
- [x] **Step 5:** commit `feat: safyre-branding package`.

### Task 4: `safyre-plymouth-theme`

**Files:**
- Create: `art/drop.svg`, `art/ring.svg`, `art/bead.svg`, `config/plymouth/safyre/safyre.plymouth`, `config/plymouth/safyre/safyre.script`, `packages/safyre-plymouth-theme/safyre-plymouth-theme.spec`, `tests/package/plymouth.bats`

**Interfaces:**
- Produces: theme name `safyre` in `/usr/share/plymouth/themes/safyre/` (`ModuleName=script`). `Requires: plymouth-plugin-script`. It does not set itself as the default: that is Task 9's job.
- Behavior: a `#fbfbfa` background with the drop centered at 18% of screen height. One ripple ring expands and fades every 1.6 s via `Plymouth.SetRefreshFunction`. The password prompt (`Plymouth.SetDisplayPasswordFunction`) shows one bead per typed character under the drop, with the prompt text in grey monospace. Messages show in grey below.

- [x] **Step 1:** write `plymouth.bats` with these tests: "theme is listed" (`plymouth-set-default-theme --list` contains `safyre`); "images are PNGs" (`drop.png ring.png bead.png` exist and `file` says PNG); "script defines refresh and password callbacks" (grep `SetRefreshFunction` and `SetDisplayPasswordFunction` in `safyre.script`).
- [x] **Step 2:** `make test-packages` → FAIL.
- [x] **Step 3:** write the SVGs, the theme files and the spec (PNGs rendered at build).
- [x] **Step 4:** `make test-packages` → PASS.
- [x] **Step 5:** commit `feat: safyre plymouth boot theme`.

### Task 5: `safyre-theme`

**Files:**
- Create: `config/theme/session.env`, `config/theme/xdg/gtk-3.0/settings.ini`, `config/theme/xdg/gtk-4.0/settings.ini`, `config/theme/dconf/profile-safyre`, `config/theme/dconf/00-safyre`, `packages/safyre-theme/safyre-theme.spec`, `tests/package/theme.bats`

**Interfaces:**
- Produces: `/usr/share/safyre/session.env`, which Task 6's wrapper sources. Exact lines:
  ```
  XDG_CONFIG_DIRS=/usr/share/safyre/xdg:/etc/xdg
  DCONF_PROFILE=safyre
  QT_QPA_PLATFORMTHEME=gtk3
  XCURSOR_THEME=Adwaita
  XCURSOR_SIZE=24
  ```
- Produces: `/etc/dconf/profile/safyre` (`user-db:user` then `system-db:safyre`) and `/etc/dconf/db/safyre.d/00-safyre`, which sets `org/gnome/desktop/interface` `color-scheme='prefer-light'`, `accent-color='slate'`, `icon-theme='Adwaita'`, `cursor-theme='Adwaita'`, `font-name='IBM Plex Serif 11'`, `monospace-font-name='IBM Plex Mono 11'`. `%post` and `%postun` run `dconf update`.
- GTK `settings.ini` (3 and 4): theme Adwaita, light, same icon, cursor and fonts. Qt follows GTK via `qt6-qtbase-gtk`. Use the fonts and icon packages Task 2 confirmed. If IBM Plex is missing, use the fallback recorded in `docs/availability.md`.

- [x] **Step 1:** write `theme.bats` with these tests: "env file has exactly the five keys" (sorted key list equals the five names above); "safyre dconf db compiled" (`/etc/dconf/db/safyre` exists after install); "dconf profile reads accent" (`DCONF_PROFILE=safyre dconf read /org/gnome/desktop/interface/accent-color` prints `'slate'`); "nothing under /home or /root" (`rpm -ql safyre-theme | grep -E '^/(home|root)'` is empty).
- [x] **Step 2:** `make test-packages` → FAIL.
- [x] **Step 3:** write the files and the spec (`Requires: dconf qt6-qtbase-gtk adwaita-icon-theme adwaita-cursor-theme` plus the font packages).
- [x] **Step 4:** `make test-packages` → PASS.
- [x] **Step 5:** commit `feat: session-scoped monochrome theme`.

### Task 6: `safyre-session`

**Files:**
- Create: `scripts/session/safyre-session`, `config/session/safyre.desktop`, `config/niri/config.kdl`, `config/fuzzel/fuzzel.ini`, `config/mako/config`, `packages/safyre-session/safyre-session.spec`, `tests/scripts/session.bats`, `tests/package/session.bats`

**Interfaces:**
- Consumes: `/usr/share/safyre/session.env` (Task 5), `/usr/share/safyre/wallpaper.png` (Task 3).
- Produces: `/usr/share/wayland-sessions/safyre.desktop` with `Name=Safyre`, `Exec=/usr/bin/safyre-session`, `DesktopNames=niri`.
- Produces: `/usr/bin/safyre-session`. It exports every line of `session.env` plus `NIRI_CONFIG=/usr/share/safyre/niri/config.kdl`. It then runs `systemctl --user import-environment` and `dbus-update-activation-environment --systemd` for exactly those names, runs `niri-session` (not `exec`), and when that returns runs `systemctl --user unset-environment` for the same names, so a later Plasma login in the same user manager is clean.
- Niri config: `spawn-at-startup` `swaybg -i /usr/share/safyre/wallpaper.png -m fill` and `mako -c /usr/share/safyre/mako/config`. Bindings: Mod+Space runs `fuzzel --config /usr/share/safyre/fuzzel/fuzzel.ini`, Mod+Return runs kitty, Mod+Q closes the window, Mod+Shift+E quits. `prefer-no-csd`, a monochrome focus ring, and a large `geometry-corner-radius` window rule (a hint of drops). No bar is spawned.

- [x] **Step 1:** write `tests/scripts/session.bats`. Run the wrapper with `SAFYRE_SESSION_ENV` pointing at a fixture and stubs for `niri-session`, `systemctl` and `dbus-update-activation-environment`. Assertions:
  - `assert_called 'systemctl --user import-environment'` with all six names;
  - `niri-session` is called after import;
  - `assert_called 'systemctl --user unset-environment'` with the same six names after `niri-session` returns, even when it exits 1.
- [x] **Step 2:** write `tests/package/session.bats` with these tests: "niri config validates" (`niri validate -c /usr/share/safyre/niri/config.kdl` exits 0, or the alternative check recorded in Task 2 probe c); "desktop file valid" (`desktop-file-validate`); "no bar spawned" (`grep -Ei 'waybar|bar' config.kdl` finds no spawn line).
- [x] **Step 3:** `make test-scripts test-packages` → FAIL.
- [x] **Step 4:** implement the wrapper (`SAFYRE_SESSION_ENV` defaults to `/usr/share/safyre/session.env`), the configs and the spec (`Requires: niri fuzzel mako swaybg kitty safyre-theme safyre-branding`).
- [x] **Step 5:** both test targets → PASS. `make lint` → clean.
- [x] **Step 6:** commit `feat: Safyre wayland session (placeholder niri desktop)`.

### Task 7: `safyre-greeter`

> **Change, 2026-12-06 (owner decision):** ReGreet is not packaged in Fedora 45 (see `docs/availability.md`), so a seventh package, `packages/regreet/regreet.spec`, builds the upstream 0.5.0 release in Safyre's COPR (`fetch-sources.sh` downloads it and bundles its Rust libraries; `make srpms` runs that script). It requires `accountsservice`, which ReGreet uses to list users. The greeter command is `dbus-run-session cage -s -mlast -d -- regreet --config <toml> --style <css>`. Safyre is preselected by a new install step, `safyre_preselect_session` (runs after `install_flatpaks`, before `switch_dm`), which writes ReGreet's `/var/lib/regreet/state.toml` once for the installing user and never overwrites it. Uninstall also removes `regreet` (its repo goes away) and that state file. greetd's binary is `/usr/bin/greetd`, not `/usr/sbin`. The drop-in check uses `systemd-delta`, because the test container has no running systemd.

**Files:**
- Create: `config/greeter/greetd-config.toml`, `config/greeter/regreet.toml`, `config/greeter/regreet.css`, `config/greeter/greetd-safyre.conf`, `packages/safyre-greeter/safyre-greeter.spec`, `tests/package/greeter.bats`

**Interfaces:**
- Produces: `/usr/share/safyre/greetd/config.toml`. It sets `[default_session] command = "cage -s -- regreet <config flag> /usr/share/safyre/regreet/regreet.toml <style flag> /usr/share/safyre/regreet/regreet.css"`, with the flags from Task 2 probe (a), and `user` from probe (b).
- Produces: a systemd drop-in, `/usr/lib/systemd/system/greetd.service.d/safyre.conf`. It clears `ExecStart=` and sets `ExecStart=/usr/sbin/greetd --config /usr/share/safyre/greetd/config.toml`. Fedora's `/etc/greetd/config.toml` is never touched.
- Produces: the ReGreet background `/usr/share/safyre/wallpaper.png`. CSS: the `#fbfbfa` page, the password field as a water drop (radial-gradient highlight, inset shadows, large border radius), grey monospace labels, black text.
- Default session = Safyre, using the mechanism recorded in Task 2 probe (d).
- This package does **not** enable greetd. Task 9 does that.

- [x] **Step 1:** write `greeter.bats` with these tests:
  - "drop-in overrides ExecStart": `systemd-analyze verify greetd.service` exits 0, and the drop-in contains an empty `ExecStart=` line followed by the Safyre one.
  - "Fedora greetd config untouched": `rpm -V greetd` reports nothing for `/etc/greetd/config.toml`.
  - "greetd config parses": `python3 -c 'import tomllib,sys;tomllib.load(open(sys.argv[1],"rb"))'` on it exits 0.
  - "Plasma session still listed": `/usr/share/wayland-sessions/plasma.desktop` exists when the container has `plasma-workspace` installed. Install it in `in-container.sh` for this test only.
- [x] **Step 2:** `make test-packages` → FAIL.
- [x] **Step 3:** write the files and the spec (`Requires: greetd regreet cage safyre-branding`).
- [x] **Step 4:** `make test-packages` → PASS.
- [x] **Step 5:** commit `feat: themed ReGreet login screen via greetd drop-in`.

### Task 8: `safyre-desktop` meta-package and COPR builds

**Files:**
- Create: `packages/safyre-desktop/safyre-desktop.spec`, `.copr/Makefile`, `tests/package/meta.bats`

**Interfaces:**
- Produces: `safyre-desktop` (`noarch`), which `Requires:` the five `safyre-*` packages plus the Fedora-repo apps Task 2 confirmed for aarch64 (expected: `kitty blender firefox`). Third-party-repo apps (VS Code) and Flatpaks are **not** required here. Task 9 installs them.
- Produces: `.copr/Makefile` target `srpm`, which calls `make srpms OUT=$(outdir)` (COPR's `make_srpm` contract).
- Produces: `SAFYRE_COPR=<fas-user>/safyre`, written into `scripts/lib/safyre.sh` defaults in Task 9.

- [x] **Step 1:** write `meta.bats` with these tests: "meta pulls all safyre packages" (`rpm -qR safyre-desktop` contains each of the five names); "dnf can install it" (`dnf install -y safyre-desktop` from the locally built RPMs exits 0 in the container).
- [x] **Step 2:** `make test-packages` → FAIL.
- [x] **Step 3:** write the spec and `.copr/Makefile`.
- [x] **Step 4:** `make test-packages` → PASS.
- [x] **Step 5:** in COPR, configure the package source as SCM, method `make_srpm`, pointing at the GitHub repo (one COPR package entry per spec, each with the `spec` path set). Trigger builds: `copr-cli buildscm ...` per package. Verify: every build is `succeeded` for both `fedora-<VERSION_ID>-aarch64` and `-x86_64`.
- [x] **Step 6:** commit `feat: safyre-desktop meta-package and COPR build entry`.

> **Result, 2026-12-06:** COPR project `safyre/safyre` has seven package entries (the six above plus `regreet`), SCM + `make_srpm`, building from branch `phase1` until it is merged. Builds 11442459–11442465 succeeded for `fedora-45-aarch64` and `fedora-45-x86_64`.

### Task 9: `scripts/lib/safyre.sh` and `install.sh`

**Files:**
- Create: `scripts/lib/safyre.sh`, `scripts/install.sh`, `scripts/flatpaks.list`, `tests/scripts/install.bats`

**Interfaces:**
- Produces, all in `safyre.sh` (each function logs `step: <name>` and its outcome via `safyre_log`):
  - `safyre_log <msg>`: appends a timestamped line to `$SAFYRE_LOG` (through `$SAFYRE_SUDO tee -a`) and echoes it.
  - `safyre_require_not_root`: exits 2 with "Run install.sh as your normal user. It will ask for your password when it needs to." if `id -u` is 0.
  - `safyre_detect_platform`: prints `asahi` (`uname -m` is aarch64 and `uname -r` contains `asahi`) or `x86_64`. Otherwise exits 3 with "Safyre supports Fedora Asahi Remix on Apple Silicon and Fedora on x86_64 PCs."
  - `safyre_require_supported_release`: requires `ID=fedora`, or `fedora` as a word in `ID_LIKE` (values may be quoted), in `$SAFYRE_OS_RELEASE`, and `VERSION_ID` listed in `$SAFYRE_DATA_DIR/supported-releases`, else exits 3.
  - `safyre_enable_repos`: runs `dnf copr enable -y $SAFYRE_COPR`, `flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo`, writes `/etc/yum.repos.d/vscode.repo` (Microsoft's published repo definition) and imports Microsoft's key.
  - `safyre_install_packages`: runs `dnf install -y safyre-desktop code`, plus `ghostty` / `vivaldi-stable` only if `docs/availability.md` confirmed an aarch64 package and its repo (add the repo the same way as VS Code's).
  - `safyre_install_flatpaks`: runs `flatpak install -y --noninteractive flathub <id>` for each line of `flatpaks.list` (the Task 2-confirmed IDs).
  - `safyre_switch_dm`: if `$SAFYRE_STATE_DIR/previous-dm` is absent, writes the basename of `readlink /etc/systemd/system/display-manager.service` to it, or `none` if the link is missing. Then disables that unit (unless `none` or already `greetd.service`) and runs `systemctl enable greetd.service`.
  - `safyre_set_plymouth`: if `$SAFYRE_STATE_DIR/previous-plymouth` is absent, writes `plymouth-set-default-theme` output to it. Then runs `plymouth-set-default-theme -R safyre`.
- `install.sh` calls, in order: `require_not_root`, `detect_platform`, `require_supported_release`, `enable_repos`, `install_packages`, `install_flatpaks`, `switch_dm`, `set_plymouth`. It runs with `set -euo pipefail`, so any failing step stops the script. A trap logs `FAILED at step <name>` and prints the log path. On success it prints a plain-words summary and "Reboot to start Safyre".

- [x] **Step 1:** write `install.bats`, using stubs and temp `SAFYRE_STATE_DIR`, `SAFYRE_LOG`, `SAFYRE_OS_RELEASE` and `SAFYRE_SUDO=`:
  - "happy path on asahi": the os-release fixture is the real Asahi one (`ID=fedora-asahi-remix`, `ID_LIKE=fedora`), the `uname -r` stub returns `7.x-402.asahi.fc<v>.aarch64+16k`, and the `readlink` stub returns `/usr/lib/systemd/system/plasmalogin.service`. Asserts dnf copr enable, `dnf install -y safyre-desktop code`, a flatpak install per list line, `systemctl disable plasmalogin.service`, `systemctl enable greetd.service` and `plymouth-set-default-theme -R safyre` are all called, and `previous-dm` contains `plasmalogin.service`.
  - **(Review Focus 1)** "second run keeps original previous-dm and previous-plymouth": run twice, where the second run's `readlink` stub returns `greetd.service`. `previous-dm` is still `plasmalogin.service` and `previous-plymouth` is still the first value.
  - **(Review Focus 2)** "no display manager recorded as none": the readlink stub exits 1. `previous-dm` is `none`, and `refute_called 'systemctl disable'`.
  - **(Review Focus 3)** "dnf failure stops before dm and plymouth": the dnf stub exits 1 on `install`. The script exits non-zero, there is `refute_called 'systemctl enable greetd.service'` and `refute_called 'plymouth-set-default-theme'`, and the log contains `FAILED at step install_packages`.
  - **(Review Focus 4)** "refuses root": `id` stub prints `0`. Exit 2, the message matches, and `refute_called 'dnf'`.
  - **(Review Focus 5)** "refuses unsupported": three cases, (a) `ID=debian` with `ID_LIKE=debian`, (b) a `VERSION_ID` not in the list, (c) `uname -m` returns `riscv64`. Each exits 3 with `refute_called 'dnf'`.
  - "x86_64 path": the os-release fixture has `ID=fedora` and no `ID_LIKE`, `uname -m` returns `x86_64`, and the `readlink` stub returns `/usr/lib/systemd/system/sddm.service`. The same calls as the happy path are made, with `systemctl disable sddm.service`. (This also proves the DM is never hard-coded.)
- [x] **Step 2:** `make test-scripts` → FAIL.
- [x] **Step 3:** implement `safyre.sh` and `install.sh` to the interface above.
- [x] **Step 4:** `make test-scripts` → PASS. `make lint` → clean.
- [x] **Step 5:** commit `feat: install.sh with idempotent, logged, reversible steps`.

### Task 10: `uninstall.sh`

**Files:**
- Modify: `scripts/lib/safyre.sh` (add the functions below)
- Create: `scripts/uninstall.sh`, `tests/scripts/uninstall.bats`

**Interfaces:**
- Consumes: the state files and variables from Task 9.
- Produces:
  - `safyre_restore_dm`: disables `greetd.service`, then enables the unit in `previous-dm`. If it is `none` or missing, it enables nothing and prints "No previous login screen was recorded. Install one with: sudo dnf install plasma-login-manager && sudo systemctl enable plasmalogin".
  - `safyre_restore_plymouth`: runs `plymouth-set-default-theme -R <previous>`, or `-R -r` (reset to default) if the file is missing.
  - `safyre_remove_packages`: runs `dnf remove -y safyre-desktop safyre-greeter safyre-session safyre-theme safyre-plymouth-theme safyre-branding` and `dnf copr remove -y $SAFYRE_COPR`.
  - `safyre_print_kept_apps`: prints each kept app with its removal command (VS Code + `/etc/yum.repos.d/vscode.repo`, each Flatpak, kitty, Blender, niri, greetd).
  - Removes `$SAFYRE_STATE_DIR` last.
- `uninstall.sh` order: `require_not_root`, `restore_dm`, `restore_plymouth`, `remove_packages`, `print_kept_apps`. It uses the same trap and log as install.

- [x] **Step 1:** write `uninstall.bats`:
  - "restores plasmalogin and theme": the state files contain `plasmalogin.service` and `bgrt`. Asserts `systemctl disable greetd.service`, `systemctl enable plasmalogin.service`, `plymouth-set-default-theme -R bgrt`, the dnf remove list, and the copr remove.
  - **(Review Focus 2)** "previous none": `refute_called 'systemctl enable'`, and the output contains the `plasma-login-manager` hint.
  - "missing previous-plymouth resets default": asserts `plymouth-set-default-theme -R -r`.
  - "never touches home": after the run, a fixture `$HOME/.config/marker` still exists, and no stubbed command received a path under `$HOME`.
  - "keeps apps": `refute_called 'dnf remove -y code'` and `refute_called 'flatpak uninstall'`, and the output lists `code`.
  - "install then uninstall then install works": the full cycle with stubs passes, and the second install records the restored DM again.
- [x] **Step 2:** `make test-scripts` → FAIL.
- [x] **Step 3:** implement.
- [x] **Step 4:** `make test-scripts` → PASS. `make lint` → clean.
- [x] **Step 5:** commit `feat: uninstall.sh restores login and boot screen, keeps apps`.

### Task 11: README and on-Mac acceptance

**Files:**
- Create: `README.md`
- Modify: `docs/superpowers/specs/2026-12-05-safyre-os-base-design.md` (append "Phase 1 result" with date and outcome only)

- [x] **Step 1:** write `README.md` in plain words. Cover:
  - what Safyre is ("a Linux-based OS built on Fedora");
  - the requirements;
  - how to install (`git clone`, `./scripts/install.sh`);
  - what install changes;
  - how to switch to Plasma at login;
  - how to uninstall;
  - apps that can't run on Linux arm64 and their replacements: Roblox and Studio, Voicemod, Muse Sounds, Safari and TestFlight (none); Zoom, ChatGPT and Claude (their websites);
  - recovery: if Safyre's session won't start, choose Plasma at login. If the login screen itself fails, press Ctrl+Alt+F3, log in, and run `./scripts/uninstall.sh`.
- [x] **Step 2:** acceptance on the Mac. Each check is run by the owner while Claude watches the output:
  1. `./scripts/install.sh` completes and prints the summary. The log has no `FAILED`.
  2. After a reboot, the Safyre splash shows (white page, drop, ripple).
  3. ReGreet shows the Safyre styling, with Safyre preselected and Plasma listed.
  4. Logging in to Safyre shows the wallpaper. Mod+Space opens fuzzel, Mod+Return opens kitty, and a notification (`notify-send test`) shows via mako. There is no bar.
  5. Firefox, VS Code, Element and the other installed apps open.
  6. Log out, log in to Plasma: Plasma looks stock. `ls ~/.config` shows no Safyre files.
  7. `./scripts/uninstall.sh`, then reboot: the stock splash and Plasma Login Manager return. Running `./scripts/install.sh` again works.
  8. `rpm -qa 'asahi*' 'kernel*' | sort | diff - ~/safyre-before.txt` shows no change apart from normal Fedora updates.
- [x] **Step 3:** record the result in the spec. Commit `docs: README and phase 1 acceptance`. Push. Trigger the COPR rebuild.
