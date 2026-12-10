# Safyre OS Identity Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Mac calls itself "Safyre OS" (os-release, boot menu, console, About boxes, Settings), with a package that rebuilds itself whenever Asahi bumps its release.

**Architecture:** New `safyre-release-identity` RPM in `~/safyre-os/packages/` replaces Asahi's `-identity-basic`. Its `fetch-sources.sh` downloads Asahi's current identity RPM at srpm time, takes its version and os-release, and swaps only the visible fields, so a rebuild needs no code change. A daily GitHub Action compares Asahi's repo with Safyre's and pokes a COPR webhook. A small script renames existing boot entries.

**Tech Stack:** RPM spec + bash, bats, podman Fedora containers, GitHub Actions, COPR (`safyre/safyre`), Rust (safyre-settings one-line copy change).

**Spec:** `docs/superpowers/specs/2026-12-10-safyre-identity-design.md`

## Global Constraints
- Visible name is exactly `Safyre OS` — no number anywhere after it.
- Hidden fields copied unchanged from Asahi: `ID`, `ID_LIKE`, `VERSION_ID`, `CPE_NAME`, `RELEASE_TYPE`, `REDHAT_*`, `PLATFORM_ID` if present.
- `VERSION` and `VERSION_CODENAME` are dropped (they say "Forty Five Prerelease"; the boot title appends `${VERSION}`).
- Upstream facts live only in `packages/safyre-release-identity/upstream.env`; nothing else hard-codes the Asahi repo URL or package names.
- Mac only: on a system without `fedora-asahi-remix-release-common`, nothing here installs or changes anything.
- Never touch the owner's Mac during development; live checks are the owner's.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

