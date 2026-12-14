#!/usr/bin/env bash
# iso-check.sh: boots a Safyre OS live ISO in QEMU (UEFI) and checks it.
#
#   tests/vm/iso-check.sh --iso FILE --arch aarch64|x86_64 [--full | --cdboot]
#                         [--accel kvm|tcg] [--out DIR] [--mem MB] [--keep]
#                         [--gpu virtio|vmware|std]
#
# Live check (always): boots the ISO's own kernel and initrd with its own
# "Try Safyre OS" command line plus harness-only arguments (serial console,
# journal on the console, debug shell on tty9; never baked into the ISO),
# waits for the live desktop (the Install drop starting its helper, seen on
# the serial log, and a drawn screen) and saves live.png. A Plymouth frame is
# saved as splash.png when one is caught (best effort, not checked).
#
# --full: the live boot also gets safyre.autoinstall=/dev/vda, so the Install
# drop installs to the blank 32 GB disk without a click and reboots when done
# (QEMU runs with -no-reboot and stops). Then the disk boots on its own (no
# ISO, no extra arguments) and setup.png is saved once the screen is drawn.
# Last, the live ISO boots once more with systemd.run= running
# tests/vm/guest-checks.sh (from a small extra disk) against the installed
# disk, offline; its results go to guest-checks.txt. Any FAIL fails the run.
#
# --cdboot: instead, boots the ISO the way a PC does: the firmware starts the
# ISO's own EFI loader from the CD (shim, then GRUB; no -kernel, nothing added
# to the command line). On x86_64 the firmware is OVMF with Secure Boot on
# (Microsoft keys enrolled), so shim, GRUB and the kernel must all be signed.
# No serial log then: passes when GRUB's menu is seen (grub-menu.png), and
# after it, once its timeout boots "Try Safyre OS", a lit desktop is drawn
# (live.png). The screens are told apart by tests/vm/screen.py.
#
# Writes to DIR (default build/iso-check): live.png, splash.png, install.png,
# setup.png, serial-{live,installed,check}.log, guest-checks.txt. The disk and
# firmware vars go to DIR/work and are deleted at the end unless --keep.
# --gpu: the VM's graphics card. virtio (default); vmware = VMware SVGA II,
# the vmwgfx driver as VirtualBox's default VMSVGA card (no 3D); std = plain
# VGA (bochs-drm).
# Timeouts per boot: 20 min with kvm, 120 min with tcg. Exit 0 = pass.
# QEMU options are comma lists, not array separators.
# shellcheck disable=SC2054
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../.." && pwd)

iso="" arch="" full=0 cdboot=0 accel=kvm out=$repo/build/iso-check mem=4096 keep=0 gpu=virtio
usage() { sed -n '2,/^# Timeouts per boot/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
while [ $# -gt 0 ]; do
  case $1 in
    --iso) iso=${2:?}; shift 2 ;;
    --arch) arch=${2:?}; shift 2 ;;
    --full) full=1; shift ;;
    --cdboot) cdboot=1; shift ;;
    --accel) accel=${2:?}; shift 2 ;;
    --out) out=${2:?}; shift 2 ;;
    --mem) mem=${2:?}; shift 2 ;;
    --keep) keep=1; shift ;;
    --gpu) gpu=${2:?}; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "iso-check.sh: unknown option $1" >&2; usage >&2; exit 2 ;;
  esac
done
[ -f "$iso" ] || { echo "iso-check.sh: --iso FILE is required (got '$iso')" >&2; exit 2; }
case $arch in aarch64 | x86_64) ;; *) echo "iso-check.sh: --arch aarch64|x86_64" >&2; exit 2 ;; esac
case $accel in kvm | tcg) ;; *) echo "iso-check.sh: --accel kvm|tcg" >&2; exit 2 ;; esac
case $gpu in
  virtio) gpu_dev=(-device virtio-gpu-pci) ;;
  vmware) gpu_dev=(-device vmware-svga,vgamem_mb=128) ;;
  std) gpu_dev=(-device VGA,vgamem_mb=64) ;;
  *) echo "iso-check.sh: --gpu virtio|vmware|std" >&2; exit 2 ;;
esac
[ "$full$cdboot" != 11 ] || { echo "iso-check.sh: --full or --cdboot, not both" >&2; exit 2; }
iso=$(realpath "$iso")

