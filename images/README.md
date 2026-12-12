# Safyre OS live ISO (kiwi)

The Safyre OS live ISOs (aarch64, x86_64): boot straight into Safyre ("Try
Safyre OS"), with the Install drop opened once at start. UEFI only. Spike
findings (Task 6 Step 1) are kept below under "Findings".

## Files

| File | What it is |
|---|---|
| `safyre-live.kiwi` | kiwi description, flattened from Fedora's own (`fedora-kiwi-descriptions`, branch `f45`: `Fedora.kiwi`, `components/liveinstall.xml`, `components/boot.xml`, `repositories/core.xml`) and trimmed to Safyre: every Safyre app listed by name, `safyre-install`, Anaconda without UI (+ `rsync`), English only, no grub2-pc (`eficsm="false"`: no BIOS boot image) |
| `config.sh` | runs in the image root at build time: machine-id, GRUB defaults, root locked, asserts no people and no `initial-setup`/`plasma-setup`, livesys session `safyre`, enables livesys/livesys-late/greetd, graphical target, masks `flatpak-add-fedora-repos`, disables the openh264 repo, Plymouth theme `safyre` |
| `root/` | files copied into the image (kiwi overlay); see below |
| `grub.cfg.iso-template` | boot menu: one entry, `Try Safyre OS` (no basic-graphics entry yet, see Known gaps) |
| `iso-esp-excludes.yaml` | from Fedora: keeps `fb*.efi` and `fedora/` out of the ISO's EFI image |
| `live-root-excludes.yaml` | keeps the live initrd's dracut config out of the live root (so no installed disk gets it) |
| `local-repo.sh OUTDIR` | builds the packages not in COPR yet (safyre-release-identity-fedora, the six lockstep packages, safyre-settings + safyre-install from git) into a build-time repo |
| `build.sh ARCH OUTDIR [--local-packages\|--copr-only]` | the whole build, as root in a privileged `fedora:45` container |
| `check-image.sh ISO` | checks a finished ISO without mounting anything (below) |
| `spike/` | spike evidence: real Anaconda logs (Task 3 fixtures), the kickstarts used, the reboot shim |

`root/` (overlay):

| Path | Live only? | What |
|---|---|---|
| `usr/libexec/livesys/sessions.d/livesys-safyre` | yes (removed by the post) | greetd auto-login of `liveuser` into `safyre-session` |
| `etc/xdg/autostart/safyre-install.desktop` | yes | opens the Install drop once |
| `etc/polkit-1/rules.d/49-safyre-live-install.rules` | yes | liveuser may run the install helper without a password |
| `usr/libexec/safyre-install-post` | yes (removes itself) | post-install cleanup, run by the installer's kickstart `%post` |
| `etc/dracut.conf.d/90-safyre-live-initrd.conf` | build time only (not in the live root) | slimmer live initrd: no network boot, RAID/LVM, encryption, big GPU firmware |
| `etc/yum.repos.d/_copr:…safyre:safyre.repo` | no | the Safyre COPR, as `dnf copr enable` writes it |
| `usr/local/share/applications/kitty.desktop` | no | hides kitty's own entry (Safyre Terminal's engine) |
| `etc/xdg/mimeapps.list` | no | SafNet opens web links |

## Building

On a machine of the target arch with ~25 GB free and root (podman
`--privileged`: kiwi needs loop devices and chroot):

```
make iso ARCH=x86_64          # or aarch64; ISO_PACKAGES=--copr-only for COPR only
make check-iso ISO=build/iso/Safyre-OS-<YYYYMMDD>-x86_64.iso
```

Output: `build/iso/Safyre-OS-<YYYYMMDD>-<arch>.iso` + `.sha256` + `.packages`.
`build.sh` fails if the ISO is not under 2 GiB (2147483648 bytes) and prints
the biggest packages and ISO files.

