#!/usr/bin/env bash
# Turns Asahi's os-release into Safyre's: the visible name and links change,
# hidden fields (ID, VERSION_ID, CPE_NAME, ...) and unknown new fields pass
# through, VERSION and VERSION_CODENAME are dropped.
#
# Usage: make-os-release.sh <upstream-os-release>   (result on stdout)
set -euo pipefail

src=${1:?usage: make-os-release.sh <upstream-os-release>}
url=https://github.com/JBirkett831/safyre-os

awk -v url="$url" '
BEGIN {
  r["NAME"] = "\"Safyre OS\""
  r["PRETTY_NAME"] = "\"Safyre OS\""
  r["LOGO"] = "safyre-logo-icon"
  r["DEFAULT_HOSTNAME"] = "\"safyre\""
  r["ANSI_COLOR"] = "\"0;38;2;255;255;255\""
  r["HOME_URL"] = "\"" url "\""
  r["DOCUMENTATION_URL"] = "\"" url "\""
  r["SUPPORT_URL"] = "\"" url "\""
  r["BUG_REPORT_URL"] = "\"" url "/issues\""
}
{
  key = $0
  sub(/=.*/, "", key)
  if (key == "VERSION" || key == "VERSION_CODENAME") next
  if (key in r) print key "=" r[key]; else print
}' "$src"
