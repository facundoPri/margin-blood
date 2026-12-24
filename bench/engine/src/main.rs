//! What Margin does with a note, without the window. bench/engine.blood is the same program in
//! Blood: both print `name, nanoseconds per run, checksum of the answers`, and the checksums must match.

use std::hint::black_box;
use std::time::Instant;

use margin_calc::{Calculator, InputKind, LineInput, Rates};
use margin_markdown::{LineInfo, LineKind, code_blocks, parse_document};
use margin_notes::{SearchItem, search};

const SAMPLES: usize = 60;
const SAMPLE_NS: u128 = 20_000_000;

fn fold(mut h: u64, bytes: &[u8]) -> u64 {
    for b in bytes {
        h = (h ^ u64::from(*b)).wrapping_mul(0x100_0000_01b3);
    }
    h
}

fn time(name: &str, mut run: impl FnMut() -> u64) {
    let mut checksum = run();
    let start = Instant::now();
    let mut warm = 0u128;
    while start.elapsed().as_nanos() < SAMPLE_NS * 5 {
        checksum = black_box(run());
        warm += 1;
    }
    let each = start.elapsed().as_nanos() / warm;
    let runs = (SAMPLE_NS / each.max(1)).max(1);
    let mut samples: Vec<u128> = (0..SAMPLES)
        .map(|_| {
            let start = Instant::now();
            for _ in 0..runs {
                black_box(run());
            }
            start.elapsed().as_nanos() / runs
        })
        .collect();
    samples.sort_unstable();
    println!("{name}\t{}\t{checksum}", samples[SAMPLES / 2]);
}

/// crates/margin/src/editor/mod.rs, `calc_input`.
fn calc_input<'a>(line: &'a str, info: &LineInfo) -> LineInput<'a> {
    let content = info.content.start.min(line.len())..info.content.end.min(line.len());
    let content = line.get(content).unwrap_or(line);
    let (text, kind) = match info.kind {
        LineKind::Code | LineKind::Fence | LineKind::Separator => ("", InputKind::Ignore),
        LineKind::Heading(_) => (content, InputKind::Heading),
        LineKind::Blank => ("", InputKind::Math),
        _ => (content, InputKind::Math),
    };
    LineInput { text, kind }
}

fn marks(infos: &[LineInfo]) -> u64 {
    infos.iter().fold(infos.len() as u64, |h, i| {
        h.wrapping_mul(31)
            .wrapping_add((i.content.start * 7 + i.content.end + i.indent + i.spans.len()) as u64)
    })
}

/// Everything a keystroke asks of the engines: read the markdown again, then every calculation.
fn keystroke(text: &str, calc: &Calculator) -> u64 {
    let infos = parse_document(text);
    let blocks = code_blocks(&infos);
    let inputs: Vec<LineInput<'_>> = text.split('\n').zip(&infos).map(|(l, i)| calc_input(l, i)).collect();
    let results = calc.evaluate(&inputs);
    results.iter().fold(marks(&infos) ^ blocks.len() as u64, |h, r| match r {
        Some(r) => fold(h, r.display.as_bytes()),
        None => h.wrapping_add(1),
    })
}

/// One line for each of the note's: what the margin shows and what a click copies.
fn answers(note: &str) {
    let infos = parse_document(note);
    let inputs: Vec<LineInput<'_>> = note.split('\n').zip(&infos).map(|(l, i)| calc_input(l, i)).collect();
    for r in Calculator::new(Rates::fallback()).evaluate(&inputs) {
        println!("{}", r.map_or(String::new(), |r| format!("{}\t{}", r.display, r.copy)));
    }
}

fn main() {
    let note = std::fs::read_to_string(std::env::args().nth(1).expect("the note")).expect("readable");
    if std::env::args().nth(2).is_some_and(|a| a == "answers") {
        return answers(&note);
    }
    let long = vec![note.as_str(); 40].join("\n");
    let calc = Calculator::new(Rates::fallback());
    time("keystroke", || keystroke(black_box(&note), &calc));
    time("keystroke-long", || keystroke(black_box(&long), &calc));
    time("markdown-long", || marks(&parse_document(black_box(&long))));

    let titles: Vec<String> = (0..1000).map(|i| format!("Note {i} of the trip")).collect();
    let bodies: Vec<String> = (0..1000).map(|i| format!("{note}\nticket {}", i * 7919 % 1000)).collect();
    let items: Vec<SearchItem<'_>> =
        titles.iter().zip(&bodies).map(|(title, body)| SearchItem { title, body }).collect();
    time("search", || {
        search(black_box("ticket 42"), &items).iter().fold(7, |h, hit| {
            let h = fold(h, &(hit.index as u64 ^ (hit.score as u64) << 20).to_le_bytes());
            fold(h, hit.snippet.as_deref().unwrap_or("").as_bytes())
        })
    });
}
