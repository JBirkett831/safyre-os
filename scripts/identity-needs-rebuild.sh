#!/usr/bin/env bash
# Says which identity packages must be rebuilt because their upstream moved:
# safyre-release-identity (Asahi's fedora-asahi-remix-release-common) and
# safyre-release-identity-fedora (Fedora's fedora-release-identity-basic).
#
# Prints "rebuild <our-package>" for each flavour that is behind, or "ok" if
# none is, and exits 0. Exits 2 if any repo cannot be read (or an upstream
# package is missing), so a broken check is never mistaken for "nothing to do".
# Our package missing from our repo is not an error: it means "rebuild".
#
# SAFYRE_DNF overrides the dnf command (tests stub it); DNF_CACHEDIR sets a
# private metadata cache.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
dnf=${SAFYRE_DNF:-dnf}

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

# env_get <flavour-dir> <VAR>: a value from that flavour's upstream.env, read
# in a subshell so flavours cannot leak into each other.
env_get() {
  (
    # shellcheck source=/dev/null
    . "$here/../packages/$1/upstream.env"
    printf '%s' "${!2:-}"
  )
}

# sub <flavour-dir> <url>: fills in $FEDORA and $ARCH. The identity is noarch;
# it is read from the aarch64 repos.
sub() {
  local fedora=${FEDORA:-$(env_get "$1" UPSTREAM_FEDORA)} u=$2
  u=${u//\$FEDORA/$fedora}
  printf '%s' "${u//\$ARCH/aarch64}"
}

# check <flavour-dir>: prints "rebuild <our-package>" if that flavour is behind
# (and sets rebuilt); returns 2 if the check itself failed. The upstream
# package watched is UPSTREAM_COMMON if the flavour has one, else
# UPSTREAM_IDENTITY. Our package has the flavour's directory name.
check() {
  local dir=$1 watched upstream ours repo
  watched=$(env_get "$dir" UPSTREAM_COMMON)
  [ -n "$watched" ] || watched=$(env_get "$dir" UPSTREAM_IDENTITY)
  upstream=
  for repo in "$(env_get "$dir" UPSTREAM_REPO)" "$(env_get "$dir" UPSTREAM_REPO_FALLBACK)"; do
    [ -n "$repo" ] || continue
    upstream=$(latest upstream "$(sub "$dir" "$repo")" "$watched") || {
      echo "identity-needs-rebuild: cannot read upstream repo for $dir" >&2; return 2; }
    [ -n "$upstream" ] && break
  done
  [ -n "$upstream" ] || {
    echo "identity-needs-rebuild: $watched not found upstream" >&2; return 2; }
  ours=$(latest safyre "$(sub "$dir" "$(env_get "$dir" SAFYRE_REPO)")" "$dir") || {
    echo "identity-needs-rebuild: cannot read Safyre repo" >&2; return 2; }
  ours=${ours%.s[0-9]*}
  if [ "$ours" != "$upstream" ]; then
    echo "rebuild $dir"
    rebuilt=1
  fi
}

rebuilt=
failed=
check safyre-release-identity || failed=1
check safyre-release-identity-fedora || failed=1
[ -z "$failed" ] || exit 2
[ -n "$rebuilt" ] || echo ok
