"""A street of shops, engraved like the vignettes: pip install -r requirements.txt && python3 street.py

Every house is its own drawing, so the homepage can line them up and a shop's card in the wallet can show the one that suits it.
Writes web/public/art/street/*.webp: ink over paint, clear around it, one picture a house.
"""
import pathlib
import sys
from concurrent.futures import ProcessPoolExecutor
from io import BytesIO

import cairosvg
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from PIL import Image

from vignettes import *

HERE = pathlib.Path(__file__).resolve().parent
FONT = instancer.instantiateVariableFont(TTFont(HERE.parents[1] / "public/fonts/hanken-grotesk.woff2"), {"wght": 800})
GROUND = 200          # every house stands on this line
SCALE = 6             # pixels to one unit
D = {}


# What each house is painted with: wall, front (sign and trim), cloth of the awning, door. Everything else is the same all along.
PAINT = {
    "books": ("#d97b5b", "#174f45", "#174f45", "#e9b44c"),
    "barber": ("#a9d3e0", "#fffaf0", "#d8412f", "#d8412f"),
    "bakery": ("#f8d79a", "#fffaf0", "#e2553a", "#2f6f73"),
    "records": ("#27406b", "#ffc93c", "#ffc93c", "#f0633e"),
    "flowers": ("#f6b8b0", "#fffaf0", "#2f8f5b", "#1f5c46"),
    "cycles": ("#ffc93c", "#1c3f5f", "#1c3f5f", "#e2553a"),
    "ceramics": ("#f3ead9", "#fffaf0", "#2b62b8", "#2b62b8"),
    "tea": ("#a8d5ba", "#174f45", "#f8f0dc", "#c8452f"),
    "home": ("#bcd6a4", "#c8452f", "#ef8a5b", "#fffaf0"),
    "clothes": ("#f0a27a", "#3a2f4a", "#3a2f4a", "#a9d3e0"),
}
SAME = {"paper": "#fffaf0", "glass": "#cfe9f2", "inside": "#fbe3b0", "leaf": "#4fa36a", "pot": "#d9744f", "ink": "#111113"}
WARES = ("#e2553a", "#ffc93c", "#2f8f5b", "#2b62b8", "#f6b8b0", "#fffaf0", "#2f6f73", "#ef8a5b")


class Painted(Plate):
    """A plate that also remembers what lies under the ink: every shape put down keeps its colour, in order."""
    def __init__(self, name):
        super().__init__(); self.paint = dict(zip(("wall", "front", "cloth", "door"), PAINT[name]), **SAME); self.under = []; self.role = "paper"; self.ware = 0

    def put(self, shape, *ink, gap=0, hold=None, on=None):
        on = on or self.role
        if on == "ware": color = WARES[self.ware % len(WARES)]; self.ware += 3
        else: color = self.paint.get(on, on)
        self.under.append((pp(shape), color)); return super().put(shape, *ink, gap=gap)

    def light(self, shape):     # paper-coloured, over whatever is there
        self.under.append((pp(shape), SAME["paper"])); self.cut(shape)


def painted(role):              # everything a part puts down is in its colour, unless it says otherwise
    def wrap(draw):
        def go(p, *a, **k):
            before, p.role = p.role, role
            try: return draw(p, *a, **k)
            finally: p.role = before
        return go
    return wrap


def house(name, width):
    def keep(draw):
        D[name] = (width, draw)
        return draw
    return keep


def words(text, x, y, size, track=.06):       # set in the app's own typeface, middle at x, foot at y
    glyphs, cmap, k = FONT.getGlyphSet(), FONT.getBestCmap(), size / FONT["head"].unitsPerEm
    wide = sum(glyphs[cmap[ord(c)]].width * k + size * track for c in text) - size * track
    at, pen = x - wide / 2, Path()
    for c in text:
        g = glyphs[cmap[ord(c)]]
        g.draw(TransformPen(pen.getPen(glyphSet=glyphs), (k, 0, 0, -k, at, y)))
        at += g.width * k + size * track
    pen.convertConicsToQuads(.01)
    return union(pen)


