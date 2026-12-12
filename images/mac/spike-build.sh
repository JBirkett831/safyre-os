#!/usr/bin/env bash
# spike-build.sh VARIANT OUTDIR (SPIKE, Task 1): builds an Asahi installer
# package with kiwi, as root in a privileged Fedora 45 aarch64 container.
#   stock  : Fedora Asahi Remix's own f45 description, profile Minimal, at
#            the pinned upstream commit (baseline)
#   safyre : this directory, profile Safyre
# OUTDIR gets <variant>.zip (esp/, boot.img, root.img), <variant>.json (the
# installer_data entry), <variant>-report.txt (sizes + platform facts) and
# <variant>.packages. Packaging follows upstream make-asahi-installer-package.sh
# (vendored in upstream/); Task 3 replaces this with make-package.sh.
set -euo pipefail

variant=${1:?usage: spike-build.sh stock|safyre OUTDIR}
out=${2:?usage: spike-build.sh stock|safyre OUTDIR}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=${WORK:-/work}
upstream_url=https://forge.fedoraproject.org/asahi/kiwi-descriptions.git
upstream_commit=cfca689774f52563c6c3ce992b10a09d48e7663d   # branch f45
max=2147483648

step() { printf '\n==> %s\n' "$*"; }

step "Installing kiwi + packaging tools"
dnf -y -q install kiwi-cli kiwi-systemdeps kiwi-systemdeps-disk-images distribution-gpg-keys \
  git-core curl /usr/bin/7z util-linux file zip zstd btrfs-progs e2fsprogs dracut >/dev/null
kiwi-ng --version

mkdir -p "$work" "$out"
case $variant in
  stock)
    rm -rf "$work/kd"
    git clone -q "$upstream_url" "$work/kd"
    git -C "$work/kd" checkout -q "$upstream_commit"
    desc=$work/kd; profile=Minimal ;;
  safyre) desc=$here; profile=Safyre ;;
  *) echo "unknown variant $variant" >&2; exit 2 ;;
esac

trap 'cp "$work/kiwi-$variant.log" "$out/" 2>/dev/null || :' EXIT
step "kiwi build ($variant, profile $profile)"
rm -rf "$work/kiwi"
start=$(date +%s)
kiwi-ng --debug --type oem --profile "$profile" --logfile "$work/kiwi-$variant.log" system build \
  --description "$desc" --target-dir "$work/kiwi"
echo "kiwi took $(( $(date +%s) - start )) s"

