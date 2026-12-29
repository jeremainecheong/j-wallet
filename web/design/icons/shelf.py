"""The demo cafe's items, engraved like the vignettes: pip install -r requirements.txt && python3 shelf.py

Writes ruby/demo/photos/*.webp, which the demo shop puts on its items.
"""
import pathlib
from concurrent.futures import ProcessPoolExecutor
from io import BytesIO

import cairosvg
from PIL import Image

from vignettes import *

SIZE = 720
D = {}


def drawing(name):
    def keep(draw):
        D[name] = draw
        return draw
    return keep


def table(p, y=80, x=48, w=36):       # the shadow a thing stands in
    e = ell(x + 3, y, w, w * .13); p.add(hatch(e, lambda u, v: lerp(.62, .1, abs(u - .45) * 1.9), 0, 1.5, 0, 9, .05))


def cylinder(x, y0, y1, r0, r1, k=.24):      # a vessel seen from a little above: radius r0 at the rim, r1 at the foot
    return f"M{x-r0} {y0}C{x-r0} {y0-r0*k*1.33:.2f} {x+r0} {y0-r0*k*1.33:.2f} {x+r0} {y0}L{x+r1} {y1}C{x+r1} {y1+r1*k*1.33:.2f} {x-r1} {y1+r1*k*1.33:.2f} {x-r1} {y1}Z"


def bowl(x, y0, y1, r0, r1, k=.24):          # the same with a belly
    h = y1 - y0
    return (f"M{x-r0} {y0}C{x-r0} {y0-r0*k*1.33:.2f} {x+r0} {y0-r0*k*1.33:.2f} {x+r0} {y0}C{x+r0} {y0+h*.62:.2f} {x+r1*1.35:.2f} {y1-h*.08:.2f} {x+r1} {y1}"
            f"C{x+r1} {y1+r1*k:.2f} {x-r1} {y1+r1*k:.2f} {x-r1} {y1}C{x-r1*1.35:.2f} {y1-h*.08:.2f} {x-r0} {y0+h*.62:.2f} {x-r0} {y0}Z")


def saucer(p, x, y, r, k=.27):
    low = ell(x, y + 2.4, r * .98, r * k); top = ell(x, y, r, r * k)
    body = union(pp(low), pp(top)); p.put(body, edge(body, .9, .9), hatch(body, lambda u, v: lerp(.2, .8, u), 0, 1.5), gap=.4)
    p.put(top, edge(top, .8, .5), hatch(top, lambda u, v: lerp(.05, .42, u * .7 + v * .3), 0, 1.9))
    well = ell(x + .6, y + .6, r * .6, r * k * .6); p.add(edge(well, .5, .5), hatch(well, lambda u, v: lerp(.75, .2, u), 0, 1.5))


def handle(p, x, y, w, h, t=3.4):
    d = f"M{x} {y}C{x+w*1.25} {y-h*.12} {x+w*1.2} {y+h*.8} {x-1.5} {y+h}"
    s = Nib(t + 2, t + 1.2, -18).sweep(d, 1, 'butt'); p.put(s, edge(s, .9, .8), hatch(s, lambda u, v: lerp(.1, .75, u * .5 + v * .5), 50, 1.5), gap=.4)


def steam(p, x, y, h=18, n=3, gap=8):
    for i in range(n):
        q = x + (i - (n - 1) / 2) * gap; k = h * (1 if i == (n - 1) / 2 else .78)
        p.add(ribbon(f"M{q} {y}C{q-6} {y-k*.38} {q+6.5} {y-k*.6} {q+.6} {y-k}", .5, .25, 1.9))


def rosetta(p, x, y, r, k):                   # poured milk: leaves on a stem
    for i in range(4):
        t = i / 3; yy = y + (t - .42) * r * k * 1.25; w = r * (.62 - .34 * abs(t - .35)) * (1 if i else .62)
        p.cut(f"M{x} {yy-r*k*.2:.2f}C{x-w*.8} {yy-r*k*.34:.2f} {x-w*1.1} {yy+r*k*.02:.2f} {x} {yy+r*k*.2:.2f}C{x+w*1.1} {yy+r*k*.02:.2f} {x+w*.8} {yy-r*k*.34:.2f} {x} {yy-r*k*.2:.2f}Z")
        p.add(line(f"M{x-w*.7:.2f} {yy-r*k*.02:.2f}C{x-w*.3:.2f} {yy+r*k*.12:.2f} {x+w*.3:.2f} {yy+r*k*.12:.2f} {x+w*.7:.2f} {yy-r*k*.02:.2f}", .7))


