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