**Plan-time ruling (deviates from spec §4, recorded for the owner):** `safyre-desktop` does **not** gain a Requires on the identity. Reason: on a fresh Mac still on Asahi's KDE identity, that Requires would force dnf to remove the KDE identity, which protects Plasma, so `dnf install safyre-desktop` would fail. Instead the identity `Obsoletes:` Asahi's `-identity-basic` (so `dnf upgrade` moves the owner's Mac over by itself), and `install.sh` swaps KDE → Safyre identity during Plasma removal. Consequence: no lockstep bump.

## Review Focus
1. Asahi publishes 45-0.18 before our rebuild → `dnf upgrade` and `pkcon -y update` still install everything else, the name stays Safyre (Task 3 case b).
2. Boot entries with odd titles (debug kernels `~debug`, rescue entry, already-renamed) → only lines starting with the Fedora name change, rescue keeps working, re-running changes nothing (Task 2).
3. `uninstall.sh` on a Mac with Safyre's identity → swaps back to Asahi's basic (or KDE when restoring Plasma), never leaves release-common without an identity (Task 4).
4. Network down during `make srpms` → fetch-sources fails loudly, no half-built package with an empty version (Task 1).
5. Plain Fedora PC → `make test-packages` still passes and the identity RPM is never installed there (Task 3).

---

### Task 1: `safyre-release-identity` package

**Files:**
- Create: `packages/safyre-release-identity/upstream.env`
- Create: `packages/safyre-release-identity/make-os-release.sh`
- Create: `packages/safyre-release-identity/fetch-sources.sh`
- Create: `packages/safyre-release-identity/safyre-release-identity.spec`
- Modify: `Makefile` (`srpms` loop; add new files to `SHELL_FILES`)
- Test: `tests/scripts/identity.bats`, fixture `tests/scripts/fixtures/asahi-os-release` (copy of the Mac's `/usr/lib/os-release`)

**Interfaces:**
- Produces: `upstream.env` shell vars `UPSTREAM_REPO` (`https://download.copr.fedorainfracloud.org/results/@asahi/fedora-remix-branding/fedora-$FEDORA-$ARCH/`, with `$FEDORA`/`$ARCH` left for callers to substitute), `UPSTREAM_COMMON=fedora-asahi-remix-release-common`, `UPSTREAM_IDENTITY=fedora-asahi-remix-release-identity-basic`, `IDENTITY_PROVIDES=fedora-asahi-remix-release-identity`, `SAFYRE_REPO=https://download.copr.fedorainfracloud.org/results/safyre/safyre/fedora-$FEDORA-$ARCH/`.
- Produces: `make-os-release.sh <upstream-os-release>` → Safyre os-release on stdout.
- Produces: `fetch-sources.sh <outdir>` writes `<outdir>/upstream-vr` (e.g. `45-0.17`), `<outdir>/os-release`, `<outdir>/safyre-logo-icon.svg`. Honors `SAFYRE_IDENTITY_UPSTREAM_RPM=<path>` to use a local RPM instead of downloading (tests).
- Produces: RPM `safyre-release-identity`, Version `45`, Release `0.17.s<rev>` (no dist tag), `Provides: fedora-asahi-remix-release-identity = 45-0.17`, `Provides: fedora-release-release-identity = 1:45-0.17`, `Obsoletes: fedora-asahi-remix-release-identity-basic`, files `/usr/lib/os-release`, `/usr/share/icons/hicolor/scalable/apps/safyre-logo-icon.svg`.

- [ ] **Step 1: Write failing tests** in `tests/scripts/identity.bats`:
  - `make-os-release sets the visible name` — output has `NAME="Safyre OS"`, `PRETTY_NAME="Safyre OS"`, `LOGO=safyre-logo-icon`, `DEFAULT_HOSTNAME="safyre"`, `ANSI_COLOR="0;38;2;255;255;255"`, `HOME_URL="https://github.com/JBirkett831/safyre-os"`, `DOCUMENTATION_URL` and `SUPPORT_URL` same URL, `BUG_REPORT_URL="https://github.com/JBirkett831/safyre-os/issues"`.
  - `make-os-release keeps hidden fields` — `ID=fedora-asahi-remix`, `ID_LIKE=fedora`, `VERSION_ID=45`, `CPE_NAME=…`, every `REDHAT_*` line, `RELEASE_TYPE` identical to the fixture.
  - `make-os-release drops VERSION and VERSION_CODENAME` and `no visible line mentions Fedora` (grep of NAME/PRETTY_NAME/VERSION/LOGO/*_URL lines for `-i fedora` is empty).
  - `make-os-release carries unknown new fields` — fixture plus `FOO_BAR="x"` → output contains it.
  - `fetch-sources fails without network or rpm` — `SAFYRE_IDENTITY_UPSTREAM_RPM=/nonexistent` → non-zero exit, no `upstream-vr` written.
- [ ] **Step 2:** `bats tests/scripts/identity.bats` → FAIL (scripts missing).
- [ ] **Step 3: Implement** `make-os-release.sh` (line filter: replace the listed keys, drop VERSION/VERSION_CODENAME, pass all else through) and `fetch-sources.sh` (source `upstream.env`; `FEDORA=$(rpm -E %fedora)`, `ARCH=aarch64` — the identity is noarch, read it from the aarch64 repo on any builder; `dnf download --repofrompath=asahi,<url> --repo=asahi $UPSTREAM_IDENTITY` into a temp dir unless the env override is set; `rpm -qp --qf '%{VERSION}-%{RELEASE}'` → `upstream-vr`; `rpm2cpio | cpio -i ./usr/lib/os-release` → `make-os-release.sh` → `os-release`; copy `art/logo.svg` from the repo as `safyre-logo-icon.svg`; write outputs only after all succeed; `set -euo pipefail`).
- [ ] **Step 4: Spec.** Reads `upstream-vr` with `%{lua:}` from `%{_sourcedir}` (error out if missing/empty); `%global safyre_rev 1`; Sources `os-release`, `safyre-logo-icon.svg`, `upstream-vr`, plus `LICENSE`; BuildArch noarch; the Provides/Obsoletes above; `%description` says it names the system Safyre OS and replaces Asahi's plain identity.
- [ ] **Step 5: Makefile.** In `srpms`, when `$dir/fetch-sources.sh` exists run it **before** the `rpmspec -q` calls, and pass `--define "_sourcedir $(CURDIR)/build/sources"` to those queries. Add the two new scripts to `SHELL_FILES`.
- [ ] **Step 6: Verify.** `bats tests/scripts/identity.bats` PASS; `make lint` clean; `make srpms OUT=/tmp/… SPECS=packages/safyre-release-identity/safyre-release-identity.spec` produces `safyre-release-identity-45-0.17.s1.src.rpm`; `rpmbuild --rebuild` it; `rpm -qp --provides` shows both Provides at the exact EVR; `rpm -qp --obsoletes` shows basic; `make srpms SPECS=packages/meniscus/meniscus.spec` still works.
- [ ] **Step 7: Commit** `safyre-release-identity: Safyre OS name in os-release`.

### Task 2: Boot menu name

**Files:**
- Create: `packages/safyre-release-identity/safyre-boot-name` (installed to `/usr/libexec/safyre-boot-name`)
- Modify: `packages/safyre-release-identity/safyre-release-identity.spec`, `fetch-sources.sh` (copy the script into outdir), `Makefile` `SHELL_FILES`
- Test: `tests/scripts/boot-name.bats`

**Interfaces:**
- Produces: `safyre-boot-name set|restore`, env `SAFYRE_BOOT_ROOT` (default `/`) prefixes `/etc/default/grub` and `/boot/loader/entries`. `set`: `GRUB_DISTRIBUTOR="Safyre OS"`; each entry `title` line starting with `Fedora Linux Asahi Remix (` becomes `title Safyre OS (<kernelver>)<rest after the version field>` — i.e. drop the trailing ` 45 (Forty Five Prerelease)` but keep a `~debug`/` (rescue)` style suffix if the original had one after the VERSION text. `restore`: puts back the Asahi name using values **baked into the script at build time** by fetch-sources from Asahi's os-release (`@UPSTREAM_NAME@` → `Fedora Linux Asahi Remix`, `@UPSTREAM_VERSION@` → `45 (Forty Five Prerelease)`): `GRUB_DISTRIBUTOR="<name>"`, and each title starting `Safyre OS (` becomes `title <name> (<kernelver>) <version><suffix>`.
- Always exits 0; logs to stderr on problems; edits via temp file + `mv` in the same dir so a failure never leaves an empty entry.

- [ ] **Step 1: Failing tests** (run the script with the placeholders already substituted, as fetch-sources would; fake root in `$BATS_TEST_TMPDIR`, three entries: normal, rescue `Fedora Linux Asahi Remix (0-rescue-<id>) 45 (Forty Five Prerelease)`, and one already `Safyre OS (…)`; plus a grub file with `GRUB_DISTRIBUTOR="Fedora Linux Asahi Remix"`):
  - `set renames Fedora titles` — normal entry title exactly `title Safyre OS (7.3.4-401.asahi.fc45.aarch64+16k)`.
  - `set keeps rescue entry bootable` — rescue title starts `title Safyre OS (0-rescue-`; all non-title lines byte-identical.
  - `set is idempotent` — run twice, files identical to after first run.
  - `set leaves other titles alone` — entry titled `Something Else` unchanged.
  - `set updates GRUB_DISTRIBUTOR`, `set with no grub file or entries dir exits 0`.
  - `restore round-trips` — set then restore gives byte-identical original files.
- [ ] **Step 2:** run → FAIL.
- [ ] **Step 3:** implement `safyre-boot-name`.
- [ ] **Step 4: Spec scriptlets.** `%posttrans`: `/usr/libexec/safyre-boot-name set || :`. `%preun` when `$1 -eq 0` (removed or swapped away, script still present): `/usr/libexec/safyre-boot-name restore || :`. No grub2-mkconfig: on Fedora BLS the titles live in the entry files.
- [ ] **Step 5:** bats PASS; `make lint`; rebuild RPM, `rpm -qp --scripts` shows both scriptlets.
- [ ] **Step 6: Commit** `safyre-release-identity: Safyre OS in the boot menu`.

### Task 3: Upgrade-path container tests

**Files:**
- Modify: `tests/in-container.sh` (new mode `identity`; in `packages` mode skip installing `safyre-release-identity-*.rpm`)
- Modify: `Makefile` (target `test-identity`, aarch64-only like `test-removal`; help line)
- Create: `tests/identity/identity.bats`, `tests/identity/fake-asahi-bump.sh`

**Interfaces:**
- Consumes: the RPM from Task 1–2.
- `fake-asahi-bump.sh <outdir>` rebuilds Asahi's `fedora-asahi-remix-release` SRPM (fetched with `dnf download --source`) with Release `0.18` into a local repo — gives release-common 0.18 + identity-basic 0.18. A second helper call rebuilds our spec with `upstream-vr` forced to `45-0.18` for case (c).

- [ ] **Step 1: Failing tests** in `identity.bats` (container is Asahi basic, Safyre COPR not used — local repo with our RPM):
  - `(a) upgrade moves basic to Safyre` — `dnf upgrade -y` → `rpm -q safyre-release-identity` ok, basic gone, `/etc/os-release` NAME is `Safyre OS`.
  - `(b) Asahi bump without ours holds back` — add fake 0.18 repo; `dnf upgrade -y` exits 0, release-common still `45-0.17`, identity still ours, another dummy package in the same repo (`safyre-test-dummy`) did upgrade.
  - `(b-pk) same through PackageKit` — start `dbus-daemon --system --fork`; `pkcon refresh`, `pkcon -y update` exit 0 (or "no updates" code 5 is a failure here since the dummy must update); release-common still 0.17, name still Safyre.
  - `(c) our 0.18 arrives` — add rebuilt identity 0.18; `dnf upgrade -y` → release-common `45-0.18`, `safyre-release-identity-45-0.18.s1`.
  - `swap back to basic works` — `dnf swap -y safyre-release-identity fedora-asahi-remix-release-identity-basic` succeeds; NAME back to Fedora.
  - `PC untouched` lives in `packages` mode: after install, `rpm -q safyre-release-identity` fails.
- [ ] **Step 2:** `make test-identity` → FAIL. **Step 3:** implement mode + helpers. **Step 4:** `make test-identity` PASS and `make test-packages` PASS. If (b-pk) fails because PackageKit refuses the whole transaction, stop and report to the controller (the spec's fallback: identity ships `/etc/dnf/…` version-lock for release-common, moved by each rebuild) — do not improvise.
- [ ] **Step 5: Commit** `tests: identity upgrade paths (dnf + PackageKit)`.

### Task 4: install.sh / uninstall.sh

**Files:**
- Modify: `scripts/lib/safyre.sh` (`SAFYRE_IDENTITY_SAFYRE=safyre-release-identity`; `safyre_plasma_edition` prints `safyre` too; `safyre_remove_plasma` swaps KDE → Safyre identity when `dnf list --available safyre-release-identity` has the matching `$vr`, else KDE → basic as today; the explanatory echo says "The system name changes to Safyre OS." in the Safyre case; new `safyre_restore_identity` swaps Safyre → basic; `safyre_restore_plasma` handles a Safyre identity the same as basic)
- Modify: `scripts/uninstall.sh` (call `safyre_restore_identity` before `safyre_restore_plasma`; Mac only)
- Modify: `scripts/install.sh` (on asahi with basic installed and Plasma already gone: `dnf swap basic → safyre-release-identity` with a log line; never on PC)
- Test: `tests/scripts/plasma.bats`, `tests/scripts/uninstall.bats`, `tests/scripts/install.bats` (existing stub-dnf harness), `tests/removal/removal.bats`

- [ ] **Step 1: Failing tests:** edition detection prints `safyre`; removal on KDE swaps to `safyre-release-identity-<vr>` when available and to basic when not; uninstall with Safyre identity calls `dnf swap -y safyre-release-identity fedora-asahi-remix-release-identity-basic-<vr>`; uninstall with Plasma restore + Safyre identity ends on KDE identity; install on `platform=pc` never mentions identity; removal.bats end state `NAME="Safyre OS"` and after uninstall KDE identity back.
- [ ] **Step 2:** FAIL. **Step 3:** implement. **Step 4:** `make test-scripts`, `make lint`, `make test-removal` PASS.
- [ ] **Step 5: Commit** `install/uninstall: Safyre OS identity on the Mac`.

### Task 5: Daily rebuild job

**Files:**
- Create: `scripts/identity-needs-rebuild.sh`
- Create: `.github/workflows/identity-rebuild.yml`
- Test: `tests/scripts/identity-rebuild.bats`
- Modify: `Makefile` `SHELL_FILES`

**Interfaces:**
- `identity-needs-rebuild.sh` sources `upstream.env`; prints `rebuild <asahi-vr>` or `ok <vr>`; exit 0 either way, exit 2 if either repo can't be read. Compares Asahi `UPSTREAM_COMMON` latest VR with the VR inside `safyre-release-identity`'s latest Release in `SAFYRE_REPO` (strip `.sN`). Uses `dnf repoquery --repofrompath`; `SAFYRE_DNF` env overrides the command (tests stub it).
- Workflow: `schedule: cron "17 6 * * *"` + `workflow_dispatch`; job `runs-on: ubuntu-latest`, `container: registry.fedoraproject.org/fedora:45`; installs dnf5 plugins if needed; runs the script; on `rebuild` → `curl -fsS -X POST "$COPR_WEBHOOK"` with `COPR_WEBHOOK: ${{ secrets.COPR_IDENTITY_WEBHOOK }}`; exit 2 fails the job (GitHub emails the owner).

- [ ] **Step 1: Failing tests:** equal versions → `ok 45-0.17`; Asahi 0.18 vs ours 0.17.s3 → `rebuild 45-0.18`; ours missing entirely → `rebuild`; repo unreadable → exit 2.
- [ ] **Step 2:** FAIL. **Step 3:** implement script + workflow. **Step 4:** bats PASS; `make lint`; real run on this Mac prints `ok 45-0.17` only after Task 7 ships (before that: `rebuild 45-0.17`, which is correct).
- [ ] **Step 5: Commit** `identity: daily check that rebuilds when Asahi moves`.

### Task 6: Settings wording (repo `~/safyre-settings`)

**Files:** Modify `src/pages/updates.rs:180` and its test at `:506-522`.

- [ ] **Step 1:** change the test's expected string to `"A new Safyre OS version is available. Moving to it can't be done here yet."` → `cargo test says_errors_and_a_new_release_in_words` FAIL.
- [ ] **Step 2:** change the copy at line 180 (the `n` binding becomes unused — keep the match on `Some(_)`).
- [ ] **Step 3:** `cargo test` and `cargo clippy -- -D warnings` PASS.
- [ ] **Step 4: Commit** in safyre-settings: `updates: "new Safyre OS version", no Fedora number`.

### Task 7: Ship (top level only, not a subagent)

- [ ] Push safyre-settings; bump `packages/safyre-settings` to 0.7 (spec Release + fetch-sources commit **and** sha256 of GitHub's tarball).
- [ ] Push safyre-os main.
- [ ] `copr-cli add-package-custom`/`add-package-scm safyre safyre --name safyre-release-identity --clone-url https://github.com/JBirkett831/safyre-os.git --method make_srpm --spec packages/safyre-release-identity/safyre-release-identity.spec` (match how existing packages are set up: `copr-cli get-package safyre safyre --name safyre-desktop`).
- [ ] Build `safyre-release-identity` and `safyre-settings`; wait for SUCCEEDED.
- [ ] Owner: in COPR web UI → safyre project → Settings → Integrations, copy the custom webhook URL for `safyre-release-identity`; Claude stores it with `gh secret set COPR_IDENTITY_WEBHOOK` (owner pastes; never written to a file or log). Then `gh workflow run identity-rebuild.yml` and confirm it prints `ok`.
- [ ] Run `scripts/identity-needs-rebuild.sh` locally → `ok 45-0.17`.
- [ ] Update `~/TODO.md` and memory; owner steps: `sudo dnf upgrade --refresh`, reboot, read the boot menu, `hostnamectl`, `cat /etc/os-release`, Ctrl+Alt+F2 banner, Settings → About, `asahi-diagnose` runs; optional macOS startup-disk rename.
