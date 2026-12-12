# Safyre OS ISOs (ARM and Intel): design

_2026-12-11, approved by the owner the same day. Owner decisions are marked **(owner)**; everything else is Claude's call and can be overruled._

## 1. Intent

The owner wants other people to be able to install Safyre OS, not only on an Apple Silicon Mac with Fedora Asahi already on it. This step makes **two downloadable disc images: one for ARM (aarch64) and one for Intel/AMD PCs (x86_64) (owner)**. Someone boots one in a virtual machine or on a PC, tries Safyre, installs it, and on first start meets the setup drop shipped earlier today.

This is step 2 of the "own OS" image work. Step 1 (first-start setup) is shipped; step 3 is the Asahi-installer Mac image **(owner: this order)**.

As with setup, Safyre must **not feel like "another Linux distro" (owner)**: no installer forms, no technical words, a few calm steps.

## 2. Goals

- **Try first (owner: option A).** Booting the ISO starts Safyre straight away, live from the disc, with no login: the meniscus desktop, the app ring and Safyre's apps working, nothing written to the disk.
- An **"Install Safyre" drop** is on the live desktop (a bead/app in the ring, opened once automatically at start). It asks one thing, **which disk**, says plainly that the whole disk will be erased, then shows progress as a filling ripple and offers Restart.
- After restart, the installed system boots with **no user account**, so the setup drop (step 1) runs: name, password, done.
- Both ISOs are built automatically, published as downloads on the **safyre-os GitHub Releases page**, and each is checked by booting it in a VM before it's published.
- Works in common VMs: Asahi KVM/QEMU and UTM/Parallels on Macs (ARM ISO); QEMU/KVM, VirtualBox, VMware and GNOME Boxes (Intel ISO); and on real UEFI PCs (Intel ISO).

## 3. Non-goals

- Running on a bare Apple Silicon Mac (that is step 3, the Asahi image). The ARM ISO is for ARM VMs and generic ARM UEFI machines.
- Dual-boot, resizing other systems, manual partitions, encryption choice, picking a file system. First version is **erase-whole-disk only**.
- Legacy BIOS (non-UEFI) PCs.
- Creating a user, picking language/keyboard/time zone in the installer: setup and Settings own those.
- Any app not built for Safyre (see §6.6, owner).
- Translations (English only for now, as with setup).

## 4. Anti-goals (failure even if it works)

- Any Fedora/Anaconda screen, logo or wording shows during try or install (boot menu, splash, installer, error dialogs).
- Something gets erased that the person did not clearly pick, or the live session touches a disk before the person confirms.
- The installed system contains the live account, live auto-login, or installer leftovers, or skips the setup drop.
- An ISO is published that wasn't boot-tested.

## 5. Constraints and facts found

