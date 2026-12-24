#!/bin/sh
# Margin 0.4.2 (Rust, the published build) against dist/Margin Blood.app, on this Mac. Takes the
# keyboard for about ten minutes, needs Accessibility permission, and writes bench/mac/raw.tsv.
#   scripts/bundle.sh && bench/mac/run.sh [ROUNDS]
set -eu
cd "$(dirname "$0")/../.."
rounds=${1:-3}
work=$(mktemp -d)
raw=bench/mac/raw.tsv
: >"$raw"

curl -fsSL -o "$work/margin.zip" https://github.com/facundoPri/margin-releases/releases/download/v0.4.2/Margin-0.4.2-macos-arm64.zip
echo "0112bce75bc463dea2c79d7f3e7b57636c63c99e54d5a9a073a6cdd1f7d03198  $work/margin.zip" | shasum -a 256 -c -
ditto -x -k "$work/margin.zip" "$work"
cp -R "dist/Margin Blood.app" "$work/"
rust="$work/Margin.app"
blood="$work/Margin Blood.app"
swiftc -O -o "$work/measure" bench/mac/measure.swift

exe() { echo "$1/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$1/Contents/Info.plist")"; }
size() { # variant app zip
  printf '%s\tdownload\t%s\n%s\tapp\t%s\n%s\texecutable\t%s\n' \
    "$1" "$(stat -f %z "$3")" "$1" "$(find "$2" -type f -exec stat -f %z {} + | awk '{n+=$1} END {print n}')" \
    "$1" "$(stat -f %z "$(exe "$2")")" >>"$raw"
}
size rust "$rust" "$work/margin.zip"
size blood "$blood" dist/Margin-Blood-*.zip

# `calm` is Margin Blood with Blood Mode off: what Margin does, and nothing else.
app() { if [ "$1" = rust ]; then exe "$rust"; else exe "$blood"; fi; }
for v in rust calm blood; do
  home="$work/$v"
  mkdir -p "$home/notes"
  cp bench/note.md "$home/notes/20260510-090000.md"
  # Once with the network, so both have today's rates and never fetch again.
  MARGIN_HOME="$home" "$(app $v)" >/dev/null 2>&1 &
  pid=$!
  sleep 5
  kill $pid
  wait $pid 2>/dev/null || true
  ls "$home" | tr '\n' ' '
done
python3 - "$work/calm/settings.json" <<'PY'
import json, os, sys
path = sys.argv[1]
s = json.load(open(path)) if os.path.exists(path) else {}
s["blood"] = {**s.get("blood", {}), "enabled": False}
json.dump(s, open(path, "w"))
PY

record() { # variant mode rounds
  cp bench/note.md "$work/$1/notes/20260510-090000.md"
  "$work/measure" "$(app "$1")" "$work/$1" "$2" "$3" | sed "s/^/$1	/" >>"$raw"
}
for v in rust calm blood; do record $v start 2 && sed -i '' "/^$v	start/d" "$raw"; done
i=0
while [ $i -lt "$rounds" ]; do
  i=$((i + 1))
  for v in rust calm blood; do
    record $v start 7
    record $v use 1
  done
done
cat "$raw"
