# Identity swap + Plasma removal Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On the Mac, `install.sh` swaps Asahi's KDE identity for its plain `-basic`
one, prints exactly which packages go, asks y/N, and removes Plasma and its KDE
helpers; `uninstall.sh` puts stock Fedora Asahi Remix KDE back.

**Architecture:** All logic lives in `scripts/lib/safyre.sh` (bash, like every other
step) with two data files: `scripts/plasma-remove.list` (what we ask dnf to remove)
and `scripts/plasma-keep.list` (never removed; marked "user" so dnf's unused-package
sweep can't take them). The list shown to the owner is computed by dnf itself, as
the normal user, with `dnf do --store` (a stored, not run, transaction whose
`transaction.json` names every package), so what is shown is what is removed: the
real removal passes that exact list with `--no-autoremove`. Packaging takes over
the two jobs the KDE identity did (systemd preset, `protected.d`) and drops the
last KDE leftovers (polkit-kde, niri's KDE agent, the geoclue demo agent under
meniscus). A container target performs the real swap + removal + restore on a
throwaway Asahi KDE install.

**Tech Stack:** bash + bats (stubs in `tests/helpers/stubs.bash`), dnf5 5.4
(`do`, `swap`, `--store`, `mark`, `group remove --no-packages`), python3 (reads
`transaction.json`), RPM specs, podman (Fedora 45 aarch64 container), COPR.

**Spec:** `~/safyre-os/docs/superpowers/specs/2026-12-09-safyre-standalone-design.md`
(§7.6 Identity + Plasma removal; §4 anti-goals; §5 facts).

## Global Constraints

- Repo: `~/safyre-os` only, branch `standalone-removal`. **meniscus is not changed**
  (decided below). Nothing is pushed or built on COPR without the controller's OK.
- Gate before every commit: `make lint`, `bats tests/scripts`, `make clean && make
  test-packages` (check `git status` for `??` first: test-packages copies untracked
  files). Task 6 onward also `make test-removal` (slow: downloads Plasma once into
  the `safyre-dnf-cache` volume).
- Ships last: only after keyring + polkit agent, Updates, Screenshots and Greeter are
  live-tested by the owner. The removal step refuses to run while any is missing.
- **Mac only:** runs only when the platform is `asahi` AND
  `fedora-asahi-remix-release-identity-kde-desktop` (or, on a re-run, `-basic` with
  KDE packages still present) is installed. x86_64 and other Asahi editions: skipped
  with one log line, everything else as today.
- Identity = `fedora-asahi-remix-release-identity-basic` **at exactly the installed
  `fedora-asahi-remix-release-common` version-release** (`rpm -q --qf
  '%{VERSION}-%{RELEASE}' fedora-asahi-remix-release-common`, today `45-0.17`).
  Never let dnf pick: unpinned, dnf5 picks `-basic-45-0.16` and downgrades
  `-common` and `-kde-desktop` to 0.16 (seen in a dry run 2026-12-09).
- The owner sees the full list and answers y/N before anything changes (the swap
  included). Default N; empty input or no terminal = N.
- Nothing under `$HOME` is read, written or deleted (KDE config, Akonadi data,
  `~/.local/share/kwalletd` stay).
- Never run from inside a Plasma session (`$XDG_CURRENT_DESKTOP` contains `KDE`).
- Copy is plain English, sentence case.
- Lockstep six (session, theme, branding, plymouth-theme, desktop, greeter) share
  Version-Release (`tests/scripts/lockstep.bats`). Bump all six once, in Task 1, to
  the next free Release (9 if nothing shipped after 8; if Greeter/Updates shipped a
  bump first, the number after theirs).
- Live removal on the Mac is the owner's step (they answer y/N). No task runs the
  real install/removal on the Mac; Mac-side research is `--assumeno` / `--store`
  into a temp dir only.

## Decisions taken here (owner may overrule)

- **meniscus's KDE agent fallback stays.** `POLKIT_AGENTS` only starts agents
  whose file exists; after removal `/usr/libexec/kf6/polkit-kde-authentication-agent-1`
  is gone, so it is never tried. On a PC with Plasma it is still a working fallback.
  No meniscus change.
- **niri gets Safyre's agent** (a plain window there; no prompt rules in niri).
- **Removed though not in the spec's list:** NeoChat (needs kunifiedpush's library),
  the abrt crash-reporting stack (abrt-desktop pulls the problems applet), Kleopatra
  and the whole KDE PIM set (KMail, Kontact, KOrganizer, Akregator, KAddressBook).
  Their data in `$HOME` stays.
