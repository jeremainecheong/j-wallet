"""Draws the wool the wallet's pocket is made of: short fibres over soft clumps, in grey, repeating on every side.

    python3 design/felt/felt.py    # writes public/art/felt.webp
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

SIZE = 360
OUT = Path(__file__).parents[2] / "public/art/felt.webp"
rng = np.random.default_rng(8)


def wrapped_blur(field, radius):
    freq = np.fft.fftfreq(SIZE)
    falloff = np.exp(-2 * (np.pi * radius) ** 2 * (freq[:, None] ** 2 + freq[None, :] ** 2))
    out = np.fft.ifft2(np.fft.fft2(field) * falloff).real
    return (out - out.mean()) / out.std()


def fibres(count, light):
    big = Image.new("L", (SIZE * 2, SIZE * 2), 0)
    draw = ImageDraw.Draw(big)
    for _ in range(count):
        x, y = rng.uniform(0, SIZE * 2, 2)
        turn, bend = rng.uniform(0, np.pi * 2), rng.uniform(-0.16, 0.16)
        points = [(x, y)]
        for _ in range(int(rng.integers(6, 16))):
            turn += bend
            x, y = x + np.cos(turn) * 4, y + np.sin(turn) * 4
            points.append((x, y))
        shade = int(rng.uniform(60, light))
        for dx in (-SIZE * 2, 0, SIZE * 2):
            for dy in (-SIZE * 2, 0, SIZE * 2):
                draw.line([(px + dx, py + dy) for px, py in points], fill=shade, width=1)
    return np.asarray(big.resize((SIZE, SIZE), Image.LANCZOS)).astype(float)


noise = rng.normal(size=(SIZE, SIZE))
field = 128 + 7 * wrapped_blur(noise, 14) + 9 * wrapped_blur(noise, 2.2) + 0.42 * fibres(5200, 255) - 0.42 * fibres(5200, 255)
Image.fromarray(np.clip(field, 0, 255).astype("uint8")).save(OUT, quality=62, method=6)
print(OUT, OUT.stat().st_size)
