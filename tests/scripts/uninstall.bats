#!/usr/bin/env bats
# uninstall.sh: every system command is a stub, so nothing real is changed.

REMOVE='dnf remove -y safyre-desktop safyre-greeter safyre-session safyre-theme safyre-plymouth-theme safyre-branding regreet'

setup() {
  load ../helpers/stubs
  stubs_init
  SCRIPTS="$BATS_TEST_DIRNAME/../../scripts"
  UNINSTALL="$SCRIPTS/uninstall.sh"
  INSTALL="$SCRIPTS/install.sh"

  export SAFYRE_SUDO=
  export SAFYRE_STATE_DIR="$BATS_TEST_TMPDIR/state"
  export SAFYRE_LOG="$BATS_TEST_TMPDIR/install.log"
  export SAFYRE_OS_RELEASE="$BATS_TEST_TMPDIR/os-release"
  export SAFYRE_REPO_DIR="$BATS_TEST_TMPDIR/yum.repos.d"
  export SAFYRE_DATA_DIR="$BATS_TEST_TMPDIR/data"
  export SAFYRE_REGREET_STATE="$BATS_TEST_TMPDIR/regreet/state.toml"
  mkdir -p "${SAFYRE_REGREET_STATE%/*}"
  export SAFYRE_GREETER_STATE="$BATS_TEST_TMPDIR/safyre-greeter/state.toml"
  mkdir -p "${SAFYRE_GREETER_STATE%/*}"
  # never the real /etc file (on a Safyre machine it exists)
  export SAFYRE_PROTECTED_CONF="$BATS_TEST_TMPDIR/protected.conf"
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$SAFYRE_STATE_DIR" "$SAFYRE_REPO_DIR" "$SAFYRE_DATA_DIR" "$HOME/.config"
  echo marker >"$HOME/.config/marker"
  echo 45 >"$SAFYRE_DATA_DIR/supported-releases"
  printf '%s\n' im.riot.Riot md.obsidian.Obsidian >"$SAFYRE_DATA_DIR/flatpaks.list"
  printf 'ID=fedora-asahi-remix\nID_LIKE=fedora\nVERSION_ID=45\n' >"$SAFYRE_OS_RELEASE"

  echo plasmalogin.service >"$SAFYRE_STATE_DIR/previous-dm"
  echo bgrt >"$SAFYRE_STATE_DIR/previous-plymouth"

  stub_script id 'case "$1" in -u) echo 1000 ;; -un) echo safyre ;; esac'
  stub_script uname 'case "$1" in -m) echo aarch64 ;; -r) echo 7.2.12-402.asahi.fc45.aarch64+16k ;; esac'
  stub dnf 0
  stub flatpak 0
  stub systemctl 0
  # everything is installed except Safyre's identity (those tests say so)
  stub_script rpm 'case "$*" in "-q --quiet safyre-release-identity") exit 1 ;; esac; exit 0'
  stub chown 0
  stub readlink 0 /usr/lib/systemd/system/greetd.service
  stub plymouth-set-default-theme 0 safyre
}

@test "restores plasmalogin and theme" {
  run "$UNINSTALL"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called 'systemctl disable greetd.service'
  assert_called 'systemctl enable plasmalogin.service'
  assert_call_order 'systemctl disable greetd.service' 'systemctl enable plasmalogin.service'
  assert_called 'plymouth-set-default-theme -R bgrt'
  assert_called "$REMOVE"
  assert_called 'dnf copr remove -y safyre/safyre'
}

@test "restores login screen and splash before removing packages" {
  run "$UNINSTALL"
  assert_call_order 'systemctl enable plasmalogin.service' "$REMOVE"
  assert_call_order 'plymouth-set-default-theme -R bgrt' "$REMOVE"
}

@test "removes the state folder last" {
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  [ ! -e "$SAFYRE_STATE_DIR" ]
}

@test "removes the login screen memory install.sh created" {
  echo 'last_user = "safyre"' >"$SAFYRE_REGREET_STATE"
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  [ ! -e "$SAFYRE_REGREET_STATE" ]
}

@test "removes the meniscus login screen's memory" {
  echo 'user = "safyre"' >"$SAFYRE_GREETER_STATE"
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  [ ! -e "$SAFYRE_GREETER_STATE" ]
}

# Review Focus 2
@test "previous none" {
  echo none >"$SAFYRE_STATE_DIR/previous-dm"
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  assert_called 'systemctl disable greetd.service'
  refute_called 'systemctl enable'
  [[ "$output" == *"sudo dnf install plasma-login-manager && sudo systemctl enable plasmalogin"* ]]
}

@test "missing previous-dm is treated like none" {
  rm "$SAFYRE_STATE_DIR/previous-dm"
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  refute_called 'systemctl enable'
  [[ "$output" == *"No previous login screen was recorded."* ]]
}

