"""Technical diagrams: real product logos, boundaries drawn as boxes, and labelled connections.

Logos live in logos/ (see its README for where they come from). `check` finds what a person would notice: words on top of
words, or a line running through them. build.py prints what it finds.
"""

import base64
import itertools
import re
from functools import lru_cache
from pathlib import Path

from kit import Drawing, n

LOGOS = Path(__file__).resolve().parent / "logos"
FULL = ("aws-", "oci-")  # these come as finished tiles

COLOURS = {
    "light": {"paper": "#ffffff", "edge": "#e1e5df", "ink": "#161a17", "soft": "#59605a", "faint": "#767d77", "line": "#59605a", "tile": "#ffffff",
                  "tile_rim": "#d3dad0", "panel": "#f4f6f2", "sync": "#2f62ad", "event": "#8f3a7d", "watch": "#a8690a", "outside": "#59605a", "good": "#1b7a46",
                  "bad": "#b80f0c", "bar": "#dce3d8",
                  "aws": "#232f3e", "vpc": "#8c4fff", "subnet": "#7aa116", "region": "#00a4a6", "oracle": "#c74634", "box": "#ed7100", "cluster": "#326ce5",
                  "docker": "#1d7fc4", "app": "#455d49", "data": "#8f3a7d"},
    "dark": {"paper": "#0f1210", "edge": "#2a302b", "ink": "#f4f6f3", "soft": "#a6afa6", "faint": "#7f897f", "line": "#8f998f", "tile": "#ffffff",
                 "tile_rim": "#ffffff", "panel": "#171b18", "sync": "#6b9cea", "event": "#d27fbd", "watch": "#cf9836", "outside": "#8f998f", "good": "#62c48d",
                 "bad": "#f0776a", "bar": "#2c352d",
                 "aws": "#c5ced8", "vpc": "#a97bff", "subnet": "#9cc43a", "region": "#2cc5c7", "oracle": "#ee7564", "box": "#ff9a3d", "cluster": "#7ba4f7",
                 "docker": "#58b4f5", "app": "#b9c8b1", "data": "#d27fbd"},
}  # fmt: skip


@lru_cache
def logo(name):
    """(view box, drawing) with ids that cannot meet another logo's."""
    file = LOGOS / f"{name}.svg"
    if not file.exists():
        data = base64.b64encode((LOGOS / f"{name}.png").read_bytes()).decode()
        return "0 0 100 100", f'<image width="100" height="100" href="data:image/png;base64,{data}"/>'
    svg = re.sub(r"<\?xml.*?\?>|<!--.*?-->|<title>.*?</title>", "", file.read_text(), flags=re.DOTALL)
    head, body = re.search(r"<svg([^>]*)>(.*)</svg>", svg, re.DOTALL).groups()
    box = re.search(r'viewBox="([^"]+)"', head)
    size = [re.search(rf'\b{side}="([\d.]+)', head) for side in ("width", "height")]
    body = re.sub(r'\bid="', f'id="{name}-', body)
    body = re.sub(r'(url\(#|href="#)', rf"\g<1>{name}-", body)
    fill = re.search(r'\bfill="[^"]+"', head)
    return box[1] if box else f"0 0 {size[0][1]} {size[1][1]}", f"<g {fill[0]}>{body}</g>" if fill else body


class Node:
    """Something with a logo. L, R, T and B are where lines meet it."""

    def __init__(self, x, y, size, bottom):
        self.x, self.y, h = x, y, size / 2 + 4
        self.L, self.R, self.T, self.B = (x - h, y), (x + h, y), (x, y - h), (x, bottom)


