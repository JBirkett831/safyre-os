#!/usr/bin/env bash
# Prepares the sources for safyre-release-identity-fedora (run by `make srpms`):
# the Asahi script, reading this directory's upstream.env.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SAFYRE_IDENTITY_ENV="$here/upstream.env" exec "$here/../safyre-release-identity/fetch-sources.sh" "$@"
