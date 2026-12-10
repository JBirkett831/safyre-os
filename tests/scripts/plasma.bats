#!/usr/bin/env bats
# Plasma-removal planning in scripts/lib/safyre.sh: every system command is a
# stub, so nothing real is changed.

bats_require_minimum_version 1.5.0
KDE=fedora-asahi-remix-release-identity-kde-desktop
BASIC=fedora-asahi-remix-release-identity-basic
SAFYRE=safyre-release-identity

setup() {
  load ../helpers/stubs
  stubs_init
  export SAFYRE_SUDO=
  export SAFYRE_STATE_DIR="$BATS_TEST_TMPDIR/state"
  export SAFYRE_LOG="$BATS_TEST_TMPDIR/install.log"
  export SAFYRE_DATA_DIR="$BATS_TEST_TMPDIR/data"
  mkdir -p "$SAFYRE_STATE_DIR" "$SAFYRE_DATA_DIR"
  printf '%s\n' '# Plasma' plasma-desktop konsole '' "$KDE" >"$SAFYRE_DATA_DIR/plasma-remove.list"
  printf '%s\n' '# kept' okular >"$SAFYRE_DATA_DIR/plasma-keep.list"
  # shellcheck source=/dev/null
  source "$BATS_TEST_DIRNAME/../../scripts/lib/safyre.sh"
  INSTALLED=
  FAKE_TX=
  AVAILABLE=
  export INSTALLED FAKE_TX AVAILABLE
  export XDG_CURRENT_DESKTOP=meniscus
  LIB="$BATS_TEST_DIRNAME/../../scripts/lib/safyre.sh"
  export SAFYRE_SUDO SAFYRE_STATE_DIR SAFYRE_LOG SAFYRE_DATA_DIR
  HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME/.config"
  echo marker >"$HOME/.config/marker"
  export HOME
  # rpm: version query, installed check against $INSTALLED, requires of safyre-session
  # dnf swaps are seen by rpm (see stub_record_swap)
  stub_script rpm '
. "$STUB_HELPERS"; INSTALLED=$(stub_installed "$INSTALLED")
case "$*" in
  *--qf*release-common) printf "45-0.17" ;;
  "-q --requires safyre-session") printf "%s\n" ${REQUIRES:-meniscus} ;;
  "-qf --quiet /usr/libexec/safyre-polkit-agent") [[ " $INSTALLED " == *" polkit-agent "* ]] || exit 1 ;;
  "-q --quiet"*)
    shift 2
    for p in "$@"; do [[ " $INSTALLED " == *" $p "* ]] || exit 1; done ;;
esac'
  # dnf: records swaps, lists $AVAILABLE as the Safyre identity versions in the
  # repos, and stores $FAKE_TX as the dry run's transaction.
  stub_script dnf "$DNF_STUB"
}

DNF_STUB='
. "$STUB_HELPERS"; stub_record_swap "$@"
case "$*" in *"list --available"*safyre-release-identity*)
  [ -n "$AVAILABLE" ] || { echo "No matching packages to list" >&2; exit 1; }
  echo "Available packages"
  for v in $AVAILABLE; do echo "safyre-release-identity.noarch $v safyre"; done ;;
esac
for a in "$@"; do
  case "$a" in --store=*) mkdir -p "${a#--store=}"; printf "%s" "$FAKE_TX" >"${a#--store=}/transaction.json" ;; esac
done'


tx() { # tx <nevra> <action>...
  local out='{"rpms":[' sep= n a
  while [ $# -gt 0 ]; do
    n=$1 a=$2
    shift 2
    out+="$sep{\"nevra\":\"$n\",\"action\":\"$a\"}"
    sep=,
  done
  FAKE_TX="$out]}"
}

@test "the edition is told by the identity package" {
  INSTALLED="$KDE"
  [ "$(safyre_plasma_edition)" = kde ]
  INSTALLED="$BASIC"
  [ "$(safyre_plasma_edition)" = basic ]
  INSTALLED="$SAFYRE"
  [ "$(safyre_plasma_edition)" = safyre ]
  INSTALLED="something"
  [ "$(safyre_plasma_edition)" = other ]
}

@test "the Safyre identity is found only for the installed Asahi release" {
  AVAILABLE="45-0.16.s1 45-0.17.s1 45-0.17.s2 45-0.18.s1 45-0.17.x1"
  [ "$(safyre_identity_safyre_vr 45-0.17)" = 45-0.17.s2 ]
  run safyre_identity_safyre_vr 45-0.19
  [ "$status" -ne 0 ]
  [ -z "$output" ]
  AVAILABLE=
  run safyre_identity_safyre_vr 45-0.17
  [ "$status" -ne 0 ]
  [ -z "$output" ]
}

@test "installed_from prints only installed names, skipping comments and blanks" {
  INSTALLED="konsole $KDE"
  run safyre_installed_from "$SAFYRE_DATA_DIR/plasma-remove.list"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf '%s\n' konsole "$KDE")" ]
}

