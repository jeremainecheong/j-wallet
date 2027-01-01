"""What the light needs to know about a picture of scene.py: which way every point of it faces, and how far away it is.

    surface.py OUT WIDTH HEIGHT wide|tall|front      -> OUT.surface.png and OUT.depth.png, in place with the picture

The page lays a light over the still picture that follows the pointer (components/motion/Lit). Red and green are the
direction of the surface, with the grain and the stitches in it, blue is how much it shines; depth is near white, far black.
Every material is swapped for one that glows in those colours, so nothing has to be lit and a picture takes seconds.
"""
import os, sys
import bpy

# How much of the lamp each thing gives back.
SHINE = {'L1': .95, 'L2': .6, 'foot': .95, 'foil': 1, 'thread': .5, 'chip': 1, 'chipline': .2, 'pay': .6, 'fern': .5, 'books': .4, 'comb': .35, 'glass': .8, 'pscreen': .1, 'tscreen': .1, 'metal': 1, 'till': .7, 'ground': .12}

def glow(material, depth, near, far):
    """Swap what it looks like for what it is."""
    t = material.node_tree; N, L = t.nodes, t.links
    b = next((n for n in N if n.type == 'BSDF_PRINCIPLED'), None)
    o = next(n for n in N if n.type == 'OUTPUT_MATERIAL')
    e = N.get('glow') or N.new('ShaderNodeEmission'); e.name = 'glow'
    mix = N.new('ShaderNodeCombineXYZ')
    if depth:
        d = N.new('ShaderNodeCameraData'); r = N.new('ShaderNodeMapRange')
        r.inputs['From Min'].default_value, r.inputs['From Max'].default_value = far, near
        L.new(d.outputs['View Z Depth'], r.inputs['Value'])
        for i in range(3): L.new(r.outputs['Result'], mix.inputs[i])
    else:
        # The table stays smooth: its paper grain would only make the file larger.
        face = b and material.name != 'ground' and b.inputs['Normal'].links and b.inputs['Normal'].links[0].from_socket
        v = N.new('ShaderNodeVectorTransform'); v.vector_type = 'NORMAL'; v.convert_from = 'WORLD'; v.convert_to = 'CAMERA'
        L.new(face or N.new('ShaderNodeNewGeometry').outputs['Normal'], v.inputs[0])
        half = N.new('ShaderNodeVectorMath'); half.operation = 'MULTIPLY_ADD'
        half.inputs[1].default_value = half.inputs[2].default_value = (.5, .5, .5)
        L.new(v.outputs[0], half.inputs[0])
        split = N.new('ShaderNodeSeparateXYZ'); L.new(half.outputs[0], split.inputs[0])
        L.new(split.outputs[0], mix.inputs[0]); L.new(split.outputs[1], mix.inputs[1])
        mix.inputs[2].default_value = SHINE.get(material.name, .3)
    L.new(mix.outputs[0], e.inputs['Color']); L.new(e.outputs[0], o.inputs['Surface'])

def maps(out, reach, samples):
    """Render both, over what the scene is now. reach: the nearest and the farthest distance from the camera."""
    S = bpy.context.scene
    for l in [o for o in S.objects if o.type == 'LIGHT']: bpy.data.objects.remove(l)
    for o in S.objects:
        if o.name.startswith('bar'): o.hide_render = True
    S.world.node_tree.nodes['Background'].inputs[1].default_value = 0
    S.cycles.samples, S.cycles.use_denoising, S.cycles.max_bounces = samples, False, 0
    S.view_settings.view_transform, S.view_settings.exposure = 'Raw', 0
    S.render.engine = 'CYCLES'
    for name, depth in (('surface', False), ('depth', True)):
        for m in bpy.data.materials:
            if m.node_tree: glow(m, depth, *reach)
        S.render.filepath = f'{out}.{name}.png'
        bpy.ops.render.render(write_still=True)

if __name__ == '__main__':
    out, w, h, part = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    alone = part == 'front'
    if alone: os.environ['LS'] = '1'
    sys.argv = ['scene.py', '/tmp/throwaway.png', part, '64'] if alone else ['scene.py', out, part]
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import scene
    if alone: scene.layers('/tmp/throwaway.png', part, 64, 64)
    else: scene.build(part)(2.6)
    r = bpy.context.scene.render
    r.resolution_x, r.resolution_y, r.image_settings.color_mode = w, h, 'RGBA' if alone else 'RGB'
    maps(out, (4.7, 5.0) if alone else (5.2, 7.1), 24)
