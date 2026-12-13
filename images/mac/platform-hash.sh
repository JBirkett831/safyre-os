#!/usr/bin/env bash
# platform-hash.sh: prints the "platform manifest" of the Mac image: the
# Fedora release of the kiwi description, then the sha256 of every file that
# makes up the Asahi platform bits (repos, boot component, kiwi hooks, fstab,
# config, packaging, the first-boot root UUID scramble, the build scripts).
# The release workflow attaches it to every Mac release as platform.sha256;
# a scheduled weekly build is auto-published only when its manifest equals
# the last published release's (same Fedora release, same platform bits:
# only package updates). Any change here needs the Mac KVM test first.
# Deliberately left out (Safyre-only, no platform effect): the Safyre app
# list, the Safyre repo, the overlay's desktop files, check-image.sh, docs,
# upstream/ (reference copies, not built).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

release=$(sed -n 's:.*<release-version>\(.*\)</release-version>.*:\1:p' config.xml)
[[ $release =~ ^[0-9]+$ ]] || { echo "platform-hash.sh: no <release-version> in config.xml" >&2; exit 1; }

files=(
  build.sh make-package.sh supported-fw.sh
  config.xml config.sh post_bootstrap.sh pre_disk_sync.sh
  repositories/core.xml repositories/asahi.xml components/boot.xml
  root/etc/fstab.script
)
dirs=(root/etc/dracut.conf.d root/usr/lib/dracut root/usr/lib/systemd root/usr/libexec)
for d in "${dirs[@]}"; do [ -d "$d" ] || { echo "platform-hash.sh: missing $d" >&2; exit 1; }; done
while IFS= read -r f; do files+=("$f"); done < <(find "${dirs[@]}" -type f | LC_ALL=C sort)

echo "fedora-release $release"
sha256sum -- "${files[@]}"
