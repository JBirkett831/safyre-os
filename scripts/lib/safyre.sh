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
#   SAFYRE_REMOVED_LIST   names removed with Plasma     ($SAFYRE_STATE_DIR/removed-packages)
#   SAFYRE_PROTECTED_CONF dnf protected-packages file   (/etc/dnf/protected.d/safyre.conf)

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
: "${SAFYRE_REMOVED_LIST:=$SAFYRE_STATE_DIR/removed-packages}"
: "${SAFYRE_PROTECTED_CONF:=/etc/dnf/protected.d/safyre.conf}"

SAFYRE_DM_LINK=/etc/systemd/system/display-manager.service
SAFYRE_FLATHUB_URL=https://dl.flathub.org/repo/flathub.flatpakrepo
SAFYRE_IDENTITY_KDE=fedora-asahi-remix-release-identity-kde-desktop
SAFYRE_IDENTITY_BASIC=fedora-asahi-remix-release-identity-basic
# Safyre's own identity (the name "Safyre OS"), built for each Asahi release.
SAFYRE_IDENTITY_SAFYRE=safyre-release-identity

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

# Installs Safyre (safyre-desktop pulls in all of Safyre's own packages) plus
# VS Code, Vivaldi, kitty, Blender and Firefox, which the ISOs leave out.
safyre_install_packages() {
  safyre_step install_packages
  safyre_root dnf install -y safyre-desktop code vivaldi-stable kitty blender firefox
  # They may have come in as safyre-desktop's dependencies, which it no longer
  # has: marked as the user's, `dnf autoremove` keeps them.
  safyre_root dnf mark user -y kitty blender firefox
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

# The install summary's line about Plasma.
safyre_plasma_summary_line() {
  if [ -s "$SAFYRE_REMOVED_LIST" ]; then
    echo "Plasma was removed ($(wc -l <"$SAFYRE_REMOVED_LIST" | tr -d ' ') packages). uninstall.sh puts it back."
  elif [ "$1" = asahi ] && [ "$(safyre_plasma_edition)" = kde ]; then
    echo "Plasma is still installed. Reboot, log in to Safyre and run install.sh again to remove it (Plasma stays on the login screen until then)."
  else
    echo "Plasma is still installed: pick it on the login screen if you need it."
  fi
}

safyre_install_summary() {
  local platform=${1:-}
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
  - $(safyre_plasma_summary_line "$platform")
EOF
  if [ "$platform" = asahi ] && [ "$(safyre_plasma_edition)" = safyre ]; then
    echo "  - The system is now named Safyre OS (also in the boot menu). uninstall.sh puts Asahi's name back."
  fi
  cat <<EOF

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
    safyre_root dnf mark user -y "${keep[@]}"
  fi
  # safyre-desktop protects itself from dnf; lift that or the removal is refused.
  safyre_root rm -f "$SAFYRE_PROTECTED_CONF"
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
  safyre_root rm -f "$SAFYRE_REMOVED_LIST"
  safyre_root rm -f "$SAFYRE_STATE_DIR/previous-dm" "$SAFYRE_STATE_DIR/previous-plymouth"
  if [ -d "$SAFYRE_STATE_DIR" ]; then
    safyre_root rmdir "$SAFYRE_STATE_DIR"
  fi
  safyre_log "uninstall finished"
}

# ---- Plasma removal ---------------------------------------------------------

# Prints the release version-release (for example 45-0.17) of the installed
# release package; the -basic identity is pinned to it.
safyre_release_vr() {
  rpm -q --qf '%{VERSION}-%{RELEASE}' fedora-asahi-remix-release-common
}

# Prints kde, basic, safyre or other, by which identity package is installed.
safyre_plasma_edition() {
  if rpm -q --quiet "$SAFYRE_IDENTITY_KDE"; then
    echo kde
  elif rpm -q --quiet "$SAFYRE_IDENTITY_BASIC"; then
    echo basic
  elif rpm -q --quiet "$SAFYRE_IDENTITY_SAFYRE"; then
    echo safyre
  else
    echo other
  fi
}

# safyre_identity_safyre_vr <vr>: prints the newest version-release of Safyre's
# identity in the repos that was built for Asahi's release <vr> (45-0.17 ->
# 45-0.17.s2). Fails, printing nothing, when there is none yet.
safyre_identity_safyre_vr() {
  local list found
  list=$(dnf -q list --available "$SAFYRE_IDENTITY_SAFYRE" 2>/dev/null) || return 1
  found=$(awk -v n="$SAFYRE_IDENTITY_SAFYRE.noarch" -v p="$1.s" \
    '$1 == n && index($2, p) == 1 && substr($2, length(p) + 1) ~ /^[0-9]+$/ { print $2 }' \
    <<<"$list" | sort -V | tail -n1)
  [ -n "$found" ] || return 1
  printf '%s\n' "$found"
}

# safyre_swap_identity <from> <to-name> <to-version-release>: swaps one
# identity package for another, then checks with rpm that it really happened.
# The version is always named: by name alone, dnf can pick Safyre's identity
# (it obsoletes -basic), reinstall it and report success without swapping.
safyre_swap_identity() {
  local from=$1 to=$2 vr=$3
  safyre_root dnf swap -y "$from" "$to-$vr" || return 1
  if ! rpm -q --quiet "$to" || rpm -q --quiet "$from"; then
    echo "dnf did not replace $from with $to-$vr; the system identity is unchanged." >&2
    return 1
  fi
  safyre_log "identity: $from -> $to-$vr"
}

# Prints the names in a list file (one per line, # comments) that are installed.
safyre_installed_from() {
  local name
  while read -r name; do
    case "$name" in '' | '#'*) continue ;; esac
    if rpm -q --quiet "$name"; then echo "$name"; fi
  done <"$1"
}

