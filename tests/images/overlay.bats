#!/usr/bin/env bats
# images/root/: the live-only overlay (polkit rule, autostart) and the files
# installed systems keep (SafNet defaults, hidden kitty).

setup() {
  O="$BATS_TEST_DIRNAME/../../images/root"
}

@test "polkit rule allows only liveuser, only org.safyre.install, only the pinned command" {
  f=$O/etc/polkit-1/rules.d/49-safyre-live-install.rules
  grep -q 'action.id == "org.safyre.install"' "$f"
  grep -q 'subject.user == "liveuser"' "$f"
  grep -q 'action.lookup("command_line") == "/usr/libexec/safyre-install-helper"' "$f"
  grep -q 'polkit.Result.YES' "$f"
  [ "$(grep -c polkit.Result "$f")" -eq 1 ]
}

@test "the Install drop opens once, after 2 seconds" {
  f=$O/etc/xdg/autostart/safyre-install.desktop
  grep -qx 'Exec=safyre-install' "$f"
  grep -qx 'X-GNOME-Autostart-Delay=2' "$f"
}

@test "kitty is hidden" {
  f=$O/usr/local/share/applications/kitty.desktop
  grep -qx 'NoDisplay=true' "$f"
  grep -qx 'Exec=kitty' "$f"
}

@test "SafNet is the default for web links and pages" {
  f=$O/etc/xdg/mimeapps.list
  grep -qx '\[Default Applications\]' "$f"
  for t in x-scheme-handler/http x-scheme-handler/https text/html; do
    grep -qx "$t=safnet.desktop" "$f"
  done
}

@test "mac config.sh overrides the Asahi Steam COPR repo to enabled=0" {
  awk '/^\[copr:copr.fedorainfracloud.org:group_asahi:steam\]$/ {s=1; next} s && /^enabled=0$/ {ok=1} /^\[/ {s=0} END {exit !ok}' \
    "$BATS_TEST_DIRNAME/../../images/mac/config.sh"
}
