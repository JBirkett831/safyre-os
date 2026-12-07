#!/usr/bin/env bats
# safyre-files: the drop file manager, and the system file chooser under meniscus.

setup() {
  load ../helpers/package
}

@test "safyre-files is installed and answers --help" {
  run safyre-files --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--portal"* ]]
}

@test "the picker is a FileChooser portal backend for meniscus, started by D-Bus" {
  portal=/usr/share/xdg-desktop-portal/portals/safyre.portal
  grep -qx 'DBusName=org.freedesktop.impl.portal.desktop.safyre' "$portal"
  grep -qx 'Interfaces=org.freedesktop.impl.portal.FileChooser;' "$portal"
  grep -qx 'UseIn=meniscus' "$portal"
  service=/usr/share/dbus-1/services/org.freedesktop.impl.portal.desktop.safyre.service
  grep -qx 'Name=org.freedesktop.impl.portal.desktop.safyre' "$service"
  grep -qx 'Exec=/usr/bin/safyre-files --portal' "$service"
}

@test "no file owned by another package" {
  assert_only_owned_by safyre-files
}
