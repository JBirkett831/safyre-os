# shellcheck shell=bash
# Helpers for tests/package/*.bats (they run inside the test container).

# assert_only_owned_by <package>
# Every file (not directory) the package installs must belong to that package
# alone. This is how we prove Safyre never overwrites a Fedora file.
assert_only_owned_by() {
  local pkg=$1 path owners bad=0
  while IFS= read -r path; do
    # Skip folders, and files not on disk (the test container skips docs).
    [ -d "$path" ] && continue
    [ -e "$path" ] || continue
    owners=$(rpm -qf --qf '%{NAME}\n' "$path" | sort -u | tr '\n' ' ')
    if [ "$owners" != "$pkg " ]; then
      echo "$path is owned by: $owners" >&2
      bad=1
    fi
  done < <(rpm -ql "$pkg")
  return "$bad"
}
