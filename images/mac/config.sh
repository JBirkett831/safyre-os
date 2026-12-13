#!/bin/bash
# kiwi runs this inside the finished image root. Adapted from Fedora Asahi
# Remix's config.sh (kiwi-descriptions f45, upstream/config.sh) for Safyre:
# no initial-setup, greetd + setup drop, graphical target, root UUID
# scrambled on first boot (README.md, "Root UUID scramble").
set -euxo pipefail

fail() { echo "config.sh: $*" >&2; exit 1; }

# shellcheck disable=SC1091,SC2154 # kiwi's files and variables
test -f /.kconfig && . /.kconfig
# shellcheck disable=SC1091
test -f /.profile && . /.profile
# shellcheck disable=SC2154
echo "Configure image: [$kiwi_iname]-[$kiwi_profiles]..."

# Machine-specific state: each install makes its own.
rm -f /etc/machine-id
echo 'uninitialized' >/etc/machine-id
rm -f /var/lib/systemd/random-seed

# GRUB as upstream (OS selection on Apple Silicon is the Mac's startup disk).
{
  echo "GRUB_DISABLE_SUBMENU=true"
  echo "GRUB_DISABLE_RECOVERY=true"
  echo "GRUB_DISABLE_OS_PROBER=true"
} >>/etc/default/grub
grub2-editenv /boot/grub2/grubenv set menu_auto_hide=1 boot_indeterminate=1

# Root locked, nobody else: the setup drop makes the first person.
passwd -d root
passwd -l root
people=$(awk -F: '$3 >= 1000 && $3 < 60000 { print $1 }' /etc/passwd)
[ -z "$people" ] || fail "the image has people in /etc/passwd: $people"
for p in initial-setup initial-setup-gui plasma-setup; do
  if rpm -q "$p" >/dev/null 2>&1; then fail "$p is installed"; fi
done

mkdir -p /var/log/journal

# Asahi first-boot services (upstream): swap, extras.
systemctl enable asahi-setup-swap-firstboot.service
systemctl enable asahi-extras-firstboot.service

# Asahi policy: every install gets its own root UUID (initrd step from the
# dracut module in root/, boot files rewritten by this unit). Root grows on
# first boot via x-systemd.growfs (components/safyre.xml).
systemctl enable safyre-root-uuid.service

# Safyre: greeter + first-start setup drop, graphical boot.
systemctl enable greetd.service
systemctl enable safyre-setup.socket
systemctl set-default graphical.target
plymouth-set-default-theme safyre

# No Flatpak remotes (Safyre ships no Flatpak; mask the remote-adder if
# anything pulled flatpak in).
if rpm -q flatpak >/dev/null 2>&1; then systemctl mask flatpak-add-fedora-repos.service; fi

# Repositories: no Cisco openh264 (as the ISO), and no Asahi Steam COPR
# (owner decision; the repo file stays, so `dnf config-manager setopt` can
# re-enable it. An override drop-in survives asahi-repos updates).
mkdir -p /etc/dnf/repos.override.d
cat >/etc/dnf/repos.override.d/80-safyre.repo <<'REPO_EOF'
# Safyre OS: Fedora, its updates, the Asahi COPRs and the Safyre COPR only.
[fedora-cisco-openh264]
enabled=0

[copr:copr.fedorainfracloud.org:group_asahi:steam]
enabled=0
REPO_EOF

releasever=$(rpm --eval '%{fedora}')
rpm --import "/usr/share/pki/rpm-gpg/RPM-GPG-KEY-fedora-$releasever-primary"
echo "Packages within this disk image"
rpm -qa --qf '%{size}\t%{name}-%{version}-%{release}.%{arch}\n' | sort -rn
rm -f /var/lib/rpm/__db*

sed -i 's:\(DEFAULTKERNEL=\)kernel-core:\1kernel-16k-core:' /etc/sysconfig/kernel

# m1n1 stage 2 + U-Boot + DTBs on the ESP (upstream).
update-m1n1 /boot/efi/m1n1/boot.bin
rm /boot/efi/.builder

# Inhibit the ldconfig cache generation unit, see rhbz2348669 (as the ISO).
touch -r /usr /etc/.updated /var/.updated

exit 0