raw=$(find "$work/kiwi" -maxdepth 1 -name '*.raw' | head -n1)
[ -n "$raw" ] || { echo "no raw image" >&2; exit 1; }
cp "$work/kiwi"/*.packages "$out/$variant.packages" 2>/dev/null || :

step "Packaging (as upstream make-asahi-installer-package.sh)"
pkg=$work/pkg; rm -rf "$pkg" "$work/parts"; mkdir -p "$pkg/esp" "$work/parts"
fdisk -Lnever -lu -b 4096 "$raw"
# partitions 1 ESP, 2 /boot, 3 root; 4096-byte sectors (target_blocksize)
while read -r dev s e n; do
  dd if="$raw" of="$work/parts/p${dev##*[!0-9]}" skip="$s" count="$n" bs=4096 conv=sparse status=none
done < <(fdisk -Lnever -lu -b 4096 "$raw" | awk -v r="$raw" 'index($1, r) == 1 { print $1, $2, $3, $4 }')
7z x -bd -o"$pkg/esp" "$work/parts/p1" >/dev/null
# The ESP as kiwi made it (FAT, volume id as fstab expects), for the Mac KVM
# spike: the installer formats the ESP itself; there is no mtools on the Mac.
zstd -q -T0 -c "$work/parts/p1" >"$out/$variant-esp.img.zst"
mv "$work/parts/p2" "$pkg/boot.img"
mv "$work/parts/p3" "$pkg/root.img"
sed -i 's:source :configfile :' "$pkg/esp/EFI/fedora/grub.cfg"
rm -f "$pkg/esp/EFI/BOOT/grubaa64.efi" "$pkg/esp/EFI/BOOT/grub.cfg"
esp_volume_id=$(file "$work/parts/p1" | awk -v 'RS=,' '/serial number/ { print $3 }')
esp_size=$(stat -c %s "$work/parts/p1")
boot_size=$(stat -c %s "$pkg/boot.img")
root_size=$(stat -c %s "$pkg/root.img")
(cd "$pkg" && 7z a -bd -tzip -r "$out/$variant.zip" . >/dev/null)
zip_size=$(stat -c %s "$out/$variant.zip")
cat >"$out/$variant.json" <<EOF
{"name": "spike $variant", "default_os_name": "spike $variant",
 "boot_object": "m1n1.bin", "next_object": "m1n1/boot.bin",
 "package": "$variant.zip", "icon": "fedora.icns", "supported_fw": [], "extras": [],
 "partitions": [
  {"name": "EFI", "type": "EFI", "size": "${esp_size}B", "format": "fat", "volume_id": "$esp_volume_id",
   "copy_firmware": true, "copy_installer_data": true, "source": "esp"},
  {"name": "Boot", "type": "Linux", "size": "${boot_size}B", "image": "boot.img"},
  {"name": "Root", "type": "Linux", "size": "${root_size}B", "expand": true, "image": "root.img"}]}
EOF

step "Report"
root=$work/kiwi/build/image-root
rep=$out/$variant-report.txt
{
  echo "variant=$variant profile=$profile upstream=$upstream_url@$upstream_commit"
  echo "zip_bytes=$zip_size (limit $max) $([ "$zip_size" -lt "$max" ] && echo UNDER || echo OVER)"
  echo "raw_apparent=$(stat -c %s "$raw") raw_allocated=$(du -B1 "$raw" | cut -f1)"
  echo "esp_bytes=$esp_size volume_id=$esp_volume_id"
  echo "boot_img_bytes=$boot_size boot_img_allocated=$(du -B1 "$pkg/boot.img" | cut -f1)"
  echo "root_img_bytes=$root_size root_img_allocated=$(du -B1 "$pkg/root.img" | cut -f1)"
  echo "--- root.img btrfs"
  btrfs inspect-internal dump-super "$pkg/root.img" | grep -E '^(fsid|metadata_uuid|label|total_bytes|bytes_used)' || :
  echo "--- boot.img ext4"
  dumpe2fs -h "$pkg/boot.img" 2>/dev/null | grep -E 'UUID|Block count|Free blocks|Block size' || :
  echo "--- zip members"
  7z l "$out/$variant.zip" | tail -n +12
  if [ -d "$root" ]; then
    echo "--- image root du"; du -sh --apparent-size "$root" 2>/dev/null || :
    echo "--- fstab"; cat "$root/etc/fstab"
    echo "--- BLS entries"; cat "$root"/boot/loader/entries/*.conf 2>/dev/null || :
    echo "--- grub.cfg (ESP)"; cat "$pkg/esp/EFI/fedora/grub.cfg"
    echo "--- enabled units"; systemctl --root="$root" list-unit-files --state=enabled --no-legend --no-pager 2>/dev/null || :
    echo "--- default target"; readlink "$root/etc/systemd/system/default.target" || :
    echo "--- platform packages"
    chroot "$root" rpm -q kernel-16k kernel-16k-core kernel-16k-modules-extra asahi-scripts dracut-asahi \
      update-m1n1 asahi-fwupdate uboot-images-armv8 m1n1 asahi-platform-metapackage fedora-asahi-remix-scripts \
      alsa-ucm-asahi tiny-dfr asahi-repos fedora-asahi-remix-release safyre-release-identity \
      fedora-asahi-remix-release-identity-basic initial-setup plasma-setup cloud-utils-growpart || :
    echo "--- os-release"; cat "$root/usr/lib/os-release" 2>/dev/null || :
    echo "--- first-boot / grow / uuid units and scripts"
    grep -rlis -e growpart -e growfs -e btrfstune -e 'tune2fs -U' -e 'uuid' \
      "$root/usr/lib/systemd/system" "$root/etc/systemd/system" "$root/usr/libexec/fedora-asahi-remix-scripts" \
      "$root/usr/lib/dracut/modules.d/99asahi-firmware" 2>/dev/null | sed "s|$root||" | head -40 || :
    for f in "$root"/usr/lib/systemd/system/asahi-*.service; do echo "## ${f#$root}"; cat "$f"; done
    echo "--- dracut confs"; cat "$root"/usr/lib/dracut/dracut.conf.d/*.conf "$root"/etc/dracut.conf.d/*.conf 2>/dev/null | grep -v '^#' | grep . || :
    echo "--- initramfs: hostonly? virtio modules?"
    for i in "$root"/boot/initramfs-*.img; do
      echo "## ${i#$root} $(stat -c %s "$i")"
      lsinitrd "$i" 2>/dev/null | grep -E 'hostonly|virtio|nvme|btrfs\.ko|dracut modules' | head -40 || :
      lsinitrd -f etc/cmdline.d/*.conf "$i" 2>/dev/null || :
    done
    echo "--- kernel config virtio"
    grep -E '^CONFIG_(VIRTIO_BLK|VIRTIO_PCI|VIRTIO_SCSI|DRM_VIRTIO_GPU|VIRTIO_NET|VIRTIO_INPUT|BTRFS_FS|SERIAL_AMBA_PL011)=' "$root"/boot/config-* 2>/dev/null || :
    echo "--- vendorfw / firmware loading"
    ls "$root/usr/lib/dracut/modules.d/99asahi-firmware" 2>/dev/null || :
    cat "$root/usr/lib/dracut/modules.d/99asahi-firmware/load-asahi-firmware.sh" 2>/dev/null || :
    echo "--- people / root"; awk -F: '$3 >= 1000 && $3 < 60000' "$root/etc/passwd"; grep '^root:' "$root/etc/shadow" | cut -c1-8
    echo "--- biggest packages (KiB)"
    chroot "$root" rpm -qa --qf '%{SIZE} %{NAME}\n' | sort -n | tail -30 | awk '{ printf "  %8d %s\n", $1 / 1024, $2 }'
    echo "--- package count"; chroot "$root" rpm -qa | wc -l
  fi
} >"$rep" 2>&1
cat "$rep"
cp "$work/kiwi-$variant.log" "$out/" 2>/dev/null || :
[ "$zip_size" -lt "$max" ] || { echo "zip is not under 2 GiB" >&2; exit 1; }
