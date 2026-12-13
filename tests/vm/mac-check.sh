#!/usr/bin/env bash
# mac-check.sh: KVM smoke test for the Safyre OS Mac image (Asahi installer zip).
#
#   tests/vm/mac-check.sh ZIP [--esp FILE.zst] [--out DIR] [--work DIR]
#                         [--root-gib N] [--mem MB] [--keep]
#
# Lays the zip out the way Asahi's installer does (GPT disk: EFI, Boot
# (boot.img), Root (root.img, partition grown to --root-gib, default 24, to
# exercise first-boot expand)) as sparse files in the work dir, and boots it
# with KVM + edk2, no kernel/initrd tricks:
#   boot 1: first boot. Waits for greetd and a drawn screen, saves setup.png
#           (the setup drop), powers off.
#   offline (host, from the raw disk): root fsid != the image's build UUID and
#           metadata_uuid == the build UUID; the BLS entry names the new UUID;
#           total_bytes fills the 24 GB partition; both safyre-root-uuid steps
#           logged; boot 1 had no [FAILED] units.
#   boot 2: the second boot (by the new UUID), the debug shell on tty9 running
#           tests/vm/mac-guest-checks.sh (a tiny raw disk) inside the real
#           system: new UUID mounted, no file still names the build UUID, root
#           fills the partition, no people, keymap us, greetd + safyre-greeter
#           running, no unexpected failed units / error-level journal lines.
# The ESP is the one kiwi made (Safyre-OS-<date>-mac-esp.img.zst, a release
# asset: gh release download mac-<date> -p 'Safyre-OS-*-mac.zip'
# -p 'Safyre-OS-*-mac-esp.img.zst'; default: next to ZIP); there is no mtools here to
# build a FAT from esp/ without root. Its files are compared with the zip's
# esp/ (7z).
#
# Needs: unzip, zstd, sfdisk, debugfs, btrfs (btrfs-progs), 7z, python3,
# qemu-system-aarch64 + edk2-aarch64, /dev/kvm. No root. The firmware messages
# of a VM (no m1n1) are expected; the allow-lists live here and in
# mac-guest-checks.sh, each with its reason.
# Writes to --out (default build/mac-check): setup.png, serial-1.log,
# serial-2.log, guest-checks.txt, mac-check.txt (the PASS/FAIL list). Disk and
# work files are in --work (default OUT/work; the harness makes it and deletes
# it at the end unless --keep). Exit 0 = every check passed.
# shellcheck disable=SC2016
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../.." && pwd)

zip="" esp="" out=$repo/build/mac-check work="" root_gib=24 mem=4096 keep=0
while [ $# -gt 0 ]; do
  case $1 in
    --esp) esp=${2:?}; shift 2 ;;
    --out) out=${2:?}; shift 2 ;;
    --work) work=${2:?}; shift 2 ;;
    --root-gib) root_gib=${2:?}; shift 2 ;;
    --mem) mem=${2:?}; shift 2 ;;
    --keep) keep=1; shift ;;
    -h | --help) sed -n '2,/^# it at the end/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "mac-check.sh: unknown option $1" >&2; exit 2 ;;
    *) zip=$1; shift ;;
  esac
done
[ -f "$zip" ] || { echo "usage: mac-check.sh ZIP [options] (ZIP not found: '$zip')" >&2; exit 2; }
zip=$(realpath "$zip")
[ -n "$esp" ] || esp=${zip%.zip}-esp.img.zst
[ -f "$esp" ] || { echo "mac-check.sh: ESP image not found: $esp (--esp FILE.zst)" >&2; exit 2; }
esp=$(realpath "$esp")
mkdir -p "$out"
out=$(realpath "$out")
[ -n "$work" ] || work=$out/work
[ ! -e "$work" ] || { echo "mac-check.sh: work dir $work exists; remove it or pick another (--work)" >&2; exit 2; }
mkdir -p "$work"
work=$(realpath "$work")

