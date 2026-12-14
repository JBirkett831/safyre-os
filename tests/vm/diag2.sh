#!/usr/bin/env bash
# TEMPORARY (branch vbox): diag2.sh ISO GPU MENISCUS_BIN MODE OUT
# Boots the live ISO to multi-user, swaps /usr/bin/meniscus for MENISCUS_BIN
# (MODE=full sets MENISCUS_EXP_FULL=1), starts the graphical target, then
# saves screenshots and meniscus's log (to the serial log).
set -uo pipefail
iso=$1 gpu=$2 bin=$3 mode=$4 out=$5
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$out/w"; out=$(realpath "$out"); w=$out/w
for f in boot/x86_64/loader/linux boot/x86_64/loader/initrd boot/grub2/grub.cfg; do
  xorriso -osirrox on -indev "$iso" -extract /$f "$w/$(basename $f)" >/dev/null 2>&1
done
args=$(awk '/menuentry "Try Safyre OS"/ { on = 1; next } on && $1 ~ /^linux(efi)?$/ { $1 = ""; $2 = ""; sub(/^ +/, ""); print; exit }' "$w/grub.cfg")
case $gpu in
  virtio) dev=(-device virtio-gpu-pci) ;;
  std) dev=(-device VGA,vgamem_mb=64) ;;
  vmware) dev=(-device vmware-svga,vgamem_mb=128) ;;
esac
size=$(stat -c %s "$bin")
cp "$bin" "$w/m.img"; truncate -s 64M "$w/m.img"
cp /usr/share/OVMF/OVMF_VARS_4M.fd "$w/vars.fd"
sock=$w/qmp.sock
qemu-system-x86_64 -M q35 -accel kvm -cpu host -vga none -smp 4 -m 4096 \
  -drive if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive "if=pflash,format=raw,unit=1,file=$w/vars.fd" \
  "${dev[@]}" -display none -device qemu-xhci -device usb-kbd -device usb-tablet -nic none \
  -drive "if=none,id=cd,format=raw,readonly=on,file=$iso" -device virtio-scsi-pci -device scsi-cd,drive=cd \
  -drive "if=virtio,format=raw,readonly=on,file=$w/m.img" \
  -kernel "$w/linux" -initrd "$w/initrd" \
  -append "$args console=tty0 console=ttyS0 systemd.journald.forward_to_console=1 systemd.debug-shell=1 systemd.unit=multi-user.target" \
  -serial "file:$out/serial.log" -qmp "unix:$sock,server=on,wait=off" &
pid=$!
q() { python3 "$here/qmp.py" "$sock" "$@"; }
for _ in $(seq 120); do grep -aq 'Reached target.*Multi-User' "$out/serial.log" 2>/dev/null && break; sleep 2; done
sleep 10
q key ctrl+alt+f9; sleep 3
env=""; [ "$mode" = full ] && env="export MENISCUS_EXP_FULL=1"
q type "head -c $size /dev/vda > /usr/local/bin/m; printf '#!/bin/sh\n$env\nexec /usr/local/bin/m \"\$@\"\n' > /usr/local/bin/w; chmod 755 /usr/local/bin/m /usr/local/bin/w; restorecon /usr/local/bin/m /usr/local/bin/w; mount --bind /usr/local/bin/w /usr/bin/meniscus; cat /usr/bin/meniscus > /dev/ttyS0; systemctl isolate graphical.target; echo @@go > /dev/ttyS0"$'\n'
sleep 5
q key ctrl+alt+f1
sleep 60
q shot "$out/a-60s.png"
# move the pointer around a bit (redraws), then wait
for xy in "100 100" "600 400" "1200 700" "640 400"; do q click $xy >/dev/null 2>&1 || :; sleep 2; done
sleep 15
q shot "$out/b-moved.png"
q key print; sleep 8
q shot "$out/c-after-print.png"
q key ctrl+alt+f9; sleep 3
q type "clear; f=\$(find /home/liveuser -name '*.png' -mmin -10 | head -1); echo \"@@b64 \$f\" > /dev/ttyS0; base64 -w0 \"\$f\" > /dev/ttyS0; echo > /dev/ttyS0; echo @@b64end > /dev/ttyS0"$'\n'
sleep 8
q type "clear; grep -v 'extensions\|Extensions' /home/liveuser/.local/state/meniscus/meniscus.log | cut -c1-240 > /dev/ttyS0; echo @@end > /dev/ttyS0"$'\n'
sleep 5
kill $pid