@test "the plan pins -basic to the installed release and lists what dnf removes" {
  INSTALLED="plasma-desktop konsole okular $KDE"
  FAKE_TX='{"rpms":[{"nevra":"fedora-asahi-remix-release-identity-basic-45-0.17.noarch","action":"Install"},
    {"nevra":"plasma-desktop-6.8.4-1.fc45.aarch64","action":"Remove"},
    {"nevra":"konsole-26.08.3-1.fc45.aarch64","action":"Remove"},
    {"nevra":"kf6-kded-6.32.0-1.fc45.aarch64","action":"Remove"}],"version":"1.0"}'
  safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  assert_called 'dnf -y -q --setopt=protected_packages= do'
  grep -q -- '--action=install fedora-asahi-remix-release-identity-basic-45-0.17 okular' "$STUB_LOG"
  [ "$(cat "$BATS_TEST_TMPDIR/p/remove")" = "$(printf '%s\n' kf6-kded konsole plasma-desktop)" ]
  [ "$(cat "$BATS_TEST_TMPDIR/p/keep")" = okular ]
}

@test "a Reason Change and the KDE identity removal are allowed" {
  INSTALLED="plasma-desktop $KDE"
  tx "$BASIC-45-0.17.noarch" Install "$KDE-45-0.17.noarch" Remove \
    "okular-1-1.fc45.aarch64" "Reason Change"
  safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$(cat "$BATS_TEST_TMPDIR/p/remove")" = "$KDE" ]
}

@test "a downgrade or upgrade in the transaction refuses" {
  INSTALLED="plasma-desktop"
  tx "safyre-session-0.1.0-4.fc45.noarch" Downgrade "plasma-desktop-6-1.fc45.aarch64" Remove
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 1 ]
  [[ "$output" == *safyre-session* ]]
  tx "foo-2-1.fc45.noarch" Upgrade
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 1 ]
  [[ "$output" == *foo* ]]
}

@test "installing anything but -basic refuses" {
  INSTALLED="plasma-desktop"
  tx "evil-1-1.fc45.noarch" Install
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 1 ]
  [[ "$output" == *evil* ]]
}

@test "a kept or Safyre package in the removal refuses" {
  INSTALLED="plasma-desktop okular"
  tx "okular-25-1.fc45.aarch64" Remove
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 1 ]
  [[ "$output" == *okular* ]]
  tx "meniscus-0.26-1.fc45.aarch64" Remove
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 1 ]
  [[ "$output" == *meniscus* ]]
  tx "gnome-keyring-pam-1-1.fc45.aarch64" Remove "systemd-libs-1-1.fc45.aarch64" Remove
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 1 ]
  [[ "$output" == *gnome-keyring-pam* ]]
  [[ "$output" == *systemd-libs* ]]
}

@test "a failing dnf dry run refuses" {
  stub dnf 1
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 1 ]
}

@test "missing replacements are named; none missing prints nothing" {
  INSTALLED="polkit-agent gnome-keyring gnome-keyring-pam PackageKit"
  stub_script safyre-settings 'exit 2'
  stub meniscus 0 "$(printf 'Print\tTake a screenshot of the screen')"
  stub safyre-greeter 0
  run safyre_missing_replacements
  [ "$status" -eq 0 ]
  [ "$output" = "Settings → Updates" ]
  stub safyre-settings 0
  run safyre_missing_replacements
  [ -z "$output" ]
  # each of the others, one at a time
  INSTALLED="gnome-keyring gnome-keyring-pam PackageKit"
  run safyre_missing_replacements
  [[ "$output" == *"safyre-polkit-agent"* ]]
  INSTALLED="polkit-agent PackageKit"
  run safyre_missing_replacements
  [[ "$output" == *"gnome-keyring"* ]]
  INSTALLED="polkit-agent gnome-keyring gnome-keyring-pam PackageKit"
  stub meniscus 0 "nothing"
  stub safyre-greeter 1
  REQUIRES="meniscus polkit-kde"
  export REQUIRES
  run safyre_missing_replacements
  [[ "$output" == *"Print key"* ]]
  [[ "$output" == *"fallback"* ]]
  [[ "$output" == *"up-to-date safyre-session"* ]]
}

