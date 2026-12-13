# Safyre OS Mac image (Asahi installer) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Safyre OS entry for Asahi's installer: one Terminal line on macOS installs Safyre OS (Asahi-based), which first-boots into the setup drop; image built and refreshed on GitHub, hosted on GitHub Releases + Pages.

**Architecture:** A kiwi description `images/mac/` derived from Fedora Asahi Remix's f45 kiwi description (platform bits kept) with the ISO's Safyre package list (shared file). A packaging script turns kiwi's raw disk into the installer zip + `installer_data.json`. A workflow builds on `ubuntu-24.04-arm`, checks, drafts a release, and (for weekly refreshes) auto-publishes and updates Pages. Pages serves our bootstrap (Asahi's `bootstrap-prod.sh` with `INSTALLER_DATA` changed) + the JSON.

**Tech Stack:** kiwi-ng, Fedora Asahi Remix 45 (kernel-16k, asahi-scripts, update-m1n1, uboot-asahi, asahi-fwextract), 7z/zip/fdisk/fatcat, GitHub Actions + Pages, QEMU/KVM on the owner's Asahi Mac, bats.

**Spec:** `docs/superpowers/specs/2026-12-12-safyre-mac-image-design.md` (and research `docs/asahi-installer-research.md`). Read both first.

**Order:** Task 1 (spike) → 2 → 3 → 4 → 5 → 6 → 7 (ship, top level).

## Global Constraints

- Fedora 45; Fedora Asahi Remix platform; Safyre COPR `safyre/safyre`; aarch64 only.
- Only Safyre-built apps (same list as `images/safyre-live.kiwi` minus live/installer bits: no `safyre-install`, Anaconda, livesys, rsync, dracut-live). kitty entry hidden; SafNet is the web handler. No Plasma, plasma-setup, initial-setup, Flatpak/Flathub, VS Code/Vivaldi repos.
- Identity: `safyre-release-identity` (Asahi flavour), not the Fedora flavour.
- Image: no people accounts, root locked, greetd + safyre-greeter enabled, `safyre-setup.socket` enabled, graphical target, keyboard US default; root UUID scrambled + root grown on first boot (Asahi policy).
- Installer entry: `name` and `default_os_name` exactly `Safyre OS`; icon `safyre.icns`; partitions EFI (fat, `source: esp`, `copy_firmware`, `copy_installer_data`), Boot (`boot.img`), Root (`root.img`, `expand: true`); `boot_object` `m1n1.bin`, `next_object` `m1n1/boot.bin`; `supported_fw` copied from Fedora's current prod entry at build time.
- Zip name `Safyre-OS-<YYYYMMDD>-mac.zip`, must be < 2147483648 bytes or the build fails.
- Release tags `mac-<YYYYMMDD>`; drafts until gated (see spec §6.4): first release = CI + Mac KVM smoke test, published as **preview** (owner); weekly refreshes auto-publish on CI pass.
- Install line: `curl -L https://jbirkett831.github.io/safyre-os/install | sh`. Bootstrap = Asahi's `bootstrap-prod.sh` with only `INSTALLER_DATA` changed (INSTALLER_BASE/VERSION_FLAG stay on Asahi's CDN). Amended by owner decision 2026-12-12 (review I3): also `INSTALLER_DATA_ALT` (our JSON on main, raw.githubusercontent.com) and `REPORT`/`REPORT_TAG` (blank) change; nothing else.
- Never claim Asahi support; the page says "built on Fedora Asahi Remix", support = Safyre's GitHub issues.
- Preview wording on the page and release notes: `Preview: tested in a virtual machine only.`

## Review Focus

1. **Stale `supported_fw` / Asahi format change:** the build must copy `supported_fw` from Fedora's live prod JSON and fail loudly if it can't fetch or parse it → Task 3 test with a missing/garbled upstream JSON.
2. **JSON pointing at a missing or draft asset:** Pages must never reference a zip that isn't a published release asset → Task 5 check resolves the URL (HEAD 200 + Content-Length) before committing the JSON.
3. **Zip size creep past 2 GiB:** build fails with the biggest packages listed → Task 3.
4. **First boot on a bigger disk:** root grows to fill the partition and UUID differs from the image → Task 4 VM check asserts both.
5. **A bad weekly refresh:** rollback must be one JSON change → Task 5 documents + tests `rollback.sh <tag>`.

