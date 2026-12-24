#!/usr/bin/env python3
"""Medians of the raw measurements, for the README and the site.

  bench/table.py DIR    DIR holds the tsv files of one or more runs of the Benchmarks workflow
Writes bench/results.json, docs/benchmarks{,-dark}.svg and the table in bench/README.md.
"""
import decimal, json, pathlib, re, statistics, sys

root = pathlib.Path(__file__).resolve().parent.parent
raw = {}
for path in sorted(pathlib.Path(sys.argv[1]).rglob("raw*.tsv")):
    for line in path.read_text().splitlines():
        variant, metric, value = line.split("\t")[:3]
        raw.setdefault(metric, {}).setdefault(variant, []).append(float(value))

MB, MS, US = 1e6, 1, 1e3
# metric, what it says, unit, divisor, decimals
rows = [
    ("start", "Launch to window", "ms", MS, 0),
    ("rest-memory", "Memory, note open", "MB", 1, 0),
    ("typing-memory", "Memory, after typing", "MB", 1, 0),
    ("hidden-memory", "Memory, hidden", "MB", 1, 0),
    ("rest-cpu", "CPU of one core, note open", "%", 1, 1),
    ("hidden-cpu", "CPU of one core, hidden", "%", 1, 2),
    ("rest-wakeups", "Wakeups a second, note open", "", 1, 0),
    ("key-cpu", "CPU per key typed", "ms", 1, 1),
    ("show", "Shortcut to window", "ms", MS, 0),
    ("download", "Download", "MB", MB, 1),
    ("app", "Installed", "MB", MB, 1),
    ("clean", "Release build, clean", "s", 1, 0),
    ("again", "Release build, one line changed", "s", 1, 0),
    ("keystroke", "Reading a note after a key", "µs", US, 0),
    ("keystroke-long", "The same, 40 times the note", "ms", 1e6, 2),
    ("markdown-long", "Markdown of that long note", "µs", US, 0),
    ("search", "Searching the notes", "ms", 1e6, 2),
]
results = {}
for metric, label, unit, scale, places in rows:
    if metric not in raw:
        print("missing:", metric, file=sys.stderr)
        continue
    results[metric] = {"label": label, "unit": unit, "places": places, "values": {
        v: {"median": round(statistics.median(n) / scale, places + 3),
            "low": round(min(n) / scale, places + 3), "high": round(max(n) / scale, places + 3), "n": len(n)}
        for v, n in raw[metric].items()}}
(root / "bench/results.json").write_text(json.dumps(results, indent=1, ensure_ascii=False) + "\n")

# Rounds halves up, like the site's toFixed.
def cell(metric, variant):
    r = results[metric]
    v = r["values"].get(variant)
    if not v:
        return ""
    n = decimal.Decimal(v["median"]).quantize(decimal.Decimal(10) ** -r["places"], decimal.ROUND_HALF_UP)
    return f"{n} {r['unit']}".strip()

# "tuned" is Margin's Rust with bench/engine/faster.patch; older runs lack it.
columns = {"rust": "Margin (Rust)", "tuned": "The same, improved", "calm": "Margin Blood, blood off", "blood": "Margin Blood"}
columns = {v: title for v, title in columns.items() if any(v in r["values"] for r in results.values())}
table = [f"| | {' | '.join(columns.values())} |", "| ---" + " | ---:" * len(columns) + " |"]
table += [f"| {results[m]['label']} | {' | '.join(cell(m, v) for v in columns)} |" for m, *_ in rows if m in results]
readme = root / "bench/README.md"
text = readme.read_text()
new = re.sub(r"(<!-- benchmarks -->\n).*?(<!-- /benchmarks -->)", lambda m: m[1] + "\n".join(table) + "\n" + m[2], text, flags=re.S)
readme.write_text(new)
print("\n".join(table))

# The picture in README.md: small charts, each with its own scale from zero.
charts = [("start", "Launch to window"), ("rest-memory", "Memory, note open"), ("download", "Download"),
          ("key-cpu", "CPU per key typed"), ("keystroke", "Math of a note"), ("search", "Searching the notes")]
names = {"rust": "Margin", "tuned": "Improved", "calm": "Blood, dry", "blood": "Blood"}

def picture(ink, soft, axis, rust, blood):
    out = ['<svg xmlns="http://www.w3.org/2000/svg" width="880" height="330" viewBox="0 0 880 330" role="img" aria-label="Margin and Margin Blood, side by side; the numbers are in bench/README.md" font-family="-apple-system,BlinkMacSystemFont,Segoe UI,Helvetica,Arial,sans-serif" font-size="13">']
    for i, (x, color, text) in enumerate([(0, rust, "Margin, in Rust"), (140, blood, "Margin Blood, in Blood (dry: with Blood Mode off)")]):
        out.append(f'<rect x="{x}" y="4" width="11" height="11" rx="3" fill="{color}"/><text x="{x + 18}" y="14" fill="{ink}">{text}</text>')
    for i, (metric, title) in enumerate(charts):
        x, y = i % 3 * 300, 48 + i // 3 * 150
        values = {v: results[metric]["values"][v]["median"] for v in names if v in results[metric]["values"]}
        most = max(values.values())
        out.append(f'<text x="{x}" y="{y + 12}" fill="{ink}" font-size="14" font-weight="600">{title}</text>')
        for j, (v, n) in enumerate(values.items()):
            top, w = y + 26 + j * 26, max(n / most * 118, 4)
            out.append(f'<text x="{x}" y="{top + 13}" fill="{soft}">{names[v]}</text>'
                       f'<path d="M{x + 72} {top}h{w - 4:.1f}a4 4 0 0 1 4 4v8a4 4 0 0 1-4 4h-{w - 4:.1f}z" fill="{rust if v in ("rust", "tuned") else blood}"/>'
                       f'<text x="{x + 80 + w:.1f}" y="{top + 13}" fill="{ink}">{cell(metric, v)}</text>')
        out.append(f'<path d="M{x + 71.5} {y + 22}v{len(values) * 26}" stroke="{axis}"/>')
    return "\n".join(out + ["</svg>"]) + "\n"

(root / "docs/benchmarks.svg").write_text(picture("#1f2328", "#59636e", "#d1d9e0", "#2f9e7d", "#a90f1b"))
(root / "docs/benchmarks-dark.svg").write_text(picture("#f0f6fc", "#9198a1", "#3d444d", "#2f9e7d", "#d8353a"))