@test "dnf's transaction table on stdout is not shown" {
  INSTALLED="plasma-desktop"
  tx "plasma-desktop-6-1.fc45.aarch64" Remove
  stub_script dnf '
for a in "$@"; do
  case "$a" in --store=*) mkdir -p "${a#--store=}"; printf "%s" "$FAKE_TX" >"${a#--store=}/transaction.json" ;; esac
done
echo "Transaction Summary: Removing 324 packages"'
  run --separate-stderr safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a failing dnf shows its own error lines" {
  stub_script dnf 'echo "Problem: nothing provides foo" >&2; echo table; exit 1'
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not work out"* ]]
  [[ "$output" == *"nothing provides foo"* ]]
  [[ "$output" != *table* ]]
}

@test "a missing or garbled transaction file refuses in plain English" {
  INSTALLED="plasma-desktop"
  FAKE_TX='not json'
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not be read"* ]]
  [[ "$output" != *Traceback* ]]
  stub dnf 0
  run safyre_plasma_plan "$BATS_TEST_TMPDIR/p2"
  [ "$status" -eq 1 ]
  [[ "$output" != *Traceback* ]]
}

@test "missing-replacement checks hold under pipefail with large output" {
  set -o pipefail
  INSTALLED="polkit-agent gnome-keyring gnome-keyring-pam PackageKit"
  stub_script safyre-settings 'exit 0'
  stub_script safyre-greeter 'exit 0'
  stub_script meniscus 'printf "Print\tshot\n"; yes x | head -n 200000'
  stub_script rpm '
case "$*" in
  "-q --requires safyre-session") echo polkit-kde; yes x | head -n 200000 ;;
  "-qf --quiet"*|"-q --quiet"*) exit 0 ;;
esac'
  run safyre_missing_replacements
  [ "$output" = "an up-to-date safyre-session (run install.sh after updating)" ]
}

# ---- safyre_remove_plasma ----

ALL_OK="polkit-agent gnome-keyring gnome-keyring-pam PackageKit"

ready() { # a Mac with the KDE edition and every replacement in place
  INSTALLED="$KDE plasma-desktop konsole okular $ALL_OK"
  stub_script safyre-settings 'exit 0'
  stub safyre-greeter 0
  stub meniscus 0 "$(printf 'Print\tTake a screenshot')"
  tx "$BASIC-45-0.17.noarch" Install "plasma-desktop-6-1.fc45.aarch64" Remove \
    "konsole-26-1.fc45.aarch64" Remove "kf6-kded-6-1.fc45.aarch64" Remove
}

@test "x86_64 skips the removal entirely" {
  ready
  run bash -c ". $LIB; safyre_remove_plasma x86_64"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Mac only"* ]]
  refute_called 'dnf'
}

@test "y swaps the identity, then removes exactly the shown list" {
  ready
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"These 3 packages will be removed"* ]]
  [[ "$output" == *"These stay: okular"* ]]
  [[ "$output" == *"to plain Fedora Asahi Remix"* ]]
  [[ "$output" != *"Safyre OS"* ]]
  assert_call_order 'dnf mark user -y okular' 'dnf swap -y fedora-asahi-remix-release-identity-kde-desktop fedora-asahi-remix-release-identity-basic-45-0.17'
  assert_call_order 'dnf swap -y' 'dnf group remove -y --no-packages kde-desktop kde-pim'
  assert_call_order 'dnf group remove' 'dnf remove -y --no-autoremove kf6-kded konsole plasma-desktop'
  [ "$(cat "$SAFYRE_STATE_DIR/removed-packages")" = "$(printf '%s\n' kf6-kded konsole plasma-desktop)" ]
  [ "$(cat "$HOME/.config/marker")" = marker ]
}

@test "y with Safyre's identity built for this release swaps KDE straight to it" {
  ready
  AVAILABLE="45-0.17.s1 45-0.18.s1"
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"The system name changes to Safyre OS."* ]]
  [[ "$output" != *"plain Fedora Asahi Remix"* ]]
  assert_call_order 'dnf mark user -y okular' "dnf swap -y $KDE $SAFYRE-45-0.17.s1"
  assert_call_order 'dnf swap -y' 'dnf remove -y --no-autoremove kf6-kded konsole plasma-desktop'
  refute_called "dnf swap -y $KDE $BASIC"
}

