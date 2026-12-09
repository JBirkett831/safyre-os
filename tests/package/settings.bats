#!/usr/bin/env bats
# safyre-settings: the settings app and Safyre's password prompt.

setup() {
  load ../helpers/package
}

@test "the password prompt is installed and answers --help" {
  [ -x /usr/libexec/safyre-polkit-agent ]
  run /usr/libexec/safyre-polkit-agent --help
  [ "$status" -eq 0 ]
  rpm -qf /usr/libexec/safyre-polkit-agent | grep -q '^safyre-settings-'
}

@test "safyre-updates is installed and answers --help" {
  [ -x /usr/libexec/safyre-updates ]
  run /usr/libexec/safyre-updates --help
  [ "$status" -eq 0 ]
  rpm -qf /usr/libexec/safyre-updates | grep -q '^safyre-settings-'
}

@test "updates are looked for once a day by a user timer, enabled by preset" {
  d=/usr/lib/systemd/user
  [ -f "$d/safyre-updates@.service" ] && [ -f "$d/safyre-updates.timer" ]
  grep -qx 'ExecStart=/usr/libexec/safyre-updates %i' "$d/safyre-updates@.service"
  grep -qx 'OnCalendar=daily' "$d/safyre-updates.timer"
  grep -qx 'Unit=safyre-updates@daily.service' "$d/safyre-updates.timer"
  grep -qx 'enable safyre-updates.timer' /usr/lib/systemd/user-preset/80-safyre-updates.preset
  run systemd-analyze verify --man=no "$d/safyre-updates.timer" "$d/safyre-updates@daily.service"
  [ "$status" -eq 0 ]
}

@test "the Updates page has what it talks to" {
  for r in PackageKit libnotify NetworkManager curl; do
    rpm -q --requires safyre-settings | grep -qx "$r"
  done
  rpm -q --recommends safyre-settings | grep -qx flatpak
}
