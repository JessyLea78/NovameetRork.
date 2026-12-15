"""Builds NovaMeet's brand layers from the official logo (brand/novameet-logo-official.jpg).

The logo is a glow-on-black artwork, so each layer is cropped and its black background is
converted to real transparency (alpha = brightness, colour un-premultiplied). This keeps the
glows intact when the layers are animated separately over the app's space background.

Run from ios-novameet/:  python3 brand/make_brand_assets.py
"""
from pathlib import Path
import json
import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "brand" / "novameet-logo-official.jpg"
XC = ROOT / "NovaMeet" / "Assets.xcassets"

img = np.asarray(Image.open(SRC).convert("RGB")).astype(np.float32) / 255.0

# (left, top, right, bottom) in the 1254 px source
LAYERS = {
    "brand_crown":    (470,  60, 790, 312),
    "brand_emblem":   (190, 300, 1060, 730),   # planet + N + orbital rings (no crown)
    "brand_wordmark": (115, 742, 1155, 892),   # "NovaMeet"
    "brand_tagline":  (185, 893, 1070, 940),   # "MEET BEYOND BORDERS"
    "brand_mark":     (190,  60, 1060, 730),   # crown + planet + N (header / icon art)
}
FEATHER = 36  # px fade at crop edges so no rectangle is ever visible


def feather_mask(h, w, f):
    y = np.minimum(np.arange(h), np.arange(h)[::-1]) / f
    x = np.minimum(np.arange(w), np.arange(w)[::-1]) / f
    return np.clip(np.minimum.outer(y, x), 0, 1)


# The artwork's big outer circle (centre ~627,627, radius ~605) is removed from the emblem layers.
CX, CY, R_IN, R_OUT = 627, 627, 548, 570
CIRCLE_CUT = {"brand_crown", "brand_emblem", "brand_mark"}


def circle_mask(l, t, r, b):
    ys, xs = np.mgrid[t:b, l:r]
    d = np.hypot(xs - CX, ys - CY)
    return np.clip((R_OUT - d) / (R_OUT - R_IN), 0, 1)


def to_transparent(rgb, feather=FEATHER, extra=None):
    h, w, _ = rgb.shape
    lum = rgb.max(axis=2)
    alpha = np.clip((lum - 0.075) / 0.6, 0, 1) ** 0.85   # drop the dark-blue haze + JPEG noise, keep glows
    alpha *= feather_mask(h, w, feather)
    if extra is not None:
        alpha *= extra
    colour = np.where(alpha[..., None] > 1e-4, np.clip(rgb / np.maximum(lum[..., None], 1e-4), 0, 1), 0)
    out = np.dstack([colour, alpha])
    return Image.fromarray((out * 255).round().astype(np.uint8), "RGBA")


def write_imageset(name, image):
    folder = XC / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    image.save(folder / f"{name}.png", optimize=True)
    (folder / "Contents.json").write_text(json.dumps({
        "images": [{"filename": f"{name}.png", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
        "properties": {"preserves-vector-representation": False},
    }, indent=2))


for name, (l, t, r, b) in LAYERS.items():
    layer = to_transparent(img[t:b, l:r], extra=circle_mask(l, t, r, b) if name in CIRCLE_CUT else None)
    write_imageset(name, layer)
    if name == "brand_mark":
        mark_layer = layer
    print("layer", name, r - l, "x", b - t)

# App icon: crown + planet + N (no text, no outer circle) on a deep-space square, opaque 1024 px.
side = 1024
rng = np.random.default_rng(7)
yy, xx = np.mgrid[0:side, 0:side] / side
d = np.hypot(xx - 0.5, yy - 0.52)
bg = np.zeros((side, side, 3), np.float32)
bg[...] = np.array([7, 10, 20]) / 255.0                      # #070A14
halo = np.clip(1 - d / 0.62, 0, 1) ** 2.2
bg += halo[..., None] * np.array([0.10, 0.16, 0.42])        # electric blue core
bg += (np.clip(1 - np.hypot(xx - 0.78, yy - 0.3) / 0.5, 0, 1) ** 2)[..., None] * np.array([0.22, 0.04, 0.32]) * 0.6
for _ in range(70):                                         # faint stars
    x, y = rng.integers(0, side, 2)
    r = rng.uniform(0.6, 1.8)
    a = rng.uniform(0.25, 0.8)
    m = np.exp(-((np.arange(side)[None, :] - x) ** 2 + (np.arange(side)[:, None] - y) ** 2) / (2 * r * r))
    bg += m[..., None] * a
icon = Image.fromarray((np.clip(bg, 0, 1) * 255).astype(np.uint8), "RGB").convert("RGBA")
w, h = mark_layer.size
scale = side * 0.90 / w
art = mark_layer.resize((round(w * scale), round(h * scale)), Image.LANCZOS)
icon.alpha_composite(art, ((side - art.width) // 2, (side - art.height) // 2 + 6))
icon = icon.convert("RGB").filter(ImageFilter.UnsharpMask(radius=1.0, percent=50))
icon.save(XC / "AppIcon.appiconset" / "icon.png", optimize=True)
icon.save(ROOT / "brand" / "novameet-app-icon-1024.png", optimize=True)
print("icon written")
