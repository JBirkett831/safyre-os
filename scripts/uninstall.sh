#!/usr/bin/env bash
# uninstall.sh: turns Safyre back into stock Fedora Asahi Remix (or Fedora).
#
# Run it as your normal user:   ./scripts/uninstall.sh
# It asks for your password (through sudo) when it needs to change the system.
#
# Steps, in order. If any step fails, the script stops there and the log
# (/var/log/safyre-install.log) says which one. It is safe to run it again.
#   1. On the Mac: put Asahi's name back (Safyre's identity -> Asahi's).
#      If install.sh removed Plasma, put Plasma and the KDE identity back.
#   2. Turn Safyre's login screen off and the old one back on.
#   3. Put the old boot splash back.
#   4. Remove Safyre's packages and Safyre's package source (COPR).
#   5. List the apps that were installed with Safyre and are kept, with the
#      command to remove each one.
# Your home folder and your files are never touched.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=lib/safyre.sh
. "$here/lib/safyre.sh"

trap safyre_on_exit EXIT

safyre_require_not_root
# Only the Mac has Safyre's identity; anything else is left as it is.
platform=$(safyre_detect_platform 2>/dev/null) || platform=other

if [ -n "$SAFYRE_SUDO" ]; then "$SAFYRE_SUDO" -v; fi
safyre_log "Safyre uninstall starting"

safyre_restore_identity "$platform"
safyre_restore_plasma
safyre_restore_dm
safyre_restore_plymouth
safyre_remove_packages
safyre_print_kept_apps
safyre_remove_state

echo
echo "Safyre is removed. Reboot to get the previous login screen and boot splash back."
