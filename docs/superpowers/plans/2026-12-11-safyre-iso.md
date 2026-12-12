# Safyre OS ISOs (ARM + Intel) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Two live "try first" ISOs (aarch64, x86_64) that boot into the Safyre desktop with an Install drop; installing erases one whole disk via hidden Anaconda, and the installed system boots into first-start setup.

**Architecture:** kiwi image descriptions in `safyre-os/images/` build each ISO in a privileged Fedora 45 container on a matching GitHub runner. The Install drop is a third binary in the safyre-settings repo (UI as the live user + a root helper via pkexec) that writes a kickstart and runs `anaconda --cmdline` with the live-OS payload. A plain-Fedora flavour of the identity package names ISO systems "Safyre OS".

**Tech Stack:** kiwi-ng, Anaconda (kickstart, cmdline), livesys-scripts, greetd, Rust (winit/glow, safyre-settings `ui`/`render`/`sys`), polkit/pkexec, GitHub Actions (`ubuntu-24.04`, `ubuntu-24.04-arm`), QEMU + QMP, guestfish, bats.

**Spec:** `docs/superpowers/specs/2026-12-11-safyre-iso-design.md` (read it first; this plan argues from it).

**Order:** Task 1 → Task 2 → **Task 6 Step 1 (spike)** → Tasks 3–5 → rest of Task 6 → 7 → 8. The spike fixes the Anaconda live-payload flag, the livesys hook and the real Anaconda log fixtures that Tasks 3–5 use.

## Global Constraints

- Fedora release 45; Safyre COPR `safyre/safyre` for both arches; UEFI only; no legacy BIOS.
- **Only Safyre-built apps** on the ISO and installed systems: no Blender, Firefox, VS Code, Vivaldi, Flatpaks, Microsoft/Vivaldi repos; kitty present only as Safyre Terminal's engine with its own `kitty.desktop` hidden (owner). Existing Macs unchanged.
- No Fedora/Anaconda screen, logo or wording visible in boot menu, splash, live session or install (anti-goal).
- Installed system: **no user**, root locked, no `initial-setup`/`plasma-setup`, no `liveuser`, no live auto-login, no `safyre-install`, no Anaconda, no livesys; greetd + safyre-greeter enabled; `safyre-setup.socket` enabled; keyboard + lang copied from the live session; timezone UTC.
- Install drop words, exactly: title `Install Safyre OS`; warning `Everything on this disk will be erased.`; button `Install`; none-found `No disk big enough to install Safyre`; success `Safyre is installed.` + `Restart`; failure `Install didn't finish. Nothing else was changed.` (only if no partition table was written yet) else `Install didn't finish.`, plus a `Details` bead. English only.
- Disks: whole disks only, shown as model + size (e.g. `QEMU disk · 64 GB`), minimum 20 GB, never the boot medium; one eligible disk → preselected.
- Boot entries: `Try Safyre OS` and `Try Safyre OS (basic graphics)` (`nomodeset`). Volume label `Safyre-OS`.
- ISO file names `Safyre-OS-<YYYYMMDD>-<arch>.iso` + `SHA256SUMS`; each ISO < 2 GiB (2147483648 bytes) or the build fails.
- Workflow triggers: `workflow_dispatch` and tags `iso-*`. Releases are created as **draft**; published only after x86_64 CI full path + aarch64 CI live boot + Claude's aarch64 full path in Mac KVM.
- Live-only pieces (polkit rule, autostart, greetd auto-login, autoinstall hook) must not exist on an installed system.
- Ship rules from earlier steps: re-hash GitHub's tarball when bumping `packages/*/fetch-sources.sh` pins; lockstep packages bump together; `unsafe_code = "deny"` stays in safyre-settings.

## Review Focus

1. **Wrong disk erased:** the boot USB/ISO device, a disk with the live overlay, or a disk that vanished between pick and Install must never be passed to Anaconda → Task 3 tests `eligible_disks` excludes boot medium, removable-under-20 GB, and Task 4's helper re-checks the disk is still eligible right before running.
2. **Kickstart injection:** a disk model or keyboard name with spaces/quotes/newlines must not break or extend the kickstart → Task 3 test feeds `layout = "us\n%post\nrm -rf /"` and asserts rejection.
3. **Install while offline / no network:** live payload needs no network; kickstart must not reference any repo → Task 3 test asserts no `url`/`repo` lines.
4. **Install drop closed or session ends mid-install:** the helper must keep running and the next drop open shows progress, not a second install → Task 4 test: second `Start` while running returns `Busy`.
5. **meniscus can't start on a PC GPU:** live boot must not end on a black screen → Task 5 verifies the basic-graphics entry reaches the desktop in QEMU with `-vga std`/no GL, and that safyre-greeter's existing fallback path is reached if `safyre-session` fails (screenshot step).