Package sources: Fedora 45 + updates and the Safyre COPR, added with
`kiwi --add-repo` at build time only. `--local-packages` (default; env
`SAFYRE_LOCAL_PACKAGES=1`) also builds the not-yet-released packages from
this checkout (`local-repo.sh`; safyre-settings from `SAFYRE_SETTINGS_GIT` @
`SAFYRE_SETTINGS_REF`, default GitHub branch `iso`) into `safyre-local`
(priority 1, wins over COPR). `--copr-only` (`SAFYRE_LOCAL_PACKAGES=0`) is for
tag builds once COPR has everything. Neither build repo is in the image: the
image's enabled repos are `fedora`, `updates` and the Safyre COPR.

CI: `.github/workflows/iso.yml` builds both arches, runs `check-image.sh`,
then boots each ISO with `tests/vm/iso-check.sh` (x86_64: full path with KVM;
aarch64: live boot with TCG) and uploads the ISOs and screenshots as
artifacts. Triggers: manual (`workflow_dispatch`, input `local_packages`,
default on) and tags `iso-*` (always `--copr-only`; a tag also makes a
**draft** release with both ISOs + `SHA256SUMS` once both arch jobs pass).
While the workflow is only on branch `iso`, pushes to `iso` touching
`images/**`, `tests/vm/**` or the workflow build too (Ruling R8; Task 8 drops
that trigger at merge).

## Boot check (QEMU)

`tests/vm/iso-check.sh --iso FILE --arch A [--full] [--accel kvm|tcg]` boots
the ISO's own kernel + initrd with its own command line plus harness-only
arguments (see `tests/vm/README.md`). `--full` installs to a blank disk via
the autoinstall hook, boots the disk to the setup drop and checks it offline
(`tests/vm/guest-checks.sh`).

**Plymouth splash:** not checked automatically. iso-check saves `splash.png`
at the switch from the initrd (best effort). In QEMU with `virtio-gpu` no
splash frame shows at all (Task 7, aarch64 KVM, shipped command line,
screenshots every 0.7 s): the screen stays "Display output is not active"
from the firmware until meniscus draws the desktop, so `splash.png` is black.
Check the splash by eye on real hardware (or a VM with a firmware
framebuffer): boot the shipped `Try Safyre OS` entry unchanged and watch; the
Safyre drop must show between GRUB and the desktop, with no Fedora logo.

## check-image.sh

`images/check-image.sh ISO` needs `xorriso`, `mtools`, `erofs-utils` and `rpm`
and no root: it reads the ISO with `xorriso`, the EFI boot image (from the El
Torito catalogue) with `mtools`, and the live root `LiveOS/squashfs.img`
(erofs) in place with `dump.erofs --offset` (package list from the image's
own rpmdb). It checks: size < 2 GiB; volume label `Safyre-OS`; UEFI El Torito
image only (no BIOS image, no `i386-pc`/isolinux); exactly one menu
entry, `Try Safyre OS` and no `nomodeset` entry; no `fedora`/`anaconda` in any
GRUB config on the ISO or in the EFI image; kernel/initrd paths; every Safyre
app + `safyre-install` + livesys/Anaconda/rsync/kitty installed; no Blender,
Firefox, VS Code, Vivaldi, initial-setup, plasma-setup, grub2-pc,
glibc-all-langpacks, Flathub/third-party repo packages, other release
identity; os-release `NAME="Safyre OS"`; root locked, no people; repo files
only Fedora's + COPR, enabled = `fedora`, `updates`, COPR; no Flatpak
remotes, `flatpak-add-fedora-repos` masked; livesys/greetd/graphical/Plymouth
wiring and the Task 5 overlay present; no SPIKE-ONLY serial autologin or
serial getty; the live initrd dracut config not in the live root. Exit 1 on
any FAIL. CI runs it after each build (both arches) in a plain `fedora:45`
container.

## Boot files (for test harnesses)

Paths inside the ISO (Task 7 boots them directly with extra kernel args such
as `safyre.autoinstall=/dev/vda console=ttyS0`, never baked in):

