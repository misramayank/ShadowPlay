"""Turns the generated pictures in design/art into the app's image sets.
Usage: python make_assets.py   (needs pillow and numpy)"""
import json, pathlib
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

here = pathlib.Path(__file__).parent
art, out = here / "art", here.parent / "ShadowPlayApp/Assets.xcassets"

def save(im, name, ext="png"):
    d = out / f"{name}.imageset"; d.mkdir(parents=True, exist_ok=True)
    im.convert("RGB").save(d / f"{name}.jpg", quality=90) if ext == "jpg" else im.save(d / f"{name}.png")
    (d / "Contents.json").write_text(json.dumps({"images": [{"idiom": "universal", "filename": f"{name}.{ext}"}],
                                                 "info": {"author": "xcode", "version": 1}}, indent=2))

def trim(im, side):
    """Crop to what is visible, then fit the longer side."""
    im = im.convert("RGBA")
    box = Image.fromarray(((np.array(im)[..., 3] > 24) * 255).astype("uint8")).getbbox()
    im = im.crop(box); im.thumbnail((side, side), Image.LANCZOS)
    return im

def cell(sheet, i, cols=4, rows=2):
    w, h = sheet.width / cols, sheet.height / rows
    x, y = i % cols * w, i // cols * h
    return sheet.crop((round(x), round(y), round(x + w), round(y + h)))

def biggest(im):
    """Drop slivers of the neighbouring pictures: keep the widest run of filled columns."""
    filled = (np.array(im)[..., 3] > 24).any(axis=0); best = (0, 0); start = None
    for x, on in enumerate([*filled, False]):
        if on and start is None: start = x
        if not on and start is not None:
            if x - start > best[1] - best[0]: best = (start, x)
            start = None
    return im.crop((best[0], 0, best[1], im.height))

def square(im):
    s = max(im.size); o = Image.new("RGBA", (s, s)); o.paste(im, ((s - im.width) // 2, (s - im.height) // 2)); return o

def cover(im, w, h):
    k = max(w / im.width, h / im.height)
    im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
    # Keep the bottom, where the road is.
    x, y = (im.width - w) // 2, im.height - h
    return im.crop((x, y, x + w, y + h))

out.mkdir(exist_ok=True)
(out / "Contents.json").write_text('{"info":{"author":"xcode","version":1}}')
save(cover(Image.open(art / "background.png"), 1920, 1080), "Background", "jpg")
for i, name in enumerate(["puzzle", "dumptruck", "digger", "cars"]):
    save(cover(Image.open(art / f"{name}.png"), 1080, 720), f"Puzzle{i}", "jpg")
save(trim(Image.open(art / "truck.png"), 560), "Vehicle_dumpTruck")
save(trim(Image.open(art / "firetruck.png"), 640), "Vehicle_fireTruck")
for file, names in {"cars_a": ["sportsCar", "formula", "raceCar", "police", "monster", "bus"],
                    "cars_b": ["mixer", "ambulance", "garbage", "tow", "convertible", "digger"]}.items():
    for i, name in enumerate(names):
        save(trim(biggest(cell(Image.open(art / f"{file}.png"), i, 3, 2)), 560), f"Vehicle_{name}")
save(square(trim(biggest(cell(Image.open(art / "toys.png"), 6)), 260)), "Star")
sheet = Image.open(art / "vehicles.png")
for i in range(8): save(square(trim(biggest(cell(sheet, i)), 260)), f"Toy{i}")
# What stands beside the road in the race. Left to right, top row first.
for place in ["City", "Farm", "Site"]:
    sheet = Image.open(art / f"race_{place.lower()}.png")
    # Faint haze around the pictures would show on the wall.
    sheet.putalpha(sheet.getchannel("A").point(lambda a: 0 if a < 60 else a))
    for i in range(6): save(trim(biggest(cell(sheet, i, 3, 2)), 560), f"Race{place}{i}")

# The tow truck puzzle: the road vehicle, large, on the game's background.
bg = Image.open(out / "Background.imageset/Background.jpg")
w, h = 1296, 864
x = (bg.width - w) // 2 - 120
tow = bg.crop((x, bg.height - h, x + w, bg.height)).resize((1080, 720), Image.LANCZOS).convert("RGBA")
t = Image.open(out / "Vehicle_tow.imageset/Vehicle_tow.png").convert("RGBA")
t = t.resize((840, 840 * t.height // t.width), Image.LANCZOS)
shade = Image.new("RGBA", tow.size, (0, 0, 0, 0))
ImageDraw.Draw(shade).ellipse((160, 665, 920, 705), fill=(40, 30, 20, 110))
tow = Image.alpha_composite(tow, shade.filter(ImageFilter.GaussianBlur(10)))
tow.alpha_composite(t, (120, 690 - t.height))
save(tow, "Puzzle4", "jpg")

# App icon: the fire truck on the game's sky.
icon = cover(Image.open(art / "background.png"), 1024, 1024).convert("RGBA")
t = trim(Image.open(art / "firetruck.png"), 860)
icon.alpha_composite(t, ((1024 - t.width) // 2, 900 - t.height))
d = out / "AppIcon.appiconset"; d.mkdir(exist_ok=True)
icon.convert("RGB").save(d / "AppIcon.png")
(d / "Contents.json").write_text(json.dumps({"images": [{"idiom": "universal", "platform": "ios", "size": "1024x1024",
    "filename": "AppIcon.png"}], "info": {"author": "xcode", "version": 1}}, indent=2))
