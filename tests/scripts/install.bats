#!/usr/bin/env bats
# install.sh: every system command is a stub, so nothing real is changed.

ASAHI_OS_RELEASE='NAME="Fedora Linux Asahi Remix"
ID=fedora-asahi-remix
ID_LIKE=fedora
VERSION_ID=45
PRETTY_NAME="Fedora Linux Asahi Remix 45"'

FEDORA_OS_RELEASE='NAME="Fedora Linux"
ID=fedora
VERSION_ID=45
PRETTY_NAME="Fedora Linux 45 (Workstation Edition)"'

setup() {
  load ../helpers/stubs
  stubs_init
  INSTALL="$BATS_TEST_DIRNAME/../../scripts/install.sh"

  export SAFYRE_SUDO=
  export SAFYRE_STATE_DIR="$BATS_TEST_TMPDIR/state"
  export SAFYRE_LOG="$BATS_TEST_TMPDIR/install.log"
  export SAFYRE_OS_RELEASE="$BATS_TEST_TMPDIR/os-release"
  export SAFYRE_REPO_DIR="$BATS_TEST_TMPDIR/yum.repos.d"
  export SAFYRE_DATA_DIR="$BATS_TEST_TMPDIR/data"
  export SAFYRE_REGREET_STATE="$BATS_TEST_TMPDIR/regreet/state.toml"
  mkdir -p "$SAFYRE_REPO_DIR" "$SAFYRE_DATA_DIR" "${SAFYRE_REGREET_STATE%/*}"
  echo 45 >"$SAFYRE_DATA_DIR/supported-releases"
  printf '%s\n' im.riot.Riot md.obsidian.Obsidian >"$SAFYRE_DATA_DIR/flatpaks.list"
  printf '%s\n' "$ASAHI_OS_RELEASE" >"$SAFYRE_OS_RELEASE"

  set_user 1000 safyre
  set_machine aarch64 7.2.12-402.asahi.fc45.aarch64+16k
  stub readlink 0 /usr/lib/systemd/system/plasmalogin.service
  stub plymouth-set-default-theme 0 bgrt
  stub dnf 0
  stub flatpak 0
  stub systemctl 0
  # rpm reports neither Asahi identity installed, so the Plasma removal skips itself
  stub_script rpm 'case "$*" in "-q "*) exit 1 ;; esac'
  export XDG_CURRENT_DESKTOP=meniscus
  stub chown 0
}

set_user() { # <uid> <name>
  stub_script id "case \"\$1\" in -u) echo $1 ;; -un) echo $2 ;; esac"
}

set_machine() { # <uname -m> <uname -r>
  stub_script uname "case \"\$1\" in -m) echo $1 ;; -r) echo $2 ;; *) echo Linux ;; esac"
}

@test "happy path on asahi" {
  run "$INSTALL"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called 'dnf copr enable -y safyre/safyre'
  assert_called 'flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo'
  assert_called 'dnf install -y safyre-desktop code'
  assert_called 'flatpak install -y --noninteractive flathub im.riot.Riot'
  assert_called 'flatpak install -y --noninteractive flathub md.obsidian.Obsidian'
  assert_called 'systemctl disable plasmalogin.service'
  assert_called 'systemctl enable greetd.service'
  assert_called 'plymouth-set-default-theme -R safyre'
  [ "$(cat "$SAFYRE_STATE_DIR/previous-dm")" = plasmalogin.service ]
  [ "$(cat "$SAFYRE_STATE_DIR/previous-plymouth")" = bgrt ]
  [[ "$output" == *"Reboot to start Safyre"* ]]
}

@test "install step installs kitty, blender and firefox explicitly" {
  run "$INSTALL"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called 'dnf install -y safyre-desktop code vivaldi-stable kitty blender firefox'
  # safyre-desktop no longer requires them: kept by `dnf autoremove` only if
  # marked as the user's (they may have come in earlier as its dependencies).
  assert_called 'dnf mark user -y kitty blender firefox'
  assert_call_order 'dnf install -y safyre-desktop' 'dnf mark user -y kitty blender firefox'
}