def surface(p, x, y, r, k, tone=.8):
    e = ell(x, y, r, r * k); p.put(e, edge(e, .8, .6), hatch(e, lambda u, v: lerp(tone, tone * .55, u * .6 + v * .5), 0, 1.35, 1.2, 9, .3))


@drawing("espresso")
def _():
    p = Plate(); table(p, 81, 48, 37); saucer(p, 48, 73, 35); handle(p, 64, 50, 13, 13, 2.8)
    b = bowl(47, 45, 71, 19, 11); p.put(b, edge(b, 1.1, 1.1), hatch(b, cyl, 90, 1.8, 0, 9), gap=.7)
    rim = ell(47, 45, 19, 5); p.put(rim, edge(rim, .9, .5)); surface(p, 47.3, 45.8, 16.4, .22, .95)
    p.cut(ell(43, 45.2, 5.2, .9)); steam(p, 47, 37, 24)
    spoon = "M70 74.6C74 72 79 72.6 79.4 74.8C79.7 77 75 78.6 70.6 77C62 79 56 80 50 80.2C56 78.6 63 76.8 70 74.6Z"; p.put(spoon, edge(spoon, .7, .6), gap=.5)
    return p.ink


@drawing("oat-flat-white")
def _():
    p = Plate(); table(p, 83, 48, 40); saucer(p, 48, 73, 39); handle(p, 70, 48, 15, 15, 3.2)
    b = bowl(47, 42, 72, 27, 14); p.put(b, edge(b, 1.2, 1.2), hatch(b, cyl, 90, 2, 0, 9), gap=.7)
    rim = ell(47, 42, 27, 9.4); p.put(rim, edge(rim, 1, .5)); surface(p, 47.2, 42.8, 24.2, .32, .78); rosetta(p, 47.2, 43, 26, .4)
    steam(p, 47, 27, 18); return p.ink


@drawing("filter-of-the-day")
def _():
    p = Plate(); table(p, 87, 48, 32)
    b = "M37 47C37 52 24 60 24 74C24 82 28 86 34 86.6C42 87.6 54 87.6 62 86.6C68 86 72 82 72 74C72 60 59 52 59 47Z"
    p.put(b, edge(b, 1.1, 1), gap=.6)
    c = "M27.4 65C26.4 68 26 71 26 74C26 81 29 84 34.6 84.6C42 85.4 54 85.4 61.4 84.6C67 84 70 81 70 74C70 71 69.6 68 68.6 65C58 68 38 68 27.4 65Z"
    p.add(hatch(c, lambda u, v: lerp(.62, .92, abs(u - .35) * 1.5), 90, 1.7, 0, 9, .4), edge(c, .6, .5)); p.cut(line("M31 70C30 75 31 79 33.4 81", 1.8))
    neck = rr(35.4, 44.6, 25, 5.6, 2); p.put(neck, edge(neck, .9, .8), hatch(neck, cyl, 90, 1.5), gap=.4)
    cone = "M24 20C36 24 60 24 72 20L57 45C52 47 44 47 39 45Z"; p.put(cone, edge(cone, 1.1, 1.1), hatch(cone, lambda u, v: lerp(.12, .72, u * .9 + v * .15), 78, 2.1, 4), gap=.6)
    top = ell(48, 20, 24, 5.6); p.put(top, edge(top, 1, .6)); paper = "M26 19C27 13 34 10.6 48 10.6S69 13 70 19C62 24.6 34 24.6 26 19Z"
    p.put(paper, edge(paper, .7, .5), hatch(paper, lambda u, v: .1 + .16 * math.sin(u * 40) ** 2, 90, 2.2), gap=.3); surface(p, 48, 19.4, 19.6, .2, .95)
    handle(p, 69.6, 62, 13, 16, 3); return p.ink


