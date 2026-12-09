#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Check a release's files against SHA256SUMS and every signature that is present:
#   SHA256SUMS*.txt.asc    OpenPGP (gpg)
#   SHA256SUMS*.txt.mldsa  ML-DSA, post-quantum (OpenSSL 3.5+, Debian 13). Checked against
#                          MLDSA_PUB if set, else scanistry-release-mldsa.pub beside the file. Compare that
#                          public key with the one you got from the publisher before trusting it.
# Usage: ./verify-release.sh [SHA256SUMS-file]
set -eu
MANIFEST=${1:-$(ls SHA256SUMS*.txt 2>/dev/null | head -n 1)}
[ -n "$MANIFEST" ] && [ -f "$MANIFEST" ] || { echo 'no SHA256SUMS file found' >&2; exit 1; }
BASE=$(CDPATH= cd -- "$(dirname -- "$MANIFEST")" && pwd)
FILE=$(basename -- "$MANIFEST")
(cd "$BASE" && sha256sum --check "$FILE")
signed=0
if [ -f "$MANIFEST.asc" ]; then
  command -v gpg >/dev/null 2>&1 || { echo 'an OpenPGP signature exists but gpg is unavailable' >&2; exit 1; }
  gpg --verify "$MANIFEST.asc" "$MANIFEST"
  signed=1
fi
if [ -f "$MANIFEST.mldsa" ]; then
  PUB=${MLDSA_PUB:-$BASE/scanistry-release-mldsa.pub}
  [ -f "$PUB" ] || { echo "an ML-DSA signature exists but no public key ($PUB)" >&2; exit 1; }
  command -v openssl >/dev/null 2>&1 || { echo 'an ML-DSA signature exists but openssl is unavailable' >&2; exit 1; }
  openssl pkeyutl -verify -rawin -pubin -inkey "$PUB" -in "$MANIFEST" -sigfile "$MANIFEST.mldsa" \
    || { echo 'ML-DSA signature check FAILED (or this OpenSSL is older than 3.5)' >&2; exit 1; }
  echo 'ML-DSA (post-quantum) signature OK'
  signed=1
fi
# 0.9.16-5: releases are published unsigned by choice, so a missing signature is
# a warning again (0.9.16-3 refused it). A signature that is present is still checked.
if [ "$signed" != 1 ]; then
  echo 'Note: no signature found; SHA-256 proves the files are intact, not who published them.' >&2
fi
