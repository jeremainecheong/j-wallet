"""The demo shop's items, engraved like the vignettes: pip install -r requirements.txt && python3 shelf.py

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


def handle(p, x, y, w, h, t=3.4):
    d = f"M{x} {y}C{x+w*1.25} {y-h*.12} {x+w*1.2} {y+h*.8} {x-1.5} {y+h}"
    s = Nib(t + 2, t + 1.2, -18).sweep(d, 1, 'butt'); p.put(s, edge(s, .9, .8), hatch(s, lambda u, v: lerp(.1, .75, u * .5 + v * .5), 50, 1.5), gap=.4)


def crumbs(p, pts):
    for x, y, r in pts: p.put(ell(x, y, r, r * .8), edge(ell(x, y, r, r * .8), .5, .4), gap=.2)


def leaf(p, x, y, length, width, a, tone=.5):   # one leaf from its stalk at x, y, pointing up and turned by a
    m = lambda d: moved(d, a, cx=x, cy=y)
    d = f"M{x} {y}C{x-width} {y-length*.3:.2f} {x-width*.85:.2f} {y-length*.72:.2f} {x} {y-length}C{x+width*.85:.2f} {y-length*.72:.2f} {x+width} {y-length*.3:.2f} {x} {y}Z"
    p.put(m(d), edge(m(d), .8, .8), hatch(m(d), lambda u, v: lerp(tone * .3, tone * 1.5, u * .7 + v * .3), a + 35, 1.5), gap=.45)
    p.cut(m(line(f"M{x} {y-1}V{y-length*.86:.2f}", .8)))


def sprig(p, x, y, h, n=4, w=4.2, long=11):
    p.add(line(f"M{x} {y}V{y-h}", 1))
    for i in range(n):
        yy = y - h * (.22 + .7 * i / n); k = 1 - .1 * i
        leaf(p, x, yy, long * k, w * k, -58); leaf(p, x, yy, long * k, w * k, 58)
    leaf(p, x, y - h + 2, long * .9, w * .85, 0)


@drawing("poppy-seeds")
def _():
    p = Plate(); table(p, 88, 48, 30); a = -5; m = lambda d: moved(d, a, cx=48, cy=50)
    b = "M26 12H70V87H26Z"; p.put(m(b), edge(m(b), 1.2, 1.4), hatch(m(b), lambda u, v: lerp(.06, .3, u), a, 2.3), gap=.6)
    flap = "M26 12H70V21H26Z"; p.put(m(flap), edge(m(flap), .9, .8), hatch(m(flap), lambda u, v: .72, a, 1.5), gap=.4)
    pic = rr(30.6, 26, 34.8, 42, 1); p.put(m(pic), edge(m(pic), .8, .7), gap=.5)
    p.add(m(line("M48 67C49 60 46 55 48 48", 1.3))); leaf(p, 47, 63, 13, 3.6, -48); leaf(p, 48, 61, 12, 3.4, 52)
    for d, t in [("M34 41C31 32 40 27 48 31C56 27 65 32 62 41C60 48 54 51 48 51S36 48 34 41Z", .34), ("M38 42C40 36 56 36 58 42C57 48 53 51 48 51S39 48 38 42Z", .62)]:
        p.put(m(d), edge(m(d), .9, .9), hatch(m(d), lambda u, v, t=t: lerp(t * .4, t * 1.4, u * .5 + v * .6), 78, 1.6, 5), gap=.5)
    p.put(m(ell(48, 42.4, 4, 3)), m(ell(48, 42.4, 3.4, 2.5)), gap=.5)
    p.add(m(G("M34 74C41 73.4 54 74.4 62 74", 1.3, 1, .7)), m(G("M38 80C43 79.6 52 80.4 58 80", .9, .7, .5)))
    for x, y in [(78, 85), (83, 82), (81, 89), (87, 87), (75, 90)]: p.put(ell(x, y, 1.3, 1), ell(x, y, 1.3, 1), gap=.2)
    return p.ink


@drawing("olive-oil-soap")
def _():
    p = Plate(); table(p, 78, 48, 42)
    side_ = "M9 50C9 46 12 44 16 44.6L62 53C66 54 67 56 67 59V72C67 76 65 78 61 77.2L14 68C10.4 67 9 65 9 62Z"
    p.put(side_, edge(side_, 1.2, 1.3), hatch(side_, lambda u, v: lerp(.3, .62, v), 10, 1.9), gap=.6)
    end = "M62 53.4L85 41.6C88 40.4 89.6 42 89.6 45V58C89.6 61 88.6 62.6 86 64L66 76.6C67 74 67 72 67 70V59C67 56 66 54 62 53.4Z"
    p.put(end, edge(end, 1.1, 1.2), hatch(end, lambda u, v: .74, 62, 1.6), gap=.5)
    top = "M11 46C10 44.6 11 43.4 13 42.6L35 31.6C37 30.6 39 30.4 41 30.8L85 38.6C88 39.2 88.6 40.8 86 42.2L66 53C64.4 54 62.6 54 60.6 53.6L15 45.6C13 45.2 11.6 46.6 11 46Z"
    p.put(top, edge(top, 1.1, 1), hatch(top, lambda u, v: lerp(.03, .24, u * .6 + v * .4), 10, 2.3), gap=.6)
    # Its paper band, over the top and down the side.
    band = "M25.6 38L49.6 32.6L63 34.8L40 47.6V73L25.4 70.2V47.6L25 46.6L46 35Z"
    b = "M24 47L46.6 31.8L62.6 34.6L42 49.8V73.6L24 70Z"; p.put(b, edge(b, 1, 1), gap=.7)
    p.add(line("M24.6 47L42 50L62 35", .7)); face = "M26.4 50.4L39.8 52.8V70.4L26.4 67.8Z"; p.add(edge(face, .5, .4)); leaf(p, 33, 67.4, 14, 3.6, 4, .55)
    for x, y, r in [(80, 80, 3.4), (87, 76, 2.2), (74, 84, 1.8), (88, 83, 1.5)]: p.put(ell(x, y, r, r), edge(ell(x, y, r, r), .6, .7), gap=.4); p.add(line(f"M{x-r*.45:.2f} {y-r*.2:.2f}C{x-r*.4:.2f} {y-r*.5:.2f} {x-r*.2:.2f} {y-r*.6:.2f} {x} {y-r*.6:.2f}", .5))
    return p.ink


@drawing("greeting-card")
def _():
    p = Plate(); table(p, 86, 50, 40); a = 7; e = lambda d: moved(d, a, cx=54, cy=62)
    env = "M22 40H90V84H22Z"; p.put(e(env), edge(e(env), 1.1, 1.2), hatch(e(env), lambda u, v: lerp(.4, .66, u), a, 1.8), gap=.6)
    p.put(e("M22 40L56 66L90 40Z"), edge(e("M22 40L56 66L90 40Z"), 1, 1), hatch(e("M22 40L56 66L90 40Z"), lambda u, v: lerp(.18, .4, u), a, 2), gap=.5)
    c = lambda d: moved(d, -8, cx=38, cy=46); card = rr(14, 12, 46, 62, 1.2); p.put(c(card), edge(c(card), 1.2, 1.4), gap=.8)
    inn = rr(18, 16, 38, 54, .6); p.add(edge(c(inn), .45, .3))
    for x, y, h, n in [(37, 62, 38, 5), (28, 62, 24, 3), (46, 62, 26, 3)]:
        stem = f"M{x} {y}V{y-h}"; p.add(c(line(stem, .9)))
        for i in range(n):
            yy = y - 5 - (h - 9) * i / n
            for t in (-50, 50):
                d = pp(f"M{x} {yy}C{x-3} {yy-3} {x-2.6} {yy-7} {x} {yy-9.6}C{x+2.6} {yy-7} {x+3} {yy-3} {x} {yy}Z"); d = c(moved(d, t, cx=x, cy=yy)); p.put(d, edge(d, .6, .6), hatch(d, lambda u, v: .55, 30, 1.2), gap=.35)
        for r, t in ((4.4, .3), (1.8, .86)): d = c(ell(x, y - h, r, r)); p.put(d, edge(d, .7, .7), hatch(d, lambda u, v, t=t: t, 20, 1.1), gap=.4)
    return p.ink


@drawing("beeswax-candle")
def _():
    p = Plate(); table(p, 88, 46, 32); g = cylinder(46, 38, 84, 24, 22.6, .2); p.put(g, edge(g, 1.1, 1.2), gap=.6)
    wax = cylinder(46, 48, 81.6, 21.6, 20.6, .2); p.put(wax, edge(wax, .7, .7), hatch(wax, cyl, 90, 2, 0, 9)); top = ell(46, 48, 21.6, 4.6); p.put(top, edge(top, .7, .5), hatch(top, lambda u, v: lerp(.03, .3, u), 0, 1.7))
    rim = ell(46, 38, 24, 5); p.add(edge(rim, .9, .5)); p.add(line("M46 48V41", 1.3))
    f = "M46 42C40 38 41 31 44.4 26C46 23.4 46.6 20 46 16C51 21 53.4 27 52.6 33C52 38 49.6 41 46 42Z"; p.put(f, edge(f, .9, .9), hatch(f, lambda u, v: lerp(.04, .45, u), 80, 1.6), gap=1); core = "M46.4 41C43.6 38 44.6 34 46.8 31C49 34 49.4 38 46.4 41Z"; p.put(core, edge(core, .5, .5), hatch(core, lambda u, v: .6, 80, 1.1), gap=.4)
    lab = rr(33, 57, 26, 16.4, 1); p.put(lab, edge(lab, .8, .7), edge(rr(34.6, 58.6, 22.8, 13.2, .6), .35, .2), gap=.8); p.add(G("M38.6 63.6C43 63 49 64 53.4 63.4", 1.2, .9, .6), G("M41 68.4C44 68 48 68.8 51 68.4", .8, .6, .4)); p.cut(line("M27.6 53V77", 1.6))
    for i, (x, y) in enumerate([(76, 85), (83, 83)]): m = moved(rr(x - 9, y - 1, 18, 2, .5), -14 + i * 32, cx=x, cy=y); p.put(m, edge(m, .6, .6), gap=.4); h = moved(ell(x + 8.6, y, 2.6, 1.9), -14 + i * 32, cx=x, cy=y); p.put(h, h, gap=.3)
    return p.ink


def surface(p, x, y, r, k, tone=.8):
    e = ell(x, y, r, r * k); p.put(e, edge(e, .8, .6), hatch(e, lambda u, v: lerp(tone, tone * .55, u * .6 + v * .5), 0, 1.35, 1.2, 9, .3))


def pot(p, x, y0, y1, r0, r1):       # terracotta: a rim and what stands under it
    b = cylinder(x, y0 + 6, y1, r0 - 2.4, r1, .2); p.put(b, edge(b, 1.2, 1.3), hatch(b, cyl, 90, 2, 0, 9), gap=.7)
    r = cylinder(x, y0, y0 + 8, r0, r0 - .8, .2); p.put(r, edge(r, 1.1, 1.1), hatch(r, lambda u, v: cyl(u, v) * .72, 90, 1.7), gap=.6)
    top = ell(x, y0, r0, r0 * .2); p.put(top, edge(top, .9, .5)); surface(p, x, y0 + .6, r0 - 2.6, .18, .95)


@drawing("herb-pot")
def _():
    p = Plate(); table(p, 88, 48, 32); pot(p, 48, 54, 84, 22, 15)
    for x, h, a in [(36, 24, -24), (60, 24, 24), (42, 33, -9), (54, 33, 9), (48, 40, 0)]:
        q = Plate(); sprig(q, x, 55, h, 3, 4.6, 12); s = moved(q.ink, a, cx=x, cy=55)
        hull = Path(s); hull.stroke(1.1, LineCap.ROUND_CAP, LineJoin.ROUND_JOIN, 4); hull.convertConicsToQuads(.01); p.ink = union(minus(p.ink, union(s, hull)), s)
    return p.ink


@drawing("garden-twine")
def _():
    p = Plate(); table(p, 84, 46, 36); ball = ell(46, 50, 33, 32); p.put(ball, edge(ball, 1.3, 1.4), gap=.7)
    # Wound three ways, each turn crossing the one before.
    for d, a in [(ball, 24), ("M13 50C16 28 34 17 50 18C70 20 80 38 79 52C62 34 36 34 13 50Z", -32), ("M15 58C32 40 62 42 78 57C72 74 58 82 45 82C31 82 19 73 15 58Z", 58)]:
        s = inter(pp(d), pp(ball)); p.put(s, edge(s, .8, .8), hatch(s, lambda u, v: lerp(.22, .82, (u * .6 + v * .5) ** 1.5), a, 2.7, 9, 9, .14), gap=.6)
    band = "M37 19.6C33 38 33 62 38 81.2C42 82.4 50 82.4 54 81.4C49 62 49 38 53 18.8C48 17.6 42 17.8 37 19.6Z"; p.put(band, edge(band, .9, .9), gap=.7); p.add(edge(moved(rr(37.4, 41, 10.6, 17, .8), 0), .5, .4), G("M39.6 46.6C41.6 46.4 44 46.8 46 46.6", .9, .8, .7), G("M39.6 50C41.6 50 44 50 46 50", .9, .8, .7), G("M39.6 53.4C41.6 53.4 44 53.4 46 53.4", .9, .8, .7))
    t = Nib(2.4, 1.8, -18).sweep("M74 72C82 78 84 86 74 87C64 88 60 80 70 82C80 84 88 90 92 84", 1); p.put(t, t, gap=.6); return p.ink


@drawing("country-loaf")
def _():
    p = Plate(); table(p, 80, 48, 43)
    b = "M6 60C6 40 24 27 48 27S90 40 90 60C90 73 80 79 48 79S6 73 6 60Z"; p.put(b, edge(b, 1.3, 1.4), hatch(b, lambda u, v: lerp(.16, .9, (v * .75 + abs(u - .38) * .7) ** 1.35), 0, 2, -9, 11), gap=.6)
    for x, w in [(22, 13), (37, 16), (53, 17), (69, 14)]:
        s = f"M{x-4} 65C{x-5} {52-w*.3:.1f} {x+2} {41-w*.4:.1f} {x+9} {36-w*.15:.1f}C{x+10.6} {44} {x+6} 58 {x-4} 65Z"
        p.put(s, edge(s, .9, 1), hatch(s, lambda u, v: lerp(.03, .34, u), 62, 1.9), gap=.8)
    for i in range(34):                          # flour
        x, y = 14 + (i * 23.7) % 68, 36 + (i * 13.1) % 34; p.cut(ell(x, y, .55 + (i % 3) * .3, .5))
    crumbs(p, [(12, 83, 1.4), (84, 83, 1.7), (90, 79, 1), (24, 85, 1)]); return p.ink


@drawing("wildflower-honey")
def _():
    p = Plate(); table(p, 88, 46, 32)
    j = "M24 33C18 36 16.6 40 16.6 45V77C16.6 84 20 87 27 87H65C72 87 75.4 84 75.4 77V45C75.4 40 74 36 68 33Z"; p.put(j, edge(j, 1.2, 1.3), gap=.6)
    h = "M19.4 45C28 48.6 64 48.6 72.6 45V76.6C72.6 82 70 84.4 65 84.4H27C22 84.4 19.4 82 19.4 76.6Z"; p.put(h, edge(h, .7, .7), hatch(h, lambda u, v: lerp(.42, .86, abs(u - .34) * 1.5), 90, 1.8, 0, 9, .2)); t = ell(46, 45, 26.6, 3.6); p.put(t, edge(t, .7, .4), hatch(t, lambda u, v: .2, 0, 1.6)); p.cut(line("M23.6 52V76", 2))
    lid = "M21 17C21 12.6 71 12.6 71 17V29C71 34.6 21 34.6 21 29Z"; p.put(lid, edge(lid, 1.2, 1.2), hatch(lid, cyl, 90, 1.7), gap=.7); lt = ell(46, 17, 25, 4.2); p.put(lt, edge(lt, .9, .5), hatch(lt, lambda u, v: lerp(.04, .34, u), 0, 1.7))
    lab = rr(31, 53, 32, 24, 1.4); p.put(lab, edge(lab, .9, .8), edge(rr(32.8, 54.8, 28.4, 20.4, .8), .35, .2), gap=.9)
    w1 = moved(ell(42.6, 60.6, 6, 3), 32, cx=42.6, cy=60.6); w2 = moved(ell(51.4, 60.6, 6, 3), -32, cx=51.4, cy=60.6)
    for w in (w1, w2): p.put(w, edge(w, .6, .6), hatch(w, lambda u, v: .12, 30, 1.5), gap=.3)
    bee = ell(47, 65.6, 4, 6.4); p.put(bee, edge(bee, .8, .8), gap=.4); p.add(*[inter(pp(bee), pp(f"M40 {y}H54V{y+1.9}H40Z")) for y in (61.6, 65.2, 68.8)]); return p.ink


@drawing("long-matches")
def _():
    p = Plate(); table(p, 84, 48, 41)
    tray = "M20 24L74 14L84 28L30 40Z"; p.put(tray, edge(tray, 1, 1), hatch(tray, lambda u, v: .8, -11, 1.6), gap=.5)
    for i in range(7):                           # a row of heads standing out of the tray
        x, y = 27 + i * 8, 33.4 - i * 1.55; s = moved(rr(x - 1.3, y - 24, 2.6, 28, .3), 6 * (i - 3) * .5, cx=x, cy=y); p.put(s, edge(s, .6, .7), gap=.4)
        k = moved(ell(x, y - 25, 2.5, 3.5), 6 * (i - 3) * .5, cx=x, cy=y); p.put(k, edge(k, .7, .7), hatch(k, side(.5, .9), 20, 1.1), gap=.35)
    front = "M20 28L30 41V86L20 72Z"; p.put(front, edge(front, 1.1, 1.2), hatch(front, lambda u, v: .78, 54, 1.6), gap=.5)
    b = "M30 41L85 29V73L30 86Z"; p.put(b, edge(b, 1.2, 1.3), hatch(b, lambda u, v: lerp(.05, .26, u), -12, 2.3), gap=.6)
    fr = "M35 45L80 35.2V69.4L35 80Z"; p.add(edge(fr, .6, .5)); sun = moved(ell(57.5, 57.6, 9.4, 10), 0); p.put(sun, edge(sun, .9, .9), hatch(sun, lambda u, v: lerp(.3, .8, u * .6 + v * .4), -12, 1.5), gap=.5)
    for i in range(16):
        a = i * math.pi / 8; r = 14.6 if i % 2 else 16.6; at = lambda r, a: f"{57.5+r*math.cos(a):.2f} {57.6-.2*r*math.cos(a)+r*.92*math.sin(a):.2f}"
        p.add(f"M{at(11.6, a-.09)}L{at(r, a)}L{at(11.6, a+.09)}Z")
    return p.ink


@drawing("linen-tea-towel")
def _():
    p = Plate(); table(p, 84, 48, 42)
    for i, (y, t) in enumerate([(66, .3), (54, .14), (42, .22)]):     # folded in three
        d = f"M9 {y+4}C9 {y-1} 12 {y-3} 16 {y-3}H82C87 {y-3} 89 {y} 89 {y+4.4}C89 {y+9} 87 {y+12} 82 {y+12}H14C10 {y+12} 9 {y+9} 9 {y+4}Z"
        p.put(d, edge(d, 1.1, 1.3), hatch(d, lambda u, v, t=t: lerp(t * .3, t * 2.4, v), 0, 1.8, 1), gap=.6)
        for x in (66, 71, 76): p.put(f"M{x} {y-3}H{x+2.6}V{y+12}H{x}Z", hatch(f"M{x} {y-3}H{x+2.6}V{y+12}H{x}Z", lambda u, v: .84, 90, 1.1, 0, 5, .4), gap=.3)
        p.add(line(f"M84 {y-1}C87.4 {y+1} 87.4 {y+8} 84 {y+10}", .6))
    top = "M16 39H82L74 22C73 20 71.6 19 69 19H27C24.6 19 23 20 22 22Z"; p.put(top, edge(top, 1.1, 1.1), hatch(top, lambda u, v: lerp(.05, .3, u), 0, 2.2, 1), gap=.6)
    for x, k in ((66, 60.4), (71, 64), (76, 67.6)):
        s = f"M{k} 19H{k+2.1}L{x+2.6} 39H{x}Z"; p.put(s, hatch(s, lambda u, v: .84, 78, 1.1, 0, 5, .4), gap=.3)
    loop = Nib(2, 1.5, -18).sweep("M27 20C22 8 38 6 34 20", 1); p.put(loop, loop, gap=.5)
    q = lambda d: moved(d, 0, -9, 0); sprig_ = Plate(); sprig(sprig_, 43, 36.4, 11, 2, 2.4, 6); p.put(ell(43, 30, 9, 7.6)); p.add(sprig_.ink); return p.ink


@drawing("olive-oil-750-ml")
def _():
    p = Plate(); table(p, 90, 46, 28)
    b = "M39.4 20V32C39.4 38 27 40 27 51V83C27 87 29 89 33 89H59C63 89 65 87 65 83V51C65 40 52.6 38 52.6 32V20Z"; p.put(b, edge(b, 1.2, 1.4), hatch(b, lambda u, v: lerp(.52, .92, abs(u - .3) * 1.5), 90, 1.8, 0, 9, .3), gap=.6); p.cut(line("M31.6 53V83", 1.8), line("M42.4 23V32", 1.1))
    cap = rr(38.4, 8, 15.2, 13.6, 1.4); p.put(cap, edge(cap, 1, 1), hatch(cap, cyl, 90, 1.5), gap=.6); p.put(rr(37.4, 20, 17.2, 3.2, 1), edge(rr(37.4, 20, 17.2, 3.2, 1), .8, .7), gap=.4)
    lab = "M27 54H65V80H27Z"; lab = rr(33.4, 53, 31.4, 28, .8); p.put(lab, edge(lab, .9, .8), edge(rr(35.2, 54.8, 27.8, 24.4, .5), .35, .2), gap=.8)
    leaf(p, 48, 71, 14, 3.2, -38); leaf(p, 49, 71, 14, 3.2, 40); o = ell(49, 69, 4, 5); p.put(o, edge(o, .8, .8), hatch(o, side(.35, .9), 20, 1.2), gap=.5); p.add(G("M40 76.4C45 76 53 76.8 58 76.4", 1, .8, .6))
    for x, y, a in [(76, 84, 25), (85, 81, -30)]:
        e = moved(ell(x, y, 5.4, 4), a, cx=x, cy=y); p.put(e, edge(e, .9, .9), hatch(e, side(.35, .9), a, 1.3), gap=.5); p.cut(moved(ell(x - 2.2, y - 1.3, 1.1, .6), a, cx=x, cy=y))
    return p.ink


@drawing("stoneware-vase")
def _():
    p = Plate(); table(p, 90, 48, 28)
    for x, h, a in [(42, 24, -20), (54, 24, 22), (48, 30, 0)]:
        q = Plate(); sprig(q, x, 36, h, 3, 3, 9); p.ink = union(p.ink, moved(q.ink, a, cx=48, cy=40)) if a else union(minus(p.ink, pp(ell(48, 18, 8, 17))), q.ink)
    b = "M39 34C40 42 24 46 24 63C24 78 33 88.4 48 88.4S72 78 72 63C72 46 56 42 57 34Z"; p.put(b, edge(b, 1.3, 1.4), hatch(b, cyl, 90, 2, 0, 9), gap=.8)
    glaze = "M39 34H57C56 42 72 46 72 63C68 67 65 60 61 63.6C57 68 54 60.4 49 64C44 67.6 41 60 36.6 63.4C32 66.6 28 62 24 63C24 46 40 42 39 34Z"; g = inter(pp(b), pp(glaze)); p.put(g, hatch(g, lambda u, v: lerp(.55, .92, abs(u - .3) * 1.5), 90, 1.7, 0, 9, .4), edge(g, .7, .6)); p.cut(line("M31 55C32.6 50.6 35.4 48 38.6 45.4", 2))
    rim = ell(48, 34, 9.6, 2.6); p.put(rim, edge(rim, 1, .8)); surface(p, 48, 34.2, 7.4, .24, .95)
    for x, a in [(45, -8), (51, 9)]: p.add(moved(line(f"M{x} 34V28", 1), a, cx=48, cy=36))
    return p.ink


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
