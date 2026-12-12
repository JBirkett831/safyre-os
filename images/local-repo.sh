#!/usr/bin/env bash
# local-repo.sh OUTDIR: builds the Safyre packages the ISO needs that are not
# in COPR yet, from this checkout, into an rpm-md repo at OUTDIR.
#
# Runs inside a throwaway Fedora container (build.sh calls it). The repo is
# build-time only: kiwi gets it with --add-repo, so it never ends up in the
# image's repo config.
#
# Packages: safyre-release-identity-fedora and the six lockstep packages
# (safyre-branding, -plymouth-theme, -theme, -session, -greeter, -desktop).
set -euo pipefail

out=${1:?usage: local-repo.sh OUTDIR}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
src=$(cd "$here/.." && pwd)
specs=(
  packages/safyre-release-identity-fedora/safyre-release-identity-fedora.spec
  packages/safyre-branding/safyre-branding.spec
  packages/safyre-plymouth-theme/safyre-plymouth-theme.spec
  packages/safyre-theme/safyre-theme.spec
  packages/safyre-session/safyre-session.spec
  packages/safyre-greeter/safyre-greeter.spec
  packages/safyre-desktop/safyre-desktop.spec
)

step() { printf '\n==> %s\n' "$*"; }

step "Installing build tools"
dnf -y -q install rpm-build rpmdevtools make tar gzip curl cpio createrepo_c \
  'dnf5-command(builddep)' >/dev/null

# Our builds carry the vendor the Safyre COPR gives them, so later COPR
# updates are not a vendor change (as tests/in-container.sh does).
# shellcheck source=/dev/null
. "$src/packages/safyre-release-identity/upstream.env"
owner=${SAFYRE_REPO#*/results/}
owner=${owner%%/*}
if [ "${owner#@}" != "$owner" ]; then owner="group $owner"; else owner="user $owner"; fi
printf '%%vendor Fedora Copr - %s\n' "$owner" >"$HOME/.rpmmacros"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
step "Copying the checkout to $work"
cp -a "$src/." "$work/src"
rm -rf "$work/src/build"

step "Building source RPMs"
make -C "$work/src" srpms SPECS="${specs[*]}" OUT="$work/srpms"

step "Building binary RPMs"
for srpm in "$work"/srpms/*.src.rpm; do
  dnf -y -q builddep "$srpm" >/dev/null
  rpmbuild --rebuild --quiet --define "_rpmdir $work/rpms" "$srpm"
done

step "Making the repo at $out"
mkdir -p "$out"
find "$work/rpms" -name '*.rpm' -exec cp -p {} "$out/" \;
createrepo_c -q "$out"
ls -1 "$out"/*.rpm
