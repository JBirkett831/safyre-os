#!/usr/bin/env bash
# make-package.sh RAW OUTDIR: turns kiwi's raw Mac disk image into an Asahi
# installer package. Adapted from Fedora Asahi Remix's
# make-asahi-installer-package.sh (upstream/, GPL-3.0-or-later):
#   OUTDIR/Safyre-OS-<YYYYMMDD>-mac.zip   esp/, boot.img, root.img, safyre.icns
#   OUTDIR/Safyre-OS-<YYYYMMDD>-mac.zip.sha256
#   OUTDIR/installer_data.json            {"os_list": [ the Safyre OS entry ]}
#   OUTDIR/Safyre-OS-<YYYYMMDD>-mac-esp.img.zst  the ESP as kiwi made it (VM tests only)
# Env: SAFYRE_PACKAGE_URL  the entry's "package" (default: the zip's name,
#                          relative; the release workflow sets the asset URL)
#      SAFYRE_BUILD_DATE   YYYYMMDD (default: today, UTC)
#      WORK                scratch space (default /var/tmp)
# supported_fw comes from Fedora's live entry (supported-fw.sh); no fallback.
# Fails if the zip is not under 2 GiB.
# Needs: 7z, fdisk, file, jq, curl, zstd, rsvg-convert.
set -euo pipefail

raw=${1:?usage: make-package.sh RAW OUTDIR}
out=${2:?usage: make-package.sh RAW OUTDIR}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
release=$(sed -n 's:.*<release-version>\(.*\)</release-version>.*:\1:p' "$here/config.xml")
date=${SAFYRE_BUILD_DATE:-$(date -u +%Y%m%d)}
name=Safyre-OS-$date-mac
max=2147483648
die() { echo "make-package.sh: $*" >&2; exit 1; }

[ -r "$raw" ] || die "$raw does not exist or cannot be read"
[[ $date =~ ^[0-9]{8}$ ]] || die "SAFYRE_BUILD_DATE must be YYYYMMDD (got $date)"
mkdir -p "$out"
out=$(cd "$out" && pwd)
[ ! -e "$out/$name.zip" ] || die "$out/$name.zip already exists"

# First, so a missing/garbled upstream list stops the build before any work.
fw=$("$here/supported-fw.sh" "$release") || die "no supported_fw for Fedora $release (see above)"
echo "supported_fw (Fedora Asahi Remix $release): $fw"
for c in 7z fdisk file jq curl zstd rsvg-convert; do command -v "$c" >/dev/null || die "needs $c"; done

work=$(mktemp -d "${WORK:-/var/tmp}/safyre-mac-pkg.XXXXXX")
trap 'rm -rf "$work"' EXIT

# Partitions 1 ESP, 2 /boot, 3 root; 4096-byte sectors (target_blocksize).
n=0
while read -r s c; do
  n=$((n + 1))
  dd if="$raw" of="$work/p$n" skip="$s" count="$c" bs=4096 conv=sparse status=none
done < <(fdisk -Lnever -lu -b 4096 "$raw" | awk -v r="$raw" 'index($1, r) == 1 { print $2, $4 }')
[ "$n" = 3 ] || die "expected 3 partitions in $raw, found $n"

pkg=$work/package
mkdir -p "$pkg/esp"
7z x -bd -o"$pkg/esp" "$work/p1" >/dev/null
mv "$work/p2" "$pkg/boot.img"
mv "$work/p3" "$pkg/root.img"

# GRUB on the ESP, as Fedora's (https://bugzilla.redhat.com/show_bug.cgi?id=2235692)
sed -i 's:source :configfile :' "$pkg/esp/EFI/fedora/grub.cfg"
rm -f "$pkg/esp/EFI/BOOT/grubaa64.efi" "$pkg/esp/EFI/BOOT/grub.cfg"
[ -f "$pkg/esp/m1n1/boot.bin" ] || die "no m1n1/boot.bin on the ESP"

esp_volume_id=$(file "$work/p1" | awk -v 'RS=,' '/serial number/ { print $3 }')
# `file` drops leading zeros (0x841b46d); write all 8 digits, as fstab has them.
[[ $esp_volume_id =~ ^0x[0-9a-f]{1,8}$ ]] || die "cannot read the ESP volume id (got '$esp_volume_id')"
esp_volume_id=$(printf '0x%08x' "$esp_volume_id")
esp_size=$(stat -c %s "$work/p1")
boot_size=$(stat -c %s "$pkg/boot.img")
root_size=$(stat -c %s "$pkg/root.img")
zstd -q -T0 -c "$work/p1" >"$out/$name-esp.img.zst"

# Boot picker icon from the Safyre logo: PNG-based icns (ic07..ic10).
icns() { # OUT SVG
  local t sz f len total=8
  local -a parts=()
  for t in ic07:128 ic08:256 ic09:512 ic10:1024; do
    sz=${t#*:}; f=$work/icon-$sz.png
    rsvg-convert -w "$sz" -h "$sz" -o "$f" "$2"
    parts+=("${t%:*}" "$f"); total=$((total + 8 + $(stat -c %s "$f")))
  done
  be32() { printf '%b' "$(printf '\\x%02x\\x%02x\\x%02x\\x%02x' $(($1 >> 24 & 255)) $(($1 >> 16 & 255)) $(($1 >> 8 & 255)) $(($1 & 255)))"; }
  { printf icns; be32 "$total"
    set -- "${parts[@]}"
    while [ $# -gt 0 ]; do
      len=$((8 + $(stat -c %s "$2"))); printf %s "$1"; be32 "$len"; cat "$2"; shift 2
    done; } >"$1"
}
icns "$pkg/safyre.icns" "$here/../../art/logo.svg"

(cd "$pkg" && 7z a -bd -tzip -r "$out/$name.zip" . >/dev/null)
(cd "$out" && sha256sum "$name.zip" >"$name.zip.sha256")
zip_size=$(stat -c %s "$out/$name.zip")

jq -n --arg pkg "${SAFYRE_PACKAGE_URL:-$name.zip}" --argjson fw "$fw" --arg vol "$esp_volume_id" \
  --arg esp "${esp_size}B" --arg boot "${boot_size}B" --arg root "${root_size}B" '
  {os_list: [{
    name: "Safyre OS", default_os_name: "Safyre OS",
    boot_object: "m1n1.bin", next_object: "m1n1/boot.bin",
    package: $pkg, icon: "safyre.icns", supported_fw: $fw, extras: [],
    partitions: [
      {name: "EFI", type: "EFI", size: $esp, format: "fat", volume_id: $vol,
       copy_firmware: true, copy_installer_data: true, source: "esp"},
      {name: "Boot", type: "Linux", size: $boot, image: "boot.img"},
      {name: "Root", type: "Linux", size: $root, expand: true, image: "root.img"}]}]}' >"$out/installer_data.json"

echo "$name.zip: $zip_size bytes ($((zip_size * 1000 / max / 10)).$((zip_size * 1000 / max % 10)) % of 2 GiB)"
echo "  esp $esp_size B (volume $esp_volume_id), boot.img $boot_size B, root.img $root_size B ($(du -B1 "$pkg/root.img" | cut -f1) B allocated)"
[ "$zip_size" -lt "$max" ] || die "$name.zip is $zip_size bytes, not under 2 GiB ($max): trim packages (biggest listed above)"
