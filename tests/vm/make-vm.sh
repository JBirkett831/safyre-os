#!/usr/bin/env bash
# make-vm.sh: builds and boots a fresh Fedora VM with Safyre installed and no
# people accounts, to check first-start setup end to end (see README.md).
#
# What it does, in order:
#   1. Checks the host (qemu, KVM, firmware, an ISO tool, disk space).
#   2. Downloads the Fedora Cloud Base aarch64 image and checks its sha256.
#   3. Makes a copy-on-write overlay disk (the download stays clean).
#   4. Makes a cloud-init seed ISO holding your local RPMs. On first boot the
#      VM installs them, makes graphical.target the default, enables greetd,
#      removes the cloud user (zero people left), and reboots.
#   5. Boots it with qemu + KVM.
#
# Nothing here needs root. Run with --dry-run to see the plan without doing it.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../.." && pwd)

# The Fedora release to test on. Change it with FEDORA=46 when moving on.
FEDORA=${FEDORA:-45}
BASE_URL=${BASE_URL:-https://dl.fedoraproject.org/pub/fedora/linux/releases/$FEDORA/Cloud/aarch64/images}
IMAGE_RE="Fedora-Cloud-Base-Generic-$FEDORA-[0-9.]+\.aarch64\.qcow2"

rpms=$repo/build/rpms
dir=$repo/build/vm
nonet=0
dry=0
debug=0

usage() {
  cat <<USAGE
Usage: tests/vm/make-vm.sh [options]

  --rpms DIR   folder with the RPMs to install (default: build/rpms)
  --dir DIR    work folder for the image, disk and seed (default: build/vm)
  --no-net     boot with no network (tests the Wi-Fi-first path)
  --debug      set root's password to "safyre" so you can log in on the serial
               console (this terminal). Off by default; root stays locked.
  --dry-run    print what would be downloaded and run; change nothing
  --help       this text

Environment: FEDORA=$FEDORA (release to test), BASE_URL (download folder).
USAGE
}

while [ $# -gt 0 ]; do
  case $1 in
    --rpms) rpms=${2:?--rpms needs a folder}; shift 2 ;;
    --dir) dir=${2:?--dir needs a folder}; shift 2 ;;
    --no-net) nonet=1; shift ;;
    --debug) debug=1; shift ;;
    --dry-run) dry=1; shift ;;
    --help | -h) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

problems=0
missing() { printf 'MISSING: %s\n' "$*" >&2; problems=$((problems + 1)); }
say() { printf '%s\n' "$*"; }
# run CMD...: prints the command in a dry run, runs it otherwise.
run() {
  if [ "$dry" = 1 ]; then printf '  would run:'; printf ' %q' "$@"; printf '\n'; else "$@"; fi
}

# ---- 1. Preflight ----------------------------------------------------------
say "==> Checking this machine"
command -v qemu-system-aarch64 >/dev/null ||
  missing "qemu-system-aarch64 (Fedora: sudo dnf install qemu-system-aarch64-core)"
command -v qemu-img >/dev/null || missing "qemu-img (Fedora: sudo dnf install qemu-img)"
if [ ! -w /dev/kvm ]; then
  missing "/dev/kvm is not writable (is KVM on? are you in the kvm group?)"
fi

