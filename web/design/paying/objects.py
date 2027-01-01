"""Things from a shop's counter, each on its own with nothing behind it, lit like the wallet.

    objects.py stamp|open|closed|bag OUT SIZE SAMPLES       (PAYING_DIR as for scene.py; it also needs display.ttf, a fixed
                                                             cut of the headline face)
"""
import os, sys, math
what, out, size, samples = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
sys.argv = ['scene.py', out, what]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh, numpy as np, scene
from scene import S, D, R, srgb, mat, slab, rr, link, empty, light, Vector, LOGO

def lathe(name, profile, m, parent=None, turns=96):
    """A turned piece: the profile (radius, height) from bottom to top, taken round."""
    me = bpy.data.meshes.new(name); n = len(profile); verts = []; faces = []
    for k in range(turns):
        a = 2 * math.pi * k / turns
        verts += [(r * math.cos(a), r * math.sin(a), z) for r, z in profile]
    for k in range(turns):
        j = (k + 1) % turns
        faces += [(k * n + i, j * n + i, j * n + i + 1, k * n + i + 1) for i in range(n - 1)]
    me.from_pydata(verts, [], faces); me.update()
    for p in me.polygons: p.use_smooth = True
    me.materials.append(m); return link(bpy.data.objects.new(name, me), parent)
def curve(points, steps=14):
    """A smooth line through the points (Catmull-Rom)."""
    p = np.array(points, float); p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]]); o = []
    for i in range(1, len(p) - 2):
        for t in np.linspace(0, 1, steps, endpoint=False):
            o.append(.5 * ((2 * p[i]) + (-p[i-1] + p[i+1]) * t + (2 * p[i-1] - 5 * p[i] + 4 * p[i+1] - p[i+2]) * t * t + (-p[i-1] + 3 * p[i] - 3 * p[i+1] + p[i+2]) * t ** 3))
    o.append(p[-2]); return [tuple(map(float, q)) for q in o]
def tube(name, points, radius, m, parent=None):
    c = bpy.data.curves.new(name, 'CURVE'); c.dimensions = '3D'; c.bevel_depth = radius; c.bevel_resolution = 6
    s = c.splines.new('POLY'); s.points.add(len(points) - 1)
    for a, b in zip(s.points, points): a.co = (*b, 1)
    c.materials.append(m); return link(bpy.data.objects.new(name, c), parent)
def wood(name, a, b, along='z'):
    m = mat(name, a, .5, coat=.25, coat_r=.3); t = m.node_tree; N, L = t.nodes, t.links
    tc = N.new('ShaderNodeTexCoord'); mp = N.new('ShaderNodeMapping'); mp.inputs['Scale'].default_value = {'x': (1.2, 14, 14), 'z': (14, 14, 1.2)}[along]
    n = N.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value = 2.2; n.inputs['Detail'].default_value = 6; n.inputs['Distortion'].default_value = .6
    r = N.new('ShaderNodeValToRGB'); r.color_ramp.elements[0].position = .36; r.color_ramp.elements[1].position = .68; r.color_ramp.elements[0].color = srgb(b); r.color_ramp.elements[1].color = srgb(a)
    L.new(tc.outputs['Object'], mp.inputs[0]); L.new(mp.outputs[0], n.inputs['Vector']); L.new(n.outputs['Fac'], r.inputs[0]); L.new(r.outputs[0], N['Principled BSDF'].inputs['Base Color'])
    return m
def words(text, scale, m, parent, y=0, z=0, depth=.004):
    c = bpy.data.curves.new(text, 'FONT'); c.body = text; c.font = bpy.data.fonts.load(D + 'display.ttf'); c.align_x = 'CENTER'; c.align_y = 'CENTER'; c.size = scale; c.extrude = depth; c.bevel_depth = .0015; c.space_character = .95
    c.materials.append(m); o = link(bpy.data.objects.new(text, c), parent); o.location = (0, y, z); return o

