# images/mac: the Safyre OS Mac image

Kiwi description for the Safyre OS Asahi-installer image (Apple Silicon Macs),
derived from Fedora Asahi Remix's f45 description, and the scripts that turn
it into an Asahi installer package.

- `upstream/`: unmodified reference copies (config.xml, config.sh, base.xml,
  minimal.xml, make-asahi-installer-package.sh). `COPYING` is GPL-3.0 (upstream).
- `repositories/`, `components/boot.xml`, `post_bootstrap.sh`,
  `pre_disk_sync.sh`, `root/etc/fstab.script`: vendored unchanged.
- `config.xml`, `components/safyre.xml`, `config.sh`: the Safyre profile
  (adapted). The app list is `../safyre-packages.xml` (shared with the ISO,
  via the `safyre-packages.xml` symlink).
- `root/`: overlay. The installed-system files shared with the ISO (Safyre
  COPR repo file, kitty hidden, SafNet as web handler) are copies of
  `../root/` (tests/images/mac-package.bats fails if they drift), plus the
  root UUID scramble (below).
- `build.sh OUTDIR [--copr-only|--local-packages]`: kiwi (oem, profile
  Safyre) + `make-package.sh`, as root in a privileged Fedora 45 aarch64
  container with the host's `/dev` (`make mac-image`; CI:
  `.github/workflows/mac-image.yml`, which also drafts the release; see
  `scripts/mac-publish.sh`, `scripts/mac-rollback.sh`, `site/`).
- `make-package.sh RAW OUTDIR`: raw disk -> `Safyre-OS-<YYYYMMDD>-mac.zip`
  (`esp/`, `boot.img`, `root.img`, `safyre.icns` made from `art/logo.svg`),
  `.sha256`, `installer_data.json` (`package` = `$SAFYRE_PACKAGE_URL` or the
  zip name) and `...-mac-esp.img.zst` (the ESP as kiwi made it; for the KVM test
  only; released as an asset, the installer ignores it). Fails if the zip is not under 2 GiB (build.sh prints the
  biggest packages first).
- `supported-fw.sh RELEASE`: `supported_fw` from Fedora Asahi Remix RELEASE's
  entry (Minimal preferred) in Asahi's live prod installer data; fails if it
  can't be fetched/parsed or is empty. No fallback list.
- `check-image.sh ZIP JSON`: offline checks (`make check-mac-image ZIP=...`).
- `../../tests/vm/mac-check.sh ZIP`: the KVM smoke test (replaced Task 1's
  `spike-vm.sh`; see tests/vm/README.md).

## Root UUID scramble

Asahi's policy for installer images: every install gets its own root file
system UUID. Fedora Asahi Remix has no such step (see Findings), so Safyre
adds one. The image's BLS entry says `root=UUID=<build fsid>` and fstab names
it for `/` and `/home`, so the change has to happen before the root is
mounted, and everything naming the old UUID has to follow.

How (`root/usr/libexec/safyre-root-uuid`, one script, two steps):

1. **initrd** (`safyre-root-uuid-initrd.service`, from the dracut module
   `root/usr/lib/dracut/modules.d/90safyre-root-uuid`, always included via
   `root/etc/dracut.conf.d/90-safyre-root-uuid.conf`; ordered before
   `initrd-root-device.target`, `systemd-fsck-root` and `sysroot.mount`).
   Waits for the `root=UUID=X` device. If its btrfs superblock has no
   `METADATA_UUID` flag (a fresh image), it writes a udev rule in
   `/run/udev/rules.d` that keeps `/dev/disk/by-uuid/X` on that device, then
   runs `btrfstune -M <random>`: a superblock-only change (the old fsid stays
   as `metadata_uuid`, no metadata rewrite, done in milliseconds), and
   retriggers udev. The root mounts by the old name as planned; `/run` (and
   the rule) carries into the real root, so fstab's old UUIDs still work for
   the rest of this boot.
2. **finish** (`safyre-root-uuid.service`, every boot after local-fs; a
   no-op once done). Reads `metadata_uuid` (old) and `fsid` (new) of `/` and
   rewrites old -> new in `/etc/fstab`, `/etc/kernel/cmdline`,
   `/etc/default/grub`, `/boot/grub2/grubenv`, `/boot/grub2/grub.cfg`, the
   ESP grub.cfg and `/boot/loader/entries/*.conf` (same-length `sed -i`
   per file = temp file + rename, then fsync; fstab first, boot entries last).

Why this way:
- `btrfstune -M` vs `-u`: `-u` rewrites every metadata block (slow, and a
  power cut needs a resume); `-M` is one superblock write, needs kernel >= 5.0
  (we ship 7.x); GRUB never reads the btrfs root (it reads /boot, ext4).