@test "writes the VS Code and Vivaldi repos and imports their keys" {
  run "$INSTALL"
  [ "$status" -eq 0 ]
  grep -qx 'baseurl=https://packages.microsoft.com/yumrepos/vscode' "$SAFYRE_REPO_DIR/vscode.repo"
  grep -qx 'baseurl=https://repo.vivaldi.com/archive/rpm/$basearch' "$SAFYRE_REPO_DIR/vivaldi.repo"
  assert_called 'rpm --import https://packages.microsoft.com/keys/microsoft.asc'
  assert_called 'rpm --import https://repo.vivaldi.com/archive/linux_signing_key.pub'
  assert_called 'dnf install -y safyre-desktop code vivaldi-stable'
}

@test "steps run in order: packages before login screen before boot splash" {
  run "$INSTALL"
  assert_call_order 'dnf copr enable' 'dnf install'
  assert_call_order 'dnf install' 'flatpak install'
  assert_call_order 'flatpak install' 'systemctl enable greetd.service'
  assert_call_order 'systemctl disable plasmalogin.service' 'systemctl enable greetd.service'
  assert_call_order 'systemctl enable greetd.service' 'plymouth-set-default-theme -R safyre'
}

@test "log records each step" {
  run "$INSTALL"
  for s in enable_repos install_packages install_flatpaks switch_dm set_plymouth; do
    grep -q "step: $s" "$SAFYRE_LOG"
  done
  ! grep -q FAILED "$SAFYRE_LOG"
}

# Review Focus 1
@test "second run keeps original previous-dm and previous-plymouth" {
  run "$INSTALL"
  [ "$status" -eq 0 ]
  stub readlink 0 /usr/lib/systemd/system/greetd.service
  stub plymouth-set-default-theme 0 safyre
  : >"$STUB_LOG"
  run "$INSTALL"
  [ "$status" -eq 0 ]
  [ "$(cat "$SAFYRE_STATE_DIR/previous-dm")" = plasmalogin.service ]
  [ "$(cat "$SAFYRE_STATE_DIR/previous-plymouth")" = bgrt ]
  refute_called 'systemctl disable'
  assert_called 'systemctl enable greetd.service'
}

# Review Focus 2
@test "no display manager recorded as none" {
  stub readlink 1
  run "$INSTALL"
  [ "$status" -eq 0 ]
  [ "$(cat "$SAFYRE_STATE_DIR/previous-dm")" = none ]
  refute_called 'systemctl disable'
  assert_called 'systemctl enable greetd.service'
}

# Review Focus 3
@test "dnf failure stops before dm and plymouth" {
  stub_script dnf 'if [ "$1" = install ]; then exit 1; fi'
  run "$INSTALL"
  [ "$status" -ne 0 ]
  refute_called 'systemctl enable greetd.service'
  refute_called 'plymouth-set-default-theme'
  refute_called 'flatpak install'
  grep -q 'FAILED at step install_packages' "$SAFYRE_LOG"
  [[ "$output" == *"$SAFYRE_LOG"* ]]
  [ ! -e "$SAFYRE_STATE_DIR/previous-dm" ]
}

# Review Focus 4
@test "refuses root" {
  set_user 0 root
  run "$INSTALL"
  [ "$status" -eq 2 ]
  [[ "$output" == *"Run install.sh as your normal user. It will ask for your password when it needs to."* ]]
  refute_called 'dnf'
  refute_called 'systemctl'
  [ ! -e "$SAFYRE_LOG" ]
  [ ! -e "$SAFYRE_STATE_DIR" ]
}

# Review Focus 5
@test "refuses unsupported: not Fedora" {
  printf 'ID=debian\nID_LIKE=debian\nVERSION_ID=45\n' >"$SAFYRE_OS_RELEASE"
  run "$INSTALL"
  [ "$status" -eq 3 ]
  refute_called 'dnf'
  [ ! -e "$SAFYRE_LOG" ]
}

@test "refuses unsupported: release not listed" {
  sed -i 's/^VERSION_ID=.*/VERSION_ID=99/' "$SAFYRE_OS_RELEASE"
  run "$INSTALL"
  [ "$status" -eq 3 ]
  refute_called 'dnf'
}

