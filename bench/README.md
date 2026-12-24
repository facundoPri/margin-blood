# Benchmarks

Margin 0.4.2, the published Rust build, against Margin Blood 0.1.0 on the same machine: GitHub's `macos-26` runner, a virtual Apple M2 Pro with 5 cores, on macOS 26.7.3 with rustc 1.100.1 and Blood 0.0.21. [The run](https://github.com/facundoPri/margin-blood/actions/runs/51606428656). It is a shared machine: read differences under about 15% as a tie.

**These numbers are from before [the improvements](IMPROVEMENTS.md)** to the math and to how often the app draws; they will be measured again.

<!-- benchmarks -->
| | Margin (Rust) | Margin Blood, blood off | Margin Blood |
| --- | ---: | ---: | ---: |
| Launch to window | 172 ms | 144 ms | 149 ms |
| Memory, note open | 28 MB | 29 MB | 29 MB |
| Memory, after typing | 29 MB | 31 MB | 46 MB |
| Memory, hidden | 30 MB | 31 MB | 44 MB |
| CPU of one core, note open | 0.7 % | 1.2 % | 1.1 % |
| CPU of one core, hidden | 0.01 % | 0.01 % | 0.01 % |
| Wakeups a second, note open | 118 | 38 | 39 |
| CPU per key typed | 7.3 ms | 6.6 ms | 18.0 ms |
| Shortcut to window | 26 ms | 32 ms | 34 ms |
| Download | 9.2 MB |  | 2.3 MB |
| Installed | 22.8 MB |  | 4.4 MB |
| Release build, clean | 94 s |  | 16 s |
| Release build, one line changed | 24 s |  | 3 s |
| Reading a note after a key | 41 µs |  | 57 µs |
| The same, 40 times the note | 1.59 ms |  | 2.27 ms |
| Markdown of that long note | 108 µs |  | 108 µs |
| Searching the notes | 5.71 ms |  | 4.43 ms |
<!-- /benchmarks -->

Medians. “Blood off” is Blood Mode switched off, which leaves what Margin does.

## What each one is
- **The apps** ([mac/run.sh](mac/run.sh)) take turns for three rounds, each with its own folder holding [one note](note.md). [measure.swift](mac/measure.swift) starts them, types with real key events and reads the kernel's accounting of the process.
  - *Launch to window*: from starting the program until the window server shows its window, 21 times each.
  - *Memory*: physical footprint, the number Activity Monitor shows.
  - *CPU, note open*: 12 seconds with the caret blinking and nobody typing. 100% is one core.
  - *CPU per key*: 100 keys at 8 a second into the note, everything included: editing, math, markdown, layout, drawing and, with the blood on, the heartbeat and the veins. The file is checked afterwards for every letter.
  - *Shortcut to window*: from ⌃⌘N until the window is there, 15 times each.
- **The engines** ([engines.sh](engines.sh)) are the same program written twice, [in Blood](engine.blood) and [in Rust](engine/src/main.rs) over Margin's own crates, without a window. The Rust runs twice: as published, and with [the improvements](IMPROVEMENTS.md) that are not about Blood, so a better idea does not pass for a better language. All print a checksum of their answers and the script fails if they differ. “Reading a note” is what happens after every key: classify the lines, then evaluate them all.
- **The builds** ([builds.sh](builds.sh)) were run once each, with every dependency already downloaded. Margin compiles GPUI and a few hundred crates; Margin Blood compiles itself, Blood's `ui` and its standard library.

## What to make of it
- **Blood is smaller and builds faster.** A good part of that is what each app is made of: GPUI and an updater on one side, Blood's small `ui` on the other.
- **With the blood off the apps are about even.** Margin Blood opens a little sooner. Margin uses less CPU while nothing happens, though it wakes the processor three times as often.
- **The blood costs** about 11 ms of CPU a key and 15 MB once the glass is in use.
- **Margin's Rust was about 40% faster at the math**, because this port built its strings letter by letter. With that repaired, and the same ideas in both, [they tie](IMPROVEMENTS.md). Markdown is a tie, and Blood searches faster.

## Run it
`bench/engines.sh` runs anywhere. The other two need a Mac; `bench/mac/run.sh` takes the keyboard for ten minutes and needs Accessibility permission. In GitHub, start the **Benchmarks** workflow. Then `bench/table.py DIR`, with the folder of its `raw*.tsv` files, rewrites the table here, `results.json` for the site and the pictures in `docs/`.