@test "missing previous-plymouth resets default" {
  rm "$SAFYRE_STATE_DIR/previous-plymouth"
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  assert_called 'plymouth-set-default-theme -R -r'
}

@test "never touches home" {
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.config/marker")" = marker ]
  ! grep -qF "$HOME" "$STUB_LOG"
}

@test "keeps apps" {
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  refute_called 'dnf remove -y code'
  refute_called 'flatpak uninstall'
  ! grep -E '^dnf remove' "$STUB_LOG" | grep -wE 'code|vivaldi-stable|kitty|blender|niri|greetd'
  for app in code vivaldi-stable im.riot.Riot md.obsidian.Obsidian kitty blender niri greetd; do
    [[ "$output" == *"$app"* ]] || { echo "not listed: $app"; false; }
  done
}

@test "marks kept apps as user-installed so dnf does not auto-remove them" {
  run "$UNINSTALL"
  assert_called 'dnf mark user -y kitty blender niri greetd'
  assert_call_order 'dnf mark user -y' "$REMOVE"
}

@test "refuses root" {
  stub_script id 'case "$1" in -u) echo 0 ;; -un) echo root ;; esac'
  run "$UNINSTALL"
  [ "$status" -eq 2 ]
  [[ "$output" == *"Run uninstall.sh as your normal user."* ]]
  refute_called 'dnf'
  refute_called 'systemctl'
}

@test "failure is logged with the step name" {
  stub_script dnf 'if [ "$1" = remove ]; then exit 1; fi'
  run "$UNINSTALL"
  [ "$status" -ne 0 ]
  grep -q 'FAILED at step remove_packages' "$SAFYRE_LOG"
  [ -e "$SAFYRE_STATE_DIR/previous-dm" ]
}

@test "install then uninstall then install works" {
  rm -r "$SAFYRE_STATE_DIR"
  # A tiny fake system: systemctl and readlink share the display-manager link,
  # plymouth-set-default-theme remembers the selected theme.
  sys="$BATS_TEST_TMPDIR/sys"
  mkdir -p "$sys"
  echo /usr/lib/systemd/system/plasmalogin.service >"$sys/dm"
  echo bgrt >"$sys/theme"
  export FAKE_SYS="$sys"
  # neither Asahi identity installed: install.sh's Plasma removal skips itself
  stub_script rpm 'case "$*" in "-q "*) exit 1 ;; esac'
  export XDG_CURRENT_DESKTOP=meniscus
  stub_script readlink 'cat "$FAKE_SYS/dm" 2>/dev/null || exit 1'
  stub_script systemctl '
    case "$1" in
      enable) echo "/usr/lib/systemd/system/$2" >"$FAKE_SYS/dm" ;;
      disable) [ "$(cat "$FAKE_SYS/dm")" = "/usr/lib/systemd/system/$2" ] && rm -f "$FAKE_SYS/dm" ;;
    esac
    exit 0'
  stub_script plymouth-set-default-theme '
    if [ "$1" = -R ] && [ "$2" = -r ]; then echo bgrt >"$FAKE_SYS/theme"
    elif [ "$1" = -R ]; then echo "$2" >"$FAKE_SYS/theme"
    else cat "$FAKE_SYS/theme"; fi'

  run "$INSTALL"
  [ "$status" -eq 0 ]
  [ "$(cat "$sys/dm")" = /usr/lib/systemd/system/greetd.service ]
  [ "$(cat "$sys/theme")" = safyre ]

  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  [ "$(cat "$sys/dm")" = /usr/lib/systemd/system/plasmalogin.service ]
  [ "$(cat "$sys/theme")" = bgrt ]
  [ ! -e "$SAFYRE_STATE_DIR" ]

  run "$INSTALL"
  [ "$status" -eq 0 ]
  [ "$(cat "$SAFYRE_STATE_DIR/previous-dm")" = plasmalogin.service ]
  [ "$(cat "$SAFYRE_STATE_DIR/previous-plymouth")" = bgrt ]
  [ "$(cat "$sys/dm")" = /usr/lib/systemd/system/greetd.service ]
}

# Review Focus 4
@test "after a removal, Plasma comes back before its login screen is switched on" {
  printf '%s\n' konsole plasma-desktop fedora-asahi-remix-release-identity-kde-desktop >"$SAFYRE_STATE_DIR/removed-packages"
  identity_rpm fedora-asahi-remix-release-identity-basic
  run "$UNINSTALL"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_call_order 'dnf swap -y fedora-asahi-remix-release-identity-basic fedora-asahi-remix-release-identity-kde-desktop-45-0.17' 'dnf group install -y --skip-unavailable kde-desktop kde-pim'
  assert_call_order 'dnf group install -y' 'dnf install -y --skip-unavailable konsole plasma-desktop'
  assert_call_order 'dnf install -y --skip-unavailable' 'systemctl enable plasmalogin.service'
  assert_call_order 'rpm -q --quiet plasma-desktop plasma-login-manager' 'systemctl enable plasmalogin.service'
  [[ "$output" == *"Plasma is back"* ]]
  [ ! -e "$SAFYRE_STATE_DIR/removed-packages" ]
}