@test "refuses unsupported: other architecture" {
  set_machine riscv64 6.12.0
  run "$INSTALL"
  [ "$status" -eq 3 ]
  [[ "$output" == *"Safyre supports Fedora Asahi Remix on Apple Silicon and Fedora on x86_64 PCs."* ]]
  refute_called 'dnf'
}

@test "refuses aarch64 that is not Asahi" {
  set_machine aarch64 6.12.0-200.fc45.aarch64
  run "$INSTALL"
  [ "$status" -eq 3 ]
  refute_called 'dnf'
}

@test "accepts quoted os-release values" {
  printf 'ID="fedora-asahi-remix"\nID_LIKE="rhel fedora"\nVERSION_ID="45"\n' >"$SAFYRE_OS_RELEASE"
  run "$INSTALL"
  [ "$status" -eq 0 ]
}

@test "x86_64 path" {
  printf '%s\n' "$FEDORA_OS_RELEASE" >"$SAFYRE_OS_RELEASE"
  set_machine x86_64 6.17.1-300.fc45.x86_64
  stub readlink 0 /usr/lib/systemd/system/sddm.service
  run "$INSTALL"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called 'dnf copr enable -y safyre/safyre'
  assert_called 'dnf install -y safyre-desktop code'
  assert_called 'flatpak install -y --noninteractive flathub im.riot.Riot'
  assert_called 'systemctl disable sddm.service'
  assert_called 'systemctl enable greetd.service'
  assert_called 'plymouth-set-default-theme -R safyre'
  [ "$(cat "$SAFYRE_STATE_DIR/previous-dm")" = sddm.service ]
}

@test "uses sudo for system changes when not in test mode" {
  stub_script sudo '[ "$1" = -v ] || "$@"'
  export SAFYRE_SUDO=sudo
  run "$INSTALL"
  assert_called 'sudo dnf copr enable -y safyre/safyre'
  assert_called 'sudo systemctl enable greetd.service'
  assert_called 'sudo plymouth-set-default-theme -R safyre'
}

@test "preselects Safyre for the installing user on the login screen" {
  run "$INSTALL"
  [ "$status" -eq 0 ]
  run python3 -c 'import tomllib,sys;d=tomllib.load(open(sys.argv[1],"rb"));print(d["last_user"], d["user_to_last_sess"]["safyre"])' "$SAFYRE_REGREET_STATE"
  [ "$output" = "safyre Safyre" ]
  assert_called "chown greetd:greetd $SAFYRE_REGREET_STATE"
  assert_call_order 'dnf install' "chown greetd:greetd $SAFYRE_REGREET_STATE"
  assert_call_order "chown greetd:greetd $SAFYRE_REGREET_STATE" 'systemctl enable greetd.service'
}

@test "never overwrites the login screen's remembered choices" {
  printf 'last_user = "safyre"\n\n[user_to_last_sess]\nsafyre = "Plasma"\n' >"$SAFYRE_REGREET_STATE"
  run "$INSTALL"
  [ "$status" -eq 0 ]
  grep -q 'safyre = "Plasma"' "$SAFYRE_REGREET_STATE"
  refute_called 'chown'
}

mac_with_plasma() {
  printf '%s\n' plasma-desktop >"$SAFYRE_DATA_DIR/plasma-remove.list"
  printf '%s\n' okular >"$SAFYRE_DATA_DIR/plasma-keep.list"
  stub_script rpm '
case "$*" in
  *--qf*release-common) printf "45-0.17" ;;
  "-q --requires safyre-session") echo meniscus ;;
  "-q --quiet"*) exit 0 ;;
  "-qf --quiet"*) exit 0 ;;
esac'
  stub_script safyre-settings 'exit 0'
  stub safyre-greeter 0
  stub meniscus 0 "$(printf 'Print\tshot')"
  stub_script dnf '
for a in "$@"; do
  case "$a" in --store=*) mkdir -p "${a#--store=}"
    echo "{\"rpms\":[{\"nevra\":\"plasma-desktop-6-1.fc45.aarch64\",\"action\":\"Remove\"}]}" >"${a#--store=}/transaction.json" ;; esac
done'
}

@test "install on the Mac ends with the removal step" {
  mac_with_plasma
  run "$INSTALL" <<<"n"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_call_order 'plymouth-set-default-theme -R safyre' 'dnf -y -q --setopt=protected_packages= do'
  refute_called 'dnf swap'
  [[ "$output" == *"Plasma is still installed"* ]]
}

