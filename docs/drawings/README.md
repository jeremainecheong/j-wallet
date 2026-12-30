# Drawings

The drawings in these docs are Python, so a change to one can be reviewed like any other. Each is made for light and dark
pages, with the logos of what jwallet is built on and the app's own icons and typeface. Lettering becomes outlines, because GitHub blocks fonts in images.

```sh
pip install -r docs/drawings/requirements.txt
python3 docs/drawings/build.py            # all of them, into docs/images
python3 docs/drawings/build.py system     # one
```

- `kit.py` holds the inks and pens: boxes, arrows, lettering, icons and engravings.
- `tech.py` adds what architecture diagrams need: a `node` with a logo, a `group` for a network or a machine, and a `wire` whose colour says what
  travels along it. While building, it names words that overlap and lines that run through something.
- `logos/` has the logos, with [where they come from](logos/README.md).
- Every other file is one drawing. `ALT` describes it for people who cannot see it; keep it true.
- `speed.py` reads its numbers from [the scorecard](../scorecard.md), and `books.py` refuses rows that do not add up to
  zero. Run `build.py` after changing either.
- `photos.mjs` photographs the running demo and makes the README's pictures. How to run it is in the file.
- `paying.webp` is seven seconds of the product film.

To show one on a page, use both versions and say in words what it shows:

```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/system-dark.svg">
  <img src="docs/images/system-light.svg" width="100%" alt="What the drawing says">
</picture>
```
