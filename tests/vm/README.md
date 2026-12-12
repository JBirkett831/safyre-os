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
