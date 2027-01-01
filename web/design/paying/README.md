# The wallet pictures

`scene.py` is the one 3D scene behind the homepage's opening film and still, and the leather of the wallet in the app. It runs
in plain Python with Blender as a module (`pip install bpy scipy`), on a processor, no graphics card needed.

    scene.py wide.png 2560 1600 28 wide 2.6          # the opening still: public/art/home/hero-wide.webp
    scene.py tall.png 1170 2532 24 tall 2.6          # the same for phones: hero-tall.webp
    scene.py wide/%03d.png 1440 900 10 wide 0:66     # the film's 66 frames, 25 a second; tall ones are 720 by 1558
    LK=135 LF=55 LW=.9 LS=32 scene.py front.png front 1320    # the leather, front and back, with a clear background
    LK=125 LF=48 LW=.8 LS=24 scene.py back.png back 1320
    LK=34 LF=22 LW=.75 scene.py hide.png hide        # a plain piece of it, which lies behind words: public/art/wallet/hide.webp
    low.py                                           # the front for a less tall wallet, out of the one above

Light and leather have names in the environment, all with the values used here: `G` the table, `SUN` and `KL` the window and the
lamp beside it, `WL` what the room gives back, `L1A` and `L1B` the leather.

`silk.py` draws the curves on the jwallet card, and `tex.mjs` what is printed on the cards and shown on the screens (it needs
Playwright). Both write into `tex/`. The drawn textures and every frame are kept with the project's files, not here. Set
`PAYING_DIR` to the folder that holds `tex/`, the font, `qr.svg` and an empty `blank.html`, and run `silk.py` inside it.

The photographs in `public/art/photos`, the objects in `public/art/objects` and the demo shop's items in `ruby/demo/photos` are
generated pictures, not photographs of real people or shops. What is on the phone, the till and the sign in them is ours, laid in
afterwards, and every item stands on the same ground, `--shelf`.

## Objects

`objects.py` models the rubber stamp, the paper bag and the door sign (`public/art/objects`), `demos.py` the four objects of the
demo with their moving parts (`public/art/demo`), and `foot.py` the leather at the end of every public page. All three are made
from the same few tools in `kit.py` and lit the same way.

    papers.mjs                                       # first: the reader's screen, the receipts and the name for the leather, into tex/
    demos.py pay reader out.png 760 40               # part by part: pay reader|paid|card, rush spike|slip, cheat book|lock, move shop
    cut.py                                           # trims a part, lets its shadow run out, and prints where it stands, in per cent
    surface.py                                       # which way every point of the leather faces, for the light that follows the pointer
    pack.py                                          # packs that and the depth into the small pictures the browser reads

`clear.py` takes one thing off a plain table top in a photograph.

## When the logo or the headline face changes

These carry one or both: the card and the phone in `scene.py`, `foot`, `sign-open`, `sign-closed`, `pay-card`, `pay-reader`,
`pay-paid`, `rush-spike`, `rush-slip`, and `public/art/help/phone.webp`, which is a photograph of the real app. The symbol alone is on
the wallet and on `paper-bag`.

`tex.mjs` and `papers.mjs` take both from the site. `objects.py` writes with `display.ttf` beside `tex/`: the site's face held at weight 740
(`fontTools.varLib.instancer`). The opening film does not have to be rendered again as a whole, only what changed in it:

    BORDER=card  scene.py part/card/%03d.png 1440 900 10 wide 0:66     # only the top of the card, frame by frame, and where it was
    BORDER=phone scene.py part/phone/%03d.png 1440 900 10 wide 0:66    # only the phone
    BORDER=till  scene.py part/till/%03d.png 1440 900 10 wide 0:56     # only the till, until it says Paid
    again.py old new part/till part/card part/phone                    # laid over the old frames with a soft edge, back to front

A different picture needs a different name in `public/art`: browsers and our own image cache keep the old one for the old name.
