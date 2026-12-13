# Safyre OS Mac image (Asahi installer): design

_2026-12-12, approved by the owner the same day. Owner decisions are marked **(owner)**; everything else is Claude's call and can be overruled. Research with sources: `docs/asahi-installer-research.md`._

## 1. Intent

Anyone with an Apple Silicon Mac should be able to install Safyre OS straight from macOS, the way Fedora Asahi Remix is installed today, without first installing Fedora and running `install.sh`. This is step 3 of the "installable images" work (step 1 setup screen and step 2 ISOs are shipped) **(owner: this order)**.

As everywhere in Safyre: **not "another Linux distro" (owner)**, only Safyre's own apps **(owner, 2026-12-11)**.

## 2. Goals

- **One line to paste into macOS Terminal (owner: approach A)**, e.g. `curl -L https://<safyre page>/install | sh`. Asahi's installer then runs, lists **"Safyre OS"**, asks how much space to give it, installs, and walks the person through the one Recovery restart Apple requires.
- After that restart and first boot: Safyre's boot splash, then the **setup drop** (name + password; Wi-Fi drops only if offline), then the meniscus desktop. Wi-Fi works on first boot (the installer copies the Mac's firmware).
- Only Safyre-built apps on the image (same rule and package list as the ISOs).
- The image is built automatically on GitHub (ARM runner), hosted on the **safyre-os GitHub Releases page**, and published only after Claude's VM check and **one real install on a Mac**.
- Installed systems update like any Safyre Mac: dnf / Settings → Updates from Fedora Asahi Remix repos + the Safyre COPR.

## 3. Non-goals

- Replacing or restyling Asahi's installer text in Terminal. It's Asahi's tool; we only add our entry.
- A Safyre USB/ISO route on Macs (approach B, below).
- Intel Macs. Macs with firmware or models Asahi itself doesn't support.
- Desktop variants, choices of apps, or a minimal "server" entry: one entry, "Safyre OS".
- A Safyre website beyond the one page that serves the script and data (the website is a separate roadmap item).

## 4. Anti-goals

