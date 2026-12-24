#!/usr/bin/env python3
"""Turns assets/icons/*.svg (Lucide, 24-unit grid, stroked) into margin/glyphs.blood.

Every outline becomes quadratic strokes of six hundredths-of-a-unit numbers
(start, control, end), which is what the canvas draws.
Needs svgelements: pip install svgelements
"""
import glob, os, sys
from svgelements import SVG, Path, Shape, Line, Close, Move, CubicBezier, QuadraticBezier, Arc

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def split(c):
    """Quads for a cubic: halved until one quad is within 0.03 units."""
    p0, c1, c2, p1 = c.start, c.control1, c.control2, c.end
    err = abs((p1 - c2 * 3) + (c1 * 3 - p0)) / (12 * 3 ** 0.5)
    if err <= 0.03:
        return [(p0, (c1 * 3 + c2 * 3 - p0 - p1) * 0.25, p1)]
    m = c.point(0.5)
    a, b, d = (p0 + c1) * 0.5, (c1 + c2) * 0.5, (c2 + p1) * 0.5
    ab, bd = (a + b) * 0.5, (b + d) * 0.5
    return split(CubicBezier(p0, a, ab, m)) + split(CubicBezier(m, bd, d, p1))

def strokes(path):
    out = []
    for e in SVG.parse(path).elements():
        if not isinstance(e, Shape):
            continue
        for s in Path(e):
            if isinstance(s, Move):
                continue
            if isinstance(s, (Line, Close)):
                if s.start is None or s.end is None or abs(s.end - s.start) < 1e-6:
                    continue
                out.append((s.start, (s.start + s.end) * 0.5, s.end))
            elif isinstance(s, QuadraticBezier):
                out.append((s.start, s.control, s.end))
            elif isinstance(s, CubicBezier):
                out += split(s)
            elif isinstance(s, Arc):
                for c in s.as_cubic_curves():
                    out += split(c)
    return out

names = sorted(glob.glob(os.path.join(root, "assets/icons/*.svg")))
table, spans = [], []
for f in names:
    base = os.path.basename(f)[:-4]
    nums = [round(v * 100) for q in strokes(f) for p in q for v in (p.x, p.y)]
    spans.append(f'        "{base}" => ({len(table)}, {len(table) + len(nums)}),')
    table += nums
rows = [", ".join((f"- {-n}" if n < 0 else str(n)) for n in table[i:i + 24]) for i in range(0, len(table), 24)]
lines = ["//! Icon outlines, generated from assets/icons by scripts/icons.py. Do not edit.", "", "namespace margin", "",
         f"pub const GLYPHS: [i16; {len(table)}] = [", *(f"    {r}," for r in rows), "]", "",
         "/// Where in [[GLYPHS]] the strokes of the icon file `name` are; an empty range for an unknown name.",
         "pub fn glyph(name: str) -> (u64, u64) {", "    match name {", *spans, "        _ => (0, 0),", "    }", "}", ""]
text = "\n".join(lines)
out = os.path.join(root, "margin/glyphs.blood")
if "--check" in sys.argv:
    sys.exit(0 if open(out).read() == text else "margin/glyphs.blood is stale: run scripts/icons.py")
open(out, "w").write(text)
print(len(names), "icons,", len(text), "bytes")