- **Kept (keep list):** the KDE apps Safyre has no replacement for (Okular,
  Gwenview, Ark, KCalc, KWrite, Filelight, KFind, KCharSelect, Dragon, KolourPaint,
  Skanpage, KRDC, KMahjongg, KMines, KPat, Krusader, KTorrent, KEditBookmarks, KMouth,
  Qrca, digiKam, K3b, Kamera, Kamoso, Elisa) + their look (plasma-breeze,
  breeze-icon-theme); KWalletManager (the old wallet in `~/.local/share/kwalletd`
  holds a few entries; this keeps a way to read them); Plasma Vault's tools
  (gocryptfs, cryfs, fuse-encfs: vaults in `$HOME` stay openable); VPN plugins;
  system tools dnf would otherwise sweep as "unused" (openssl, nss-tools, fonts,
  tuned/tuned-ppd, bolt, ddcutil, kernel-tools, …).
- **geoclue2 stays** (system location service); only its demo agent is kept from
  starting under meniscus, by a systemd user drop-in.
- Safyre's own needs become `Requires:` so no sweep can take them: `ppd-service`
  (tuned-ppd; Settings → Power reads `net.hadess.PowerProfiles`), `qt6-qtwayland`
  (Qt apps native on Wayland), `xdg-user-dirs` (`~/Pictures/Screenshots`).

## Computed lists (Mac, 2026-12-09)

Computed on the owner's Mac (Fedora Asahi Remix 45 KDE, groups kde-desktop,
kde-apps, kde-media, kde-pim installed) with the lists below, using
`dnf -y --setopt=protected_packages= do --store=<tmp> --action=remove <remove list>
--action=install fedora-asahi-remix-release-identity-basic-45-0.17 <keep list>`
as the normal user (stores, changes nothing). Result: **1 install
(identity-basic), 298 removals, ~1 GiB freed, no downgrades.** `polkit-kde` had to
be left out of that run because today's safyre-session still requires it (with it
in, dnf downgrades all six Safyre packages to 0.1.0-4 — Task 2 fixes this, and
Task 3 refuses any transaction with a downgrade); after Task 2 the count is 299.

**`scripts/plasma-remove.list`** (asked for; only the installed ones are passed):

```
# Plasma itself and its login screen
plasma-desktop plasma-workspace plasma-workspace-wallpapers plasma-login-manager
kcm-plasmalogin kde-settings-plasmalogin plasma-setup plasma-welcome plasma-desktop-doc
kwin kscreen kscreenlocker kmenuedit khelpcenter kinfocenter plasma-systemmonitor
kdeplasma-addons aurorae bluedevil plasma-pa plasma-vault plasma-disks plasma-drkonqi
plasma-thunderbolt plasma-print-manager plasma-nm plasma-nm-l2tp plasma-nm-openconnect
plasma-nm-openswan plasma-nm-openvpn plasma-nm-pptp kde-gtk-config kde-settings-pulseaudio
kde-inotify-survey kdebugsettings kjournald colord-kde flatpak-kcm kde-partitionmanager
kaccounts-providers signon-kwallet-extension pam-kwallet ksshaskpass kio-admin kio-gdrive
audiocd-kio kdnssd krdp krfb kdenetwork-filesharing
# Replaced by Safyre: Discover, Spectacle, Dolphin, Konsole, the password prompt
plasma-discover plasma-discover-notifier spectacle dolphin konsole polkit-kde
# Background helpers that ran under meniscus
kde-connect kdeconnectd kf6-baloo-file powerdevil xwaylandvideobridge kunifiedpush
neochat abrt-desktop abrt-gui
# Akonadi and KDE PIM
akonadi-server akonadi-server-mysql akonadi-calendar kmail kontact korganizer
akregator kaddressbook kleopatra
# The KDE identity (swapped for -basic first)
fedora-asahi-remix-release-identity-kde-desktop
```

(One name per line in the real file; grouped here for reading.)

**`scripts/plasma-keep.list`** (marked "user" if installed; any of these in the
computed list = refuse):

```
okular gwenview ark kcalc kwrite filelight kfind kcharselect dragon kolourpaint
skanpage krdc kmahjongg kmines kpat krusader ktorrent keditbookmarks kmouth qrca
digikam k3b kamera kamoso elisa-player plasma-breeze breeze-icon-theme kwalletmanager5
PackageKit PackageKit-command-not-found qt6-qtwayland xdg-user-dirs tuned tuned-ppd
bolt uresourced udev-hid-bpf udev-hid-bpf-stable redhat-systemd-presets-desktop
google-noto-sans-fonts google-noto-sans-mono-fonts google-noto-serif-fonts
source-foundry-hack-fonts openssl nss-tools kernel-tools kexec-tools lm_sensors hdparm
i2c-tools ddcutil dmidecode lsb_release xorg-x11-xauth fuse-sshfs gnupg2-scdaemon
gnupg2-smime NetworkManager-l2tp NetworkManager-libreswan NetworkManager-openconnect
NetworkManager-openvpn NetworkManager-pptp bluez-obexd gocryptfs cryfs fuse-encfs
```

