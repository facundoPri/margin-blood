#!/bin/sh
# Uses the built app the way a person would and pictures each step, for CI. macOS only; needs
# Accessibility permission for System Events. Prints what worked and fails if something did not.
set -u
cd "$(dirname "$0")/.."
home=$(mktemp -d)
out=docs/screenshots
failed=0

say() { osascript -e "tell application \"System Events\" to $1"; }
# At a fast typist's pace: `ui` keeps 16 texts between two frames and loses the rest, which only a
# burst from a script can reach.
type_in() {
  osascript -e 'on run argv' -e 'tell application "System Events"' -e 'repeat with c in characters of item 1 of argv' \
    -e 'keystroke c' -e 'delay 0.01' -e 'end repeat' -e 'end tell' -e 'end run' "$1"
}
windows() { osascript -e 'tell application "System Events" to count windows of (first process whose unix id is '"$pid"')'; }
shot() { screencapture -x "$out/$1.png"; }
check() { # name, command...
  name=$1
  shift
  if "$@"; then echo "ok: $name"; else echo "FAILED: $name"; failed=1; fi
}
note_has() { cat "$home"/*.md "$home"/notes/*.md 2>/dev/null | grep -qF "$1"; }

MARGIN_HOME="$home" "dist/Margin Blood.app/Contents/MacOS/margin-blood" >"$home/log" 2>&1 &
pid=$!
sleep 6
shot real
check "it runs" kill -0 $pid
check "the exchange rates came" sh -c "find '$home' -name '*rates*' | grep -q ."
echo "windows: $(windows)"

say 'keystroke "n" using command down'
sleep 1
type_in "2400 * 3"
sleep 1
say 'key code 36'
type_in "100 - 950"
say 'key code 36'
line="The quick brown fox jumps over the lazy dog, 0123456789 times."
type_in "$line"
say 'key code 36'
type_in "$line"
say 'keystroke "s" using {command down, control down}'
sleep 1
shot blood
sleep 2
shot typed
check "what is typed is saved" note_has "2400 * 3"
check "and all of it" test "$(cat "$home"/notes/*.md | grep -cxF "$line")" = 2
tail -n 5 "$home"/notes/*.md

osascript -e 'set the clipboard to (read (POSIX file "'"$PWD"'/docs/screenshots/gauze.png") as «class PNGf»)'
say 'key code 36'
say 'keystroke "v" using command down'
sleep 2
shot pasted
check "a picture can be pasted" sh -c "find '$home' -name '*.png' | grep -q ."

say 'keystroke "k" using command down'
sleep 1
type_in "image"
sleep 1
say 'key code 36'
sleep 3
shot dialog
say 'key code 53'
sleep 1

shown=$(windows)
say 'keystroke "n" using {command down, control down}'
sleep 2
shot hidden
echo "windows: $shown, then $(windows) after the shortcut"
check "the shortcut hides it" test "$(windows)" -lt "$shown"
say 'keystroke "n" using {command down, control down}'
sleep 2
shot shown
check "the shortcut shows it again" test "$(windows)" -ge "$shown"

say 'keystroke "," using command down'
sleep 2
shot panel
check "settings opens a window" test "$(windows)" -gt "$shown"
say 'key code 53'
sleep 1
type_in "after settings"
sleep 2
check "and gives the keyboard back" note_has "after settings"

osascript -e 'tell application "Finder" to activate'
sleep 1
say 'keystroke "n" using {command down, control down}'
sleep 1
type_in "after Finder"
sleep 2
check "the shortcut takes the keyboard from another app" note_has "after Finder"

osascript -e 'tell application "System Events" to tell (first process whose unix id is '"$pid"') to click menu bar item 1 of menu bar 2' >/dev/null &
sleep 3
shot menu
say 'key code 53'

check "it still runs" kill -0 $pid
kill $pid 2>/dev/null
echo "--- log"
cat "$home/log"
find "$home" -type f | sed "s|$home/||"
exit $failed
