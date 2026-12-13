#!/usr/bin/env bats
# images/mac/root/usr/libexec/safyre-root-uuid: the Mac image's first-boot
# root UUID scramble, on real (file-backed) btrfs file systems with the real
# btrfstune. udev is a stub: on `udevadm trigger` it rebuilds the fake
# /dev/disk/by-uuid from the superblocks plus the alias rule in RULES.

setup() {
  command -v mkfs.btrfs >/dev/null && command -v btrfstune >/dev/null || skip "btrfs-progs missing"
  S="$BATS_TEST_DIRNAME/../../images/mac/root/usr/libexec/safyre-root-uuid"
  T=$BATS_TEST_TMPDIR
  OLD=68821f03-7638-4957-a572-389dba4890dc
  export SAFYRE_ROOT_UUID_CMDLINE=$T/cmdline SAFYRE_ROOT_UUID_BYUUID=$T/by-uuid \
    SAFYRE_ROOT_UUID_RULES=$T/rules SAFYRE_ROOT_UUID_WAIT=1
  mkdir -p "$T/bin" "$T/by-uuid"
  truncate -s 300M "$T/root.img"
  mkfs.btrfs -q -U "$OLD" "$T/root.img" 2>/dev/null
  export SAFYRE_ROOT_UUID_DEVICES="$T/root.img"
  # udev stub: links by fsid (priority 0) + the alias rule (priority -100).
  cat >"$T/bin/udevadm" <<'EOF'
#!/bin/bash
echo "udevadm $*" >>"$T/udev.log"
[ "$1" = trigger ] || exit 0
rm -f "$SAFYRE_ROOT_UUID_BYUUID"/*
for d in $SAFYRE_ROOT_UUID_DEVICES; do
  u=$(btrfs inspect-internal dump-super "$d" 2>/dev/null | awk '$1 == "fsid" { print $2 }')
  [ -n "$u" ] && ln -sf "$d" "$SAFYRE_ROOT_UUID_BYUUID/$u"
done
r=$SAFYRE_ROOT_UUID_RULES/90-safyre-root-uuid.rules
if [ -f "$r" ]; then
  k=$(sed -n 's/^KERNEL=="\([^"]*\)".*/\1/p' "$r"); a=$(sed -n 's|.*SYMLINK+="disk/by-uuid/\([^"]*\)".*|\1|p' "$r")
  for d in $SAFYRE_ROOT_UUID_DEVICES; do
    [ "$(basename "$d")" = "$k" ] && [ ! -e "$SAFYRE_ROOT_UUID_BYUUID/$a" ] && ln -s "$d" "$SAFYRE_ROOT_UUID_BYUUID/$a"
  done
fi
exit 0
EOF
  chmod +x "$T/bin/udevadm"
  export T PATH="$T/bin:$PATH"
  udevadm trigger   # "boot": fresh links, no rules yet
}

fsid() { btrfs inspect-internal dump-super "$1" | awk '$1 == "fsid" { print $2 }'; }
meta() { btrfs inspect-internal dump-super "$1" | awk '$1 == "metadata_uuid" { print $2 }'; }
reboot_() { rm -rf "$T/rules"; udevadm trigger; }   # /run is gone after a reboot

@test "first boot: the root gets a new fsid, keeps the image UUID as metadata_uuid and as an alias" {
  echo "BOOT_IMAGE=/vmlinuz root=UUID=$OLD rootflags=subvol=root rhgb quiet" >"$T/cmdline"
  run "$S" initrd
  [ "$status" -eq 0 ]
  new=$(fsid "$T/root.img")
  [ "$new" != "$OLD" ]
  [[ $new =~ ^[0-9a-f-]{36}$ ]]
  [ "$(meta "$T/root.img")" = "$OLD" ]
  grep -qx "KERNEL==\"root.img\", SUBSYSTEM==\"block\", SYMLINK+=\"disk/by-uuid/$OLD\", OPTIONS+=\"link_priority=-100\"" "$T/rules/90-safyre-root-uuid.rules"
  [ "$(readlink "$T/by-uuid/$OLD")" = "$T/root.img" ]   # the root mount still finds it
  [ "$(readlink "$T/by-uuid/$new")" = "$T/root.img" ]
  # alias written + udev reloaded BEFORE btrfstune, retriggered after
  grep -q 'control --reload' "$T/udev.log"
  grep -q "trigger --action=change --settle $T/root.img" "$T/udev.log"
}

@test "runs once: a second run keeps the scrambled fsid" {
  echo "root=UUID=$OLD" >"$T/cmdline"
  "$S" initrd
  new=$(fsid "$T/root.img")
  run "$S" initrd
  [ "$status" -eq 0 ]
  [ "$(fsid "$T/root.img")" = "$new" ]
  [ "$(meta "$T/root.img")" = "$OLD" ]
}