@test "a swap that changes nothing stops the removal loudly" {
  ready
  AVAILABLE="45-0.17.s1"
  # dnf exits 0 on the swap but nothing changes (as a name-only swap can)
  stub_script dnf "${DNF_STUB/stub_record_swap \"\$@\"/:}"
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  echo "$output"
  [ "$status" -ne 0 ]
  [[ "$output" == *"$SAFYRE"* ]]
  [[ "$output" == *"Run install.sh again"* ]]
  refute_called 'dnf remove'
}

@test "the shown list and the saved list include the KDE identity; dnf remove does not" {
  ready
  tx "$BASIC-45-0.17.noarch" Install "$KDE-45-0.17.noarch" Remove "konsole-26-1.fc45.aarch64" Remove
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 0 ]
  [[ "$output" == *"These 2 packages will be removed"* ]]
  [ "$(cat "$SAFYRE_STATE_DIR/removed-packages")" = "$(printf '%s\n' "$KDE" konsole)" ]
  assert_called 'dnf remove -y --no-autoremove konsole'
  ! grep -q "dnf remove.*$KDE" "$STUB_LOG"
}

@test "the temp folder is removed on every path" {
  ready
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"n"
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  stub dnf 1
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 4 ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "N, Enter or no terminal changes nothing" {
  ready
  for input in n "" no; do
    run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"$input"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Plasma removal declined"* ]]
  done
  run bash -c ". $LIB; safyre_remove_plasma asahi" </dev/null
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
  refute_called 'dnf remove'
  refute_called 'dnf mark'
  [ ! -e "$SAFYRE_STATE_DIR/removed-packages" ]
}

@test "missing replacements refuse before anything is asked" {
  ready
  stub safyre-greeter 1
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 4 ]
  [[ "$output" == *"Plasma stays installed until these are in place"* ]]
  [[ "$output" == *"safyre-greeter"* ]]
  [[ "$output" != *"[y/N]"* ]]
  refute_called 'dnf -y -q'
}

@test "inside Plasma it explains and returns 0 without changing anything" {
  ready
  XDG_CURRENT_DESKTOP="KDE" run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Log in to Safyre first"* ]]
  [[ "$output" == *"run install.sh again"* ]]
  refute_called 'dnf'
}

@test "another edition has nothing to remove" {
  INSTALLED="something"
  run bash -c ". $LIB; safyre_remove_plasma asahi"
  [ "$status" -eq 0 ]
  [[ "$output" == *"not the KDE edition"* ]]
  refute_called 'dnf'
}

@test "re-run: already removed does nothing; a returned KDE package is asked again without a second swap" {
  INSTALLED="$BASIC"
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Plasma is already removed"* ]]
  refute_called 'dnf'
  ready
  INSTALLED="$BASIC konsole okular $ALL_OK"
  tx "konsole-26-1.fc45.aarch64" Remove
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
  assert_called 'dnf remove -y --no-autoremove konsole'
}

@test "re-run with Safyre's identity: nothing to do, or a returned package without a swap" {
  INSTALLED="$SAFYRE"
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Plasma is already removed"* ]]
  refute_called 'dnf'
  ready
  INSTALLED="$SAFYRE konsole okular $ALL_OK"
  tx "konsole-26-1.fc45.aarch64" Remove
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  echo "$output"
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
  # the dry run keeps the installed identity instead of asking for -basic
  run grep -c -- "--action=install $BASIC" "$STUB_LOG"
  [ "$output" = 0 ]
  assert_called 'dnf remove -y --no-autoremove konsole'
}

@test "a refused plan exits 4 and changes nothing" {
  ready
  tx "okular-25-1.fc45.aarch64" Remove
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 4 ]
  [[ "$output" == *okular* ]]
  refute_called 'dnf swap'
  refute_called 'dnf remove'
}

@test "a re-run merges with the saved list into a sorted union" {
  ready
  printf '%s\n' zzz-old konsole >"$SAFYRE_STATE_DIR/removed-packages"
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -eq 0 ]
  [ "$(cat "$SAFYRE_STATE_DIR/removed-packages")" = "$(printf '%s\n' kf6-kded konsole plasma-desktop zzz-old)" ]
}

@test "a protected name in the plan is refused, naming it" {
  INSTALLED="plasma-desktop"
  for n in pipewire-pulseaudio wireplumber iwd wpa_supplicant tiny-dfr flatpak NetworkManager-wifi; do
    tx "$n-1-1.fc45.aarch64" Remove
    run --separate-stderr safyre_plasma_plan "$BATS_TEST_TMPDIR/p"
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"$n (would be removed)"* ]]
  done
}

