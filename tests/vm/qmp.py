#!/usr/bin/env python3
"""qmp.py: talk to a QEMU VM over its QMP socket (tests/vm harness).

Usage: qmp.py SOCKET COMMAND [ARGS]

  shot OUT.png      screenshot of the VM's display (PNG)
  dump OUT.ppm      the same as a raw PPM (for screen.py)
  key KEY...        press keys, e.g. ctrl+alt+f9 ret (QEMU qcode names)
  type TEXT         type text (US layout; letters, digits, common symbols)
  click X Y [W H]   left-click at X,Y on a W x H screen (default 1280 x 800)
  powerdown         ACPI power button
  quit              stop QEMU at once
  status            print the run state (running, shutdown, ...)

Exits 0 on success, 1 if QEMU returned an error, 2 on bad usage.
"""
import json
import os
import socket
import subprocess
import sys
import time

# Characters that are not their own qcode (US layout).
SYMBOLS = {
    " ": "spc", "\n": "ret", "\t": "tab", ".": "dot", ",": "comma",
    "/": "slash", "-": "minus", "=": "equal", ";": "semicolon",
    "'": "apostrophe", "`": "grave_accent", "[": "bracket_left",
    "]": "bracket_right", "\\": "backslash",
    "_": "shift+minus", "+": "shift+equal", ":": "shift+semicolon",
    '"': "shift+apostrophe", "~": "shift+grave_accent",
    "{": "shift+bracket_left", "}": "shift+bracket_right",
    "|": "shift+backslash", "<": "shift+comma", ">": "shift+dot",
    "?": "shift+slash", "!": "shift+1", "@": "shift+2", "#": "shift+3",
    "$": "shift+4", "%": "shift+5", "^": "shift+6", "&": "shift+7",
    "*": "shift+8", "(": "shift+9", ")": "shift+0",
}


class Qmp:
    def __init__(self, path, timeout=30):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(timeout)
        self.sock.connect(path)
        self.f = self.sock.makefile("rw")
        json.loads(self.f.readline())  # greeting
        self.cmd("qmp_capabilities")

    def cmd(self, name, **args):
        msg = {"execute": name}
        if args:
            msg["arguments"] = args
        self.f.write(json.dumps(msg) + "\n")
        self.f.flush()
        while True:  # skip events
            r = json.loads(self.f.readline())
            if "return" in r:
                return r["return"]
            if "error" in r:
                raise RuntimeError("%s: %s" % (name, r["error"].get("desc", r["error"])))

    def keys(self, combo):
        keys = [{"type": "qcode", "data": k} for k in combo.split("+")]
        self.cmd("send-key", keys=keys)
        time.sleep(0.05)


def char_combo(ch):
    if ch in SYMBOLS:
        return SYMBOLS[ch]
    if ch.isascii() and ch.isalpha():
        return ("shift+" + ch.lower()) if ch.isupper() else ch
    if ch.isascii() and ch.isdigit():
        return ch
    raise ValueError("can't type %r" % ch)


def screenshot(q, out):
    out = os.path.abspath(out)
    try:
        q.cmd("screendump", filename=out, format="png")  # QEMU >= 7.1
    except RuntimeError:
        ppm = out + ".ppm"
        q.cmd("screendump", filename=ppm)
        subprocess.run(["magick", ppm, out], check=True)
        os.unlink(ppm)


def main(argv):
    if len(argv) < 3:
        sys.stderr.write(__doc__)
        return 2
    path, op, args = argv[1], argv[2], argv[3:]
    q = Qmp(path)
    if op == "shot" and len(args) == 1:
        screenshot(q, args[0])
    elif op == "dump" and len(args) == 1:
        q.cmd("screendump", filename=os.path.abspath(args[0]))
    elif op == "key" and args:
        for combo in args:
            q.keys(combo)
    elif op == "type" and len(args) == 1:
        for ch in args[0]:
            q.keys(char_combo(ch))
    elif op == "click" and len(args) in (2, 4):
        x, y = int(args[0]), int(args[1])
        w, h = (int(args[2]), int(args[3])) if len(args) == 4 else (1280, 800)
        pos = [{"type": "abs", "data": {"axis": "x", "value": x * 32767 // w}},
               {"type": "abs", "data": {"axis": "y", "value": y * 32767 // h}}]
        q.cmd("input-send-event", events=pos)
        time.sleep(0.3)
        for down in (True, False):
            q.cmd("input-send-event",
                  events=[{"type": "btn", "data": {"down": down, "button": "left"}}])
            time.sleep(0.1)
    elif op == "powerdown" and not args:
        q.cmd("system_powerdown")
    elif op == "quit" and not args:
        q.cmd("quit")
    elif op == "status" and not args:
        print(q.cmd("query-status")["status"])
    else:
        sys.stderr.write(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except (OSError, RuntimeError, ValueError) as e:
        sys.stderr.write("qmp.py: %s\n" % e)
        sys.exit(1)