def box(x, y, w, h): return f"M{x} {y}H{x+w}V{y+h}H{x}Z"
def flat(t): return lambda u, v: t
def slab(p, x, y, w, h, tone=0, t=.8, s=.7, ang=0, sp=1.7, gap=.3, lo=.05):
    d = box(x, y, w, h); p.put(d, edge(d, t, s), *([hatch(d, flat(tone) if not callable(tone) else tone, ang, sp, 0, 5, lo)] if tone else []), gap=gap)


@painted("wall")
def bricks(p, x, y, w, h, tone=.3, course=3.4):      # courses, with a dark brick now and then
    d = box(x, y, w, h); p.put(d, edge(d, 1.1, 1.2)); n = int(h / course)
    for i in range(1, n): p.add(box(x, y + i * course, w, .36))
    for i in range(n):
        for j in range(int(w / 7.4) + 1):
            k = (i * 7 + j * 13 + i * j) % 11; bx = x + j * 7.4 + (3.7 if i % 2 else 0)
            if x < bx < x + w: p.add(box(bx, y + i * course, .34, course))
            if k < 3 and bx > x and bx + 7.4 < x + w: b = box(bx + .7, y + i * course + .8, 6, course - 1.3); p.add(hatch(b, flat(tone + .14 * k), 0, .9, 0, 3, .2))


@painted("wall")
def boards(p, x, y, w, h, tone=.2, ang=0, sp=2.6):
    d = box(x, y, w, h); p.put(d, edge(d, 1.1, 1.2), hatch(d, lambda u, v: lerp(tone * .5, tone * 1.7, u), ang, sp, 0, 5))


@painted("glass")
def pane(p, x, y, w, h, bars=(1, 1), dark=.6, arch=False):   # a window with the sky in it
    d = f"M{x} {y+h}V{y+w*.32}C{x} {y-w*.12} {x+w} {y-w*.12} {x+w} {y+w*.32}V{y+h}Z" if arch else box(x, y, w, h)
    p.put(d, edge(d, 1, .9), hatch(d, lambda u, v: lerp(dark, dark * .25, u * .55 + v * .55), 58, 1.9, 0, 5), gap=.8)
    keep = pp(d)
    shine = (inter(union(parse(f"M{x+w*.15} {y+h}L{x+w*.62} {y}H{x+w*.78}L{x+w*.31} {y+h}Z")), keep)); p.cut(shine); p.under.append((shine, "#ffffffb0"))
    for i in range(1, bars[0] + 1): b = box(x + w * i / (bars[0] + 1) - .5, y, 1, h); p.put(b, b, gap=.3)
    for i in range(1, bars[1] + 1): b = box(x, y + h * i / (bars[1] + 1) - .5, w, 1); p.put(b, b, gap=.3)
    p.add(edge(d, 1, .9)); slab(p, x - 1.8, y + h, w + 3.6, 2.2, gap=.3)


@painted("front")
def cornice(p, x, y, w, teeth=True):
    slab(p, x - 3, y, w + 6, 3.4, .15); slab(p, x - 1.6, y + 3.4, w + 3.2, 2.2, .7, sp=1.2)
    if teeth:
        n = int(w / 4.6)
        for i in range(n): slab(p, x + 1 + i * (w - 2) / n, y + 5.8, 2.1, 2.8, gap=.2, t=.5, s=.5)


@painted("front")
def sign(p, x, y, w, h, text, dark=True, size=None):
    d = rr(x, y, w, h, .8); t = words(text, x + w / 2, y + h / 2 + (size or h * .62) * .36, size or h * .62)
    p.put(d, edge(d, .9, .8), gap=.6)
    if dark: p.light(union(t, edge(rr(x + 1.1, y + 1.1, w - 2.2, h - 2.2, .5), .3, 0)))
    else: p.add(t, edge(rr(x + 1.1, y + 1.1, w - 2.2, h - 2.2, .5), .3, 0))


