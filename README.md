<p align="center"><img src="assets/icon.svg" width="128" height="128" alt=""></p>
<h1 align="center">Margin Blood</h1>
<p align="center">A floating notes scratchpad for macOS that does the math in the margin, and bleeds.</p>
<p align="center"><img src="docs/screenshots/note.png" width="560" alt="A budget note: results in the right margin, a loss in red dripping down the page, blood on the letters"></p>

[Margin](https://github.com/facundoPri/margin) rewritten from scratch in [Blood](https://github.com/anomalyco/blood). Notes are still plain `.md` files, lines that are calculations still get their answer in the margin, and **⌃⌘N** still brings the window up over anything. What is new is that things move, and that the page is made of glass with blood on it.

## Blood mode
A fluid simulation on the GPU covers the note: a thin film of blood that has thickness, runs down, clings to the letters, pools on their edges, dries and darkens. It is one set of compute shaders ([gore.wgsl](gore/native/gore.wgsl)), run by [Metal, called from Blood](gore/metal.blood), on macOS, and by wgpu on Linux.

- **Cut text** with ⌘X and it opens along the cut. Copy a result and it pops.
- **Losses bleed.** A negative result drips for a while when it appears.
- **Tick a task** and it is slashed.
- **Delete a note** and the page floods from the top.
- **Heartbeat.** Veins at the edge of the page beat faster the faster you type; the formatting bar shows the ECG and your bpm.
- **⌃⌘S** splatters. **⇧⌘K** wipes the glass with a squeegee. **⇧⌘B** turns all of it off, for meetings.

Settings has its intensity, drips, heartbeat and a switch to reduce motion. Two themes were made for it, Hemoglobin and Gauze. When nothing is wet the simulation sleeps.

<table>
  <tr>
    <td><img src="docs/screenshots/wipe.png" alt="A squeegee halfway down a stained note"></td>
    <td><img src="docs/screenshots/flood.png" alt="Blood running from the top of an empty note after deleting one"></td>
    <td><img src="docs/screenshots/gauze.png" alt="The light Gauze theme"></td>
  </tr>
  <tr>
    <td align="center"><sub>⇧⌘K</sub></td>
    <td align="center"><sub>⇧⌘⌫</sub></td>
    <td align="center"><sub>Gauze</sub></td>
  </tr>
</table>

## The rest of it
Everything here is Margin's; its [README](https://github.com/facundoPri/margin#readme) has the full math guide.

- **Math:** arithmetic, percentages, units, currencies, variables, `sum` and `avg` of a block. Click a result to copy it.
- **Live markdown**, tasks, lists you drag by their handles, code blocks, links and pictures.
- **Many notes:** ⌘P searches them, ⌘[ and ⌘] or a two-finger swipe flip through them, ⇧⌘P pins one.
- **⌘K** for every command, a formatting bar, **Fit to Content**, zoom, 17 themes and a theme editor.
- **A menu bar app**, with a global shortcut you can change and a notes folder you can move.

### What is different from Margin
- Notes flip, panels fade, dragged lines lift, buttons and results ease in.
- It keeps its own data in `~/Library/Application Support/Margin Blood`, so both can be installed. To share notes, choose Margin's folder in Settings.
- There is no **Check for Updates…**: Margin's updater is Sparkle, and this has no release feed yet.
- Changing a list item's indent by dragging keeps the caret where it was in the text below it. In Margin 0.4.2 it can end up past the end of the note.

## Benchmarks
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/benchmarks-dark.svg">
  <img src="docs/benchmarks.svg" alt="Margin and Margin Blood side by side: launch, memory, download, CPU per key, math and search" width="880">
</picture>

Shorter is better. Medians of three runs on a virtual M1, against the published Margin 0.4.2. “Improved” is Margin's Rust with the ideas found while tuning this port.

- **A quarter of the download**, 2.3 MB against 9.2 MB, and a clean build in 50 seconds instead of five minutes.
- **With the blood off, a little lighter**: it opens sooner and spends less CPU a key, 4.3 ms against 5.7, with the same memory. Margin answers the shortcut sooner, in 19 ms against 27.
- **The blood has a price**: 10.4 ms of CPU a key instead of 5.7, and some 15 MB more memory while the glass is in use.
- **The math is a tie** once both have [the same improvements](bench/IMPROVEMENTS.md). Those that are a better idea in any language went into [Margin's Rust](https://github.com/facundoPri/margin/pull/11) too. Blood is faster at searching, and markdown is a tie. Both give the same answers: the benchmark fails if they don't.

[All the numbers, and how they were measured](bench/README.md).

## Status
A first version. Every push runs the tests on Linux and macOS, then [uses the built app](scripts/try-mac.sh) on macOS 15 and 26: it types, pastes a picture, splatters, opens Settings and a file dialog, and hides and shows it with the shortcut. Dropping files on the window and the trackpad swipe have not been tried by anyone yet.

## Build
You need [Blood](https://github.com/anomalyco/blood) 0.0.21, and on macOS 13 or later the Xcode Command Line Tools.

```sh
blood pkg fetch                                # once: Blood's own packages
blood test                                     # everything
blood build margin -o margin-blood             # the program
MARGIN_HOME=/tmp/margin ./margin-blood         # run it on a scratch folder
scripts/bundle.sh                              # dist/Margin Blood.app
```

`margin-blood --stage scripts/cues/note.cue` plays a script of keys and clicks without a screen and saves pictures; the ones above were made that way. On Linux, where it builds for tests and pictures only, run `scripts/setup-linux.sh` as root and set `BLOOD_CC` to `scripts/cc-linux.sh`.

| Package | What it is |
|---|---|
| `calc` | The math engine |
| `markdown` | Line classifier and inline styles |
| `buffer` | Text editing: caret, selection, undo, lists |
| `notes` | The note store, search, pictures |
| `prefs` | Settings, themes, keymap, commands |
| `cocoa` | Objective-C objects as Blood values |
| `gore` | The blood: simulation and drawing |
| `desk` | What Blood's `ui` does not cover on macOS: menu bar, global shortcut, dialogs, drops |
| `margin` | The app |
| `web` | The math and the blood for a browser, used by [the site](site/README.md) |
| `bench` | [The benchmarks](bench/README.md) |

The app has no C or Objective-C of its own on macOS: Metal, AppKit and Carbon are called from Blood. Blood's `ui` brings its own Objective-C, and on Linux the simulation goes through [a C file](gore/native/gore_wgpu.c), because wgpu is a C library.

## License and credits
[MIT](LICENSE). Icons from [Lucide](https://lucide.dev) ([ISC](assets/icons/LICENSE)). Rates from [frankfurter.dev](https://frankfurter.dev). No blood was harmed.
