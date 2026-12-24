# Improvements since the first benchmark

The first run had Margin's Rust ahead at the math, and Margin Blood spending 18 ms of CPU a key with the blood on. This is what was changed, and whether each change is a better idea in any language or only a repair of this port.

- **Idea**: the published Rust does the same needless work. It is also written for Rust, in [engine/faster.patch](engine/faster.patch), and measured there.
- **Blood**: Margin's Rust already did it well, or has nothing like it. Doing it here gives Blood no head start.

## The math

| Change | Kind | In Margin's Rust 0.4.2 |
| --- | --- | --- |
| Format a result once. What is shown and what a click copies differ only for measures (`3.11 mi`) | Idea | Formats everything twice. Patched |
| Don't round whole numbers below 10¹⁵: every digit is kept anyway | Idea | Prints and parses them back. Patched |
| Read a number straight from the line, and copy it only to drop `,` or `_` | Idea | Builds a string digit by digit. Patched |
| Lower-case a word once, or not at all when it already is | Idea | Makes a new string at every comparison. Patched |
| Count parentheses while looking for `in` and `of`, without a list of depths | Idea | Makes the list for every line. Patched |
| Group thousands three digits at a time | Idea | Digit by digit. Patched |
| Cut comments and labels as views of the line, not as new strings | Blood | Already borrows with `Cow` and slices |
| Look at bytes and decode characters only past ASCII | Blood | Its standard library already does |
| Round with `fmt_f64_fixed_ties_even`, not with decimal arithmetic of our own | Blood | Already uses `format!` |

Nothing was taken away: 12,000 [odd lines](odd.py) get the same answers from the three engines, letter by letter, and [engines.sh](engines.sh) fails if one ever differs.

On the Linux machine used to write this, noisy enough to show only the big differences, reading a note after a key took:

| | Before | After |
| --- | ---: | ---: |
| Rust | 54 µs | 39 µs |
| Blood | 68 µs | 39 µs |

These are the best of several runs in turns. **With the same ideas in both, they tie.** The gap was in the code, not in the language.

## The app

| Change | Kind | In Margin's Rust 0.4.2 |
| --- | --- | --- |
| Do nothing when the loop wakes up and nothing happened; before, every wakeup drew the window | Blood | GPUI draws when told that something changed |
| While the note stands still, move only the blood and the heart's trace | Blood | Has no blood |
| Keep the planes that did not change with `ui`'s `memo` | Blood | GPUI has its own cache |
| Draw the pulse at 60 frames a second on clean glass; running blood keeps the full rate | Blood | Has no blood |
| Don't simulate an empty film: only the pulse is drawn | Blood | Has no blood |

Nine pictures of the same two scripts, before and after all of it, are the same but for 6 pixels of one of them, off by 1 in 255. On Linux the app's own work for a frame that only beats went from about 60 to 9 µs, and the main thread's from about 640 to 530. What that does to the CPU per key on a Mac has to be measured on a Mac.