---

### Task 1: Plain-Fedora identity flavour (`safyre-release-identity-fedora`)

**Files:**
- Create: `packages/safyre-release-identity-fedora/{safyre-release-identity-fedora.spec,upstream.env,fetch-sources.sh}`
- Modify: `packages/safyre-release-identity/fetch-sources.sh` (accept `SAFYRE_IDENTITY_ENV=<file>` to read a different `upstream.env`; default unchanged), `scripts/identity-needs-rebuild.sh` (check both flavours; print `rebuild <pkg>` per flavour), `.github/workflows/identity-rebuild.yml` (second webhook secret `COPR_IDENTITY_FEDORA_WEBHOOK`), `Makefile` (`SHELL_FILES`), `tests/identity/identity.bats`

**Interfaces:**
- Produces: package `safyre-release-identity-fedora`, `Version`/`Release` from Fedora's `fedora-release-identity-basic` (F45 updates repo, both arches noarch) + `.s1`; `Provides: fedora-release-identity = %{upstream_vr}`; `Obsoletes: fedora-release-identity-basic`; os-release `NAME="Safyre OS"`, `ID=fedora` kept, `PRETTY_NAME="Safyre OS"`. Conflicts with `safyre-release-identity` (file `/usr/lib/os-release`). Reuses `make-os-release.sh` and `safyre-boot-name.in` unchanged.

