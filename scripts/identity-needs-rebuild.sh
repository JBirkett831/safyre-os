#!/usr/bin/env bash
# Says whether safyre-release-identity must be rebuilt because Asahi's
# fedora-asahi-remix-release-common moved to a new version.
#
# Prints "rebuild <asahi-vr>" or "ok <vr>" and exits 0. Exits 2 if either repo
# cannot be read (or Asahi's package is missing), so a broken check is never
# mistaken for "nothing to do". Our package missing from our repo is not an
# error: it means "rebuild".
#
# SAFYRE_DNF overrides the dnf command (tests stub it); DNF_CACHEDIR sets a
# private metadata cache.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../packages/safyre-release-identity/upstream.env"

dnf=${SAFYRE_DNF:-dnf}
# The identity is noarch; read it from the aarch64 repos.
FEDORA=${FEDORA:-$(rpm -E %fedora)}
ARCH=aarch64
sub() { local u=${1//\$FEDORA/$FEDORA}; printf '%s' "${u//\$ARCH/$ARCH}"; }

# latest <id> <url> <package>: prints the newest VR, nothing if the package is
# absent, and returns non-zero if the repo could not be read.
latest() {
  local out
  out=$("$dnf" repoquery --repofrompath="$1,$2" --repo="$1" \
    ${DNF_CACHEDIR:+--setopt=cachedir="$DNF_CACHEDIR"} \
    --setopt=skip_if_unavailable=False --latest-limit=1 \
    --qf '%{version}-%{release}\n' "$3" 2>/dev/null) || return 1
  grep -E '^[^[:space:]]+-[^[:space:]]+$' <<<"$out" | tail -n1
  return 0
}

asahi=$(latest asahi "$(sub "$UPSTREAM_REPO")" "$UPSTREAM_COMMON") || {
  echo "identity-needs-rebuild: cannot read Asahi repo" >&2; exit 2; }
[ -n "$asahi" ] || {
  echo "identity-needs-rebuild: $UPSTREAM_COMMON not found upstream" >&2; exit 2; }
ours=$(latest safyre "$(sub "$SAFYRE_REPO")" safyre-release-identity) || {
  echo "identity-needs-rebuild: cannot read Safyre repo" >&2; exit 2; }
ours=${ours%.s[0-9]*}

if [ "$ours" = "$asahi" ]; then
  echo "ok $asahi"
else
  echo "rebuild $asahi"
fi
