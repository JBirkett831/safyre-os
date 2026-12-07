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

@test "browsers ask where to save (Firefox, Vivaldi), so the picker comes up" {
  ff=/etc/firefox/policies/policies.json
  python3 -c 'import json,sys; p=json.load(open(sys.argv[1]))["policies"]["Preferences"]; assert p["browser.download.useDownloadDir"]=={"Value":False,"Status":"default"}' "$ff"
  python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["PromptForDownloadLocation"] is True' \
    /etc/vivaldi/policies/recommended/safyre-files.json
}

@test "installing needs unsquashfs and pkexec" {
  rpm -q --requires safyre-files | grep -qx squashfs-tools
  rpm -q --requires safyre-files | grep -qx polkit
}

@test "no file owned by another package" {
  assert_only_owned_by safyre-files
}
