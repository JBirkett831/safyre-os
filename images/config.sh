#!/bin/bash
# kiwi runs this inside the finished image root, before the ISO is made.
# Started from Fedora's config.sh (fedora-kiwi-descriptions f45), live parts only.
set -euxo pipefail

fail() { echo "config.sh: $*" >&2; exit 1; }

# Machine-specific state: each boot / install makes its own.
rm -f /etc/machine-id
echo 'uninitialized' >/etc/machine-id
rm -f /var/lib/systemd/random-seed

# GRUB defaults for installed systems (as Fedora's live images set them).
{
  echo "GRUB_DEFAULT=saved"
  echo "GRUB_DISABLE_SUBMENU=true"
  echo "GRUB_DISABLE_RECOVERY=true"
} >>/etc/default/grub

# Root locked, nobody else: livesys makes the live account at boot, setup
# makes the first person on an installed system.
passwd -d root
passwd -l root
people=$(awk -F: '$3 >= 1000 && $3 < 60000 { print $1 }' /etc/passwd)
[ -z "$people" ] || fail "the image has people in /etc/passwd: $people"

# Setup is meniscus' job: Fedora's first-boot tools must not be here.
for p in initial-setup initial-setup-gui plasma-setup; do
  if rpm -q "$p" >/dev/null 2>&1; then fail "$p is installed"; fi
done

# Live session: livesys sources /usr/libexec/livesys/sessions.d/livesys-safyre
# (from root/), which logs liveuser straight into the Safyre session.
echo 'livesys_session="safyre"' >/etc/sysconfig/livesys
systemctl enable livesys.service livesys-late.service
systemctl enable greetd.service
systemctl set-default graphical.target

# No Flatpak remotes: anaconda-core needs flatpak, but nothing may add
# Fedora's remote (safyre-install-post removes flatpak after an install).
systemctl mask flatpak-add-fedora-repos.service

# Repositories: Fedora, its updates and the Safyre COPR, nothing else.
# Fedora's repo files live in /usr/share/dnf5/repos.d (package-owned); dnf5
# overrides switch the extra one off.
mkdir -p /etc/dnf/repos.override.d
cat >/etc/dnf/repos.override.d/80-safyre.repo <<'REPO_EOF'
# Safyre OS: only Fedora, its updates and the Safyre COPR are enabled.
[fedora-cisco-openh264]
enabled=0
REPO_EOF

plymouth-set-default-theme safyre

# Inhibit the ldconfig cache generation unit, see rhbz2348669
touch -r /usr /etc/.updated /var/.updated

exit 0
