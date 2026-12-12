#!/usr/bin/env python3
"""screen.py FILE.ppm: what a VM screen dump shows (tests/vm harness).

Prints one word:
  menu  GRUB's text menu: mostly black, with a grey line or bar across the
        screen (the menu box and the highlighted entry)
  lit   mostly light: a desktop (the live session's drop)
  dark  anything else: blank, firmware text, the boot splash

FILE is a binary PPM (P6), as QEMU's screendump writes it.
"""
import re
import sys


def classify(width, height, data):
    step = 2  # every other pixel is plenty, and twice as fast
    dark = seen = bars = 0
    for y in range(height):
        row = data[y * width * 3:(y + 1) * width * 3]
        r, g, b = row[0::3 * step], row[1::3 * step], row[2::3 * step]
        greys = {}
        for pr, pg, pb in zip(r, g, b):
            if pr < 40 and pg < 40 and pb < 40:
                dark += 1
            elif pr == pg == pb and 90 <= pr <= 235:
                greys[pr] = greys.get(pr, 0) + 1
        seen += len(r)
        if greys and max(greys.values()) >= 0.6 * len(r):
            bars += 1
    dark = dark / max(seen, 1)
    if dark >= 0.8 and bars >= 2:
        return "menu"
    if dark <= 0.3:
        return "lit"
    return "dark"


def read_ppm(path):
    with open(path, "rb") as f:
        blob = f.read()
    head = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", blob)
    if not head:
        raise ValueError("%s: not an 8-bit binary PPM" % path)
    width, height = int(head.group(1)), int(head.group(2))
    data = blob[head.end():head.end() + width * height * 3]
    if len(data) != width * height * 3:
        raise ValueError("%s: short PPM" % path)
    return width, height, data


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.stderr.write(__doc__)
        sys.exit(2)
    try:
        print(classify(*read_ppm(sys.argv[1])))
    except (OSError, ValueError) as e:
        sys.stderr.write("screen.py: %s\n" % e)
        sys.exit(1)
