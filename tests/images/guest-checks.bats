#!/usr/bin/env bats
# tests/vm/guest-checks.sh: the offline checks of a disk installed from the ISO.
# A fake installed root; rpm, systemctl and dnf5 are stubs.

setup() {
  load ../helpers/stubs
  stubs_init
  CHECKS="$BATS_TEST_DIRNAME/../vm/guest-checks.sh"
  R="$BATS_TEST_TMPDIR/root"
  mkdir -p "$R/etc/systemd/system" "$R/usr/lib" "$R/usr/share/safyre/greetd" \
    "$R/var/log/safyre-greeter/meniscus" "$R/usr/libexec"
  echo 'NAME="Safyre OS"' >"$R/usr/lib/os-release"
  printf 'root:x:0:0:root:/root:/bin/bash\ngreetd:x:975:975::/var/lib/greetd:/sbin/nologin\nnobody:x:65534:65534::/:/sbin/nologin\n' >"$R/etc/passwd"
  printf 'root:!:20000::::::\n' >"$R/etc/shadow"
  ln -s /usr/lib/systemd/system/greetd.service "$R/etc/systemd/system/display-manager.service"
  ln -s ../usr/share/zoneinfo/UTC "$R/etc/localtime"
  echo 'KEYMAP="us"' >"$R/etc/vconsole.conf"
  printf '[default_session]\ncommand = "safyre-greeter"\n' >"$R/usr/share/safyre/greetd/config.toml"
  echo 'INFO meniscus::shell::greeter: nobody to log in yet: first-start setup' \
    >"$R/var/log/safyre-greeter/meniscus/meniscus.log"
  # rpm -q: installed if listed.
  INSTALLED="$BATS_TEST_TMPDIR/installed"
  export INSTALLED
  printf '%s\n' safyre-desktop safyre-greeter meniscus greetd safyre-release-identity-fedora >"$INSTALLED"
  stub_script rpm 'grep -qx "${@: -1}" "$INSTALLED"'
  stub_script systemctl 'case "$*" in *get-default*) echo graphical.target ;; *is-enabled*) echo enabled ;; esac'
  stub dnf5 0 "$(printf 'repo id   repo name\nfedora  Fedora 45\nupdates  Fedora 45 - Updates\ncopr:copr.fedorainfracloud.org:safyre:safyre  Copr repo for safyre')"
}

@test "a clean installed system passes" {
  run "$CHECKS" "$R"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" != *FAIL* ]]
  [ "${lines[-1]}" = "END fails=0" ]
}

@test "liveuser, a person and an unlocked root fail" {
  echo 'liveuser:x:1000:1000::/home/liveuser:/bin/bash' >>"$R/etc/passwd"
  printf 'root::20000::::::\n' >"$R/etc/shadow"
  run "$CHECKS" "$R"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  no people (UID 1000-59999): liveuser"* ]]
  [[ "$output" == *"FAIL  no liveuser"* ]]
  [[ "$output" == *"FAIL  root is locked"* ]]
  [ "${lines[-1]}" = "END fails=3" ]
}

@test "installer leftovers fail" {
  printf '%s\n' anaconda-core flatpak >>"$INSTALLED"
  mkdir -p "$R/etc/xdg/autostart" "$R/usr/libexec/livesys/sessions.d"
  : >"$R/etc/xdg/autostart/safyre-install.desktop"
  : >"$R/usr/libexec/livesys/sessions.d/livesys-safyre"
  : >"$R/usr/libexec/safyre-install-post"
  printf '[initial_session]\nuser = "liveuser"\n' >>"$R/usr/share/safyre/greetd/config.toml"
  run "$CHECKS" "$R"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  not installed: anaconda-core"* ]]
  [[ "$output" == *"FAIL  not installed: flatpak"* ]]
  [[ "$output" == *"FAIL  absent: /etc/xdg/autostart/safyre-install.desktop"* ]]
  [[ "$output" == *"FAIL  absent: /usr/libexec/livesys/sessions.d/livesys-safyre"* ]]
  [[ "$output" == *"FAIL  absent: /usr/libexec/safyre-install-post"* ]]
  [[ "$output" == *"FAIL  greetd config has no live auto-login"* ]]
}

@test "installer logs and kickstarts, livesys links and the flatpak mask fail" {
  mkdir -p "$R/var/log/anaconda" "$R/root" "$R/etc/systemd/system/sysinit.target.wants"
  : >"$R/root/original-ks.cfg"
  ln -s /usr/lib/systemd/system/livesys.service "$R/etc/systemd/system/sysinit.target.wants/livesys.service"
  ln -s /dev/null "$R/etc/systemd/system/flatpak-add-fedora-repos.service"
  run "$CHECKS" "$R"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  absent: /var/log/anaconda"* ]]
  [[ "$output" == *"FAIL  absent: /root/original-ks.cfg"* ]]
  [[ "$output" == *"FAIL  absent: /etc/systemd/system/flatpak-add-fedora-repos.service"* ]]
  [[ "$output" == *"FAIL  no livesys service links: sysinit.target.wants/livesys.service"* ]]
}

@test "an unreadable passwd or a missing greetd config is not a pass" {
  rm "$R/etc/passwd" "$R/usr/share/safyre/greetd/config.toml"
  run "$CHECKS" "$R"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  no people"* ]]
  [[ "$output" == *"FAIL  no liveuser"* ]]
  [[ "$output" == *"FAIL  greetd config has no live auto-login"* ]]
}

@test "--disk: a subvolume that won't mount fails" {
  export GUEST_CHECKS_MNT="$R"
  printf 'UUID=abc / btrfs subvol=root 0 0\nUUID=abc /var btrfs subvol=var 0 0\n' >"$R/etc/fstab"
  stub_script blkid 'case "$*" in *UUID*) echo abc ;; *) echo /dev/vdz3 ;; esac'
  stub_script mount 'case "$*" in *subvol=var*) exit 32 ;; esac'
  run "$CHECKS" --disk /dev/vdz
  [ "$status" -eq 1 ]
  [[ "$output" == *"PASS  mounted /dev/vdz3 (subvol=root)"* ]]
  [[ "$output" == *"FAIL  mount subvol var at /var"* ]]
}

@test "an extra repo, no setup line, no vconsole.conf and a text target fail" {
  stub dnf5 0 "$(printf 'repo id   repo name\nfedora  F\nupdates  U\ncopr:copr.fedorainfracloud.org:safyre:safyre  C\nflathub  Flathub')"
  stub_script systemctl 'case "$*" in *get-default*) echo multi-user.target ;; *is-enabled*) echo disabled ;; esac'
  : >"$R/var/log/safyre-greeter/meniscus/meniscus.log"
  rm "$R/etc/vconsole.conf"
  run "$CHECKS" "$R"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  enabled repos are fedora, updates, Safyre COPR (got: copr:copr.fedorainfracloud.org:safyre:safyre fedora flathub updates)"* ]]
  [[ "$output" == *"FAIL  meniscus greeter log: first-start setup"* ]]
  [[ "$output" == *"FAIL  /etc/vconsole.conf present"* ]]
  [[ "$output" == *"FAIL  greetd.service enabled"* ]]
  [[ "$output" == *"FAIL  safyre-setup.socket enabled"* ]]
  [[ "$output" == *"FAIL  default target is graphical (multi-user.target)"* ]]
}

@test "no root to check fails cleanly" {
  run "$CHECKS" "$BATS_TEST_TMPDIR/nothing"
  [ "$status" -eq 1 ]
  [ "${lines[-1]}" = "END fails=1" ]
}