# Prints one plain-English line for each thing Safyre still needs from Plasma's
# packages that is not there yet. Prints nothing when all replacements work.
safyre_missing_replacements() {
  local bindings requires
  if ! rpm -qf --quiet /usr/libexec/safyre-polkit-agent; then
    echo "Safyre's password prompt (safyre-polkit-agent)"
  fi
  if ! rpm -q --quiet gnome-keyring gnome-keyring-pam; then
    echo "saved passwords (gnome-keyring)"
  fi
  if ! { rpm -q --quiet PackageKit &&
    env -u SAFYRE_SETTINGS_PAGE safyre-settings --page updates --help >/dev/null 2>&1; }; then
    echo "Settings → Updates"
  fi
  # Output is captured first: grep -q exiting early would SIGPIPE the writer
  # and, under pipefail, wrongly make a present piece look fine or missing.
  bindings=$(meniscus --list-bindings 2>/dev/null) || bindings=
  if ! grep -q '^Print' <<<"$bindings"; then
    echo "screenshots (the Print key in meniscus)"
  fi
  if ! safyre-greeter --check >/dev/null 2>&1; then
    echo "the login screen's fallback (safyre-greeter --check)"
  fi
  # If the query fails, safyre-session is not installed right: report it.
  if ! requires=$(rpm -q --requires safyre-session 2>/dev/null) ||
    grep -qx polkit-kde <<<"$requires"; then
    echo "an up-to-date safyre-session (run install.sh after updating)"
  fi
}

# Asks dnf, as the user, what removing Plasma would do, without changing
# anything (the transaction is only stored), then checks it is removal-only.
# Writes <dir>/remove (names dnf would remove, sorted) and <dir>/keep (installed
# keep-list names). Returns 1, saying why on stderr, if the plan is not safe.
# protected_packages is cleared for this dry run only: before the swap the KDE
# identity protects plasma-desktop. The real removal runs with protection on.
safyre_plasma_plan() {
  local dir=$1 vr identity removes=() keeps=() name dnf_err
  mkdir -p "$dir" || return 1
  vr=$(safyre_release_vr) || return 1
  # Safyre's identity, if already in place, stays; otherwise -basic at $vr.
  identity=$SAFYRE_IDENTITY_BASIC-$vr
  if rpm -q --quiet "$SAFYRE_IDENTITY_SAFYRE"; then identity=$SAFYRE_IDENTITY_SAFYRE; fi
  while read -r name; do removes+=("$name"); done \
    < <(safyre_installed_from "$SAFYRE_DATA_DIR/plasma-remove.list")
  while read -r name; do keeps+=("$name"); done \
    < <(safyre_installed_from "$SAFYRE_DATA_DIR/plasma-keep.list")
  printf '%s\n' "${keeps[@]}" | sed '/^$/d' >"$dir/keep"
  rm -rf "$dir/tx"
  # dnf prints its whole transaction table on stdout; only the stored file matters.
  if ! dnf_err=$(dnf -y -q --setopt=protected_packages= "do" --store="$dir/tx" \
    --action=remove "${removes[@]}" \
    --action=install "$identity" "${keeps[@]}" 2>&1 >/dev/null); then
    echo "dnf could not work out the removal" >&2
    [ -z "$dnf_err" ] || echo "$dnf_err" >&2
    return 1
  fi
  python3 -I - "$dir/tx/transaction.json" "$dir/keep" "$SAFYRE_IDENTITY_BASIC" "$dir/remove" <<'PYEOF'
import fnmatch, json, sys

tx, keepfile, basic, out = sys.argv[1:5]
keep = set(open(keepfile).read().split())
protected = ("safyre-*", "meniscus", "regreet", "greetd", "cage", "gnome-keyring*",
             "PackageKit*", "NetworkManager*", "polkit", "sudo", "systemd",
             "systemd-*", "dnf5*", "kernel*", "wpa_supplicant", "iwd", "pipewire*",
             "wireplumber*", "tiny-dfr", "flatpak")
try:
    rpms = json.load(open(tx))["rpms"]
except (OSError, ValueError, KeyError, TypeError):
    print("dnf's plan for removing Plasma could not be read", file=sys.stderr)
    sys.exit(1)
removed, bad = [], []
for rpm in rpms:
    name = rpm["nevra"].rsplit("-", 2)[0]
    action = rpm["action"]
    if action == "Remove":
        removed.append(name)
        if name in keep or any(fnmatch.fnmatchcase(name, p) for p in protected):
            bad.append(f"{name} (would be removed)")
    elif action == "Install" and name == basic:
        pass
    elif action == "Reason Change":
        pass
    else:
        bad.append(f"{name} ({action})")
if bad:
    print("Removing Plasma would also change: " + ", ".join(bad), file=sys.stderr)
    sys.exit(1)
open(out, "w").write("".join(n + "\n" for n in sorted(set(removed))))
PYEOF
}

