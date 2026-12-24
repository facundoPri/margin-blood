#!/bin/sh
# Builds web/, the math engine and the blood for a browser, into site/src/margin.wasm. The file is
# committed, so the site builds and deploys without Blood. `scripts/web.sh --check` fails when it is
# stale.
set -eu
cd "$(dirname "$0")/.."
out=site/src/margin.wasm
new=$(mktemp -d)/margin.wasm
# The compiler wrapper for the Linux app changes the bytes.
unset BLOOD_CC
blood build web --emit cdylib --target wasm32-unknown-unknown -o "$new" >/dev/null
if [ "${1:-}" = --check ]; then
  cmp "$new" "$out" || { echo "$out is stale: run scripts/web.sh"; exit 1; }
else
  cp "$new" "$out"
fi