@painted("paper")
def awning(p, x, y, w, drop, n, out=4, round_=True):
    a, b = w / n, (w + 2 * out) / n
    for i in range(n):
        t, l = x + i * a, x - out + i * b; k = 4.6 if round_ else 0
        s = f"M{t:.2f} {y}H{t+a:.2f}L{l+b:.2f} {y+drop}C{l+b:.2f} {y+drop+k} {l:.2f} {y+drop+k} {l:.2f} {y+drop}Z"
        p.put(s, edge(s, .7, .7), hatch(s, lambda u, v: lerp(.05, .5, v), .9, 1.83, 0, 5, .02, .31), gap=.25, on="cloth" if i % 2 else "paper")
    b = box(x - 1, y - 1.6, w + 2, 1.8); p.put(b, b, gap=.3)


@painted("cloth")
def shutter(p, x, y, w, drop):       # a flat cloth blind, one tone
    s = f"M{x} {y}H{x+w}L{x+w+5} {y+drop}H{x-5}Z"; p.put(s, edge(s, .9, .8), hatch(s, lambda u, v: lerp(.86, .6, v), 0, 1.5, 0, 5), gap=.5)
    n = int((w + 10) / 4)
    for i in range(n): f = f"M{x-5+i*(w+10)/n:.2f} {y+drop}h{(w+10)/n:.2f}v2.6c0 1.6 -{(w+10)/n:.2f} 1.6 -{(w+10)/n:.2f} 0Z"; p.put(f, edge(f, .5, .5), gap=.1)


@painted("door")
def door(p, x, y, w, glass=.55, tone=.7, open_=True, arch=False):
    h = GROUND - y; slab(p, x - 1.6, y - 1.6, w + 3.2, h + 1.6, 0, 1, .9, gap=.6); d = box(x, y, w, h); p.put(d, edge(d, 1, .9), hatch(d, lambda u, v: lerp(tone * .2, tone * .7, u), 90, 1.6, 0, 5), gap=.4)
    g = rr(x + w * .16, y + 3, w * .68, h * glass, .8); p.put(g, edge(g, .8, .6), hatch(g, lambda u, v: lerp(.36, .06, u), 58, 1.8, 0, 5), gap=.4, on="glass")
    if open_: t = rr(x + w * .19, y + 3 + h * glass * .4, w * .62, 5, .7); p.put(t, edge(t, .6, .5), words("OPEN", x + w / 2, y + 3 + h * glass * .4 + 3.45, 2.5, .03), gap=.5, on="paper")
    b = box(x + w * .14, y + h * (glass + .14), w * .72, h * (.8 - glass)); p.put(b, edge(b, .6, .5), hatch(b, flat(.5), 90, 1.4, 0, 3), gap=.3)
    k = ell(x + w * .9, y + h * .58, 1); p.put(k, k, gap=.4); slab(p, x - 3, GROUND - 2, w + 6, 2)


@painted("inside")
def show(p, x, y, w, h, tone=.5):     # the shop window: dark inside, wares go on top of it
    d = box(x, y, w, h); p.put(d, edge(d, 1.3, 1.1), hatch(d, lambda u, v: lerp(tone * 1.1, tone * .25, v), 0, 1.7, 0, 5), gap=.9)


def glint(p, x, y, w, h):
    for a, b in ((.72, .05), (.84, .03)): p.under.append((inter(parse(f"M{x+w*(a-.2)} {y+h}L{x+w*a} {y}H{x+w*(a+b)}L{x+w*(a-.2+b)} {y+h}Z"), pp(box(x, y, w, h))), "#ffffff8c"))


@painted("leaf")
def tub(p, x, r=5, tall=14, leaves=7):     # a plant by the door
    y = GROUND - 9
    for i in range(leaves):
        a = -62 + 124 * i / (leaves - 1); l = moved(ell(x, y - tall * .55, r * .42, tall * .55), a, cx=x, cy=y)
        p.put(l, edge(l, .6, .6), hatch(l, lambda u, v: lerp(.3, .8, u), a + 35, 1.3, 0, 4), gap=.35)
    p.role = "pot"; b = f"M{x-r} {y}H{x+r}L{x+r*.78} {GROUND}H{x-r*.78}Z"; p.put(b, edge(b, .9, .9), hatch(b, cyl, 90, 1.5, 0, 5), gap=.5); slab(p, x - r - .8, y - 1.6, 2 * r + 1.6, 2.6)


