# Safyre first-start setup: design

_2026-12-11. Owner decisions are marked **(owner)**; everything else is Claude's call and can be overruled._

## 1. Intent

A brand-new Safyre OS (from the Mac image or an ISO, later steps) boots with no user account. Something has to create one. Today that is KDE's `plasma-setup`, which Safyre removed, so a fresh Safyre currently has nothing.

The owner wants Safyre to feel like a high-quality, crafted product, **not like "another Linux distro" (owner)**. The first-start setup is the first thing anyone sees. It must be **super simple and straightforward, with little to no explaining, and take only a few seconds (owner)**. Help comes from a separate help app later **(owner)**, not from the setup screen.

This is step 1 of three. Step 2 is the ARM and Intel ISOs, and step 3 is the Asahi-installer Mac image **(owner: this order)**. Both of those depend on this.

## 2. Goals

- The first boot shows **one Safyre drop**: type a name and a password, press Enter, and you land on your desktop, already logged in. A few seconds end to end.
- It is drawn by **meniscus itself, as a setup mode beside its login screen (owner: approach 1)**. It is pixel-consistent with the login and lock screens: the same drop, ripple, type and motion.
- **Wi-Fi appears only when there is no internet.** It comes before the name drop, as nearby networks you tap.
- **Time zone is set automatically, by asking a location service once (owner: "ask once")**. The answer sets the clock and is never fetched again.
- **Keyboard follows the computer's layout everywhere (owner: in this project).** Setup, login, lock and the desktop all use the system keyboard layout set by the installer or image, so a password typed in setup is typed the same way at login. Settings changes the layout later.
- **Setup's few words are English for now (owner).** Translations come later for all of Safyre at once.
- It works on the Mac (Asahi), on PCs, and in virtual machines.

## 3. Non-goals

- No translations (English only for now, owner), no language picker, keyboard picker, privacy pages, tour, tips or welcome video.
- No second user, no guest account, no account from an online identity.
- No disk partitioning or installing. That belongs to the installer (step 2/3 designs).
- No help text. The help app comes later.
- No way to re-run setup on an installed system. Settings handles later changes.

## 4. Anti-goals (failure even if it works)

- It looks or feels like a Linux installer: busy forms, technical words ("username", "UID", "hostname", "wheel", "locale"), a wall of steps.
- It nags: password-strength meters, "are you sure?" dialogs, confirm-password fields.
- Someone is stuck on a fresh machine with no way to make an account, for example because meniscus failed.
- It opens a hole: anything other than first-boot setup can create accounts or run as root through it.
- Location is fetched more than once, or for anything but the clock.

## 5. Constraints and facts found

- meniscus already runs as the login screen under greetd. The command is `/usr/bin/safyre-greeter`, run as user `greetd` (`/usr/share/safyre/greetd/config.toml`). It starts `meniscus --greeter`, and falls back to ReGreet if meniscus never shows a frame or keeps crashing.
- The greeter code is `src/model/greeter/` (flow, look, users, sessions, protocol) and `src/shell/greeter/` (draw, ipc, pam, lock), about 3,900 lines. `users.rs` lists people from `/etc/passwd` using the `login.defs` UID range. Zero people is the setup trigger.
- The greeter starts sessions through the greetd protocol: `create_session` → answer the password prompt → `start_session`. Logging in straight after setup uses exactly this path with the password just typed. No autologin configuration is needed.
- The greeter runs as an unprivileged user (`greetd`). Creating an account, setting the time zone and joining Wi-Fi need root, so a separate privileged helper is required.
- Fedora runs a location service that Anaconda already uses: `https://geoip.fedoraproject.org/city`. It returns JSON with `time_zone` (checked 2026-12-11: `"America/Los_Angeles"`). It is Fedora's own, so it adds no new third party.
- Fedora Asahi images ship with no user and the root password locked (`passwd -d root; passwd -l root` in kiwi `config.sh`).
- safyre-settings already joins Wi-Fi via NetworkManager (`src/pages/wifi.rs`, `src/sys.rs`). That logic is a reference.
- meniscus has an offscreen backend with `--scene` and `--out` for screenshot tests.