@test "inside Plasma the install finishes, prints the summary and says how to remove Plasma" {
  mac_with_plasma
  XDG_CURRENT_DESKTOP=KDE run "$INSTALL" <<<"y"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Log in to Safyre first"* ]]
  [[ "$output" == *"Reboot to start Safyre"* ]]
  [[ "$output" == *"Reboot, log in to Safyre and run install.sh again to remove it"* ]]
  refute_called 'dnf -y -q'
  refute_called 'dnf swap'
  refute_called 'dnf remove'
}

@test "a refusal in the removal step is not reported as a failed step" {
  mac_with_plasma
  stub safyre-greeter 1
  run "$INSTALL" <<<"y"
  [ "$status" -eq 4 ]
  [[ "$output" == *"Plasma stays installed until these are in place"* ]]
  [[ "$output" != *"Stopped: the step"* ]]
  ! grep -q FAILED "$SAFYRE_LOG"
}

# ---- Safyre OS identity ----

BASIC=fedora-asahi-remix-release-identity-basic
SAFYRE=safyre-release-identity

# mac_identity "<installed names>" "<available Safyre identity versions>"
# rpm answers from the installed names (and sees dnf swaps); dnf lists the
# available versions of Safyre's identity.
mac_identity() {
  printf '%s\n' plasma-desktop konsole >"$SAFYRE_DATA_DIR/plasma-remove.list"
  : >"$SAFYRE_DATA_DIR/plasma-keep.list"
  INSTALLED=$1 AVAILABLE=$2
  export INSTALLED AVAILABLE
  stub_script rpm '
. "$STUB_HELPERS"; INSTALLED=$(stub_installed "$INSTALLED")
case "$*" in
  *--qf*release-common) printf "45-0.17" ;;
  "-q --quiet"*) shift 2; for p in "$@"; do [[ " $INSTALLED " == *" $p "* ]] || exit 1; done ;;
  "-q "*) exit 1 ;;
esac'
  stub_script dnf '
. "$STUB_HELPERS"; stub_record_swap "$@"
case "$*" in *"list --available"*safyre-release-identity*)
  [ -n "$AVAILABLE" ] || exit 1
  echo "Available packages"
  for v in $AVAILABLE; do echo "safyre-release-identity.noarch $v safyre"; done ;;
esac'
}

@test "the owner's Mac (-basic, Plasma gone) is swapped to Safyre's identity" {
  mac_identity "$BASIC" "45-0.17.s1"
  run "$INSTALL"
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called "dnf swap -y $BASIC $SAFYRE-45-0.17.s1"
  assert_call_order 'plymouth-set-default-theme -R safyre' "dnf swap -y $BASIC"
  grep -q 'step: identity' "$SAFYRE_LOG"
  [[ "$output" == *"Plasma is already removed"* ]]
  [[ "$output" == *"The system is now named Safyre OS"* ]]
  [[ "$output" == *"Reboot to start Safyre"* ]]
}

@test "the Mac keeps -basic when Safyre's identity is not built for its release yet" {
  mac_identity "$BASIC" "45-0.16.s1"
  run "$INSTALL"
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
  [[ "$output" != *"Safyre OS"* ]]
  [[ "$output" == *"Reboot to start Safyre"* ]]
}

@test "a second run on the Mac with Safyre's identity swaps nothing" {
  mac_identity "$SAFYRE" "45-0.17.s1"
  run "$INSTALL"
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
  [[ "$output" == *"The system is now named Safyre OS"* ]]
}

@test "a PC install never mentions or touches the identity" {
  printf '%s\n' "$FEDORA_OS_RELEASE" >"$SAFYRE_OS_RELEASE"
  set_machine x86_64 6.17.1-300.fc45.x86_64
  mac_identity "$BASIC" "45-0.17.s1"
  run "$INSTALL"
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
  refute_called 'dnf -q list'
  refute_called 'rpm -q'
  [[ "$output" != *identity* ]]
  [[ "$output" != *"Safyre OS"* ]]
  run grep -ci identity "$SAFYRE_LOG"
  [ "$output" = 0 ]
}