| | aarch64 | x86_64 |
|---|---|---|
| kernel | `/boot/aarch64/loader/linux` | `/boot/x86_64/loader/linux` |
| initrd | `/boot/aarch64/loader/initrd` | `/boot/x86_64/loader/initrd` |
| GRUB menu | `/boot/grub2/grub.cfg` (+ `/EFI/BOOT/grub.cfg`) | same |
| live root | `/LiveOS/squashfs.img` (erofs) | same |

Kernel command line of `Try Safyre OS`: `quiet rhgb root=live:CDLABEL=Safyre-OS
rd.live.image`. The ISO carries no debug
access (no serial auto-login); a harness adds `console=…` and its own hooks on
the kernel command line.

## Known gaps

- **No "basic graphics" (`nomodeset`) boot entry** (Ruling R13b, owner): the
  first release ships only `Try Safyre OS`. With `nomodeset` meniscus either
  has no framebuffer at all (aarch64 virtio-gpu: black screen) or draws
  corrupt frames on simpledrm (Findings (c)); a broken entry is worse than
  none. Owner TODO: fix meniscus on simpledrm / no-KMS, then add the entry
  back (`grub.cfg.iso-template`, `check-image.sh`).
- **No fallback when the desktop cannot start**: if meniscus and ReGreet both
  fail, greetd restarts the login screen in a loop (black screen). Not fixed
  here (needs a greeter-side change, not an image change).

## Sizes

CI run <https://github.com/JBirkett831/safyre-os/actions/runs/48962314340>
(commit 4e074a0, 2026-12-12), both arches built and passed
`check-image.sh`:

| Arch | ISO bytes | of the 2 GiB cap | live root (erofs) | initrd | kernel | packages |
|---|---|---|---|---|---|---|
| aarch64 | 1,810,294,784 | 84.2 % | 1,630,605,312 | 110,876,094 | 17,652,072 | 957 |
| x86_64 | 1,646,278,656 | 76.6 % | 1,500,311,552 | 65,186,814 | 19,274,088 | |

Against the spike (aarch64 89.6 %, x86_64 82.2 %) this adds every Safyre app,
safyre-install and rsync, and saves with `glibc-langpack-en` (not all
langpacks) and the live-only dracut config (aarch64 initrd 289 → 111 MB). No
firmware was trimmed. Biggest packages left: kernel-core, qcom-firmware
(aarch64), llvm-libs, mesa-vulkan-drivers, nvidia-gpu-firmware, webkitgtk6.0.


## Findings (spike, 2026-12-12)

CI run: <https://github.com/JBirkett831/safyre-os/actions/runs/48946601072>
(commit e777b95 + workflow trigger fix), both arches **success**, ~10 min of
kiwi each. Boot tests: aarch64 only, QEMU + KVM on the Mac
(`-M virt,gic-version=host -accel kvm -cpu host`, 3.5 GB RAM, edk2
`QEMU_EFI-silent-pflash.raw`, ISO as `scsi-cd`, blank sparse 32 GB qcow2 as
`virtio` disk, **no network** (`-nic none`), serial console + QMP).

### Workflow trigger (Ruling R8)

`gh workflow run iso-spike.yml --ref iso` was refused:
`HTTP 404: workflow iso-spike.yml not found on the default branch`. The
`push: branches: [iso]` trigger with a `paths:` filter (`images/**`, the
workflow file) worked and is what ran the build.

### (a) Installing the live OS with Anaconda, no UI

**What works (proven, F45, anaconda 45.30):**

```
PATH=<dir with a systemctl shim>:$PATH anaconda --cmdline --kickstart /path/ks.cfg </dev/null
```

(The shipped helper adds `--nosave=all`: Anaconda copies its logs to
`/var/log/anaconda` and the kickstart to `/root/original-ks.cfg` *after*
`%post`, so the post script can't remove them. The kickstart's post section
is `%post --erroronfail`: a failing `safyre-install-post` fails the install;
without it Anaconda only logs the failure and says `Complete!`.)

with this payload line in the kickstart (the live-payload constant for Task 3):

```
liveimg --url=file:///run/initramfs/live/LiveOS/squashfs.img
```

