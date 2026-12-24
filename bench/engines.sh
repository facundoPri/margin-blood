#!/bin/sh
# The engines on the same note, in turns: Margin's Rust as published, the same Rust with the
# improvements of bench/IMPROVEMENTS.md that are not about Blood, and Blood. Writes
# bench/raw-engines.tsv and fails if they ever answer differently.
#   bench/engines.sh [ROUNDS]
set -eu
cd "$(dirname "$0")/.."
raw=bench/raw-engines.tsv
: >"$raw"
mkdir -p dist
blood build bench -o dist/engine-blood >/dev/null
cargo build --release --quiet --manifest-path bench/engine/Cargo.toml
cp bench/engine/target/release/engine dist/engine-rust

# The same program over a patched copy of the crates.
margin=$PWD/dist/margin
rm -rf "$margin" dist/engine-tuned
git clone -q https://github.com/facundoPri/margin "$margin"
git -C "$margin" checkout -q a2a5b71
git -C "$margin" apply "$PWD/bench/engine/faster.patch"
mkdir dist/engine-tuned
cp -R bench/engine/src dist/engine-tuned/
sed -E "s#^(margin-[a-z]+) = .*#\1 = { path = \"$margin/crates/\1\" }#" bench/engine/Cargo.toml >dist/engine-tuned/Cargo.toml
cargo build --release --quiet --manifest-path dist/engine-tuned/Cargo.toml --target-dir bench/engine/target/tuned
cp bench/engine/target/tuned/release/engine dist/engine-rust-tuned

for _ in $(seq "${1:-5}"); do
  dist/engine-rust bench/note.md | sed 's/^/rust	/' >>"$raw"
  dist/engine-rust-tuned bench/note.md | sed 's/^/tuned	/' >>"$raw"
  dist/engine-blood bench/note.md | sed 's/^/blood	/' >>"$raw"
done
cat "$raw"
awk -F'\t' '{ if (($2 in sum) && sum[$2] != $4) { print "different answers: " $2; bad = 1 } sum[$2] = $4 } END { exit bad }' "$raw"

# Thousands of odd lines: every answer has to be the same, letter by letter.
python3 bench/odd.py >dist/odd.md
for e in rust rust-tuned blood; do "dist/engine-$e" dist/odd.md answers >"dist/odd-$e.txt"; done
cmp dist/odd-rust.txt dist/odd-rust-tuned.txt
cmp dist/odd-rust.txt dist/odd-blood.txt
echo "$(grep -c . dist/odd-rust.txt) odd answers, all the same"
