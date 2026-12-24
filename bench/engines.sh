#!/bin/sh
# The engines, Rust and Blood in turns, on the same note. Writes bench/raw-engines.tsv and fails if
# the two ever answer differently.
#   bench/engines.sh [ROUNDS]
set -eu
cd "$(dirname "$0")/.."
raw=bench/raw-engines.tsv
: >"$raw"
blood build bench -o dist/engine-blood >/dev/null
cargo build --release --quiet --manifest-path bench/engine/Cargo.toml
for _ in $(seq "${1:-5}"); do
  bench/engine/target/release/engine bench/note.md | sed 's/^/rust	/' >>"$raw"
  dist/engine-blood bench/note.md | sed 's/^/blood	/' >>"$raw"
done
cat "$raw"
awk -F'\t' '{ if (($2 in sum) && sum[$2] != $4) { print "different answers: " $2; bad = 1 } sum[$2] = $4 } END { exit bad }' "$raw"
