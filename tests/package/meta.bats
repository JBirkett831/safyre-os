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
