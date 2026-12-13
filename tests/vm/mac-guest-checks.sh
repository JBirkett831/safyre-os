#!/usr/bin/env bash
# mac-guest-checks.sh: runs INSIDE the Mac image under test (second boot), from
# the root debug shell on tty9 (tests/vm/mac-check.sh types "bash /dev/disk/by-id/virtio-machk").
# mac-check.sh prepends "BUILD_FSID=<uuid>" and "ROOT_PART_BYTES=<n>" lines and
# delivers this file as a tiny raw disk (serial machk) that bash reads.
# Results go to /dev/console as lines "@@MC PASS|FAIL|INFO ..." and a last
# "@@MC END fails=N". The harness powers the VM off afterwards.
# shellcheck disable=SC2329,SC2016
set -uo pipefail
exec >/dev/console 2>&1
fails=0
say() { printf '@@MC %s\n' "$*"; }
pass() { say "PASS  $*"; }
fail() { say "FAIL  $*"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@"; then pass "$what"; else fail "$what"; fi; }
not() { ! "$@"; }
wait_for() { local n=$1; shift; for _ in $(seq "$n"); do "$@" && return 0; sleep 1; done; return 1; }

# Failed units / error-level journal lines that are expected in a VM, and why.
# Keep this list short and every entry justified (tests/vm/README.md).
#  - Missing asahi,efi-system-partition: m1n1/U-Boot sets that EFI variable on
#    a real Mac; a VM has no m1n1, so firmware is not loaded from the ESP.
#  - Read-only file system presets: the initrd runs "systemctl preset-all"
#    on a read-only /etc (initrd only; not in the real root's journal).
allow_err='asahi,efi-system-partition|Failed to preset all unit.*Read-only file system'
allow_failed='^$'

# The real root is up and greetd was started by the normal boot; this just
# makes sure (idempotent).
systemctl start graphical.target
wait_for 120 systemctl -q is-active greetd.service

new=$(findmnt -no UUID / 2>/dev/null)
check "second boot: root mounted by the new UUID ($new), not the build UUID" \
  bash -c '[ -n "$1" ] && [ "$1" != "$2" ]' _ "$new" "$BUILD_FSID"
check "/home mounted from the same (new) UUID" \
  bash -c '[ "$(findmnt -no UUID /home)" = "$1" ]' _ "$new"
check "kernel uses 16k pages" test "$(getconf PAGESIZE)" = 16384
check "/boot and /boot/efi mounted" bash -c 'findmnt -n /boot && findmnt -n /boot/efi' >/dev/null

# Nothing may still name the build UUID (the files safyre-root-uuid rewrites).
left=$(grep -rIl --exclude-dir=lost+found "$BUILD_FSID" /etc /boot 2>/dev/null | tr '\n' ' ')
check "no file in /etc or /boot still names the build UUID (${left:-none})" test -z "$left"
check "/etc/fstab names the new UUID" grep -q "UUID=$new" /etc/fstab
check "/etc/kernel/cmdline names the new UUID" grep -q "root=UUID=$new" /etc/kernel/cmdline
check "BLS entry names the new UUID" bash -c 'grep -q "root=UUID=$1" /boot/loader/entries/*.conf' _ "$new"

# Root file system fills the grown partition.
tb=$(btrfs inspect-internal dump-super "$(findmnt -no SOURCE / | sed 's/\[.*//')" 2>/dev/null | awk '$1 == "total_bytes" { print $2 }')
say "INFO  root total_bytes=$tb partition=$ROOT_PART_BYTES"
check "root total_bytes within 1% of the partition" \
  bash -c '[ -n "$1" ] && [ "$1" -le "$2" ] && [ "$1" -ge $(( $2 * 99 / 100 )) ]' _ "$tb" "$ROOT_PART_BYTES"

# Identity: no people, root locked.
check "no people accounts (uid >= 1000)" bash -c '! awk -F: "\$3 >= 1000 && \$3 < 65000" /etc/passwd | grep -q .'
check "root account locked" bash -c 'passwd -S root | awk "{ exit !(\$2 == \"L\" || \$2 == \"LK\") }"'

# Keyboard: US for the console and for X11/Wayland.
check "console keymap is us (/etc/vconsole.conf)" grep -qE '^KEYMAP=("?)us\1$' /etc/vconsole.conf
lc=$(localectl status 2>&1)
say "INFO  localectl: $(tr '\n' '|' <<<"$lc")"
check "X11 layout is us (localectl)" bash -c 'grep -Eq "X11 Layout: us($|,)" <<<"$1"' _ "$lc"

# greetd launches the Safyre greeter (the setup drop), and setup is reachable.
check "greetd.service active" systemctl -q is-active greetd.service
check "safyre-greeter is running" wait_for 60 pgrep -f safyre-greeter
check "safyre-setup.socket listening" systemctl -q is-active safyre-setup.socket
check "graphical.target reached" systemctl -q is-active graphical.target
# The finish step is a no-op on this boot (already rewritten on boot 1).
check "safyre-root-uuid.service did not fail" bash -c '! systemctl -q is-failed safyre-root-uuid.service'

sleep 5
failed=$(systemctl --failed --no-legend --plain | awk '{ print $1 }' | grep -Ev "$allow_failed" | tr '\n' ' ')
check "no failed units outside the allow-list (${failed:-none})" test -z "$failed"
errs=$(journalctl -b -p err --no-pager -o cat 2>/dev/null | grep -Ev "$allow_err" | sort -u)
say "INFO  journal err-level lines not on the allow-list: $(printf '%s' "$errs" | grep -c . || true)"
while IFS= read -r l; do [ -n "$l" ] && say "INFO    $l"; done <<<"$errs"
check "no unexpected error-level journal lines" test -z "$errs"

say "END fails=$fails"
