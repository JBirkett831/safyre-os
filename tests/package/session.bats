#!/usr/bin/env bats
# safyre-session: the Safyre wayland sessions (meniscus, and niri as fallback).

setup() {
  load ../helpers/package
}

@test "niri config validates" {
  run niri validate -c /usr/share/safyre/niri/config.kdl
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "fuzzel config is accepted" {
  run fuzzel --check-config --config /usr/share/safyre/fuzzel/fuzzel.ini
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "desktop file valid" {
  # desktop-file-validate does not know DesktopNames (a key login managers use);
  # any other message is a failure.
  run bash -c "desktop-file-validate /usr/share/wayland-sessions/safyre.desktop 2>&1 | grep -v 'key \"DesktopNames\"'"
  [ -z "$output" ]
  grep -qx 'Name=Safyre' /usr/share/wayland-sessions/safyre.desktop
  grep -qx 'Exec=/usr/bin/safyre-session' /usr/share/wayland-sessions/safyre.desktop
  grep -qx 'DesktopNames=meniscus' /usr/share/wayland-sessions/safyre.desktop
}

@test "no bar spawned" {
  run bash -c "grep -E '^[[:space:]]*spawn-at-startup' /usr/share/safyre/niri/config.kdl | grep -Ei 'waybar|bar'"
  [ -z "$output" ]
}

@test "wallpaper and notifications start with the session" {
  grep -q 'spawn-at-startup "swaybg" "-i" "/usr/share/safyre/wallpaper.png"' /usr/share/safyre/niri/config.kdl
  grep -q 'spawn-at-startup "mako" "-c" "/usr/share/safyre/mako/config"' /usr/share/safyre/niri/config.kdl
}

@test "a polkit agent starts with the session (pkexec asks for the password)" {
  grep -q 'spawn-at-startup "/usr/libexec/safyre-polkit-agent"' /usr/share/safyre/niri/config.kdl
  run grep -q 'polkit-kde' /usr/share/safyre/niri/config.kdl
  [ "$status" -eq 1 ]
  requires=$(rpm -q --requires safyre-session)
  run grep -qx polkit-kde <<<"$requires"
  [ "$status" -eq 1 ]
  grep -q '^safyre-settings >= 0.1.0-0.4' <<<"$requires"
  [ -x /usr/libexec/safyre-polkit-agent ]
}

@test "the geoclue demo agent doesn't start under meniscus" {
  f='/usr/lib/systemd/user/app-geoclue\x2ddemo\x2dagent@autostart.service.d/safyre.conf'
  grep -qx 'ConditionEnvironment=!XDG_CURRENT_DESKTOP=meniscus' "$f"
}

@test "the login-unlocked keyring reaches apps under meniscus" {
  f='/usr/lib/systemd/user/app-gnome\x2dkeyring\x2dsecrets@autostart.service.d/safyre.conf'
  grep -qx 'ExecCondition=' "$f"
  grep -qx 'ExecCondition=/usr/lib/systemd/systemd-xdg-autostart-condition "meniscus:niri" ""' "$f"
}

@test "what Safyre uses can't be swept away as unused" {
  for r in ppd-service qt6-qtwayland xdg-user-dirs; do
    rpm -q --requires safyre-session | grep -qx "$r" || { echo "missing $r"; false; }
  done
}

@test "wrapper is installed and executable" {
  [ -x /usr/bin/safyre-session ]
}

@test "no file owned by another package" {
  assert_only_owned_by safyre-session
}

@test "Safyre (Niri) is offered as the fallback, and the preview session is gone" {
  run bash -c "desktop-file-validate /usr/share/wayland-sessions/safyre-niri.desktop 2>&1 | grep -v 'key \"DesktopNames\"'"
  [ -z "$output" ]
  grep -qx 'Name=Safyre (Niri)' /usr/share/wayland-sessions/safyre-niri.desktop
  grep -qx 'Exec=/usr/bin/safyre-session --niri' /usr/share/wayland-sessions/safyre-niri.desktop
  grep -qx 'DesktopNames=niri' /usr/share/wayland-sessions/safyre-niri.desktop
  [ ! -e /usr/share/wayland-sessions/safyre-meniscus.desktop ]
}

@test "the Touch Bar shows the media buttons by default" {
  grep -qx 'MediaLayerDefault = true' /etc/tiny-dfr/config.toml
  rpm -q --requires safyre-session | grep -qx playerctl
}

@test "under meniscus, Open/Save pickers go to Safyre Files and screen sharing to wlr" {
  conf=/usr/share/xdg-desktop-portal/meniscus-portals.conf
  grep -qx '\[preferred\]' "$conf"
  grep -qx 'org.freedesktop.impl.portal.FileChooser=safyre;gtk;' "$conf"
  grep -qx 'org.freedesktop.impl.portal.ScreenCast=wlr;' "$conf"
  grep -qx 'default=gtk;' "$conf"
}

@test "screen sharing under meniscus picks the screen in fuzzel" {
  conf=/etc/xdg/xdg-desktop-portal-wlr/meniscus
  grep -qx '\[screencast\]' "$conf"
  grep -qx 'chooser_type=dmenu' "$conf"
  grep -q '^chooser_cmd=fuzzel --dmenu ' "$conf"
  rpm -q --requires safyre-session | grep -qx fuzzel
}

@test "saved passwords work: gnome-keyring is installed and greetd's login unlocks it" {
  rpm -q --requires safyre-session | grep -qx gnome-keyring
  rpm -q --requires safyre-session | grep -qx gnome-keyring-pam
  [ -f /usr/lib64/security/pam_gnome_keyring.so ] || [ -f /usr/lib/security/pam_gnome_keyring.so ]
  grep -Eq '^-?auth +optional +pam_gnome_keyring\.so' /usr/lib/pam.d/greetd
  grep -Eq '^-?session +optional +pam_gnome_keyring\.so +auto_start' /usr/lib/pam.d/greetd
  [ -f /usr/share/dbus-1/services/org.freedesktop.secrets.service ]
}

@test "Touch Bar has a screenshot button" {
  python3 - <<'PY'
import tomllib
c = tomllib.load(open("/etc/tiny-dfr/config.toml", "rb"))
keys = [(k["Icon"], k["Action"]) for k in c["MediaLayerKeys"]]
stock = [("brightness_low","BrightnessDown"),("brightness_high","BrightnessUp"),
 ("mic_off","MicMute"),("search","Search"),("backlight_low","IllumDown"),
 ("backlight_high","IllumUp"),("fast_rewind","PreviousSong"),("play_pause","PlayPause"),
 ("fast_forward","NextSong"),("volume_off","Mute"),("volume_down","VolumeDown"),
 ("volume_up","VolumeUp")]
i = keys.index(("search","Search"))
assert keys[i+1] == ("screenshot","Sysrq"), keys
del keys[i+1]
assert keys == stock, keys
PY
  xmllint --noout /usr/share/tiny-dfr/screenshot.svg
}