@painted("ink")
def lamp(p, x, y, arm=1):          # a shop lamp over the sign
    p.add(line(f"M{x} {y}C{x} {y-5} {x+arm*5} {y-6} {x+arm*5} {y-1}", .9)); s = f"M{x+arm*5-3} {y+2.6}C{x+arm*5-3} {y-1} {x+arm*5+3} {y-1} {x+arm*5+3} {y+2.6}Z"; p.put(s, s, gap=.4)


@painted("front")
def base(p, x, y, w): slab(p, x, y, w, GROUND - y, .55, sp=1.5)


@house("books", 108)
def _():
    p = Painted("books"); bricks(p, 4, 62, 100, 138); cornice(p, 4, 56, 100)
    for x in (14, 43, 72): pane(p, x, 74, 22, 32, (1, 1))
    p.role = "front"; slab(p, 2, 122, 104, 78, 0, 1.1, 1); p.role = "paper"; sign(p, 6, 126, 96, 14, "BOOKS")
    show(p, 9, 145, 62, 42, .74)
    for row, y in enumerate((158, 171, 184.4)):
        x, i = 11.2, row * 5
        while x < 66:
            w = (2.6, 3.6, 2.2, 4.2, 3)[i % 5]; h = (10, 8.4, 9.4, 7.6, 10.4, 9)[i * 3 % 6]; b = box(x, y - h, w, h); t = (0, .5, 1, .22, 0, .75, .4)[i * 5 % 7]
            if i % 13 == 7: b = moved(b, 14, cx=x + w, cy=y); x += 2.4
            p.put(b, edge(b, .5, .45), *([hatch(b, flat(t * .5), 0, 1.1, 0, 3)] if t else []), gap=.35, on="ware"); x += w + .6; i += 1
        slab(p, 9.8, y, 60.4, 1.5, gap=.3)
    glint(p, 9, 145, 62, 42); base(p, 6, 189, 68); door(p, 80, 148, 19)
    p.role = "ware"
    for i, (w, t) in enumerate(((13, .2), (11, .8), (12, 0))): slab(p, 14 + i * .8, 186.6 - 0 - 2.6 * i, w, 2.4, 0, gap=.3)
    return p


@house("barber", 78)
def _():
    p = Painted("barber"); boards(p, 4, 92, 70, 108, .2); cornice(p, 4, 86, 70, False)
    pane(p, 13, 102, 19, 26, (0, 1)); pane(p, 46, 102, 19, 26, (0, 1))
    sign(p, 6, 135, 66, 13, "BARBER", False); show(p, 24, 153, 28, 34, .66)
    c = "M33 187V180H31.6C30.4 180 30 179 30 178V166C30 163.6 31 163 32.6 163H34.4C36 163 36.6 164 36.6 166V174H43C45 174 45.6 175 45.6 177V187Z"; p.put(c, edge(c, .8, .8), hatch(c, lambda u, v: lerp(.05, .5, u), 90, 1.4, 0, 4), gap=.6, on="#d8412f")
    m = rr(39, 157, 9, 13, 1); p.put(m, edge(m, .8, .6), gap=.5, on="glass"); glint(p, 24, 153, 28, 34); base(p, 20, 189, 34); door(p, 56, 153, 14)
    pole = rr(9, 154, 7.4, 30, 1); p.put(pole, edge(pole, .8, .7), gap=.8)
    for i in range(-1, 7): s = inter(parse(f"M9 {158+i*5.4}L16.4 {152.6+i*5.4}V{155.4+i*5.4}L9 {160.8+i*5.4}Z"), pp(pole)); p.add(edge(s, .3, 0)); p.under.append((s, ("#d8412f", "#2b62b8")[i % 2]))
    for y in (150.6, 183.4): slab(p, 7.6, y, 10.2, 3.6, .8, sp=1.1)
    b = ell(12.7, 148.6, 3.4, 3); p.put(b, edge(b, .8, .7), gap=.4)
    return p