def stamp():
    """A rubber stamp: a lacquered handle, a block of pale wood, and the rubber under it."""
    lacquer = mat('lacquer', '#3f5644', .22, coat=1, coat_r=.06); steel = mat('steel', '#c9cec9', .25, metal=1)
    r = empty('stamp')
    lathe('handle', curve([(.0, 1.52), (.13, 1.505), (.235, 1.43), (.285, 1.29), (.262, 1.13), (.19, .97), (.128, .82), (.112, .66), (.135, .52), (.2, .43), (.215, .385)][::-1]), lacquer, r)
    lathe('ring', [(.0, .345), (.222, .345), (.23, .352), (.23, .385), (.222, .392), (.0, .392)], steel, r)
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
    steel = mat('steel', '#c9cec9', .25, metal=1); cord = mat('cord', '#e9e2cf', .8, sheen=.5)
    for x in (-.62, .62):
        e = lathe('eye', [(.0, .046), (.036, .046), (.04, .052), (.036, .058), (.0, .058)], steel, p); e.location.x = x; e.location.y = .285
    tube('cord', [(-.62, -.066, .29), (-.60, -.05, .36)] + [(-.58 * (1 - t), -.03, .40 + .52 * t) for t in np.linspace(0, 1, 12)] + [(.58 * t, -.03, .92 - .52 * t) for t in np.linspace(0, 1, 12)] + [(.60, -.05, .36), (.62, -.066, .29)], .0135, cord, r)
    nail = lathe('nail', [(.0, .0), (.05, .0), (.055, .012), (.045, .03), (.0, .036)], steel, r); nail.rotation_euler = (R(90), 0, 0); nail.location = (0, -.03, .925)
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
    import re
    c = bpy.data.curves.new('logo', 'CURVE'); c.dimensions = '2D'; c.fill_mode = 'BOTH'; c.extrude = .0005
    for sub in LOGO.split('Z')[:-1]:
        pts = []
        for cmd, arg in re.findall(r'([MLC])([^MLCZ]*)', sub):
            n = [float(q) for q in arg.split()]; n = list(zip(n[::2], n[1::2]))
            if cmd != 'C': pts.append(n[0]); continue
            a = pts[-1]
            for k in range(1, 15):
                t = k / 14; pts.append(tuple((1-t)**3*a[i]+3*(1-t)**2*t*n[0][i]+3*(1-t)*t*t*n[1][i]+t**3*n[2][i] for i in (0, 1)))
        s = c.splines.new('POLY'); s.points.add(len(pts) - 1); s.use_cyclic_u = True
        for q, (x, y) in zip(s.points, pts): q.co = ((x - 32) / 36 * .46, -(y - 32) / 36 * .46, 0, 1)
    c.materials.append(mat('print', '#455d49', .7)); o = link(bpy.data.objects.new('logo', c), r); o.rotation_euler = (R(90 - 1.5), 0, 0); o.location = (0, -d + .012, .60)
    r.rotation_euler = (0, 0, R(-24))
    return r, (0, -6.0, 2.3), (0, 0, .78), 84

made = {'stamp': stamp, 'open': lambda: sign('Open', '#1f2e4a', '#f7e8ae', '#16233b'), 'closed': lambda: sign('Closed', '#f3efe4', '#1f2e4a', '#1f2e4a'), 'bag': bag}[what]()
_, eye, to, lens = made
light('key', (-2.6, -2.6, 4.4), 1.6, 210, '#fffaf0', (0, 0, .6)); light('fill', (3.4, -3.0, 2.0), 2.6, 60, '#eef4ff', (0, 0, .5)); light('rim', (1.6, 3.2, 3.0), 1.6, 90, '#ffffff', (0, 0, .7))
W = bpy.data.worlds.new('w'); S.world = W; W.use_nodes = True; W.node_tree.nodes['Background'].inputs[0].default_value = srgb('#e9eeea'); W.node_tree.nodes['Background'].inputs[1].default_value = .75
c = bpy.data.cameras.new('c'); o = link(bpy.data.objects.new('c', c)); S.camera = o; o.location = eye; o.rotation_euler = (Vector(to) - Vector(eye)).to_track_quat('-Z', 'Y').to_euler(); c.lens = lens
S.render.engine = 'CYCLES'; S.cycles.samples = samples; S.cycles.use_denoising = True; S.cycles.max_bounces = 6; S.render.film_transparent = True
S.render.resolution_x = S.render.resolution_y = size; S.view_settings.view_transform = 'Khronos PBR Neutral'; S.view_settings.exposure = .1; S.render.image_settings.color_mode = 'RGBA'; S.render.filepath = out
bpy.ops.render.render(write_still=True)