- No marker files: "needs scrambling" = the superblock lacks
  `METADATA_UUID`. A power cut before the write leaves the image UUID, so
  the next boot simply tries again; after it, the flag is set.
- Self-healing: if the boot entry still names the old UUID (finish was
  interrupted, or a kernel update copied the first boot's `/proc/cmdline`),
  the initrd finds the root by `metadata_uuid` and adds the old name again;
  finish then fixes the files. On every boot of a scrambled root the old name
  is added as a low-priority (`link_priority=-100`) alias, so a missed
  reference can never stop a boot. A device that still really has the old
  UUID (not scrambled) always wins over the alias and over a metadata_uuid
  match.
- Never blocks a boot: no root= UUID, a non-btrfs root, a device that never
  shows up (300 s) or a `btrfstune` failure all just log and go on.
- Labels/PARTUUIDs were rejected: the label is `fedora` (same as Fedora's
  installs on the same Mac) and the installer makes the partitions, so no
  stable unique name exists at build time.
- **Not supported: two installs of the same build on one Mac.** The root
  UUIDs differ after first boot, but the `/boot` ext4 UUID and the ESP
  volume id stay as built (as Fedora's), so one install's ESP GRUB
  (`search --fs-uuid`) can pick the other's /boot; scrambling /boot is out of
  scope. Different builds (and Safyre next to Fedora or macOS) are fine.

Tests: `tests/images/mac-root-uuid.bats` (real btrfs images + btrfstune,
stub udev: first boot, rerun, stale entry, later boot, second install, no
root=UUID, missing device, non-btrfs, btrfstune failure, finish rewrite +
idempotence). End to end in a VM: Task 4 (`fsid` != build UUID after first
boot, `metadata_uuid` == build UUID, second boot still reaches the greeter,
no file on / or /boot names the build UUID).

## Findings

### Upstream
- https://forge.fedoraproject.org/asahi/kiwi-descriptions.git, branch `f45`,
  commit `cfca689774f52563c6c3ce992b10a09d48e7663d` (2026-09-08), GPL-3.0.
  (pagure.io/fedora-asahi/kiwi-descriptions is stale: no f45 branch.)
- Packaging script: `make-asahi-installer-package.sh` from the same commit.
- Install bootstrap: `upstream/bootstrap-prod.sh` is Asahi's
  https://github.com/AsahiLinux/asahi-installer/blob/ba24e80b74ad292a1008f4e2032fadd4707543fc/scripts/bootstrap-prod.sh
  (asahi-installer commit `ba24e80b74ad292a1008f4e2032fadd4707543fc`, 2025-05-15, MIT; still
  current on 2026-12-12). `site/install` is that file with only
  `INSTALLER_DATA` (our Pages JSON), `INSTALLER_DATA_ALT` (our JSON on main,
  raw.githubusercontent.com) and `REPORT`/`REPORT_TAG` (blank: no Asahi stats
  prompt) changed (owner decision 2026-12-12, review I3: Safyre-only bootstrap);
  tests/scripts/mac-publish.bats diffs them.

### Build (CI run 49020940525, `ubuntu-24.04-arm`, both variants succeeded)
| | stock (Minimal) | safyre |
|---|---|---|
| zip (artifact metadata) | 1,155,332,885 B (1.08 GiB) | 1,395,212,144 B (1.30 GiB) |
| root.img (btrfs, sparse) | 5,027,921,920 B | 5,027,921,920 B |
| root.img allocated | n/a | 1,877,344,256 B (1.75 GiB) |
| root.img compressed in zip | n/a | 1,265,993,257 B |
| packages | 828 | 918 |

Zip is 65% of the 2 GiB limit for the Safyre variant: ~0.74 GiB headroom.
The root.img size (4.68 GiB) is set by the kiwi `size` in the description,
not by content; the installer expands it (`expand: true`).
Safyre variant: `safyre-release-identity` 45-0.17.s1 (Asahi flavour) comes from
COPR safyre/safyre (fedora-45-aarch64); it Provides
`fedora-asahi-remix-release-identity` and Obsoletes `...-identity-basic`.

### Platform facts
- Root grow: no service. kiwi `fsmountoptions` `x-systemd.growfs` on the btrfs
  root makes `systemd-growfs-root.service` grow it at mount; the installer
  grows the partition (`expand: true`). No growpart.
- UUID scramble: NOT present upstream (not in the description, asahi-scripts,
  dracut-asahi, fedora-asahi-remix-scripts). Every install has the same fixed
  root UUID. **Later tasks must add a first-boot scramble** (btrfs needs it
  unmounted: initrd hook or `btrfstune -m`/`-u`) or record a deviation.
- Firmware: `dracut-asahi` (module 99asahi-firmware) loads vendor firmware from
  the ESP in the initramfs (needs the `asahi,efi-system-partition` variable,
  only set by m1n1/U-Boot on real hardware). `update-m1n1` writes
  `m1n1/boot.bin` on the ESP (called from config.sh; post_bootstrap.sh touches
  `/boot/efi/.builder`).
- First-boot units upstream: `asahi-setup-swap-firstboot.service`,
  `asahi-extras-firstboot.service` (skips unless `/boot/efi/asahi/extras/*.rpm`).
  `initial-setup` is only for non-desktop profiles; we drop it.
- Images use 4096-byte sectors (`target_blocksize=4096`): split with
  `fdisk -b 4096`, as upstream does.
- CI: kiwi oem in docker needs `-v /dev:/dev` (else KiwiMappedDeviceError, run
  49020322763).

### KVM boot (owner's Mac, `spike-vm.sh`, QEMU virt + edk2, 15:12-15:15)
Sparse GPT disk (ESP 500 MiB, Boot 1 GiB, Root 7.7 GiB partition) built from the
safyre zip + ESP image. Result: the Asahi 16k kernel (7.3.4-401.asahi.fc45)
and initrd boot under `-cpu host -enable-kvm` with no initrd changes needed
(virtio works). Userspace up in ~7.5 s; `systemd-growfs-root` ran; greetd
started; `safyre-setup.socket` listening and the helper answered the greeter;
screenshot shows the setup drop (name + password).
- Grow check (btrfs superblock of partition 3, before vs after):
  total_bytes 5,027,921,920 -> 8,249,147,392 (fills the 7.7 GiB partition;
  serial: `Successfully resized "/" to 7.6G`), generation 19 -> 26.
  fsid before = after = `68821f03-7638-4957-a572-389dba4890dc`: no scramble,
  as expected.
- Expected VM-only noise: `Missing asahi,efi-system-partition variable,
  firmware will not be loaded` (no m1n1); presets for the firstboot units
  failed read-only in the initrd.
- Evidence (untracked, `.superpowers/sdd/.../vm/`): serial.log, shot-120.png,
  root-before.txt, root-after.txt.

### Changes for later tasks
- Task 3/4: add our own UUID scramble (see above); the VM check should assert
  fsid != 68821f03-... and total_bytes == partition size.
- Task 3: zip size check is fine (1.30 GiB); fail threshold 2 GiB stays.
- Task 3: copy `supported_fw` at build time (spike JSON has `[]`); icon must
  become `safyre.icns` and names `Safyre OS`.
- Task 4: VM test can boot the stock kernel/initrd as is; no virtio work.
- CI needs `-v /dev:/dev`; ESP image must be kept as its own artifact.

### Task 3 results (2026-12-13)
- CI `mac-build` run 49047731539 (commit 58ae76e): build + `check-image.sh`
  all 128 checks PASS. Zip 1,391,514,782 B (64.7 % of 2 GiB); root.img
  5,012,193,280 B (1.87 GB allocated), boot.img 1 GiB, ESP 500 MiB; 910
  packages (905 names). No flatpak. Biggest: uboot-images-armv8 (447 MiB),
  kernel-16k-core (311 MiB), llvm-libs, mesa-vulkan-drivers, webkitgtk6.0.
- `btrfs restore` cannot decompress the kernel's zstd inline extents ("zstd
  frame incomplete", small files come out empty), so check-image reads file
  contents with `grub2-fstest` (grub2-tools-extra) and uses restore only for
  the tree, symlinks and the rpmdb.
- `file` prints FAT serials without leading zeros; make-package pads to 8.
- Scramble checked in KVM on the owner's Mac (zip of run 49045670715, root
  partition +3 GiB): boot 1 initrd gave the root a new fsid
  (metadata_uuid = build fsid), sysroot + /home mounted, growfs 5.01 -> 8.23
  GB, finish rewrote /etc/fstab, /etc/kernel/cmdline, /boot/grub2/grub.cfg
  and the BLS entry, greeter (setup drop) up at ~6 s; boot 2 booted by the new
  UUID to the greeter; boot 3 with the BLS entry put back to the build UUID
  (stale entry) found the root by metadata_uuid, booted, and finish fixed the
  entry again. No failed units. Evidence:
  `.superpowers/sdd/2026-12-12-safyre-mac-image/vm-task3/`.
