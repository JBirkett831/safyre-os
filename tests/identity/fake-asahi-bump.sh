#!/usr/bin/env bash
# Fakes the next upstream release for tests/identity (runs in the container).
#
#   fake-asahi-bump.sh <outdir>
#       Rebuilds Asahi's release SRPM (the source of $UPSTREAM_COMMON, fetched
#       with `dnf download --source`) one release up: 45-0.17 -> 45-0.18.
#   fake-asahi-bump.sh --print-next
#       Prints that next release (e.g. 45-0.18) and does nothing else.
#   fake-asahi-bump.sh --safyre <sourcedir> <spec> <outdir>
#       Rebuilds our identity spec from <sourcedir> (fetch-sources.sh output)
#       with upstream-vr forced to that same next release.
#
# Binary RPMs land in <outdir>; the caller makes it a repo.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../../packages/safyre-release-identity/upstream.env"

# The installed upstream release, one up: 0.17 -> 0.18.
next_vr() {
  local v r
  v=$(rpm -q --qf '%{VERSION}' "$UPSTREAM_COMMON")
  r=$(rpm -q --qf '%{RELEASE}' "$UPSTREAM_COMMON")
  printf '%s-%s.%s\n' "$v" "${r%.*}" "$((${r##*.} + 1))"
}

if [ "${1:-}" = --print-next ]; then
  next_vr
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

if [ "${1:-}" = --safyre ]; then
  src=${2:?sourcedir} spec=${3:?spec} out=${4:?outdir}
  cp -a "$src/." "$work/"
  next_vr >"$work/upstream-vr"
  rpmbuild -bb --quiet --define "_sourcedir $work" --define "_rpmdir $work/rpms" "$spec"
else
  out=${1:?usage: fake-asahi-bump.sh <outdir>}
  (cd "$work" && dnf -q download --source "$UPSTREAM_COMMON")
  srpm=$(find "$work" -maxdepth 1 -name '*.src.rpm' | head -n1)
  [ -n "$srpm" ] || { echo "fake-asahi-bump: no source rpm" >&2; exit 1; }
  rpm -i --define "_topdir $work/top" "$srpm"
  spec=$(find "$work/top/SPECS" -name '*.spec' | head -n1)
  want=$(next_vr)
  # Asahi's Release is "%autorelease ... -b <baserelease>": bump baserelease.
  sed -i -E "s/^(%global baserelease) [0-9]+$/\1 ${want##*.}/" "$spec"
  dnf -y -q builddep "$spec"
  # Same vendor as the real packages, or dnf's vendor policy would refuse them.
  vendor=$(rpm -q --qf '%{VENDOR}' "$UPSTREAM_COMMON")
  rpmbuild -bb --quiet --define "_topdir $work/top" --define "_rpmdir $work/rpms" \
    --define "vendor $vendor" "$spec"
  got=$(rpm -qp --qf '%{VERSION}-%{RELEASE}\n' "$work"/rpms/*/"$UPSTREAM_COMMON"-*.rpm)
  [ "$got" = "$want" ] || { echo "fake-asahi-bump: built $got, wanted $want" >&2; exit 1; }
fi
mkdir -p "$out"
find "$work/rpms" -name '*.rpm' -exec cp {} "$out/" \;