# The last install step, on the Mac only: shows what removing Plasma takes, asks
# y/N, then swaps the KDE identity for Safyre's (or -basic, when Safyre's is
# not built for this Asahi release yet) and removes exactly that list.
# Until the answer is y it changes nothing. Exits 4 when it must not go ahead;
# inside a Plasma session it only explains and returns 0 (run install.sh again
# from Safyre).
safyre_remove_plasma() {
  local platform=$1 edition dir vr answer name to_name to_vr
  local remove=() keep=() to_remove=() installed
  # Earlier steps finished; a refusal here is not a failure of one of them.
  SAFYRE_STEP=
  if [ "$platform" != asahi ]; then
    safyre_log "Plasma removal is for the Mac only; skipped"
    return 0
  fi
  edition=$(safyre_plasma_edition)
  if [ "$edition" = other ]; then
    safyre_log "not the KDE edition; nothing to remove"
    return 0
  fi
  if [ "$edition" = basic ] || [ "$edition" = safyre ]; then
    installed=$(safyre_installed_from "$SAFYRE_DATA_DIR/plasma-remove.list")
    if [ -z "$installed" ]; then
      echo "Plasma is already removed."
      safyre_log "Plasma is already removed"
      return 0
    fi
  fi
  if [[ "${XDG_CURRENT_DESKTOP:-}" == *KDE* ]]; then
    echo "Plasma is still installed. Log in to Safyre first, then run install.sh again to remove it." >&2
    safyre_log "inside Plasma; removal left for the next run"
    return 0
  fi
  installed=$(safyre_missing_replacements)
  if [ -n "$installed" ]; then
    echo "Plasma stays installed until these are in place:" >&2
    while read -r name; do echo "  - $name" >&2; done <<<"$installed"
    exit 4
  fi
  dir=$(mktemp -d) || exit 4
  if ! safyre_plasma_plan "$dir"; then
    rm -rf "$dir"
    exit 4
  fi
  # Read what is needed, then drop the folder: nothing below can leave it behind.
  while read -r name; do remove+=("$name"); done <"$dir/remove"
  while read -r name; do keep+=("$name"); done <"$dir/keep"
  rm -rf "$dir"
  if [ "${#remove[@]}" -eq 0 ]; then
    safyre_log "nothing to remove"
    return 0
  fi
  echo "Removing Plasma. These ${#remove[@]} packages will be removed:"
  printf '%s\n' "${remove[@]}" | paste -sd' ' | fold -s -w 78
  if [ "${#keep[@]}" -gt 0 ]; then
    echo "These stay: ${keep[*]}" | fold -s -w 78
  fi
  vr=$(safyre_release_vr) || exit 4
  to_name=$SAFYRE_IDENTITY_BASIC to_vr=$vr
  if [ "$edition" = kde ] && to_vr=$(safyre_identity_safyre_vr "$vr"); then
    to_name=$SAFYRE_IDENTITY_SAFYRE
    echo "The system name changes to Safyre OS."
  else
    to_vr=$vr
    [ "$edition" != kde ] ||
      echo "The system identity changes from Fedora Asahi Remix KDE to plain Fedora Asahi Remix."
  fi
  echo "Your home folder is not touched. uninstall.sh puts Plasma back."
  safyre_log "Plasma removal list (${#remove[@]}): ${remove[*]}"
  read -r -p "Remove Plasma now? [y/N] " answer || answer=
  case "$answer" in
    y | Y | yes) ;;
    *)
      safyre_log "Plasma removal declined"
      return 0
      ;;
  esac
  safyre_step remove_plasma
  safyre_root mkdir -p "$SAFYRE_STATE_DIR"
  # Merge with an earlier list so a re-run never forgets what uninstall must restore.
  { [ ! -f "$SAFYRE_REMOVED_LIST" ] || cat "$SAFYRE_REMOVED_LIST"; printf '%s\n' "${remove[@]}"; } |
    LC_ALL=C sort -u | safyre_root tee "$SAFYRE_REMOVED_LIST" >/dev/null
  # && chains, not set -e: inside a function a plain list stops only if set -e is on.
  {
    { [ "${#keep[@]}" -eq 0 ] || safyre_root dnf mark user -y "${keep[@]}"; } &&
      { [ "$edition" != kde ] || safyre_swap_identity "$SAFYRE_IDENTITY_KDE" "$to_name" "$to_vr"; } &&
      safyre_root dnf group remove -y --no-packages kde-desktop kde-pim &&
      {
        for name in "${remove[@]}"; do
          [ "$name" = "$SAFYRE_IDENTITY_KDE" ] || to_remove+=("$name")
        done
        [ "${#to_remove[@]}" -eq 0 ] || safyre_root dnf remove -y --no-autoremove "${to_remove[@]}"
      }
  } || {
    echo "Run install.sh again to finish removing Plasma, or uninstall.sh to put it back." >&2
    return 1
  }
  safyre_log "Plasma removed (${#remove[@]} packages)"
}

