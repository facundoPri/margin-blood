#!/usr/bin/env python3
"""Writes a note of odd calculations, always the same one: to compare the engines' answers."""
import random

r = random.Random(7)
UNITS = "km mi m cm ft in kg lb oz g h min day °C °F K GB MiB L cup m² mph km/h".split()
SYMBOLS, CODES = "$ € £ ¥".split(), "USD eur GBP JPY CHF".split()
PROSE = ["We walk to the river", "see http://x.y/z", "call 10:30", "«año» İstanbul straße 5", "5 “a // b” + 3",
         "6 / 2 // half", "7 //x", "\u00a0 8 + 1\u2003", "ÉTÉ = 5", 'a "b" c "d']


def number():
    kind = r.randrange(13)
    if kind == 0: return str(r.randint(0, 20))
    if kind == 1: return str(r.randint(0, 10 ** r.randint(1, 16)))
    if kind == 2: return f"{r.random() * 10 ** r.randint(-6, 12):.{r.randint(0, 12)}f}"
    if kind == 3: return f"{r.randint(0, 99999) / 8}"
    if kind == 4: return f"{r.randint(1, 999)},{r.randint(0, 999):03}"
    if kind == 5: return f"{r.randint(1, 9)}_{r.randint(0, 999):03}.{r.randint(0, 9)}_{r.randint(0, 9)}"
    if kind == 6: return f"{r.randint(1, 99)}e{r.choice(['', '-', '+'])}{r.randint(0, 22)}"
    if kind == 7: return f"0x{r.randint(0, 1 << 40):X}"
    if kind == 8: return f".{r.randint(0, 99)}"
    if kind == 9: return f"{r.randint(1, 99)}k"
    if kind == 10: return f"{r.randint(1, 99)} million"
    if kind == 11: return f"999.99999999{r.randint(0, 99999)}"
    return f"{r.randint(1, 9)}.{r.randint(0, 99)}5"


def amount():
    p = r.random()
    if p < 0.45: return number()
    if p < 0.65: return f"{number()} {r.choice(UNITS)}"
    if p < 0.75: return r.choice(SYMBOLS) + number()
    if p < 0.82: return f"{number()} {r.choice(CODES)}"
    if p < 0.88: return number() + "%"
    if p < 0.93: return r.choice(["prev", "sum", "avg", "x", "Total Cost", "iPhone 15", "count"])
    return f"{r.choice(['sqrt', 'abs', 'round', 'floor', 'ln', 'sin'])}({number()})"


def sums():
    s = amount()
    for _ in range(r.choice([0, 0, 1, 1, 2, 3])):
        s += r.choice([" + ", " - ", " * ", " / ", "^", " mod ", " of ", " plus ", "*", "-"]) + amount()
    return f"-({s})" if r.random() < 0.1 else s


def line():
    p = r.random()
    if p < 0.03: return ""
    if p < 0.05: return "# Heading " + number()
    if p < 0.09: return r.choice(PROSE + [mark + sums() for mark in ("- [ ] ", "> ", "1. ")])
    s = sums()
    if p < 0.25: s += r.choice([" in ", " to ", " as "]) + r.choice(UNITS + CODES + ["hex", "bin", "sci", "%", "oct"])
    if p > 0.8: s = r.choice(["x", "Total Cost", "iPhone 15", "y_1", "Año"]) + " = " + s
    elif p > 0.75: s = r.choice(["Rent", "Año", "a b"]) + ": " + s
    if r.random() < 0.04: s += " // " + r.choice(["note", "a // b", "é"])
    if r.random() < 0.04: s = s.replace(" ", ' "in side" ', 1)
    return s


print("\n".join(line() for _ in range(12000)))