say() { printf '%s  %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { say "FAIL  $*"; exit 1; }

# ---- host --------------------------------------------------------------------
qemu=qemu-system-$arch
for t in "$qemu" qemu-img python3; do
  command -v "$t" >/dev/null || die "missing tool: $t"
done
[ "$accel" = tcg ] || [ -w /dev/kvm ] || die "/dev/kvm is not writable (use --accel tcg)"

if [ "$arch" = aarch64 ]; then
  fw_pairs=(/usr/share/edk2/aarch64/QEMU_EFI-silent-pflash.raw:/usr/share/edk2/aarch64/vars-template-pflash.raw
    /usr/share/AAVMF/AAVMF_CODE.no-secboot.fd:/usr/share/AAVMF/AAVMF_VARS.fd
    /usr/share/AAVMF/AAVMF_CODE.fd:/usr/share/AAVMF/AAVMF_VARS.fd)
  console=ttyAMA0
  if [ "$accel" = kvm ]; then
    machine=(-M virt,gic-version=host -accel kvm -cpu host)
  else
    machine=(-M virt,gic-version=3 -accel tcg,thread=multi,tb-size=1024 -cpu max,pauth-impdef=on)
  fi
else
  fw_pairs=(/usr/share/OVMF/OVMF_CODE_4M.fd:/usr/share/OVMF/OVMF_VARS_4M.fd
    /usr/share/edk2/ovmf/OVMF_CODE.fd:/usr/share/edk2/ovmf/OVMF_VARS.fd)
  console=ttyS0
  q35=q35
  if [ "$cdboot" = 1 ]; then
    # Secure Boot: SMM firmware and vars with Microsoft's keys (Ubuntu: ovmf,
    # Fedora: edk2-ovmf).
    fw_pairs=(/usr/share/OVMF/OVMF_CODE_4M.secboot.fd:/usr/share/OVMF/OVMF_VARS_4M.ms.fd
      /usr/share/edk2/ovmf/OVMF_CODE.secboot.fd:/usr/share/edk2/ovmf/OVMF_VARS.secboot.fd)
    q35="q35,smm=on -global driver=cfi.pflash01,property=secure,value=on"
  fi
  # shellcheck disable=SC2206  # q35 may carry the Secure Boot options
  if [ "$accel" = kvm ]; then
    machine=(-M $q35 -accel kvm -cpu host -vga none)
  else
    machine=(-M $q35 -accel tcg,thread=multi -cpu max -vga none)
  fi
fi
fw_code="" fw_vars=""
for p in "${fw_pairs[@]}"; do
  if [ -r "${p%%:*}" ] && [ -r "${p#*:}" ]; then fw_code=${p%%:*} fw_vars=${p#*:}; break; fi
done
[ -n "$fw_code" ] || die "no UEFI firmware for $arch (Fedora: edk2-aarch64/edk2-ovmf; Ubuntu: qemu-efi-aarch64/ovmf)"

if [ "$accel" = kvm ]; then limit=1200 poll=5 settle=20; else limit=7200 poll=20 settle=180; fi
limit=${ISO_CHECK_TIMEOUT:-$limit}

mkdir -p "$out/work"
out=$(realpath "$out")
work=$out/work
rm -f "$out"/{live,splash,install,setup,grub-menu}.png "$out"/serial-*.log "$out"/guest-checks.txt
sock=$(mktemp -d "${TMPDIR:-/tmp}/iso-check.XXXXXX")/qmp.sock
vm_pid=""
cleanup() {
  if [ -n "$vm_pid" ] && kill -0 "$vm_pid" 2>/dev/null; then kill "$vm_pid" 2>/dev/null || :; fi
  rm -rf "$(dirname "$sock")"
  [ "$keep" = 1 ] || rm -rf "$work"
}
trap cleanup EXIT

# ---- the ISO's boot files and command line -----------------------------------
# iso_get PATH DEST: one file out of the ISO (xorriso, isoinfo or 7z).
iso_get() {
  if command -v xorriso >/dev/null; then
    xorriso -osirrox on -indev "$iso" -extract "$1" "$2" >/dev/null 2>&1
  elif command -v isoinfo >/dev/null; then
    isoinfo -R -i "$iso" -x "$1" >"$2"
  elif command -v 7z >/dev/null; then
    7z e -so "$iso" "${1#/}" >"$2" 2>/dev/null
  else
    die "need xorriso, isoinfo or 7z to read the ISO"
  fi
  [ -s "$2" ] || die "could not read $1 from the ISO"
}
iso_get "/boot/$arch/loader/linux" "$work/linux"
iso_get "/boot/$arch/loader/initrd" "$work/initrd"
iso_get /boot/grub2/grub.cfg "$work/grub.cfg"
boot_args=$(awk '/menuentry "Try Safyre OS"/ { on = 1; next }
  on && $1 ~ /^linux(efi)?$/ { $1 = ""; $2 = ""; sub(/^ +/, ""); print; exit }' "$work/grub.cfg")
[ -n "$boot_args" ] || die "no 'Try Safyre OS' kernel line in the ISO's grub.cfg"
say "ISO $iso ($arch, $accel); its command line: $boot_args"
harness_args="console=tty0 console=$console systemd.journald.forward_to_console=1 systemd.debug-shell=1"
# (Not plymouth.ignore-serial-consoles: plymouthd segfaults with it, F45.)

# ---- QEMU ------------------------------------------------------------------------
# vm_start NAME [QEMU ARGS...]: starts the VM in the background, serial to
# DIR/serial-NAME.log, QMP on $sock.
vm_start() {
  local name=$1; shift
  rm -f "$sock"
  "$qemu" "${machine[@]}" -smp 4 -m "$mem" \
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=$fw_code" \
    -drive "if=pflash,format=raw,unit=1,file=$work/vars.fd" \
    -drive "if=virtio,format=qcow2,file=$work/disk.qcow2" \
    -device virtio-scsi-pci \
    "${gpu_dev[@]}" -display none \
    -device qemu-xhci -device usb-kbd -device usb-tablet \
    -nic none \
    -serial "file:$out/serial-$name.log" \
    -qmp "unix:$sock,server=on,wait=off" \
    "$@" >"$work/qemu-$name.out" 2>&1 &
  vm_pid=$!

  for _ in $(seq 50); do [ -S "$sock" ] && return 0; kill -0 "$vm_pid" 2>/dev/null || break; sleep 0.2; done
  cat "$work/qemu-$name.out" >&2
  die "QEMU did not start ($name)"
}
cdrom=(-drive "if=none,id=cd,format=raw,readonly=on,file=$iso" -device scsi-cd,drive=cd)
live_kernel() { printf '%s\0' -kernel "$work/linux" -initrd "$work/initrd" -append "$boot_args $harness_args $1" -no-reboot; }
alive() { kill -0 "$vm_pid" 2>/dev/null; }
qmp() { python3 "$here/qmp.py" "$sock" "$@"; }
shot() { qmp shot "$1" >/dev/null 2>&1; }
# drawn FILE: a screenshot with something on it (a black or empty screen
# compresses to a few KB; the live desktop with the Install drop is ~85 KB).
drawn() { [ -f "$1" ] && [ "$(stat -c %s "$1")" -gt 20000 ]; }
# screen: what the VM shows now (menu, lit or dark; see screen.py).
screen() { qmp dump "$work/now.ppm" >/dev/null 2>&1 && python3 -I "$here/screen.py" "$work/now.ppm"; }
# vm_wait_exit SECONDS: waits for QEMU to stop on its own.
vm_wait_exit() {
  local end=$((SECONDS + $1))
  while alive && [ $SECONDS -lt $end ]; do sleep 2; done
  ! alive
}
# vm_stop: the power button first. meniscus (desktop and greeter) holds the
# power key and suspends instead, which also syncs the disks; then QEMU stops.
vm_stop() {
  qmp powerdown >/dev/null 2>&1 || :
  vm_wait_exit 60 || { qmp quit >/dev/null 2>&1 || kill "$vm_pid"; vm_wait_exit 20 || :; }
}
# wait_drawn FILE END SETTLE: polls screenshots until one is drawn, waits
# SETTLE seconds more and saves FILE.
wait_drawn() {
  while alive && [ $SECONDS -lt "$2" ]; do
    shot "$work/now.png"
    if drawn "$work/now.png"; then
      sleep "$3"
      shot "$1"
      return 0
    fi
    sleep "$poll"
  done
  return 1
}

cp "$fw_vars" "$work/vars.fd"
rm -f "$work/disk.qcow2"
qemu-img create -q -f qcow2 "$work/disk.qcow2" 32G

# ---- CD boot: firmware -> shim -> GRUB -> live desktop ------------------------------
if [ "$cdboot" = 1 ]; then
  say "CD boot: ${fw_code##*/} -> the ISO's EFI loader (shim, GRUB); no -kernel"
  # The CD first in the boot order (the blank disk is there too, as on a PC).
  vm_start cdboot -drive "if=none,id=cd,format=raw,readonly=on,file=$iso" -device scsi-cd,drive=cd,bootindex=0
  end=$((SECONDS + limit))
  menu=0
  while :; do
    alive || die "the VM stopped (see qemu-cdboot output in $work)"
    if [ $SECONDS -ge $end ]; then
      shot "$out/live.png"
      [ "$menu" = 1 ] || die "no GRUB menu in ${limit}s (see live.png)"
      die "GRUB's menu, then no live desktop in ${limit}s (see grub-menu.png, live.png)"
    fi
    now=$(screen || echo unknown)
    if [ "$menu" = 0 ] && [ "$now" = menu ]; then
      shot "$out/grub-menu.png"
      say "PASS  GRUB menu (grub-menu.png)"
      menu=1
    elif [ "$menu" = 1 ] && [ "$now" = lit ]; then
      sleep "$settle"
      shot "$out/live.png"
      { [ "$(screen)" = lit ] && drawn "$out/live.png"; } || die "the desktop did not stay drawn (see live.png)"
      say "PASS  live desktop after GRUB (live.png)"
      break
    fi
    # GRUB waits 5 s: look often until its menu was seen.
    if [ "$menu" = 0 ]; then sleep 0.5; else sleep "$poll"; fi
  done
  vm_stop
  say "PASS  CD boot check"
  exit 0
fi

# ---- 1. live boot ----------------------------------------------------------------
extra=""
[ "$full" = 1 ] && extra="safyre.autoinstall=/dev/vda"
mapfile -d '' kargs < <(live_kernel "$extra")
say "live boot${extra:+ with $extra}"
vm_start live "${kargs[@]}" "${cdrom[@]}"
end=$((SECONDS + limit))
log=$out/serial-live.log
splashed=0
while :; do
  alive || die "the VM stopped before the live desktop (see serial-live.log)"
  [ $SECONDS -lt $end ] || { shot "$out/live.png"; die "no live desktop after ${limit}s (see live.png, serial-live.log)"; }
  if [ "$splashed" = 0 ] && grep -aq 'Switching root' "$log"; then
    shot "$out/splash.png" && say "saved splash.png (Plymouth, at switch-root)"
    splashed=1
  fi
  grep -aq 'COMMAND=/usr/libexec/safyre-install-helper' "$log" && break
  sleep "$poll"
done
say "the Install drop started its helper"
wait_drawn "$out/live.png" "$end" "$settle" || die "the live screen stayed blank (see serial-live.log)"
say "PASS  live desktop (live.png)"

if [ "$full" = 0 ]; then
  vm_stop
  say "PASS  live check"
  exit 0
fi

# ---- 2. unattended install ----------------------------------------------------------
say "installing to /dev/vda (unattended); waiting for the reboot"
while alive && [ $SECONDS -lt $end ]; do
  shot "$work/now.png" && drawn "$work/now.png" && cp "$work/now.png" "$out/install.png"
  sleep 15
done
alive && die "the install did not finish in ${limit}s (see install.png, serial-live.log)"
grep -aEq 'safyre-install.*(Installation complete|Complete!)' "$log" ||
  die "the live system rebooted but the install did not report success (see serial-live.log, install.png)"
say "PASS  installed; the live system rebooted"

# ---- 3. boot the installed disk ------------------------------------------------------
say "booting the installed disk (no ISO, no extra arguments)"
vm_start installed
end=$((SECONDS + limit))
wait_drawn "$out/setup.png" "$end" $((settle * 3)) || { shot "$out/setup.png"; die "the installed system drew nothing (see setup.png)"; }
say "saved setup.png"
vm_stop

# ---- 4. offline checks of the installed disk ----------------------------------------------
# guest-checks.sh goes to the live system as a tiny raw disk (vdb) that bash
# reads as a script; padded with newlines to whole sectors.
cp "$here/guest-checks.sh" "$work/checks.img"
pad=$(( (512 - $(stat -c %s "$work/checks.img") % 512) % 512 ))
head -c "$pad" /dev/zero | tr '\0' '\n' >>"$work/checks.img"
say "checking the installed disk from the live system (guest-checks.sh)"
mapfile -d '' kargs < <(live_kernel 'systemd.run="/usr/bin/bash /dev/vdb --disk /dev/vda --console" systemd.run_success_action=poweroff systemd.run_failure_action=poweroff')
vm_start check "${kargs[@]}" "${cdrom[@]}" -drive "if=virtio,format=raw,readonly=on,file=$work/checks.img"
vm_wait_exit "$limit" || die "the check boot did not finish in ${limit}s (see serial-check.log)"
grep -a '@@GC ' "$out/serial-check.log" | tr -d '\r' | sed 's/.*@@GC //' >"$out/guest-checks.txt" || :
cat "$out/guest-checks.txt"
grep -qx 'END fails=0' "$out/guest-checks.txt" || die "guest checks failed (guest-checks.txt)"
say "PASS  full check (live, install, setup, guest checks)"
