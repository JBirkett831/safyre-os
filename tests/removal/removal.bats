#!/usr/bin/env bats
# The real Plasma removal, restore and Safyre removal (see `make test-removal`).
# Runs as root in a throwaway Fedora Asahi Remix KDE container. The tests share
# the container and run in file order: the first one does the removal.

bats_require_minimum_version 1.5.0

setup() {
  export SAFYRE_SUDO=
  export SAFYRE_STATE_DIR=/var/lib/safyre-removal-test
  export SAFYRE_LOG=/tmp/safyre-removal-test.log
  export SAFYRE_DATA_DIR=/work/scripts
  export XDG_CURRENT_DESKTOP=
  # shellcheck source=/dev/null
  source /work/scripts/lib/safyre.sh
  # The replacements are checked by tests/scripts/plasma.bats; this container
  # has no owner session to prove them.
  safyre_missing_replacements() { :; }
}

removed() { grep -qx "$1" "$SAFYRE_REMOVED_LIST"; }

os_name() { (. /usr/lib/os-release && printf '%s\n' "$NAME"); }

@test "the shown list is the Plasma desktop and nothing Safyre needs" {
  run bash -c 'echo y | { source /work/scripts/lib/safyre.sh; safyre_missing_replacements() { :; }; safyre_remove_plasma asahi; }'
  echo "$output"
  [ "$status" -eq 0 ]
  [ -s "$SAFYRE_REMOVED_LIST" ]
  echo "removed packages: $(wc -l <"$SAFYRE_REMOVED_LIST")" >&3
  for name in plasma-desktop plasma-login-manager plasma-discover spectacle dolphin \
    konsole kdeconnectd akonadi-server kf6-baloo-file powerdevil polkit-kde \
    xwaylandvideobridge; do
    removed "$name" || { echo "not in the removed list: $name"; false; }
  done
  for name in safyre-desktop meniscus regreet greetd gnome-keyring PackageKit \
    tuned-ppd qt6-qtwayland NetworkManager geoclue2 systemd sudo dnf5; do
    ! removed "$name" || { echo "wrongly in the removed list: $name"; false; }
  done
}

@test "Plasma is gone and Safyre is intact" {
  run ! rpm -q plasma-desktop
  run ! rpm -q plasma-login-manager
  run ! rpm -q polkit-kde
  rpm -q safyre-desktop meniscus regreet greetd
  autostarts=$(ls /etc/xdg/autostart)
  run ! grep -E 'kdeconnect|kalendarac|kunifiedpush|xwaylandvideobridge|problems' <<<"$autostarts"
  [ ! -e /usr/share/wayland-sessions/plasma.desktop ]
}

@test "the KDE identity went straight to Safyre's: the system is Safyre OS" {
  # tests/in-container.sh offers safyre-release-identity from a local repo.
  rpm -q safyre-release-identity
  run rpm -q fedora-asahi-remix-release-identity-kde-desktop
  [ "$status" -ne 0 ]
  run rpm -q fedora-asahi-remix-release-identity-basic
  [ "$status" -ne 0 ]
  [ "$(os_name)" = "Safyre OS" ]
}

@test "dnf still works: release 45, upgrade resolves, Safyre protected" {
  [ "$(rpm -E %fedora)" = 45 ]
  grep -qx 'VERSION_ID=45' /usr/lib/os-release
  run dnf --assumeno upgrade
  [ "$status" -le 1 ]
  [[ "$output" != *"Failed to resolve"* ]]
  run dnf --assumeno remove meniscus
  [[ "$output" == *protected* ]]
  # A later autoremove must not sweep what was kept (group reason is dropped
  # by `group remove --no-packages`) or anything Safyre needs.
  run dnf --assumeno autoremove
  echo "$output"
  [ "$status" -le 1 ]
  while read -r name; do
    case "$name" in '' | '#'*) continue ;; esac
    ! rpm -q --quiet "$name" || ! grep -Eq "(^|[[:space:]])$name([[:space:]]|-[0-9])" <<<"$output" ||
      { echo "autoremove would sweep kept app: $name"; false; }
  done </work/scripts/plasma-keep.list
  for name in safyre-desktop meniscus regreet greetd gnome-keyring; do
    ! grep -Eq "(^|[[:space:]])$name([[:space:]]|-[0-9])" <<<"$output" ||
      { echo "autoremove would sweep: $name"; false; }
  done
}

@test "uninstall's identity step puts Asahi's -basic back" {
  safyre_restore_identity asahi
  rpm -q fedora-asahi-remix-release-identity-basic
  run rpm -q safyre-release-identity
  [ "$status" -ne 0 ]
  [ "$(os_name)" != "Safyre OS" ]
}

@test "the owner's Mac (-basic, Plasma gone): install.sh's step swaps to Safyre OS" {
  safyre_adopt_identity asahi
  rpm -q safyre-release-identity
  run rpm -q fedora-asahi-remix-release-identity-basic
  [ "$status" -ne 0 ]
  [ "$(os_name)" = "Safyre OS" ]
}

@test "uninstall brings Plasma and the KDE identity back" {
  # in uninstall.sh's order: identity first, then Plasma
  safyre_restore_identity asahi
  safyre_restore_plasma
  run rpm -q safyre-release-identity fedora-asahi-remix-release-identity-basic
  [ "$status" -eq 2 ]
  [ "$(os_name)" != "Safyre OS" ]
  rpm -q plasma-desktop plasma-login-manager fedora-asahi-remix-release-identity-kde-desktop
  run dnf --assumeno upgrade
  [ "$status" -le 1 ]
  [[ "$output" != *"Failed to resolve"* ]]
}

@test "uninstall can then remove Safyre" {
  # The container has no Safyre COPR, so that one call is skipped; everything
  # else is the lib as it ships.
  dnf() { if [ "$1" = copr ]; then return 0; fi; command dnf "$@"; }
  safyre_remove_packages
  ! rpm -q safyre-desktop
}
