#!/usr/bin/env bash
# TEMPORARY (branch vbox): boots the live ISO with --gpu, waits, then uses the
# debug shell on tty9 to print meniscus's logs and DRM state to the serial log.
set -uo pipefail
iso=$1 gpu=$2 out=$3
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$out/w"; out=$(realpath "$out"); w=$out/w
xorriso -osirrox on -indev "$iso" -extract /boot/x86_64/loader/linux "$w/linux" >/dev/null 2>&1
xorriso -osirrox on -indev "$iso" -extract /boot/x86_64/loader/initrd "$w/initrd" >/dev/null 2>&1
xorriso -osirrox on -indev "$iso" -extract /boot/grub2/grub.cfg "$w/grub.cfg" >/dev/null 2>&1
args=$(awk '/menuentry "Try Safyre OS"/ { on = 1; next } on && $1 ~ /^linux(efi)?$/ { $1 = ""; $2 = ""; sub(/^ +/, ""); print; exit }' "$w/grub.cfg")
case $gpu in
  virtio) dev=(-device virtio-gpu-pci) ;;
  vmware) dev=(-device vmware-svga,vgamem_mb=128) ;;
  std) dev=(-device VGA,vgamem_mb=64) ;;
  cirrus) dev=(-device cirrus-vga) ;;
esac
cp /usr/share/OVMF/OVMF_VARS_4M.fd "$w/vars.fd"
sock=$w/qmp.sock
qemu-system-x86_64 -M q35 -accel kvm -cpu host -vga none -smp 4 -m 4096 \
  -drive if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive "if=pflash,format=raw,unit=1,file=$w/vars.fd" \
  "${dev[@]}" -display none -device qemu-xhci -device usb-kbd -device usb-tablet -nic none \
  -drive "if=none,id=cd,format=raw,readonly=on,file=$iso" -device virtio-scsi-pci -device scsi-cd,drive=cd \
  -kernel "$w/linux" -initrd "$w/initrd" \
  -append "$args console=tty0 console=ttyS0 systemd.journald.forward_to_console=1 systemd.debug-shell=1 ${EXTRA_ARGS:-}" \
  -serial "file:$out/serial.log" -qmp "unix:$sock,server=on,wait=off" &
pid=$!
sleep 100
q() { python3 "$here/qmp.py" "$sock" "$@"; }
q shot "$out/screen-100s.png"
q key ctrl+alt+f9; sleep 3
q type "bash /run/media/diag.sh >/dev/ttyS0 2>&1"$'\n' || true
# no media: type the commands directly
q type 'for f in /home/liveuser/.local/state/meniscus/meniscus.log /var/log/safyre-greeter/meniscus/meniscus.log; do echo "@@@ $f"; cat $f; done >/dev/ttyS0 2>&1'$'\n'
sleep 3
q type 'echo @@@drm; ls -l /dev/dri /sys/class/drm; for c in /sys/class/drm/card*-*; do echo $c $(cat $c/status) $(cat $c/modes | head -1); done; lsmod | grep -E "drm|vmw|bochs|simple|cirrus"; echo @@@coredump; coredumpctl list --no-pager; coredumpctl info --no-pager | head -60 >/dev/ttyS0 2>&1'$'\n'
sleep 5
q type 'echo @@@journal; journalctl -b --no-pager -o short-monotonic | grep -iE "meniscus|safyre|greet|cage|regreet|egl|mesa|drm" | tail -150 >/dev/ttyS0 2>&1; echo @@@end >/dev/ttyS0'$'\n'
sleep 10
q type 'echo @@@ps; ps -eo pid,user,args | grep -iE "menis|greet|cage|safyre" >/dev/ttyS0'$'\n'
sleep 3
kill $pid
