# shellcheck shell=bash
# Safyre install/uninstall library. install.sh and uninstall.sh source this
# file and call its functions in order. Each function does one step and writes
# what it did to the log.
#
# Every path and command below can be redirected with a variable, so the tests
# can run all of this without root and without changing the real system:
#   SAFYRE_OS_RELEASE  file describing the system      (/etc/os-release)
#   SAFYRE_STATE_DIR   where Safyre remembers things   (/var/lib/safyre)
#   SAFYRE_LOG         the install log                 (/var/log/safyre-install.log)
#   SAFYRE_SUDO        how to become root              (sudo; tests set it empty)
#   SAFYRE_COPR        Safyre's package repo on COPR   (safyre/safyre)
#   SAFYRE_DATA_DIR    folder with supported-releases and flatpaks.list
#   SAFYRE_REPO_DIR    where dnf repo files go         (/etc/yum.repos.d)
#   SAFYRE_REGREET_STATE  the login screen's memory    (/var/lib/regreet/state.toml)
#   SAFYRE_GREETER_STATE  meniscus login screen memory (/var/lib/safyre-greeter/state.toml)

SAFYRE_LIB_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

: "${SAFYRE_OS_RELEASE:=/etc/os-release}"
: "${SAFYRE_STATE_DIR:=/var/lib/safyre}"
: "${SAFYRE_LOG:=/var/log/safyre-install.log}"
SAFYRE_SUDO=${SAFYRE_SUDO-sudo}
: "${SAFYRE_COPR:=safyre/safyre}"
: "${SAFYRE_DATA_DIR:=$(cd "$SAFYRE_LIB_DIR/.." && pwd)}"
: "${SAFYRE_REPO_DIR:=/etc/yum.repos.d}"
: "${SAFYRE_REGREET_STATE:=/var/lib/regreet/state.toml}"
: "${SAFYRE_GREETER_STATE:=/var/lib/safyre-greeter/state.toml}"

SAFYRE_DM_LINK=/etc/systemd/system/display-manager.service
SAFYRE_FLATHUB_URL=https://dl.flathub.org/repo/flathub.flatpakrepo

# The step currently running. Set only by steps that change the system, so a
# failure there is logged as "FAILED at step <name>".
SAFYRE_STEP=

# ---- Helpers ----------------------------------------------------------------

# Runs a command as root (through sudo), or directly when SAFYRE_SUDO is empty.
safyre_root() {
  if [ -n "$SAFYRE_SUDO" ]; then
    "$SAFYRE_SUDO" "$@"
  else
    "$@"
  fi
}

# safyre_log <message>: adds a timestamped line to the log and shows it.
safyre_log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | safyre_root tee -a "$SAFYRE_LOG"
}

# Marks the start of a step that changes the system.
safyre_step() {
  SAFYRE_STEP=$1
  safyre_log "step: $1"
}

# safyre_write_root <file> <content>: writes a file that only root may write.
safyre_write_root() {
  printf '%s\n' "$2" | safyre_root tee "$1" >/dev/null
}

