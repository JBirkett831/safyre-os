# Safyre OS identity (roadmap step 3) — design

_2026-12-10. Status: draft for owner approval._

## Intent
Roadmap step 3 of "Safyre becomes its own operating system" (step 1 session swap,
step 2 stand on its own — both done). The owner wants **almost everywhere the user
sees to say "Safyre OS"**, with **no version number after the name**. Today the
system calls itself "Fedora Linux Asahi Remix 45 (Forty Five Prerelease)" in
`hostnamectl`, the boot menu, the text console, app About boxes, and Settings.

## Goals
- `/usr/lib/os-release`: `NAME="Safyre OS"`, `PRETTY_NAME="Safyre OS"`, Safyre logo
  and colour, Safyre home/bug URLs, `DEFAULT_HOSTNAME="safyre"`.
- Boot menu shows "Safyre OS" (existing and future kernel entries; the kernel's own
  version in brackets is fine — it is the kernel's number, not Safyre's).
- Text console (Ctrl+Alt+F2) login banner says Safyre OS (it prints `\S` =
  PRETTY_NAME, so this follows from os-release).
- App About boxes that show the system logo show Safyre's drop (`LOGO=`).
- Settings → Updates no longer says "Fedora 46": "A new Safyre OS version is
  available. Moving to it can't be done here yet."
- Stays upgradeable on its own: when Asahi bumps its release version, a matching
  Safyre identity is built automatically, without Claude or the owner.

## Non-goals
- Changing the hidden ID (`ID=fedora-asahi-remix`, `ID_LIKE=fedora`), `VERSION_ID=45`,
  `CPE_NAME`, or `REDHAT_*` fields. Tools (Asahi's scripts, dnf, toolbox, the Updates
  page) read these; the user never sees them. Owner chose option A over a full ID
  change.
- `/etc/system-release` / `/etc/fedora-release` / `lsb_release` text, the swidtag and
  `macros.dist`: owned by Asahi's `release-common`, not by the identity. Left as Fedora
  ("almost everywhere").
- Safyre's own version numbering (no number shown at all).
- Installable images (step 4).
- **x86_64 PCs (for now).** Owner wants PCs to say Safyre OS eventually; it comes with
  step 4 (installable images), when there is a real PC to test on. Now: Mac only, but
  **built so a PC flavour slots in**: the "which upstream do I follow" facts (upstream
  release package name, identity Provides name, where to read its version) live in one
  place (a small table/file the srpm step and the daily job both read), so a PC flavour
  following `fedora-release` is a second entry, not a rewrite. `safyre-desktop`'s
  Requires is conditional — `(safyre-release-identity if fedora-asahi-remix-release-common)`
  — and install.sh/uninstall.sh swap identities on the Mac only, so PC installs are
  untouched. (Owner decision 2026-12-10.)
- Moving to Fedora/Asahi 46. All Safyre packages are fc45-only today, so the 45→46 move
  is a later, separate step (Settings already says it "can't be done here yet").
  "Follows Asahi" here means 45-0.N → 45-0.N+1 only. (Claude's call.)

## Anti-goals (failure even if it "works")
- Any dnf upgrade gets stuck, or dnf silently swaps back to Asahi's identity and the
  name flips to Fedora after an update.
- The Mac fails to boot or the boot menu loses entries.
- Asahi's own tools (asahi-diagnose, firmware updates) stop working.

## Constraints (found)
- `fedora-asahi-remix-release-common` (Asahi COPR `@asahi/fedora-remix-branding`)
  `Requires: fedora-asahi-remix-release-identity = 45-0.17` — **exact** version-release.
  Asahi ships many identity packages (basic, kde-desktop, …); today the Mac has
  `-identity-basic 45-0.17` (step 2 swapped it in). It owns only `/usr/lib/os-release`
  and provides `fedora-asahi-remix-release-identity`, `-identity-basic`, and
  `fedora-release-release-identity = 1:45-0.17`.
- `/etc/os-release` is a symlink to `../usr/lib/os-release` (owned by release-common).
- Boot menu name: `GRUB_DISTRIBUTOR="Fedora Linux Asahi Remix"` in `/etc/default/grub`
  (config file of grub2-tools). Existing BLS entries under `/boot/loader/entries/` have
  their title baked in at kernel install time from os-release.
- Hostname is already "Safyre" (set by the owner).
- Already Safyre: login screen, lock screen, boot splash, fastfetch, Settings → About
  (reads PRETTY_NAME, so it will show "Safyre OS").
- Mac startup-disk picker (hold power): the label lives on the Apple side; no package
  can change it. Owner renames it once from macOS (instructions in the ship notes).

## Approaches
- **A. Safyre identity package (chosen by owner).** New package replaces Asahi's
  identity, keeps the hidden IDs, plus boot-menu name, Settings wording, and an
  automatic rebuild that follows Asahi's version.
- B. Full ID change (`ID=safyre`). Rejected: Asahi tools and others branch on ID; risk
  for nothing visible.
- C. Overwrite os-release after install, no package. Rejected: every Fedora release
  update would put the Fedora name back; fights rpm.

## Design
### 1. `safyre-release-identity` package (in `safyre-os/packages/`)
- Version-release **equals Asahi's** current `release-common` (e.g. `45-0.17`, with a
  Safyre suffix in Release only if rpm ordering needs it — builder's call, but the
  Provides below must be the exact Asahi EVR).
