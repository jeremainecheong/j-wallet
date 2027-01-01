"""Pens, inks and lettering for the drawings in the docs.

A drawing is made twice, once on light paper and once on dark, because GitHub shows whichever suits the reader. Lettering
is turned into outlines, so it is Hanken Grotesk everywhere, also where fonts are blocked (images on GitHub are).
"""

import io
import re
from functools import cache, lru_cache
from html import escape
from itertools import groupby
from pathlib import Path

import uharfbuzz as hb
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[2]
WEB = ROOT / "web"

# The app's own colours (web/app/globals.css): sage, and neutrals with a little of it in them.
THEMES = {
    "light": {"paper": "#ffffff", "edge": "#e1e5df", "card": "#ffffff", "rim": "#d3dad0", "ink": "#161a17", "soft": "#59605a", "faint": "#767d77", "line": "#767d77",
                  "brand": "#455d49", "wash": "#edf1ea", "solid": "#455d49", "on_solid": "#ffffff"},
    "dark": {"paper": "#0f1210", "edge": "#2a302b", "card": "#171b18", "rim": "#363d37", "ink": "#f4f6f3", "soft": "#a6afa6", "faint": "#7f897f", "line": "#7f897f",
                 "brand": "#b9c8b1", "wash": "#232924", "solid": "#b9c8b1", "on_solid": "#18211a"},
}  # fmt: skip

ICONS = dict(re.findall(r'export const (\w+) = "([^"]+)"', (WEB / "components/icon-paths.ts").read_text()))
LOGO = (WEB / "components/shell/logo-paths.ts").read_text()
WORD_H, WORD = re.search(r'height: (\d+), d: "([^"]+)"', LOGO).groups()


# The one place for the typefaces. Titles and big figures are set with weight=HEAD; jwallet's own typeface, which comes from web/design/type.
# The logo is not here: it comes from web/components/shell/logo-paths.ts above.
TEXT_FONT = WEB / "public/fonts/hanken-grotesk.woff2"
HEAD_FONT, HEAD_WEIGHT = WEB / "public/fonts/jwallet-display.woff2", 700
HEAD = "head"


@lru_cache
def face(weight):
    font = TTFont(HEAD_FONT if weight == HEAD else TEXT_FONT)
    if "fvar" in font:
        font = instantiateVariableFont(font, {"wght": HEAD_WEIGHT if weight == HEAD else weight})
    font.flavor = None
    data = io.BytesIO()
    font.save(data)
    return hb.Font(hb.Face(data.getvalue()))


@lru_cache
def letters(weight):
    return TTFont(HEAD_FONT if weight == HEAD else TEXT_FONT).getBestCmap()


@cache
def shape(text, weight, tabular):
    """(glyph, advance, offset, weight) each. What the title face lacks, such as µ, comes from the text face."""
    runs = groupby(text, lambda c: weight if ord(c) in letters(weight) else HEAD_WEIGHT)
    return [glyph for w, run in runs for glyph in shape_run("".join(run), w, tabular)]


def shape_run(text, weight, tabular):
    buffer = hb.Buffer()
    buffer.add_str(text)
    buffer.guess_segment_properties()
    hb.shape(face(weight), buffer, {"kern": True, "liga": False, "tnum": tabular})
    return [(i.codepoint, p.x_advance, p.x_offset, weight) for i, p in zip(buffer.glyph_infos, buffer.glyph_positions)]


@cache
def outline(glyph, weight):
    d = face(weight).draw_glyph_with_pen
    from fontTools.pens.svgPathPen import SVGPathPen

    pen = SVGPathPen(None, ntos=lambda v: f"{v:.0f}")
    d(glyph, pen)
    return pen.getCommands()


def n(v):
    return f"{v:.2f}".rstrip("0").rstrip(".")


