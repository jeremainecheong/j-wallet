"""Draws docs/images/*.svg, light and dark: pip install -r requirements.txt && python3 build.py [name ...]"""

import importlib
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "images"
NOT_DRAWINGS = {"build", "hero", "kit", "tech"}

if __name__ == "__main__":
    names = sys.argv[1:] or sorted(p.stem for p in HERE.glob("*.py") if p.stem not in NOT_DRAWINGS)
    OUT.mkdir(exist_ok=True)
    for name in names:
        module = importlib.import_module(name)
        for theme in ("light", "dark"):
            for part, drawing in (module.many(theme) if hasattr(module, "many") else {name: module.draw(theme)}).items():
                file = OUT / f"{part}-{theme}.svg"
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text(drawing.svg())
                if theme == "light" and hasattr(drawing, "check"):
                    for problem in drawing.check():
                        print(f"  {part}: {problem}")
                print(f"{file.relative_to(HERE.parent)}  {file.stat().st_size / 1024:.0f} KB")
