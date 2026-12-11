#!/usr/bin/env python3
"""Regenerate the shared Touitsu icon assets from IconDesign.jpg.

Requires Pillow (``py -m pip install Pillow``). Android adaptive/legacy
launcher icons are generated separately by flutter_launcher_icons from the
1024px master written here:

    cd flutter-app && dart run flutter_launcher_icons
"""

from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "IconDesign.jpg"


def main() -> None:
    source = Image.open(SOURCE).convert("RGBA")
    bounds = source.getchannel("A").getbbox()
    if bounds is None:
        raise SystemExit(f"no transparent icon bounds in {SOURCE}")
    icon = source.crop(bounds)
    side = max(icon.size)
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.alpha_composite(icon, ((side - icon.width) // 2, (side - icon.height) // 2))
    master = canvas.resize((1024, 1024), Image.Resampling.LANCZOS)

    masters = ROOT / "flutter-app" / "assets" / "icon"
    web = ROOT / "web"
    web_icons = web / "icons"
    edge = ROOT / "edge-plugin" / "icons"
    for directory in (masters, web_icons, edge):
        directory.mkdir(parents=True, exist_ok=True)

    master.save(masters / "icon.png", optimize=True)
    master.save(masters / "icon_foreground.png", optimize=True)

    for size, name in ((32, "icon-32.png"), (180, "icon-180.png"), (192, "icon-192.png"), (512, "icon-512.png")):
        master.resize((size, size), Image.Resampling.LANCZOS).save(
            web_icons / name, optimize=True
        )
    master.resize((256, 256), Image.Resampling.LANCZOS).save(
        web / "favicon.ico",
        format="ICO",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )
    for size in (16, 32, 48, 128):
        master.resize((size, size), Image.Resampling.LANCZOS).save(
            edge / f"icon{size}.png", optimize=True
        )


if __name__ == "__main__":
    main()
