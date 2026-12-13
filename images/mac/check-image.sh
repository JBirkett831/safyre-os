#!/usr/bin/env bash
# check-image.sh ZIP JSON: checks a Safyre OS Mac image (Asahi installer
# package) and its installer_data.json without mounting anything (works
# unprivileged, in CI and in a plain fedora:45 container).
#
# Reads the zip with unzip, boot.img (ext4) with debugfs, root.img (btrfs) with
# `btrfs restore` (only the files the checks need) and the initramfs with
# lsinitrd. The package list comes from the image's own rpm database.
# Needs: unzip, jq, btrfs-progs, e2fsprogs, rpm, dracut (lsinitrd),
# grub2-tools-extra (grub2-fstest: file contents from root.img).
# Work files go to TMPDIR (root.img is extracted sparse: ~2 GB real).
# Prints PASS/FAIL per check; exits 1 if anything failed.
set -euo pipefail

zip=${1:?usage: check-image.sh ZIP JSON}
json=${2:?usage: check-image.sh ZIP JSON}
for f in "$zip" "$json"; do [ -f "$f" ] || { echo "check-image.sh: no such file: $f" >&2; exit 2; }; done
missing=()
for t in unzip jq btrfs debugfs dumpe2fs rpm lsinitrd grub2-fstest; do command -v "$t" >/dev/null || missing+=("$t"); done
[ ${#missing[@]} -eq 0 ] || { echo "check-image.sh: missing tools: ${missing[*]} (dnf install unzip jq btrfs-progs e2fsprogs rpm dracut grub2-tools-extra)" >&2; exit 2; }

max=2147483648
fails=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@"; then pass "$what"; else fail "$what"; fi; }
not() { ! "$@"; }
matches() { grep -Eq -- "$2" <<<"$1"; }   # TEXT ERE
ends_with() { [[ $1 == *"$2" ]]; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# ---- the zip ------------------------------------------------------------
zipname=$(basename "$zip")
size=$(stat -L -c %s "$zip")
check "zip is under 2 GiB ($size < $max bytes)" test "$size" -lt "$max"
check "zip name is Safyre-OS-<YYYYMMDD>-mac.zip ($zipname)" matches "$zipname" '^Safyre-OS-[0-9]{8}-mac\.zip$'
members=$(unzip -Z1 "$zip" 2>/dev/null || :)
for m in esp/ boot.img root.img safyre.icns esp/m1n1/boot.bin esp/EFI/BOOT/BOOTAA64.EFI esp/EFI/fedora/grub.cfg; do
  check "zip has $m" grep -qx -- "$m" <<<"$members"
done
odd=$(grep -vE '^(esp/.*|boot\.img|root\.img|safyre\.icns)$' <<<"$members" | paste -sd' ' || :)
check "zip has nothing else${odd:+ ($odd)}" test -z "$odd"
check "no fallback GRUB on the ESP (as Fedora's packaging)" not grep -qE '^esp/EFI/BOOT/(grubaa64\.efi|grub\.cfg)$' <<<"$members"
msize() { unzip -Zl "$zip" "$1" 2>/dev/null | awk 'NR == 1 { print $4 }'; }
boot_b=$(msize boot.img); root_b=$(msize root.img)
for m in boot.img root.img; do
  b=$(msize "$m")
  check "$m size is a multiple of 4096 (${b:-?})" test "$(( ${b:-1} % 4096 ))" -eq 0
done
check "safyre.icns is an Apple icon (icns magic)" test "$(unzip -p "$zip" safyre.icns 2>/dev/null | head -c4)" = icns
espcfg=$(unzip -p "$zip" esp/EFI/fedora/grub.cfg 2>/dev/null || :)
check "ESP grub.cfg uses configfile, not source (rhbz 2235692)" \
  test "$(grep -c '^configfile ' <<<"$espcfg")" -ge 1 -a "$(grep -c '^source ' <<<"$espcfg")" -eq 0

# ---- installer_data.json --------------------------------------------------
if jq -e . "$json" >/dev/null 2>&1; then pass "installer_data.json is valid JSON"; else fail "installer_data.json is valid JSON"; fi
n=$(jq '.os_list | length' "$json" 2>/dev/null || echo 0)
check "os_list has exactly one entry (got $n)" test "$n" = 1
e() { jq -r ".os_list[0]$1" "$json" 2>/dev/null || :; }
check "name is Safyre OS" test "$(e .name)" = "Safyre OS"
check "default_os_name is Safyre OS" test "$(e .default_os_name)" = "Safyre OS"
check "icon is safyre.icns" test "$(e .icon)" = safyre.icns
check "boot_object is m1n1.bin" test "$(e .boot_object)" = m1n1.bin
check "next_object is m1n1/boot.bin" test "$(e .next_object)" = m1n1/boot.bin
pkg=$(e .package)
check "package is the zip (got '$pkg')" matches "$pkg" "(^|/)${zipname//./\\.}\$"
fw=$(jq -c '.os_list[0].supported_fw' "$json" 2>/dev/null || :)
check "supported_fw is a non-empty list of macOS versions (got $fw)" \
  jq -e '.os_list[0].supported_fw | type == "array" and length > 0 and all(type == "string" and test("^[0-9]+(\\.[0-9]+)*$"))' "$json"
check "extras is a list or object" jq -e '.os_list[0].extras | type == "array" or type == "object"' "$json"
check "three partitions" test "$(e '.partitions | length')" = 3
p() { e ".partitions[$1]$2"; }
check "partition 1: EFI, fat, from esp/, copies firmware + installer data" \
  jq -e '.os_list[0].partitions[0] | .name == "EFI" and .type == "EFI" and .format == "fat" and .source == "esp"
    and .copy_firmware == true and .copy_installer_data == true and (.size | test("^[0-9]+B$"))' "$json"
check "partition 2: Boot from boot.img, size = boot.img ($boot_b B)" test "$(p 1 .name)/$(p 1 .image)/$(p 1 .size)" = "Boot/boot.img/${boot_b}B"
check "partition 3: Root from root.img, expands, size = root.img ($root_b B)" \
  test "$(p 2 .name)/$(p 2 .image)/$(p 2 .size)/$(p 2 .expand)" = "Root/root.img/${root_b}B/true"
volid=$(p 0 .volume_id)
check "EFI volume_id is a FAT serial (got $volid)" matches "$volid" '^0x[0-9a-f]{8}$'

# ---- boot.img (ext4: /boot) -----------------------------------------------
unzip -p "$zip" boot.img 2>/dev/null | dd of="$tmp/boot.img" bs=1M conv=sparse status=none || :
d() { debugfs -R "$1" "$tmp/boot.img" 2>/dev/null; }
boot_uuid=$(dumpe2fs -h "$tmp/boot.img" 2>/dev/null | awk '/^Filesystem UUID:/ { print $3 }')
check "boot.img is ext4 (UUID ${boot_uuid:-?})" test -n "$boot_uuid"
check "ESP grub.cfg finds /boot by its UUID" grep -q -- "--fs-uuid --set=root $boot_uuid" <<<"$espcfg"
entries=$(d 'ls -p /loader/entries' | awk -F/ '$6 ~ /\.conf$/ { print $6 }')
check "one BLS entry on /boot ($(paste -sd" " <<<"$entries"))" test "$(grep -c . <<<"$entries")" -eq 1
bls=""
for x in $entries; do bls+=$(d "cat /loader/entries/$x"); bls+=$'\n'; done
kver=$(awk '$1 == "version" { print $2; exit }' <<<"$bls")
check "BLS entry boots the 16k kernel ($kver)" matches "$kver" '\+16k$'
bls_root=$(sed -n 's/^options .*root=UUID=\([0-9a-f-]*\).*/\1/p' <<<"$bls" | head -n1)

# ---- root.img (btrfs) -----------------------------------------------------
unzip -p "$zip" root.img 2>/dev/null | dd of="$tmp/root.img" bs=1M conv=sparse status=none || :
super=$(btrfs inspect-internal dump-super "$tmp/root.img" 2>/dev/null || :)
fsid=$(awk '$1 == "fsid" { print $2 }' <<<"$super")
check "root.img is btrfs (fsid ${fsid:-?})" test -n "$fsid"
check "root.img has its build fsid (not pre-scrambled: no METADATA_UUID)" not grep -q METADATA_UUID <<<"$super"
check "BLS root=UUID= is the root fsid (${bls_root:-none})" test -n "$fsid" -a "$bls_root" = "$fsid"

# Only what the checks read (btrfs restore matches every path against the
# regex, parents included). The root subvolume is "root" (fstab subvol=root).
r=$tmp/r
want='/etc(/.*)?|/usr(/lib(/os-release|/sysimage(/rpm(/rpmdb\.sqlite)?)?|/dracut(/modules\.d(/90safyre-root-uuid(/.*)?)?)?|/systemd(/system(/safyre-root-uuid\.service)?)?)?|/libexec(/safyre-root-uuid)?|/local(/share(/applications(/.*)?)?)?|/share(/dnf5(/repos\.d(/.*)?)?|/flatpak(/remotes\.d(/.*)?)?)?)?|/var(/lib(/flatpak(/repo(/config)?)?)?)?'
mkdir -p "$r"
btrfs restore -S -m -i -v --path-regex "^(/@)?(/root)?(|$want)\$" "$tmp/root.img" "$r" >"$tmp/restore.log" 2>&1 || :
sub=""
for c in /root /@/root /@ ""; do [ -d "$r$c/usr/lib" ] && { sub=$c; break; }; done
r=$r$sub
has() { [ -e "$r$1" ] || [ -L "$r$1" ]; }
# File contents via GRUB's btrfs reader: btrfs restore can't decompress the
# kernel's zstd inline extents ("zstd frame incomplete": small files come out
# empty). restore still gives the tree, symlinks and big files (rpmdb).
cat_() { # PATH (symlinks inside the image are followed by hand)
  local p=$1 t
  for _ in 1 2 3 4 5 6 7 8; do
    [ -L "$r$p" ] || break
    t=$(readlink "$r$p"); case $t in /*) p=$t ;; *) p=$(dirname "$p")/$t ;; esac
  done
  [ -f "$r$p" ] || return 1
  grub2-fstest "$tmp/root.img" cat "$sub$p" 2>/dev/null
}
link() { readlink "$r$1" 2>/dev/null || :; }
check "read the root subvolume (usr/lib/os-release)" has /usr/lib/os-release

fstab=$(cat_ /etc/fstab || :)
fst() { awk -v m="$1" '$2 == m { print $1 }' <<<"$fstab"; }
check "fstab / is the root fsid ($(fst /))" test "$(fst /)" = "UUID=$fsid"
check "fstab /home is the root fsid" test "$(fst /home)" = "UUID=$fsid"
check "fstab /boot is boot.img ($(fst /boot))" test "$(fst /boot)" = "UUID=$boot_uuid"
esp_uuid=$(fst /boot/efi); esp_uuid=${esp_uuid#UUID=}
check "fstab /boot/efi is the JSON's EFI volume_id ($esp_uuid ~ $volid)" \
  test "0x$(tr -d '-' <<<"$esp_uuid" | tr 'A-F' 'a-f')" = "$volid"
check "root grows on first boot (x-systemd.growfs on /)" \
  matches "$(awk '$2 == "/" { print $4 }' <<<"$fstab")" '(^|,)x-systemd\.growfs(,|$)'

mkdir -p "$tmp/rpm"
cp "$r/usr/lib/sysimage/rpm/rpmdb.sqlite" "$tmp/rpm/" 2>/dev/null || :
rpm --dbpath "$tmp/rpm" -qa --qf '%{NAME}\n' 2>/dev/null | sort -u >"$tmp/pkgs" || :
check "read the image's package list ($(wc -l <"$tmp/pkgs") packages)" test "$(wc -l <"$tmp/pkgs")" -gt 300
installed() { grep -qx -- "$1" "$tmp/pkgs"; }
shared_list=$(dirname "$(readlink -f "$0")")/../safyre-packages.xml
mapfile -t shared < <(sed -n 's/^[[:space:]]*<package name="\([^"]*\)"\/>.*/\1/p' "$shared_list")
check "shared Safyre package list read (${#shared[@]} packages)" test "${#shared[@]}" -ge 16
need=("${shared[@]}" safnet-search safyre-app-icons safyre-release-identity greetd glibc-langpack-en btrfs-progs
  kernel-16k kernel-16k-modules-extra asahi-scripts dracut-asahi update-m1n1 m1n1 uboot-images-armv8
  asahi-fwupdate asahi-platform-metapackage fedora-asahi-remix-scripts fedora-asahi-remix-release
  alsa-ucm-asahi tiny-dfr)
for p in "${need[@]}"; do check "installed: $p" installed "$p"; done
never=(safyre-release-identity-fedora fedora-asahi-remix-release-identity-basic safyre-install
  initial-setup initial-setup-gui plasma-setup livesys-scripts dracut-live anaconda-core
  firefox blender code vivaldi-stable fedora-flathub-remote fedora-third-party
  fedora-workstation-repositories glibc-all-langpacks)
for p in "${never[@]}"; do check "not installed: $p" not installed "$p"; done
plasma=$(grep -E '^(plasma-|kde-|anaconda|initial-setup)' "$tmp/pkgs" | paste -sd' ' || :)
check "no Plasma/KDE/Anaconda/initial-setup packages${plasma:+ ($plasma)}" test -z "$plasma"
other_identity=$(grep -E '^(fedora|generic|fedora-asahi-remix)-release-identity' "$tmp/pkgs" | paste -sd' ' || :)
check "no other release identity${other_identity:+ ($other_identity)}" test -z "$other_identity"

check "os-release NAME is Safyre OS" grep -qx 'NAME="Safyre OS"' <<<"$(cat_ /usr/lib/os-release)"

if shadow=$(cat_ /etc/shadow); then
  check "root is locked" matches "$(awk -F: '$1 == "root" { print $2 }' <<<"$shadow")" '^!'
else
  fail "read /etc/shadow"
fi
if passwd=$(cat_ /etc/passwd); then
  people=$(awk -F: '$3 >= 1000 && $3 < 60000 { print $1 }' <<<"$passwd" | paste -sd' ')
  check "no people in /etc/passwd${people:+ ($people)}" test -z "$people"
else
  fail "read /etc/passwd"
fi
check "machine-id is uninitialized (first boot makes one)" test "$(cat_ /etc/machine-id)" = uninitialized

# Repositories: Fedora, its updates, the Asahi platform repos (COPR group
# asahi, the Fedora Asahi Remix hotfixes) and the Safyre COPR; nothing else.
repo_files=()
for dd_ in /etc/yum.repos.d /etc/distro.repos.d /usr/share/dnf5/repos.d; do
  for f in "$r$dd_"/*.repo; do [ -f "$f" ] && repo_files+=("${f#"$r"}"); done
done
overrides=()
for f in "$r"/etc/dnf/repos.override.d/*.repo; do [ -f "$f" ] && overrides+=("${f#"$r"}"); done
enabled=$( { for f in "${repo_files[@]}"; do echo "#FILE repo"; cat_ "$f"; echo; done
  for f in "${overrides[@]}"; do echo "#FILE override"; cat_ "$f"; echo; done; } | awk '
  /^#FILE/ { kind = $2; id = ""; next }
  /^\[/ { id = substr($0, 2, length($0) - 2); if (kind == "repo") { defined[id] = 1; en[id] = 1 } next }
  /^enabled[[:space:]]*=/ && id != "" && (id in defined) {
    v = $0; sub(/^[^=]*=[[:space:]]*/, "", v); en[id] = (v == "1" || v == "True" || v == "true") }
  END { for (i in defined) if (en[i]) print i }' | sort | paste -sd' ')
odd_repos=$(tr ' ' '\n' <<<"$enabled" | grep -vE '^(fedora|updates|copr:copr\.fedorainfracloud\.org:safyre:safyre|copr:copr\.fedorainfracloud\.org:group_asahi:[A-Za-z0-9_.-]+|fedora-asahi-remix-hotfixes)$' | paste -sd' ' || :)
check "enabled repos: Fedora, updates, Asahi, Safyre COPR only (got '$enabled')" test -z "$odd_repos"
check "Asahi Steam COPR not enabled" not grep -qw 'copr:copr.fedorainfracloud.org:group_asahi:steam' <<<"$enabled"
check "Safyre COPR enabled" grep -qw 'copr:copr.fedorainfracloud.org:safyre:safyre' <<<"$enabled"
check "Fedora + updates enabled" test "$(tr ' ' '\n' <<<"$enabled" | grep -cxE 'fedora|updates')" -eq 2

if installed flatpak; then
  check "flatpak-add-fedora-repos is masked" test "$(link /etc/systemd/system/flatpak-add-fedora-repos.service)" = /dev/null
fi
remotes=$(find "$r/etc/flatpak/remotes.d" "$r/usr/share/flatpak/remotes.d" -mindepth 1 -printf '%f\n' 2>/dev/null | paste -sd' ' || :)
check "no Flatpak remote files${remotes:+ ($remotes)}" test -z "$remotes"
check "no Flatpak system repo" not has /var/lib/flatpak/repo/config

# Services and session.
wants=$(cd "$r/etc/systemd/system" 2>/dev/null && find . -path './*.wants/*' -printf '%f\n' | sort -u)
check "greetd is the display manager" ends_with "$(link /etc/systemd/system/display-manager.service)" /greetd.service
for u in safyre-setup.socket safyre-root-uuid.service asahi-setup-swap-firstboot.service asahi-extras-firstboot.service; do
  check "enabled: $u" grep -qx "$u" <<<"$wants"
done
check "default target is graphical" ends_with "$(link /etc/systemd/system/default.target)" /graphical.target
check "keyboard: US (vconsole)" grep -qx 'KEYMAP=us' <<<"$(cat_ /etc/vconsole.conf)"
check "Plymouth theme is safyre" grep -qx 'Theme=safyre' <<<"$(cat_ /etc/plymouth/plymouthd.conf)"
check "kitty's own app entry is hidden" grep -qx 'NoDisplay=true' <<<"$(cat_ /usr/local/share/applications/kitty.desktop)"
check "SafNet opens web links" grep -qx 'x-scheme-handler/https=safnet.desktop' <<<"$(cat_ /etc/xdg/mimeapps.list)"
check "kernel updates default to kernel-16k" grep -qx 'DEFAULTKERNEL=kernel-16k-core' <<<"$(cat_ /etc/sysconfig/kernel)"

# Root UUID scramble (README "Root UUID scramble"): initrd step + finish unit.
check "safyre-root-uuid helper is executable" test -x "$r/usr/libexec/safyre-root-uuid"
check "safyre-root-uuid dracut module present" has /usr/lib/dracut/modules.d/90safyre-root-uuid/module-setup.sh
check "dracut always adds safyre-root-uuid" grep -q 'safyre-root-uuid' <<<"$(cat_ /etc/dracut.conf.d/90-safyre-root-uuid.conf)"
initrd=/initramfs-$kver.img
d "dump $initrd $tmp/initrd.img" >/dev/null
lsi=$(lsinitrd "$tmp/initrd.img" 2>/dev/null || :)
check "initramfs read from /boot ($initrd)" test -n "$lsi"
check "initramfs has the safyre-root-uuid helper" grep -qE ' usr/libexec/safyre-root-uuid$' <<<"$lsi"
check "initramfs starts it before the root mount (initrd-root-device.target wants it)" \
  grep -qE 'initrd-root-device\.target\.wants/safyre-root-uuid-initrd\.service' <<<"$lsi"
check "initramfs has btrfstune" grep -qE ' usr/s?bin/btrfstune$' <<<"$lsi"

# Nothing from the spike or the build left behind.
check "no serial auto-login / debug shell" not has /etc/systemd/system/serial-getty@.service.d
serial=$(grep -E '^(serial-getty@|debug-shell)' <<<"$wants" | paste -sd' ' || :)
check "no serial getty or debug shell enabled${serial:+ ($serial)}" test -z "$serial"
check "update-m1n1 build flag removed from the ESP" not grep -qx 'esp/.builder' <<<"$members"

echo
if [ "$fails" -gt 0 ]; then
  echo "check-image: $fails check(s) FAILED for $zipname"
  exit 1
fi
echo "check-image: all checks passed for $zipname ($size bytes)"