@house("bakery", 100)
def _():
    p = Painted("bakery"); d = "M4 200V84C4 78 20 78 24 70C30 58 70 58 76 70C80 78 96 78 96 84V200Z"; p.put(d, edge(d, 1.3, 1.3), hatch(d, lambda u, v: lerp(.06, .3, u), 0, 2.6, 0, 7), on="wall")
    r = ell(50, 80, 8, 8); p.put(r, edge(r, 1, .9), hatch(r, lambda u, v: lerp(.7, .2, u), 58, 1.7, 0, 5), gap=.8, on="glass"); p.put(box(49.5, 72, 1, 16), box(49.5, 72, 1, 16), box(42, 79.5, 16, 1), gap=.2)
    for x in (12, 39, 66): pane(p, x, 98, 22, 25, (1, 0), arch=True)
    slab(p, 4, 132, 92, 3, .2); show(p, 9, 152, 56, 35, .7)
    for y, row in ((168, [(16, 6), (30, 6), (44, 6), (58, 5)]), (183, [(18, 7.4), (36, 7.4), (54, 7.4)])):
        for x, w in row:
            l = f"M{x-w} {y}C{x-w-1.4} {y-w*1.05} {x+w+1.4} {y-w*1.05} {x+w} {y}Z"; p.put(l, edge(l, .7, .8), hatch(l, lambda u, v: lerp(.02, .55, v), 0, 1.3, 1, 4), gap=.5, on="#dd9444")
            for k in (-.4, 0, .4): p.add(G(f"M{x+w*k-1.2:.2f} {y-1.6}C{x+w*k-1:.2f} {y-3.4} {x+w*k+.6:.2f} {y-4.6} {x+w*k+1.6:.2f} {y-5.2}", .9))
        slab(p, 9.8, y, 54.4, 1.4, gap=.3)
    glint(p, 9, 152, 56, 35); base(p, 6, 189, 62); door(p, 74, 153, 17); awning(p, 6.3, 136.2, 87.4, 12, 8)
    t = words("BAKERY", 50, 130, 8); q = Path(t); q.stroke(2.4, LineCap.ROUND_CAP, LineJoin.ROUND_JOIN, 4); q.convertConicsToQuads(.01); p.ink = minus(p.ink, union(q, t)); p.add(t)
    return p


@house("records", 82)
def _():
    p = Painted("records"); d = box(4, 74, 74, 126); p.put(d, edge(d, 1.2, 1.2), hatch(d, lambda u, v: lerp(.15, .5, u), 90, 2.4, 0, 3), on="wall"); cornice(p, 4, 68, 74, False)
    for y in (84, 106): pane(p, 12, y, 25, 16, (2, 0), .3); pane(p, 45, y, 25, 16, (2, 0), .3)
    sign(p, 7, 130, 68, 15, "RECORDS", False); show(p, 9, 150, 44, 37, .3)
    for i, (x, y) in enumerate(((18, 160), (31, 160), (44, 160), (18, 175.6), (31, 175.6), (44, 175.6))):
        s = box(x - 5.6, y - 5.6, 11.2, 11.2); p.put(s, edge(s, .6, .5), *([hatch(s, flat((.0, .8, .3, .6, .0, .45)[i]), 45 if i % 2 else 0, 1.2, 0, 3)] if i not in (0, 2, 4) else []), gap=.4, on="ware")
        if i in (0, 4, 2): e = ell(x, y, 4.2); p.put(e, e, gap=.3); p.cut(edge(ell(x, y, 3.1), .24, 0), edge(ell(x, y, 2.2), .24, 0), ell(x, y, 1.1)); p.add(ell(x, y, .35))
    glint(p, 9, 150, 44, 37); base(p, 6, 189, 50); door(p, 59, 153, 15, tone=.2); lamp(p, 14, 130); lamp(p, 60, 130)
    return p