- `Provides: fedora-asahi-remix-release-identity = <asahi EVR>` and
  `fedora-release-release-identity = 1:<asahi EVR>` (same as basic provides).
- `Conflicts`/`Obsoletes` so dnf will never pick Asahi's basic/kde identity over ours
  on its own (and so `dnf upgrade` moves an existing Mac from basic to Safyre's). If
  Asahi bumps before our rebuild lands, dnf must **hold back** release-common rather
  than swap identities. Builder verifies this with a local repo test (see Testing).
- Owns `/usr/lib/os-release` with: NAME/PRETTY_NAME "Safyre OS", no `VERSION`/
  `VERSION_CODENAME` text naming Fedora (builder: omit VERSION or set it so nothing
  visible says Fedora), `ID`, `ID_LIKE`, `VERSION_ID`, `CPE_NAME`, `REDHAT_*`,
  `RELEASE_TYPE` copied from Asahi's file, `ANSI_COLOR` Safyre blue,
  `LOGO=safyre-logo-icon`, `DEFAULT_HOSTNAME="safyre"`,
  HOME_URL/BUG_REPORT_URL → github.com/JBirkett831/safyre-os (+ /issues),
  DOCUMENTATION_URL/SUPPORT_URL → same repo (builder's call).
- The os-release file is **generated at build time from Asahi's own os-release** (only
  the visible fields swapped), so new Asahi fields carry over automatically.
- Icon: `safyre-logo-icon` in hicolor (scalable svg from safyre-branding's logo; builder
  decides which package installs it — branding is natural).

### 2. Boot menu
- `%post` (and a matching `%postun` restore on removal) sets
  `GRUB_DISTRIBUTOR="Safyre OS"` in `/etc/default/grub` and rewrites the `title` line of
  existing `/boot/loader/entries/*.conf` that start with the Fedora name, then
  regenerates the grub config the way Fedora/Asahi does. Future kernels pick up the name
  from os-release automatically (builder confirms on the Mac's kernel-install path).
- Must never leave the boot menu without entries; failures log and leave files alone.

### 3. Automatic rebuild that follows Asahi
- The package's build (srpm step in `.copr/Makefile`) reads Asahi's current
  `release-common` version (from the Asahi COPR repo metadata) and stamps it into the
  spec. So "rebuild" needs no code change.
- A scheduled job checks once a day whether Asahi's version is newer than our latest
  COPR build and, if so, triggers a COPR build. Proposed (Claude's call): a GitHub
  Actions cron in the safyre-os repo calling the COPR project's **custom webhook**
  (stored as a repo secret — no expiring API token). Fallback if the webhook can't
  pass the package: COPR API token secret, with the known expiry noted.
- Failure is visible: the action fails (GitHub emails the owner).
- **While our rebuild lags** (up to ~a day): every *other* update must still install
  through Settings → Updates, which uses PackageKit (`pkcon get-updates` /
  `pkcon -y update`, safyre-settings `src/updates/engine.rs`), not only through dnf. A
  held-back release-common may show as pending for that day; it must not make
  "Update now" fail. If PackageKit would fail the whole transaction, the builder adds
  whatever mechanism prevents it (e.g. the identity package ships a dnf/PackageKit
  exclude or version-lock for release-common that each rebuild moves forward).
  (Claude's call.)

### 4. Wiring into Safyre
- `safyre-desktop` gains `Requires: safyre-release-identity` → lockstep bump to
  0.1.0-12 for the six lockstep packages.
- `install.sh` swaps basic → safyre identity if needed; `uninstall.sh` swaps back
  (safyre → Asahi's basic or kde-desktop as it already does for Plasma).
- New COPR package entry `safyre-release-identity`.

### 5. Settings wording
- safyre-settings `pages/updates.rs`: "A new Safyre OS version is available. Moving to
  it can't be done here yet." (no number); test updated. About page needs no change.

## Testing
- Build the package locally; `rpm -qp --provides` shows the exact Asahi EVR.
- Local dnf repo test (in a container or `--installroot`): (a) basic installed →
  upgrade pulls safyre identity; (b) fake Asahi bump to 0.18 with our package still at
  0.17 → dnf holds back, does **not** swap to basic; (c) our 0.18 appears → upgrade
  goes through. Case (b) is run through `pkcon` as well as `dnf`: other updates
  install, no error.
- On the Mac (owner): `hostnamectl`, `cat /etc/os-release`, Ctrl+Alt+F2 banner, reboot
  and read the boot menu, Settings → About, `asahi-diagnose` still runs.

## Left to the builder
- Exact Release tag scheme, Conflicts vs Obsoletes details, how grub config is
  regenerated on Asahi, which package ships the icon, GitHub Action details.

## Owner steps after ship
- `sudo dnf upgrade --refresh`, reboot, check the list above.
- Optional: rename the startup-disk label from macOS.
