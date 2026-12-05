#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Check a release's files against SHA256SUMS and, if present, its signature.
# Usage: tools/verify-release.sh [SHA256SUMS-file]
set -eu
MANIFEST=${1:-SHA256SUMS.txt}
BASE=$(CDPATH= cd -- "$(dirname -- "$MANIFEST")" && pwd)
FILE=$(basename -- "$MANIFEST")
(cd "$BASE" && sha256sum --check "$FILE")
if [ -f "$MANIFEST.asc" ]; then
  command -v gpg >/dev/null 2>&1 || { echo 'a signature exists but gpg is unavailable' >&2; exit 1; }
  gpg --verify "$MANIFEST.asc" "$MANIFEST"
else
  echo 'WARNING: no signature found; SHA-256 proves the files are intact, not who published them.' >&2
fi
