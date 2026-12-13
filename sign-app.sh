#!/usr/bin/env bash
# Sign an app for the devices: ./sign-app.sh <compose.yaml> [output]
# The default output is data/app.signed.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE="${1:?usage: $0 <compose.yaml> [output]}"
OUT="${2:-$DIR/data/app.signed}"

die() { echo "ERROR: $*" >&2; exit 1; }
[[ -f "$DIR/data/update.key.pem" ]] || die "no signing key, run ./build.sh first"
grep -qE '^x-app-version: *"?[0-9]+\.[0-9]+\.[0-9]+"? *$' "$COMPOSE" ||
	die "$COMPOSE needs a line like: x-app-version: 1.2.3"
if grep -E '^ *image:' "$COMPOSE" | grep -vE '@sha256:[0-9a-f]{64} *$'; then
	die "pin these images with @sha256:"
fi

openssl cms -sign -binary -nodetach -outform DER -md sha256 -in "$COMPOSE" -out "$OUT" \
	-signer "$DIR/data/update.cert.pem" -inkey "$DIR/data/update.key.pem"
echo "Signed $OUT"