# Puts back what install.sh removed (Plasma and the KDE identity), if it removed
# anything. Done before the old login screen is switched on, which needs Plasma.
safyre_restore_plasma() {
  local names=() name
  [ -f "$SAFYRE_REMOVED_LIST" ] || return 0
  safyre_step restore_plasma
  for name in "$SAFYRE_IDENTITY_BASIC" "$SAFYRE_IDENTITY_SAFYRE"; do
    if rpm -q --quiet "$name"; then
      safyre_swap_identity "$name" "$SAFYRE_IDENTITY_KDE" "$(safyre_release_vr)" || return 1
      break
    fi
  done
  safyre_root dnf group install -y --skip-unavailable kde-desktop kde-pim
  while read -r name; do
    case "$name" in '' | "$SAFYRE_IDENTITY_KDE") continue ;; esac
    names+=("$name")
  done <"$SAFYRE_REMOVED_LIST"
  if [ ${#names[@]} -gt 0 ]; then
    safyre_root dnf install -y --skip-unavailable "${names[@]}"
  fi
  rpm -q --quiet plasma-desktop plasma-login-manager || {
    echo "Plasma did not come back; see the dnf output above." >&2
    return 1
  }
  safyre_log "Plasma is back"
}

# ---- Safyre OS identity (the Mac only) --------------------------------------

# On a Mac that already runs without Plasma on Asahi's plain identity (-basic),
# swaps it for Safyre's, which names the system Safyre OS. dnf never makes this
# move on its own: the two come from different vendors. Changes nothing when
# Safyre's identity is not built for this Asahi release yet.
safyre_adopt_identity() {
  local vr to_vr
  SAFYRE_STEP=
  [ "$1" = asahi ] || return 0
  [ "$(safyre_plasma_edition)" = basic ] || return 0
  [ -z "$(safyre_installed_from "$SAFYRE_DATA_DIR/plasma-remove.list")" ] || return 0
  vr=$(safyre_release_vr) || return 1
  if ! to_vr=$(safyre_identity_safyre_vr "$vr"); then
    safyre_log "Safyre's identity is not built for $vr yet; the system keeps its Asahi name"
    return 0
  fi
  safyre_step identity
  safyre_swap_identity "$SAFYRE_IDENTITY_BASIC" "$SAFYRE_IDENTITY_SAFYRE" "$to_vr" || return 1
  safyre_log "the system is now named Safyre OS (boot menu too)"
}

# Uninstall: if Safyre's identity is installed (only ever on the Mac), swaps it
# back for Asahi's -basic at the installed release; platform detection is not
# consulted. Restoring Plasma then swaps -basic for the KDE one.
safyre_restore_identity() {
  rpm -q --quiet "$SAFYRE_IDENTITY_SAFYRE" || return 0
  safyre_step restore_identity
  safyre_swap_identity "$SAFYRE_IDENTITY_SAFYRE" "$SAFYRE_IDENTITY_BASIC" "$(safyre_release_vr)" || return 1
  safyre_log "the system name is Asahi's again"
}