- The build machine at hand (the owner's Mac) is aarch64 with 8 GB RAM and ~8 GB free disk: too small to build images, and it can't build x86_64 natively.
- safyre-os is a **public** GitHub repo, so GitHub Actions gives free hosted runners on both arches (`ubuntu-24.04` x86_64 and `ubuntu-24.04-arm`), with `/dev/kvm` on Linux x86_64 runners.
- **GitHub Releases caps each file at 2 GiB.** The ISO must fit.
- COPR `safyre/safyre` already builds every Safyre package for fedora-45 **aarch64 and x86_64**.
- The ARM ISO uses **plain Fedora aarch64** (Fedora's kernel), not Fedora Asahi Remix: Asahi's kernel is for Apple hardware.
- **Identity on plain Fedora (Claude's call, from the builder check):** `safyre-release-identity` today is built from Asahi's identity package. The ISOs need a **PC/generic flavour** built from Fedora's own `fedora-release-identity-basic` the same way (os-release NAME "Safyre OS", hidden ID stays `fedora`), as the identity design already anticipated. The Asahi flavour is unchanged; step 3 reuses it.
- **ISO installs don't use `install.sh`** (they are Safyre from the start). Updates come through dnf/Settings → Updates and COPR like any Safyre machine. `install.sh`/`uninstall.sh` stay Mac/Fedora-upgrade tools and are not changed to accept non-Asahi aarch64 (Claude's call).
- Setup design requires: the image creates **no user**, root locked, and neither `initial-setup` nor `plasma-setup` installed, so `meniscus --greeter` sees zero people and enters setup. The installer must write the system keyboard layout (`/etc/vconsole.conf`, X11 keyboard conf) because meniscus follows it.
- meniscus ran fine in a KVM VM with virtio-gpu during the setup VM check (2026-12-11). Real PC GPUs (Intel/AMD/NVIDIA) and VirtualBox/VMware graphics are **untested**.
- Fedora builds its live media with **kiwi** (fedora-kiwi-descriptions); Fedora Asahi images are kiwi too, so step 3 can reuse this work.
- Fedora's live media create a temporary `liveuser` at boot (livesys-scripts), not inside the image, so a copy of the image root never contains it.
- Secure Boot works with Fedora's own signed shim, GRUB and kernel as long as nothing in the boot chain is rebuilt or unsigned.

## 6. Design

### 6.1 Approaches considered

For **what the ISO does** the owner picked **A, try first** over B (install-only screen), because it shows Safyre working on that machine before anything is erased.

For **how the disk gets written** (Claude's call):

1. **Fedora's installer (Anaconda) running hidden behind Safyre's drop (chosen).** The drop collects the disk; Anaconda runs non-interactively (text/cmdline mode, generated kickstart, live-image payload) and does partitioning, copying and the bootloader. Proven on both arches and with Secure Boot; nothing of its UI is shown. Cost: Anaconda is large, its progress output must be parsed, and errors must be translated into calm Safyre wording.
2. **Own installer (partition, copy, install GRUB/shim ourselves).** Full control and small, but bootloader + Secure Boot + two arches is where distros get bitten; high risk for little visible gain.
3. **Calamares.** A ready installer framework, but it's a Qt UI with its own look, which breaks the anti-goal, and theming it fully is as much work as option 1.

### 6.2 Building the images

- **kiwi** image descriptions live in safyre-os under `images/` (new), starting from Fedora's own live (Workstation-style) kiwi descriptions for fedora-45, trimmed to Safyre: Fedora base + `@core` + hardware/firmware groups suitable for a PC, NetworkManager, the Safyre COPR repo, `safyre-desktop` (Safyre apps only, see 6.6), `safyre-release-identity`, livesys-scripts, Anaconda (no GUI parts) and the new install drop.
- A **GitHub Actions workflow** (`.github/workflows/iso.yml`) builds both arches in a privileged Fedora 45 container on the matching runner. Triggers: **manual run and git tags `iso-*`** (Claude's call: not every push, since builds are slow and the ISOs are big).
- Output names: `Safyre-OS-<date>-aarch64.iso` and `Safyre-OS-<date>-x86_64.iso`, plus `SHA256SUMS`. Published to a GitHub Release only after the VM check passes (6.7).
- Each ISO must be < 2 GiB; the workflow fails if it isn't.
- Branding: two boot menu entries, **"Try Safyre OS"** and **"Try Safyre OS (basic graphics)"** (`nomodeset`, software rendering) for machines whose GPU meniscus can't drive (Claude's call, from the builder check: there is no separate install entry; install is always from the live desktop). No Fedora wording; ISO volume label `Safyre-OS`; Safyre Plymouth drop during boot (`safyre-plymouth-theme` in the live image).

### 6.3 The live session ("try")

- Boots straight to the Safyre (meniscus) session as the temporary live account, no password, no login screen. livesys-scripts gets a **Safyre session script** (or equivalent `/etc/greetd` live config) setting greetd's auto-login to meniscus for `liveuser`.
- Setup mode must **not** trigger in the live session (the live account exists, so there are people; auto-login bypasses the greeter anyway).
- The Install drop opens automatically once, a moment after the desktop appears; closing it leaves it as a bead in the ring.
- Everything else works as on an installed Safyre (Wi-Fi via Settings, SafNet, Files, Terminal), with changes lost on reboot.

### 6.4 The Install drop (`safyre-install`)

What the person sees, top to bottom, inside one drop:

```
            Install Safyre OS

     ( ○ )  Samsung SSD 980 · 500 GB
     ( ○ )  QEMU disk · 64 GB

   Everything on this disk will be erased.

              [ Install ]
```

- Lists **whole disks only**, by model name and size (no `/dev/` names, no partitions). Excludes the disc/USB the ISO booted from, and disks smaller than the minimum (Claude's call: 20 GB).
- If there is only one eligible disk, it is preselected. If none: "No disk big enough to install Safyre" and nothing else.
- **Install** is a single confirm; the warning line is always visible above it (no extra "are you sure?" dialog, matching setup's no-nag rule; the visible warning + pick is the confirmation).
- While installing: the drop fills like a rising ripple with a percentage; the desktop stays usable.
- On success: "Safyre is installed." and **Restart**. On failure: "Install didn't finish. Nothing else was changed." only if that is true, otherwise "Install didn't finish." — plus a **Details** bead that shows the log path. Full Anaconda logs are copied to `/tmp/safyre-install/` and the journal (`journalctl -t safyre-install`).
- Built **inside the safyre-settings repo** as a third binary (it reuses Settings' drawing, widgets and `Sys` layer; Claude's call, made while planning: no new repo), shipped as a `safyre-install` subpackage of safyre-settings in COPR and installed **only in the live image**. Root work goes through a small privileged helper reached via pkexec; a polkit rule allows it for the live account only (the rule ships in the live image, never in installed systems).

### 6.5 What the install writes

The helper generates a kickstart and runs Anaconda non-interactively with the live-image payload. Kickstart content (Claude's calls):

- `ignoredisk --only-use=<picked disk>`, `clearpart --all --initlabel --drives=<disk>`, `autopart --type=btrfs --nohome` (Fedora's default btrfs layout, EFI + /boot + btrfs root/home subvolumes), `bootloader` default (shim+GRUB, UEFI).
- `keyboard` and `lang` taken from the live session's current settings (English, US by default; whatever the person switched to in live Settings carries over).
- `timezone UTC` (setup sets the real one by geoip on first boot), `rootpw --lock`, **no `user` line**, `firstboot --disable`, `reboot` not set (the drop offers Restart).
- `%post`: remove the live-only bits (`safyre-install`, its polkit rule, livesys-scripts, Anaconda, the live greetd auto-login), make sure `greetd` + `safyre-greeter` are the display manager and `safyre-setup.socket` is enabled.

### 6.6 Only Safyre's own apps (owner)

- **The ISOs, and systems installed from them, include only apps built for Safyre (owner):** Settings, Files, SafNet (+ Search/Maps), Terminal, Battery, Image, Saf3D, Voice, and the desktop itself. **No Blender, kitty, Firefox, VS Code, Vivaldi, Element, Obsidian or MuseScore**, and no Microsoft/Vivaldi repos or Flathub apps are added. The owner will replace each removed app with a Safyre one later; the list is kept in `~/TODO.md`.
- Nothing is downloaded after first boot; there is no "big apps" service.
- `safyre-desktop` drops its Requires on kitty, Blender and Firefox. `install.sh` (Mac/existing Fedora path) installs those three explicitly instead, so **existing Macs are unchanged** (Claude's call: the owner's rule was stated for the ISOs).
- **kitty stays on the ISO as an engine only:** Safyre Terminal *is* kitty underneath (`safyre-terminal` Requires kitty) and the Niri fallback session needs it. Its own "kitty" app entry is hidden in the ISO images so the app ring only shows Safyre Terminal (Claude's call).
- Firefox's absence: SafNet is the browser; any `xdg-open` of web links must go to SafNet (builder checks the default handler).

### 6.7 Testing

- Workflow, per arch, before publishing: boot the ISO in QEMU (KVM on x86_64 runners; on the arm runner, KVM if available, otherwise TCG with a longer timeout), wait for the live desktop (screenshot via QMP), drive an unattended install to a blank virtual disk via a test hook in `safyre-install` (e.g. a kernel argument `safyre.autoinstall=/dev/vda`, honoured only in the live image, only with a single eligible disk), reboot from the disk, and check the setup drop appears (screenshot + `meniscus` log). Reuses the setup VM harness (`tests/vm`, qmp.py/serial.py).
- GitHub's ARM runners have no KVM, so (Claude's call, from the builder check): **x86_64 runs the full path in CI; aarch64 runs a live-boot-to-desktop check in CI (TCG)**. The workflow then creates a **draft** release. Claude runs the full ARM path (try, install, setup, log in) in Asahi KVM on the owner's Mac with the existing harness, and only then publishes the release. Nothing is published without both.
- Intel ISO on real hardware and in VirtualBox/VMware: **needs a PC/someone with one**; until then it ships labelled as tested in QEMU only.

## 7. Risks

- **PC graphics:** meniscus has never run on Intel/AMD/NVIDIA GPUs or VirtualBox/VMware virtual GPUs. If meniscus can't start, the live session must fall back (the existing "Safyre (Niri)" path or a text message) rather than a black screen; the builder decides the exact fallback.
- **Anaconda headless:** its non-interactive live-image path must work in Fedora 45 without a display; if not, the fallback is to drive it via its text UI or switch to approach 2 for the copy step only, and come back to the owner.
- **Image size:** firmware packages are large on x86_64; trimming may be needed to stay under 2 GiB.

## 8. Left to the builder

- Exact kiwi profile structure, package lists and trimming.
- How progress is read from Anaconda.
- The exact boot-menu wording beyond "no Fedora".
- Runner sizing, caching, and the release-notes text.
