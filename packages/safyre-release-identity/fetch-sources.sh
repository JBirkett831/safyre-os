#!/usr/bin/env bash
# Prepares the sources for safyre-release-identity (run by `make srpms`).
#
# Downloads Asahi's identity package, reads its version (upstream-vr) and its
# os-release, and makes Safyre's os-release from it. Outputs are written only
# once everything has worked; any failure exits non-zero with nothing written.
#
# SAFYRE_IDENTITY_UPSTREAM_RPM=<file> uses a local RPM instead of downloading.
# SAFYRE_IDENTITY_ENV=<file> reads that upstream.env instead of the one next to
# this script (the plain-Fedora flavour does).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$here/../.." && pwd)
out=${1:?usage: fetch-sources.sh <output-dir>}

# shellcheck source=/dev/null
. "${SAFYRE_IDENTITY_ENV:-$here/upstream.env}"

work=$(mktemp -d)
cleanup() { [ -n "${work:-}" ] && [ -d "$work" ] && rm -r -- "$work"; }
trap cleanup EXIT

if [ -n "${SAFYRE_IDENTITY_UPSTREAM_RPM:-}" ]; then
  rpm=$SAFYRE_IDENTITY_UPSTREAM_RPM
  [ -f "$rpm" ] || { echo "fetch-sources: no such rpm: $rpm" >&2; exit 1; }
else
  # The identity is noarch; read it from the aarch64 repo on any builder.
  FEDORA=${FEDORA:-$UPSTREAM_FEDORA}
  ARCH=aarch64
  # UPSTREAM_REPO_FALLBACK (optional) is tried if the first repo has no such package.
  got=
  for repo in "$UPSTREAM_REPO" ${UPSTREAM_REPO_FALLBACK:-}; do
    url=${repo//\$FEDORA/$FEDORA}
    url=${url//\$ARCH/$ARCH}
    if dnf download --repofrompath="upstream,$url" --repo=upstream \
      --destdir="$work/dl" "$UPSTREAM_IDENTITY" >&2; then got=1; break; fi
  done
  [ -n "$got" ] || { echo "fetch-sources: cannot download $UPSTREAM_IDENTITY" >&2; exit 1; }
  rpm=$(find "$work/dl" -name '*.rpm' | head -n1)
  [ -n "$rpm" ] || { echo "fetch-sources: download gave no rpm" >&2; exit 1; }
fi

vr=$(rpm -qp --qf '%{VERSION}-%{RELEASE}' "$rpm")
[ -n "$vr" ] || { echo "fetch-sources: empty upstream version" >&2; exit 1; }

mkdir "$work/x"
(cd "$work/x" && rpm2cpio "$rpm" | cpio -idm --quiet ./usr/lib/os-release)
"$here/make-os-release.sh" "$work/x/usr/lib/os-release" >"$work/os-release"
[ -s "$work/os-release" ] || { echo "fetch-sources: empty os-release" >&2; exit 1; }
cp "$root/art/logo.svg" "$work/safyre-logo-icon.svg"
cp "$root/LICENSE" "$work/LICENSE"
printf '%s\n' "$vr" >"$work/upstream-vr"

# The boot-menu script restores Asahi's name from values baked in here.
# shellcheck source=/dev/null
up_name=$(. "$work/x/usr/lib/os-release" && printf '%s' "${NAME:-}")
# shellcheck source=/dev/null
up_version=$(. "$work/x/usr/lib/os-release" && printf '%s' "${VERSION:-}")
[ -n "$up_name" ] && [ -n "$up_version" ] || {
  echo "fetch-sources: upstream os-release has no NAME/VERSION" >&2; exit 1; }
tpl=$(cat "$here/safyre-boot-name.in")
tpl=${tpl//@UPSTREAM_NAME@/$up_name}
tpl=${tpl//@UPSTREAM_VERSION@/$up_version}
printf '%s\n' "$tpl" >"$work/safyre-boot-name"
chmod 0755 "$work/safyre-boot-name"

mkdir -p "$out"
for f in os-release safyre-logo-icon.svg LICENSE upstream-vr safyre-boot-name; do
  cp "$work/$f" "$out/$f"
done
