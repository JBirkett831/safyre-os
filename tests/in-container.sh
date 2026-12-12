#!/usr/bin/env bash
# Runs inside a throwaway Fedora container (see `make test-packages`).
#
# 1. Copies the repo (mounted read-only at /src) to /work.
# 2. Builds a source RPM for every package, then the binary RPMs.
# 3. Installs all of them, the way `dnf install safyre-desktop` would.
# 4. Runs the package tests in tests/package/ against the installed result.
#
# Modes: packages (default), install (safyre-settings + safyre-install only, built
# from git by images/local-repo.sh; see `make test-install-package`), removal (see `make test-removal`) and identity
# (see `make test-identity`: Asahi's basic identity -> Safyre's, upgrade paths).
#
# Nothing here touches the host: the container is deleted afterwards.
set -euo pipefail

mode=${1:-packages}

step() { printf '\n==> %s\n' "$*"; }

dnf_install() {
  dnf -y -q --setopt=keepcache=True --setopt=install_weak_deps=False install "$@"
}

# Our builds carry the vendor the Safyre COPR gives them, so dnf's vendor
# policy (Fedora: allow_vendor_change=False) sees what the Mac sees.
use_safyre_vendor() {
  local owner
  # shellcheck source=/dev/null
  . /src/packages/safyre-release-identity/upstream.env
  owner=${SAFYRE_REPO#*/results/}
  owner=${owner%%/*}
  if [ "${owner#@}" != "$owner" ]; then owner="group $owner"; else owner="user $owner"; fi
  printf '%%vendor Fedora Copr - %s\n' "$owner" >/root/.rpmmacros
}

step "Installing build and test tools"
dnf_install rpm-build rpmdevtools make tar gzip xz curl cargo bats file findutils \
  desktop-file-utils python3 iproute systemd 'dnf5-command(builddep)' \
  selinux-policy-targeted policycoreutils libselinux-utils

if [ "$mode" = install ]; then
  # The pin in packages/safyre-settings/fetch-sources.sh predates the installer,
  # so build safyre-settings from SAFYRE_SETTINGS_GIT/REF (see images/local-repo.sh).
  step "Building safyre-settings and safyre-install from git"
  SAFYRE_LOCAL_ONLY=settings /src/images/local-repo.sh /work/repo
  step "Installing safyre-install (plus Anaconda and the rest from Fedora)"
  dnf_install /work/repo/safyre-settings-[0-9]*.rpm /work/repo/safyre-install-[0-9]*.rpm
  rpm -qa 'safyre-*' | sort
  step "Starting polkitd (pkaction needs it)"
  dnf_install dbus-daemon
  mkdir -p /run/dbus
  dbus-daemon --system --fork
  /usr/lib/polkit-1/polkitd --no-debug &
  sleep 3
  step "Running safyre-install tests"
  cd /src
  bats tests/install-pkg
  exit
fi

if [ "$mode" = identity ]; then
  run_identity_tests() {
    # Upstream facts (repo, package names) live only in upstream.env.
    # shellcheck source=/dev/null
    . /src/packages/safyre-release-identity/upstream.env
    local fedora arch url key spec repos=/work/repos rpm
    fedora=$UPSTREAM_FEDORA
    arch=$(uname -m)
    url=${UPSTREAM_REPO//\$FEDORA/$fedora}
    url=${url//\$ARCH/$arch}
    key="${UPSTREAM_REPO%%fedora-\$FEDORA*}pubkey.gpg"

    step "Becoming Fedora Asahi Remix with the basic identity, like the Mac"
    dnf_install createrepo_c cpio PackageKit dbus-daemon
    printf '[asahi-branding]\nname=Asahi branding\nbaseurl=%s\ngpgcheck=1\ngpgkey=%s\n' \
      "$url" "$key" >/etc/yum.repos.d/asahi-branding.repo
    dnf -y --setopt=keepcache=True install --allowerasing "$UPSTREAM_COMMON" "$UPSTREAM_IDENTITY"
    rpm -q "$UPSTREAM_COMMON" "$UPSTREAM_IDENTITY"
    # The release the tests start from and the one the fake bump makes.
    START_VR=$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$UPSTREAM_COMMON")
    NEXT_VR=$(/src/tests/identity/fake-asahi-bump.sh --print-next)
    export START_VR NEXT_VR
    echo "start $START_VR, fake bump $NEXT_VR"

    step "Copying the repo to /work"
    mkdir -p /work
    cp -a /src/. /work/
    cd /work

    use_safyre_vendor

    step "Building safyre-release-identity and the test dummy"
    spec=packages/safyre-release-identity/safyre-release-identity.spec
    make srpms SPECS="$spec" OUT=/work/build/srpms
    rpmbuild --rebuild --quiet --define "_rpmdir /work/build/rpms" \
      /work/build/srpms/safyre-release-identity-*.src.rpm
    for v in 1 2; do
      rpmbuild -bb --quiet --define "dummy_version $v" --define "_rpmdir /work/build/dummy$v" \
        tests/identity/safyre-test-dummy.spec
    done

    step "Making the test repos (not enabled yet; the tests add them)"
    # safyre-local: ours as built now + dummy 1. asahi-bump: Asahi one release
    # up + dummy 2. safyre-bump: ours rebuilt for Asahi's next release.
    mkdir -p "$repos/safyre-local" "$repos/asahi-bump" "$repos/safyre-bump"
    cp /work/build/rpms/noarch/*.rpm /work/build/dummy1/noarch/*.rpm "$repos/safyre-local/"
    tests/identity/fake-asahi-bump.sh "$repos/asahi-bump"
    cp /work/build/dummy2/noarch/*.rpm "$repos/asahi-bump/"
    tests/identity/fake-asahi-bump.sh --safyre /work/build/sources "$spec" "$repos/safyre-bump"
    for rpm in safyre-local asahi-bump safyre-bump; do createrepo_c -q "$repos/$rpm"; done

    step "Installing safyre-test-dummy 1 (the update the tests watch for)"
    dnf -y -q install "$repos"/safyre-local/safyre-test-dummy-1-*.rpm

    step "Running identity tests"
    bats --show-output-of-passing-tests tests/identity
  }
  run_identity_tests
  exit
fi

if [ "$mode" = removal ]; then
  # Become a Fedora Asahi Remix KDE install, like the Mac, before Safyre goes on.
  step "Becoming Fedora Asahi Remix KDE"
  dnf_install 'dnf5-command(copr)' createrepo_c
  dnf copr enable -y @asahi/fedora-remix-branding
  dnf -y install --allowerasing fedora-asahi-remix-release-kde-desktop \
    fedora-asahi-remix-release-identity-kde-desktop
  step "Installing the KDE desktop groups"
  dnf -y --setopt=keepcache=True --setopt=install_weak_deps=False group install kde-desktop kde-pim
fi

# The greeter test checks that Plasma stays selectable. On the Mac, Plasma is
# installed before Safyre, so it is installed first here too.
if [ "$mode" = packages ] && [ -f /src/tests/package/greeter.bats ]; then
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
  [ "$mode" != removal ] || use_safyre_vendor
  for srpm in "${srpms[@]}"; do
    rpmbuild --rebuild --quiet --define "_rpmdir /work/build/rpms" "$srpm"
  done

  # Skip safyre-release-identity: it would replace the system's identity
  # (here Fedora's, in removal mode Asahi's KDE one: both own os-release).
  # tests/identity covers it.
  rpms=()
  for rpm in /work/build/rpms/*/*.rpm; do
    case ${rpm##*/} in safyre-release-identity-*) continue ;; esac
    rpms+=("$rpm")
  done
  step "Installing ${#rpms[@]} Safyre RPMs (plus their Fedora dependencies)"
  dnf_install "${rpms[@]}"
  rpm -qa 'safyre-*' | sort
fi

if [ "$mode" = removal ]; then
  # install.sh swaps to safyre-release-identity when the repos offer it for
  # the installed Asahi release; here a local repo offers it, as the COPR does.
  step "Offering safyre-release-identity from a local repo"
  mkdir -p /work/repos/safyre-identity
  cp /work/build/rpms/noarch/safyre-release-identity-[0-9]*.rpm /work/repos/safyre-identity/
  createrepo_c -q /work/repos/safyre-identity
  printf '[safyre-identity]\nname=safyre-identity\nbaseurl=file:///work/repos/safyre-identity\ngpgcheck=0\n' \
    >/etc/yum.repos.d/safyre-identity.repo
  step "Running removal tests"
  bats tests/removal
  exit
fi

step "Running package tests"
tests=(tests/package/*.bats)
if [ ${#tests[@]} -eq 0 ]; then
  echo "No package tests found." >&2
  exit 1
fi
bats "${tests[@]}"