@test "stale boot entry (finish never ran): root found by metadata_uuid, aliased, not scrambled again" {
  echo "root=UUID=$OLD" >"$T/cmdline"
  "$S" initrd
  new=$(fsid "$T/root.img")
  reboot_
  [ ! -e "$T/by-uuid/$OLD" ]
  run "$S" initrd
  [ "$status" -eq 0 ]
  [[ $output == *"names the image UUID"* ]]
  [ "$(fsid "$T/root.img")" = "$new" ]
  [ "$(readlink "$T/by-uuid/$OLD")" = "$T/root.img" ]
}

@test "normal later boot: nothing changes" {
  echo "root=UUID=$OLD" >"$T/cmdline"
  "$S" initrd
  new=$(fsid "$T/root.img")
  reboot_
  echo "root=UUID=$new ro" >"$T/cmdline"
  run "$S" initrd
  [ "$status" -eq 0 ]
  [ "$(fsid "$T/root.img")" = "$new" ]
  [ "$(meta "$T/root.img")" = "$OLD" ]
}

@test "a device that really has the image UUID keeps the name (native beats alias)" {
  truncate -s 300M "$T/other.img"
  mkfs.btrfs -q -U "$OLD" "$T/other.img" 2>/dev/null
  echo "root=UUID=$OLD" >"$T/cmdline"
  "$S" initrd                                  # root.img scrambled (only device so far)
  export SAFYRE_ROOT_UUID_DEVICES="$T/root.img $T/other.img"
  reboot_
  [ "$(readlink "$T/by-uuid/$OLD")" = "$T/other.img" ]
  new=$(fsid "$T/root.img")
  echo "root=UUID=$new" >"$T/cmdline"
  "$S" initrd                                  # root.img's normal boot adds the low-priority alias
  [ "$(readlink "$T/by-uuid/$OLD")" = "$T/other.img" ]
  [ "$(fsid "$T/other.img")" = "$OLD" ]         # the other install is not touched
}

@test "no root=UUID= on the command line: nothing" {
  echo "root=/dev/vda3 quiet" >"$T/cmdline"
  run "$S" initrd
  [ "$status" -eq 0 ]
  [ "$(fsid "$T/root.img")" = "$OLD" ]
  [ ! -e "$T/rules" ]
}

@test "root device never appears: gives up after the wait, changes nothing" {
  echo "root=UUID=11111111-2222-3333-4444-555555555555" >"$T/cmdline"
  run "$S" initrd
  [ "$status" -eq 0 ]
  [[ $output == *"no root device"* ]]
  [ "$(fsid "$T/root.img")" = "$OLD" ]
}

@test "root is not btrfs: nothing" {
  command -v mkfs.ext4 >/dev/null || skip "e2fsprogs missing"
  truncate -s 64M "$T/ext.img"
  mkfs.ext4 -q -U 22222222-2222-3333-4444-555555555555 "$T/ext.img"
  ln -s "$T/ext.img" "$T/by-uuid/22222222-2222-3333-4444-555555555555"
  echo "root=UUID=22222222-2222-3333-4444-555555555555" >"$T/cmdline"
  run "$S" initrd
  [ "$status" -eq 0 ]
  [[ $output == *"not btrfs"* ]]
  [ ! -e "$T/rules" ]
}

@test "btrfstune fails: boot goes on with the image UUID" {
  printf '#!/bin/sh\nexit 1\n' >"$T/bin/btrfstune"; chmod +x "$T/bin/btrfstune"
  echo "root=UUID=$OLD" >"$T/cmdline"
  run "$S" initrd
  [ "$status" -eq 0 ]
  [[ $output == *"btrfstune failed"* ]]
  [ "$(fsid "$T/root.img")" = "$OLD" ]
  [ -e "$T/by-uuid/$OLD" ]
}

