#!/usr/bin/env bats
# images/mac/supported-fw.sh + make-package.sh: the Asahi installer package.
# supported_fw must come from Fedora's live entry; a missing or garbled
# upstream file stops the build (fixtures: a trimmed copy of Asahi's prod
# installer_data.json from 2026-12-12, and broken variants of it).
# The full make-package run builds a tiny fake kiwi disk (needs mtools,
# dosfstools, rsvg-convert; skipped without them, runs in a fedora:45 box).

setup() {
  M="$BATS_TEST_DIRNAME/../../images/mac"
  F="$BATS_TEST_DIRNAME/fixtures/asahi-installer-data"
  command -v jq >/dev/null && command -v curl >/dev/null || skip "jq/curl missing"
}
fw() { SAFYRE_ASAHI_DATA_URL="file://$F/$1" run "$M/supported-fw.sh" 45; }

@test "supported_fw: copied from Fedora's 45 entry" {
  fw ok.json
  [ "$status" -eq 0 ]
  [ "$output" = '["12.3","12.3.1","13.5","14.8.3"]' ]
}

@test "supported_fw: the Minimal entry wins when Fedora's entries differ" {
  fw minimal-differs.json
  [ "$status" -eq 0 ]
  [ "$output" = '["13.5","14.8.3","15.1"]' ]
}

@test "supported_fw: missing upstream file fails" {
  fw does-not-exist.json
  [ "$status" -eq 1 ]
  [[ $output == *"cannot fetch"* ]]
}

@test "supported_fw: garbled upstream file fails" {
  fw garbled.json
  [ "$status" -eq 1 ]
  [[ $output == *"not the expected JSON"* ]]
}

@test "supported_fw: JSON without os_list fails" {
  fw no-os-list.json
  [ "$status" -eq 1 ]
  [[ $output == *"no os_list"* ]]
}

@test "supported_fw: no Fedora 45 entry fails" {
  fw no-fedora.json
  [ "$status" -eq 1 ]
  [[ $output == *"no 'Fedora Asahi Remix 45' entry"* ]]
  SAFYRE_ASAHI_DATA_URL="file://$F/ok.json" run "$M/supported-fw.sh" 46
  [ "$status" -eq 1 ]
}

@test "supported_fw: empty or non-version lists fail" {
  fw empty-fw.json
  [ "$status" -eq 1 ]
  [[ $output == *"no usable supported_fw"* ]]
  fw bad-fw.json
  [ "$status" -eq 1 ]
}

@test "make-package: a garbled upstream list stops it before any work" {
  : >"$BATS_TEST_TMPDIR/disk.raw"
  SAFYRE_ASAHI_DATA_URL="file://$F/garbled.json" run "$M/make-package.sh" "$BATS_TEST_TMPDIR/disk.raw" "$BATS_TEST_TMPDIR/out"
  [ "$status" -ne 0 ]
  [[ $output == *"no supported_fw"* ]]
  [ -z "$(ls "$BATS_TEST_TMPDIR/out" 2>/dev/null)" ]
}

