"""The front of the leather without most of its middle, for a wallet that is less tall (.leather-low in globals.css).

    python3 design/paying/low.py    # reads and writes public/art/wallet
"""
from pathlib import Path

import numpy as np
from PIL import Image

ART = Path(__file__).parents[2] / "public/art/wallet"
TOP, BOTTOM, FADE = 380, 300, 120

front = np.asarray(Image.open(ART / "leather-front.webp").convert("RGBA")).astype(float)
top, bottom = front[:TOP], front[-BOTTOM:]
mix = np.linspace(0, 1, FADE)[:, None, None]
low = np.concatenate([top[:-FADE], top[-FADE:] * (1 - mix) + bottom[:FADE] * mix, bottom[FADE:]])
Image.fromarray(low.round().astype("uint8"), "RGBA").save(ART / "leather-low.webp", quality=80, method=6)
