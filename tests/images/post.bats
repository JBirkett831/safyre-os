#!/usr/bin/env bats
# images/root/usr/libexec/safyre-install-post: the kickstart's %post body.
# Files live in a fake root; dnf and systemctl are stubs, so nothing real runs.

setup() {
  load ../helpers/stubs
  stubs_init
  POST="$BATS_TEST_DIRNAME/../../images/root/usr/libexec/safyre-install-post"
  export SAFYRE_POST_ROOT="$BATS_TEST_TMPDIR/root"
  R=$SAFYRE_POST_ROOT
  mkdir -p "$R/etc/polkit-1/rules.d" "$R/etc/xdg/autostart" "$R/etc/sysconfig" \
    "$R/usr/libexec/livesys/sessions.d" "$R/usr/local/share/applications" \
    "$R/root" "$R/var/log/anaconda" "$R/var/lib/flatpak/repo" "$R/etc/flatpak/remotes.d" \
    "$R/etc/systemd/system/sysinit.target.wants" "$R/etc/systemd/system/multi-user.target.wants"
  : >"$R/etc/polkit-1/rules.d/49-safyre-live-install.rules"
  : >"$R/etc/xdg/autostart/safyre-install.desktop"
  : >"$R/etc/xdg/mimeapps.list"
  : >"$R/etc/sysconfig/livesys"
  : >"$R/usr/libexec/livesys/sessions.d/livesys-safyre"
  : >"$R/usr/local/share/applications/kitty.desktop"
  : >"$R/root/anaconda-ks.cfg"
  : >"$R/etc/flatpak/remotes.d/fedora.flatpakrepo"
  # What images/config.sh enabled and masked for the live session.
  ln -s /usr/lib/systemd/system/livesys.service "$R/etc/systemd/system/sysinit.target.wants/livesys.service"
  ln -s /usr/lib/systemd/system/livesys-late.service "$R/etc/systemd/system/multi-user.target.wants/livesys-late.service"
  ln -s /dev/null "$R/etc/systemd/system/flatpak-add-fedora-repos.service"
  ln -s /usr/lib/systemd/system/greetd.service "$R/etc/systemd/system/multi-user.target.wants/greetd.service"
  mkdir -p "$R/usr/libexec"
  cp "$POST" "$R/usr/libexec/safyre-install-post"
  printf 'root:x:0:0:root:/root:/bin/bash\nnobody:x:65534:65534:Kernel Overflow User:/:/sbin/nologin\ngreetd:x:975:975::/var/lib/greetd:/sbin/nologin\n' >"$R/etc/passwd"
  # rpm and dnf share a list of installed packages: dnf remove drops its args.
  INSTALLED="$BATS_TEST_TMPDIR/installed"
  export INSTALLED
  printf '%s\n' safyre-install anaconda anaconda-core anaconda-tui livesys-scripts flatpak greetd >"$INSTALLED"
  stub_script rpm 'cat "$INSTALLED"'
  stub_script dnf 'for a in "$@"; do sed -i "/^$a\$/d" "$INSTALLED"; done'
  stub systemctl 0
}

@test "removes live-only files" {
  run "$POST"
  [ "$status" -eq 0 ]
  for f in etc/polkit-1/rules.d/49-safyre-live-install.rules \
    etc/xdg/autostart/safyre-install.desktop etc/sysconfig/livesys \
    usr/libexec/livesys/sessions.d/livesys-safyre root/anaconda-ks.cfg \
    var/log/anaconda var/lib/flatpak etc/flatpak/remotes.d/fedora.flatpakrepo \
    etc/systemd/system/sysinit.target.wants/livesys.service \
    etc/systemd/system/multi-user.target.wants/livesys-late.service \
    etc/systemd/system/flatpak-add-fedora-repos.service usr/libexec/safyre-install-post; do
    [ ! -e "$R/$f" ] && [ ! -L "$R/$f" ] || { echo "still there: $f" >&2; return 1; }
  done
  # Other services' links stay.
  [ -L "$R/etc/systemd/system/multi-user.target.wants/greetd.service" ]
}

@test "removes the installer, then Flatpak, offline" {
  run "$POST"
  [ "$status" -eq 0 ]
  d="dnf -y --disablerepo=* --setopt=clean_requirements_on_remove=True remove"
  assert_called "$d anaconda anaconda-core anaconda-tui livesys-scripts safyre-install"
  assert_called "$d flatpak"
  assert_call_order "$d anaconda" "$d flatpak"
  [ "$(cat "$INSTALLED")" = greetd ]
}

@test "packages that are not installed are not passed to dnf" {
  printf '%s\n' anaconda-core greetd >"$INSTALLED"
  run "$POST"
  [ "$status" -eq 0 ]
  assert_called "dnf -y --disablerepo=* --setopt=clean_requirements_on_remove=True remove anaconda-core"
  refute_called "dnf -y --disablerepo=* --setopt=clean_requirements_on_remove=True remove flatpak"
  ! grep -E 'livesys|safyre-install|flatpak' "$STUB_LOG" | grep -q '^dnf'
}

@test "nothing to remove means no dnf call at all" {
  echo greetd >"$INSTALLED"
  run "$POST"
  [ "$status" -eq 0 ]
  refute_called dnf
}

@test "fails if dnf fails" {
  stub dnf 1
  run "$POST"
  [ "$status" -ne 0 ]
  [ -e "$R/usr/libexec/safyre-install-post" ]
}

@test "fails if a package is still installed after removal" {
  stub dnf 0
  run "$POST"
  [ "$status" -ne 0 ]
  [[ "$output" == *"still installed"* ]]
  [[ "$output" == *anaconda-core* ]]
}

@test "keeps kitty hidden and the SafNet defaults" {
  run "$POST"
  [ "$status" -eq 0 ]
  [ -e "$R/usr/local/share/applications/kitty.desktop" ]
  [ -e "$R/etc/xdg/mimeapps.list" ]
}

@test "enables greetd and setup socket and boots to the desktop" {
  run "$POST"
  [ "$status" -eq 0 ]
  assert_called "systemctl enable greetd.service safyre-setup.socket"
  assert_called "systemctl set-default graphical.target"
}

@test "fails if a person account exists" {
  echo 'liveuser:x:1000:1000::/home/liveuser:/bin/bash' >>"$R/etc/passwd"
  run "$POST"
  [ "$status" -ne 0 ]
  [[ "$output" == *liveuser* ]]
  # it did not remove itself: the failure stays inspectable
  [ -e "$R/usr/libexec/safyre-install-post" ]
}

@test "accounts just below 1000 and above 59999 are not people" {
  echo 'sys:x:999:999::/:/sbin/nologin' >>"$R/etc/passwd"
  run "$POST"
  [ "$status" -eq 0 ]
}

@test "a missing live file is fine (run twice)" {
  run "$POST"
  [ "$status" -eq 0 ]
  cp "$BATS_TEST_DIRNAME/../../images/root/usr/libexec/safyre-install-post" "$R/usr/libexec/"
  run "$POST"
  [ "$status" -eq 0 ]
}
