"""How long people wait, against the target. The numbers are docs/scorecard.md's."""

import re

from kit import ROOT
from tech import Diagram as Drawing

SHOWN = [
    ("A shop's balance", "A shop's balance"),
    ("A shop creating an order", "A shop creates an order"),
    ("Opening a checkout link", "Opening a checkout"),
    ("The till: ringing up a sale", "Ringing up a sale at the till"),
    ("The wallet home screen", "The wallet's home screen"),
    ("Sending money", "Sending money"),
    ("Paying from the wallet", "Paying from the wallet"),
    ("Paying out instantly", "Paying out instantly"),
    ("The till: the customer pays", "Paying at the till"),
]


def numbers():
    table = (ROOT / "docs/scorecard.md").read_text()
    found = re.findall(r"^\| (.+?) \| ([\d,]+) / ([\d,]+) ms \| ([\d,]+) / ([\d,]+) ms \|", table, re.MULTILINE)
    # The first table is the one the drawing is about; a later one repeats some names for a big database.
    return {name: [int(v.replace(",", "")) for v in values] for name, *values in reversed(found)}


ALT = "The slowest 1 in 100 requests against its target, in milliseconds. " + ", ".join(f"{label}: {numbers()[name][3]} of {numbers()[name][1]}" for name, label in SHOWN)


def draw(theme):
    order = sorted(SHOWN, key=lambda row: numbers()[row[0]][3])
    d = Drawing(1200, 640, theme, ALT)
    d.text(40, 78, "Fast, even for the unlucky", 25, 700)
    d.text(40, 107, "The slowest 1 in 100 requests, in milliseconds. 8 people asking at once, everything on one 4-core machine", 16.5, 400, "soft")
    d.box(916, 58, 26, 12, r=4, fill="sync", rim=None)
    d.text(950, 69, "Measured", 15.5, 500, "soft")
    d.rule(1050, 53, 1050, 75, "faint", 2.5)
    d.text(1062, 69, "Target", 15.5, 500, "soft")
    left, scale, data = 330, (1130 - 330) / 600, numbers()
    for i, (name, label) in enumerate(order):
        _, target, _median, worst = data[name]
        y = 160 + i * 51
        d.text(left - 22, y + 17, label, 17, 500, "ink", "end")
        w, r = worst * scale, 4
        d.add(f'<path d="M{left} {y}h{w - r:.1f}a{r} {r} 0 0 1 {r} {r}v14a{r} {r} 0 0 1 -{r} {r}h-{w - r:.1f}z" fill="{d.ink("sync")}"/>')
        d.text(left + w + 10, y + 17, str(worst), 17, 600, tabular=True)
        d.rule(left + target * scale, y - 6, left + target * scale, y + 28, "faint", 2.5)
        d.text(left + target * scale + 9, y + 17, str(target), 15.5, 400, "faint", tabular=True)
    d.rule(left, 148, left, 160 + 9 * 51 - 14, "rim")
    return d