class Diagram(Drawing):
    def __init__(self, width, height, theme, alt):
        self.words, self.wires, self.tiles, self.logos = [], [], [], {}
        super().__init__(width, height, theme, alt, panel=False)
        self.t = {**self.t, **COLOURS[theme]}
        self.box(0.5, 0.5, width - 1, height - 1, r=12, fill="paper", rim="edge", width=1)

    # Words are remembered, so that check can see what they touch

    def text(self, x, y, text, size=18, weight=400, ink="ink", anchor="start", track=None, tabular=False):
        if not text:
            return 0
        width = super().text(x, y, text, size, weight, ink, anchor, track, tabular)
        left = x - {"start": 0, "middle": width / 2, "end": width}[anchor]
        self.words.append((left, y - size * 0.74, left + width, y + size * 0.2, text))
        return width

    def logo(self, name, x, y, size):
        box, body = logo(name)
        self.logos[name] = f'<symbol id="logo-{name}" viewBox="{box}">{body}</symbol>'
        self.add(f'<use href="#logo-{name}" x="{n(x)}" y="{n(y)}" width="{n(size)}" height="{n(size)}"/>')

    def tile(self, name, x, y, size, rim="tile_rim", glyph=None):
        """A logo on a white tile, x and y being its centre. `glyph`: one of our own icons instead of a logo."""
        a, b = x - size / 2, y - size / 2
        self.tiles.append((a, b, a + size, b + size))
        if name and name.startswith("oci-"):
            self.box(a, b, size, size, r=3, fill="#c74634", rim=None)
            return self.logo(name, a + size * 0.1, b + size * 0.1, size * 0.8)
        if name and name.startswith("aws-"):
            if name in ("aws-igw", "aws-ebs"):
                self.box(a, b, size, size, r=3, fill="tile", rim=None)
                return self.logo(name, a + 4, b + 4, size - 8)
            return self.logo(name, a, b, size)
        self.box(a, b, size, size, r=size * 0.17, fill="tile", rim=rim, width=1.5)
        if glyph:
            self.icon(glyph, x - size * 0.27, y - size * 0.27, size * 0.54, "#455d49")
        else:
            self.logo(name, x - size * 0.31, y - size * 0.31, size * 0.62)

    def node(self, x, y, name, title, sub=(), size=62, glyph=None, badge=None, side=False, rim="tile_rim", title_size=18, sub_size=15.5):
        """A tile with its name under it, or beside it."""
        self.tile(name, x, y, size, rim, glyph)
        if badge:
            self.tile(badge, x + size / 2 - 1, y - size / 2 + 3, 27)
        sub = [sub] if isinstance(sub, str) else sub
        if side:
            top = y + title_size * 0.35 - len(sub) * sub_size * 0.62
            self.text(x + size / 2 + 13, top, title, title_size, 600)
            for i, row in enumerate(sub):
                self.text(x + size / 2 + 13, top + (i + 1) * sub_size * 1.28, row, sub_size, 400, "soft")
            return Node(x, y, size, y + size / 2 + 4)
        at = y + size / 2 + title_size * 1.15
        self.text(x, at, title, title_size, 600, "ink", "middle")
        for i, row in enumerate(sub):
            self.text(x, at + (i + 1) * sub_size * 1.27, row, sub_size, 400, "soft", "middle")
        return Node(x, y, size, at + len(sub) * sub_size * 1.27 + 8)

    def group(self, x, y, w, h, title, ink, name=None, glyph=None, dash=None, fill=None, width=1.6):
        """A boundary: a network, a machine, a cluster. A light wash of its colour, so that what is inside reads as one thing."""
        r = min(14, h / 4)
        self.box(x, y, w, h, r=n(r), fill="paper", rim=None)
        self.add(f'<rect x="{n(x)}" y="{n(y)}" width="{n(w)}" height="{n(h)}" rx="{n(r)}" fill="{self.ink(fill or ink)}" fill-opacity="{1 if fill else 0.055}"/>')
        edge = f' stroke-dasharray="{dash}"' if dash else ""
        self.add(f'<rect x="{n(x)}" y="{n(y)}" width="{n(w)}" height="{n(h)}" rx="{n(r)}" fill="none" stroke="{self.ink(ink)}" stroke-opacity="{0.75 if dash else 0.4}" stroke-width="{width}"{edge}/>')
        at = x + 14
        if name:
            if name.startswith("aws-"):
                self.logo(name, x + 8, y + 7, 24)
            elif name.startswith("oci-"):
                self.box(x + 8, y + 7, 24, 24, r=4, fill="#c74634", rim=None)
                self.logo(name, x + 10, y + 9, 20)
            else:
                self.box(x + 8, y + 7, 24, 24, r=5, fill="tile", rim="tile_rim", width=1)
                self.logo(name, x + 12, y + 11, 16)
            at = x + 41
        elif glyph:
            self.icon(glyph, x + 11, y + 9, 20, ink)
            at = x + 39
        self.text(at, y + 24.5, title, 16, 600, ink)

    def panel(self, x, y, w, h, title=None, rows=(), size=15):
        self.box(x, y, w, h, r=12, fill="panel", rim=None)
        if title:
            self.text(x + 16, y + 28, title, 17, 600)
        for i, row in enumerate(rows):
            self.text(x + 16, y + (53 if title else 27) + i * size * 1.42, row, size, 400, "soft")

    def wire(self, *points, ink="line", dash=None, label=None, at=None, number=None, both=False, width=2.1, size=15):
        """A connection. The label sits on the longest stretch, or at `at`."""
        self.wires.append((points, label))
        self.arrow(*points, ink=ink, width=width, dash=dash, r=11, both=both)
        (ax, ay), (bx, by) = max(itertools.pairwise(points), key=lambda s: abs(s[0][0] - s[1][0]) + abs(s[0][1] - s[1][1]))
        x, y = at or ((ax + bx) / 2, (ay + by) / 2)
        if label:
            rows = [label] if isinstance(label, str) else label
            w = max(self.measure(row, size, 500) for row in rows)
            h = len(rows) * size * 1.25
            self.box(x - w / 2 - 8, y - h / 2 - 2, w + 16, h + 4, r=10, fill="paper", rim=None)
            for i, row in enumerate(rows):
                self.text(x, y - h / 2 + size * 0.95 + i * size * 1.25, row, size, 500, ink, "middle")
        if number:
            (ax, ay), (bx, by) = points[:2]
            self.number(ax + 15 * ((bx > ax) - (bx < ax)), ay + 15 * ((by > ay) - (by < ay)), number)

    def number(self, x, y, value, r=12):
        self.add(f'<circle cx="{n(x)}" cy="{n(y)}" r="{r}" fill="{self.ink("app")}"/>')
        super().text(x, y + 5, str(value), 14.5, 700, "paper", "middle")

    def legend(self, x, y, *entries):
        for ink, dash, words in entries:
            self.arrow((x, y), (x + 40, y), ink=ink, dash=dash, width=1.9)
            x += 50 + self.text(x + 50, y + 5, words, 15, 400, "soft") + 30

    def check(self):
        """What overlaps, in words."""
        found = []
        for i, a in enumerate(self.words):
            if a[0] < 6 or a[2] > self.w - 6 or a[1] < 4 or a[3] > self.h - 4:
                found.append(f"outside: {a[4]}")
            for b in self.words[i + 1 :]:
                if a[0] < b[2] - 1 and b[0] < a[2] - 1 and a[1] < b[3] - 1 and b[1] < a[3] - 1:
                    found.append(f"on top of each other: {a[4]} / {b[4]}")
            for t in self.tiles:
                if a[0] < t[2] and t[0] < a[2] and a[1] < t[3] and t[1] < a[3]:
                    found.append(f"on a logo: {a[4]}")
        for points, label in self.wires:
            own = [label] if isinstance(label, str) else label or []
            for (ax, ay), (bx, by) in itertools.pairwise(points):
                box = min(ax, bx), min(ay, by), max(ax, bx), max(ay, by)
                for w in self.words:
                    if w[4] not in own and box[0] < w[2] and w[0] < box[2] and box[1] < w[3] and w[1] < box[3]:
                        found.append(f"line through: {w[4]}")
                for t in self.tiles:
                    if box[0] < t[2] - 2 and t[0] + 2 < box[2] and box[1] < t[3] - 2 and t[1] + 2 < box[3]:
                        found.append(f"line through a logo at {t[0]:.0f},{t[1]:.0f}")
        return found

    def svg(self):
        return super().svg().replace("<defs>", "<defs>" + "".join(self.logos.values()), 1)
