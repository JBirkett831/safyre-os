#!/usr/bin/env bats
# safyre-theme: session-scoped monochrome theme settings.

setup() {
  load ../helpers/package
}

@test "env file has exactly the five keys" {
  run bash -c "grep -v '^#' /usr/share/safyre/session.env | grep . | cut -d= -f1 | sort | tr '\n' ' '"
  [ "$output" = "DCONF_PROFILE QT_QPA_PLATFORMTHEME XCURSOR_SIZE XCURSOR_THEME XDG_CONFIG_DIRS " ]
}

@test "env file puts Safyre's xdg folder first" {
  grep -qx 'XDG_CONFIG_DIRS=/usr/share/safyre/xdg:/etc/xdg' /usr/share/safyre/session.env
}

@test "gtk settings exist for GTK 3 and 4" {
  grep -q '^gtk-icon-theme-name=Adwaita' /usr/share/safyre/xdg/gtk-3.0/settings.ini
  grep -q '^gtk-icon-theme-name=Adwaita' /usr/share/safyre/xdg/gtk-4.0/settings.ini
}

@test "safyre dconf db compiled" {
  [ -f /etc/dconf/db/safyre ]
}

@test "dconf profile reads accent" {
  run env DCONF_PROFILE=safyre dconf read /org/gnome/desktop/interface/accent-color
  [ "$output" = "'slate'" ]
}

@test "dconf profile reads fonts" {
  run env DCONF_PROFILE=safyre dconf read /org/gnome/desktop/interface/font-name
  [ "$output" = "'IBM Plex Serif 11'" ]
  run env DCONF_PROFILE=safyre dconf read /org/gnome/desktop/interface/monospace-font-name
  [ "$output" = "'IBM Plex Mono 11'" ]
}

@test "default dconf profile is unaffected" {
  run dconf read /org/gnome/desktop/interface/accent-color
  [ "$output" != "'slate'" ]
}

@test "nothing under /home or /root" {
  run bash -c "rpm -ql safyre-theme | grep -E '^/(home|root)'"
  [ -z "$output" ]
}

@test "no file owned by another package" {
  assert_only_owned_by safyre-theme
}