@test "a failing dnf remove after the swap says how to recover and fails" {
  ready
  stub_script dnf '
for a in "$@"; do
  case "$a" in --store=*) mkdir -p "${a#--store=}"; printf "%s" "$FAKE_TX" >"${a#--store=}/transaction.json" ;; esac
done
case "$*" in "remove "*) exit 1 ;; esac'
  run bash -c ". $LIB; safyre_remove_plasma asahi" <<<"y"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Run install.sh again to finish removing Plasma, or uninstall.sh to put it back."* ]]
}

@test "the real keep list holds the audio shims Plasma pulled in" {
  grep -qx pipewire-pulseaudio "$BATS_TEST_DIRNAME/../../scripts/plasma-keep.list"
  grep -qx pipewire-alsa "$BATS_TEST_DIRNAME/../../scripts/plasma-keep.list"
}

# ---- the identity on its own ----

@test "adopt: Mac on -basic with Plasma gone swaps to Safyre's identity" {
  INSTALLED="$BASIC"
  AVAILABLE="45-0.17.s1"
  run safyre_adopt_identity asahi
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called "dnf swap -y $BASIC $SAFYRE-45-0.17.s1"
  grep -q "Safyre OS" "$SAFYRE_LOG"
}

@test "adopt: not built for this release yet keeps -basic, says so, succeeds" {
  INSTALLED="$BASIC"
  AVAILABLE="45-0.16.s1"
  run safyre_adopt_identity asahi
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
  grep -q "not built for 45-0.17 yet" "$SAFYRE_LOG"
}

@test "adopt: does nothing on a PC, on KDE, with Plasma left, or already Safyre" {
  AVAILABLE="45-0.17.s1"
  INSTALLED="$BASIC"
  run safyre_adopt_identity x86_64
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  refute_called 'rpm'
  INSTALLED="$KDE plasma-desktop"
  run safyre_adopt_identity asahi
  [ "$status" -eq 0 ]
  INSTALLED="$BASIC konsole"
  run safyre_adopt_identity asahi
  [ "$status" -eq 0 ]
  INSTALLED="$SAFYRE"
  run safyre_adopt_identity asahi
  [ "$status" -eq 0 ]
  refute_called 'dnf swap'
}

@test "adopt: a swap that changes nothing fails loudly" {
  INSTALLED="$BASIC"
  AVAILABLE="45-0.17.s1"
  stub_script dnf "${DNF_STUB/stub_record_swap \"\$@\"/:}"
  run safyre_adopt_identity asahi
  echo "$output"
  [ "$status" -ne 0 ]
  [[ "$output" == *"$SAFYRE"* ]]
}

@test "restore: Safyre's identity goes back to -basic at the installed release" {
  INSTALLED="$SAFYRE"
  run safyre_restore_identity asahi
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called "dnf swap -y $SAFYRE $BASIC-45-0.17"
}

@test "restore: nothing to do without Safyre's identity or off the Mac" {
  INSTALLED="$BASIC"
  run safyre_restore_identity asahi
  [ "$status" -eq 0 ]
  INSTALLED="$SAFYRE"
  run safyre_restore_identity x86_64
  [ "$status" -eq 0 ]
  refute_called 'dnf'
}

@test "restore: a swap back that changes nothing fails loudly" {
  INSTALLED="$SAFYRE"
  stub_script dnf "${DNF_STUB/stub_record_swap \"\$@\"/:}"
  run safyre_restore_identity asahi
  echo "$output"
  [ "$status" -ne 0 ]
  [[ "$output" == *"$BASIC"* ]]
}

@test "restoring Plasma from Safyre's identity swaps it for the KDE one" {
  INSTALLED="$SAFYRE"
  printf '%s\n' konsole >"$SAFYRE_STATE_DIR/removed-packages"
  export SAFYRE_REMOVED_LIST="$SAFYRE_STATE_DIR/removed-packages"
  stub_script rpm '
. "$STUB_HELPERS"; INSTALLED=$(stub_installed "$INSTALLED")
case "$*" in
  *--qf*release-common) printf "45-0.17" ;;
  "-q --quiet plasma-desktop plasma-login-manager") exit 0 ;;
  "-q --quiet"*) shift 2; for p in "$@"; do [[ " $INSTALLED " == *" $p "* ]] || exit 1; done ;;
esac'
  run safyre_restore_plasma
  echo "$output"
  [ "$status" -eq 0 ]
  assert_called "dnf swap -y $SAFYRE $KDE-45-0.17"
  assert_call_order 'dnf swap -y' 'dnf group install -y'
}
