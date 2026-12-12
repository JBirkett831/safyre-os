#!/usr/bin/env bats
# safyre-install, the Install drop's subpackage (see `make test-install-package`).

@test "the polkit action exists, asks for a password and names the helper" {
  run pkaction --action-id org.safyre.install --verbose
  [ "$status" -eq 0 ]
  grep -Eq 'implicit active: +auth_admin' <<<"$output"
  grep -Eq 'implicit any: +no$' <<<"$output"
  [[ "$output" == *"org.freedesktop.policykit.exec.path -> /usr/libexec/safyre-install-helper"* ]]
}

@test "the drop, the helper, the desktop file and the reboot shim are installed" {
  [ -x /usr/bin/safyre-install ]
  [ -x /usr/libexec/safyre-install-helper ]
  [ -f /usr/share/applications/safyre-install.desktop ]
  [ -x /usr/libexec/safyre-install/bin/systemctl ]
  rpm -qf /usr/bin/safyre-install | grep -q '^safyre-install-'
  rpm -qf /usr/libexec/safyre-install/bin/systemctl | grep -q '^safyre-install-'
}

@test "the shim refuses reboot and is not a real systemctl" {
  run /usr/libexec/safyre-install/bin/systemctl reboot
  [ "$status" -eq 0 ]
  [[ "$output" == *reboot* ]]
}

@test "it needs Anaconda, rsync, polkit and the settings it is built with" {
  req=$(rpm -q --requires safyre-install)
  for r in polkit anaconda-core anaconda-tui rsync xdg-utils systemd; do
    grep -qx "$r" <<<"$req"
  done
  grep -Eq '^safyre-settings(\(.*\))? = ' <<<"$req"
}

@test "safyre-settings itself does not carry the installer" {
  ! rpm -ql safyre-settings | grep -q safyre-install
}

@test "the live overlay files are not in any package" {
  ! rpm -qa 'safyre-*' | xargs rpm -ql | grep -q 'safyre-live-install.rules'
}
