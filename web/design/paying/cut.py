"""Cuts what demos.py made for the page: trims each part, lets a shadow run out to nothing before its picture ends, and prints
where the part sits in the frame, in per cent (left, top, width, height), for components/demo/Thing.tsx.

    cut.py IN.png OUT.webp WIDTH [--lifted] [--like OTHER.png]

    WIDTH     of the whole frame on the page, times two
    --lifted  it hovers over the rest: gives it a soft shadow of its own. Then a second row of numbers says where the picture sits
              around the part. (Not a CSS shadow: Safari cuts that off at the edge of a picture that moves.)
    --like    keeps only where IN differs from OTHER (the reader's screen)
"""
import argparse
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, maximum_filter

args = argparse.ArgumentParser(); args.add_argument('src'); args.add_argument('out'); args.add_argument('width', type=int)
args.add_argument('--lifted', action='store_true'); args.add_argument('--like'); args = args.parse_args()
load = lambda path: np.asarray(Image.open(path).convert('RGBA')).astype(float)
smooth = lambda t: np.clip(t, 0, 1) ** 2 * (3 - 2 * np.clip(t, 0, 1))
a = load(args.src); n = a.shape[0]; y, x = np.mgrid[0:n, 0:n] / (n - 1)
keep = gaussian_filter(maximum_filter(np.abs(a - load(args.like))[..., :3].max(-1) > 26, 5).astype(float), 1.2) if args.like else 1

# A shadow is black and see-through. The renderer's grain goes, it fades over the outer part of the frame, and its faintest part
# goes too: a shade nobody sees as a shadow is still seen where it ends.
shade = (a[..., :3].max(-1) < 40) & (a[..., 3] < 250)
even = gaussian_filter(a[..., 3] * shade, 3) / np.maximum(gaussian_filter(shade.astype(float), 3), 1e-3)
even *= smooth(np.minimum.reduce([x, 1 - x, y, 1 - y]) / .16)
a[..., 3] = np.where(shade, even * smooth((even - 4) / 30), a[..., 3]) * keep; a[shade, :3] = 0

room = n // 4; a = np.pad(a, ((room, room), (room, room), (0, 0)))
def box(alpha, least):
    ys, xs = np.where(alpha > least); return xs.min() - 2, ys.min() - 2, xs.max() + 3, ys.max() + 3
within = lambda b, left, top, width, height: [round(float(100 * v), 2) for v in ((b[0] - left) / width, (b[1] - top) / height, (b[2] - b[0]) / width, (b[3] - b[1]) / height)]
part = whole = box(a[..., 3], 4 if args.lifted or args.like else .5)
if args.lifted:
    below = gaussian_filter(np.roll(a[..., 3], round(n * .055), 0), n * .039) * .22
    top = a[..., 3:] / 255; alpha = top + (1 - top) * below[..., None] / 255
    a[..., :3] = (a[..., :3] * top + np.array([22, 26, 23]) * (alpha - top)) / np.maximum(alpha, 1e-4); a[..., 3] = alpha[..., 0] * 255
    whole = box(a[..., 3], .5)
k = args.width / n; im = Image.fromarray(a.round().astype('uint8')).crop(whole); im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
im.save(args.out, quality=82, method=6, alpha_quality=100)
print(args.out.split('/')[-1], im.size, within(part, room, room, n, n), *([within(whole, part[0], part[1], part[2] - part[0], part[3] - part[1])] if args.lifted else []))
