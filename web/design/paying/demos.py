"""The four things on the demo page, each as it stands and its moving part alone in the same frame, so the page can move it.

    demos.py pay|rush|cheat|move PART OUT SIZE SAMPLES

    pay    reader, paid (the same reader with its tick), card        rush   spike, slip (one more receipt above it)
    cheat  book, lock                                                move   shop
"""
import random, sys
from kit import *
what, part, out, size, samples = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
INKY, NAVY, BUTTER, SAGE, IVORY = '#161a17', '#1f2e4a', '#f7e8ae', '#455d49', '#f4f4ee'
LEAVES = ('M50 78C34 76 22 64 18 46C36 46 48 58 50 78Z', 'M50 78C66 76 78 64 82 46C64 46 52 58 50 78Z', 'M50 50C38 48 28 38 26 22C40 24 49 34 50 50Z', 'M50 50C62 48 72 38 74 22C60 24 51 34 50 50Z', 'M48 96L52 96L52 8L48 8Z')
eye, to, lens = (0, -6.4, 5.0), (0, 0, .42), 78

def reader(screen):
    """A card reader lying on the counter: a small screen, twelve keys, and a slot for the card."""
    r = empty('reader'); shell = mat('shell', IVORY, .3, coat=.7, coat_r=.12); under = mat('under', '#cfd6cc', .5)
    slab('under', rr(1.16, 1.98, .2), .14, .05, under, r, res=8, z=.07)
    slab('shell', rr(1.2, 2.02, .22), .2, .075, shell, r, res=12, z=.22)
    slab('bezel', rr(1.0, .76, .09), .02, .008, mat('bezel', '#0e141f', .1, coat=1, coat_r=.02), r, res=6, z=.32).location.y = .5
    g = slab('screen', rr(.93, .69, .065), .004, .001, imgmat('screen', f'tex/{screen}.png', .5, emit=1.15, coat=.02), r, res=1, z=.3325); g.location.y = .5
    key = mat('key', '#e3e8e0', .45, coat=.3, coat_r=.2); mark = mat('mark', '#4b554c', .5); marks = {(0, 3): '#d3574c', (1, 3): BUTTER, (2, 3): SAGE}
    for i in range(3):
        for j in range(4):
            m = mat('k', marks[i, j], .4, coat=.4) if (i, j) in marks else key
            at = ((i - 1) * .32, -.10 - j * .235); k = slab('key', rr(.26, .175, .06), .06, .022, m, r, res=6, z=.335); k.location.x, k.location.y = at
            c = bpy.data.curves.new('n', 'FONT'); c.body = ('123', '456', '789', '×0✓')[j][i] if j < 3 else ''; c.font = bpy.data.fonts.load(D + 'hk.ttf', check_existing=True); c.align_x = c.align_y = 'CENTER'; c.size = .12; c.extrude = .001; c.materials.append(mark); link(bpy.data.objects.new('n', c), r).location = (*at, .366)
    r.rotation_euler = (0, 0, R(-16)); r.location = (-.30, -.12, 0); return r
def card():
    """The customer's card, over the reader."""
    r = empty('card'); m = imgmat('pay', 'tex/pay.png', .3, coat=.35)
    slab('card', rr(.856, .54, .036), .012, .0035, m, r, res=3)
    r.scale = (1.72,) * 3; r.rotation_euler = (R(9), R(-13), R(20)); r.location = (.52, .62, 1.12); return r