# Prints the value of KEY from the os-release file, without quotes.
safyre_os_value() {
  local line value=
  line=$(grep -E "^$1=" "$SAFYRE_OS_RELEASE" | tail -n1) || true
  value=${line#*=}
  value=${value#\"}
  value=${value%\"}
  value=${value#\'}
  value=${value%\'}
  printf '%s\n' "$value"
}

# Runs when install.sh/uninstall.sh stops. Logs where a failure happened.
safyre_on_exit() {
  local code=$?
  if [ "$code" -ne 0 ] && [ -n "$SAFYRE_STEP" ]; then
    safyre_log "FAILED at step $SAFYRE_STEP (exit code $code)" >/dev/null || true
    echo >&2
    echo "Stopped: the step \"$SAFYRE_STEP\" failed. Nothing after it was changed." >&2
    echo "The full log is in $SAFYRE_LOG" >&2
  fi
  return "$code"
}

# ---- Checks (these change nothing) ------------------------------------------

safyre_require_not_root() {
  if [ "$(id -u)" -eq 0 ]; then
    echo "Run ${0##*/} as your normal user. It will ask for your password when it needs to." >&2
    exit 2
  fi
}

# Prints "asahi" (Apple Silicon Mac) or "x86_64" (PC). Refuses anything else.
safyre_detect_platform() {
  local machine kernel
  machine=$(uname -m)
  kernel=$(uname -r)
  if [ "$machine" = aarch64 ] && [[ "$kernel" == *asahi* ]]; then
    echo asahi
  elif [ "$machine" = x86_64 ]; then
    echo x86_64
  else
    echo "Safyre supports Fedora Asahi Remix on Apple Silicon and Fedora on x86_64 PCs." >&2
    echo "This machine is $machine with kernel $kernel." >&2
    exit 3
  fi
}

# Requires Fedora (ID=fedora, or fedora listed in ID_LIKE, as on Asahi Remix)
# and a release listed in supported-releases.
safyre_require_supported_release() {
  local id id_like version
  if [ ! -r "$SAFYRE_OS_RELEASE" ]; then
    echo "Cannot read $SAFYRE_OS_RELEASE, so cannot tell which system this is." >&2
    exit 3
  fi
  id=$(safyre_os_value ID)
  id_like=$(safyre_os_value ID_LIKE)
  version=$(safyre_os_value VERSION_ID)
  if [ "$id" != fedora ] && [[ " $id_like " != *" fedora "* ]]; then
    echo "Safyre is built on Fedora, but this system is \"$id\"." >&2
    exit 3
  fi
  if ! grep -qx -- "$version" "$SAFYRE_DATA_DIR/supported-releases"; then
    echo "Safyre supports Fedora $(paste -sd' ' "$SAFYRE_DATA_DIR/supported-releases"), but this system is Fedora $version." >&2
    exit 3
  fi
}

# ---- Install steps ----------------------------------------------------------

# Adds the package sources Safyre installs from: Safyre's COPR, Flathub,
# Microsoft's VS Code repo and Vivaldi's repo. Safe to run again.
safyre_enable_repos() {
  safyre_step enable_repos
  safyre_root dnf copr enable -y "$SAFYRE_COPR"
  safyre_root flatpak remote-add --if-not-exists flathub "$SAFYRE_FLATHUB_URL"

  safyre_root rpm --import https://packages.microsoft.com/keys/microsoft.asc
  safyre_write_root "$SAFYRE_REPO_DIR/vscode.repo" '[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=1
autorefresh=1
type=rpm-md
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc'

  safyre_root rpm --import https://repo.vivaldi.com/archive/linux_signing_key.pub
  # shellcheck disable=SC2016  # $basearch is for dnf, not the shell
  safyre_write_root "$SAFYRE_REPO_DIR/vivaldi.repo" '[vivaldi]
name=vivaldi
baseurl=https://repo.vivaldi.com/archive/rpm/$basearch
enabled=1
gpgcheck=1
gpgkey=https://repo.vivaldi.com/archive/linux_signing_key.pub'
  safyre_log "repos ready: copr $SAFYRE_COPR, flathub, vscode, vivaldi"
}

# Installs Safyre (safyre-desktop pulls in everything) plus VS Code and Vivaldi.
safyre_install_packages() {
  safyre_step install_packages
  safyre_root dnf install -y safyre-desktop code vivaldi-stable
  safyre_log "packages installed"
}

# Installs the Flatpak apps listed in flatpaks.list, one per line.
safyre_install_flatpaks() {
  local app
  safyre_step install_flatpaks
  while read -r app; do
    case "$app" in '' | '#'*) continue ;; esac
    safyre_root flatpak install -y --noninteractive flathub "$app"
  done <"$SAFYRE_DATA_DIR/flatpaks.list"
  safyre_log "flatpaks installed"
}

# Makes "Safyre" the session picked on the login screen. ReGreet has no
# "default session" setting; it remembers each user's last session in its
# state file. So, once, this writes that file saying you last used Safyre.
# If the file already exists (you have logged in through ReGreet before), it
# is left alone, so your own last choice wins.
safyre_preselect_session() {
  local user
  safyre_step preselect_session
  if [ -e "$SAFYRE_REGREET_STATE" ]; then
    safyre_log "login screen already remembers a session; left as is"
    return 0
  fi
  user=$(id -un)
  safyre_write_root "$SAFYRE_REGREET_STATE" "last_user = \"$user\"

[user_to_last_sess]
\"$user\" = \"Safyre\""
  safyre_root chown greetd:greetd "$SAFYRE_REGREET_STATE"
  safyre_log "login screen will preselect Safyre for $user"
}

# Prints the unit name the display-manager link points to, or "none".
safyre_current_dm() {
  local target
  if target=$(readlink "$SAFYRE_DM_LINK") && [ -n "$target" ]; then
    echo "${target##*/}"
  else
    echo none
  fi
}

# Switches the login screen to greetd (Safyre's). The first run records which
# login screen was in use, so uninstall.sh can bring it back. Later runs never
# overwrite that record.
safyre_switch_dm() {
  local current
  safyre_step switch_dm
  safyre_root mkdir -p "$SAFYRE_STATE_DIR"
  current=$(safyre_current_dm)
  if [ ! -f "$SAFYRE_STATE_DIR/previous-dm" ]; then
    safyre_write_root "$SAFYRE_STATE_DIR/previous-dm" "$current"
    safyre_log "recorded previous login screen: $current"
  fi
  if [ "$current" != none ] && [ "$current" != greetd.service ]; then
    safyre_root systemctl disable "$current"
  fi
  safyre_root systemctl enable greetd.service
  safyre_log "login screen is now greetd (takes effect after reboot)"
}

# Selects the Safyre boot splash and rebuilds the boot image (initramfs) with
# Fedora's own tool. The first run records the previous splash.
safyre_set_plymouth() {
  local previous
  safyre_step set_plymouth
  safyre_root mkdir -p "$SAFYRE_STATE_DIR"
  if [ ! -f "$SAFYRE_STATE_DIR/previous-plymouth" ]; then
    previous=$(plymouth-set-default-theme)
    safyre_write_root "$SAFYRE_STATE_DIR/previous-plymouth" "$previous"
    safyre_log "recorded previous boot splash: $previous"
  fi
  safyre_log "rebuilding the boot image; this can take a few minutes"
  safyre_root plymouth-set-default-theme -R safyre
  safyre_log "boot splash is now safyre"
}

safyre_install_summary() {
  SAFYRE_STEP=
  safyre_log "install finished"
  cat <<EOF

Safyre is installed. What changed:
  - Added package sources: Safyre ($SAFYRE_COPR), Flathub, VS Code, Vivaldi.
  - Installed Safyre's packages, Firefox, kitty, Blender, VS Code, Vivaldi,
    and these Flatpak apps: $(grep -v '^#' "$SAFYRE_DATA_DIR/flatpaks.list" | paste -sd' ').
  - The login screen is now Safyre's (greetd). The old one was
    $(cat "$SAFYRE_STATE_DIR/previous-dm" 2>/dev/null || echo unknown) and is kept for uninstall.sh.
  - The boot splash is now Safyre's drop. The old one was
    $(cat "$SAFYRE_STATE_DIR/previous-plymouth" 2>/dev/null || echo unknown).
  - Your files and settings in your home folder were not touched.
  - Plasma is still installed: pick it on the login screen if you need it.

Log: $SAFYRE_LOG

Reboot to start Safyre.
EOF
}

# ---- Uninstall steps --------------------------------------------------------

# regreet comes from Safyre's COPR too, so it goes with it.
SAFYRE_PACKAGES=(safyre-desktop safyre-greeter safyre-session safyre-theme
  safyre-plymouth-theme safyre-branding regreet)
# Apps install.sh brought in that uninstall keeps (see safyre_print_kept_apps).
SAFYRE_KEPT_RPMS=(kitty blender niri greetd)

# Turns greetd off and turns the recorded login screen back on.
safyre_restore_dm() {
  local previous=none
  safyre_step restore_dm
  if [ -f "$SAFYRE_STATE_DIR/previous-dm" ]; then
    previous=$(cat "$SAFYRE_STATE_DIR/previous-dm")
  fi
  safyre_root systemctl disable greetd.service
  if [ -z "$previous" ] || [ "$previous" = none ] || [ "$previous" = greetd.service ]; then
    safyre_log "no previous login screen recorded; none enabled"
    echo
    echo "No previous login screen was recorded. Install one with: sudo dnf install plasma-login-manager && sudo systemctl enable plasmalogin"
    echo "Until then, the computer starts to a text login: type your user name and password there."
    echo
  else
    safyre_root systemctl enable "$previous"
    safyre_log "login screen restored: $previous (takes effect after reboot)"
  fi
}

# Brings back the recorded boot splash, or Fedora's default if none was recorded.
safyre_restore_plymouth() {
  local previous
  safyre_step restore_plymouth
  safyre_log "rebuilding the boot image; this can take a few minutes"
  if [ -f "$SAFYRE_STATE_DIR/previous-plymouth" ] &&
    previous=$(cat "$SAFYRE_STATE_DIR/previous-plymouth") && [ -n "$previous" ]; then
    safyre_root plymouth-set-default-theme -R "$previous"
    safyre_log "boot splash restored: $previous"
  else
    safyre_root plymouth-set-default-theme -R -r
    safyre_log "boot splash reset to Fedora's default"
  fi
}

# Removes Safyre's packages and its COPR. The kept apps are first marked as
# installed by the user, because dnf otherwise removes packages that were only
# pulled in as dependencies of the removed ones.
safyre_remove_packages() {
  local keep=() pkg
  safyre_step remove_packages
  for pkg in "${SAFYRE_KEPT_RPMS[@]}"; do
    if rpm -q --quiet "$pkg"; then keep+=("$pkg"); fi
  done
  if [ ${#keep[@]} -gt 0 ]; then
    safyre_root dnf mark user "${keep[@]}"
  fi
  safyre_root dnf remove -y "${SAFYRE_PACKAGES[@]}"
  safyre_root dnf copr remove -y "$SAFYRE_COPR"
  safyre_log "removed: ${SAFYRE_PACKAGES[*]} and the $SAFYRE_COPR repo"
}

# Lists the apps install.sh added that are still installed, with the command
# that removes each one.
safyre_print_kept_apps() {
  local app
  SAFYRE_STEP=
  cat <<'EOF2'

These apps were installed with Safyre and are still here. Remove any you
don't want with the command next to it:
  VS Code (code)              sudo dnf remove code && sudo rm /etc/yum.repos.d/vscode.repo
  Vivaldi (vivaldi-stable)    sudo dnf remove vivaldi-stable && sudo rm /etc/yum.repos.d/vivaldi.repo
  kitty (terminal)            sudo dnf remove kitty
  Blender (blender)           sudo dnf remove blender
  niri (Safyre's compositor)  sudo dnf remove niri
  greetd (login daemon)       sudo dnf remove greetd cage
EOF2
  while read -r app; do
    case "$app" in '' | '#'*) continue ;; esac
    printf '  %-27s %s\n' "$app (Flatpak)" "sudo flatpak uninstall $app"
  done <"$SAFYRE_DATA_DIR/flatpaks.list"
  echo
  echo "Your own files and settings were not touched."
}

# Deletes Safyre's state folder (the records of the old login screen and boot
# splash). Done last, so a failed uninstall can be run again.
safyre_remove_state() {
  safyre_root rm -f "$SAFYRE_REGREET_STATE"
  safyre_root rm -f "$SAFYRE_GREETER_STATE"
  safyre_root rm -f "$SAFYRE_STATE_DIR/previous-dm" "$SAFYRE_STATE_DIR/previous-plymouth"
  if [ -d "$SAFYRE_STATE_DIR" ]; then
    safyre_root rmdir "$SAFYRE_STATE_DIR"
  fi
  safyre_log "uninstall finished"
}
