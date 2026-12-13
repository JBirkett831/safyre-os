#!/usr/bin/env bash
# mac-rollback.sh TAG: points the install page back at an earlier, already
# published Mac release (mac-YYYYMMDD), for a bad weekly refresh. Rewrites
# only site/installer_data.json, to that release's own entry (its zip URL,
# partition sizes, supported_fw), after the same HEAD 200 + Content-Length
# check as publishing. Then: commit + push site/installer_data.json to main
# (one JSON change; pages.yml redeploys). The bad release stays published
# but unused; un-publish or delete it separately if wanted.
# The rollback holds: weekly auto-publish (mac-publish.sh --auto) leaves new
# builds as drafts while the page points at anything but the last published
# release. To resume, publish a good build by hand (scripts/mac-publish.sh).
set -euo pipefail
[ $# -eq 1 ] || { echo "usage: mac-rollback.sh mac-YYYYMMDD" >&2; exit 2; }
exec "$(dirname "${BASH_SOURCE[0]}")/mac-publish.sh" --rollback "$1"
