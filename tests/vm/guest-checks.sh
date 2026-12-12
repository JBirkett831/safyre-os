#!/usr/bin/env bash
# guest-checks.sh: checks a Safyre OS system installed from the live ISO,
# offline (the installed system is not running).
#
#   guest-checks.sh ROOT                 check the tree at ROOT
#   guest-checks.sh --disk DEV [--console]
#       mount the btrfs root (and its other btrfs subvolumes) of disk DEV,
#       then check it. iso-check.sh runs it this way inside the live ISO,
#       booted with systemd.run=, against the disk the ISO just installed to.
#       --console writes the result lines to /dev/console with an "@@GC "
#       prefix (the harness reads them from the serial log).
#
# Prints PASS/FAIL per check and a last line "END fails=N"; exits 1 if any
# check failed. Uses rpm --root, systemctl --root and dnf5 --installroot.
# Helpers are called through check() (shellcheck cannot see that).
# shellcheck disable=SC2329
set -uo pipefail

prefix=""
disk=""
root=""
while [ $# -gt 0 ]; do
  case $1 in
    --disk) disk=${2:?--disk needs a device}; shift 2 ;;
    --console) prefix="@@GC "; exec >/dev/console 2>&1; shift ;;
    -*) echo "guest-checks.sh: unknown option $1" >&2; exit 2 ;;
    *) root=$1; shift ;;
  esac
done

fails=0
say() { printf '%s%s\n' "$prefix" "$*"; }
pass() { say "PASS  $*"; }
fail() { say "FAIL  $*"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@"; then pass "$what"; else fail "$what"; fi; }
not() { ! "$@"; }
finish() { say "END fails=$fails"; [ "$fails" -eq 0 ]; exit $?; }

# ---- mount the installed root ---------------------------------------------
if [ -n "$disk" ]; then
  root=${GUEST_CHECKS_MNT:-/run/guest-checks/sys}
  mkdir -p "$root"
  part=$(blkid -t TYPE=btrfs -o device "$disk"* 2>/dev/null | head -n1)
  if [ -z "$part" ] || ! mount -o subvol=root "$part" "$root"; then
    fail "mount the btrfs root subvolume of $disk (${part:-no btrfs partition})"
    finish
  fi
  pass "mounted $part (subvol=root)"
  uuid=$(blkid -s UUID -o value "$part")
  # Other subvolumes of the same file system that fstab mounts (e.g. /var).
  while read -r spec mnt type opts _; do
    [ "$type" = btrfs ] && [ "$mnt" != / ] || continue
    [ "$spec" = "UUID=$uuid" ] || continue
    sub=$(tr ',' '\n' <<<"$opts" | sed -n 's/^subvol=//p')
    [ -n "$sub" ] || continue
    if mount -o "subvol=$sub" "$part" "$root$mnt"; then
      pass "mounted subvol $sub at $mnt"
    else
      fail "mount subvol $sub at $mnt"
    fi
  done < <(grep -v '^[[:space:]]*#' "$root/etc/fstab" 2>/dev/null)
fi
[ -n "$root" ] && [ -d "$root/etc" ] || { fail "installed root ${root:-(none given)} has /etc"; finish; }

f() { printf '%s/%s' "$root" "${1#/}"; }
absent() { [ ! -e "$(f "$1")" ] && [ ! -L "$(f "$1")" ]; }
not_installed() { ! rpm --root "$root" -q "$1" >/dev/null 2>&1; }
installed() { rpm --root "$root" -q "$1" >/dev/null 2>&1; }
# A file that must be there and readable for a "has no ..." check to pass.
lacks() { [ -r "$2" ] && ! grep -q "$1" "$2"; }
enabled() { [ "$(systemctl --root="$root" is-enabled "$1" 2>/dev/null)" = enabled ]; }

# ---- what it is -------------------------------------------------------------
check "os-release NAME is Safyre OS" grep -qx 'NAME="Safyre OS"' "$(f /usr/lib/os-release)"

# ---- accounts ---------------------------------------------------------------
passwd=$(f /etc/passwd)
if [ -r "$passwd" ]; then
  people=$(awk -F: '$3 >= 1000 && $3 < 60000 { print $1 }' "$passwd" | paste -sd' ')
  check "no people (UID 1000-59999)${people:+: $people}" test -z "$people"
else
  fail "no people (UID 1000-59999): /etc/passwd not readable"
fi
check "no liveuser" lacks '^liveuser:' "$passwd"
root_pw=$(awk -F: '$1 == "root" { print $2 }' "$(f /etc/shadow)")
check "root is locked" grep -Eq '^[!*]' <<<"$root_pw"

# ---- packages ---------------------------------------------------------------
for p in safyre-install anaconda-core anaconda-tui livesys-scripts flatpak initial-setup plasma-setup; do
  check "not installed: $p" not_installed "$p"
done
for p in safyre-desktop safyre-greeter meniscus greetd safyre-release-identity-fedora; do
  check "installed: $p" installed "$p"
done

# ---- boot and login ---------------------------------------------------------
check "greetd.service enabled" enabled greetd.service
check "safyre-setup.socket enabled" enabled safyre-setup.socket
dm=$(readlink "$(f /etc/systemd/system/display-manager.service)")
check "display manager is greetd ($dm)" test "${dm##*/}" = greetd.service
target=$(systemctl --root="$root" get-default 2>/dev/null)
check "default target is graphical ($target)" test "$target" = graphical.target
check "greetd config has no live auto-login" \
  lacks initial_session "$(f /usr/share/safyre/greetd/config.toml)"
check "/etc/vconsole.conf present ($(tr '\n' ' ' <"$(f /etc/vconsole.conf)" 2>/dev/null))" \
  test -s "$(f /etc/vconsole.conf)"
tz=$(readlink "$(f /etc/localtime)")
check "time zone UTC ($tz)" grep -Eq '/(UTC|Etc/UTC)$' <<<"$tz"

# ---- live-only leftovers ----------------------------------------------------
for p in /etc/polkit-1/rules.d/49-safyre-live-install.rules \
  /etc/xdg/autostart/safyre-install.desktop \
  /usr/libexec/livesys/sessions.d/livesys-safyre \
  /etc/sysconfig/livesys \
  /etc/systemd/system/flatpak-add-fedora-repos.service \
  /usr/libexec/safyre-install-post \
  /usr/libexec/safyre-install-helper \
  /root/anaconda-ks.cfg \
  /root/original-ks.cfg \
  /var/log/anaconda \
  /var/lib/flatpak; do
  check "absent: $p" absent "$p"
done

units=$(f /etc/systemd/system)
links=$(find "$units" -name 'livesys*' -printf '%P ' 2>/dev/null)
links=${links% }
check "no livesys service links${links:+: $links}" test -d "$units" -a -z "$links"

# ---- repositories -----------------------------------------------------------
want="copr:copr.fedorainfracloud.org:safyre:safyre fedora updates"
repos=$(dnf5 -q --installroot="$root" --setopt=cachedir=/tmp/guest-checks-dnf \
  repolist --enabled 2>/dev/null | awk '$1 != "repo" { print $1 }' | sort | paste -sd' ')
check "enabled repos are fedora, updates, Safyre COPR (got: ${repos:-none})" test "$repos" = "$want"

# ---- first-start setup ------------------------------------------------------
log=$(f /var/log/safyre-greeter/meniscus/meniscus.log)
check "meniscus greeter log: first-start setup" grep -q 'nobody to log in yet: first-start setup' "$log"

finish
