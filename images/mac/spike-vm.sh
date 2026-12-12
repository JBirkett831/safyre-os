#!/usr/bin/env bash
# spike-vm.sh ZIP ESP_ZST DIR (SPIKE, Task 1): boots a Mac image under KVM on
# the owner's Mac the way Asahi's installer lays it out: a GPT disk with the
# ESP, boot.img and root.img (root partition EXTRA_GIB bigger, to see the
# first-boot grow). Disk is a sparse raw file in DIR; members stream straight
# into it. Serial log, screenshots and before/after root superblocks in DIR.
# Needs: unzip, zstd, sfdisk, debugfs, btrfs, qemu-system-aarch64, edk2-aarch64.
# Task 4 turns this into the real harness.
set -euo pipefail

zip=${1:?usage: spike-vm.sh ZIP ESP_ZST DIR}
espz=${2:?}
dir=${3:?}
extra_gib=${EXTRA_GIB:-3}
wait_s=${WAIT_S:-600}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../tests/vm" && pwd)
mkdir -p "$dir"
dir=$(realpath "$dir")
say() { printf '%s  %s\n' "$(date +%H:%M:%S)" "$*"; }

member_size() { unzip -Zl "$zip" "$1" | awk 'NR == 1 { print $4 }'; }
mib=1048576
esp_b=$(zstd -lv "$espz" 2>/dev/null | awk '/Decompressed Size/ { gsub(/[(),]/, ""); for (i = 1; i <= NF; i++) if ($i == "B") print $(i - 1) }' | tail -1)
boot_b=$(member_size boot.img)
root_b=$(member_size root.img)
say "esp=$esp_b boot=$boot_b root=$root_b"
esp_m=$(( (esp_b + mib - 1) / mib )); boot_m=$(( (boot_b + mib - 1) / mib )); root_m=$(( (root_b + mib - 1) / mib + extra_gib * 1024 ))
disk=$dir/disk.raw
rm -f "$disk"
truncate -s $(( (1 + esp_m + boot_m + root_m + 1) * mib )) "$disk"
sfdisk -q "$disk" <<EOF
label: gpt
start=2048, size=$((esp_m * 2048)), type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name=EFI
size=$((boot_m * 2048)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=Boot
size=$((root_m * 2048)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=Root
EOF
sfdisk -l "$disk"

say "ESP"
zstd -dc "$espz" | dd of="$disk" bs=1M seek=1 conv=sparse,notrunc status=none
say "boot.img (cmdline gets serial console + debug shell on tty9)"
unzip -p "$zip" boot.img | dd of="$dir/boot.img" bs=1M conv=sparse status=none
for e in $(debugfs -R 'ls -p /loader/entries' "$dir/boot.img" 2>/dev/null | awk -F/ '$6 ~ /\.conf$/ { print $6 }'); do
  debugfs -R "cat /loader/entries/$e" "$dir/boot.img" 2>/dev/null >"$dir/$e.orig"
  sed 's/^options .*/& console=tty0 console=ttyAMA0 systemd.journald.forward_to_console=1 systemd.debug-shell=1/' "$dir/$e.orig" >"$dir/$e"
  debugfs -w -R "rm /loader/entries/$e" "$dir/boot.img" >/dev/null 2>&1
  debugfs -w -R "write $dir/$e /loader/entries/$e" "$dir/boot.img" >/dev/null 2>&1
  say "BLS $e:"; cat "$dir/$e"
done
dd if="$dir/boot.img" of="$disk" bs=1M seek=$((1 + esp_m)) conv=sparse,notrunc status=none
rm -f "$dir/boot.img"
say "root.img"
root_off=$((1 + esp_m + boot_m))
unzip -p "$zip" root.img | dd of="$disk" bs=1M seek=$root_off conv=sparse,notrunc status=none
dd if="$disk" of="$dir/root-super.bin" bs=1M skip=$root_off count=1 status=none
btrfs inspect-internal dump-super "$dir/root-super.bin" >"$dir/root-before.txt" 2>&1 || :
du -h --apparent-size "$disk"; du -h "$disk"

cp /usr/share/edk2/aarch64/vars-template-pflash.raw "$dir/vars.raw"
sock=$dir/qmp.sock; rm -f "$sock"
qemu-system-aarch64 -M virt,gic-version=host -accel kvm -cpu host -smp 4 -m 4096 \
  -drive if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/edk2/aarch64/QEMU_EFI-pflash.raw \
  -drive if=pflash,format=raw,unit=1,file="$dir/vars.raw" \
  -drive if=virtio,format=raw,file="$disk" \
  -device virtio-gpu-pci -display none \
  -device qemu-xhci -device usb-kbd -device usb-tablet \
  -nic none -serial "file:$dir/serial.log" -qmp "unix:$sock,server=on,wait=off" \
  >"$dir/qemu.out" 2>&1 &
pid=$!
qmp() { python3 -I "$here/qmp.py" "$sock" "$@"; }
t=0; n=0
while kill -0 $pid 2>/dev/null && [ $t -lt "$wait_s" ]; do
  sleep 30; t=$((t + 30)); n=$((n + 1))
  qmp shot "$dir/shot-$(printf %03d $t).png" >/dev/null 2>&1 || :
done
say "stopping VM"
qmp powerdown >/dev/null 2>&1 || :
for _ in $(seq 60); do kill -0 $pid 2>/dev/null || break; sleep 1; done
kill $pid 2>/dev/null || :
dd if="$disk" of="$dir/root-super.bin" bs=1M skip=$root_off count=1 status=none
btrfs inspect-internal dump-super "$dir/root-super.bin" >"$dir/root-after.txt" 2>&1 || :
grep -E '^(fsid|total_bytes|bytes_used)' "$dir/root-before.txt" "$dir/root-after.txt" || :
