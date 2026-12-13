#!/usr/bin/env bash
# check-image.sh ISO: checks a Safyre OS live ISO without mounting anything
# (works unprivileged, in CI and in a plain fedora:45 container).
#
# Reads the ISO with xorriso, its EFI boot image with mtools, and the live
# root (LiveOS/squashfs.img, erofs) in place with dump.erofs --offset. The
# package list comes from the image's own rpm database.
# Needs: xorriso, mtools, erofs-utils (dump.erofs), rpm.
# Prints PASS/FAIL per check; exits 1 if anything failed.
set -euo pipefail

iso=${1:?usage: check-image.sh ISO}
[ -f "$iso" ] || { echo "check-image.sh: no such file: $iso" >&2; exit 2; }
missing=()
for t in xorriso mcopy dump.erofs rpm; do command -v "$t" >/dev/null || missing+=("$t"); done
[ ${#missing[@]} -eq 0 ] || { echo "check-image.sh: missing tools: ${missing[*]} (dnf install xorriso mtools erofs-utils rpm)" >&2; exit 2; }

max=2147483648
fails=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@"; then pass "$what"; else fail "$what"; fi; }
not() { ! "$@"; }
matches() { grep -Eq -- "$2" <<<"$1"; }   # TEXT ERE
ends_with() { [[ $1 == *"$2" ]]; }
none_found() { [ -z "$(find "$@")" ]; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
x() { xorriso -indev "$iso" "$@" 2>/dev/null; }

# ---- the ISO itself ------------------------------------------------------
size=$(stat -L -c %s "$iso")
check "ISO is under 2 GiB ($size < $max bytes)" test "$size" -lt "$max"

volid=$(x -pvd_info | sed -n 's/^Volume Id *: *//p')
check "volume label is Safyre-OS (got '$volid')" test "$volid" = Safyre-OS

x -osirrox on -extract /boot "$tmp/iso/boot" -extract /EFI "$tmp/iso/EFI" >/dev/null || :
arch=$(find "$tmp/iso/boot" -mindepth 1 -maxdepth 1 -type d \( -name aarch64 -o -name x86_64 \) -printf '%f\n' | head -n1)
check "ISO has boot files for one arch (${arch:-none})" test -n "$arch"
arch=${arch:-unknown}
loader=boot/$arch/loader
check "kernel at /$loader/linux" test -s "$tmp/iso/$loader/linux"
check "initrd at /$loader/initrd" test -s "$tmp/iso/$loader/initrd"

# El Torito: UEFI only (no BIOS boot image, no BIOS GRUB).
eltorito=$(x -report_el_torito plain)
check "El Torito has a UEFI boot image" grep -Eq '^El Torito boot img *: *[0-9]+ +UEFI' <<<"$eltorito"
check "El Torito has no BIOS boot image (UEFI only)" \
  not matches "$eltorito" '^El Torito boot img *: *[0-9]+ +BIOS'
check "no BIOS GRUB (i386-pc) or isolinux on the ISO" \
  none_found "$tmp/iso" -name i386-pc -o -name 'isolinux*' -o -name eltorito.img

# The EFI boot image (FAT) the firmware actually reads.
efi_n=$(awk '$3 == "boot" && $7 == "UEFI" { print $6; exit }' <<<"$eltorito")
efi_lba=$(awk '$3 == "boot" && $7 == "UEFI" { print $NF; exit }' <<<"$eltorito")
efi_blks=$(awk -v n="$efi_n" '$3 == "img" && $4 == "blks" && $6 == n { print $7; exit }' <<<"$eltorito")
mkdir -p "$tmp/esp"
if [ -n "$efi_lba" ] && [ -n "$efi_blks" ]; then
  dd if="$iso" of="$tmp/esp.img" bs=2048 skip="$efi_lba" count="$efi_blks" status=none
  mcopy -n -s -i "$tmp/esp.img" ::/ "$tmp/esp/" 2>/dev/null || :
fi
check "EFI boot image has EFI/BOOT" test -d "$tmp/esp/EFI/BOOT"

# Menu files: every GRUB config on the ISO and in the EFI image.
mapfile -t cfgs < <(find "$tmp/iso" "$tmp/esp" -type f \( -name '*.cfg' -o -name '*.conf' \) | sort)
check "found GRUB menu files (${#cfgs[@]})" test "${#cfgs[@]}" -gt 0
fedora_hits=$(grep -Hin -e fedora -e anaconda "${cfgs[@]}" 2>/dev/null | sed "s|$tmp/||" || :)
check "no Fedora/Anaconda words in boot menu files${fedora_hits:+: $fedora_hits}" test -z "$fedora_hits"
menu=$tmp/iso/boot/grub2/grub.cfg
[ -f "$menu" ] || menu=$tmp/iso/EFI/BOOT/grub.cfg
titles=$(sed -n 's/^[[:space:]]*menuentry "\([^"]*\)".*/\1/p' "$menu" 2>/dev/null | paste -sd'|')
check "boot menu is exactly 'Try Safyre OS' (got '$titles')" test "$titles" = "Try Safyre OS"
entry() { awk -v t="$1" 'index($0, "menuentry \"" t "\"") { on = 1; next } on && /^}/ { exit } on' "$menu"; }
check "no nomodeset entry (basic graphics left out, Ruling R13b)" not matches "$(cat "$menu" 2>/dev/null)" nomodeset
check "plain entry starts the live root (rd.live.image, CDLABEL=Safyre-OS)" \
  matches "$(entry 'Try Safyre OS')" 'root=live:CDLABEL=Safyre-OS .*rd\.live\.image'

# ---- the live root (erofs inside the ISO) --------------------------------
lba=$(x -find /LiveOS/squashfs.img -exec report_lba | awk -F, '/File data lba/ { gsub(/ /, "", $2); print $2; exit }')
check "ISO has LiveOS/squashfs.img" test -n "$lba"
off=$(( ${lba:-0} * 2048 ))
fs() { dump.erofs --offset="$off" "$@" "$iso" 2>/dev/null; }
has() { fs --path="$1" | grep -q '^Path :'; }
cat_() { fs --cat --path="$1"; }
ls_() { fs --ls --path="$1" | awk 'f && $3 != "." && $3 != ".." { print $3 } /NID TYPE/ { f = 1 }'; }
check "live root is erofs" matches "$(fs -s)" 'Filesystem UUID|Filesystem magic'

mkdir -p "$tmp/rpm"
cat_ /usr/lib/sysimage/rpm/rpmdb.sqlite >"$tmp/rpm/rpmdb.sqlite" || :
rpm --dbpath "$tmp/rpm" -qa --qf '%{NAME}\n' 2>/dev/null | sort -u >"$tmp/pkgs" || :
check "read the image's package list ($(wc -l <"$tmp/pkgs") packages)" test "$(wc -l <"$tmp/pkgs")" -gt 300
installed() { grep -qx -- "$1" "$tmp/pkgs"; }

# The Safyre app list is shared with the Mac image (safyre-packages.xml).
shared_list=$(dirname "$(readlink -f "$0")")/safyre-packages.xml
mapfile -t shared < <(sed -n 's/^[[:space:]]*<package name="\([^"]*\)"\/>.*/\1/p' "$shared_list")
check "shared Safyre package list read (${#shared[@]} packages)" test "${#shared[@]}" -ge 16
need=("${shared[@]}" safnet-search safyre-app-icons safyre-release-identity-fedora safyre-install efibootmgr
  livesys-scripts greetd anaconda-core anaconda-tui rsync kitty glibc-langpack-en)
for p in "${need[@]}"; do check "installed: $p" installed "$p"; done
never=(blender firefox code vivaldi-stable initial-setup initial-setup-gui plasma-setup
  anaconda-live anaconda-webui anaconda-gui grub2-pc grub2-pc-modules glibc-all-langpacks
  fedora-flathub-remote fedora-third-party fedora-workstation-repositories
  element element-desktop obsidian musescore)
for p in "${never[@]}"; do check "not installed: $p" not installed "$p"; done
other_identity=$(grep -E '^(fedora|generic)-release-identity' "$tmp/pkgs" | paste -sd' ' || :)
check "no other release identity${other_identity:+ ($other_identity)}" test -z "$other_identity"

osrel=$(cat_ /usr/lib/os-release) || osrel=""
check "os-release NAME is Safyre OS" grep -qx 'NAME="Safyre OS"' <<<"$osrel"

# Accounts: root locked, nobody else.
# A failed read is a FAIL line, not a silent abort (set -e).
if shadow=$(cat_ /etc/shadow); then
  root_pw=$(awk -F: '$1 == "root" { print $2 }' <<<"$shadow")
  check "root is locked" matches "$root_pw" '^!'
else
  fail "read /etc/shadow from the live root"
fi
if passwd=$(cat_ /etc/passwd); then
  people=$(awk -F: '$3 >= 1000 && $3 < 60000 { print $1 }' <<<"$passwd" | paste -sd' ')
  check "no people in /etc/passwd${people:+ ($people)}" test -z "$people"
else
  fail "read /etc/passwd from the live root"
fi

# Repositories: exactly Fedora, its updates and the Safyre COPR are enabled.
# dnf5 reads /etc/yum.repos.d, /etc/distro.repos.d and /usr/share/dnf5/repos.d
# (Fedora's own files), then /etc/dnf/repos.override.d.
repo_files=()
for d in /etc/yum.repos.d /etc/distro.repos.d /usr/share/dnf5/repos.d; do
  while read -r f; do [ -n "$f" ] && repo_files+=("$d/$f"); done < <(ls_ "$d" | sort)
done
odd=""
for f in "${repo_files[@]}"; do
  case $f in
    /usr/share/dnf5/repos.d/fedora.repo | /usr/share/dnf5/repos.d/fedora-updates.repo | \
      /usr/share/dnf5/repos.d/fedora-updates-testing.repo | /usr/share/dnf5/repos.d/fedora-cisco-openh264.repo | \
      "/etc/yum.repos.d/_copr:copr.fedorainfracloud.org:safyre:safyre.repo") ;;
    *) odd+=" $f" ;;
  esac
done
check "only Fedora and Safyre COPR repo files${odd:+ (extra:$odd)}" test -z "$odd"
overrides=()
while read -r f; do [ -n "$f" ] && overrides+=("/etc/dnf/repos.override.d/$f"); done < <(ls_ /etc/dnf/repos.override.d | sort)
enabled=$( { for f in "${repo_files[@]}"; do echo "#FILE repo"; cat_ "$f"; echo; done
  for f in "${overrides[@]}"; do echo "#FILE override"; cat_ "$f"; echo; done; } | awk '
  /^#FILE/ { kind = $2; id = ""; next }
  /^\[/ { id = substr($0, 2, length($0) - 2); if (kind == "repo") { defined[id] = 1; en[id] = 1 } next }
  /^enabled[[:space:]]*=/ && id != "" && (id in defined) {
    v = $0; sub(/^[^=]*=[[:space:]]*/, "", v); en[id] = (v == "1" || v == "True" || v == "true") }
  END { for (i in defined) if (en[i]) print i }' | sort | paste -sd' ')
check "enabled repos are fedora, updates, Safyre COPR (got '$enabled')" \
  test "$enabled" = "copr:copr.fedorainfracloud.org:safyre:safyre fedora updates"

# No Flatpak remotes.
check "flatpak-add-fedora-repos is masked" test "$(cat_ /etc/systemd/system/flatpak-add-fedora-repos.service)" = /dev/null
remotes=$( { ls_ /etc/flatpak/remotes.d; ls_ /usr/share/flatpak/remotes.d; } 2>/dev/null | paste -sd' ' || :)
check "no Flatpak remote files${remotes:+ ($remotes)}" test -z "$remotes"
check "no Flatpak system repo" not has /var/lib/flatpak/repo/config

# Live session wiring (config.sh + root/).
wants=$(for d in $(ls_ /etc/systemd/system | grep '\.wants$'); do ls_ "/etc/systemd/system/$d"; done | sort -u)
for u in livesys.service livesys-late.service; do
  check "enabled: $u" grep -qx "$u" <<<"$wants"
done
check "greetd is the display manager" ends_with "$(cat_ /etc/systemd/system/display-manager.service)" /greetd.service
check "default target is graphical" ends_with "$(cat_ /etc/systemd/system/default.target)" /graphical.target
check "livesys session is safyre" grep -qx 'livesys_session="safyre"' <<<"$(cat_ /etc/sysconfig/livesys)"
check "livesys-safyre hook present" has /usr/libexec/livesys/sessions.d/livesys-safyre
check "Plymouth theme is safyre" grep -qx 'Theme=safyre' <<<"$(cat_ /etc/plymouth/plymouthd.conf)"
check "Install drop autostarts" has /etc/xdg/autostart/safyre-install.desktop
check "live polkit rule present" has /etc/polkit-1/rules.d/49-safyre-live-install.rules
check "install post-cleanup present" has /usr/libexec/safyre-install-post
check "kitty's own app entry is hidden" grep -qx 'NoDisplay=true' <<<"$(cat_ /usr/local/share/applications/kitty.desktop)"
check "SafNet opens web links" grep -qx 'x-scheme-handler/https=safnet.desktop' <<<"$(cat_ /etc/xdg/mimeapps.list)"

# Nothing from the spike or the build left behind.
check "no serial auto-login (SPIKE-ONLY)" not has /etc/systemd/system/serial-getty@.service.d
serial=$(grep -E '^serial-getty@' <<<"$wants" | paste -sd' ' || :)
check "no serial getty enabled${serial:+ ($serial)}" test -z "$serial"
check "live initrd dracut config not in the live root" not has /etc/dracut.conf.d/90-safyre-live-initrd.conf

echo
if [ "$fails" -gt 0 ]; then
  echo "check-image: $fails check(s) FAILED for $(basename "$iso")"
  exit 1
fi
echo "check-image: all checks passed for $(basename "$iso") ($size bytes)"