Without the keep list, dnf's sweep also took openssl, the Noto fonts, tuned-ppd
(Settings → Power), qt6-qtwayland, xdg-user-dirs, VPN plugins and
`redhat-systemd-presets-desktop` (the swap alone drops that one).

Swept as unused on the Mac (besides the list above): the kf6/Akonadi/KDE PIM
libraries, MariaDB (Akonadi's database), libreport/abrt addons, Discover backends,
xdg-desktop-portal-kde, plasma-integration, kde-settings, KDE wallpapers,
breeze-cursor-theme (Safyre uses Adwaita), a few X11 tools (xrdb, xhost, xmodmap,
xorg-x11-xinit) and diagnostics (vulkan-tools, wayland-utils, libva-utils).

Autostarts seen running under meniscus and how each goes: kdeconnectd
(kdeconnectd removed), kalendarac → Akonadi + MySQL (akonadi-calendar removed),
kunifiedpush-distributor (user unit in `graphical-session.target.wants`; kunifiedpush
removed), xwaylandvideobridge (removed), problems applet (abrt-gui removed), geoclue
demo agent (geoclue2 kept; drop-in, Task 2). Left after removal in
`/etc/xdg/autostart` without `OnlyShowIn`: geoclue (handled), spice-vdagent and
xdg-user-dirs (`X-systemd-skip`), vmware-user (VMware only).

## Review Focus

1. **Run from Plasma** (owner in a Plasma session, Konsole): refuse before the
   dry run with "Log in to Safyre first, then run install.sh again." (Task 4 test.)
2. **Old safyre-session still requires polkit-kde, or `-basic` at the common's
   version is missing from the repo**: the stored transaction contains a Downgrade /
   other non-Remove action → refuse, change nothing. (Task 3 test.)
3. **No terminal or just Enter at the prompt**: treated as N; no `dnf mark/swap/
   remove`, install still finishes and says Plasma is still installed. (Task 4 test.)
4. **Uninstall after a removal**: Plasma and its login manager are back *before*
   `systemctl enable plasmalogin.service`, and `/etc/dnf/protected.d/safyre.conf`
   is deleted before `dnf remove safyre-desktop …` (else dnf refuses: protected).
   (Task 5 tests + Task 6 real run.)
5. **Re-run on an already-converted Mac**: `-basic` installed, nothing from the
   remove list installed → "Plasma is already removed", no dnf calls; some KDE
   package reinstalled since → shown and asked again, no second swap. (Task 4 test.)

---

### Task 1: Safyre keeps greetd and protects itself (safyre-desktop)

**Files:**
- Create: `config/system/70-safyre.preset`, `config/system/safyre-protected.conf`
- Modify: `packages/safyre-desktop/safyre-desktop.spec` (BuildRequires
  `systemd-rpm-macros`, %install, %files, %description line, changelog), the other
  five lockstep specs (Release bump + changelog line "Rebuilt in step with
  safyre-desktop (Plasma removal groundwork).")
- Test: `tests/package/meta.bats`

**Interfaces:**
- Produces: `/usr/lib/systemd/system-preset/70-safyre.preset` and
  `/etc/dnf/protected.d/safyre.conf`, both owned by safyre-desktop. Task 5 deletes
  the latter before removing Safyre.

Preset content (70 sorts before Fedora's `85-display-manager.preset`, which enables
`plasmalogin.service`; greetd is otherwise caught by `99-default-disable`):

```
# Safyre: the login screen is greetd; Plasma Login Manager stays off.
enable greetd.service
disable plasmalogin.service
```

`safyre-protected.conf`: three lines `safyre-desktop`, `meniscus`, `regreet`.

- [ ] **Step 1: Write failing tests** in `tests/package/meta.bats`

```bash
@test "a preset keeps greetd on and Plasma Login Manager off" {
  f=/usr/lib/systemd/system-preset/70-safyre.preset
  rpm -qf "$f" | grep -q '^safyre-desktop-'
  grep -qx 'enable greetd.service' "$f"
  grep -qx 'disable plasmalogin.service' "$f"
  systemctl preset greetd.service
  run systemctl is-enabled greetd.service
  systemctl disable greetd.service   # leave the container as greeter.bats expects
  [ "$output" = enabled ]
}

@test "dnf refuses to remove Safyre by accident" {
  [ "$(sort /etc/dnf/protected.d/safyre.conf)" = "$(printf '%s\n' meniscus regreet safyre-desktop)" ]
  run dnf --assumeno remove meniscus
  [[ "$output" == *protected* ]]
}
```

- [ ] **Step 2: Run** `make clean && make test-packages`. Expected: both FAIL.
- [ ] **Step 3: Implement**: install with `install -Dpm 0644` to `%{_presetdir}/70-safyre.preset`
  and `%{_sysconfdir}/dnf/protected.d/safyre.conf`; list both in %files (plain, not
  %config). Description gains: "It also keeps the login screen (greetd) switched on
  after system presets are applied, and stops dnf from removing Safyre by accident
  (uninstall.sh lifts that)." Bump the six lockstep Releases; changelog
  "Keeps greetd on, Plasma Login Manager off, and protects Safyre from removal."
- [ ] **Step 4: Run** the gate. Expected: all pass (greeter.bats "package does not
  enable greetd" still passes: greetd is installed before safyre-desktop).
- [ ] **Step 5: Commit** "safyre-desktop: preset for greetd, protect Safyre in dnf".

### Task 2: Session leftovers (safyre-session)

**Files:**
- Create: `config/session/geoclue-agent-safyre.conf`
- Modify: `packages/safyre-session/safyre-session.spec` (drop `Requires: polkit-kde`
  and its comment line about KDE; add `Requires: ppd-service`, `qt6-qtwayland`,
  `xdg-user-dirs` each with a one-line reason; %install/%files for the drop-in;
  changelog under the Release from Task 1), `config/niri/config.kdl:60-61`
- Test: `tests/package/session.bats` (replace the test at lines 40-46, add two)

Drop-in, installed to
`%{_userunitdir}/app-geoclue\x2ddemo\x2dagent@autostart.service.d/safyre.conf`
(the unit systemd's xdg-autostart generator makes from
`/etc/xdg/autostart/geoclue-demo-agent.desktop`; in %files use the glob
`%{_userunitdir}/app-geoclue*demo*agent@autostart.service.d/`):

```
# Safyre: the geoclue demo agent doesn't start under meniscus.
[Unit]
ConditionEnvironment=!XDG_CURRENT_DESKTOP=meniscus
```

- [ ] **Step 1: Write failing tests**

```bash
@test "a polkit agent starts with the session (pkexec asks for the password)" {
  grep -q 'spawn-at-startup "/usr/libexec/safyre-polkit-agent"' /usr/share/safyre/niri/config.kdl
  ! grep -q 'polkit-kde' /usr/share/safyre/niri/config.kdl
  ! rpm -q --requires safyre-session | grep -qx polkit-kde
  rpm -q --requires safyre-session | grep -q '^safyre-settings >= 0.1.0-0.4'
  [ -x /usr/libexec/safyre-polkit-agent ]
}

@test "the geoclue demo agent doesn't start under meniscus" {
  f='/usr/lib/systemd/user/app-geoclue\x2ddemo\x2dagent@autostart.service.d/safyre.conf'
  grep -qx 'ConditionEnvironment=!XDG_CURRENT_DESKTOP=meniscus' "$f"
}

@test "what Safyre uses can't be swept away as unused" {
  for r in ppd-service qt6-qtwayland xdg-user-dirs; do
    rpm -q --requires safyre-session | grep -qx "$r" || { echo "missing $r"; false; }
  done
}
```

- [ ] **Step 2: Run** `make clean && make test-packages`. Expected: the three FAIL.
- [ ] **Step 3: Implement** as listed. niri line 60-61 becomes
  `// The password window for pkexec: Safyre's own.` +
  `spawn-at-startup "/usr/libexec/safyre-polkit-agent"`. Changelog: "The password
  prompt is Safyre's in niri too; polkit-kde is no longer needed. The geoclue demo
  agent no longer starts under meniscus."
- [ ] **Step 4: Run** the gate. Expected: all pass.
- [ ] **Step 5: Commit** "safyre-session: no more KDE password prompt or geoclue agent".

### Task 3: Work out the removal (scripts/lib)

**Files:**
- Create: `scripts/plasma-remove.list`, `scripts/plasma-keep.list` (contents above;
  one name per line, `#` comments, like `flatpaks.list`)
- Modify: `scripts/lib/safyre.sh` (new section "---- Plasma removal ----"; add
  `SAFYRE_REMOVED_LIST` to the header's variable list)
- Test: `tests/scripts/plasma.bats` (new; sources the lib, stubs like install.bats)

**Interfaces:**
- Produces (all in `scripts/lib/safyre.sh`):
  - `: "${SAFYRE_REMOVED_LIST:=$SAFYRE_STATE_DIR/removed-packages}"` — names removed,
    one per line; written before removing, read by uninstall.
  - `SAFYRE_IDENTITY_KDE=fedora-asahi-remix-release-identity-kde-desktop`,
    `SAFYRE_IDENTITY_BASIC=fedora-asahi-remix-release-identity-basic`
  - `safyre_release_vr` → prints `rpm -q --qf '%{VERSION}-%{RELEASE}' fedora-asahi-remix-release-common`.
  - `safyre_plasma_edition` → prints `kde` (identity-kde-desktop installed),
    `basic` (identity-basic installed), else `other`.
  - `safyre_installed_from <list-file>` → prints the names in the file (comments and
    blanks skipped) that `rpm -q --quiet` finds installed, one per line.
  - `safyre_missing_replacements` → prints one plain-English line per missing piece,
    nothing if all present. Checks, in order:
    - `rpm -qf --quiet /usr/libexec/safyre-polkit-agent` → "Safyre's password prompt (safyre-polkit-agent)"
    - `rpm -q --quiet gnome-keyring gnome-keyring-pam` → "saved passwords (gnome-keyring)"
    - `rpm -q --quiet PackageKit && safyre-settings --page updates --help >/dev/null 2>&1`
      → "Settings → Updates" (`--page` exits 2 for an unknown page before `--help`)
    - `meniscus --list-bindings 2>/dev/null | grep -q '^Print'` → "screenshots (the Print key in meniscus)"
    - `safyre-greeter --check >/dev/null 2>&1` → "the login screen's fallback (safyre-greeter --check)"
    - `! rpm -q --requires safyre-session | grep -qx polkit-kde` → "an up-to-date safyre-session (run install.sh after updating)"
  - `safyre_plasma_plan <dir>` → return 0 and write `<dir>/remove` (sorted names
    dnf would remove) and `<dir>/keep` (installed keep-list names); return 1 with a
    message on stderr if the transaction is not removal-only. Runs **as the user,
    not through `safyre_root`**:
    `dnf -y -q --setopt=protected_packages= do --store="$dir/tx" --action=remove <installed remove-list> --action=install "$SAFYRE_IDENTITY_BASIC-$(safyre_release_vr)" <installed keep-list>`
    then `python3 -I` reads `$dir/tx/transaction.json` (`{"rpms":[{"nevra","action",…}]}`;
    name = `nevra.rsplit('-', 2)[0]`). Allowed actions: `Remove`, `Install` of
    `$SAFYRE_IDENTITY_BASIC` only, `Reason Change`. Anything else, or any removed name
    in the keep list or matching `safyre-* meniscus regreet greetd cage gnome-keyring*
    PackageKit* NetworkManager polkit sudo systemd systemd-* dnf5* kernel*`, →
    return 1 naming them. (`protected_packages=` is cleared for this stored dry run
    only: before the swap the KDE identity protects plasma-desktop. The real
    removal runs with protection on.)

- [ ] **Step 1: Write failing tests** in `tests/scripts/plasma.bats`. Setup: `load
  ../helpers/stubs; stubs_init; SAFYRE_SUDO=`, temp `SAFYRE_STATE_DIR`,
  `SAFYRE_DATA_DIR` holding small lists (remove: `plasma-desktop konsole
  fedora-asahi-remix-release-identity-kde-desktop`; keep: `okular`); an `rpm`
  stub_script that answers `-q --qf … release-common` with `45-0.17` and `-q
  --quiet <name>` from a `$INSTALLED` space-separated variable; a `dnf` stub_script
  that, when an argument starts with `--store=`, writes `$FAKE_TX` (JSON text set by
  the test) to `<that dir>/transaction.json`.

```bash
@test "the edition is told by the identity package" { # INSTALLED with -kde-desktop → kde; with -basic → basic; neither → other
}

@test "the plan pins -basic to the installed release and lists what dnf removes" {
  INSTALLED="plasma-desktop konsole okular fedora-asahi-remix-release-identity-kde-desktop"
  FAKE_TX='{"rpms":[{"nevra":"fedora-asahi-remix-release-identity-basic-45-0.17.noarch","action":"Install"},
    {"nevra":"plasma-desktop-6.8.4-1.fc45.aarch64","action":"Remove"},
    {"nevra":"konsole-26.08.3-1.fc45.aarch64","action":"Remove"},
    {"nevra":"kf6-kded-6.32.0-1.fc45.aarch64","action":"Remove"}],"version":"1.0"}'
  safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  assert_called 'dnf -y -q --setopt=protected_packages= do'
  grep -q -- '--action=install fedora-asahi-remix-release-identity-basic-45-0.17 okular' "$STUB_LOG"
  [ "$(cat "$BATS_TEST_TMPDIR/p/remove")" = "$(printf '%s\n' kf6-kded konsole plasma-desktop)" ]
  [ "$(cat "$BATS_TEST_TMPDIR/p/keep")" = okular ]
}

@test "a downgrade or upgrade in the transaction refuses" {
  # FAKE_TX with {"nevra":"safyre-session-0.1.0-4.fc45.noarch","action":"Downgrade"} → status 1, output names safyre-session
}

@test "a kept or Safyre package in the removal refuses" {
  # Remove okular → status 1 "okular"; Remove meniscus → status 1 "meniscus"
}

@test "missing replacements are named; none missing prints nothing" {
  # stubs: safyre-settings (exit 2 for --page updates), meniscus (prints "Print\tTake a screenshot…"),
  # safyre-greeter (exit 0); output == "Settings → Updates"; then all present → output empty
}
```

- [ ] **Step 2: Run** `bats tests/scripts/plasma.bats`. Expected: FAIL (functions missing).
- [ ] **Step 3: Implement** the functions and the two list files.
- [ ] **Step 4: Run** the gate. Expected: all pass.
- [ ] **Step 5: Commit** "install: work out exactly what removing Plasma takes".

### Task 4: The removal step in install.sh

**Files:**
- Modify: `scripts/lib/safyre.sh` (`safyre_remove_plasma`, `safyre_install_summary`),
  `scripts/install.sh` (header step 8; call `safyre_remove_plasma "$platform"` after
  `safyre_set_plymouth`), `README.md` ("Switching to Plasma" → "If the Safyre
  session won't start": pick "Safyre (Niri)", or a text login with Ctrl+Alt+F2;
  line 15 and 77-78 say Plasma is removed on the Mac and uninstall.sh brings it back)
- Test: `tests/scripts/plasma.bats`, `tests/scripts/install.bats` (setup's `rpm`
  stub must report neither identity installed, so existing tests skip the step)

**Interfaces:**
- Consumes: Task 3 functions.
- Produces: `safyre_remove_plasma <platform>`; after a removal,
  `$SAFYRE_REMOVED_LIST` exists (Task 5 relies on it).

Flow of `safyre_remove_plasma` (`safyre_step remove_plasma` only once it is about to
change something; until then it changes nothing):
1. platform ≠ `asahi` → log "Plasma removal is for the Mac only; skipped", return 0.
2. edition `other` → log "not the KDE edition; nothing to remove", return 0.
   Edition `basic` and no remove-list package installed → print/log "Plasma is
   already removed.", return 0.
3. `$XDG_CURRENT_DESKTOP` contains `KDE` → print "Log in to Safyre first, then run
   install.sh again." exit 4.
4. `safyre_missing_replacements` non-empty → print "Plasma stays installed until
   these are in place:" + the lines, exit 4. Nothing changed.
5. `safyre_plasma_plan` into `mktemp -d` (removed on return); failure → exit 4.
6. Print: "Removing Plasma. These N packages will be removed:" then the names
   wrapped to 78 columns (`paste -sd' ' | fold -s -w 78`); "These stay: <keep
   names>"; "The system identity changes from Fedora Asahi Remix KDE to plain Fedora
   Asahi Remix. Your home folder is not touched. uninstall.sh puts Plasma back."
   Log the full list.
7. `read -r -p "Remove Plasma now? [y/N] " answer || answer=` — only `y`/`Y`/`yes`
   continues; else log "Plasma removal declined", return 0.
8. As root: write the list to `$SAFYRE_REMOVED_LIST`; `dnf mark user <keep>` (if any);
   if edition `kde`: `dnf swap -y $SAFYRE_IDENTITY_KDE $SAFYRE_IDENTITY_BASIC-<vr>`;
   `dnf group remove -y --no-packages kde-desktop kde-pim`; `dnf remove -y
   --no-autoremove <list without the KDE identity>`; log "Plasma removed (N packages)".

- [ ] **Step 1: Write failing tests** in `tests/scripts/plasma.bats` (stubs as Task 3;
  `XDG_CURRENT_DESKTOP=meniscus`; replacements present; HOME marker file as in
  uninstall.bats)

```bash
@test "x86_64 skips the removal entirely" { # run safyre_remove_plasma x86_64 → 0; refute_called 'dnf'
}

@test "y swaps the identity, then removes exactly the shown list" {
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 0 ]
  [[ "$output" == *"These 3 packages will be removed"* ]]
  assert_call_order 'dnf mark user okular' 'dnf swap -y fedora-asahi-remix-release-identity-kde-desktop fedora-asahi-remix-release-identity-basic-45-0.17'
  assert_call_order 'dnf swap -y' 'dnf group remove -y --no-packages kde-desktop kde-pim'
  assert_called 'dnf remove -y --no-autoremove kf6-kded konsole plasma-desktop'
  [ "$(cat "$SAFYRE_STATE_DIR/removed-packages")" = "$(printf '%s\n' kf6-kded konsole plasma-desktop)" ]
  [ "$(cat "$HOME/.config/marker")" = marker ]
}

@test "N, Enter or no terminal changes nothing" { # inputs "n", "", </dev/null → 0; refute_called 'dnf swap'; refute_called 'dnf remove'; refute_called 'dnf mark'
}

@test "missing replacements refuse before anything is asked" { # no safyre-greeter stub → status 4, output names it, refute_called 'dnf -y -q'
}

@test "refuses from inside Plasma" { # XDG_CURRENT_DESKTOP=KDE → status 4 "Log in to Safyre first"; no dnf calls
}

@test "re-run: already removed does nothing; a returned KDE package is asked again without a second swap" {
  # INSTALLED with -basic only → output "Plasma is already removed", refute_called 'dnf'
  # INSTALLED with -basic + konsole, answer y → refute_called 'dnf swap'; assert_called 'dnf remove -y --no-autoremove'
}
```

  In `install.bats` add: "happy path on asahi" stays green with the edition `other`;
  new test "install on the Mac ends with the removal step" (edition `kde`, answer
  `n`): `assert_call_order 'plymouth-set-default-theme -R safyre' 'dnf -y -q
  --setopt=protected_packages= do'` and the summary says "Plasma is still installed".
- [ ] **Step 2: Run** `bats tests/scripts`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement** the flow; summary line: with `$SAFYRE_REMOVED_LIST` →
  "Plasma was removed (N packages). uninstall.sh puts it back."; else the current
  "Plasma is still installed: pick it on the login screen if you need it."
- [ ] **Step 4: Run** the gate. Expected: all pass.
- [ ] **Step 5: Commit** "install: remove Plasma on the Mac, after showing the list".

### Task 5: uninstall.sh brings Plasma back

**Files:**
- Modify: `scripts/lib/safyre.sh` (`safyre_restore_plasma`; `safyre_remove_packages`
  deletes `/etc/dnf/protected.d/safyre.conf` first; `safyre_remove_state` also
  removes `$SAFYRE_REMOVED_LIST`), `scripts/uninstall.sh` (header step list; call
  `safyre_restore_plasma` first, before `safyre_restore_dm`)
- Test: `tests/scripts/uninstall.bats`

**Interfaces:**
- Consumes: `$SAFYRE_REMOVED_LIST` (Task 4), `SAFYRE_IDENTITY_*`, `safyre_release_vr`.
- Produces: `safyre_restore_plasma`; variable `SAFYRE_PROTECTED_CONF`
  (default `/etc/dnf/protected.d/safyre.conf`, overridable for tests).

`safyre_restore_plasma`: no `$SAFYRE_REMOVED_LIST` → return 0 silently. Else
(`safyre_step restore_plasma`): if `-basic` installed, `dnf swap -y
$SAFYRE_IDENTITY_BASIC $SAFYRE_IDENTITY_KDE-<vr>`; `dnf group install -y
--skip-unavailable kde-desktop kde-pim`; `dnf install -y --skip-unavailable <list
minus the KDE identity>`; then `rpm -q --quiet plasma-desktop plasma-login-manager`
or fail the step. Log "Plasma is back".

- [ ] **Step 1: Write failing tests**

```bash
@test "after a removal, Plasma comes back before its login screen is switched on" {
  printf '%s\n' konsole plasma-desktop >"$SAFYRE_STATE_DIR/removed-packages"
  # rpm stub: -basic installed, release-common 45-0.17
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  assert_call_order 'dnf swap -y fedora-asahi-remix-release-identity-basic fedora-asahi-remix-release-identity-kde-desktop-45-0.17' 'dnf group install -y --skip-unavailable kde-desktop kde-pim'
  assert_call_order 'dnf group install -y' 'dnf install -y --skip-unavailable konsole plasma-desktop'
  assert_call_order 'dnf install -y --skip-unavailable' 'systemctl enable plasmalogin.service'
  [ ! -e "$SAFYRE_STATE_DIR/removed-packages" ]
}

@test "without a removal, nothing about Plasma is touched" { # refute_called 'dnf swap'; refute_called 'dnf group install'
}

@test "Safyre's dnf protection is lifted before Safyre is removed" {
  # SAFYRE_PROTECTED_CONF=$BATS_TEST_TMPDIR/safyre.conf (exists); after run: gone, and
  # it was deleted before "$REMOVE" ran (dnf stub records `test -e` result into the log)
}
```

- [ ] **Step 2: Run** `bats tests/scripts/uninstall.bats`. Expected: FAIL.
- [ ] **Step 3: Implement** as described.
- [ ] **Step 4: Run** the gate. Expected: all pass.
- [ ] **Step 5: Commit** "uninstall: put Plasma and the KDE identity back".

### Task 6: The real transactions in a container (`make test-removal`)

**Files:**
- Modify: `tests/in-container.sh` (optional first argument `removal`),
  `Makefile` (target `test-removal`; help line)
- Create: `tests/removal/removal.bats`

**Interfaces:**
- Consumes: Tasks 1-5 (lib functions called directly, as root, `SAFYRE_SUDO=`).

`make test-removal` = the `test-packages` podman line with `/src/tests/in-container.sh
removal`; on a non-aarch64 host it prints "test-removal needs an aarch64 host (Asahi
packages)" and exits 0. In `removal` mode, `in-container.sh`, before building:
`dnf_install 'dnf5-command(copr)'`; `dnf copr enable -y @asahi/fedora-remix-branding`;
`dnf -y install --allowerasing fedora-asahi-remix-release-kde-desktop
fedora-asahi-remix-release-identity-kde-desktop`; `dnf -y
--setopt=install_weak_deps=False group install kde-desktop kde-pim`; after installing
the Safyre RPMs it runs `bats tests/removal` instead of `tests/package`.

- [ ] **Step 1: Write** `tests/removal/removal.bats`. Tests run in file order and
  share the container; the first sources the lib, overrides
  `safyre_missing_replacements() { :; }` (replacement checks are covered by bats)
  and runs `echo y | safyre_remove_plasma asahi` with `XDG_CURRENT_DESKTOP=` empty.

```bash
@test "the shown list is the Plasma desktop and nothing Safyre needs" {
  # from the log / removed-packages: contains plasma-desktop plasma-login-manager plasma-discover
  # spectacle dolphin konsole kdeconnectd akonadi-server kf6-baloo-file powerdevil polkit-kde
  # xwaylandvideobridge; contains none of safyre-desktop meniscus regreet greetd gnome-keyring
  # PackageKit tuned-ppd qt6-qtwayland NetworkManager geoclue2 systemd sudo dnf5
}
@test "Plasma is gone and Safyre is intact" {
  ! rpm -q plasma-desktop; ! rpm -q plasma-login-manager; ! rpm -q polkit-kde
  rpm -q fedora-asahi-remix-release-identity-basic safyre-desktop meniscus regreet greetd
  ! ls /etc/xdg/autostart | grep -E 'kdeconnect|kalendarac|kunifiedpush|xwaylandvideobridge|problems'
  [ ! -e /usr/share/wayland-sessions/plasma.desktop ]
}
@test "dnf still works: release 45, upgrade resolves, Safyre protected" {
  [ "$(rpm -E %fedora)" = 45 ]; grep -qx 'VERSION_ID=45' /usr/lib/os-release
  run dnf --assumeno upgrade; [[ "$output" != *"Failed to resolve"* ]]
  run dnf --assumeno remove meniscus; [[ "$output" == *protected* ]]
}
@test "uninstall brings Plasma and the KDE identity back" {
  safyre_restore_plasma
  rpm -q plasma-desktop plasma-login-manager fedora-asahi-remix-release-identity-kde-desktop
  run dnf --assumeno upgrade; [[ "$output" != *"Failed to resolve"* ]]
}
@test "uninstall can then remove Safyre" { safyre_remove_packages; ! rpm -q safyre-desktop; }
```

  (`safyre_remove_packages` calls `dnf copr remove`; the container has no Safyre
  COPR — stub that one call by defining `dnf() { [ "$1" = copr ] || command dnf "$@"; }`
  in the test, or skip the COPR line when the repo isn't enabled. Implementer's
  choice; say which in the commit.)
- [ ] **Step 2: Run** `make clean && make test-removal`. Expected: PASS (first run
  is slow). If the Asahi COPR can't be swapped in from `fedora-release-container`,
  report the exact dnf error to the controller; do not weaken the assertions.
- [ ] **Step 3: Run** the full gate. Expected: all pass.
- [ ] **Step 4: Commit** "tests: Plasma removal and restore in a container".

### Task 7: Ship (controller only)

- [ ] Merge `standalone-removal` to main after the four earlier step-2 plans are
  shipped and owner-tested; rebase the lockstep Release if another plan bumped it.
- [ ] Push; COPR builds the six lockstep packages; all must succeed.
- [ ] Owner live step (hand-off text, not a task step): in the Safyre session,
  `sudo dnf upgrade --refresh`, then in kitty `./scripts/install.sh`; read the list
  (≈299 packages), answer y or N. After y and a reboot: log in on Safyre's login
  screen; `pkexec true`, Print, Settings → Updates and saved passwords still work;
  `systemctl --user list-units 'app-*'` shows no KDE/geoclue/abrt autostart;
  `sudo dnf upgrade --refresh` works; `cat /etc/os-release` says Fedora Linux Asahi
  Remix 45.
