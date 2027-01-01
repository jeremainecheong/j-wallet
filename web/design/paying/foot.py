"""The foot of the public pages: the pocket of a wide wallet with the logo pressed into it, clear above its edge.

    foot.py OUT WIDTH HEIGHT SAMPLES wide|tall      -> OUT.png, and OUT.surface.png and OUT.depth.png for the light

tex/press.png is the logo in white on black, 3000 by 900."""
import os, sys
out, w, h, samples, part = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
sys.argv = ['scene.py', out, part]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, numpy as np, scene
from scene import S, D, R, srgb, empty, light, link, panel, THREAD
# In the scene's own lengths, so the grain and the stitches are as large as on the wallet.
W0 = {'wide': 3.3, 'tall': 1.5}[part]; H0 = W0 * h / w; press = {'wide': 1.9, 'tall': 1.18}[part]
L = scene.leather('foot', os.environ.get('L1A', '#8f9d86'), os.environ.get('L1B', '#7d8b74'), 190, .38, .4)
t = L.node_tree; N, K = t.nodes, t.links; b = N['Principled BSDF']
tc = N.new('ShaderNodeTexCoord'); m = N.new('ShaderNodeMapping'); im = N.new('ShaderNodeTexImage')
im.image = bpy.data.images.load(D + 'tex/press.png'); im.image.colorspace_settings.name = 'Non-Color'; im.extension = 'CLIP'; im.interpolation = 'Cubic'
py = -H0 * .16
m.inputs['Scale'].default_value = (1 / press, 1 / (press * .3), 1); m.inputs['Location'].default_value = (.5, .5 - py / (press * .3), 0)
K.new(tc.outputs['Object'], m.inputs[0]); K.new(m.outputs[0], im.inputs[0])
# The press leaves soft shoulders: the same mask once more, blurred, is the height.
from PIL import Image, ImageFilter
soft = Image.open(D + 'tex/press.png').convert('L').resize((1500, 450)); soft = soft.filter(ImageFilter.GaussianBlur(4)); soft.save(D + 'tex/press_soft.png')
ih = N.new('ShaderNodeTexImage'); ih.image = bpy.data.images.load(D + 'tex/press_soft.png'); ih.image.colorspace_settings.name = 'Non-Color'; ih.extension = 'CLIP'; ih.interpolation = 'Cubic'; K.new(m.outputs[0], ih.inputs[0])
down = N.new('ShaderNodeBump'); down.invert = True; down.inputs['Strength'].default_value = 1; down.inputs['Distance'].default_value = .016; K.new(ih.outputs['Color'], down.inputs['Height'])
grain = b.inputs['Normal'].links[0].from_node; K.new(down.outputs[0], grain.inputs['Normal'])
dark = N.new('ShaderNodeMix'); dark.data_type = 'RGBA'; dark.blend_type = 'MULTIPLY'; dark.inputs[7].default_value = (.66, .70, .66, 1)
base = b.inputs['Base Color'].links[0].from_socket; K.new(im.outputs['Color'], dark.inputs[0]); K.new(base, dark.inputs[6]); K.new(dark.outputs[2], b.inputs['Base Color'])

def edge(x):
    # the logo's one curve, across the whole page
    k = np.clip(x / W0 + .5, 0, 1); return H0 * .5 - H0 * .05 - H0 * .17 * np.sin(np.pi * k ** 1.25)
r = empty('r')
o = panel('foot', W0 * 1.12, H0 * 1.5, .02, edge, .045, L, r, 0, bulge=.03, thread=THREAD, groove=.05, nx=int(360 * W0 / 1.2), ny=200)
S.render.film_transparent = True
light('key', (-W0 * .55, 2.4, 2.6), 1.6, float(os.environ.get('LK', '120')) * W0 / 2, '#fffaf0', (0, 0, 0)); light('fill', (W0 * .5, -2.2, 3.6), 2.6, float(os.environ.get('LF', '40')) * W0 / 2, '#eef4ff', (0, 0, 0))
world = bpy.data.worlds.new('w'); S.world = world; world.use_nodes = True; world.node_tree.nodes['Background'].inputs[0].default_value = srgb('#dfe6e2'); world.node_tree.nodes['Background'].inputs[1].default_value = float(os.environ.get('LW', '.9'))
c = bpy.data.cameras.new('c'); co = link(bpy.data.objects.new('c', c)); S.camera = co; co.location = (0, 0, 5); c.type = 'ORTHO'; c.ortho_scale = W0
S.render.engine = 'CYCLES'; S.cycles.samples = samples; S.cycles.use_denoising = True; S.render.resolution_x = w; S.render.resolution_y = h; S.view_settings.view_transform = 'Khronos PBR Neutral'; S.render.image_settings.color_mode = 'RGBA'
S.render.filepath = out + '.png'; bpy.ops.render.render(write_still=True)
import surface
surface.maps(out, (4.7, 5.0), 24)