def tumbler(p, x, y0, y1, r0, r1, fill, tone=.7):   # a glass and what is in it, from height `fill` down
    g = cylinder(x, y0, y1, r0, r1, .2); p.put(g, edge(g, .9, 1), gap=.6)
    q = (fill - y0) / (y1 - y0); rf = r0 + (r1 - r0) * q - 2; drink = cylinder(x, fill, y1 - 2.4, rf, r1 - 1.8, .2)
    p.add(hatch(drink, lambda u, v: lerp(tone * .3, tone, v ** .8) * (1.25 - .5 * math.sin(min(1, u * 1.1) * 3.1)), 0, 1.7, 3, 11, .08))
    p.add(edge(drink, .5, .5)); top = ell(x, fill, rf, rf * .2); p.put(top, edge(top, .6, .4), hatch(top, lambda u, v: .18, 0, 1.6))
    rim = ell(x, y0, r0, r0 * .2); p.add(edge(rim, .8, .4)); return rf


@drawing("iced-latte")
def _():
    p = Plate(); table(p, 88, 48, 28); straw = "M55 40L63.4 5L66.6 5.8L58.4 41Z"
    tumbler(p, 47, 21, 85, 20, 15, 31, .95)
    for x, y, a in [(38, 35, 14), (52, 37, -16), (44, 48, 30), (55, 51, 8), (38, 59, -9)]:
        c = moved(rr(x - 5.5, y - 5.5, 11, 11, 2), a, cx=x, cy=y); p.put(c, edge(c, .7, .6), hatch(c, lambda u, v: lerp(.02, .5, u * .6 + v * .5), a + 45, 1.8, 0, 7, .02), gap=.5)
    p.put(straw, edge(straw, .7, .6), hatch(straw, lambda u, v: .45, 14, 3), gap=.5); p.cut(line("M31.6 30L35.4 72", 1.7)); return p.ink


@drawing("hot-chocolate")
def _():
    p = Plate(); table(p, 86, 47, 33); ear = minus(pp(ell(68, 57.6, 14, 13)), pp(ell(68, 57.6, 8.6, 7.8)))
    p.put(ear, edge(ear, .9, .9), hatch(ear, lambda u, v: lerp(.12, .75, u * .5 + v * .5), 50, 1.53), gap=.4)
    b = cylinder(45, 38, 80, 23, 20, .22); p.put(b, edge(b, 1.2, 1.2), hatch(b, cyl, 90, 2, 0, 9), gap=.7)
    band = "M22.6 55C30 60 60 60 67.4 55L66.8 62C59 67 31 67 23.2 62Z"; p.put(band, edge(band, .6, .6), hatch(band, lambda u, v: .8, 0, 1.4, 5), gap=.6)
    rim = ell(45, 38, 23, 6.4); p.put(rim, edge(rim, 1, .5)); surface(p, 45, 38.8, 20.4, .25, .98)
    for x, y, a in [(36, 36, -12), (47, 34.4, 10), (55, 38, 24), (42, 41, 4)]:
        m = moved(rr(x - 4.6, y - 3.4, 9.2, 6.8, 1.8), a, cx=x, cy=y); p.put(m, edge(m, .7, .7), hatch(m, lambda u, v: lerp(0, .5, v), a, 1.5, 0, 7, .02), gap=.4)
    steam(p, 45, 25, 18); return p.ink


@drawing("pot-of-tea")
def _():
    p = Plate(); table(p, 81, 46, 38)
    sp = "M65 56C72 56 74 46 80 37L87 39.6C84 50 80 66 66 70Z"; p.put(sp, edge(sp, 1, 1), hatch(sp, lambda u, v: lerp(.15, .8, v), 30, 1.8), gap=.5)
    handle(p, 24, 43, -17, 24, 3.8)
    b = "M18 58C18 44 30 37 44 37S70 44 70 58C70 70 62 78 54 79H34C26 78 18 70 18 58Z"; p.put(b, edge(b, 1.2, 1.3), hatch(b, lambda u, v: lerp(.1, .85, (u * .6 + v * .5) ** 1.7), 0, 2, 7), gap=.7)
    lid = "M27 41C29 34 36 31.4 44 31.4S59 34 61 41C54 44.4 34 44.4 27 41Z"; p.put(lid, edge(lid, 1, .9), hatch(lid, side(.08, .6), 0, 1.7, 3), gap=.5)
    k = ell(44, 27.6, 4, 3.8); p.put(k, edge(k, .9, .9), hatch(k, side(.1, .8), 0, 1.4), gap=.4)
    for i in range(5):
        x = 32 + i * 6; leaf = f"M{x} {61 - (i % 2) * 5}C{x+1} {55 - (i % 2) * 5} {x+4.4} {54 - (i % 2) * 5} {x+6.4} {55.6 - (i % 2) * 5}C{x+5.6} {59.8 - (i % 2) * 5} {x+3} {61.6 - (i % 2) * 5} {x} {61 - (i % 2) * 5}Z"; p.put(leaf, edge(leaf, .6, .5), gap=.6)
    p.add(ribbon("M84 33C80 26 90 22 85 13", .5, .25, 1.9)); return p.ink


