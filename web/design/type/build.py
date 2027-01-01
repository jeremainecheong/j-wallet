"""The headline typeface: app/fonts/jwallet-display.woff2.

    curl -L -o MonaSans.ttf 'https://raw.githubusercontent.com/google/fonts/main/ofl/monasans/MonaSans%5Bwdth,wght%5D.ttf'
    python3 build.py MonaSans.ttf ../../app/fonts/jwallet-display.woff2        (pip install fonttools brotli)

It is Mona Sans (GitHub and Degarism, SIL Open Font License 1.1, app/fonts/OFL.txt) cut down to what the site uses: Latin, the
wide half of its width axis, and the heavy half of its weight axis. The licence keeps the name "Mona" for the original, so this
cut has its own. Its em is enlarged, because wide letters at a given size take more room than the text face's: with EM below a
headline is as wide as the same words in Hanken Grotesk, so either face fits wherever the other does.
"""
import sys
from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

NAME, EM = "Jwallet Display", 1170
LATIN = "U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+0304,U+0308,U+0329,U+2000-206F,U+20AC,U+2122,U+2191,U+2193,U+2212,U+2215,U+FEFF,U+FFFD"
WEIGHT, WIDTH = (600, 800), (100, 125)

source, out = sys.argv[1:3]
font = TTFont(source)
options = subset.Options()
options.layout_features = ["ccmp", "locl", "mark", "mkmk", "kern", "liga", "case", "tnum", "pnum"]
options.name_IDs, options.notdef_outline = [0, 1, 2, 3, 4, 6, 13, 14], True
cut = subset.Subsetter(options)
cut.populate(unicodes=subset.parse_unicodes(LATIN))
cut.subset(font)
font = instancer.instantiateVariableFont(font, {"wght": WEIGHT, "wdth": WIDTH})
# Only the em grows: every outline and every line metric then draws that much smaller at the same font size.
font["head"].unitsPerEm = EM
for record in list(font["name"].names):
    if record.nameID in (1, 4, 16):
        record.string = NAME
    elif record.nameID in (3, 6):
        record.string = NAME.replace(" ", "")
font.flavor = "woff2"
font.save(out)