- Claiming Asahi support or endorsement anywhere, or sending users to Asahi for help.
- An image that boots without Wi-Fi/sound/keyboard backlight etc. that Fedora Asahi has on first boot (Asahi policy: all supported hardware works on first boot).
- A stale image: Asahi delists/blames forks with old images; ours must rebuild regularly.
- Fedora/KDE wording or apps on the installed system (Plasma, plasma-setup, initial-setup, Fedora's own first-boot screens).

## 5. Constraints and facts found

- **How third parties plug in (verified):** host your own copy of Asahi's `bootstrap-prod.sh` with `INSTALLER_DATA` pointing at our `installer_data.json`; keep `INSTALLER_BASE`/`VERSION_FLAG` on Asahi's CDN (Ubuntu Asahi does exactly this). The JSON's `os_list` entry names the OS, the package zip URL, partitions (EFI from `esp/` with `copy_firmware` + `copy_installer_data`; Boot `boot.img`; Root `root.img`, `expand: true`), `boot_object: m1n1.bin`, `next_object: m1n1/boot.bin`, `supported_fw`. The zip holds `esp/`, `boot.img`, `root.img`, an `.icns` icon.
- **Fedora's tooling is reusable:** Fedora Asahi Remix builds with kiwi (`kiwi-descriptions`) and packages with `make-asahi-installer-package.sh` (splits the raw disk into esp/boot.img/root.img, fixes grub.cfg, zips, writes the JSON). Needs 7z, fdisk, fatcat, zip, zstd; builds on aarch64.
- **GitHub hosting works mechanically (verified):** release assets < 2 GiB each, no bandwidth limit; the installer follows the redirect once (HEAD) then range-GETs the final URL; GitHub's final URL accepts ranges (206) and still worked 400 s later. Remaining risk: the signed URL's ~1 h lifetime if a download takes longer than an hour. Untested with the real installer.
- **Size:** Fedora's minimal Mac zip is 1.07 GiB (root.img 4 GiB raw). Safyre's slim image should fit under 2 GiB; the build fails if not.
- **Asahi policy for forked installer images:** allowed but discouraged; we host, keep current and give first-line support; root UUID must be scrambled and root grown on first boot; all hardware working on first boot.
- **Identity:** the Mac image uses the existing `safyre-release-identity` (Asahi flavour); its daily rebuild already exists.
- **Setup:** the image must ship no user, root locked, no `initial-setup`/`plasma-setup` service (setup design §8), keyboard layout set (US default).
- **Testing:** GitHub has no Apple Silicon runners. The owner's Mac (M2 MBP 13") has macOS 181.6 GB + Safyre 42.8 GB, no unallocated space; a test install needs about 20 GB taken from macOS (free space inside macOS not yet known — owner to check).

## 6. Design

### 6.1 Approaches

- **A. Own entry in Asahi's installer (chosen, owner).** One Terminal line; Ubuntu Asahi's model. Simplest for the person installing. Cost: we host, keep it current, support it.
- **B. Asahi's "UEFI environment only" + a Safyre USB stick.** Asahi's preferred route, but needs a USB stick and Mac USB booting, and the Install drop would have to install into free space beside macOS (new, risky). Rejected.

### 6.2 The image

- **kiwi description `images/mac/`**, starting from Fedora Asahi Remix's own f45 kiwi description (its Asahi platform bits: kernel-16k, asahi-scripts, asahi-fwextract, update-m1n1, uboot-asahi, m1n1, firmware hooks, first-boot root grow + UUID scramble), with the desktop/package set replaced by the ISO's Safyre list (everything in `images/safyre-live.kiwi` except live/installer bits: no `safyre-install`, Anaconda, livesys), `safyre-release-identity` (Asahi flavour) instead of the Fedora flavour, Safyre Plymouth theme, greetd + safyre-greeter enabled, `safyre-setup.socket` enabled, graphical target, kitty entry hidden, SafNet as web handler, only fedora/updates/Asahi COPRs/Safyre COPR repos (no Flathub, no third-party).
- Shared Safyre bits between the ISO and Mac image (package list, overlay files, checks) are factored so both use one list (Claude's call; avoids the two drifting).
- **Packaging script** `images/mac/make-package.sh` adapted from Fedora's `make-asahi-installer-package.sh`: raw disk → `esp/`, `boot.img`, `root.img`, `safyre.icns` (from `art/logo.svg`) → `Safyre-OS-<YYYYMMDD>-mac.zip` + `installer_data.json`. Fails if the zip ≥ 2 GiB.
- `installer_data.json` entry: `name` "Safyre OS", `default_os_name` "Safyre OS", `icon` `safyre.icns`, `supported_fw` copied from Fedora's current prod entry at build time, `package` = the release asset URL, partitions as Fedora's (EFI 500 MB, Boot 1 GB, Root expand) with the Root minimum sized from the real image.

### 6.3 Hosting and the one line

- **GitHub Pages** for the `safyre-os` repo (branch/folder `site/` or `gh-pages`, builder's call) serves `install` (our bootstrap: Asahi's `bootstrap-prod.sh` with `INSTALLER_DATA` changed, nothing else; amended by owner decision 2026-12-12 (review I3): also `INSTALLER_DATA_ALT` = our JSON on main via raw.githubusercontent.com and `REPORT`/`REPORT_TAG` blank, so the bootstrap is Safyre-only: never Asahi's OS menu, no Asahi stats prompt) and `installer_data.json`. URL: `https://jbirkett831.github.io/safyre-os/install` until Safyre has its own domain (a custom domain later is a one-line change).
- The zip is a **GitHub Release asset** (`mac-<YYYYMMDD>` tags, separate from ISO releases). The JSON on Pages always points at the newest published zip.
- Fallback if real-installer testing shows the GitHub signed URL expiring mid-download: host the zip on a plain CDN (needs an owner account) — decided only if it happens.

### 6.4 Build, refresh, publish

- GitHub Actions workflow `mac-image.yml` on `ubuntu-24.04-arm` in a privileged Fedora 45 container: kiwi build → make-package → checks (6.5) → **draft** release with the zip + JSON. Triggers: manual and tags `mac-*`; plus a **weekly scheduled rebuild** so the image never goes stale (Asahi policy) — scheduled builds stay drafts until checked.
- Publishing = un-drafting the release and updating `installer_data.json` on Pages.
- **Which checks gate which release (Claude's call, from the builder check):** any **Fedora release bump**, and any change to the Asahi platform bits of the kiwi description need CI + the Mac KVM smoke test (and a real install once one is possible); the first release goes out as a preview after CI + the KVM smoke test (owner). **Weekly refreshes** (same Fedora release, same platform bits, only package updates) publish automatically when the CI checks pass: the workflow un-drafts the release and commits the new `installer_data.json` to Pages (`contents: write`). The previous zip stays on its release, so rollback = pointing the JSON back at it. This keeps the image current without a weekly manual step.

### 6.5 Testing

- **CI, every build:** image check (like `check-image.sh`): no people, root locked, no initial-setup/plasma-setup/Plasma/Flatpak/third-party repos, Safyre identity + apps present, asahi platform packages present, `esp/m1n1/boot.bin` present, zip < 2 GiB, JSON valid and pointing at the right asset.
- **Mac KVM smoke test (Claude, on the owner's Mac):** assemble a GPT disk from esp/boot.img/root.img and boot it under QEMU `-M virt -cpu host -enable-kvm` with UEFI (Asahi hardware drivers just won't bind): check first-boot root grow + UUID scramble, then the setup drop appears (reuses `tests/vm` harness). If the Asahi kernel/initrd won't boot under virt, record it and rely on the real install.
- **First release ships as a preview without a real install (owner, option B):** the install page and release notes say "Preview: tested in a virtual machine only". The preview label is removed after the first confirmed real install (by the owner or a reported user install). If users report failed downloads, move the zip to a plain CDN (6.3 fallback). **When a real install happens (owner or anyone), the checklist is:** on a Mac with ~20 GB free in macOS: run the one line, pick Safyre OS, finish the Recovery step, boot, setup drop, desktop; Wi-Fi, sound, keyboard, trackpad, sleep/wake, screenshots and Updates work. Then remove it via Asahi's documented uninstall (or keep it). Claude writes the exact steps for the owner.

## 7. Risks

- No real install before the first release (owner accepted, option B): Recovery step, firmware copy and the full download through the real installer are unverified until someone installs; mitigated by the preview label and the CDN fallback.
- The Asahi kernel may not boot in QEMU virt → VM check covers less; real install carries more weight.
- GitHub signed-URL lifetime vs slow downloads (6.3 fallback).
- Fedora Asahi's kiwi description may change between releases; the weekly build catches breakage early.

## 8. Left to the builder

- Exact kiwi structure and how the Safyre package list is shared with the ISO.
- Pages layout (gh-pages branch vs docs folder).
- The macOS uninstall instructions' wording (pointing at Asahi's docs on removing partitions, without claiming Asahi support).