- The file is the ISO's `LiveOS/squashfs.img`; on F45 it is **erofs**, not
  squashfs (`blkid`: `TYPE="erofs"`), and `/run/initramfs/live` is where dracut
  mounts the ISO. Anaconda mounts it with `mount -t auto -o ro` (erofs is
  detected) and copies it with `rsync` ("Nothing to download" for `file://`).
  It copies the pristine image, not the running overlay, so nothing the live
  session changed at run time (liveuser, livesys edits, greetd auto-login) is
  copied.
- Full kickstart used: `spike/ks-ok.cfg` (cmdline, liveimg, ignoredisk
  --only-use=vda, clearpart --all --initlabel --drives=vda, zerombr, autopart
  --type=btrfs --nohome, bootloader, keyboard --vckeymap=us --xlayouts=us,
  lang en_US.UTF-8, timezone UTC --utc, rootpw --lock, firstboot --disable,
  selinux --enforcing, a `%post`; no user/url/repo/network/reboot). All
  accepted; `%post` ran in the target. Exit code 0, **141 s** for the whole
  install on KVM, offline (no network device at all).
- **`--liveinst` does not work with a kickstart.** Anaconda ignores
  `--kickstart` (and `inst.ks`, `/run/install/ks.cfg`) when `--liveinst` is
  given (`pyanaconda/startup_utils.py`: `if options.ksfile and not
  options.liveinst`). Proof: `anaconda --cmdline --liveinst --kickstart
  spike/ks-liveinst.cfg` stopped with "mandatory spokes are not completed:
  Installation Destination, Root password, User creation" and showed
  `America/New_York`, not the kickstart's UTC. Nothing was written to disk.
  The `liveinst` wrapper itself also says "Kickstart is not supported on Live
  ISO installs".
- **Without `--liveinst`, Anaconda thinks it owns the machine (BOOT_ISO
  mode).** Consequences seen:
  1. **It reboots the live system when it exits** (`systemctl --no-wall
     reboot` from `exitHandler`, because the kickstart has no `reboot` line;
     the other choices `shutdown`/`halt`/`poweroff` are no better). This
     happened for real in the first failed run. The spike swallowed it with a
     `systemctl` shim first in `PATH` (`spike/spike-systemctl`: refuses
     `reboot|poweroff|halt|kexec`, passes everything else to
     `/usr/bin/systemctl`); Anaconda finds `systemctl` through `PATH`
     (`subprocess` with its own env). Logged as `spike-shim: refused
     systemctl --no-wall reboot` in both the OK and the late-failure run.
     **Needs a ruling** (see Concerns).
  2. On a failure during the install it prints the error, **sleeps 180 s**,
     then exits 1 (`pyanaconda/exception.py`, `time.sleep(180)` in cmdline
     mode). The helper must not wait on it for the failure message.
  3. It runs `hwclock --hctosys --utc`, `systemctl start chronyd`,
     `auditctl -e 0` and `setfont eurlatgr` on the live system. Harmless in
     the VM; the desktop stayed up and usable during the install
     (`build/spike/shot-03-during-install.png`), no VT switch.
  4. After a failure the target stays mounted (`/mnt/sysroot`,
     `/mnt/sysimage`); a retry must unmount first (`anaconda-cleanup` from the
     `liveinst` wrapper does this).
- **Package set.** `anaconda-core` + `anaconda-tui` (core Requires tui) were
  enough to start, but **`rsync` is required** for the live-image payload and
  is not pulled in (only `anaconda-install-env-deps` Requires it): the first
  run failed after partitioning with `Failed to install image: [Errno 2] No
  such file or directory: 'rsync'` (that run is `spike/anaconda-fail-late.log`).
  Step 2 adds `rsync`. Other things `anaconda-core` drags in that matter to
  Safyre: **`flatpak` + `flatpak-libs`** (hard Requires), `libreport-anaconda`,
  `python3-*`, `NetworkManager-team`, `teamd`, `chrony`. **Do not install `anaconda-live`**: it Requires
  `anaconda-webui`, which Requires cockpit and `firefox` (or slitherer). The
  spike `<ignore>`s anaconda-live/webui/gui.
