"""What the separate objects share: turned pieces, tubes, wood, lettering, the logo, and one studio to photograph them in."""
import math, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
_argv, sys.argv = sys.argv, ['scene.py', 'x', 'kit']
import bpy, numpy as np
from scene import S, D, R, srgb, mat, imgmat, slab, rr, link, empty, light, leather, panel, Vector, LOGO, L1, L2, THREAD
sys.argv = _argv

def mesh(name, verts, faces, m, parent=None, smooth=False):
    me = bpy.data.meshes.new(name); me.from_pydata([tuple(map(float, v)) for v in verts], [], [tuple(map(int, f)) for f in faces]); me.update()
    for p in me.polygons: p.use_smooth = smooth
    me.materials.append(m); return link(bpy.data.objects.new(name, me), parent)
def box(name, w, d, h, m, parent=None, at=(0, 0, 0), bevel=.012):
    """A block standing on `at`."""
    o = slab(name, rr(w, d, max(bevel, .004), 4), h, min(bevel, h / 2.2), m, parent, res=3); o.location = (at[0], at[1], at[2] + h / 2); return o
def lathe(name, profile, m, parent=None, turns=96):
    """A turned piece: the profile (radius, height) from bottom to top, taken round."""
    n = len(profile); verts = []; faces = []
    for k in range(turns):
        a = 2 * math.pi * k / turns; verts += [(r * math.cos(a), r * math.sin(a), z) for r, z in profile]
    for k in range(turns):
        j = (k + 1) % turns; faces += [(k * n + i, j * n + i, j * n + i + 1, k * n + i + 1) for i in range(n - 1)]
    return mesh(name, verts, faces, m, parent, True)
def curve(points, steps=14):
    """A smooth line through the points (Catmull-Rom)."""
    p = np.array(points, float); p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]]); o = []
    for i in range(1, len(p) - 2):
        for t in np.linspace(0, 1, steps, endpoint=False):
            o.append(.5 * ((2 * p[i]) + (-p[i-1] + p[i+1]) * t + (2 * p[i-1] - 5 * p[i] + 4 * p[i+1] - p[i+2]) * t * t + (-p[i-1] + 3 * p[i] - 3 * p[i+1] + p[i+2]) * t ** 3))
    o.append(p[-2]); return [tuple(map(float, q)) for q in o]
def tube(name, points, radius, m, parent=None):
    c = bpy.data.curves.new(name, 'CURVE'); c.dimensions = '3D'; c.bevel_depth = radius; c.bevel_resolution = 6; c.use_fill_caps = True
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
    """Lettering in the headline face (display.ttf, a fixed cut of it)."""
    c = bpy.data.curves.new(text, 'FONT'); c.body = text; c.font = bpy.data.fonts.load(D + 'display.ttf'); c.align_x = 'CENTER'; c.align_y = 'CENTER'; c.size = scale; c.extrude = depth; c.bevel_depth = .0015; c.space_character = .95
    c.materials.append(m); o = link(bpy.data.objects.new(text, c), parent); o.location = (0, y, z); return o
def drawn(path, size, m, parent, depth=.0005, middle=32, span=36):
    """An icon's path, flat or standing up by `depth`. The drawing is `span` wide round `middle`, and comes out `size` wide."""
    c = bpy.data.curves.new('drawn', 'CURVE'); c.dimensions = '2D'; c.fill_mode = 'BOTH'; c.extrude = depth
    for sub in path.split('Z')[:-1]:
        pts = []
        for cmd, arg in re.findall(r'([MLC])([^MLCZ]*)', sub):
            n = [float(q) for q in arg.split()]; n = list(zip(n[::2], n[1::2]))
            if cmd != 'C': pts.append(n[0]); continue
            a = pts[-1]
            for k in range(1, 15):
                t = k / 14; pts.append(tuple((1-t)**3*a[i]+3*(1-t)**2*t*n[0][i]+3*(1-t)*t*t*n[1][i]+t**3*n[2][i] for i in (0, 1)))
        s = c.splines.new('POLY'); s.points.add(len(pts) - 1); s.use_cyclic_u = True
        for q, (x, y) in zip(s.points, pts): q.co = ((x - middle) / span * size, -(y - middle) / span * size, 0, 1)
    c.materials.append(m); return link(bpy.data.objects.new('drawn', c), parent)
def logo(size, m, parent): return drawn(LOGO, size, m, parent)
def steel(): return mat('steel', '#c9cec9', .25, metal=1)
def shoot(out, size, samples, eye, to, lens, floor=False, only=None):
    """The same three lights for every object. With a floor, its shadow is kept too. `only` names what is in this picture."""
    light('key', (-2.6, -2.6, 4.4), 1.6, 210, '#fffaf0', (0, 0, .6)); light('fill', (3.4, -3.0, 2.0), 2.6, 60, '#eef4ff', (0, 0, .5)); light('rim', (1.6, 3.2, 3.0), 1.6, 90, '#ffffff', (0, 0, .7))
    w = bpy.data.worlds.new('w'); S.world = w; w.use_nodes = True; w.node_tree.nodes['Background'].inputs[0].default_value = srgb('#e9eeea'); w.node_tree.nodes['Background'].inputs[1].default_value = .75
    if floor: bpy.ops.mesh.primitive_plane_add(size=40); bpy.context.object.is_shadow_catcher = True
    c = bpy.data.cameras.new('c'); o = link(bpy.data.objects.new('c', c)); S.camera = o; o.location = eye; o.rotation_euler = (Vector(to) - Vector(eye)).to_track_quat('-Z', 'Y').to_euler(); c.lens = lens
    S.render.engine = 'CYCLES'; S.cycles.samples = samples; S.cycles.use_denoising = True; S.cycles.max_bounces = 6; S.render.film_transparent = True
    S.render.resolution_x = S.render.resolution_y = size; S.view_settings.view_transform = 'Khronos PBR Neutral'; S.view_settings.exposure = .1; S.render.image_settings.color_mode = 'RGBA'; S.render.filepath = out
    bpy.ops.render.render(write_still=True)