## 6. Approaches considered

1. **Setup mode inside meniscus, with a small root helper (chosen, owner).** It is the same program as the login screen, so it looks right from the first frame, and there is one place to maintain. Cost: careful security work, because it runs before login and touches root.
2. **A separate fullscreen setup app** (like `plasma-setup`). Simpler, and separate from meniscus. Rejected: a second program imitating meniscus's look drifts, and the small differences are exactly what make it feel uncrafted.
3. **Reskin Fedora's `initial-setup` or GNOME/KDE setup.** Rejected: it always feels like another Linux distro, which is the core anti-goal.

## 7. Design

### 7.1 When setup shows

`meniscus --greeter` starts and reads users as today. **If there are no people accounts, it enters setup mode** instead of the login screen. If anyone exists (for example an installer already made an account), setup never shows. Lock mode (`meniscus --lock`) never enters setup.

### 7.2 What the person sees

The same white page, drop and type as the login screen.

**a) Wi-Fi (only if offline).** The helper reports NetworkManager connectivity. If it isn't `full`, nearby networks rise as small drops, strongest first, each showing only the network name and a lock mark if it's secured.

```
        ◯ Home-5G 🔒      ◯ Cafe       ◯ Neighbour 🔒
                         · · ·
                       not now
```

- Tap a network. A secured one turns into a password field, and Enter joins it.
- A wrong password shakes the drop (the same motion as a wrong login).
- On success the network drops away and the name drop rises.
- "not now" is a quiet text link that skips to the name drop. Setup must finish without internet.
- On a cable or in a VM the machine is already online, so this step never shows.

**b) The name drop.**

```
            ╭──────────────────────╮
          ╱                          ╲
         │          your name         │
         │   ────────────────────     │
         │          password          │
         │   ────────────────────  →  │
          ╲                          ╱
            ╰──────────────────────╯
```

- Two fields with placeholder words "your name" and "password". There is no other text.
- The password is typed once, with a show/hide eye.
- Enter in the name field moves to password. Enter in password, or the arrow, finishes.
- Rules: the name needs at least one letter, and the password must not be empty. Anything missing gives a small shake of that field, with no message.
- On finish the drop ripples (the login screen's success motion) and the desktop comes up already logged in.

**c) Power.** The login screen's power bead (sleep, restart, shut down) is present, so nobody is trapped.

### 7.3 What happens on finish

