#!/bin/sh
# Release builds of both apps from nothing, with every dependency already downloaded. Writes
# bench/raw-builds.tsv, in seconds. macOS only.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
raw=$PWD/bench/raw-builds.tsv
: >"$raw"
git clone -q https://github.com/facundoPri/margin "$work/margin"
git -C "$work/margin" checkout -q a2a5b71
cargo fetch --quiet --manifest-path "$work/margin/Cargo.toml"
cp -R . "$work/blood"
rm -rf "$work/blood/.blood" "$work/blood/dist"
(cd "$work/blood" && blood pkg fetch >/dev/null)

timed() { # variant metric command...
  v=$1 m=$2 start=$(date +%s)
  shift 2
  "$@" >"$work/log" 2>&1 || { tail -30 "$work/log"; exit 1; }
  printf '%s\t%s\t%s\n' "$v" "$m" "$(($(date +%s) - start))" | tee -a "$raw"
}
cd "$work/blood"
timed blood clean env BLOOD_OBJ_CACHE=0 blood build margin -o app
blood build margin -o app >/dev/null
# The same small change to both: how far the text stays from the edge.
sed -i '' '/pub const EDITOR_PADDING_X/s/[0-9.]*$/21.0/' prefs/theme.blood
timed blood again blood build margin -o app

cd "$work/margin"
timed rust clean cargo build --release -p margin
sed -i '' '/pub const EDITOR_PADDING_X/s/= .*/= 21.0;/' crates/margin/src/theme.rs
timed rust again cargo build --release -p margin