def crumbs(p, pts):
    for x, y, r in pts: p.put(ell(x, y, r, r * .8), edge(ell(x, y, r, r * .8), .5, .4), gap=.2)


@drawing("almond-croissant")
def _():
    p = Plate(); table(p, 78, 48, 42)
    # Five rolls of pastry, outermost first, folded over one another.
    rolls = [("M6 70C5 60 10 51 20 47C27 50 30 58 28 67C22 73 12 74 6 70Z", 60), ("M90 70C91 60 86 51 76 47C69 50 66 58 68 67C74 73 84 74 90 70Z", -60),
             ("M14 55C16 43 25 35 36 34C42 42 42 58 36 68C28 70 18 65 14 55Z", 72), ("M82 55C80 43 71 35 60 34C54 42 54 58 60 68C68 70 78 65 82 55Z", -72),
             ("M32 37C38 27 58 27 64 37C69 48 67 62 61 70C53 74 43 74 35 70C29 62 27 48 32 37Z", 90)]
    for d, a in rolls:
        p.put(d, edge(d, 1.1, 1.2), hatch(d, lambda u, v: lerp(.12, .82, (v * .8 + abs(u - .4) * .5) ** 1.5), a, 1.9, 5, 9), gap=.6)
    for x, y, a in [(40, 41, -20), (50, 38, 15), (57, 47, -40), (44, 51, 30), (25, 46, -50), (70, 47, 40), (52, 57, 5), (34, 58, -10)]:
        f = moved(ell(x, y, 4.4, 2), a, cx=x, cy=y); p.put(f, edge(f, .6, .6), gap=.5)
    crumbs(p, [(18, 80, 1.4), (76, 81, 1.7), (84, 78, 1), (30, 83, 1)]); return p.ink


@drawing("cardamom-bun")
def _():
    p = Plate(); table(p, 83, 48, 40)
    side_ = "M9 52C9 70 14 81 48 81S87 70 87 52Z"; p.put(side_, edge(side_, 1.2, 1.3), hatch(side_, cyl, 90, 1.9, 0, 9), gap=.6)
    top = ell(48, 50, 39, 24); p.put(top, edge(top, 1.1, 1.1), gap=.7)
    # One rope of dough, wound outwards.
    at = lambda t, k=0: (48 + (3 + 2.62 * t + k) * math.cos(t), 49.4 + (3 + 2.62 * t + k) * .6 * math.sin(t))
    turns = [i * .22 for i in range(58)]
    for i in range(len(turns) - 1):      # shaded across the rope, darker away from the light
        t = turns[i]; (x0, y0), (x1, y1) = at(t, 1.2), at(t, 14.2 if t < 6.4 else 11)
        dark = lerp(.35, 1.5, (math.sin(t - .9) + 1) / 2)
        p.add(inter(pp(ell(48, 50, 37.6, 22.6)), ribbon(f"M{x0:.2f} {y0:.2f}C{x0 + (x1-x0)*.3:.2f} {y0 + (y1-y0)*.3:.2f} {x0 + (x1-x0)*.6:.2f} {y0 + (y1-y0)*.6:.2f} {x1:.2f} {y1:.2f}", dark, .15)))
    knots = [at(t) for t in turns]
    p.add(inter(pp(ell(48, 50, 38.4, 23.4)), Nib(2.3, 1.4, -18).sweep("M%.2f %.2f" % knots[0] + smooth(knots), 1)))
    for i in range(40):
        a = i * 2.4; r = 5.2 * i ** .5 + 3; x, y = 48 + r * math.cos(a), 49.5 + r * .6 * math.sin(a)
        g = moved(rr(x - 1.2, y - 1, 2.4, 2, .5), i * 37, cx=x, cy=y); p.put(g, edge(g, .45, .35), gap=.35)
    crumbs(p, [(10, 84, 1.3), (85, 85, 1.5)]); return p.ink


