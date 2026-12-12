#!/usr/bin/env bats
# identity-needs-rebuild.sh compares upstream release VRs (Asahi's and Fedora's) with ours, using a
# stub instead of dnf. The stub reads ASAHI / OURS: a version to print,
# "none" for an empty answer, "fail" for an unreadable repo.

setup() {
  root="$BATS_TEST_DIRNAME/../.."
  work=$(mktemp -d)
  # The stub answers by the package asked for (the last argument).
  cat >"$work/dnf" <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do pkg=$a; done
case $pkg in
  fedora-asahi-remix-release-common) v=$ASAHI ;;
  safyre-release-identity) v=$OURS ;;
  fedora-release-identity-basic) v=$FEDORA_UP ;;
  safyre-release-identity-fedora) v=$OURS_FEDORA ;;
esac
echo "Updating and loading repositories:"
case $v in
  fail) echo "Failed to download metadata" >&2; exit 1 ;;
  none) ;;
  *) echo "$v" ;;
esac
STUB
  chmod +x "$work/dnf"
  export SAFYRE_DNF="$work/dnf"
  # The Fedora flavour is up to date unless a test says otherwise.
  export FEDORA_UP=45-14 OURS_FEDORA=45-14.s1
}

teardown() { rm -r -- "$work"; }

@test "equal versions: ok" {
  ASAHI=45-0.17 OURS=45-0.17.s1 run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
}

@test "Asahi moved ahead: rebuild" {
  ASAHI=45-0.18 OURS=45-0.17.s3 run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "rebuild safyre-release-identity" ]
}

@test "ours missing entirely: rebuild" {
  ASAHI=45-0.17 OURS=none run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "rebuild safyre-release-identity" ]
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

@test "identity-needs-rebuild reports each flavour separately" {
  ASAHI=45-0.17 OURS=45-0.17.s1 FEDORA_UP=45-15 OURS_FEDORA=45-14.s1 \
    run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "rebuild safyre-release-identity-fedora" ]
}

@test "both flavours behind: both rebuild" {
  ASAHI=45-0.18 OURS=45-0.17.s1 FEDORA_UP=45-15 OURS_FEDORA=45-14.s1 \
    run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "rebuild safyre-release-identity" ]
  [ "${lines[1]}" = "rebuild safyre-release-identity-fedora" ]
}

@test "Fedora flavour unreadable: exit 2" {
  FEDORA_UP=fail ASAHI=45-0.17 OURS=45-0.17.s1 run "$root/scripts/identity-needs-rebuild.sh"
  [ "$status" -eq 2 ]
}

# The workflow's own step, run with a stand-in check and curl.
workflow_step() {
  mkdir -p "$work/wf/scripts" "$work/bin"
  printf '#!/usr/bin/env bash\necho "rebuild safyre-release-identity"\necho "rebuild safyre-release-identity-fedora"\n' \
    >"$work/wf/scripts/identity-needs-rebuild.sh"
  printf '#!/usr/bin/env bash\necho "curl $*" >>"%s/curl.log"\n' "$work" >"$work/bin/curl"
  chmod +x "$work/wf/scripts/identity-needs-rebuild.sh" "$work/bin/curl"
  python3 -I -c 'import sys, yaml
steps = yaml.safe_load(open(sys.argv[1]))["jobs"]["check"]["steps"]
print(next(s["run"] for s in steps if s.get("name", "").startswith("Rebuild")))' \
    "$root/.github/workflows/identity-rebuild.yml" >"$work/step.sh"
  (cd "$work/wf" && PATH="$work/bin:$PATH" bash "$work/step.sh")
}

@test "workflow: a webhook secret not set up yet is skipped, the other still posts" {
  COPR_WEBHOOK=https://example.invalid/a COPR_FEDORA_WEBHOOK= run workflow_step
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::notice::no webhook secret for safyre-release-identity-fedora"* ]]
  [ "$(cat "$work/curl.log")" = "curl -fsS -X POST https://example.invalid/a" ]
}