@house("flowers", 96)
def _():
    p = Painted("flowers"); bricks(p, 4, 100, 88, 100, .2, 3.8); g = "M2 100L48 66L94 100Z"; p.put(g, edge(g, 1.2, .1), hatch(g, lambda u, v: lerp(.12, .4, u), 0, 2.2, 0, 5), on="wall"); pane(p, 40, 82, 16, 14, (1, 0))
    for x in (13, 60): pane(p, x, 108, 23, 19, (1, 0))
    for x in (13, 60):
        for i in range(6): l = moved(ell(x + 2 + i * 3.8, 126, 1.5, 3.4), (-24, 10, 28, -14, 18, -6)[i], cx=x + 2 + i * 3.8, cy=129); p.put(l, edge(l, .5, .5), hatch(l, flat(.3), 40, 1, 0, 3), gap=.3, on="leaf")
        p.role = "pot"; slab(p, x - 1.4, 129, 26, 4, .4, sp=1.2); p.role = "paper"
    show(p, 9, 154, 50, 33, .62); door(p, 70, 154, 16, tone=.45)
    for i, (x, h) in enumerate(((15, 15), (23, 20), (31, 16), (40, 21), (48, 15), (54, 18))):
        p.put(line(f"M{x} 183V{184-h}", 1), line(f"M{x} 183V{184-h}", .8), gap=.4)
        for k in (-1, 1): l = moved(ell(x, 178, 1.4, 3.6), 44 * k, cx=x, cy=181.6); p.put(l, edge(l, .5, .5), gap=.3, on="leaf")
        for a in range(0, 360, 60 if i % 2 else 72): l = moved(ell(x, 184 - h - 2.5, 1.4, 2.4), a, cx=x, cy=184 - h); p.put(l, edge(l, .45, .4), gap=.2, on=("#e2553a", "#ffc93c", "#fffaf0")[i % 3])
        p.put(ell(x, 184 - h, 1.3), ell(x, 184 - h, 1.3), gap=.3)
    p.role = "pot"; slab(p, 9.8, 182, 48.4, 4.6, .4, sp=1.2); p.role = "paper"; glint(p, 9, 154, 50, 33); base(p, 6, 189, 56); awning(p, 6, 137, 84, 13, 8); 
    tub(p, 64, 4.4, 13); tub(p, 11, 4.4, 14)
    return p


@house("cycles", 104)
def _():
    p = Painted("cycles"); boards(p, 4, 88, 96, 112, .28, 90, 2.8); cornice(p, 4, 82, 96)
    d = "M14 98H90V122H14Z"; p.put(d, edge(d, 1.1, 1), gap=.6)
    for i in range(4): pane(p, 17.6 + i * 18, 101, 14.6, 17, (0, 1), .5)
    sign(p, 8, 128, 88, 14, "CYCLES"); show(p, 9, 147, 62, 40, .16)
    def wheel(x, y, r):
        p.add(edge(ell(x, y, r), 1.3, .2), edge(ell(x, y, r - 1.9), .3, 0), ell(x, y, 1.1)); [p.add(line(f"M{x} {y}L{x+(r-1)*math.cos(a):.2f} {y+(r-1)*math.sin(a):.2f}", .28)) for a in [math.pi * i / 7 for i in range(14)]]
    wheel(24, 175, 10.6); wheel(55, 175, 10.6)
    for q in ("M24 175L31 160H48L55 175", "M31 160L39 175H24", "M39 175L48 160", "M39 175L30 156.4", "M46.6 156L48 160", "M46.6 156C49 153.8 52 154.6 52 157"): p.add(line(q, 1.5))
    p.add(line("M26.6 156H33.4", 2.2), edge(ell(39, 175, 2.7), .9, 0)); glint(p, 9, 147, 62, 40); base(p, 6, 189, 68); door(p, 79, 151, 17)
    return p


