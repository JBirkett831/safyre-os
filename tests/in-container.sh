#!/usr/bin/env bash
# Runs inside a throwaway Fedora container (see `make test-packages`).
#
# 1. Copies the repo (mounted read-only at /src) to /work.
# 2. Builds a source RPM for every package, then the binary RPMs.
# 3. Installs all of them, the way `dnf install safyre-desktop` would.
# 4. Runs the package tests in tests/package/ against the installed result.
#
# Nothing here touches the host: the container is deleted afterwards.
set -euo pipefail

step() { printf '\n==> %s\n' "$*"; }

dnf_install() {
  dnf -y -q --setopt=keepcache=True --setopt=install_weak_deps=False install "$@"
}

step "Installing build and test tools"
dnf_install rpm-build rpmdevtools make tar gzip xz curl cargo bats file findutils \
  desktop-file-utils python3 iproute systemd 'dnf5-command(builddep)' \
  selinux-policy-targeted policycoreutils libselinux-utils

# The greeter test checks that Plasma stays selectable. On the Mac, Plasma is
# installed before Safyre, so it is installed first here too.
if [ -f /src/tests/package/greeter.bats ]; then
  step "Installing plasma-workspace (already present on the Mac)"
  dnf_install plasma-workspace
fi

step "Copying the repo to /work"
mkdir -p /work
cp -a /src/. /work/
cd /work

step "Building source RPMs"
make srpms OUT=/work/build/srpms

shopt -s nullglob
srpms=(/work/build/srpms/*.src.rpm)
if [ ${#srpms[@]} -eq 0 ]; then
  echo "No packages to build yet."
else
  step "Installing build dependencies"
  dnf -y -q --setopt=keepcache=True builddep "${srpms[@]}"

  step "Building binary RPMs"
  for srpm in "${srpms[@]}"; do
    rpmbuild --rebuild --quiet --define "_rpmdir /work/build/rpms" "$srpm"
  done

  rpms=(/work/build/rpms/*/*.rpm)
  step "Installing ${#rpms[@]} Safyre RPMs (plus their Fedora dependencies)"
  dnf_install "${rpms[@]}"
  rpm -qa 'safyre-*' | sort
fi

step "Running package tests"
tests=(tests/package/*.bats)
if [ ${#tests[@]} -eq 0 ]; then
  echo "No package tests found." >&2
  exit 1
fi
bats "${tests[@]}"
