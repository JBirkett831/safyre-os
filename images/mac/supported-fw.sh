#!/usr/bin/env bash
# supported-fw.sh RELEASE: prints (compact JSON) the `supported_fw` list of
# Fedora Asahi Remix RELEASE's entry in Asahi's live prod installer data, so
# Safyre's entry supports exactly the macOS firmware versions Fedora's does.
# Prefers the "Minimal" entry (the platform bits we share), else the first
# "Fedora Asahi Remix RELEASE ..." entry.
# Fails loudly (exit 1, no output) if the data can't be fetched, isn't JSON,
# has no such entry, or the list is empty or not version strings: a build
# must never ship a stale or made-up list.
#   SAFYRE_ASAHI_DATA_URL  override the source (tests use file:// fixtures)
set -euo pipefail

release=${1:?usage: supported-fw.sh RELEASE}
url=${SAFYRE_ASAHI_DATA_URL:-https://github.com/AsahiLinux/asahi-installer-data/raw/prod/data/installer_data.json}
die() { echo "supported-fw.sh: $*" >&2; exit 1; }

data=$(curl -fsSL --retry 3 --retry-delay 5 "$url" 2>/dev/null) || die "cannot fetch Asahi installer data from $url"
jq -e '.os_list | type == "array"' >/dev/null 2>&1 <<<"$data" || die "Asahi installer data from $url is not the expected JSON (no os_list)"
entry=$(jq -c --arg p "Fedora Asahi Remix $release " '
  [.os_list[] | select(type == "object" and (.name | type == "string") and (.name | startswith($p)))]
  | (map(select(.name | test("Minimal$"))) + .) | first // empty' <<<"$data")
[ -n "$entry" ] || die "no 'Fedora Asahi Remix $release' entry in $url"
jq -ce '.supported_fw | select(type == "array" and length > 0 and all(type == "string" and test("^[0-9]+(\\.[0-9]+)*$")))' \
  <<<"$entry" 2>/dev/null || die "entry '$(jq -r .name <<<"$entry")' has no usable supported_fw ($(jq -c .supported_fw <<<"$entry"))"
