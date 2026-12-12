# images/mac (spike, WIP)

Kiwi description for the Safyre OS Asahi-installer image, derived from Fedora
Asahi Remix's f45 description. Files here are Task 1 spike material; later
tasks replace `spike-build.sh` / `.github/workflows/mac-spike.yml` with the
real packaging script and `mac-image.yml`.

- `upstream/`: unmodified reference copies (config.xml, config.sh, base.xml,
  minimal.xml, make-asahi-installer-package.sh). `COPYING` is GPL-3.0 (upstream).
- `repositories/`, `components/boot.xml`, `post_bootstrap.sh`,
  `pre_disk_sync.sh`, `root/etc/fstab.script`: vendored unchanged.
- `components/safyre.xml`, `config.xml`, `config.sh`: Safyre profile (adapted).
- `spike-build.sh`: runs kiwi + packages the zip (CI). `spike-vm.sh`: KVM boot test.

## Findings

### Upstream
- https://forge.fedoraproject.org/asahi/kiwi-descriptions.git, branch `f45`,
  commit `cfca689774f52563c6c3ce992b10a09d48e7663d` (2026-09-08), GPL-3.0.
  (pagure.io/fedora-asahi/kiwi-descriptions is stale: no f45 branch.)
- Packaging script: `make-asahi-installer-package.sh` from the same commit.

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