- **No display needed.** All runs were from a root shell on the serial console
  with no `DISPLAY`/`WAYLAND_DISPLAY`. Only on the exception path it tries GTK
  and prints `Authorization required, but no authorization protocol
  specified` (Xwayland of the live session); harmless.
- **Env the `liveinst` wrapper sets that the helper should copy:**
  `ANACONDA_PRODUCTNAME` (from `/etc/system-release`), `ANACONDA_PRODUCTVERSION`,
  `ANACONDA_ISFINAL=true`, plus `setenforce 0` during the run, `modprobe` of
  dm/raid/vfat modules, `anaconda-cleanup` before. Without
  `ANACONDA_PRODUCTNAME` the banner says `anaconda 45.30-1.fc45 for anaconda
  bluesky (pre-release)` and **the UEFI boot entry is named `anaconda`**
  (`efibootmgr`: `Boot0004* anaconda …\EFI\fedora\shimaa64.efi`). The spike
  ran with SELinux enforcing and the install worked.
- **Progress on stdout** (for Task 3's parser, see `spike/anaconda-ok.log`):
  `Configuring storage` → `Creating disklabel on /dev/vda` → `Creating ext4 on
  /dev/vda2` / `Creating btrfs on /dev/vda3` (x3) / `Creating efi on
  /dev/vda1` → `Running pre-installation scripts` → `Running pre-installation
  tasks` → `Installing the software` → `Synchronizing writes to disk` →
  `Installing software...` → `Installing software N%` (0 … 92, with jumps) →
  `Configuring storage` → `Installing boot loader` → `Performing
  post-installation setup tasks` → `Importing certificates` → `Configuring
  installed system` → `Writing network configuration` → `Creating users` →
  `Configuring addons` → `Generating initramfs` → `Storing configuration files
  and kickstarts` → `Running post-installation scripts` → `Finalizing
  installation` → `Complete!` → `Installation complete. Press ENTER to quit:`
  (stdin is `/dev/null`, so it exits 0). The first line that touches the disk
  is `Creating disklabel on …`. Kickstart errors come before any of this
  (`An error occurred during reading the kickstart file:` …, exit 1, no
  partitioning, no reboot attempt). Late errors: `Running in cmdline mode, no
  interactive debugging allowed.` / `The exact error message is:` / message /
  `The installer will now terminate.`, then 180 s, exit 1.

**The installed disk boots** (shim + GRUB from the ESP, `Safyre OS` in the
BLS titles and os-release, hostname `safyre`, root `!` locked, no liveuser, no
people at all, SELinux enforcing, 2.0 GB used on btrfs `compress=zstd:1`,
EFI 600 MB + /boot ext4 2 GB + btrfs root). What it comes up as:

- **`multi-user.target`, text login on tty1** (kmscon,
  `build/spike/shot-04-installed-boot.png`): Anaconda reset the default target
  (the image's `graphical.target` was not kept; the kickstart has no `xconfig
  --startxonboot`). After `systemctl set-default graphical.target` +
  `isolate`, greetd started and **meniscus showed first-start setup** ("your
  name" / "password", `shot-05-installed-graphical.png`). Task 3/5: add
  `xconfig --startxonboot` to the kickstart or `systemctl set-default
  graphical.target` in `safyre-install-post`.
- Live-image leftovers seen (Task 5's cleanup): `livesys-scripts` installed
  and `livesys`/`livesys-late` enabled (inactive: they need `rd.live.image`),
  `/etc/sysconfig/livesys`, `livesys-safyre`, `anaconda-core` + `anaconda-tui`,
  `flatpak` with **`flatpak-add-fedora-repos.service` enabled → `flatpak
  remotes` shows `fedora system,oci`** (against "no Flatpaks"),
  `/var/log/anaconda/*`, `/root/anaconda-ks.cfg`, the SPIKE-ONLY serial
  autologin drop-in and enabled `serial-getty@ttyAMA0`, the UEFI entry named
  `anaconda`, BLS `grub_class fedora` (icon class only). Not leftovers:
  greetd is the display manager, `safyre-setup.socket` enabled, keyboard
  (`/etc/vconsole.conf` `KEYMAP="us"`, `/etc/X11/xorg.conf.d/00-keyboard.conf`)
  and `LANG="en_US.UTF-8"` written, `/etc/localtime` → UTC, no
  `initial-setup`/`plasma-setup`.

### (b) livesys hook, live auto-login

- livesys-scripts 0.9.7 (F45): `livesys.service` (`ConditionKernelCommandLine=
  rd.live.image`, `Before=display-manager.service`) runs
  `/usr/libexec/livesys/livesys-main` once per boot. It creates `liveuser`
  (no password, wheel), clears root's password, then sources
  `/etc/sysconfig/livesys` and, if `livesys_session="<name>"`, sources
  `/usr/libexec/livesys/sessions.d/livesys-<name>`, then
  `/var/lib/livesys/livesys-session-extra` if present. `livesys-late` handles
  `liveinst`/`textinst` cmdline words and
  `/var/lib/livesys/livesys-session-late-extra`.
- Safyre: `config.sh` writes `livesys_session="safyre"` and enables
  `livesys`, `livesys-late`, `greetd`; `root/…/sessions.d/livesys-safyre`
  appends to Safyre's greetd file (the one `greetd.service.d/safyre.conf`
  starts greetd with):

  ```toml
  [initial_session]
  user = "liveuser"
  command = "env XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=safyre XDG_CURRENT_DESKTOP=meniscus /usr/bin/safyre-session"
  ```

  (the same idea as Fedora's `livesys-cosmic`, which appends
  `[initial_session]` to cosmic-greeter's greetd file). It is a run-time edit
  of the overlay, so it is never in the image Anaconda copies (checked: the
  installed `/usr/share/safyre/greetd/config.toml` has no `initial_session`).
- **Proven:** boots straight to the meniscus desktop, no login
  (`shot-02-live.png`): `loginctl` session 1 `liveuser seat0 tty1 user`,
  processes `greetd --session-worker` → `bash /usr/bin/safyre-session` →
  `meniscus --backend tty --session`, swayidle, polkit agent. About 60 s from
  power-on to desktop on KVM. Setup mode does not trigger (liveuser exists).
- When the initial session dies, greetd falls back to `safyre-greeter`
  (meniscus greeter, then ReGreet). Seen in (c).

### (c) Basic graphics (`nomodeset`)

- **Plain path** (`Try Safyre OS`, `-device virtio-gpu-pci`, no virgl):
  `virtio_gpu` KMS + Mesa **llvmpipe** (`GL Renderer: "llvmpipe (LLVM 23…)"`,
  GLES 3.2, 1280x800). Works, cursor and redraws fine (`shot-13`). First frame
  takes ~0.6 s to draw in software.
- **`nomodeset` + `virtio-gpu-pci` on aarch64: black screen.** No `/dev/dri`
  at all: edk2's virtio-gpu GOP has no linear framebuffer, so there is no
  simpledrm; meniscus' initial session fails, greetd's `safyre-greeter` falls
  back to ReGreet in cage, which fails too, greetd restarts in a loop
  ("Display output is not active", `shot-07`). A VM-config artefact, but it
  is exactly Review Focus 5's black screen: nothing tells the person.
- **`nomodeset` + `-device ramfb`** (linear EFI framebuffer, like a PC's
  efifb): `simple-framebuffer` → `/dev/dri/card0`, meniscus starts on it with
  llvmpipe (800x600) and shows the desktop (`shot-09`), **but redraws are
  broken**: after the pointer moves, everything outside the damaged rectangles
  turns black (`shot-11`). Meniscus logged `frames=1` and `failed to create
  signaled syncobj … Operation not supported`; it looks like a damage /
  buffer-age problem on the dumb-buffer path (simpledrm has no cursor plane, so
  the cursor is drawn into the frame). Needs a meniscus fix (full redraw when
  the buffer age is unknown/0) before the basic-graphics entry is usable.
  x86_64 `-vga std` + `nomodeset` was not run (no x86 KVM here; Task 7 CI).
- The boot menu is plain GRUB text: `GRUB version 2.12` header, entries `Try
  Safyre OS` / `Try Safyre OS (basic graphics)` (`shot-08`). No Fedora words.

### (d) ISO size per arch

| Arch | ISO bytes | GiB | of the 2 GiB cap |
|---|---|---|---|
| aarch64 | 1,924,515,840 | 1.79 | **89.6 %** |
| x86_64 | 1,764,210,688 | 1.64 | 82.2 % |

aarch64 inside: `LiveOS/squashfs.img` (erofs lzma) 1,566,400,512;
**`boot/aarch64/loader/initrd` 289,301,053** (kiwi's dmsquash initrd; Fedora's
live initrds are far smaller); kernel 17.6 MB; EFI image 30 MB. 889 packages.
Biggest levers for Step 2 if needed: the initrd (dracut `hostonly=no` with all
modules and firmware), `glibc-all-langpacks` (→ `glibc-langpack-en` + a few),
`qcom-firmware`/`*-firmware` on aarch64, `kmscon`. Adding SafNet + Files
(see below) grows it.

### (e) Anaconda logs (Task 3 fixtures)

In `spike/`, unedited (no trimming was needed; they are small):

| File | What |
|---|---|
| `anaconda-ok.log` | stdout+stderr of the successful install (exit 0) |
| `anaconda-ok-anaconda.log` | its `/tmp/anaconda.log` |
| `anaconda-ok-packaging.log` | its `/tmp/packaging.log` (rsync command, `rsync progress: N%`) |
| `anaconda-fail-early.log` | stdout of `--only-use=vdz` / `--drives=vdz` (disk does not exist): kickstart error, exit 1, disk untouched |
| `anaconda-fail-early-anaconda.log` | its `/tmp/anaconda.log` |
| `anaconda-fail-late.log` | bonus: failure after partitioning (no `rsync`), exit 1 after 180 s |
| `anaconda-fail-late-anaconda.log` | its `/tmp/anaconda.log` |
| `ks-ok.cfg`, `ks-fail.cfg`, `ks-liveinst.cfg` | the kickstarts |
| `spike-systemctl` | the reboot shim used for the runs |

All runs: aarch64 live ISO from run 48946601072, KVM, no network, SELinux
enforcing, `ANACONDA_PRODUCTNAME` not set.

### Other notes for Step 2 / Tasks 3–5

- **SafNet and Safyre Files are not on the ISO**: nothing Requires or
  Recommends `safnet` (and `safyre-files` only via safnet's Recommends). The
  kiwi list must name `safnet` and `safyre-files`. `kitty` is there (engine of
  Safyre Terminal) with its own `kitty.desktop` still visible.
- **x86_64 ISO also has a legacy BIOS boot image** (kiwi log: "Legacy BIOS
  boot", "Creating bios image"; `grub2-pc` is in the list as in Fedora's
  description). The global constraint is UEFI only: Step 2 should drop
  `grub2-pc*` and check kiwi still builds with `firmware="uefi"`.
- The ISO's `EFI/fedora/` folder and `grubaa64.efi` names are Fedora's signed
  shim/GRUB layout (must stay for Secure Boot); not shown on screen.
- `kmscon` provides the text console (installed system's tty1 login is
  kmscon).
- The local repo (`local-repo.sh`) is only passed to kiwi with `--add-repo`
  (imageinclude false). On the installed system `/etc/yum.repos.d` held only
  the COPR file from `root/` (no `safyre-local`); `dnf repolist` was not run
  (no network in the VM): Step 2's check.
- Downloading the 1.9 GB artifact with `gh run download` ran at ~0.4 MB/s
  here; parallel ranged `curl` of the artifact's blob URL (24 streams) took
  ~3 min.
