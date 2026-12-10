#!/usr/bin/env bats
# identity-needs-rebuild.sh compares Asahi's release VR with ours, using a
# stub instead of dnf. The stub reads ASAHI / OURS: a version to print,
# "none" for an empty answer, "fail" for an unreadable repo.

setup() {
  root="$BATS_TEST_DIRNAME/../.."
  work=$(mktemp -d)
  cat >"$work/dnf" <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do
  case $a in
    --repofrompath=asahi,*) v=$ASAHI ;;
    --repofrompath=safyre,*) v=$OURS ;;
  esac
done
echo "Updating and loading repositories:"
case $v in
  fail) echo "Failed to download metadata" >&2; exit 1 ;;
  none) ;;
  *) echo "$v" ;;
esac
STUB
  chmod +x "$work/dnf"
  export SAFYRE_DNF="$work/dnf"
}

teardown() { rm -r -- "$work"; }

@test "equal versions: ok" {
  ASAHI=45-0.17 OURS=45-0.17.s1 run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "ok 45-0.17" ]
}

@test "Asahi moved ahead: rebuild" {
  ASAHI=45-0.18 OURS=45-0.17.s3 run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "rebuild 45-0.18" ]
}

@test "ours missing entirely: rebuild" {
  ASAHI=45-0.17 OURS=none run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "rebuild 45-0.17" ]
}

@test "our repo unreadable: exit 2" {
  ASAHI=45-0.17 OURS=fail run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 2 ]
}

@test "Asahi repo unreadable: exit 2" {
  ASAHI=fail OURS=45-0.17.s1 run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 2 ]
}

@test "Asahi package missing: exit 2" {
  ASAHI=none OURS=45-0.17.s1 run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 2 ]
}