@house("ceramics", 84)
def _():
    p = Painted("ceramics"); d = box(4, 108, 76, 92); p.put(d, edge(d, 1.2, 1.3), hatch(d, lambda u, v: lerp(.04, .2, u), 0, 3, 0, 5), on="wall"); cornice(p, 4, 102, 76)
    c = words("CERAMICS", 42, 128, 9.6); q = Path(c); q.stroke(2.4, LineCap.ROUND_CAP, LineJoin.ROUND_JOIN, 4); q.convertConicsToQuads(.01); p.ink = minus(p.ink, union(c, q)); p.add(c)
    show(p, 9, 152, 46, 35, .8)
    for x, y, w, h, t in ((17, 168, 4.4, 9, 0), (30, 168, 5.6, 6.6, .4), (44, 168, 4, 11, 0), (18, 184.6, 6, 8, .3), (33, 184.6, 4.6, 12, 0), (47, 184.6, 5.4, 9, .5)):
        v = f"M{x-w*.42} {y-h}H{x+w*.42}C{x+w*.36} {y-h*.8} {x+w} {y-h*.66} {x+w} {y-h*.38}C{x+w} {y-h*.12} {x+w*.6} {y} {x+w*.5} {y}H{x-w*.5}C{x-w*.6} {y} {x-w} {y-h*.12} {x-w} {y-h*.38}C{x-w} {y-h*.66} {x-w*.36} {y-h*.8} {x-w*.42} {y-h}Z"
        p.put(v, edge(v, .7, .7), hatch(v, lambda u, v_, t=t: cyl(u, v_) * (.4 + t * .6), 90, 1.2, 0, 4), gap=.5, on="ware")
    slab(p, 9.8, 168, 44.4, 1.4, gap=.3); slab(p, 9.8, 184.6, 44.4, 1.6, gap=.3); glint(p, 9, 152, 46, 35); base(p, 6, 189, 52); door(p, 61, 153, 14); shutter(p, 9, 136, 66, 10); tub(p, 57, 4, 12, 5)
    return p


@house("tea", 80)
def _():
    p = Painted("tea"); bricks(p, 4, 80, 72, 120, .35); d = "M4 80V72H16V66H28V60H52V66H64V72H76V80Z"; p.put(d, edge(d, 1.2, 1.2), hatch(d, lambda u, v: lerp(.05, .3, u), 0, 2.2, 0, 5), on="wall")
    pane(p, 13, 92, 20, 34, (1, 2), arch=True); pane(p, 47, 92, 20, 34, (1, 2), arch=True)
    show(p, 9, 152, 42, 35, .7)
    for i in range(5): t = rr(12 + i * 7.6, 157, 5.8, 9.4, .8); p.put(t, edge(t, .6, .6), hatch(t, flat((.1, .4, .2, .4, .2)[i]), 90, 1.2, 0, 3), gap=.4, on="ware")
    slab(p, 9.8, 166.4, 40.4, 1.4, gap=.3)
    b = "M20 184C15.6 184 14 180.6 14 177C14 173 18 171 24 171S34 173 34 177C34 180.6 32.4 184 28 184Z"; p.add(line("M33 175C38 175 36 171 40.4 170.6", 2)); p.put(b, edge(b, .8, .8), hatch(b, cyl, 90, 1.3, 0, 5), gap=.5, on="#2b62b8"); p.add(line("M15.4 174C10.4 172 10.6 181.6 15.8 181", 1)); p.put(ell(24, 170.4, 1.3), ell(24, 170.4, 1.3), gap=.2)
    slab(p, 9.8, 184, 40.4, 2, gap=.3); glint(p, 9, 152, 42, 35); base(p, 6, 189, 48); door(p, 57, 153, 14); awning(p, 7, 137, 66, 11, 7, round_=False)
    c = rr(2, 128, 76, 8.4, .8); sign(p, 6, 128.6, 68, 9, "TEA HOUSE", size=6)
    return p


