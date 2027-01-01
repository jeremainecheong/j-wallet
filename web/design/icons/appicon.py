"""The logo, "Flap": a wallet reduced to one shape and one curve, on a 64 grid. The flap edge and the body edge are arcs around
one centre, so the gap between them is even. Tiny (16 and 20 px) is drawn separately.

export() writes the favicon, app icons, email logo, sharing image and the paths for components/shell/Logo.tsx."""
import io
import pathlib

import cairosvg
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from PIL import Image

from pen import *

INK, PAPER = "#455d49", "#ffffff"  # INK is the brand sage, web/app/globals.css --primary
FONT = pathlib.Path(__file__).parent / "fonts/HankenGrotesk-jwallet.ttf"  # only the letters of the name; licence beside it


def plate(x, y, w, h, r):  # corners ease into the sides instead of starting at a point
    a, c, X, Y = r * 1.45, r * 1.45 * 0.36, x + w, y + h
    return parse(
        f"M{x + a} {y}H{X - a}C{X - c} {y} {X} {y + c} {X} {y + a}V{Y - a}C{X} {Y - c} {X - c} {Y} {X - a} {Y}"
        f"H{x + a}C{x + c} {Y} {x} {Y - c} {x} {Y - a}V{y + a}C{x} {y + c} {x + c} {y} {x + a} {y}Z"
    )


def flap(tiny=False):
    if tiny:  # sides on whole pixels at 16 px, a flatter curve and a gap wide enough to keep one full dark row
        body, x, y, r, gap = plate(12, 12, 40, 40, 6.5), 36, -46, 74, 5.6
    else:
        body, x, y, r, gap = plate(14, 15.5, 36, 33, 6.2), 36, -12, 41, 4.0
    return union(inter(body, parse(ell(x, y, r))), minus(body, parse(ell(x, y, r + gap))))


def wordmark():
    """Hanken Grotesk bold, the app's font, with a round dot on the j and the l's sliced to match the t. 1000 to the em, y down."""
    font = instantiateVariableFont(TTFont(FONT), {"wght": 700})
    glyphs, cmap, x, mark = font.getGlyphSet(), font.getBestCmap(), 0, Path()
    k, above = 1000 / font["head"].unitsPerEm, parse("M-500 565H900V1200H-500Z")
    kern = {"jw": -10, "wa": -16, "al": -8, "ll": -8, "le": -8, "et": -10}
    for i, ch in enumerate("jwallet"):
        g = Path()
        glyphs[cmap[ord(ch)]].draw(g.getPen(glyphSet=glyphs))
        g = union(xf(g, (k, 0, 0, k, 0, 0)))
        if ch == "j":
            a, b, c, d = inter(g, above).bounds
            g = union(minus(g, above), parse(ell((a + c) / 2, (b + d) / 2, (c - a) * 0.54)))
        if ch == "l":
            a, _, c, d = inter(g, above).bounds
            g = minus(g, parse(f"M{a - 100} {d - (c - a) * 0.5 - 50}L{c + 100} {d + 50}V{d + 200}H{a - 100}Z"))
        mark = union(mark, xf(g, (1, 0, 0, 1, x, 0)))
        x += glyphs[cmap[ord(ch)]].width * k + kern.get("jwallet"[i : i + 2], 0)
    mark = xf(mark, (1, 0, 0, -1, 0, 0))
    return xf(mark, (1, 0, 0, 1, -mark.bounds[0], -mark.bounds[1]))


def tile(shape, radius=14.5, scale=1.0, style=""):
    corner = f' rx="{radius}"' if radius else ""
    move = f' transform="translate({32 - 32 * scale:.2f} {32 - 32 * scale:.2f}) scale({scale})"' if scale != 1 else ""
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">{style}<rect width="64" height="64"{corner} fill="{INK}"/>'
        f'<g fill="{PAPER}"{move}>{shape}</g></svg>'
    )


def png(svg, w, h=None):
    return Image.open(io.BytesIO(cairosvg.svg2png(svg.encode(), output_width=w, output_height=h or w)))


def export(web):
    mark, tiny, word = flap(), flap(tiny=True), wordmark()
    full, small = f'<path d="{out(mark, 3)}"/>', f'<path d="{out(tiny, 3)}"/>'
    style = "<style>.t{display:none}@media(max-width:23px){.t{display:inline}.f{display:none}}</style>"
    (web / "app/icon.svg").write_text(tile(f'<g class="f">{full}</g><g class="t">{small}</g>', style=style) + "\n")
    ico = [png(tile(small), 16), png(tile(full), 32), png(tile(full), 48)]
    ico[2].save(web / "app/favicon.ico", sizes=[(16, 16), (32, 32), (48, 48)], append_images=ico[:2])
    brand = web / "public/brand"
    png(tile(full, 0), 180).convert("RGB").save(web / "app/apple-icon.png", optimize=True)
    png(tile(full), 192).save(brand / "icon-192.png", optimize=True)
    png(tile(full), 512).save(brand / "icon-512.png", optimize=True)
    png(tile(full, 0, 0.92), 512).convert("RGB").save(brand / "icon-maskable-512.png", optimize=True)
    # Android paints this one a single colour, beside the clock: the symbol alone, edge to edge.
    badge = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="12 12 40 40"><path d="{out(mark, 3)}" fill="#fff"/></svg>'
    png(badge, 96).save(brand / "badge-96.png", optimize=True)
    _, _, w, h = word.bounds

    def lockup(symbol, y, x=0.0, fill=PAPER):  # symbol width in px; returns the drawing and its width
        k, z = symbol * 0.75 / h, symbol / 36
        body = (
            f'<g fill="{fill}"><g transform="translate({x - 14 * z:.2f} {y - 32 * z:.2f}) scale({z:.4f})">{full}</g>'
            f'<g transform="translate({x + symbol * 1.18:.2f} {y - symbol * 0.34:.2f}) scale({k:.5f})"><path d="{out(word, 1)}"/></g></g>'
        )
        return body, symbol * 1.18 + w * k

    wide = lockup(200, 0)[1]
    share = f'<rect width="1200" height="630" fill="{INK}"/>{lockup(200, 315, (1200 - wide) / 2)[0]}'
    png(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1200 630">{share}</svg>', 1200, 630).convert("RGB").save(
        web / "app/opengraph-image.png", optimize=True
    )
    body, wide = lockup(28, 16, fill="#17211a")  # on the leather at the top of an email, 32 px tall, exported at three times the size
    wide = math.ceil(wide) + 1
    png(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {wide} 32">{body}</svg>', wide * 3, 96).save(brand / "email-logo.png", optimize=True)
    print(f"email-logo.png is {wide} x 32 at 1x")
    (web / "components/shell/logo-paths.ts").write_text(
        "// Generated by web/design/icons/build.py from appicon.py. Do not edit by hand.\n"
        f'export const FLAP = "{out(mark, 2)}";\n'
        f'export const WORDMARK = {{ width: {w:.0f}, height: {h:.0f}, d: "{out(word, 0)}" }};\n'
    )