@drawing("banana-bread")
def _():
    p = Plate(); table(p, 81, 48, 40)
    f = "M20 40C16 31 24 23 32 26C38 18 56 18 62 25C71 22 79 31 74 40V72C74 76 72 78 68 78H26C22 78 20 76 20 72Z"
    back = moved(f, 0, 8, -5); p.put(back, edge(back, 1.1, 1.1), hatch(back, lambda u, v: .8, 90, 1.7), gap=.5)
    p.put(f, edge(f, 1.9, 1.7), gap=.6); inner = moved(f, 0, 0, .6, 47, 50, .9); p.add(edge(inner, .5, .4), hatch(inner, lambda u, v: lerp(.05, .4, u * .5 + v * .5), 25, 2, 3, 9, .04))
    for i in range(30):
        x, y = 26 + (i * 17.3) % 42, 30 + (i * 11.7) % 43; r = .7 + (i % 4) * .35; p.put(ell(x, y, r * 1.3, r), hatch(ell(x, y, r * 1.3, r), lambda u, v: .8, 0, .9), gap=.1)
    for x, y, a in [(35, 40, 20), (56, 36, -30), (62, 58, 60), (38, 62, -15), (49, 51, 80)]:
        w = moved(f"M{x-5} {y}C{x-5} {y-4} {x-1} {y-4} {x} {y-1.6}C{x+1} {y-4} {x+5} {y-4} {x+5} {y}C{x+5} {y+3.6} {x+1} {y+4} {x} {y+1.6}C{x-1} {y+4} {x-5} {y+3.6} {x-5} {y}Z", a, cx=x, cy=y)
        p.put(w, edge(w, .8, .7), hatch(w, side(.2, .8), a, 1.4), gap=.7)
    crumbs(p, [(14, 81, 1.4), (82, 82, 1.6), (88, 79, .9)]); return p.ink


@drawing("cheese-toastie")
def _():
    p = Plate(); table(p, 80, 48, 42)
    def half(dx, dy, a):
        m = lambda s: moved(s, a, dx, dy, 40, 55)
        low = "M8 66L62 74C64 78 60 81 56 80.6L12 74.4C8 73.6 6 69 8 66Z"; p.put(m(low), edge(m(low), 1.1, 1.1), hatch(m(low), lambda u, v: .6, a + 8, 1.6), gap=.5)
        cheese = "M7 61.6L63 69.4C64.6 72 63 74 61 74.4C60.6 79.6 57.4 80 56.6 75C52 75 49 73.6 46 73C45.6 80 41 80.4 40.6 72.4C34 71.6 30 71 26 70.4C25.6 75 22 75 21.6 69.6L9 67.6C6.6 66 6 63.4 7 61.6Z"
        p.put(m(cheese), edge(m(cheese), .9, .8), hatch(m(cheese), lambda u, v: lerp(.02, .3, v), a, 1.8, 0, 9, .02), gap=.5)
        top = "M6 58C4 54 6 51 10 49L40 30C43 28.4 45 28.6 47 31L64 62C66 66 64 70 60 69.6L10 62.4C8 62 6.6 60 6 58Z"; p.put(m(top), edge(m(top), 1.3, 1.2), gap=.6)
        inn = moved(top, 0, 0, .4, 38, 53, .86); p.add(m(hatch(inn, lambda u, v: lerp(.1, .5, u * .6 + v * .3), 20, 2.2, 3, 9, .06)), m(edge(inn, .5, .3)))
        for k in range(4): p.add(m(inter(pp(inn), Nib(3.2, 2.6, -18).sweep(f"M{10+k*13} {64-k*1}L{30+k*13} {26+k*2}", 1, 'butt'))))
    half(20, -13, 6); half(0, 4, -4); crumbs(p, [(70, 84, 1.4), (14, 83, 1.2), (80, 80, 1)]); return p.ink


