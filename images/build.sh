#!/usr/bin/env bash
# build.sh ARCH OUTDIR [--local-packages | --copr-only]: builds the Safyre OS
# live ISO for ARCH (aarch64 or x86_64, must be this machine's arch) with
# kiwi, into OUTDIR/Safyre-OS-<YYYYMMDD>-<ARCH>.iso (+ .sha256, .packages).
#
# Runs as root inside a privileged Fedora 45 container (`make iso` and the
# GitHub workflow start it). Work files go to WORK (default /work, mount a
# real disk there: kiwi's image root should not live on overlayfs).
#
# Packages come from Fedora + the Safyre COPR. --local-packages (the default
# while Safyre's ISO packages are not all in COPR yet; env
# SAFYRE_LOCAL_PACKAGES=1) also builds them from this checkout with
# local-repo.sh into a build-time-only repo that wins over COPR; --copr-only
# (SAFYRE_LOCAL_PACKAGES=0) skips that, for tag builds once COPR has
# everything. Neither repo is written into the image.
set -euo pipefail

usage() { echo "usage: build.sh ARCH OUTDIR [--local-packages | --copr-only]" >&2; exit 2; }
arch=${1:-}; out=${2:-}
[ -n "$arch" ] && [ -n "$out" ] || usage
local_pkgs=${SAFYRE_LOCAL_PACKAGES:-1}
case ${3:-} in
  '') ;;
  --local-packages) local_pkgs=1 ;;
  --copr-only) local_pkgs=0 ;;
  *) usage ;;
esac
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
if [ "$local_pkgs" = 1 ]; then
  step "Building local packages (build-time repo safyre-local)"
  rm -rf "$work/localrepo"
  "$here/local-repo.sh" "$work/localrepo"
  repos+=(--add-repo "dir://$work/localrepo,rpm-md,safyre-local,1,false,false")
else
  step "COPR only: no local packages"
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
cp "$work/kiwi"/*.packages "$out/$name.packages" 2>/dev/null || :

# Where the space goes (for trimming; informational).
step "Size report"
root=$work/kiwi/build/image-root
if [ -d "$root" ]; then
  echo "Biggest installed packages (KiB):"
  chroot "$root" rpm -qa --qf '%{SIZE} %{NAME}\n' | sort -n | tail -25 | awk '{ printf "  %8d %s\n", $1 / 1024, $2 }'
fi
xorriso -indev "$out/$name" -find / -type f -exec lsdl 2>/dev/null \
  | awk '$5 > 1000000 { print "  " $5, $NF }' || :

size=$(stat -c %s "$out/$name")
step "$name: $size bytes ($((size * 1000 / max / 10)).$((size * 1000 / max % 10)) % of 2 GiB)"
if [ "$size" -ge "$max" ]; then
  echo "build.sh: $name is $size bytes, not under 2 GiB ($max)" >&2
  exit 1
fi
