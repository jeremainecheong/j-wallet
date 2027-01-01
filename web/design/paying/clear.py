"""Take one thing off a plain table top in a photograph: python clear.py IN OUT x0,y0,x1,y1 [x0,y0,x1,y1 …]

Together the boxes have to hold the thing and its shadow, and nothing else. What is under it is worked out from the table round the box (a
membrane stretched between its edges), with the table's own grain from beside the first box on top, so nothing is invented."""
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

IN, OUT, *BOXES = sys.argv[1:]
boxes = [tuple(map(int, box.split(","))) for box in BOXES]
picture = np.asarray(Image.open(IN).convert("RGB")).astype(float)
high, wide, _ = picture.shape

# The membrane, on a small copy: only the slow light matters here.
STEP = 8
smooth = ndimage.gaussian_filter(picture, (6, 6, 0))
small = smooth[::STEP, ::STEP].copy()
hole = np.zeros(small.shape[:2], bool)
for x0, y0, x1, y1 in boxes:
    hole[y0 // STEP : y1 // STEP + 1, x0 // STEP : x1 // STEP + 1] = True
small[hole] = small[~hole].mean(0)
for _ in range(6000):
    near = np.pad(small, ((1, 1), (1, 1), (0, 0)), "edge")
    small[hole] = ((near[:-2, 1:-1] + near[2:, 1:-1] + near[1:-1, :-2] + near[1:-1, 2:]) / 4)[hole]
light = np.stack([ndimage.zoom(small[..., c], STEP, order=1)[:high, :wide] for c in range(3)], -1)
light = np.pad(light, ((0, high - light.shape[0]), (0, wide - light.shape[1]), (0, 0)), "edge")

# The grain, from the same rows left of the box, mirrored when the box is wider than what is beside it.
grain = (picture - smooth)[:, : boxes[0][0] - 8]
take = np.abs((np.arange(wide) + grain.shape[1] // 2) % (2 * grain.shape[1] - 2) - grain.shape[1] + 1)
bare = light + grain[:, take]

mask = np.zeros((high, wide))
for x0, y0, x1, y1 in boxes:
    mask[y0:y1, x0:x1] = 1
mask = ndimage.gaussian_filter(mask, 7)[..., None]
Image.fromarray((picture * (1 - mask) + bare * mask).clip(0, 255).astype("uint8")).save(OUT, quality=80, method=6)
