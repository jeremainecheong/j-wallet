"""Cuts what demos.py made for the page: trims each part, lets a shadow run out before the edge of its picture, and prints
where the part sits in the frame, in per cent (left, top, width, height), for components/demo/Thing.tsx.

    cut.py IN.png OUT.webp WIDTH [like.png]      WIDTH is that of the whole frame on the page, times two
                                                 like.png: keep only where IN differs from it (the reader's screen)
"""
import sys
import numpy as np
from PIL import Image, ImageFilter
src, out, width = sys.argv[1], sys.argv[2], int(sys.argv[3])
im = Image.open(src).convert('RGBA'); a = np.asarray(im).astype(float)
n = a.shape[0]; y, x = np.mgrid[0:n, 0:n] / (n - 1)
# a shadow is black and see-through; it fades over the outer part of the frame
shade = (a[..., :3].max(-1) < 40) & (a[..., 3] < 250)
edge = np.clip(np.minimum.reduce([x, 1 - x, y, 1 - y]) / .16, 0, 1); edge = edge * edge * (3 - 2 * edge)
a[..., 3] = np.where(shade, np.clip(a[..., 3] - 5, 0, None) * edge, a[..., 3])
if len(sys.argv) > 4:
    other = np.asarray(Image.open(sys.argv[4]).convert('RGBA')).astype(float); far = np.abs(a[..., :3] - other[..., :3]).max(-1) > 26
    far = np.asarray(Image.fromarray((far * 255).astype('uint8')).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.2))).astype(float) / 255
    a[..., 3] *= far
ys, xs = np.where(a[..., 3] > 4); box = [max(0, xs.min() - 2), max(0, ys.min() - 2), min(n, xs.max() + 3), min(n, ys.max() + 3)]
k = width / n; part = Image.fromarray(a.astype('uint8')).crop(box); part = part.resize((round(part.width * k), round(part.height * k)), Image.LANCZOS)
part.save(out, quality=82, method=6, alpha_quality=88)
print(out.split('/')[-1], part.size, [round(100 * v / n, 2) for v in (box[0], box[1], box[2] - box[0], box[3] - box[1])])
