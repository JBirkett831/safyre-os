#!/bin/bash
# kiwi runs this inside the finished image root, before the ISO is made.
# Started from Fedora's config.sh (fedora-kiwi-descriptions f45), live parts only.
set -euxo pipefail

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

# No root password; livesys gives the live session its own account.
passwd -d root
passwd -l root

# Live session: livesys sources /usr/libexec/livesys/sessions.d/livesys-safyre
# (from root/), which logs liveuser straight into the Safyre session.
echo 'livesys_session="safyre"' >/etc/sysconfig/livesys
systemctl enable livesys.service livesys-late.service
systemctl enable greetd.service
systemctl set-default graphical.target

plymouth-set-default-theme safyre || :

# SPIKE-ONLY (Step 2 removes): a root shell on the serial console so the
# spike can be driven from the host. Drop-in: root/etc/systemd/system/
# serial-getty@.service.d/spike-autologin.conf.
case $(uname -m) in
  aarch64) systemctl enable serial-getty@ttyAMA0.service ;;
  x86_64) systemctl enable serial-getty@ttyS0.service ;;
esac

# Inhibit the ldconfig cache generation unit, see rhbz2348669
touch -r /usr /etc/.updated /var/.updated

exit 0
