#!/usr/bin/env bash
# build.sh ARCH OUTDIR: builds the Safyre OS live ISO for ARCH (aarch64 or
# x86_64, must be this machine's arch) with kiwi, into
# OUTDIR/Safyre-OS-<YYYYMMDD>-<ARCH>.iso (+ .sha256).
#
# Runs as root inside a privileged Fedora 45 container (the GitHub workflow
# starts it). Work files go to WORK (default /work, mount a real disk there:
# kiwi's image root should not live on the container's overlayfs).
# LOCAL_PACKAGES=0 skips local-repo.sh (COPR only).
set -euo pipefail

arch=${1:?usage: build.sh ARCH OUTDIR}
out=${2:?usage: build.sh ARCH OUTDIR}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=${WORK:-/work}
max=2147483648

[ "$(uname -m)" = "$arch" ] || { echo "build.sh: this machine is $(uname -m), not $arch" >&2; exit 2; }

step() { printf '\n==> %s\n' "$*"; }

step "Installing kiwi"
dnf -y -q install kiwi-cli kiwi-systemdeps distribution-gpg-keys curl >/dev/null
kiwi-ng --version

mkdir -p "$work" "$out"
repos=()
if [ "${LOCAL_PACKAGES:-1}" = 1 ]; then
  step "Building local packages"
  rm -rf "$work/localrepo"
  "$here/local-repo.sh" "$work/localrepo"
  repos+=(--add-repo "dir://$work/localrepo,rpm-md,safyre-local,1,false,false")
fi

step "Fetching the Safyre COPR key"
copr=https://download.copr.fedorainfracloud.org/results/safyre/safyre
curl -fsSL -o "$work/safyre-copr.gpg" "$copr/pubkey.gpg"
repos+=(--add-repo "$copr/fedora-45-$arch/,rpm-md,safyre-copr,,false,true,{file://$work/safyre-copr.gpg}")

step "Building the ISO"
rm -rf "$work/kiwi"
kiwi-ng --type iso --logfile "$work/kiwi.log" system build \
  --description "$here" --target-dir "$work/kiwi" "${repos[@]}"

iso=$(find "$work/kiwi" -maxdepth 1 -name '*.iso' | head -n1)
[ -n "$iso" ] || { echo "build.sh: kiwi made no ISO" >&2; exit 1; }
name=Safyre-OS-$(date -u +%Y%m%d)-$arch.iso
mv "$iso" "$out/$name"
(cd "$out" && sha256sum "$name" >"$name.sha256")
size=$(stat -c %s "$out/$name")
step "$name: $size bytes"
# Package list for the findings (size work).
cp "$work/kiwi"/*.packages "$out/$name.packages" 2>/dev/null || :
if [ "$size" -ge "$max" ]; then
  echo "build.sh: $name is $size bytes, not under 2 GiB ($max)" >&2
  exit 1
fi
