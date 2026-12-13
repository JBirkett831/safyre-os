#!/usr/bin/env bash
# Prepares the sources for Safyre's webkitgtk package (run by `make srpms`).
#
# This is Fedora's webkitgtk package (src.fedoraproject.org/rpms/webkitgtk,
# f45 branch, 2.54.3) with WebRTC switched on, so SafNet can make calls
# (Discord, Meet…). Fedora builds WebKitGTK without WebRTC. Only the GTK 4
# flavour (webkitgtk6.0) is built; Fedora's webkit2gtk4.1 is left alone.
# The spec's %prep checks the tarball's signature against webkitgtk-keys.gpg.
#
# To update: take the new Fedora spec, re-apply the "Safyre:" changes, and
# change version and sha512 here (sha512 from Fedora's `sources` file).
#
# Usage: fetch-sources.sh <output-dir>
set -euo pipefail

version=2.54.3
sha512=92421344d97b6c6be6a69cb26863afa124b95b26b9787df3da5997fd5428b400c58fc9b5997c20b2949216d028a1be3b3cd7d4ca20e5bdf3fb6fa6b1ad6525d4
out=${1:?usage: fetch-sources.sh <output-dir>}
tarball="$out/webkitgtk-$version.tar.xz"

mkdir -p "$out"
if ! { [ -f "$tarball" ] && echo "$sha512  $tarball" | sha512sum -c --quiet - 2>/dev/null; }; then
  curl -fsSL --retry 3 -o "$tarball" "https://webkitgtk.org/releases/webkitgtk-$version.tar.xz"
  echo "$sha512  $tarball" | sha512sum -c --quiet -
fi
curl -fsSL --retry 3 -o "$tarball.asc" "https://webkitgtk.org/releases/webkitgtk-$version.tar.xz.asc"
