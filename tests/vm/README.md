# Safyre VM check

Boots a fresh Fedora (aarch64, KVM) with Safyre installed and **no people
accounts**, so first-start setup runs for real. It is the standard end-to-end
check for setup, and later for the ISO work.

## Prerequisites (on the Mac, Asahi Fedora)

    sudo dnf install qemu-system-aarch64-core qemu-img edk2-aarch64 genisoimage curl

- `/dev/kvm` writable by you (the `kvm` group).
- 8G free in the work folder (`build/vm`, git-ignored).
- RPMs in `build/rpms` (binary RPMs only):
  1. `make srpms` (source RPMs land in `build/srpms`).
  2. Rebuild them in a Fedora container, the way `tests/in-container.sh` does
     (`rpmbuild --rebuild`, copy the `*.rpm` out to `build/rpms`).
  3. The meniscus RPM must come from the `setup` branch (or Task 12's pinned
     commit), not from COPR main, or the setup screen is missing.
  Dependencies the local RPMs need (regreet, greetd, ...) come from Safyre's
  COPR, read from `packages/safyre-release-identity/upstream.env`.

## Run

    tests/vm/make-vm.sh            # with network: name drop first
    tests/vm/make-vm.sh --no-net   # no network: name drop first too (no Wi-Fi device)

With `--no-net` it is two boots: the install boot has a network (dnf needs it),
the guest powers off when done, then the script starts it again with no network.
The VM has no Wi-Fi device (`-nic none` means no network card at all), so the
Wi-Fi list is empty and setup goes straight to the name drop. The Wi-Fi drops
can only be checked on real hardware (or a VM with a passed-through Wi-Fi
device).

On first boot cloud-init installs the RPMs, sets `graphical.target`, enables
greetd, deletes the `fedora` cloud user and reboots (a few minutes; progress is
on the serial console, this terminal). Then the setup screen appears. For a
fresh VM, delete `build/vm/disk.qcow2` and run again; the downloaded image is
kept and its sha256 is checked against Fedora's CHECKSUM file.

Other options: `--rpms DIR`, `--dir DIR`, `--dry-run` (prints the plan and
changes nothing), `--debug`. Set `FEDORA=46` to test another release.

`--debug` sets root's password to `safyre` so you can log in on the serial
console. It is off by default (root stays locked); never use it for the final
"zero people" check.

Asahi note: the stock Fedora Cloud guest kernel uses 4K pages. That works on Apple
cores under other hypervisors but is unverified under Asahi KVM; if the guest
doesn't boot, that is the first suspect. The script uses `-M virt,gic-version=host`.

If the install fails, the cloud user `fedora` is kept and the serial console says so
(log: `/var/log/safyre-vm-install.log`).

Graphics: meniscus falls back to llvmpipe when the guest has no GL. To try GL,
change the display in the script to `-device virtio-gpu-gl-pci -display gtk,gl=on`.
Record what works.

## Checklist

Type a name and password, press Enter, reach the desktop. Then, from the serial
console (needs `--debug`) or a terminal in the session:

- [ ] Name drop first, with network and with `--no-net` (no Wi-Fi device in
      the VM; check the Wi-Fi drops on real hardware).
- [ ] `id <account>` shows `wheel`.
- [ ] `getent passwd <account>` GECOS is the display name.
- [ ] `timedatectl`: geo time zone when online, UTC when offline.
- [ ] `journalctl -t safyre-setup` has no password.
- [ ] Reboot shows the normal login screen.
- [ ] Fallback, on a fresh VM: `sudo touch /etc/safyre/greeter-use-regreet`
      before setup (needs `--debug`, since no account exists yet) -> text setup
      on the VT, then ReGreet login with the new account works.
- [ ] `sudo ausearch -m avc -ts recent`: collect denials; widen
      `config/setup/safyre-setup.cil` only to what was denied.
      Expected and harmless: one `process2 { nnp_transition }` denial for
      `chpasswd` (`unconfined_service_t` -> `passwd_t`). The helper runs with
      `NoNewPrivileges=yes`, so the domain change is refused and `chpasswd`
      still runs, in `unconfined_service_t`. Do not widen the CIL for it.

## Live ISO check (`iso-check.sh`)

    tests/vm/iso-check.sh --iso Safyre-OS-<date>-aarch64.iso --arch aarch64 --full --accel kvm --out DIR

Needs `qemu-system-<arch>`, `qemu-img`, `python3`, UEFI firmware (Fedora:
`edk2-aarch64` / `edk2-ovmf`; Ubuntu: `qemu-efi-aarch64` / `ovmf`) and one of
`xorriso`, `isoinfo` or `7z` to read the ISO. No root, no guestfish.

- **Live boot.** The ISO's kernel and initrd boot directly (`-kernel`), with
  the ISO's own `Try Safyre OS` command line (read from its `grub.cfg`) plus
  harness-only arguments: `console=tty0 console=ttyAMA0|ttyS0
  systemd.journald.forward_to_console=1 systemd.debug-shell=1`
  (not `plymouth.ignore-serial-consoles`: plymouthd segfaults with it).
  Nothing is baked into the ISO. The serial console
  is for logs only (a debug shell on it hangs `systemd-firstboot`); the debug
  shell is a root shell on tty9 (Ctrl+Alt+F9 via `qmp.py key ctrl+alt+f9`).
  Ready = the Install drop starts its helper (`pkexec` logs
  `COMMAND=/usr/libexec/safyre-install-helper`) and the screen is drawn:
  `live.png`.
- **`--full`.** The live boot also gets `safyre.autoinstall=/dev/vda`: the
  drop installs to the blank 32 GB disk with no click and reboots; QEMU runs
  with `-no-reboot`, so it stops. The serial log must show Anaconda's
  `Installation complete`. Then the disk boots alone (no ISO, no extra
  arguments) and `setup.png` is saved once the screen is drawn. Last, the
  live ISO boots again with `systemd.run="/usr/bin/bash /dev/vdb --disk
  /dev/vda --console"`: `guest-checks.sh` reaches the guest as a tiny raw
  disk (vdb), mounts the installed btrfs root and checks it offline (the
  guestfish step of the plan, without libguestfs). Results:
  `guest-checks.txt`.
- **`--cdboot`** (instead of the above): the ISO boots as a PC boots it,
  firmware -> the ISO's EFI loader (shim, then GRUB) from the CD, no
  `-kernel`, nothing added to the command line. On x86_64 the firmware is
  OVMF with Secure Boot on (`OVMF_CODE_4M.secboot.fd` +
  `OVMF_VARS_4M.ms.fd`, Microsoft keys enrolled; Fedora:
  `OVMF_CODE.secboot.fd` + `OVMF_VARS.secboot.fd`), so everything in the
  chain must be signed. There is no serial log, so `screen.py` tells the
  screens apart: GRUB's menu (`grub-menu.png`), then, once its timeout boots
  `Try Safyre OS`, a lit desktop (`live.png`). CI runs it on x86_64.
- **Outputs** in `--out DIR`: `live.png`, `splash.png` (best effort),
  `install.png` (last frame while installing), `setup.png`,
  `serial-{live,installed,check}.log`, `guest-checks.txt`.
- Timeouts per boot: 20 min (kvm), 120 min (tcg). `--keep` keeps the disk.
- `qmp.py SOCKET shot|dump|key|type|click|powerdown|quit|status` drives a VM by
  hand (screenshots, keys for the tty9 shell).