t0=$SECONDS
say() { printf '%s  %s\n' "$(date +%H:%M:%S)" "$*"; }
fails=0
: >"$out/mac-check.txt"
rec() { printf '%s\n' "$*" | tee -a "$out/mac-check.txt"; }
pass() { rec "PASS  $*"; }
fail() { rec "FAIL  $*"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@"; then pass "$what"; else fail "$what"; fi; }
die() { rec "FAIL  $*"; exit 1; }
vm_pid=""
cleanup() {
  [ -z "$vm_pid" ] || kill "$vm_pid" 2>/dev/null || :
  # The work dir was made by this script (it refuses an existing one).
  [ "$keep" = 1 ] || rm -rf "${work:?}"
}
trap cleanup EXIT

for t in unzip zstd sfdisk debugfs btrfs 7z python3 qemu-system-aarch64 dd awk; do
  command -v "$t" >/dev/null || die "missing tool: $t"
done
[ -w /dev/kvm ] || die "/dev/kvm is not writable"
fw_code=/usr/share/edk2/aarch64/QEMU_EFI-pflash.raw
fw_vars=/usr/share/edk2/aarch64/vars-template-pflash.raw
[ -f "$fw_code" ] && [ -f "$fw_vars" ] || die "edk2-aarch64 firmware not found in /usr/share/edk2/aarch64"

# ---- the disk ------------------------------------------------------------------------
mib=1048576
member_size() { unzip -Zl "$zip" "$1" | awk 'NR == 1 { print $4 }'; }
esp_b=$(zstd -lv "$esp" 2>/dev/null | awk '/Decompressed Size/ { gsub(/[(),]/, ""); for (i = 1; i <= NF; i++) if ($i == "B") print $(i - 1) }' | tail -1)
boot_b=$(member_size boot.img)
root_b=$(member_size root.img)
[ -n "$esp_b" ] && [ -n "$boot_b" ] && [ -n "$root_b" ] || die "cannot size the members (esp=$esp_b boot=$boot_b root=$root_b)"
esp_m=$(( (esp_b + mib - 1) / mib )); boot_m=$(( (boot_b + mib - 1) / mib )); root_m=$(( root_gib * 1024 ))
[ $((root_m * mib)) -gt "$root_b" ] || die "--root-gib $root_gib is not bigger than root.img ($root_b B)"
say "zip $(basename "$zip"): esp=$esp_b boot=$boot_b root=$root_b; root partition ${root_gib} GiB"
disk=$work/disk.raw
truncate -s $(( (1 + esp_m + boot_m + root_m + 1) * mib )) "$disk"
sfdisk -q "$disk" <<EOT
label: gpt
start=2048, size=$((esp_m * 2048)), type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name=EFI
size=$((boot_m * 2048)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=Boot
size=$((root_m * 2048)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=Root
EOT
esp_off=1
boot_off=$((1 + esp_m))
root_off=$((1 + esp_m + boot_m))
root_part_bytes=$((root_m * mib))

# The ESP image against the zip's esp/ (file names; the zip lacks the GRUB
# loader files make-package.sh drops, so only "in the zip, not on the ESP" counts).
zstd -dc "$esp" >"$work/esp.img"
7z l -ba "$work/esp.img" 2>/dev/null | awk '$3 !~ /^D/ { print $NF }' | sort >"$work/esp-files.txt" || :
unzip -Z1 "$zip" 'esp/*' | sed 's,^esp/,,' | grep -Ev '/$|^$' | sort >"$work/zip-esp.txt" || :
missing=$(comm -13 "$work/esp-files.txt" "$work/zip-esp.txt" | tr '\n' ' ')
nesp=$(wc -l <"$work/zip-esp.txt")
check "every file of the zip's esp/ ($nesp) is on the ESP image (missing: ${missing:-none})" test -z "$missing"
dd if="$work/esp.img" of="$disk" bs=1M seek=$esp_off conv=sparse,notrunc status=none
rm -f "$work/esp.img"

unzip -p "$zip" boot.img | dd of="$work/boot.img" bs=1M conv=sparse status=none
dd if="$work/boot.img" of="$disk" bs=1M seek=$boot_off conv=sparse,notrunc status=none
rm -f "$work/boot.img"
unzip -p "$zip" root.img | dd of="$disk" bs=1M seek=$root_off conv=sparse,notrunc status=none
say "disk laid out: $(du -h --apparent-size "$disk" | cut -f1) apparent, $(du -h "$disk" | cut -f1) allocated"

# ---- helpers: root superblock, BLS entry ---------------------------------------------------
super() { # super FIELD: field of the root partition's btrfs superblock
  dd if="$disk" of="$work/super.bin" bs=1M skip=$root_off count=1 status=none
  btrfs inspect-internal dump-super "$work/super.bin" 2>/dev/null | awk -v f="$1" '$1 == f && $2 !~ /^0{8}-0{4}-0{4}-0{4}-0{12}$/ { print $2; exit }'
}
bls_dev="$disk?offset=$((boot_off * mib))"
bls_name() { debugfs -R 'ls -p /loader/entries' "$bls_dev" 2>/dev/null | awk -F/ '$6 ~ /\.conf$/ { print $6; exit }'; }
bls_read() { debugfs -R "cat /loader/entries/$1" "$bls_dev" 2>/dev/null; }
bls_write() { # bls_write NAME FILE
  debugfs -w -R "rm /loader/entries/$1" "$bls_dev" >/dev/null 2>&1 || :
  debugfs -w -R "write $2 /loader/entries/$1" "$bls_dev" >/dev/null 2>&1
}

build_fsid=$(super fsid)
build_total=$(super total_bytes)
[ -n "$build_fsid" ] || die "cannot read the root superblock of root.img"
say "image: fsid (build UUID) $build_fsid, total_bytes $build_total"
check "image root has no metadata_uuid yet (pristine)" test -z "$(super metadata_uuid)"
bls=$(bls_name)
[ -n "$bls" ] || die "no BLS entry in boot.img (/loader/entries)"
bls_read "$bls" >"$work/bls.orig"
grep -q "root=UUID=$build_fsid" "$work/bls.orig" || die "BLS entry does not name the build UUID $build_fsid"
# Harness-only arguments (never in the image): serial console + journal on it.
harness="console=tty0 console=ttyAMA0 systemd.journald.forward_to_console=1"
sed "s|^options .*|& $harness|" "$work/bls.orig" >"$work/bls.1"
bls_write "$bls" "$work/bls.1" || die "cannot write the BLS entry"

# ---- QEMU ---------------------------------------------------------------------------------
sock=$work/qmp.sock
vm_start() { # vm_start NAME [QEMU ARGS]
  local name=$1; shift
  rm -f "$sock"
  qemu-system-aarch64 -M virt,gic-version=host -accel kvm -cpu host -smp 4 -m "$mem" \
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=$fw_code" \
    -drive "if=pflash,format=raw,unit=1,file=$work/vars.fd" \
    -drive "if=virtio,format=raw,file=$disk" "$@" \
    -device virtio-gpu-pci -display none \
    -device qemu-xhci -device usb-kbd -device usb-tablet \
    -nic none -serial "file:$out/serial-$name.log" -qmp "unix:$sock,server=on,wait=off" \
    >"$work/qemu-$name.out" 2>&1 &
  vm_pid=$!
  for _ in $(seq 50); do [ -S "$sock" ] && return 0; kill -0 "$vm_pid" 2>/dev/null || break; sleep 0.2; done
  cat "$work/qemu-$name.out" >&2
  die "QEMU did not start ($name)"
}
alive() { kill -0 "$vm_pid" 2>/dev/null; }
qmp() { python3 -I "$here/qmp.py" "$sock" "$@"; }
vm_wait_exit() { local end=$((SECONDS + $1)); while alive && [ $SECONDS -lt "$end" ]; do sleep 2; done; ! alive; }
# The power button first (the greeter may hold it and suspend instead, which
# also syncs the disk), then QEMU quits.
vm_stop() {
  qmp powerdown >/dev/null 2>&1 || :
  vm_wait_exit 60 || { qmp quit >/dev/null 2>&1 || kill "$vm_pid"; vm_wait_exit 20 || :; }
  vm_pid=""
}
limit=900
cp "$fw_vars" "$work/vars.fd"

# ---- boot 1: first boot, the greeter --------------------------------------------------------------
say "boot 1 (first boot): waiting for greetd and a drawn screen"
log=$out/serial-1.log
vm_start 1
end=$((SECONDS + limit))
while :; do
  alive || die "the VM stopped during boot 1 (see serial-1.log)"
  [ $SECONDS -lt $end ] || { qmp shot "$out/setup.png" >/dev/null 2>&1 || :; die "greetd not started in ${limit}s (see serial-1.log)"; }
  grep -aq 'Started greetd.service' "$log" && break
  sleep 3
done
pass "boot 1: greetd.service started"
# A blank or empty screen compresses to a few KB; the setup drop is far larger.
shown=0
while alive && [ $SECONDS -lt $end ]; do
  if qmp shot "$work/now.png" >/dev/null 2>&1 && [ "$(stat -c %s "$work/now.png")" -gt 20000 ]; then
    sleep 20
    qmp shot "$out/setup.png" >/dev/null 2>&1 && shown=1
    break
  fi
  sleep 3
done
check "boot 1: the screen is drawn (setup.png: the setup drop)" bash -c '[ "$1" = 1 ] && [ "$(stat -c %s "$2")" -gt 20000 ]' _ "$shown" "$out/setup.png"
vm_stop

# ---- offline checks of the disk after boot 1 -----------------------------------------------------
new_fsid=$(super fsid)
meta=$(super metadata_uuid)
total=$(super total_bytes)
say "after boot 1: fsid $new_fsid, metadata_uuid ${meta:-none}, total_bytes $total"
check "root fsid changed from the build UUID ($build_fsid -> $new_fsid)" bash -c '[ -n "$1" ] && [ "$1" != "$2" ]' _ "$new_fsid" "$build_fsid"
check "metadata_uuid is the build UUID (btrfstune -M kept it)" test "$meta" = "$build_fsid"
check "root total_bytes grew past the image size ($build_total -> $total)" bash -c '[ "$1" -gt "$2" ]' _ "$total" "$build_total"
check "root total_bytes within 1% of the ${root_gib} GiB partition ($total of $root_part_bytes)" \
  bash -c '[ "$1" -le "$2" ] && [ "$1" -ge $(( $2 * 99 / 100 )) ]' _ "$total" "$root_part_bytes"
bls_read "$bls" >"$work/bls.after"
check "BLS entry now names the new UUID" grep -q "root=UUID=$new_fsid" "$work/bls.after"
check "BLS entry no longer names the build UUID" bash -c '! grep -q "$1" "$2"' _ "$build_fsid" "$work/bls.after"
check "serial: initrd step logged (first boot ... gets its own UUID)" grep -aq "safyre-root-uuid: first boot: root file system on .* gets its own UUID $new_fsid" "$log"
check "serial: finish step logged (root UUID old -> new)" grep -aq "safyre-root-uuid: .*root UUID $build_fsid -> $new_fsid" "$log"
check "serial: systemd-growfs grew the root" grep -aqE 'Successfully resized "/"|Resized "/"' "$log"
# [FAILED] lines on boot 1's console. Allowed, and why: none so far. The
# initrd's "Failed to preset ... Read-only file system" and the "Missing
# asahi,efi-system-partition variable" firmware message are plain messages,
# not [FAILED] units (no m1n1 in a VM), and units for Apple hardware are
# skipped by their ConditionVirtualization=no, not failed.
allow_failed1='^$'
failed1=$(grep -a '\[FAILED\]' "$log" | tr -d '\r' | sed 's/\x1b\[[0-9;]*m//g' | grep -Ev "$allow_failed1" | sort -u || :)
check "boot 1: no [FAILED] units on the console${failed1:+ ($(tr '\n' ';' <<<"$failed1"))}" test -z "$failed1"
rec "INFO  expected VM-only console messages: $(grep -ac 'Missing asahi,efi-system-partition' "$log") x 'Missing asahi,efi-system-partition variable' (no m1n1 in a VM), $(grep -ac 'Failed to preset all unit.*Read-only file system' "$log") x initrd preset on read-only /etc"

# ---- boot 2: second boot (by the new UUID), checks inside the system -------------------------------------
say "boot 2: second boot with the in-guest checks (root debug shell on tty9)"
{
  printf 'BUILD_FSID=%s\nROOT_PART_BYTES=%s\n' "$build_fsid" "$root_part_bytes"
  cat "$here/mac-guest-checks.sh"
} >"$work/checks.img"
pad=$(( (512 - $(stat -c %s "$work/checks.img") % 512) % 512 ))
head -c "$pad" /dev/zero | tr '\0' '\n' >>"$work/checks.img"
# systemd.run= is not honoured by the installed system (the generator never queued
# its unit in the run on 7b4413d), so, as the ISO harness does for the live
# system, a root debug shell on tty9 runs the checks: typed in through QMP,
# output on the serial console.
sed "s|^options .*|& systemd.debug-shell=1|" "$work/bls.after" >"$work/bls.2"
bls_write "$bls" "$work/bls.2" || die "cannot write the BLS entry for boot 2"
log2=$out/serial-2.log
vm_start 2 -drive "if=none,id=chk,format=raw,file=$work/checks.img" -device virtio-blk-pci,drive=chk,serial=machk
end=$((SECONDS + limit))
while alive && ! grep -aq 'Started greetd.service' "$log2" && [ $SECONDS -lt "$end" ]; do sleep 3; done
sleep 20
qmp key ctrl+alt+f9 >/dev/null 2>&1 || :
sleep 3
qmp type 'bash /dev/disk/by-id/virtio-machk
' >/dev/null 2>&1 || :
while alive && ! grep -aq '@@MC END' "$log2" && [ $SECONDS -lt "$end" ]; do sleep 3; done
grep -aq '@@MC END' "$log2" || fail "boot 2: the in-guest checks did not finish in ${limit}s (see serial-2.log)"
vm_stop
grep -a '@@MC ' "$log2" | tr -d '\r' | sed 's/.*@@MC //' >"$out/guest-checks.txt" || :
tee -a "$out/mac-check.txt" <"$out/guest-checks.txt"
grep -qx 'END fails=0' "$out/guest-checks.txt" || fail "in-guest checks did not end with fails=0 (guest-checks.txt)"
n=$(grep -c '^FAIL' "$out/guest-checks.txt" || :)
fails=$((fails + n))
check "boot 2 booted by the new UUID (kernel line root=UUID=$new_fsid)" grep -aq "root=UUID=$new_fsid" "$log2"

rec "mac-check: $fails failure(s), $((SECONDS - t0)) s"
[ "$fails" -eq 0 ]