@drawing("ember-espresso-500-g")
def _():
    p = Plate(); table(p, 88, 48, 29)
    b = "M25 22C24 40 23 66 24.4 84C25 87 27 87.6 30 87.6H66C69 87.6 71 87 71.6 84C73 66 72 40 71 22Z"; p.put(b, edge(b, 1.2, 1.4), hatch(b, lambda u, v: lerp(.5, .9, abs(u - .32) * 1.5), 90, 1.8, 2, 9, .3), gap=.6)
    t = "M25 22L27 9H69L71 22C60 24.6 36 24.6 25 22Z"; p.put(t, edge(t, 1.1, 1.1), hatch(t, lambda u, v: lerp(.2, .7, u), 90, 1.7), gap=.6); p.add(line("M26 15.6H70", .9))
    lab = rr(31.6, 34, 33, 40, 1.4); p.put(lab, edge(lab, .8, .7), edge(rr(33.6, 36, 29, 36, .8), .35, .2), gap=.9)
    flame = "M48 40C50 46 57 49 57 57C57 63 53 66 48 66S39 63 39 57C39 52 42.6 51 43.4 46.6C46 48 47 50 47 52C49 49 49 44 48 40Z"; p.put(flame, edge(flame, .9, .9), hatch(flame, side(.35, .9), 20, 1.5))
    core = "M48.4 53C50 56 53 57 53 60.6C53 63.4 51 65 48.4 65S44 63.4 44 60.8C44 58 47.6 57 48.4 53Z"; p.cut(core); p.add(G("M37 69.4C42 69 52 69.8 59 69.4", 1.1, .8, .6))
    for x, y, a in [(17, 83, 30), (79, 85, -35), (86, 80, 20), (10, 87, -15)]:
        e = moved(ell(x, y, 4.6, 3.2), a, cx=x, cy=y); p.put(e, edge(e, .8, .8), hatch(e, side(.45, .85), a, 1.3), gap=.5); p.cut(moved(line(f"M{x-3.6} {y}C{x-1} {y-1.4} {x+1} {y+1.4} {x+3.6} {y}", .9), a, cx=x, cy=y))
    return p.ink


@drawing("ceramic-keep-cup")
def _():
    p = Plate(); table(p, 88, 48, 27)
    b = cylinder(48, 26, 82, 22, 16.4, .2); p.put(b, edge(b, 1.2, 1.3), hatch(b, cyl, 90, 2, 0, 9), gap=.7)
    glaze = "M26 26H70L67.6 47C64 50 62 45 58.6 48C55 52 52 46.6 48 49.6C44 53 41 47 37.4 49C34 51 31 46.4 28.4 47Z"; p.put(inter(pp(b), pp(glaze)), hatch(inter(pp(b), pp(glaze)), lambda u, v: lerp(.62, .92, abs(u - .3) * 1.5), 90, 1.7, 0, 9, .4), edge(inter(pp(b), pp(glaze)), .7, .6))
    band = "M29.2 57C36 61.6 60 61.6 66.8 57L65.8 68C59 72.4 37 72.4 30.2 68Z"; p.put(band, edge(band, .9, .8), hatch(band, lambda u, v: lerp(.15, .6, u), 45, 1.9), gap=.6)
    lid = "M24 22C24 17.6 72 17.6 72 22V26.4C72 33 24 33 24 26.4Z"; p.put(lid, edge(lid, 1.1, 1.1), hatch(lid, cyl, 90, 1.6), gap=.6)
    top = ell(48, 21.4, 24, 4.6); p.put(top, edge(top, .9, .5), hatch(top, lambda u, v: lerp(.05, .4, u), 0, 1.6)); up = "M30 20C30 13.6 66 13.6 66 20C66 23.6 30 23.6 30 20Z"
    p.put(up, edge(up, .9, .8), hatch(up, side(.08, .6), 0, 1.6), gap=.4); p.put(ell(57, 17.8, 3.4, 1), hatch(ell(57, 17.8, 3.4, 1), lambda u, v: .86, 0, .8)); return p.ink


