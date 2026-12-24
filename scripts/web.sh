#!/bin/sh
# Builds web/, the math engine and the blood for a browser, into site/src/margin.wasm. The file is
# committed, so the site builds and deploys without Blood.
#
# Its bytes depend on the machine's clang, so margin.wasm.sources says what it was built from:
# `scripts/web.sh --check` fails when those files have changed since.
set -eu
cd "$(dirname "$0")/.."
out=site/src/margin.wasm
sources=$(git ls-files web calc markdown buffer gore | grep -v '_tests\.blood$' | LC_ALL=C sort |
  while read -r file; do printf '%s ' "$file"; git hash-object "$file"; done | git hash-object --stdin)
if [ "${1:-}" = --check ]; then
  [ "$sources" = "$(cat "$out.sources")" ] || { echo "$out is stale: run scripts/web.sh"; exit 1; }
else
  blood build web --emit cdylib --target wasm32-unknown-unknown -o "$out" >/dev/null
  echo "$sources" >"$out.sources"
fi
