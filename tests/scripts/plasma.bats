#!/usr/bin/env bats
# Plasma-removal planning in scripts/lib/safyre.sh: every system command is a
# stub, so nothing real is changed.

bats_require_minimum_version 1.5.0
KDE=fedora-asahi-remix-release-identity-kde-desktop
BASIC=fedora-asahi-remix-release-identity-basic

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
  export INSTALLED FAKE_TX
  # rpm: version query, installed check against $INSTALLED, requires of safyre-session
  stub_script rpm '
case "$*" in
  *--qf*release-common) printf "45-0.17" ;;
  "-q --requires safyre-session") printf "%s\n" ${REQUIRES:-meniscus} ;;
  "-qf --quiet /usr/libexec/safyre-polkit-agent") [[ " $INSTALLED " == *" polkit-agent "* ]] || exit 1 ;;
  "-q --quiet"*)
    shift 2
    for p in "$@"; do [[ " $INSTALLED " == *" $p "* ]] || exit 1; done ;;
esac'
  stub_script dnf '
for a in "$@"; do
  case "$a" in --store=*) mkdir -p "${a#--store=}"; printf "%s" "$FAKE_TX" >"${a#--store=}/transaction.json" ;; esac
done'
}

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
  INSTALLED="something"
  [ "$(safyre_plasma_edition)" = other ]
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
