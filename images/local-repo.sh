#!/usr/bin/env bash
# local-repo.sh OUTDIR: builds the Safyre packages the ISO needs that are not
# in COPR yet, from this checkout, into an rpm-md repo at OUTDIR.
#
# Runs inside a throwaway Fedora container (build.sh calls it). The repo is
# build-time only: kiwi gets it with --add-repo, so it never ends up in the
# image's repo config.
#
# Packages: safyre-release-identity-fedora and the six lockstep packages
# (safyre-branding, -plymouth-theme, -theme, -session, -greeter, -desktop),
# and safyre-settings (with its safyre-install subpackage) built from a git
# source: the pinned commit in packages/safyre-settings/fetch-sources.sh does
# not contain the installer yet (Task 8 re-pins), so the ISO build uses
#   SAFYRE_SETTINGS_GIT  git URL or local path (default: the GitHub repo)
#   SAFYRE_SETTINGS_REF  branch, tag or commit (default: iso)
# A local path gives its committed state (git clone), not uncommitted edits.
# SAFYRE_LOCAL_ONLY=settings builds only safyre-settings (package checks).
set -euo pipefail

out=${1:?usage: local-repo.sh OUTDIR}
settings_git=${SAFYRE_SETTINGS_GIT:-https://github.com/JBirkett831/safyre-settings}
settings_ref=${SAFYRE_SETTINGS_REF:-iso}
only=${SAFYRE_LOCAL_ONLY:-all}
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
dnf -y -q install rpm-build rpmdevtools make tar gzip xz curl cpio createrepo_c git cargo \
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
# Not build/: it can hold ISOs and VM disks (gigabytes) on a dev checkout.
mkdir -p "$work/src"
tar -C "$src" --exclude=./build -cf - . | tar -C "$work/src" -xf -

build_lockstep() {
  step "Building source RPMs"
  make -C "$work/src" srpms SPECS="${specs[*]}" OUT="$work/srpms"

  step "Building binary RPMs"
  for srpm in "$work"/srpms/*.src.rpm; do
    dnf -y -q builddep "$srpm" >/dev/null
    rpmbuild --rebuild --quiet --define "_rpmdir $work/rpms" "$srpm"
  done
}

build_settings() {
  local repo sha dir spec
  step "Getting safyre-settings ($settings_git @ $settings_ref)"
  git config --global --add safe.directory '*'
  repo=$work/settings-git
  git clone -q "$settings_git" "$repo"
  git -C "$repo" checkout -q "$settings_ref"
  sha=$(git -C "$repo" rev-parse HEAD)
  echo "safyre-settings at $sha"

  dir=$work/settings-src
  mkdir -p "$dir"
  find "$src/packages/safyre-settings" -maxdepth 1 -type f ! -name fetch-sources.sh \
    -exec cp -p {} "$dir/" \;
  spec=$dir/safyre-settings.spec
  # Release: the spec's own 0.N, then the date: newer than the COPR build of
  # that spec (lockstep Requires such as safyre-session's `>= 0.1.0-0.4` hold),
  # older than the next COPR build (0.N+1), so an installed system updates.
  local rel
  rel=$(sed -n -E 's/^Release:[[:space:]]*([0-9]+\.[0-9]+)\..*/\1/p' "$spec")
  [ -n "$rel" ] || { echo "local-repo.sh: no 0.N Release in $spec" >&2; exit 1; }
  sed -i -E "s/^(%global commit ).*/\1$sha/; s/^Release:.*/Release:        $rel.$(date +%Y%m%d)local.git%{shortcommit}%{?dist}/" "$spec"
  git -C "$repo" archive --format=tar.gz --prefix="safyre-settings-$sha/" \
    -o "$dir/safyre-settings-$sha.tar.gz" HEAD
  mkdir "$work/vendoring"
  tar -xzf "$dir/safyre-settings-$sha.tar.gz" -C "$work/vendoring"
  (cd "$work/vendoring/safyre-settings-$sha" && cargo vendor --locked --versioned-dirs vendor >/dev/null)
  tar -cJf "$dir/safyre-settings-$sha-vendor.tar.xz" -C "$work/vendoring/safyre-settings-$sha" vendor

  step "Building safyre-settings and safyre-install"
  rpmbuild -bs --quiet --define "_sourcedir $dir" --define "_srcrpmdir $work/settings-srpm" "$spec"
  dnf -y -q builddep "$work"/settings-srpm/*.src.rpm >/dev/null
  rpmbuild --rebuild --quiet --define "_rpmdir $work/rpms" "$work"/settings-srpm/*.src.rpm
}

[ "$only" = settings ] || build_lockstep
build_settings

step "Making the repo at $out"
mkdir -p "$out"
find "$work/rpms" -name '*.rpm' -exec cp -p {} "$out/" \;
createrepo_c -q "$out"
ls -1 "$out"/*.rpm
