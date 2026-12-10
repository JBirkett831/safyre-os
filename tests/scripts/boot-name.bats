#!/usr/bin/env bats
# safyre-boot-name: boot menu says Safyre OS instead of Asahi's name.

SRC="$BATS_TEST_DIRNAME/../../packages/safyre-release-identity/safyre-boot-name.in"
UP_NAME="Fedora Linux Asahi Remix"
UP_VER="45 (Forty Five Prerelease)"
KV="7.3.4-401.asahi.fc45.aarch64+16k"

setup() {
  # Substituted as fetch-sources.sh does.
  sed -e "s|@UPSTREAM_NAME@|$UP_NAME|" -e "s|@UPSTREAM_VERSION@|$UP_VER|" "$SRC" \
    >"$BATS_TEST_TMPDIR/safyre-boot-name"
  chmod +x "$BATS_TEST_TMPDIR/safyre-boot-name"
  export SAFYRE_BOOT_ROOT="$BATS_TEST_TMPDIR/root"
  E="$SAFYRE_BOOT_ROOT/boot/loader/entries"
  mkdir -p "$E" "$SAFYRE_BOOT_ROOT/etc/default"
  printf 'GRUB_TIMEOUT=5\nGRUB_DISTRIBUTOR="%s"\nGRUB_CMDLINE_LINUX="quiet"\n' "$UP_NAME" \
    >"$SAFYRE_BOOT_ROOT/etc/default/grub"
  mk() { # file title
    printf 'title %s\nversion %s\nlinux /vmlinuz-%s\noptions root=UUID=x ro\n' "$2" "$KV" "$KV" >"$E/$1"
  }
  mk normal.conf "$UP_NAME ($KV) $UP_VER"
  mk rescue.conf "$UP_NAME (0-rescue-abc123) $UP_VER"
  mk done.conf "Safyre OS (7.2.0-1.asahi.fc45.aarch64+16k)"
  mk other.conf "Something Else"
  BN="$BATS_TEST_TMPDIR/safyre-boot-name"
}

snap() { (cd "$SAFYRE_BOOT_ROOT" && find . -type f | sort | xargs cat); }

@test "set renames Fedora titles" {
  run "$BN" set
  [ "$status" -eq 0 ]
  [ "$(head -n1 "$E/normal.conf")" = "title Safyre OS ($KV)" ]
}

@test "set keeps rescue entry bootable" {
  cp "$E/rescue.conf" "$BATS_TEST_TMPDIR/before"
  "$BN" set
  head -n1 "$E/rescue.conf" | grep -q '^title Safyre OS (0-rescue-'
  diff <(tail -n +2 "$BATS_TEST_TMPDIR/before") <(tail -n +2 "$E/rescue.conf")
}

@test "set is idempotent" {
  "$BN" set
  a=$(snap)
  "$BN" set
  [ "$a" = "$(snap)" ]
}

@test "set leaves other titles alone" {
  cp "$E/other.conf" "$BATS_TEST_TMPDIR/o"
  "$BN" set
  cmp "$E/other.conf" "$BATS_TEST_TMPDIR/o"
}

@test "set updates GRUB_DISTRIBUTOR" {
  "$BN" set
  grep -qxF 'GRUB_DISTRIBUTOR="Safyre OS"' "$SAFYRE_BOOT_ROOT/etc/default/grub"
  grep -qxF 'GRUB_TIMEOUT=5' "$SAFYRE_BOOT_ROOT/etc/default/grub"
}

@test "set with no grub file or entries dir exits 0" {
  export SAFYRE_BOOT_ROOT="$BATS_TEST_TMPDIR/empty"
  mkdir -p "$SAFYRE_BOOT_ROOT"
  run "$BN" set
  [ "$status" -eq 0 ]
  run "$BN" restore
  [ "$status" -eq 0 ]
}

@test "restore round-trips Fedora entries and grub" {
  mkdir "$BATS_TEST_TMPDIR/orig"
  cp "$E/normal.conf" "$E/rescue.conf" "$E/other.conf" "$SAFYRE_BOOT_ROOT/etc/default/grub" "$BATS_TEST_TMPDIR/orig/"
  "$BN" set
  "$BN" restore
  cmp "$E/normal.conf" "$BATS_TEST_TMPDIR/orig/normal.conf"
  cmp "$E/rescue.conf" "$BATS_TEST_TMPDIR/orig/rescue.conf"
  cmp "$E/other.conf" "$BATS_TEST_TMPDIR/orig/other.conf"
  cmp "$SAFYRE_BOOT_ROOT/etc/default/grub" "$BATS_TEST_TMPDIR/orig/grub"
}

@test "restore renames the already-Safyre entry too" {
  "$BN" restore
  [ "$(head -n1 "$E/done.conf")" = "title $UP_NAME (7.2.0-1.asahi.fc45.aarch64+16k) $UP_VER" ]
}

@test "unknown action exits 0 with a message" {
  run "$BN" bogus
  [ "$status" -eq 0 ]
}
