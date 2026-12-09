#!/usr/bin/env bats
# safyre-desktop: the meta-package that pulls in all of Safyre.

@test "meta pulls all safyre packages" {
  run rpm -qR safyre-desktop
  for p in safyre-branding safyre-plymouth-theme safyre-theme safyre-session safyre-greeter; do
    [[ "$output" == *"$p"* ]] || { echo "missing: $p"; false; }
  done
}

@test "meta pulls the default Fedora apps" {
  run rpm -qR safyre-desktop
  for p in kitty blender firefox; do
    [[ "$output" == *"$p"* ]] || { echo "missing: $p"; false; }
  done
}

@test "dnf can install it" {
  run dnf -y -q install safyre-desktop
  echo "$output"
  [ "$status" -eq 0 ]
  rpm -q safyre-desktop kitty blender firefox
}

@test "a preset keeps greetd on and Plasma Login Manager off" {
  f=/usr/lib/systemd/system-preset/70-safyre.preset
  rpm -qf "$f" | grep -q '^safyre-desktop-'
  grep -qx 'enable greetd.service' "$f"
  grep -qx 'disable plasmalogin.service' "$f"
  systemctl preset greetd.service
  run systemctl is-enabled greetd.service
  systemctl disable greetd.service   # leave the container as greeter.bats expects
  [ "$output" = enabled ]
}

@test "dnf refuses to remove Safyre by accident" {
  [ "$(sort /etc/dnf/protected.d/safyre.conf)" = "$(printf '%s\n' meniscus regreet safyre-desktop)" ]
  run dnf --assumeno remove meniscus
  [[ "$output" == *protected* ]]
}
