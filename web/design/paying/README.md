# The wallet pictures

`scene.py` is the one 3D scene behind the homepage's opening film and still, the till picture further down, and the leather
of the wallet in the app. It runs in plain Python with Blender as a module (`pip install bpy scipy`), on a processor, no
graphics card needed.

    scene.py OUT.png 2560 1600 64 wide 2.6        # the opening still; 0:66 instead of 2.6 draws the film's frames
    scene.py OUT.png 1170 2532 64 tall 2.6        # the same for phones
    scene.py OUT.png 2560 1440 20 counter 2.6     # the till; its screen is a screenshot of /till
    scene.py OUT.png 0 0 0 front                  # the leather, front and back, with a clear background
    scene.py OUT.png hide                         # a plain piece of it, which lies behind words (public/art/wallet/hide.webp)
    low.py                                        # the front for a less tall wallet, out of the one above

`tex.mjs` draws what is printed on the cards and shown on the screens (it needs Playwright), `silk.py` the patterns on the
cards. The drawn textures and every frame are kept with the project's files, not here. Set `PAYING_DIR` to the folder that
holds `tex/` and the font.
