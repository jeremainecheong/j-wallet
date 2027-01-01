"""Packs what surface.py made into the two small pictures the page loads.

    pack.py IN OUT WIDTH [x0,y0,x1,y1]      reads IN.surface.png and IN.depth.png, writes OUT-surface.webp and OUT-depth.webp

-surface is grey and twice as tall as the picture: its upper half says how far each point leans to the right, its lower half
how far it leans up (grey is neither). -depth is a small one: red is how near a point is, blue how much it shines."""
import os, sys
from PIL import Image
src, out, width = sys.argv[1], sys.argv[2], int(sys.argv[3])
face, near = Image.open(src + '.surface.png'), Image.open(src + '.depth.png').convert('RGB')
if len(sys.argv) > 4:
    box = tuple(map(int, sys.argv[4].split(',')))
    face, near = face.crop(box), near.crop(box)
if face.mode == 'RGBA':
    ground = Image.new('RGBA', face.size, (128, 128, 0, 255)); ground.alpha_composite(face); face = ground
face = face.convert('RGB')
size = (width, round(face.height * width / face.width))
face = face.resize(size, Image.LANCZOS)
x, y, shine = face.split()
both = Image.new('L', (size[0], size[1] * 2)); both.paste(x, (0, 0)); both.paste(y, (0, size[1]))
both.save(out + '-surface.webp', quality=int(os.environ.get('Q', 58)), method=6)
small = (size[0] // 3, size[1] // 3)
Image.merge('RGB', (near.resize(small, Image.BOX).split()[0],) * 2 + (shine.resize(small, Image.BOX),)).save(out + '-depth.webp', quality=80, method=6)
