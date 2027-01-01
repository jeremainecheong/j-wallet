"""Things from a shop's counter, each on its own with nothing behind it, lit like the wallet.

    objects.py stamp|open|closed|bag OUT SIZE SAMPLES       (PAYING_DIR as for scene.py; it also needs display.ttf, a fixed
                                                             cut of the headline face)
"""
import sys
from kit import *
what, out, size, samples = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])

def stamp():
    """A rubber stamp: a lacquered handle, a block of pale wood, and the rubber under it."""
    lacquer = mat('lacquer', '#3f5644', .22, coat=1, coat_r=.06); metal = steel()
    r = empty('stamp')
    lathe('handle', curve([(.0, 1.52), (.13, 1.505), (.235, 1.43), (.285, 1.29), (.262, 1.13), (.19, .97), (.128, .82), (.112, .66), (.135, .52), (.2, .43), (.215, .385)][::-1]), lacquer, r)
    lathe('ring', [(.0, .345), (.222, .345), (.23, .352), (.23, .385), (.222, .392), (.0, .392)], metal, r)
    block = slab('block', rr(1.02, .84, .12), .27, .05, wood('beech', '#e6d3b4', '#cdb18a', 'x'), r, res=8); block.location.z = .215
    slab('pad', rr(.95, .77, .1), .075, .012, mat('rubber', '#23272a', .7), r, z=.04)
    return r, (0, -5.1, 2.5), (0, 0, .70), 74
def sign(text, plate, ink, edge):
    """A door sign on its cord. Both sides are pictures, so the page can turn it."""
    r = empty('sign'); enamel = mat('enamel', plate, .16, coat=1, coat_r=.03)
    p = empty('plate', r); p.rotation_euler = (R(90), 0, 0)
    slab('rim', rr(1.62, .78, .17), .07, .02, mat('rim', edge, .2, coat=1), p, res=8)
    slab('face', rr(1.54, .70, .14), .02, .006, enamel, p, z=.036)
    words(text, .40, mat('ink', ink, .3, coat=.6), p, z=.048, y=-.012)
    metal = steel(); cord = mat('cord', '#e9e2cf', .8, sheen=.5)
    for x in (-.62, .62):
        e = lathe('eye', [(.0, .046), (.036, .046), (.04, .052), (.036, .058), (.0, .058)], metal, p); e.location.x = x; e.location.y = .285
    tube('cord', [(-.62, -.066, .29), (-.60, -.05, .36)] + [(-.58 * (1 - t), -.03, .40 + .52 * t) for t in np.linspace(0, 1, 12)] + [(.58 * t, -.03, .92 - .52 * t) for t in np.linspace(0, 1, 12)] + [(.60, -.05, .36), (.62, -.066, .29)], .0135, cord, r)
    nail = lathe('nail', [(.0, .0), (.05, .0), (.055, .012), (.045, .03), (.0, .036)], metal, r); nail.rotation_euler = (R(90), 0, 0); nail.location = (0, -.03, .925)
    return r, (0, -6.2, .42), (0, 0, .28), 92
def bag():
    """A paper bag with the logo on it, for an order that waits at the counter."""
    paper = mat('paper', '#f3efe6', .75, sheen=.1); inside = mat('inside', '#d9d3c4', .85); r = empty('bag')
    w, d, h = .56, .30, 1.34
    def side(name, pts, m):
        me = bpy.data.meshes.new(name); me.from_pydata(pts, [], [(0, 1, 2, 3)]); me.materials.append(m); o = link(bpy.data.objects.new(name, me), r)
        s = o.modifiers.new('t', 'SOLIDIFY'); s.thickness = .006; return o
    lean = .035
    side('front', [(-w, -d, 0), (w, -d, 0), (w - .004, -d + lean, h), (-w + .004, -d + lean, h)], paper)
    side('back', [(w, d, 0), (-w, d, 0), (-w + .004, d - lean, h), (w - .004, d - lean, h)], paper)
    for s in (-1, 1):
        mid = .075  # the gusset folds inward
        side(f'g{s}a', [(s * w, -d, 0), (s * w, 0, 0), (s * (w - mid), 0, h), (s * (w - .004), -d + lean, h)][::s], paper)
        side(f'g{s}b', [(s * w, 0, 0), (s * w, d, 0), (s * (w - .004), d - lean, h), (s * (w - mid), 0, h)][::s], paper)
    side('floor', [(-w, -d, .004), (w, -d, .004), (w, d, .004), (-w, d, .004)], inside)
    fold = slab('fold', rr(2 * w - .004, .16, .004), .004, .001, paper, r, res=1); fold.rotation_euler = (R(90 - 1.5), 0, 0); fold.location = (0, -d + lean - .008, h - .082)
    rope = mat('rope', '#4b6150', .8, sheen=.5)
    for y, k in ((-d + lean - .02, 1), (d - lean + .01, 0)):
        t = np.linspace(0, math.pi, 30); tube('grip', [(-.21, y, h - .1), (-.21, y, h)] + [(-.21 * math.cos(a), y - .05 * k * math.sin(a), h + .30 * math.sin(a)) for a in t] + [(.21, y, h), (.21, y, h - .1)], .014, rope, r)
    o = logo(.46, mat('print', '#455d49', .7), r); o.rotation_euler = (R(90 - 1.5), 0, 0); o.location = (0, -d + .012, .60)
    r.rotation_euler = (0, 0, R(-24))
    return r, (0, -6.0, 2.3), (0, 0, .78), 84

made = {'stamp': stamp, 'open': lambda: sign('Open', '#1f2e4a', '#f7e8ae', '#16233b'), 'closed': lambda: sign('Closed', '#f3efe4', '#1f2e4a', '#1f2e4a'), 'bag': bag}[what]()
_, eye, to, lens = made
shoot(out, size, samples, eye, to, lens)
