#!/usr/bin/env python3
"""Build the Kotone icon set: pastel gradient ground, dark lyric lines,
middle line in vivid pink (the line being sung), small dark eighth note.
Geometry follows the 64x64 grid of the site mark, scaled up."""
import math, os
from PIL import Image
import numpy as np, ImageDraw

OUT = os.path.dirname(os.path.abspath(__file__))

# Palette
PINK_BG = (248, 201, 215)      # #F8C9D7
LAV_BG = (217, 200, 245)       # #D9C8F5
DARK = (59, 46, 79)            # #3B2E4F plum charcoal
SING = (255, 79, 116)          # #FF4F74 vivid pink (line being sung)

GRID = 64.0  # design grid

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def gradient(size):
    """Diagonal pink -> lavender gradient."""
    small = 256
    img = Image.new("RGB", (small, small))
    px = img.load()
    for y in range(small):
        for x in range(small):
            t = (x + y) / (2 * (small - 1))
            px[x, y] = lerp(PINK_BG, LAV_BG, t)
    return img.resize((size, size), Image.LANCZOS)

def draw_mark(size, pad_frac=0.0):
    """Draw the full-bleed icon at `size` px. pad_frac shrinks the mark
    toward the centre (for maskable safe zones)."""
    ss = 4  # supersample
    S = size * ss
    img = gradient(S).convert("RGB")
    d = ImageDraw.Draw(img)
    u = S / GRID  # one grid unit in px

    # content box (with optional padding for maskable)
    inset = pad_frac * S
    span = S - 2 * inset
    def X(gx): return inset + span * (gx / GRID)
    def Y(gy): return inset + span * (gy / GRID)
    lw = span * (5.0 / GRID)  # line stroke width (5 units)

    lines = [  # (y, x_end, color) ; x_start = 16
        (22, 40, DARK),
        (32, 44, SING),
        (42, 34, DARK),
    ]
    for gy, gx_end, col in lines:
        x0, x1, y = X(16), X(gx_end), Y(gy)
        d.line([x0, y, x1, y], fill=col, width=int(lw))
        r = lw / 2
        for cx in (x0, x1):
            d.ellipse([cx - r, y - r, cx + r, y + r], fill=col)

    # eighth note at the end of the middle line (grid: head ~(49.5, 35.8),
    # stem x=52.9 from y=23.2 to the head, flag curving right)
    note = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    nd = ImageDraw.Draw(note)
    hx, hy = X(50.0), Y(36.0)
    hw, hh = span * (5.4 / GRID), span * (4.0 / GRID)
    head = Image.new("RGBA", (int(hw), int(hh)), (0, 0, 0, 0))
    hd = ImageDraw.Draw(head)
    hd.ellipse([0, 0, head.width - 1, head.height - 1], fill=DARK + (255,))
    head = head.rotate(20, expand=True, resample=Image.BICUBIC)
    note.paste(head, (int(hx - head.width / 2), int(hy - head.height / 2)), head)
    sx = X(52.9)
    stem_w = max(2.0, span * (1.7 / GRID))
    nd.rectangle([sx - stem_w / 2, Y(23.2), sx + stem_w / 2, Y(37.0)], fill=DARK + (255,))
    # flag: filled shape between an outer and an inner bezier
    def bez(p0, p1, p2, n=25):
        out = []
        for i in range(n):
            t = i / (n - 1)
            out.append(((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t ** 2 * p2[0],
                        (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t ** 2 * p2[1]))
        return out
    top = (sx, Y(23.2))
    back = (sx + stem_w / 2, Y(30.8))
    pts = bez(top, (X(60.5), Y(25.8)), back) + bez(back, (X(57.2), Y(26.2)), top)
    nd.polygon(pts, fill=DARK + (255,))
    img = Image.alpha_composite(img.convert("RGBA"), note).convert("RGB")
    return img.resize((size, size), Image.LANCZOS)

def save(img, *path):
    p = os.path.join(OUT, *path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    img.save(p)
    print("wrote", p, img.size)

master = Image.open("tool/icon-master.png").convert("RGB")
save(master, "master-1024.png")

# iOS AppIcon set: filename -> px
ios = {
    "Icon-App-1024x1024@1x.png": 1024, "Icon-App-20x20@1x.png": 20,
    "Icon-App-20x20@2x.png": 40, "Icon-App-20x20@3x.png": 60,
    "Icon-App-29x29@1x.png": 29, "Icon-App-29x29@2x.png": 58,
    "Icon-App-29x29@3x.png": 87, "Icon-App-40x40@1x.png": 40,
    "Icon-App-40x40@2x.png": 80, "Icon-App-40x40@3x.png": 120,
    "Icon-App-60x60@2x.png": 120, "Icon-App-60x60@3x.png": 180,
    "Icon-App-76x76@1x.png": 76, "Icon-App-76x76@2x.png": 152,
    "Icon-App-83.5x83.5@2x.png": 167,
}
for name, px in ios.items():
    save(master.resize((px, px), Image.LANCZOS),
         "ios", name)

# Android legacy launcher icons
for folder, px in {"mipmap-mdpi": 48, "mipmap-hdpi": 72, "mipmap-xhdpi": 96,
                   "mipmap-xxhdpi": 144, "mipmap-xxxhdpi": 192}.items():
    save(master.resize((px, px), Image.LANCZOS), "android", folder, "ic_launcher.png")

# Flutter web
save(master.resize((48, 48), Image.LANCZOS), "web", "favicon.png")
save(master.resize((192, 192), Image.LANCZOS), "web", "icons", "Icon-192.png")
save(master.resize((512, 512), Image.LANCZOS), "web", "icons", "Icon-512.png")
# maskable: master scaled to 80% on a gradient background sampled from its corners
_m = np.asarray(master).astype(np.float32)
_tl = _m[:60, :60].reshape(-1, 3).mean(axis=0)
_br = _m[-60:, -60:].reshape(-1, 3).mean(axis=0)
_yy, _xx = np.mgrid[0:512, 0:512]
_t = ((_xx + _yy) / (2 * 511))[..., None]
mask = Image.fromarray((_tl[None, None, :] * (1 - _t) + _br[None, None, :] * _t).astype(np.uint8), "RGB")
_inner = master.resize((410, 410), Image.LANCZOS)
mask.paste(_inner, (51, 51))
save(mask, "web", "icons", "Icon-maskable-512.png")
save(mask.resize((192, 192), Image.LANCZOS), "web", "icons", "Icon-maskable-192.png")

# Windows ICO (multi-resolution)
ico_path = os.path.join(OUT, "windows", "app_icon.ico")
os.makedirs(os.path.dirname(ico_path), exist_ok=True)
master.save(ico_path, format="ICO",
            sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (48, 48),
                   (64, 64), (128, 128), (256, 256)])
print("wrote", ico_path)

# Site: SideStore source icon (same as 1024 master)
save(master, "site", "icon-1024.png")
print("done")
