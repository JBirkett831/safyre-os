#!/usr/bin/env bash
# build.sh OUTDIR [--local-packages | --copr-only]: builds the Safyre OS Mac
# image (Asahi installer package) with kiwi, into
#   OUTDIR/Safyre-OS-<YYYYMMDD>-mac.zip (+ .sha256, .packages)
#   OUTDIR/installer_data.json   ("package" = $SAFYRE_PACKAGE_URL or the zip name)
#   OUTDIR/Safyre-OS-<YYYYMMDD>-mac-esp.img.zst   (VM tests only, not released)
#
# Runs as root inside a privileged Fedora 45 aarch64 container with the
# host's /dev (kiwi's oem build loop-mounts the disk and needs the partition
# nodes the host's udev makes): `make mac-image` and the workflow start it.
# Work files go to WORK (default /work; a real disk, not overlayfs).
#
# Packages come from Fedora, the Asahi repos and the Safyre COPR (as in the
# description). --copr-only is the default (the Mac image needs nothing that
# is not in COPR); --local-packages (SAFYRE_LOCAL_PACKAGES=1) also builds
# Safyre's packages from this checkout (../local-repo.sh) into a build-time
# repo that wins over COPR. Neither choice changes the image's repo files.
set -euo pipefail

usage() { echo "usage: build.sh OUTDIR [--local-packages | --copr-only]" >&2; exit 2; }
out=${1:-}
[ -n "$out" ] || usage
local_pkgs=${SAFYRE_LOCAL_PACKAGES:-0}
case ${2:-} in
  '') ;;
  --local-packages) local_pkgs=1 ;;
  --copr-only) local_pkgs=0 ;;
  *) usage ;;
esac
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=${WORK:-/work}

[ "$(uname -m)" = aarch64 ] || { echo "build.sh: the Mac image builds on aarch64 only (this is $(uname -m))" >&2; exit 2; }

step() { printf '\n==> %s\n' "$*"; }

step "Installing kiwi + packaging tools"
dnf -y -q install kiwi-cli kiwi-systemdeps kiwi-systemdeps-disk-images distribution-gpg-keys \
  curl jq /usr/bin/7z util-linux file zstd librsvg2-tools btrfs-progs e2fsprogs dracut >/dev/null
kiwi-ng --version

mkdir -p "$work" "$out"
out=$(cd "$out" && pwd)
export WORK=$work

# Before kiwi: no point building if Fedora's supported_fw can't be had.
step "supported_fw from Asahi's installer data"
"$here/supported-fw.sh" "$(sed -n 's:.*<release-version>\(.*\)</release-version>.*:\1:p' "$here/config.xml")"

repos=()
if [ "$local_pkgs" = 1 ]; then
  step "Building local packages (build-time repo safyre-local)"
  rm -rf "$work/localrepo"
  "$here/../local-repo.sh" "$work/localrepo"
  repos+=(--add-repo "dir://$work/localrepo,rpm-md,safyre-local,1,false,false")
else
  step "COPR only: no local packages"
fi

step "kiwi build (oem, profile Safyre)"
rm -rf "$work/kiwi"
kiwi-ng --type oem --profile Safyre --logfile "$work/kiwi.log" system build \
  --description "$here" --target-dir "$work/kiwi" "${repos[@]}"

raw=$(find "$work/kiwi" -maxdepth 1 -name '*.raw' | head -n1)
[ -n "$raw" ] || { echo "build.sh: kiwi made no raw disk image" >&2; exit 1; }

# Where the space goes (for trimming if the zip ever nears 2 GiB).
step "Size report"
root=$work/kiwi/build/image-root
if [ -d "$root" ]; then
  echo "Biggest installed packages (KiB):"
  chroot "$root" rpm -qa --qf '%{SIZE} %{NAME}\n' | sort -n | tail -25 | awk '{ printf "  %8d %s\n", $1 / 1024, $2 }'
  echo "Packages: $(chroot "$root" rpm -qa | wc -l)"
fi

step "Packaging (make-package.sh)"
"$here/make-package.sh" "$raw" "$out"
zip=$(find "$out" -maxdepth 1 -name 'Safyre-OS-*-mac.zip' -newer "$raw" -printf '%f\n' | head -n1)
[ -n "$zip" ] || { echo "build.sh: make-package.sh made no zip" >&2; exit 1; }
pkgs=$(find "$work/kiwi" -maxdepth 1 -name '*.packages' | head -n1)
[ -n "$pkgs" ] || { echo "build.sh: kiwi made no .packages list" >&2; exit 1; }
cp "$pkgs" "$out/$zip.packages"
ls -l "$out"