class Drawing:
    def __init__(self, width, height, theme, alt, panel=True):
        self.w, self.h, self.t, self.alt = width, height, THEMES[theme], alt
        self.theme, self.glyphs, self.body = theme, {}, []
        if panel:
            self.box(0.5, 0.5, width - 1, height - 1, r=22, fill="paper", rim="edge", width=1)

    def ink(self, name):
        return self.t.get(name, name)

    def add(self, svg):
        self.body.append(svg)

    # Lettering

    def measure(self, text, size, weight=400, track=0.0, tabular=False):
        return sum(a for _, a, _, _ in shape(text, weight, tabular)) * size / 1000 + track * size * max(len(text) - 1, 0)

    def text(self, x, y, text, size=18, weight=400, ink="ink", anchor="start", track=None, tabular=False):
        """One line on the baseline y. Returns its width."""
        track = (-0.012 if size >= 24 and weight != HEAD else 0) if track is None else track
        width = self.measure(text, size, weight, track, tabular)
        x -= {"start": 0, "middle": width / 2, "end": width}[anchor]
        k, at, uses = size / 1000, 0.0, []
        for glyph, advance, offset, face_of in shape(text, weight, tabular):
            d = outline(glyph, face_of)
            if d:
                name = self.glyphs.setdefault((glyph, face_of), (f"g{len(self.glyphs)}", d))[0]
                uses.append(f'<use href="#{name}" x="{n(at + offset)}"/>')
            at += advance + track * 1000
        self.add(f'<g fill="{self.ink(ink)}" transform="translate({n(x)} {n(y)}) scale({k:.4f} -{k:.4f})">{"".join(uses)}</g>')
        return width

    def lines(self, x, y, rows, size=17, lead=1.4, **kw):
        for i, row in enumerate(rows):
            if not row:
                continue
            self.text(x, y + i * size * lead, row, size, **kw)

    def label(self, x, y, text, ink="faint", anchor="start", size=13.5):
        self.text(x, y, text.upper(), size, 600, ink, anchor, track=0.09)

    # Shapes

    def box(self, x, y, w, h, r=14, fill="card", rim="rim", width=1.4, dash=None):
        extra = f' stroke-dasharray="{dash}"' if dash else ""
        stroke = f' stroke="{self.ink(rim)}" stroke-width="{width}"{extra}' if rim else ""
        self.add(f'<rect x="{n(x)}" y="{n(y)}" width="{n(w)}" height="{n(h)}" rx="{r}" fill="{self.ink(fill)}"{stroke}/>')

    def rule(self, x1, y1, x2, y2, ink="edge", width=1.4, dash=None):
        extra = f' stroke-dasharray="{dash}"' if dash else ""
        self.add(f'<path d="M{n(x1)} {n(y1)}L{n(x2)} {n(y2)}" fill="none" stroke="{self.ink(ink)}" stroke-width="{width}"{extra}/>')

    def icon(self, name, x, y, size=24, ink="ink"):
        """From the app's own set (web/components/icon-paths.ts)."""
        self.add(f'<path transform="translate({n(x)} {n(y)}) scale({n(size / 24)})" fill="{self.ink(ink)}" fill-rule="evenodd" d="{ICONS[name]}"/>')

    def lockup(self, x, y, size, ink="ink"):
        """The logo, `size` high from the flap over its j to the foot of it, centred on y."""
        k = size / float(WORD_H)
        self.add(f'<path fill="{self.ink(ink)}" transform="translate({n(x)} {n(y - size / 2)}) scale({k:.5f})" d="{WORD}"/>')

    def arrow(self, *points, ink="line", width=1.8, dash=None, r=12, both=False):
        """A line through the points with rounded corners and a slim head."""
        d = f"M{n(points[0][0])} {n(points[0][1])}"
        for before, at, after in zip(points, points[1:], points[2:]):
            a, b = toward(at, before, r), toward(at, after, r)
            d += f"L{n(a[0])} {n(a[1])}Q{n(at[0])} {n(at[1])} {n(b[0])} {n(b[1])}"
        d += f"L{n(points[-1][0])} {n(points[-1][1])}"
        extra = f' stroke-dasharray="{dash}"' if dash else ""
        self.add(f'<path d="{d}" fill="none" stroke="{self.ink(ink)}" stroke-width="{width}"{extra}/>')
        self.head(points[-2], points[-1], ink)
        if both:
            self.head(points[1], points[0], ink)

    HEAD_LENGTH = 11

    def head(self, start, end, ink):
        long = self.HEAD_LENGTH
        (bx, by), (x, y) = toward(end, start, long), end
        px, py = (by - y) * 0.42, (x - bx) * 0.42
        mx, my = toward(end, start, long * 0.74)
        self.add(f'<path d="M{n(x)} {n(y)}L{n(bx + px)} {n(by + py)}L{n(mx)} {n(my)}L{n(bx - px)} {n(by - py)}Z" fill="{self.ink(ink)}"/>')

    def note(self, x, y, text, size=15.5, ink="soft", weight=500, on="paper"):
        """Words that sit on a line, with the line cut behind them."""
        w = self.measure(text, size, weight)
        self.box(x - w / 2 - 7, y - size * 0.75, w + 14, size * 1.5, r=4, fill=on, rim=None)
        self.text(x, y + size * 0.35, text, size, weight, ink, "middle")

    def step(self, x, y, number, r=13):
        self.add(f'<circle cx="{n(x)}" cy="{n(y)}" r="{r}" fill="{self.ink("solid")}"/>')
        self.text(x, y + 5, str(number), 14.5, 600, "on_solid", "middle")

    def svg(self):
        glyphs = "".join(f'<path id="{name}" d="{d}"/>' for name, d in self.glyphs.values())
        return (
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}" viewBox="0 0 {self.w} {self.h}" role="img" '
            f'aria-label="{escape(self.alt, quote=True)}"><defs>{glyphs}</defs>\n' + "\n".join(self.body) + "\n</svg>\n"
        )


def toward(a, b, distance):
    """The point `distance` from a on the way to b."""
    dx, dy = b[0] - a[0], b[1] - a[1]
    length = (dx * dx + dy * dy) ** 0.5 or 1
    k = min(distance, length / 2 if length < distance * 2 else distance) / length
    return a[0] + dx * k, a[1] + dy * k