code="" vars=""
for pair in \
  /usr/share/edk2/aarch64/QEMU_EFI-silent-pflash.raw:/usr/share/edk2/aarch64/vars-template-pflash.raw \
  /usr/share/edk2/aarch64/QEMU_EFI-pflash.raw:/usr/share/edk2/aarch64/vars-template-pflash.raw \
  /usr/share/AAVMF/AAVMF_CODE.fd:/usr/share/AAVMF/AAVMF_VARS.fd; do
  if [ -r "${pair%%:*}" ] && [ -r "${pair##*:}" ]; then code=${pair%%:*}; vars=${pair##*:}; break; fi
done
[ -n "$code" ] || missing "UEFI firmware for aarch64 (Fedora: sudo dnf install edk2-aarch64)"

iso_tool=
for t in genisoimage mkisofs xorrisofs; do
  if command -v "$t" >/dev/null; then iso_tool=$t; break; fi
done
[ -n "$iso_tool" ] || missing "an ISO tool (Fedora: sudo dnf install genisoimage)"
command -v curl >/dev/null || missing "curl (Fedora: sudo dnf install curl)"

# Free space: look at the nearest folder that already exists.
probe=$dir
while [ ! -d "$probe" ] && [ "$probe" != / ]; do probe=$(dirname "$probe"); done
free_kb=$(df -Pk "$probe" | awk 'NR==2 {print $4}')
if [ "${free_kb:-0}" -lt $((8 * 1024 * 1024)) ]; then
  missing "8G free disk in $probe (only $((${free_kb:-0} / 1024 / 1024))G free)"
fi

shopt -s nullglob
rpm_files=()
for f in "$rpms"/*.rpm; do
  case $f in *.src.rpm) ;; *) rpm_files+=("$f") ;; esac
done
if [ "${#rpm_files[@]}" -eq 0 ]; then
  missing "RPMs in $rpms (build them first: see tests/vm/README.md)"
fi
say "    firmware: ${code:-none}   iso tool: ${iso_tool:-none}   rpms: ${#rpm_files[@]} in $rpms"

if [ "$problems" -gt 0 ]; then
  if [ "$dry" = 1 ]; then
    say "    ($problems thing(s) missing; a real run would stop here)"
  else
    echo "Cannot continue: $problems thing(s) missing (see above)." >&2
    exit 1
  fi
fi

# ---- 2. Download and verify ------------------------------------------------
say "==> Fedora $FEDORA Cloud Base image from $BASE_URL"
run mkdir -p "$dir"
sums=$dir/CHECKSUM
if [ "$dry" = 1 ]; then
  say "  would download: $BASE_URL/Fedora-Cloud-$FEDORA-*-aarch64-CHECKSUM (small)"
  say "  would download: $BASE_URL/<image matching $IMAGE_RE> (about 500M, once)"
  image="$dir/<image>.qcow2"
else
  index=$(curl -fsSL "$BASE_URL/")
  sumname=$(grep -oE "Fedora-Cloud-$FEDORA-[0-9.]+-aarch64-CHECKSUM" <<<"$index" | head -n1) || true
  imgname=$(grep -oE "$IMAGE_RE" <<<"$index" | head -n1) || true
  if [ -z "$sumname" ] || [ -z "$imgname" ]; then
    echo "Could not find the Fedora $FEDORA Cloud image at $BASE_URL (not released yet? try FEDORA=...)." >&2
    exit 1
  fi
  image=$dir/$imgname
  curl -fsSL -o "$sums" "$BASE_URL/$sumname"
  if [ ! -f "$image" ]; then
    curl -fL -C - -o "$image.part" "$BASE_URL/$imgname"
    mv "$image.part" "$image"
  fi
  want=$(sed -n "s/^SHA256 ($imgname) = //p" "$sums")
  have=$(sha256sum "$image" | awk '{print $1}')
  if [ -z "$want" ] || [ "$want" != "$have" ]; then
    echo "Checksum of $imgname does not match $sumname. Delete it and try again." >&2
    exit 1
  fi
  say "    sha256 ok: $have"
fi

# ---- 3. Overlay disk and firmware variables --------------------------------
say "==> Overlay disk (the download stays clean; delete disk.qcow2 for a fresh VM)"
if [ "$dry" = 1 ] || [ ! -e "$dir/disk.qcow2" ]; then
  run qemu-img create -f qcow2 -b "$image" -F qcow2 "$dir/disk.qcow2" 16G
fi
if [ "$dry" = 1 ] || [ ! -e "$dir/vars.raw" ]; then
  run cp "${vars:-<firmware vars>}" "$dir/vars.raw"
fi

# ---- 4. cloud-init seed ----------------------------------------------------
say "==> cloud-init seed ($dir/seed.iso, volume label cidata; RPMs ride inside it)"
# shellcheck source-path=SCRIPTDIR source=../../packages/safyre-release-identity/upstream.env
. "$repo/packages/safyre-release-identity/upstream.env"
# upstream.env uses $FEDORA/$ARCH; dnf calls them $releasever/$basearch.
copr_url=${SAFYRE_REPO//\$FEDORA/\$releasever}
copr_url=${copr_url//\$ARCH/\$basearch}

user_data() {
  cat <<UD
#cloud-config
# Written by tests/vm/make-vm.sh. Installs Safyre, then leaves zero people.
write_files:
  - path: /etc/yum.repos.d/safyre.repo
    content: |
      [safyre]
      name=Safyre (COPR, for dependencies)
      baseurl=$copr_url
      enabled=1
      gpgcheck=0
  - path: /usr/local/sbin/safyre-vm-install
    permissions: '0755'
    content: |
      #!/bin/bash
      # Runs once. If the install fails, the cloud user stays so you can get in.
      set -eo pipefail
      fail() { echo "SAFYRE VM: install FAILED (see /var/log/safyre-vm-install.log); cloud user kept" | tee /dev/console; exit 1; }
      mkdir -p /mnt/seed
      mount -o ro /dev/disk/by-label/cidata /mnt/seed || fail
      dnf install -y /mnt/seed/rpms/*.rpm safyre-desktop greetd 2>&1 | tee /var/log/safyre-vm-install.log || fail
      systemctl set-default graphical.target || fail
      systemctl enable greetd.service || fail
UD
  if [ "$debug" = 1 ]; then
    echo '      echo root:safyre | chpasswd; passwd -u root'
  fi
  cat <<UD
      touch /etc/cloud/cloud-init.disabled
      umount /mnt/seed
      pkill -u fedora || true
      userdel -r fedora
      systemctl $([ "$nonet" = 1 ] && echo poweroff || echo reboot)
runcmd:
  - [ /usr/local/sbin/safyre-vm-install ]
UD
}

if [ "$dry" = 1 ]; then
  say "  would write user-data (installs rpms, set-default graphical.target, enable greetd,"
  say "  userdel -r fedora, then $([ "$nonet" = 1 ] && echo poweroff || echo reboot); debug root password: $([ "$debug" = 1 ] && echo yes || echo no)) and meta-data"
  say "  would run: $iso_tool -output $dir/seed.iso -volid cidata -joliet -rock <user-data meta-data rpms/>"
else
  stage=$(mktemp -d)
  trap 'rm -rf "$stage"' EXIT
  user_data >"$stage/user-data"
  printf 'instance-id: safyre-vm-%s\nlocal-hostname: safyre-vm\n' "$(date +%s)" >"$stage/meta-data"
  mkdir "$stage/rpms"
  cp -p "${rpm_files[@]}" "$stage/rpms/"
  "$iso_tool" -quiet -output "$dir/seed.iso" -volid cidata -joliet -rock "$stage"
fi

# ---- 5. Boot ---------------------------------------------------------------
say "==> Boot"
# boot NET...: runs qemu with the given network arguments.
boot_cmd() {
  cmd=(qemu-system-aarch64 -accel kvm -M "virt,gic-version=host" -cpu host -smp 4 -m 4096
    -drive "if=pflash,format=raw,readonly=on,file=${code:-<firmware code>}"
    -drive "if=pflash,format=raw,file=$dir/vars.raw"
    -drive "if=virtio,format=qcow2,file=$dir/disk.qcow2"
    -drive "if=virtio,format=raw,readonly=on,file=$dir/seed.iso"
    "$@"
    -device virtio-gpu-pci -display gtk
    -device qemu-xhci -device usb-kbd -device usb-tablet
    -serial mon:stdio)
}
# The install boot always has a network (dnf needs it). With --no-net the guest
# powers off when the install is done and the test boot starts without one.
boot_cmd -nic user
if [ "$dry" = 1 ]; then
  printf '  would run (install boot):'; printf ' %q' "${cmd[@]}"; printf '\n'
  if [ "$nonet" = 1 ]; then
    boot_cmd -nic none
    printf '  then, after the guest powers off (test boot, no network):'; printf ' %q' "${cmd[@]}"; printf '\n'
  fi
  say "Dry run: nothing was downloaded or created."
elif [ "$nonet" = 1 ]; then
  say "Install boot (with network): the guest powers off by itself when done."
  "${cmd[@]}"
  say "Test boot (no network)."
  boot_cmd -nic none
  exec "${cmd[@]}"
else
  say "First boot installs the RPMs (a few minutes), then reboots by itself."
  exec "${cmd[@]}"
fi
