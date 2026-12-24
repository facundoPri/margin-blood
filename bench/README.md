# Benchmarks

Margin 0.4.2, the published Rust build, against Margin Blood 0.1.0 on the same machine: GitHub's `macos-26` runner, a virtual Apple M1 with 3 cores, on macOS 26.7.3 with Blood 0.0.21. Three runs put together: [1](https://github.com/facundoPri/margin-blood/actions/runs/51664506238), [2](https://github.com/facundoPri/margin-blood/actions/runs/51667590812), [3](https://github.com/facundoPri/margin-blood/actions/runs/51667594117). It is a shared machine: read differences under about 15% as a tie.

“The same, improved” is Margin's Rust with [the ideas found while tuning this port](IMPROVEMENTS.md). They are in Margin's `main` since [#11](https://github.com/facundoPri/margin/pull/11), and not yet in a release. [The first run](https://github.com/facundoPri/margin-blood/actions/runs/51606428656), from before the improvements, was on a faster machine, a virtual M2 Pro: compare columns, not runs.

<!-- benchmarks -->
| | Margin (Rust) | The same, improved | Margin Blood, blood off | Margin Blood |
| --- | ---: | ---: | ---: | ---: |
| Launch to window | 341 ms |  | 214 ms | 219 ms |
| Memory, note open | 27 MB |  | 29 MB | 29 MB |
| Memory, after typing | 30 MB |  | 31 MB | 46 MB |
| Memory, hidden | 30 MB |  | 31 MB | 44 MB |
| CPU of one core, note open | 1.0 % |  | 0.9 % | 1.0 % |
| CPU of one core, hidden | 0.02 % |  | 0.01 % | 0.02 % |
| Wakeups a second, note open | 131 |  | 33 | 35 |
| CPU per key typed | 5.7 ms |  | 4.3 ms | 10.4 ms |
| Shortcut to window | 19 ms |  | 27 ms | 27 ms |
| Download | 9.2 MB |  |  | 2.3 MB |
| Installed | 22.7 MB |  |  | 4.5 MB |
| Release build, clean | 304 s |  |  | 50 s |
| Release build, one line changed | 75 s |  |  | 7 s |
| Reading a note after a key | 55 µs | 42 µs |  | 41 µs |
| The same, 40 times the note | 2.31 ms | 1.52 ms |  | 1.67 ms |
| Markdown of that long note | 149 µs | 143 µs |  | 145 µs |
| Searching the notes | 7.81 ms | 6.99 ms |  | 5.52 ms |
<!-- /benchmarks -->

Medians. “Blood off” is Blood Mode switched off, which leaves what Margin does.

## What each one is
- **The apps** ([mac/run.sh](mac/run.sh)) take turns for three rounds a run, each with its own folder holding [one note](note.md). [measure.swift](mac/measure.swift) starts them, types with real key events and reads the kernel's accounting of the process.
  - *Launch to window*: from starting the program until the window server shows its window, 21 times each a run.
  - *Memory*: physical footprint, the number Activity Monitor shows.
  - *CPU, note open*: 12 seconds with the caret blinking and nobody typing. 100% is one core.
  - *CPU per key*: 100 keys at 8 a second into the note, everything included: editing, math, markdown, layout, drawing and, with the blood on, the heartbeat and the veins. The file is checked afterwards for every letter.
  - *Shortcut to window*: from ⌃⌘N until the window is there, 15 times each a run.
- **The engines** ([engines.sh](engines.sh)) are the same program written twice, [in Blood](engine.blood) and [in Rust](engine/src/main.rs) over Margin's own crates, without a window. The Rust runs twice: as published, and with [the improvements](IMPROVEMENTS.md) that are not about Blood, so a better idea does not pass for a better language. All print a checksum of their answers and the script fails if they differ. “Reading a note” is what happens after every key: classify the lines, then evaluate them all.
- **The builds** ([builds.sh](builds.sh)) were done once a run, with every dependency already downloaded. Margin compiles GPUI and a few hundred crates; Margin Blood compiles itself, Blood's `ui` and its standard library.

## What to make of it
- **Blood is smaller and builds faster.** A good part of that is what each app is made of: GPUI and an updater on one side, Blood's small `ui` on the other.
- **With the blood off the apps are about even.** Margin Blood opens sooner and spends about a quarter less CPU a key; Margin shows its window sooner after the shortcut, 19 ms against 27, and wakes the processor four times as often while nothing happens. The rest is a tie.
- **The blood costs** about 6 ms of CPU a key and 15 MB once the glass is in use. A key took 2.5 times Margin's CPU in the first run, and takes 1.8 times now.
- **The math is a tie** when both have [the same ideas](IMPROVEMENTS.md). Against the published Margin, Blood is ahead by about 25%, and that is the ideas, not the language: in the first run Rust was ahead by 40%. Markdown is a tie too, and Blood searches faster.

## Run it
`bench/engines.sh` runs anywhere. The other two need a Mac; `bench/mac/run.sh` takes the keyboard for ten minutes and needs Accessibility permission. In GitHub, start the **Benchmarks** workflow. Then `bench/table.py DIR`, with the folder of its `raw*.tsv` files, rewrites the table here, `results.json` for the site and the pictures in `docs/`.
