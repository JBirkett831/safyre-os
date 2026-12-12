#!/usr/bin/env bats
# tests/vm/screen.py: tells a GRUB menu, a lit desktop and a dark screen apart
# in a QEMU screen dump (iso-check.sh --cdboot has no serial log to go by).

setup() {
  SCREEN="$BATS_TEST_DIRNAME/../vm/screen.py"
}

# ppm NAME KIND: a 320x200 P6 file: black, black with grey menu lines, light, or a splash.
ppm() {
  python3 -I - "$BATS_TEST_TMPDIR/$1.ppm" "$2" <<'PY'
import sys
w, h = 320, 200
black, grey, light, blue = b"\0\0\0", b"\xaa\xaa\xaa", b"\xf6\xf6\xf4", b"\x20\x60\xc0"
rows = []
for y in range(h):
    kind = sys.argv[2]
    if kind == "light":
        row = light * w
    elif kind == "menu" and y in (10, 20, 21, 22, 190):
        row = black * 3 + grey * (w - 6) + black * 3
    elif kind == "splash" and 80 <= y < 120:
        row = black * 140 + blue * 40 + black * (w - 180)
    else:
        row = black * w
    rows.append(row)
open(sys.argv[1], "wb").write(b"P6\n%d %d\n255\n" % (w, h) + b"".join(rows))
PY
  echo "$BATS_TEST_TMPDIR/$1.ppm"
}

@test "GRUB's menu is a menu" {
  run python3 -I "$SCREEN" "$(ppm m menu)"
  [ "$status" -eq 0 ]
  [ "$output" = menu ]
}

@test "a light desktop is lit" {
  run python3 -I "$SCREEN" "$(ppm d light)"
  [ "$output" = lit ]
}

@test "blank and splash screens are dark" {
  run python3 -I "$SCREEN" "$(ppm b black)"
  [ "$output" = dark ]
  run python3 -I "$SCREEN" "$(ppm s splash)"
  [ "$output" = dark ]
}

@test "not a PPM is an error" {
  echo nope >"$BATS_TEST_TMPDIR/x.ppm"
  run python3 -I "$SCREEN" "$BATS_TEST_TMPDIR/x.ppm"
  [ "$status" -eq 1 ]
}
