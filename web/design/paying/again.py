"""Lays a part that was drawn again (scene.py with BORDER=card or BORDER=phone) over the older pictures: a new logo or a new face
does not need the whole film again. usage: again.py OLD NEW PART...   each a folder of pictures; PART holds places.txt as well"""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

old, new, *parts = map(Path, sys.argv[1:])
places = [(part, {name: [float(x) for x in at] for name, *at in map(str.split, (part / "places.txt").read_text().splitlines())}) for part in parts]


def lay(path):
    picture = Image.open(path).convert("RGB")
    w, h = picture.size
    for part, at in places:
        if path.name not in at or not (part / path.name).exists():
            continue
        x0, y0, x1, y1 = at[path.name]
        piece = Image.open(part / path.name).convert("RGB")
        left, top = int(x0 * w), h - int((1 - y0) * h)
        # The edge runs out over a few pixels, but not where the picture ends.
        soft = max(3, w // 300)
        mask = Image.new("L", piece.size, 0)
        box = [0 if left <= 0 else soft, 0 if top <= 0 else soft, piece.width if left + piece.width >= w else piece.width - soft, piece.height if top + piece.height >= h else piece.height - soft]
        ImageDraw.Draw(mask).rectangle([box[0], box[1], box[2] - 1, box[3] - 1], fill=255)
        picture.paste(piece, (left, top), mask.filter(ImageFilter.GaussianBlur(soft * 0.45)) if soft else mask)
    picture.save(new / path.name)


new.mkdir(parents=True, exist_ok=True)
with ThreadPoolExecutor(4) as pool:
    list(pool.map(lay, sorted(old.glob("*.png"))))