- [ ] **Step 1:** In `tests/identity/identity.bats` add `@test "fedora flavour: fetch-sources builds os-release from fedora-release-identity-basic"` using `SAFYRE_IDENTITY_UPSTREAM_RPM=` a locally downloaded `fedora-release-identity-basic` rpm; assert `NAME="Safyre OS"`, `ID=fedora`, `upstream-vr` matches the rpm's VR. And `@test "identity-needs-rebuild reports each flavour separately"` with a fake repo where only Fedora's moved → output `rebuild safyre-release-identity-fedora` only.
- [ ] **Step 2:** Run `make test-identity` → the new tests FAIL (no package dir).
- [ ] **Step 3:** Create the package dir: `upstream.env` with `UPSTREAM_REPO='https://dl.fedoraproject.org/pub/fedora/linux/updates/$FEDORA/Everything/$ARCH/'` (fallback to releases repo if the identity isn't in updates), `UPSTREAM_IDENTITY=fedora-release-identity-basic`, `IDENTITY_PROVIDES=fedora-release-identity`; `fetch-sources.sh` = 3-line wrapper calling the Asahi one with `SAFYRE_IDENTITY_ENV`. Spec mirrors `safyre-release-identity.spec` with the Provides/Obsoletes above.
- [ ] **Step 4:** Extend `identity-needs-rebuild.sh` and the workflow (second `curl` to `COPR_IDENTITY_FEDORA_WEBHOOK` when that flavour needs it).
- [ ] **Step 5:** `make lint && make test-identity` → PASS. In a fedora:45 x86_64-or-aarch64 container: install `fedora-release-identity-basic`, `dnf install` the built rpm → swap succeeds, `cat /usr/lib/os-release` says Safyre OS, `dnf upgrade` clean.
- [ ] **Step 6:** Commit `identity: plain-Fedora flavour for ISO systems`.

### Task 2: `safyre-desktop` carries only Safyre apps

**Files:**
- Modify: `packages/safyre-desktop/safyre-desktop.spec` (drop `Requires: kitty`, `blender`, `firefox`; description), `scripts/lib/safyre.sh` (the install step installs `safyre-desktop code vivaldi-stable kitty blender firefox`; summary text unchanged in meaning), lockstep bump of the six lockstep specs to `0.1.0-13`, `tests/scripts/*.bats`
- Keep: `safyre-session` and `safyre-terminal` `Requires: kitty` (engine).

- [ ] **Step 1:** Add bats test `install step installs kitty, blender and firefox explicitly` (stub `dnf`, assert the argument list contains all three plus `safyre-desktop code vivaldi-stable`). Add a spec check in `tests/in-container.sh` package test: `rpm -q --requires safyre-desktop` contains none of `kitty|blender|firefox`.
- [ ] **Step 2:** `make test-scripts` → FAIL.
- [ ] **Step 3:** Make the edits; changelog entry "Only Safyre's own apps; install.sh adds kitty, Blender, Firefox on existing machines."
- [ ] **Step 4:** `make lint test-scripts test-packages` → PASS.
- [ ] **Step 5:** Commit `desktop: only Safyre apps; install.sh keeps the extras on Macs`.

### Task 3: Install core logic (safyre-settings `install` module, pure)

**Files:**
- Create: `~/safyre-settings/src/install/{mod.rs,disks.rs,kickstart.rs,progress.rs,proto.rs}`; Modify `src/lib.rs` (`pub mod install;`)
- Test: unit tests in each file (fixtures under `tests/fixtures/lsblk-*.json`)

**Interfaces:**
- Produces:
  - `pub struct Disk { pub path: String, pub label: String, pub bytes: u64 }`
  - `pub fn eligible_disks(lsblk_json: &str, boot_devices: &[String]) -> Vec<Disk>` — parses `lsblk -J -b -o NAME,PATH,TYPE,SIZE,MODEL,VENDOR,RM,RO,TRAN,PKNAME,MOUNTPOINTS`; keeps `type=="disk"`, `ro==false`, `size >= 20_000_000_000`, not in `boot_devices` (the disk holding `/run/initramfs/live`, found by the helper), not zram/loop. `label = "<model, trimmed; "QEMU HARDDISK"→"QEMU disk"; empty→"Disk"> · <size in GB, decimal, rounded> GB"`.
  - `pub struct KsInput { pub disk: String, pub keyboard: Keyboard, pub lang: String }`, `pub struct Keyboard { pub vc_keymap: String, pub x_layouts: String, pub x_variant: String, pub x_options: String }`
  - `pub fn kickstart(input: &KsInput) -> Result<String, KsError>` — validates every field against `^[A-Za-z0-9_.,:+@/-]*$` (disk must match `^/dev/[A-Za-z0-9/_-]+$`, lang `^[a-z]{2,3}(_[A-Z]{2})?(\.UTF-8)?$`); emits, in order: `cmdline`, `liveimg`-free live payload directive used by Fedora 45 live installs (Task 6 spike decides `--liveinst` vs `liveimg --url=file://…`; keep it a const), `ignoredisk --only-use=<disk basename>`, `clearpart --all --initlabel --drives=<basename>`, `zerombr`, `autopart --type=btrfs --nohome`, `bootloader`, `keyboard --vckeymap=… --xlayouts=…` (+variant/options when non-empty), `lang <lang>`, `timezone UTC --utc`, `rootpw --lock`, `firstboot --disable`, `selinux --enforcing`, then `%post` running `/usr/libexec/safyre-install-post` (shipped in the live image, copied into target — Task 5) and `%end`. No `user`, `url`, `repo`, `network`, `reboot`.
  - `pub enum Progress { Step { percent: u8 }, Done, Failed { wrote_disk: bool } }`; `pub fn parse_anaconda_line(line: &str, state: &mut ProgressState) -> Option<Progress>` — maps Anaconda cmdline progress messages (partitioning ≈ 5–15 %, payload copy percentages ≈ 15–85 %, bootloader/post ≈ 85–99 %); `wrote_disk` flips true at the first partitioning/formatting message.
  - `proto.rs`: `Request::{List, Start{ disk: String }, Status, Restart}`, `Reply::{Disks(Vec<Disk>), Started, Busy, Status(Progress), Error(String)}` as one JSON line each over stdin/stdout of the helper.

- [ ] **Step 1:** Write tests: `lists_whole_disks_only` (fixture with nvme0n1 + partitions + sr0 + zram0 → only nvme0n1), `excludes_boot_medium` (`boot_devices=["/dev/sda"]` with sda USB 32 GB → excluded), `excludes_small_disks` (19 GB → excluded, 20 GB → kept), `qemu_label` (`"QEMU HARDDISK"`, 68719476736 → `"QEMU disk · 69 GB"`), `kickstart_has_no_user_or_repo` (no line starting `user`/`url`/`repo`/`network`), `kickstart_rejects_injection` (`x_layouts = "us\n%post"` → `Err`), `kickstart_targets_only_picked_disk` (`ignoredisk --only-use=vda` and `clearpart --all --initlabel --drives=vda`), `progress_never_goes_backwards`, `failure_before_partitioning_reports_wrote_disk_false`. Capture two real Anaconda cmdline logs in Task 6 as fixtures `tests/fixtures/anaconda-{ok,fail-early}.log`; until then synthetic lines.
- [ ] **Step 2:** `cargo test install::` → FAIL (module missing).
- [ ] **Step 3:** Implement the module (serde_json for lsblk + proto; no new crates).
- [ ] **Step 4:** `cargo test && cargo clippy -- -D warnings` → PASS.
- [ ] **Step 5:** Commit `install: disks, kickstart, progress (pure)`.

### Task 4: Install drop + root helper (binaries)

**Files:**
- Create: `~/safyre-settings/src/bin/safyre-install.rs` (UI), `src/bin/safyre-install-helper.rs` (root), `src/install/helper.rs` (request handling over a `Sys`), `safyre-install.desktop`
- Modify: `Cargo.toml` (`[[bin]]` ×2)
- Test: `src/install/helper.rs` unit tests with a fake `Sys`; `tests/fake-anaconda.sh`

**Interfaces:**
- Consumes: Task 3 types.
- Produces: `/usr/bin/safyre-install` (drop), `/usr/libexec/safyre-install-helper` (run as `pkexec /usr/libexec/safyre-install-helper`, polkit action id `org.safyre.install`), `pub fn handle(req: Request, st: &mut HelperState, sys: &dyn Sys) -> Reply`. Helper writes the kickstart to `/run/safyre-install/ks.cfg`, runs `anaconda --cmdline --kickstart /run/safyre-install/ks.cfg <live flag from Task 6>` as a child, tees its log to `/tmp/safyre-install/anaconda.log` and the journal (`-t safyre-install`), copies `/tmp/anaconda.log`, `/tmp/storage.log`, `/tmp/packaging.log` there on finish. Keyboard/lang read from `localectl status` and `/etc/locale.conf` of the live system. Restart = `systemctl reboot`.
- Autoinstall hook: if `/proc/cmdline` contains `safyre.autoinstall=<path>` **and** `/run/initramfs/live` exists **and** exactly one eligible disk equals `<path>`, the drop starts the install without a click and reboots on Done. Otherwise ignored.

- [ ] **Step 1:** Tests: `start_rechecks_disk_still_eligible` (disk gone from fresh lsblk → `Error`, anaconda not run), `second_start_while_running_is_busy`, `status_reports_parsed_progress` (fake anaconda prints fixture lines), `autoinstall_ignored_without_live_dir`, `autoinstall_ignored_when_two_disks`, `kickstart_written_0600_root`.
- [ ] **Step 2:** `cargo test install::helper` → FAIL.
- [ ] **Step 3:** Implement helper + UI: one drop, layout per spec §6.4 sketch, built from `ui`/`render` (disk rows as option beads, warning line always visible, ripple fill = progress, Details bead opens Files at `/tmp/safyre-install/`). Drop keeps polling `Status` every 500 ms; reopening the drop during an install shows progress (helper is a single instance: lock file `/run/safyre-install/lock`; a second pkexec helper attaches by reading state file `/run/safyre-install/state.json`).
- [ ] **Step 4:** `cargo test && cargo clippy -- -D warnings` → PASS; run the UI offscreen against the fake helper (`SAFYRE_INSTALL_HELPER=tests/fake-anaconda.sh`) and save screenshots of: list, one-disk, none, progress 40 %, success, failure → `~/safyre-settings/.superpowers/shots/install-*.png`; check against the exact words in Global Constraints.
- [ ] **Step 5:** Commit `install: the Install drop and its root helper`.

### Task 5: Packaging — `safyre-install` subpackage + live-only config

**Files:**
- Modify: `packages/safyre-settings/safyre-settings.spec` (`%package -n safyre-install`, `Requires: polkit` plus the minimal Anaconda packages Task 6's spike names (start with `anaconda-core`, `anaconda-tui`), files: bin, helper, desktop file, polkit policy `/usr/share/polkit-1/actions/org.safyre.install.policy` with `allow_active=auth_admin`), `packages/safyre-settings/fetch-sources.sh` (pin)
- Create in safyre-os: `images/live/` overlay files: `etc/polkit-1/rules.d/49-safyre-live-install.rules` (allow `org.safyre.install` for user `liveuser` only), `etc/xdg/autostart/safyre-install.desktop` (opens the drop once, 2 s delay), `usr/libexec/livesys/sessions.d/livesys-safyre` (creates greetd drop-in for `[initial_session] user="liveuser" command="/usr/bin/safyre-session"`; exact livesys hook confirmed in Task 6), `usr/libexec/safyre-install-post` (the `%post` body), `usr/share/applications/kitty.desktop` override with `NoDisplay=true` via `/usr/local/share/applications/kitty.desktop`, mimeapps default `x-scheme-handler/http(s)` + `text/html` → SafNet's desktop id.
- `safyre-install-post` does, in the target root: `dnf remove -y safyre-install anaconda\* livesys-scripts` (offline, `--setopt=clean_requirements_on_remove=True`, no network), delete the live overlay files above (the rules file, autostart, greetd live drop-in, `/usr/local/share/applications/kitty.desktop` is **kept**), `systemctl enable greetd.service safyre-setup.socket`, `systemctl set-default graphical.target`, assert `getent passwd | awk -F: '$3>=1000 && $3<60000'` is empty (fail the install otherwise).
- Test: `tests/images/post.bats` — runs `safyre-install-post` against a fake root with stub `dnf`/`systemctl` and asserts the removals/enables.

- [ ] **Step 1:** Write `tests/images/post.bats` (`removes live-only files`, `keeps kitty hidden`, `enables greetd and setup socket`, `fails if a person account exists`); add to `make test-scripts`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Write the files + spec subpackage; `make lint`.
- [ ] **Step 4:** `make test-scripts test-packages` → PASS (test-packages installs `safyre-install`, checks `pkaction --action-id org.safyre.install`).
- [ ] **Step 5:** Commit (safyre-os) `images: live-only install config and post-install cleanup`; (safyre-settings) `packaging: safyre-install subpackage`.

### Task 6: kiwi image description + local build (spike first)

**Files:**
- Create: `images/safyre-live.kiwi` (or `.xml`), `images/config.sh`, `images/root/` (symlink/copy of `images/live/` overlay), `images/build.sh <arch> <outdir>`, `images/README.md`
- Modify: `Makefile` (`make iso ARCH=…` runs `images/build.sh` in a privileged `fedora:45` podman container), `.gitignore` (`build/iso`)

**Interfaces:**
- Produces: `build/iso/Safyre-OS-<YYYYMMDD>-<arch>.iso`, volume id `Safyre-OS`; boot menu entries exactly as in Global Constraints; the Anaconda live-payload flag constant fed back into Task 3/4.

- [ ] **Step 1 (spike, throwaway notes → `images/README.md` "Findings"):** start from `fedora-kiwi-descriptions` (pagure `fedora-kiwi-descriptions`, branch f45) Workstation live profile; strip to `@core`, `@hardware-support`, `@networkmanager-submodules`, firmware, `safyre-desktop`, `safyre-release-identity-fedora`, `safyre-install`, `livesys-scripts`, `plymouth` + Safyre theme, `anaconda-core` minimal deps. Build aarch64 on a GitHub `ubuntu-24.04-arm` runner via a temporary `workflow_dispatch` job on branch `iso` (the Mac has ~8 GB free — not enough). Boot it in Mac KVM (`tests/vm/iso-check.sh`, Task 7, or by hand). Record: (a) the exact Anaconda invocation that installs the live OS non-interactively in F45 (`anaconda --cmdline --liveinst --kickstart` vs `liveimg --url=file:///run/initramfs/live/LiveOS/squashfs.img`), (b) the livesys hook for a custom session, (c) whether `nomodeset` + simpledrm runs meniscus, (d) ISO size per arch, (e) two real Anaconda logs (ok + failed-early) → Task 3 fixtures.
- [ ] **Step 2:** Turn the spike into the real description: branding (`config.sh` sets GRUB menu titles, removes Fedora strings from `/EFI/BOOT/grub.cfg` template, plymouth theme `safyre`), `kitty.desktop` hidden, no Flatpak/third-party repos (`dnf repolist` in image = fedora, updates, safyre copr), `config.sh`: `passwd -l root`, no users, `systemctl enable livesys livesys-late greetd`, `systemctl disable initial-setup` (and assert not installed).
- [ ] **Step 3:** Verify in an image check script `images/check-image.sh <iso>` (mounts the squashfs read-only): asserts no `blender`, `firefox`, `code`, `vivaldi-stable`, `flatpak` remotes, `initial-setup`, `plasma-setup`; `safyre-release-identity-fedora` installed; os-release NAME `Safyre OS`; `grep -ri fedora` over the ISO's `EFI/` + `boot/` menu files returns nothing user-visible; ISO size < 2147483648. Run → PASS.
- [ ] **Step 4:** Commit `images: Safyre live ISO (kiwi), both arches`.

### Task 7: CI build + VM check + draft release

**Files:**
- Create: `.github/workflows/iso.yml`, `tests/vm/iso-check.sh`, `tests/vm/qmp.py` (move the session-scratchpad QMP helper from the setup VM check into the repo)

**Interfaces:**
- Consumes: `make iso`, `images/check-image.sh`, autoinstall hook (Task 4).
- Produces: `tests/vm/iso-check.sh --iso F --arch A [--full] [--accel kvm|tcg] [--out DIR]` → exit 0 on pass; writes `DIR/{live.png,setup.png,serial.log,guest-checks.txt}`.

- [ ] **Step 1:** `iso-check.sh`: boot ISO in QEMU UEFI (OVMF / edk2-aarch64), 4 GB RAM, blank 32 GB qcow2 `vda`, `virtio-gpu`; wait for the live desktop (QMP screenshot after the meniscus log line on serial — add `console=ttyS0`/`ttyAMA0` + `systemd.journald.forward_to_console=1` to the boot entry via the ISO's edit path only for the check), save `live.png`. With `--full`: boot with `safyre.autoinstall=/dev/vda`, wait for poweroff/reboot, boot from `vda`, wait for greeter, save `setup.png`, power off, run guestfish checks on `vda`: no UID ≥ 1000 users, no `liveuser`, `rpm -q safyre-install anaconda-core livesys-scripts` all "not installed", `greetd.service` + `safyre-setup.socket` enabled, `/etc/vconsole.conf` present, meniscus greeter log contains its setup-mode line. Timeouts: kvm 20 min, tcg 120 min.
- [ ] **Step 2:** `iso.yml`: matrix `{x86_64: ubuntu-24.04, aarch64: ubuntu-24.04-arm}`; free disk (remove preinstalled SDKs); `make iso` in privileged fedora:45; `images/check-image.sh`; `iso-check.sh` (`--full --accel kvm` on x86_64; live-only `--accel tcg` on aarch64); upload ISO + screenshots as artifacts; final job (tags `iso-*` only) creates a **draft** release with both ISOs + `SHA256SUMS`.
- [ ] **Step 3:** Push branch `iso`, run the workflow via `workflow_dispatch` → both jobs green; download screenshots and look at them (live desktop with Install drop; setup drop after install on x86_64).
- [ ] **Step 4:** Commit `ci: build and check the ISOs, draft release`.

### Task 8: Ship

- [ ] **Step 1:** Push safyre-settings main (Task 3–5 commits); re-pin `packages/safyre-settings/fetch-sources.sh` to GitHub's tarball sha; bump; COPR build safyre-settings (+ `safyre-install` subpackage), `safyre-release-identity-fedora` (`copr-cli add-package-scm` like the Asahi identity, + its webhook → `gh secret set COPR_IDENTITY_FEDORA_WEBHOOK`), lockstep six `0.1.0-13`. All builds succeed on fedora-45 aarch64 + x86_64.
- [ ] **Step 2:** Merge `iso` to safyre-os main; tag `iso-<YYYYMMDD>`; workflow green; draft release created.
- [ ] **Step 3:** On the Mac (free ≥ 6 GB first: `target/` dirs): `tests/vm/iso-check.sh --iso <downloaded aarch64 iso> --arch aarch64 --full --accel kvm` → PASS; then by hand: try desktop, Install drop words, install, setup drop, log in.
- [ ] **Step 4:** Publish the draft release. README: new section "Try or install Safyre from an ISO" (download, VM settings: UEFI, 4 GB RAM, 32 GB disk; "erases the whole disk"; basic-graphics entry; tested in QEMU only for x86 PCs).
- [ ] **Step 5:** Update `~/TODO.md` (owner tests: try the ARM ISO in UTM/Parallels; Intel ISO on a real PC when available) and memory.