@drawing("shop")
def _():
    p = Plate(); table(p, 88, 48, 46)
    wall = "M8 16H88V86H8Z"; p.put(wall, edge(wall, 1.1, 1.2), hatch(wall, lambda u, v: lerp(.12, .34, u), 0, 2.6))
    sign = rr(14, 19.6, 68, 9.6, 1.2); p.put(sign, edge(sign, .8, .7), hatch(sign, lambda u, v: .86, 0, 1.4, 0, 5, .5), gap=.5); p.cut(Nib(1.7, 1, -18).sweep("M27 24.6C33 21.6 36 27.6 42 24.4S52 21.6 56 24.6S66 27 70 23.8", 1))
    win = rr(13, 42, 44, 32, 1); p.put(win, edge(win, 1, .9), hatch(win, lambda u, v: lerp(.62, .18, u * .6 + v * .5), 60, 2.3), gap=.7); p.cut(line("M20 69L38 46", 2.6), line("M27 70L43 50", 1.2)); p.put("M34.2 42H35.8V74H34.2Z", "M34.2 42H35.8V74H34.2Z", gap=.4)
    sill = "M11 74H59V78H11Z"; p.put(sill, edge(sill, .9, .8), gap=.4)
    for x in (18, 27, 44, 52):
        pot = f"M{x-3} 69H{x+3}L{x+2.2} 74H{x-2.2}Z"; leaf = union(*[pp(moved(ell(x, 63.6, 1.7, 5), a, cx=x, cy=69)) for a in (-38, 0, 38)])
        p.put(leaf, edge(leaf, .6, .5), hatch(leaf, lambda u, v: .55, 30, 1.2), gap=.5); p.put(pot, edge(pot, .7, .7), hatch(pot, lambda u, v: .5, 90, 1.2), gap=.4)
    door = "M64 40H82V86H64Z"; p.put(door, edge(door, 1.1, 1), hatch(door, lambda u, v: lerp(.5, .8, u), 90, 1.8), gap=.6); gl = rr(67, 43.6, 12, 24, .8); p.put(gl, edge(gl, .8, .6), hatch(gl, lambda u, v: lerp(.4, .1, u), 60, 2), gap=.4)
    p.put(ell(68, 72.4, 1.2), ell(68, 72.4, 1.2), gap=.5); tag = moved(rr(69.4, 50, 7.2, 5, .8), -5, cx=73, cy=52); p.put(tag, edge(tag, .6, .5), gap=.4)
    n = 9; w = 86 / n                           # the awning, striped, with a scalloped edge
    for i in range(n):
        x0 = 5 + i * w; t0 = 10 + i * 8.42; s = f"M{t0:.2f} 30H{t0+8.42:.2f}L{x0+w:.2f} 41.4C{x0+w:.2f} 46.4 {x0:.2f} 46.4 {x0:.2f} 41.4Z"
        p.put(s, edge(s, .7, .7), hatch(s, lambda u, v: .8, 88.7, 1.57, 0, 5, .1, .37) if i % 2 else hatch(s, lambda u, v: lerp(0, .3, v), .9, 1.83, 0, 5, .02, .31), gap=.25)
    return p.ink


def picture(name):
    ink = out(D[name](), 2)
    # Silver paper with the light from the top left, like the rest of the set.
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120" width="{SIZE}" height="{SIZE}"><defs><radialGradient id="g" cx=".36" cy=".26" r="1">'
           '<stop offset="0" stop-color="#fbfbfa"/><stop offset=".55" stop-color="#ecebe8"/><stop offset="1" stop-color="#cfceca"/></radialGradient></defs>'
           f'<rect width="120" height="120" fill="url(#g)"/><path transform="translate(12 12)" fill="#17171a" d="{ink}"/></svg>')
    return name, cairosvg.svg2png(svg.encode())


if __name__ == "__main__":
    folder = pathlib.Path(__file__).resolve().parents[3] / "ruby/demo/photos"
    folder.mkdir(exist_ok=True)
    with ProcessPoolExecutor() as pool:
        for name, png in pool.map(picture, D):
            Image.open(BytesIO(png)).convert("RGB").save(folder / f"{name}.webp", quality=72, method=6)
