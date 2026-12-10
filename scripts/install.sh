#!/usr/bin/env bash
# install.sh: turns Fedora Asahi Remix (or Fedora on an x86_64 PC) into Safyre.
#
# Run it as your normal user:   ./scripts/install.sh
# It asks for your password (through sudo) when it needs to change the system.
#
# Steps, in order. If any step fails, the script stops right there, and the
# log (/var/log/safyre-install.log) says which step it was.
#   1. Check: not run as root, a supported machine, a supported Fedora release.
#   2. Add package sources: Safyre's COPR, Flathub, VS Code, Vivaldi.
#   3. Install Safyre and the default apps.
#   4. Install the Flatpak apps.
#   5. Make "Safyre" the session picked on the login screen.
#   6. Switch the login screen to Safyre's (the old one is remembered).
#   7. Switch the boot splash to Safyre's (the old one is remembered).
#   8. On the Mac: show what removing Plasma takes, ask y/N, then remove it.
#   9. On the Mac without Plasma: name the system Safyre OS (Safyre's identity
#      replaces Asahi's plain one).
#
# Safe to run again: it skips nothing, but never forgets the original login
# screen and boot splash. Undo everything with ./scripts/uninstall.sh.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=lib/safyre.sh
. "$here/lib/safyre.sh"

trap safyre_on_exit EXIT

safyre_require_not_root
platform=$(safyre_detect_platform)
safyre_require_supported_release

# Ask for the password once, up front.
if [ -n "$SAFYRE_SUDO" ]; then "$SAFYRE_SUDO" -v; fi
safyre_log "Safyre install starting (platform: $platform)"

safyre_enable_repos
safyre_install_packages
safyre_install_flatpaks
safyre_preselect_session
safyre_switch_dm
safyre_set_plymouth
safyre_remove_plasma "$platform"
safyre_adopt_identity "$platform"
safyre_install_summary "$platform"