@test "make-package: fake kiwi disk -> zip + installer_data.json with the Global Constraints values" {
  for t in mkfs.vfat mmd mcopy sfdisk 7z file zstd rsvg-convert mkfs.ext4; do
    command -v "$t" >/dev/null || skip "$t missing"
  done
  T=$BATS_TEST_TMPDIR
  # ESP (FAT, volume id 0AEA5AD9: a leading zero `file` drops) as kiwi + update-m1n1 leave it
  truncate -s 40M "$T/esp"; mkfs.vfat -i 0AEA5AD9 "$T/esp" >/dev/null
  mmd -i "$T/esp" ::/EFI ::/EFI/BOOT ::/EFI/fedora ::/m1n1
  printf 'search --fs-uuid --set=root 27840e4b-802d-433b-99fe-2a563ad49994\nset prefix=($root)/grub2\nsource ($root)/grub2/grub.cfg\n' >"$T/grub.cfg"
  echo m1n1 >"$T/boot.bin"; echo efi >"$T/x.efi"
  mcopy -i "$T/esp" "$T/grub.cfg" ::/EFI/fedora/grub.cfg
  mcopy -i "$T/esp" "$T/grub.cfg" ::/EFI/BOOT/grub.cfg
  mcopy -i "$T/esp" "$T/x.efi" ::/EFI/BOOT/BOOTAA64.EFI
  mcopy -i "$T/esp" "$T/x.efi" ::/EFI/BOOT/grubaa64.efi
  mcopy -i "$T/esp" "$T/boot.bin" ::/m1n1/boot.bin
  truncate -s 16M "$T/boot"; mkfs.ext4 -q "$T/boot"
  head -c 1M /dev/urandom >"$T/root"; truncate -s 24M "$T/root"
  # 4096-byte sectors, like kiwi's target_blocksize=4096
  truncate -s 100M "$T/disk.raw"
  sfdisk -q --sector-size 4096 "$T/disk.raw" <<EOF
label: gpt
sector-size: 4096
start=256, size=10240, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
size=4096, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4
size=6144, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4
EOF
  dd if="$T/esp" of="$T/disk.raw" bs=4096 seek=256 conv=notrunc status=none
  dd if="$T/boot" of="$T/disk.raw" bs=4096 seek=10496 conv=notrunc status=none
  dd if="$T/root" of="$T/disk.raw" bs=4096 seek=14592 conv=notrunc status=none
  export SAFYRE_ASAHI_DATA_URL="file://$F/ok.json" SAFYRE_BUILD_DATE=20261212 WORK=$T
  run "$M/make-package.sh" "$T/disk.raw" "$T/out"
  echo "$output"
  [ "$status" -eq 0 ]
  z=$T/out/Safyre-OS-20261212-mac.zip
  [ -f "$z" ] && [ -f "$z.sha256" ] && [ -f "$T/out/Safyre-OS-20261212-mac-esp.img.zst" ]
  (cd "$T/out" && sha256sum -c Safyre-OS-20261212-mac.zip.sha256)
  members=$(7z l -slt "$z" | sed -n 's/^Path = //p' | sort)
  for m in boot.img root.img safyre.icns esp/m1n1/boot.bin esp/EFI/BOOT/BOOTAA64.EFI esp/EFI/fedora/grub.cfg; do
    grep -qx "$m" <<<"$members"
  done
  ! grep -qx 'esp/EFI/BOOT/grubaa64.efi' <<<"$members"
  ! grep -qx 'esp/EFI/BOOT/grub.cfg' <<<"$members"
  mkdir "$T/x"; (cd "$T/x" && 7z x -bd "$z" >/dev/null)
  grep -qx 'configfile ($root)/grub2/grub.cfg' "$T/x/esp/EFI/fedora/grub.cfg"
  cmp "$T/x/root.img" "$T/root"
  cmp "$T/x/boot.img" "$T/boot"
  [ "$(head -c4 "$T/x/safyre.icns")" = icns ]
  # icns header length = file size; four PNG entries ic07..ic10
  [ "$(od -An -tu4 --endian=big -j4 -N4 "$T/x/safyre.icns" | tr -d ' ')" = "$(stat -c %s "$T/x/safyre.icns")" ]
  [ "$(grep -aoE 'ic0[789]|ic10' "$T/x/safyre.icns" | head -4 | paste -sd,)" = ic07,ic08,ic09,ic10 ]
  j=$T/out/installer_data.json
  jq -e '.os_list | length == 1' "$j"
  jq -e --arg root "$(stat -c %s "$T/root")B" --arg boot "$(stat -c %s "$T/boot")B" '.os_list[0] |
    .name == "Safyre OS" and .default_os_name == "Safyre OS" and .icon == "safyre.icns"
    and .boot_object == "m1n1.bin" and .next_object == "m1n1/boot.bin"
    and .package == "Safyre-OS-20261212-mac.zip" and .supported_fw == ["12.3","12.3.1","13.5","14.8.3"]
    and .partitions[0] == {name: "EFI", type: "EFI", size: "41943040B", format: "fat", volume_id: "0x0aea5ad9",
      copy_firmware: true, copy_installer_data: true, source: "esp"}
    and .partitions[1] == {name: "Boot", type: "Linux", size: $boot, image: "boot.img"}
    and .partitions[2] == {name: "Root", type: "Linux", size: $root, expand: true, image: "root.img"}' "$j"
  # package URL override (release workflow)
  rm -rf "$T/out2"
  SAFYRE_PACKAGE_URL=https://example.invalid/Safyre-OS-20261212-mac.zip "$M/make-package.sh" "$T/disk.raw" "$T/out2" >/dev/null
  jq -e '.os_list[0].package == "https://example.invalid/Safyre-OS-20261212-mac.zip"' "$T/out2/installer_data.json"
}

@test "the Mac overlay's installed-system files are the ISO's (no drift)" {
  for f in "etc/yum.repos.d/_copr:copr.fedorainfracloud.org:safyre:safyre.repo" etc/xdg/mimeapps.list \
    usr/local/share/applications/kitty.desktop; do
    cmp "$M/root/$f" "$M/../root/$f"
  done
  # and none of the ISO's live-only bits
  [ ! -e "$M/root/etc/xdg/autostart/safyre-install.desktop" ]
  [ ! -e "$M/root/etc/polkit-1/rules.d/49-safyre-live-install.rules" ]
  [ ! -e "$M/root/usr/libexec/livesys" ]
}