@test "without a removal, nothing about Plasma is touched" {
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
  refute_called 'dnf group install'
  refute_called 'dnf install'
}

@test "a Plasma that cannot be reinstalled stops the uninstall before the login screen changes" {
  printf '%s\n' konsole >"$SAFYRE_STATE_DIR/removed-packages"
  stub_script rpm 'case "$*" in "-q --quiet safyre-release-identity") exit 1 ;; *--qf*) printf 45-0.17 ;; "-q --quiet plasma-desktop"*) exit 1 ;; esac; exit 0'
  run "$UNINSTALL"
  [ "$status" -ne 0 ]
  grep -q 'FAILED at step restore_plasma' "$SAFYRE_LOG"
  refute_called 'systemctl enable'
  refute_called "$REMOVE"
}

@test "Safyre's dnf protection is lifted before Safyre is removed" {
  export SAFYRE_PROTECTED_CONF="$BATS_TEST_TMPDIR/safyre.conf"
  echo safyre-desktop >"$SAFYRE_PROTECTED_CONF"
  stub_script dnf 'if [ "$1" = remove ]; then [ -e "$SAFYRE_PROTECTED_CONF" ] && echo "protected-still-there" >>"$STUB_LOG"; fi; exit 0'
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  [ ! -e "$SAFYRE_PROTECTED_CONF" ]
  assert_called "$REMOVE"
  ! grep -q protected-still-there "$STUB_LOG"
}

# ---- Safyre OS identity ----

BASIC=fedora-asahi-remix-release-identity-basic
KDE=fedora-asahi-remix-release-identity-kde-desktop
SAFYRE=safyre-release-identity

# identity_rpm "<installed names>": rpm answers from these names and sees dnf
# swaps; Plasma's packages count as installed.
identity_rpm() {
  INSTALLED=$1
  export INSTALLED
  stub_script rpm '
. "$STUB_HELPERS"; INSTALLED=$(stub_installed "$INSTALLED")
case "$*" in
  *--qf*release-common) printf "45-0.17" ;;
  "-q --quiet plasma-desktop plasma-login-manager") exit 0 ;;
  "-q --quiet"*) shift 2; for p in "$@"; do [[ " $INSTALLED " == *" $p "* ]] || exit 1; done ;;
esac
exit 0'
  stub_script dnf '. "$STUB_HELPERS"; stub_record_swap "$@"'
}

@test "Safyre's identity goes back to Asahi's -basic, named by version, first" {
  identity_rpm "$SAFYRE"
  run "$UNINSTALL"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called "dnf swap -y $SAFYRE $BASIC-45-0.17"
  assert_call_order "dnf swap -y $SAFYRE" 'systemctl disable greetd.service'
  assert_call_order "dnf swap -y $SAFYRE" "$REMOVE"
  [[ "$(. "$STUB_HELPERS"; stub_installed "$INSTALLED")" == " $BASIC " ]]
}

@test "with Plasma to restore, Safyre's identity ends as the KDE one" {
  identity_rpm "$SAFYRE"
  printf '%s\n' konsole "$KDE" >"$SAFYRE_STATE_DIR/removed-packages"
  run "$UNINSTALL"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_call_order "dnf swap -y $SAFYRE $BASIC-45-0.17" "dnf swap -y $BASIC $KDE-45-0.17"
  assert_call_order "dnf swap -y $BASIC $KDE-45-0.17" 'dnf group install -y'
  [[ "$(. "$STUB_HELPERS"; stub_installed "$INSTALLED")" == " $KDE " ]]
}

@test "a swap back that changes nothing stops the uninstall loudly" {
  identity_rpm "$SAFYRE"
  stub dnf 0
  run "$UNINSTALL"
  [ "$status" -ne 0 ]
  [[ "$output" == *"did not replace $SAFYRE"* ]]
  grep -q 'FAILED at step restore_identity' "$SAFYRE_LOG"
  refute_called 'systemctl'
  refute_called "$REMOVE"
}

@test "a PC uninstall never touches the identity" {
  stub_script uname 'case "$1" in -m) echo x86_64 ;; -r) echo 6.17.1-300.fc45.x86_64 ;; esac'
  identity_rpm "$BASIC"
  run "$UNINSTALL"
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
  [[ "$output" != *identity* ]]
}

@test "platform detection saying other, but our identity installed: still restored" {
  stub_script uname 'case "$1" in -m) echo x86_64 ;; -r) echo 6.17.1-300.fc45.x86_64 ;; esac'
  identity_rpm "$SAFYRE"
  run "$UNINSTALL"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called "dnf swap -y $SAFYRE $BASIC-45-0.17"
}