def slip(k, rnd, m, top=False):
    """One receipt, curled, with its hole on the spike."""
    w, l = .64, 1.1 + rnd.random() * .16; nx, ny = 8, 26; a, b = rnd.uniform(-.1, .1), rnd.uniform(.05, .17); hole = rnd.uniform(-.14, .2)
    v = []; f = []
    for j in range(ny + 1):
        for i in range(nx + 1):
            x = (i / nx - .5) * w; y = (j / ny - .5) * l
            v.append((x, y - hole, b * (y / (l / 2)) ** 2 * (1.5 if top else .62) + a * x * y * .8 + .05 * (x / w) ** 2))
    for j in range(ny):
        for i in range(nx): n = j * (nx + 1) + i; f.append((n, n + 1, n + nx + 2, n + nx + 1))
    o = mesh('slip', v, f, m, None, True); uv = o.data.uv_layers.new()
    for q in o.data.loops: n = q.vertex_index; uv.data[q.index].uv = ((n % (nx + 1)) / nx, (n // (nx + 1)) / ny)
    s = o.modifiers.new('t', 'SOLIDIFY'); s.thickness = .004; return o
def paper(color, printed=True):
    m = mat('paper', color, .8, sheen=.1)
    if printed:
        t = m.node_tree; im = t.nodes.new('ShaderNodeTexImage'); im.image = bpy.data.images.load(D + 'tex/demo-slip.png', check_existing=True); mix = t.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'MULTIPLY'; mix.inputs[0].default_value = 1
        mix.inputs[6].default_value = srgb(color); t.links.new(im.outputs['Color'], mix.inputs[7]); t.links.new(mix.outputs[2], t.nodes['Principled BSDF'].inputs['Base Color'])
    return m
def spike():
    """What a shop puts its receipts on at the end of a sale."""
    metal = steel(); base = mat('base', NAVY, .2, coat=1, coat_r=.05); r = empty('spike')
    lathe('base', [(0, .0), (.62, .0), (.655, .018), (.665, .05), (.65, .085), (.6, .105), (.2, .13), (.09, .15), (.05, .19), (0, .2)], base, r)
    lathe('needle', [(.021, .15), (.019, 1.5), (.014, 1.86), (.004, 1.99), (0, 2.0)], metal, r, 32)
    rnd = random.Random(11); tints = [paper(c) for c in ('#ffffff', '#ffffff', '#f4f6f0', '#dfe9f1', '#e3eadd')]; z = .2; turn = 0
    for k in range(34):
        o = slip(k, rnd, tints[rnd.randrange(5)], k == 33); turn += rnd.uniform(38, 122); o.parent = r; o.location = (0, 0, z); o.rotation_euler = (R(rnd.uniform(-3, 3)), R(rnd.uniform(-3, 3)), R(turn) if k < 33 else R(-24)); z += .0295
    return r, z
def book():
    """The books, closed and strapped."""
    r = empty('book'); W, H, T = 1.72, 2.16, .34
    pages = mat('pages', '#f6f3ea', .85); n = pages.node_tree; tc = n.nodes.new('ShaderNodeTexCoord'); w = n.nodes.new('ShaderNodeTexWave'); w.bands_direction = 'Z'; w.inputs['Scale'].default_value = 26; w.inputs['Distortion'].default_value = .6; rp = n.nodes.new('ShaderNodeValToRGB'); rp.color_ramp.elements[0].color = srgb('#dcd7c8'); rp.color_ramp.elements[1].color = srgb('#fbf9f2')
    n.links.new(tc.outputs['Object'], w.inputs['Vector']); n.links.new(w.outputs['Fac'], rp.inputs[0]); n.links.new(rp.outputs[0], n.nodes['Principled BSDF'].inputs['Base Color'])
    under = slab('back', rr(W, H, .07), .05, .02, L2, r, res=6, z=.025)
    b = slab('pages', rr(W - .12, H - .14, .02), T - .08, .006, pages, r, res=2, z=T / 2); b.location.x = .03
    f = panel('front', W, H, .07, lambda x: np.full_like(x, H / 2), .05, L1, r, T - .045, bulge=.012, thread=THREAD, groove=.075, seam_top=True)
    sp = slab('spine', rr(.30, H, .07), T + .03, .06, L2, r, res=8, z=T / 2 + .01); sp.location.x = -W / 2 + .03
    strap = mat('strap', '#e9e2cf', .55, sheen=.3)
    slab('strap', rr(W + .09, .25, .03), .02, .006, strap, r, res=3, z=T + .032).location.y = .0
    e = slab('strapside', rr(T + .04, .25, .02), .02, .006, strap, r, res=3, z=T / 2 + .01); e.rotation_euler = (0, R(90), 0); e.location.x = W / 2 + .045
    plate = slab('plate', rr(.5, .4, .07), .022, .008, steel(), r, res=5, z=T + .05); plate.location.x = .34
    r.rotation_euler = (0, 0, R(-20)); r.location = (-.02, .08, 0); return r
def lock():
    """The lock on its strap. It does not open."""
    r = empty('lock'); body = mat('body', BUTTER, .22, coat=1, coat_r=.05); metal = steel(); dark = mat('dark', NAVY, .4)
    p = empty('p', r)
    slab('body', rr(.66, .58, .13), .22, .05, body, p, res=10, z=.13)
    t = np.linspace(0, math.pi, 30); tube('shackle', [(-.2, .2, .13), (-.2, .36, .13)] + [(-.2 * math.cos(a), .42 + .22 * math.sin(a), .13) for a in t] + [(.2, .36, .13), (.2, .2, .13)], .045, metal, p)
    lathe('hole', [(0, .241), (.062, .241), (.066, .246), (0, .247)], dark, p, 40).location.y = .03
    slab('slot', rr(.048, .17, .018), .006, .001, dark, p, res=1, z=.244).location.y = -.055
    r.scale = (1.06,) * 3; r.rotation_euler = (0, 0, R(-20)); r.location = (.34 * math.cos(R(20)) + .02, -.34 * math.sin(R(20)) - .30, .40); return r
def shop():
    """A whole shop on a trolley."""
    r = empty('shop'); wall = mat('wall', IVORY, .7); trim = mat('trim', NAVY, .35, coat=.6, coat_r=.1); glass = mat('glass', '#dbe8ee', .05, coat=1, coat_r=.02); white = mat('white', '#fbfaf5', .6, sheen=.2); stripe = mat('stripe', SAGE, .6, sheen=.2); warm = mat('warm', '#ffe9b0', .6); rubber = mat('rubber', '#22272a', .7); metal = steel()
    plank = wood('plank', '#e6d3b4', '#cdb18a', 'x'); F = .36
    box('deck', 2.24, 1.5, .1, plank, r, (0, 0, F - .1), .03)
    for x in (-.86, .86):
        for y in (-.66, .66):
            w = lathe('wheel', [(0, -.06), (.1, -.06), (.14, -.055), (.175, -.04), (.185, 0), (.175, .04), (.14, .055), (.1, .06), (0, .06)], rubber, r, 48); w.rotation_euler = (R(90), 0, 0); w.location = (x, y, .185)
            h = lathe('hub', [(0, -.07), (.07, -.07), (.08, -.05), (.08, .05), (.07, .07), (0, .07)], metal, r, 32); h.rotation_euler = (R(90), 0, 0); h.location = (x, y, .185)
    tube('handle', [(1.06, -.48, F)] + curve([(1.06, -.48, F), (1.12, -.48, .8), (1.3, -.48, 1.34), (1.36, -.44, 1.42), (1.37, 0, 1.43), (1.36, .44, 1.42), (1.3, .48, 1.34), (1.12, .48, .8), (1.06, .48, F)]), .035, metal, r)
    W, Dp, H = 1.62, 1.02, 1.36; front = -Dp / 2
    box('house', W, Dp, H, wall, r, (0, 0, F), .02); box('cornice', W + .1, Dp + .1, .1, trim, r, (0, 0, F + H), .02); box('roof', W - .1, Dp - .1, .05, wall, r, (0, 0, F + H + .075), .01); box('skirt', W + .03, Dp + .03, .09, trim, r, (0, 0, F), .01)
    def leaf(name, w, h, m, x, z, y=0, t=.03, rad=.03):
        o = slab(name, rr(w, h, rad), t, min(.008, t / 3), m, r, res=3); o.rotation_euler = (R(90), 0, 0); o.location = (x, front - .012 - y, z); return o
    leaf('wframe', .92, .72, trim, -.26, F + .58); leaf('pane', .82, .62, warm, -.26, F + .58, .014)
    leaf('dframe', .46, .98, trim, .52, F + .55); leaf('door', .37, .90, stripe, .52, F + .55, .014, rad=.02); leaf('dglass', .25, .42, glass, .52, F + .72, .03, .012, .12)
    kn = lathe('knob', [(0, 0), (.022, .01), (.026, .03), (.016, .045), (0, .05)], metal, r, 24); kn.rotation_euler = (R(90), 0, 0); kn.location = (.38, front - .05, F + .5)
    # the window's goods
    shelf = F + .30
    for x, h, rad, c in ((-.56, .2, .06, '#d9694f'), (-.40, .30, .05, '#f7e8ae'), (-.24, .16, .075, '#8fb0c9'), (-.06, .26, .055, '#455d49'), (.08, .18, .045, '#d9694f')):
        o = lathe('thing', [(0, 0), (rad, 0), (rad, h * .8), (rad * .7, h * .92), (0, h)], mat('thing', c, .4, coat=.4), r, 40); o.location = (x, front - .055, shelf)
    box('sill', .98, .12, .04, trim, r, (-.26, front - .05, F + .22), .01)
    # the awning: sewn stripes with a scalloped edge
    n = 9; aw = W + .1; top, low, reach = F + 1.30, F + 1.02, .46; sw = aw / n
    for k in range(n):
        x0 = -aw / 2 + k * sw; m = stripe if k % 2 == 0 else white; v = [(x0, front, top), (x0 + sw, front, top), (x0 + sw, front - reach, low), (x0, front - reach, low)]; f = [(0, 3, 2, 1)]
        s = [(x0 + sw / 2 + sw / 2 * math.cos(a), front - reach - .004, low - .055 - sw * .42 * math.sin(a)) for a in np.linspace(0, math.pi, 14)]; i = len(v); v += [(x0 + sw, front - reach - .004, low), *s, (x0, front - reach - .004, low)]; f.append(tuple(range(i, len(v)))[::-1])
        o = mesh('stripe', v, f, m, r); o.modifiers.new('t', 'SOLIDIFY').thickness = .014
    for s in (-1, 1): mesh('side', [(s * aw / 2, front, top), (s * aw / 2, front - reach, low), (s * aw / 2, front, low)], [(0, 1, 2)], stripe if n % 2 else white, r).modifiers.new('t', 'SOLIDIFY').thickness = .012
    # the board over the door, with the shop's leaf
    b = leaf('board', .62, .5, trim, 0, F + H + .34, .0, .07, .14)
    for p in LEAVES: q = drawn(p, .36, warm, r, .006, 50, 100); q.rotation_euler = (R(90), 0, 0); q.location = (0, front - .055, F + H + .345)
    box('pot', .18, .18, .18, mat('pot', '#d9694f', .6), r, (.92, -.5, F), .02)
    g = mat('green', '#6f8f6a', .7, sheen=.3); rnd = random.Random(4)
    for k in range(22):
        a = rnd.uniform(0, 2 * math.pi); q = rnd.uniform(.03, .15); tube('stalk', curve([(.92, -.5, F + .17), (.92 + q * .5 * math.cos(a), -.5 + q * .5 * math.sin(a), F + .34), (.92 + q * math.cos(a), -.5 + q * math.sin(a), F + .36 + rnd.uniform(0, .16))], 6), .012, g, r)
    r.rotation_euler = (0, 0, R(24)); return r

floor = part not in ('card', 'slip', 'lock')
if what == 'pay':
    lens = 92; to = (.06, .06, .5)
    if part == 'card': card()
    else: reader('demo-ok' if part == 'paid' else 'demo-ask')
if what == 'rush':
    eye, to, lens = (0, -6.8, 3.5), (0, 0, .92), 98
    if part == 'slip': o = slip(99, random.Random(5), paper('#ffffff'), True); o.location = (.06, 0, 1.72); o.rotation_euler = (R(8), R(-6), R(22))
    else: spike()
if what == 'cheat':
    lens = 100; to = (0, 0, .2)
    if part == 'lock': lock()
    else: book()
if what == 'move': eye, to, lens = (0, -7.4, 3.6), (.05, 0, 1.06), 88; shop()
shoot(out, size, samples, eye, to, lens, floor)