@house("home", 100)
def _():
    p = Painted("home"); boards(p, 4, 72, 92, 128, .22); cornice(p, 4, 66, 92)
    for x in (13, 40, 67): pane(p, x, 82, 20, 32, (1, 2))
    sign(p, 8, 124, 84, 14, "HOME & GARDEN", size=8); show(p, 9, 152, 56, 35, .55)
    for x, h, t in ((16, 13, .1), (27, 8, .5), (47, 9, .2), (58, 14, .6)): v = cylinder_(x, 184 - h, 184, 4.6, 3.6); p.put(v, edge(v, .7, .8), hatch(v, lambda u, w, t=t: cyl(u, w) * (.4 + t * .6), 90, 1.3, 0, 4), gap=.5, on="ware")
    for x, y in ((27, 175), (47, 174)):
        for a in (-44, -16, 14, 42): l = moved(ell(x, y - 6, 1.7, 5.6), a, cx=x, cy=y); p.put(l, edge(l, .5, .5), hatch(l, flat(.35), a + 40, 1.1, 0, 3), gap=.3, on="leaf")
    p.add(line("M37 152V160", .6)); s = "M31 167C31 161 43 161 43 167Z"; p.put(s, edge(s, .8, .8), gap=.5, on="#ffc93c"); slab(p, 9.8, 184, 54.4, 2, gap=.3)
    glint(p, 9, 152, 56, 35); base(p, 6, 189, 62); door(p, 73, 153, 17); awning(p, 6, 139, 88, 11, 11); tub(p, 68, 4.4, 14)
    return p


def cylinder_(x, y0, y1, r0, r1): return f"M{x-r0} {y0}H{x+r0}L{x+r1} {y1}H{x-r1}Z"


@house("clothes", 90)
def _():
    p = Painted("clothes"); d = box(4, 82, 82, 118); p.put(d, edge(d, 1.2, 1.3), hatch(d, lambda u, v: lerp(.05, .22, u), 0, 3, 0, 5), on="wall"); cornice(p, 4, 76, 82); p.role = "front"; [slab(p, x, 90, 5, 110, .3, ang=90, sp=1.3) for x in (4, 81)]; p.role = "paper"
    pane(p, 14, 94, 26, 28, (2, 1)); pane(p, 50, 94, 26, 28, (2, 1)); sign(p, 11, 131, 68, 13, "OUTFITTERS", size=8); show(p, 12, 149, 42, 38, .7)
    for x, t in ((22, .06), (43, .5)):
        c = f"M{x-2.4} 159L{x-7} 162L{x-8.4} 173L{x-5.6} 173.6L{x-5} 169L{x-6.4} 184H{x+6.4}L{x+5} 169L{x+5.6} 173.6L{x+8.4} 173L{x+7} 162L{x+2.4} 159L{x} 162Z"; p.put(c, edge(c, .8, .8), hatch(c, lambda u, v, t=t: lerp(t * .4, t * .5 + .4, u), 90, 1.4, 0, 4), gap=.6, on="#2b62b8" if t < .2 else "#ffc93c")
        p.add(line(f"M{x} 162V184", .5)); h = ell(x, 155.6, 2.3, 2.9); p.put(h, edge(h, .7, .6), gap=.4); [p.add(ell(x + 1.6, y, .5)) for y in (167, 172, 177)]
    glint(p, 12, 149, 42, 38); base(p, 10, 189, 47); door(p, 61, 151, 15); lamp(p, 20, 131); lamp(p, 64, 131)
    return p


def picture(name):
    width, draw = D[name]; p = draw(); ink = out(p.ink, 2)
    under = "".join(f'<path fill="{color[:7]}"{f" opacity={chr(34)}{int(color[7:], 16) / 255:.2f}{chr(34)}" if color[7:] else ""} d="{out(shape, 2)}"/>' for shape, color in p.under)
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 50 {width} 150" width="{width*SCALE}" height="{150*SCALE}">{under}<path fill="#111113" d="{ink}"/></svg>'
    return name, cairosvg.svg2png(svg.encode())


if __name__ == "__main__":
    folder = HERE.parents[1] / "public/art/street"; folder.mkdir(exist_ok=True)
    with ProcessPoolExecutor() as pool:
        for name, png in pool.map(picture, sys.argv[1:] or D): Image.open(BytesIO(png)).save(folder / f"{name}.webp", quality=80, method=6)