---

### Task 1: Spike — Fedora Asahi kiwi base, Safyre packages, VM boot

**Files:** Create `images/mac/` (WIP), `images/mac/README.md` "Findings".

- [ ] **Step 1:** Fetch Fedora Asahi Remix's f45 kiwi description (kiwi-descriptions repo; research doc names a mirror) and `make-asahi-installer-package.sh`; record exact upstream commit/URL in README.
- [ ] **Step 2:** Build the stock minimal Asahi profile once on a GitHub `ubuntu-24.04-arm` runner (temporary workflow on branch `mac`, push-triggered like the ISO's R8), then the same with Safyre's package list swapped in. Record: zip size, root.img real size, which platform packages/services the base uses for first-boot grow + UUID scramble + firmware.
- [ ] **Step 3:** On the owner's Mac: assemble a GPT disk from esp/boot.img/root.img (sparse qcow2), boot under `qemu-system-aarch64 -M virt,gic-version=host -cpu host -enable-kvm` + edk2 UEFI. Record whether the Asahi kernel/initrd boots (if not: what breaks, e.g. missing virtio in a host-only initrd) and whether the setup drop appears. Mac has ~6.6 GB free: use sparse images and delete them after.
- [ ] **Step 4:** Commit `images/mac: spike (WIP)` with findings. If the image can't be made at all, stop and report.

### Task 2: Shared Safyre package list

**Files:** Create `images/safyre-packages.xml` (or a kiwi `include`); Modify `images/safyre-live.kiwi`, `images/check-image.sh` (reads the shared list), `images/mac/safyre-mac.kiwi`.

- [ ] **Step 1:** Test: a bats test `tests/images/package-list.bats` asserting both kiwi descriptions resolve to the same Safyre app set (parse with xmllint) and that the Mac one has no `safyre-install`/anaconda/livesys and uses `safyre-release-identity`, the ISO uses `-fedora`.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Factor the list (kiwi `<include from=…>` if kiwi ≥ 10 supports it in Fedora 45, else generate both files from one list in `build.sh` — record the choice). **Step 4:** `make lint`, bats, and `make iso`-equivalent CI run of the ISO still green (check-image 82/82). **Step 5:** Commit.

### Task 3: Mac kiwi description + package script

**Files:** Create `images/mac/safyre-mac.kiwi`, `images/mac/config.sh`, `images/mac/root/` (shared overlay bits from `images/root/` that aren't live-only: COPR repo file, kitty hidden, mimeapps), `images/mac/build.sh`, `images/mac/make-package.sh`, `images/mac/check-image.sh`, `art/safyre.icns` (generated from `art/logo.svg` at build), `Makefile` target `mac-image`.

**Interfaces:**
- Produces: `images/mac/build.sh OUTDIR [--local-packages|--copr-only]` → `OUTDIR/Safyre-OS-<YYYYMMDD>-mac.zip`, `OUTDIR/installer_data.json` (one `os_list` entry, `package` = `${SAFYRE_PACKAGE_URL:-<relative zip name>}`), `.packages`, `.sha256`. `images/mac/check-image.sh ZIP JSON` → exit 0 / FAIL lines like the ISO's.
- [ ] **Step 1:** Write `check-image.sh` first with assertions: zip < 2 GiB; members `esp/`, `boot.img`, `root.img`, `safyre.icns`, `esp/m1n1/boot.bin`, `esp/EFI/BOOT/BOOTAA64.EFI`; root (read via `debugfs`/`btrfs restore` or loop-free extraction tooling) has no UID ≥ 1000, root locked, no plasma*/initial-setup/plasma-setup/flatpak remotes/third-party repos, `safyre-release-identity` + all Safyre apps + `asahi-scripts`/`update-m1n1`/`uboot-asahi`/`kernel-16k` installed, `greetd.service` + `safyre-setup.socket` enabled, os-release NAME `Safyre OS`; JSON valid with the Global Constraints keys/values, `supported_fw` non-empty. Run it on the Task 1 spike zip → FAILs.
- [ ] **Step 2:** Write the kiwi description/config/overlay and `make-package.sh` (adapted from Fedora's; `supported_fw` fetched from Asahi's prod installer data for Fedora's f45 entry, fail if absent; tests in `tests/images/mac-package.bats` with a fixture upstream JSON: missing → fail, garbled → fail, ok → copied).
- [ ] **Step 3:** CI build on branch `mac` → `check-image.sh` PASS; sizes recorded.
- [ ] **Step 4:** Commit `images/mac: Safyre OS Mac image (kiwi) and installer package`.

### Task 4: Mac KVM smoke test harness

**Files:** Create `tests/vm/mac-check.sh ZIP [--out DIR]` (+ README section), reusing `tests/vm/qmp.py`/`screen.py`.
- [ ] **Step 1:** Script: unzip members, build a sparse GPT disk (EFI from `esp/` as FAT with the zip's volume id, boot.img, root.img, root partition **grown to 24 GB** to exercise expand), boot with KVM + edk2, wait for the greeter, save `setup.png`, power off, check offline (boot the disk with `systemd.run=` like iso-check R25, or mount via a helper VM): root fs size > image size, root UUID ≠ the image's UUID, no people, journal has no failed units except the expected Apple-hardware ones (list them).
- [ ] **Step 2:** Run on the Task 3 zip → PASS (or record which checks can't run under virt and why).
- [ ] **Step 3:** Commit.

### Task 5: Workflow, Pages, publishing, rollback

**Files:** Create `.github/workflows/mac-image.yml`, `site/install` (bootstrap), `site/index.html` (one short page: the line to paste, preview note, "built on Fedora Asahi Remix", uninstall pointer, support = GitHub issues), `site/installer_data.json` (written by CI), `scripts/mac-publish.sh <tag>`, `scripts/mac-rollback.sh <tag>`.
- [ ] **Step 1:** Tests (`tests/scripts/mac-publish.bats`, stub `gh`/`curl`): publish refuses when the asset URL HEAD isn't 200 with Content-Length; writes JSON with the release asset URL; rollback rewrites JSON to the given tag's asset; bootstrap differs from Asahi's `bootstrap-prod.sh` only in `INSTALLER_DATA` (since owner decision 2026-12-12: also `INSTALLER_DATA_ALT`, `REPORT`, `REPORT_TAG`) (diff test against a vendored copy + its upstream URL/commit).
- [ ] **Step 2:** Implement. Workflow: triggers manual, tags `mac-*`, weekly cron. Jobs: build + check → draft release `mac-<YYYYMMDD>`. Publish job: runs automatically only for scheduled builds whose Fedora release + platform-bits hash equal the last published release's (store `platform.sha256` of the kiwi platform section as a release asset); otherwise leaves the draft (manual publish via `scripts/mac-publish.sh` after the KVM test). Pages: GitHub Pages from `site/` via `actions/deploy-pages` (needs Pages enabled in repo settings — `gh api` to enable, Source = GitHub Actions).
- [ ] **Step 3:** Push branch `mac`, run the workflow, confirm a draft release and a Pages preview deploy are produced (Pages deploy from branch `mac` only to a test path if possible; otherwise deploy only at ship).
- [ ] **Step 4:** Commit.

### Task 6: README + support text

**Files:** Modify `README.md` (new "Install on an Apple Silicon Mac" section above the old Asahi route: the one line, preview note, ~20 GB free in macOS, the Recovery step, how to remove it later pointing at Asahi's partition-removal docs without claiming Asahi support; the old `install.sh` route stays for existing Fedora Asahi installs).
- [ ] Write, `make lint`, commit.

### Task 7: Ship (top level)

- [ ] Merge `mac` → main (drop branch push trigger), enable Pages, tag `mac-<YYYYMMDD>`, CI green, draft release.
- [ ] Claude: `tests/vm/mac-check.sh` on the downloaded zip on the Mac → PASS; look at `setup.png`.
- [ ] `scripts/mac-publish.sh mac-<YYYYMMDD>` (preview); check `curl -L https://jbirkett831.github.io/safyre-os/install | head` and the JSON URL resolve.
- [ ] Update `~/TODO.md` (owner: first real install when ~20 GB can be freed; preview label removal), memory.