1. The greeter sends the helper: display name and password.
2. The helper creates the account:
   - **Account name:** made from the display name: the first word, lowercased, accents folded to ASCII, letters and digits only. "Joëlle Smith" becomes `joelle`. Empty after folding becomes `user`. If the name is taken or reserved, `2`, `3` and so on are appended.
   - The display name goes in the GECOS field.
   - It gets a home folder and is added to `wheel`, so the first person is the admin **(Claude's call)**.
   - The password is set without a quality check (anti-goal: no nagging) **(Claude's call)**.
3. The helper replies with the account name. The greeter runs the normal greetd login (`create_session(name)`, answer the prompt with the password, `start_session` with the default Safyre session) and the desktop appears.
4. The password lives only in memory for these calls. It is never logged (the greeter's existing rule) and never written anywhere except the password database by the system's own tools.

### 7.4 Time zone (ask once)

- As soon as the machine is online (at boot, or right after joining Wi-Fi), the helper makes **one** request to `https://geoip.fedoraproject.org/city`.
- It checks that `time_zone` exists under `/usr/share/zoneinfo`, then sets it with `timedatectl set-timezone`.
- It never retries after a success, and never again after setup.
- Offline the whole time, or the lookup fails: the time zone stays as the image set it (UTC). Settings changes it later. **(Claude's call: no extra step for this case.)**
- It runs in the background and never delays the name drop.

### 7.5 The root helper: `safyre-setup-helper`

- **Packaging:** a second small binary in the meniscus repo (shares the protocol types), installed as `/usr/libexec/safyre-setup-helper` **(Claude's call)**.
- **Started by:** a systemd socket (`safyre-setup.socket`, path under `/run/safyre/`) plus service, enabled by default.
- **Who it serves:** only clients whose peer credentials are the `greetd` user (`SO_PEERCRED`).
- **When it works at all:** only while there are **zero** people accounts (checked on every request). Once one exists, every request is refused and the service exits. There is no separate "setup done" flag: if the only account is later deleted, setup shows again rather than leaving a machine nobody can use **(Claude's call, from the builder check)**.
- **What it does:** a fixed, small set of requests: `status` (connectivity), `wifi-list`, `wifi-join(ssid, password)`, `create-account(display, password)`, plus the background time-zone lookup. Each one is validated. Nothing is passed through a shell: commands run with argument lists, and the password goes over stdin.
- The external tools it calls (`useradd`, `chpasswd`, `nmcli`, `timedatectl`, `curl` or a minimal HTTPS client) are left to the builder, as long as the rules above hold.

### 7.6 Fallbacks (never stuck)

- If the meniscus greeter fails in setup mode, `safyre-greeter` falls back as today, but ReGreet cannot create accounts. So when there are no people and meniscus failed, the wrapper runs a **plain text account prompt on the terminal** (name, password, typed once) that talks to the **same** `safyre-setup-helper`, then hands over to ReGreet, which can now log in **(Claude's call, from the builder check)**. No second way to get root is added: the wrapper runs as `greetd`, and Fedora's `initial-setup` isn't installed and would need root. The realistic failure is graphics, which this covers. If the helper itself is broken, setup is broken. Its small size and tests are what guard against that.
- If the helper fails to create the account, the name drop shakes and stays; details go to the journal (`journalctl -t safyre-setup`).

### 7.7 Testing

- Unit tests: account-name derivation (accents, empty, collisions, reserved names), setup trigger (zero vs. some users), the flow's state machine, and helper request validation.
- Offscreen screenshots of each screen (Wi-Fi list, name drop, wrong-field shake, finishing ripple) via `--scene`, shown to the owner for the look.
- A real end-to-end run in a VM on the owner's Mac (KVM under Asahi) on a fresh Fedora with Safyre installed and no people accounts. This becomes the standard check for the ISO work in step 2.
- The owner's Mac already has an account, so setup never shows there. Nothing changes for the owner's daily use.

### 7.8 Who ships what

- meniscus: setup mode plus `safyre-setup-helper` (new version).
- safyre-os: socket and service units, `/var/lib/safyre` handling, the `safyre-greeter` setup fallback, and package Requires.
- The images (steps 2–3) must not create a user and must not include `plasma-setup` or `initial-setup` as a service, so this screen runs. That's recorded here for those designs.

### 7.9 Keyboard layout (whole system)

- meniscus reads the system layout (what `localectl` reports: X11 layout/model/variant/options, written by installers to `/etc/X11/xorg.conf.d/00-keyboard.conf` and `/etc/vconsole.conf`).
- It uses that layout in setup mode, on the login screen and on the lock screen. Precedence: `/etc/safyre/greeter.toml` `[keyboard]` if set (Settings' "use on the login screen too"), else the system layout, else today's default.
- In the desktop session it is the default when the user's own Settings keyboard value is empty.
- Purpose: a password typed in setup is typed identically at login and lock. That's the anti-goal "someone is stuck".

## 8. Left to the builder

- Exact visuals within the login screen's look: drop sizes, spacing, the Wi-Fi drops' layout and motion, and the eye icon. The owner reviews offscreen shots.
- The helper protocol encoding (it may follow `model/greeter/protocol.rs` style).
- Exact tool choices in 7.5.
- The reserved-name list (system accounts in `/etc/passwd`, plus `root`, `admin` and similar).
- How the VM test machine is made.
- SELinux rules for the helper's socket (the greeter runs in `xdm_t`), finishing a running time-zone lookup before the helper exits, connectivity timing at boot.