@test "finish: rewrites fstab, kernel cmdline files and boot entries; same sizes; idempotent" {
  echo "root=UUID=$OLD" >"$T/cmdline"
  "$S" initrd
  new=$(fsid "$T/root.img")
  R=$T/sysroot
  mkdir -p "$R/etc/kernel" "$R/etc/default" "$R/boot/loader/entries" "$R/boot/grub2" "$R/boot/efi/EFI/fedora"
  boot=27840e4b-802d-433b-99fe-2a563ad49994
  printf 'UUID=%s / btrfs x-systemd.growfs,subvol=root 0 1\nUUID=%s /boot ext4 defaults 0 0\nUUID=%s /home btrfs subvol=home 0 0\n' "$OLD" "$boot" "$OLD" >"$R/etc/fstab"
  echo "root=UUID=$OLD rootflags=subvol=root rhgb quiet" >"$R/etc/kernel/cmdline"
  echo "GRUB_CMDLINE_LINUX=\"rhgb quiet\"" >"$R/etc/default/grub"
  printf 'title Safyre OS\nversion 7.3\noptions rhgb quiet root=UUID=%s rootflags=subvol=root\n' "$OLD" >"$R/boot/loader/entries/a.conf"
  { printf '# GRUB Environment Block\nkernelopts=root=UUID=%s\n' "$OLD"; head -c 1000 /dev/zero | tr '\0' '#'; } | head -c 1024 >"$R/boot/grub2/grubenv"
  printf 'search --fs-uuid --set=root %s\n' "$boot" >"$R/boot/efi/EFI/fedora/grub.cfg"
  cp "$R/boot/efi/EFI/fedora/grub.cfg" "$T/esp-before"
  cp "$R/etc/default/grub" "$T/grub-before"
  export SAFYRE_ROOT_UUID_SYSROOT=$R SAFYRE_ROOT_UUID_ROOTDEV=$T/root.img
  run "$S" finish
  [ "$status" -eq 0 ]
  ! grep -rq "$OLD" "$R"
  [ "$(grep -c "UUID=$new" "$R/etc/fstab")" -eq 2 ]
  grep -q "UUID=$boot /boot" "$R/etc/fstab"
  grep -q "root=UUID=$new" "$R/boot/loader/entries/a.conf"
  grep -q "root=UUID=$new" "$R/etc/kernel/cmdline"
  [ "$(stat -c %s "$R/boot/grub2/grubenv")" -eq 1024 ]
  cmp "$R/boot/efi/EFI/fedora/grub.cfg" "$T/esp-before"
  cmp "$R/etc/default/grub" "$T/grub-before"
  sum=$(cat "$R/etc/fstab" "$R"/boot/loader/entries/*.conf | md5sum)
  run "$S" finish
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(cat "$R/etc/fstab" "$R"/boot/loader/entries/*.conf | md5sum)" = "$sum" ]
}

@test "finish on a root that was never scrambled: touches nothing" {
  R=$T/sysroot; mkdir -p "$R/etc"
  echo "UUID=$OLD / btrfs defaults 0 1" >"$R/etc/fstab"
  SAFYRE_ROOT_UUID_SYSROOT=$R SAFYRE_ROOT_UUID_ROOTDEV=$T/root.img run "$S" finish
  [ "$status" -eq 0 ]
  grep -q "UUID=$OLD" "$R/etc/fstab"
}

@test "the initrd unit runs before the root device is used; dracut always includes it" {
  M="$BATS_TEST_DIRNAME/../../images/mac/root"
  u=$M/usr/lib/dracut/modules.d/90safyre-root-uuid/safyre-root-uuid-initrd.service
  grep -qx 'Before=initrd-root-device.target sysroot.mount systemd-fsck-root.service' "$u"
  grep -qx 'ExecStart=/usr/libexec/safyre-root-uuid initrd' "$u"
  grep -q 'initrd-root-device.target.wants/safyre-root-uuid-initrd.service' "$M/usr/lib/dracut/modules.d/90safyre-root-uuid/module-setup.sh"
  grep -qx 'add_dracutmodules+=" safyre-root-uuid "' "$M/etc/dracut.conf.d/90-safyre-root-uuid.conf"
  grep -qx 'ExecStart=/usr/libexec/safyre-root-uuid finish' "$M/usr/lib/systemd/system/safyre-root-uuid.service"
  grep -qx 'Before=asahi-setup-swap-firstboot.service' "$M/usr/lib/systemd/system/safyre-root-uuid.service"
  grep -q 'systemctl enable safyre-root-uuid.service' "$BATS_TEST_DIRNAME/../../images/mac/config.sh"
}

@test "no by-uuid link yet: a device that really has the old fsid beats a scrambled install's metadata_uuid" {
  echo "root=UUID=$OLD" >"$T/cmdline"
  "$S" initrd                                  # root.img = install A, scrambled
  a_new=$(fsid "$T/root.img")
  truncate -s 300M "$T/other.img"; mkfs.btrfs -q -U "$OLD" "$T/other.img" 2>/dev/null   # install B, fresh
  export SAFYRE_ROOT_UUID_DEVICES="$T/root.img $T/other.img" SAFYRE_ROOT_UUID_WAIT=2
  rm -rf "$T/rules" "$T/by-uuid"/*             # B's boot, udev hasn't linked anything yet
  run "$S" initrd
  [ "$status" -eq 0 ]
  [ ! -e "$T/rules/90-safyre-root-uuid.rules" ]   # no alias to install A
  [ "$(fsid "$T/root.img")" = "$a_new" ]
  [ "$(fsid "$T/other.img")" = "$OLD" ]
}
