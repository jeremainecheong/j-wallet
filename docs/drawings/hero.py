"""The README's first picture, docs/images/hero.webp: the homepage's paying scene with our name and promise on it.

pip install -r requirements.txt imageio-ffmpeg pillow cairosvg
python3 hero.py           # from the still
python3 hero.py --film    # from the film, which then plays once
"""

import io
import sys

import cairosvg
import imageio_ffmpeg
from kit import ROOT, WEB, Drawing
from PIL import Image

W, TOP, H = 1440, 60, 780  # the part of the scene that is shown, with the scene 1440 wide


def words():
    d = Drawing(W, H, "light", "", panel=False)
    d.lockup(84, 112, 42, "brand")
    for i, line in enumerate(("Big chain", "loyalty, for", "every shop.")):
        d.text(80, 300 + i * 88, line, 88, 650, track=-0.04)
    d.lines(84, 546, ("Customers pay, earn and", "order ahead, all in one."), 27, 1.42, ink="soft")
    return Image.open(io.BytesIO(cairosvg.svg2png(d.svg().encode()))).convert("RGBA")


def frames():
    if "--film" not in sys.argv:
        scene = Image.open(WEB / "public/art/home/hero-wide.webp").convert("RGBA")
        yield scene.resize((W, scene.height * W // scene.width), Image.LANCZOS).crop((0, TOP, W, TOP + H))
        return
    film = imageio_ffmpeg.read_frames(str(WEB / "public/art/home/hero-wide.mp4"))
    width, height = next(film)["size"]
    for raw in film:
        yield Image.frombytes("RGB", (width, height), raw).crop((0, TOP, W, TOP + H)).convert("RGBA")


if __name__ == "__main__":
    over = words()
    corners = Image.open(io.BytesIO(cairosvg.svg2png(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}"><rect width="{W}" height="{H}" rx="26"/></svg>'.encode()))).getchannel("A")
    made = []
    for at, frame in enumerate(frames()):
        if at % 2 == 0:
            frame.alpha_composite(over)
            frame.putalpha(corners)
            made.append(frame)
    file = ROOT / "docs/images/hero.webp"
    made[0].save(file, save_all=True, append_images=made[1:], duration=80, loop=1, quality=84 if len(made) == 1 else 72, method=6)
    print(file, f"{file.stat().st_size // 1024} KB, {len(made)} frame(s)")
