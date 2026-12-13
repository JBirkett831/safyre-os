#!/usr/bin/bash
# dracut module: Safyre OS first-boot root UUID scramble (initrd step of
# /usr/libexec/safyre-root-uuid; see images/mac/README.md in safyre-os).

# shellcheck disable=SC2154 # moddir, initdir, systemdsystemunitdir: from dracut

check() { return 0; }

depends() { echo systemd btrfs; }

install() {
  inst_multiple btrfs btrfstune blkid udevadm readlink basename awk grep sed sleep seq cat mkdir mv
  inst_script /usr/libexec/safyre-root-uuid /usr/libexec/safyre-root-uuid
  inst_simple "$moddir/safyre-root-uuid-initrd.service" "$systemdsystemunitdir/safyre-root-uuid-initrd.service"
  mkdir -p "$initdir$systemdsystemunitdir/initrd-root-device.target.wants"
  ln_r "$systemdsystemunitdir/safyre-root-uuid-initrd.service" \
    "$systemdsystemunitdir/initrd-root-device.target.wants/safyre-root-uuid-initrd.service"
}
