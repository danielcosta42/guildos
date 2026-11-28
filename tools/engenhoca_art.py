"""The Engenhoca's art (the goblins' vault, flat): the textures it draws differently from the Salão, in Media/Engenhoca.

    python3 tools/engenhoca_art.py            # writes Media/Engenhoca/*.tga
    python3 tools/engenhoca_art.py --check    # exits 1 when a file on disk differs from what this draws

The same names as tools/salao_art.py, and the same sizes and slices for every box, bar and disc, so Core/Style.lua lays every piece out the same way in
either skin (Style.SKIN_ART); a name not drawn here keeps the Salão's file. Approved mockup "G2 · Cofre":
graphite plates with a polished copper frieze and a small rivet, square corners, a box with two cut corners, no
grain, no fire, no glow. White shapes are tinted in Lua; the plate and the title bar carry their own colours.
TGA 32-bit, uncompressed, top-left origin, power-of-two sides, as Media/README.md asks.
"""
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from salao_art import SS, hexc, reduce, white_with, tga_bytes  # noqa: E402

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Media", "Engenhoca")


def mask_poly(w, h, cut=0, radius=0, stroke=None, cuts=("tl", "br")):
    """A box's coverage (L): square, or with `radius` corners, or with `cut` px chamfers at `cuts`; filled or as a
    `stroke`-wide outline, anti-aliased."""
    def shape(d, inset):
        x0, y0, x1, y1 = inset, inset, w * SS - 1 - inset, h * SS - 1 - inset
        if radius:
            d.rounded_rectangle((x0, y0, x1, y1), radius=max(0, radius * SS - inset), fill=255 if inset == 0 else 0)
            return
        c = max(0, cut * SS - inset * 0.41)
        pts = []
        pts += [(x0 + c, y0)] if "tl" in cuts else [(x0, y0)]
        pts += [(x1, y0)] if "tr" not in cuts else [(x1 - c, y0), (x1, y0 + c)]
        pts += [(x1, y1 - c), (x1 - c, y1)] if "br" in cuts else [(x1, y1)]
        pts += [(x0, y1)] if "bl" not in cuts else [(x0 + c, y1), (x0, y1 - c)]
        if "tl" in cuts:
            pts += [(x0, y0 + c)]
        d.polygon(pts, fill=255 if inset == 0 else 0)
    big = Image.new("L", (w * SS, h * SS), 0)
    d = ImageDraw.Draw(big)
    shape(d, 0)
    if stroke:
        shape(d, int(round(stroke * SS)))
    return reduce(big, w, h)


def blank(size=8):
    return Image.new("RGBA", (size, size), (0, 0, 0, 0))


def wood():
    # A graphite plate, 128px square, tiled: brushed horizontally (streaks periodic across the tile), a dark seam
    # along the bottom, a polished copper frieze down the right edge and a rivet where the seams cross.
    size = 128
    rnd = random.Random(2077)
    base = hexc("1d2124")
    rows = [rnd.uniform(-0.035, 0.035) for _ in range(size)]
    img = Image.new("RGBA", (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            f = 1 + rows[y] + rnd.uniform(-0.012, 0.012)
            px[x, y] = (min(255, int(base[0] * f)), min(255, int(base[1] * f)), min(255, int(base[2] * f)), 255)
    seam, copper = (12, 14, 15), (232, 162, 108)
    for x in range(size):
        px[x, size - 1] = seam + (255,)
    for y in range(size - 1):
        r, g, b, _ = px[size - 1, y]
        px[size - 1, y] = (int(r + (copper[0] - r) * 0.22), int(g + (copper[1] - g) * 0.22), int(b + (copper[2] - b) * 0.22), 255)
    # The rivet: a copper dot of radius 1.8 at the crossing, wrapped around the tile's corner.
    big = Image.new("L", (16 * SS, 16 * SS), 0)
    ImageDraw.Draw(big).ellipse((8 * SS - 1.8 * SS, 8 * SS - 1.8 * SS, 8 * SS + 1.8 * SS, 8 * SS + 1.8 * SS), fill=255)
    dot = reduce(big, 16, 16).load()
    rivet = (138, 90, 54)
    for dy in range(16):
        for dx in range(16):
            a = dot[dx, dy] / 255
            if a <= 0:
                continue
            x, y = (size - 1 + dx - 8) % size, (size - 1 + dy - 8) % size
            r, g, b, _ = px[x, y]
            px[x, y] = (int(r + (rivet[0] - r) * a), int(g + (rivet[1] - g) * a), int(b + (rivet[2] - b) * a), 255)
    return img


def titlebar():
    # Flat graphite, the faintest fall of light (the copper line under it is the window's).
    w, h = 16, 64
    top, bottom = hexc("252a2d"), hexc("1c2023")
    img = Image.new("RGBA", (w, h))
    px = img.load()
    for y in range(h):
        t = y / (h - 1)
        c = tuple(int(round(top[i] + (bottom[i] - top[i]) * t)) for i in range(3)) + (255,)
        for x in range(w):
            px[x, y] = c
    return img


def card():
    # 32px, 8px slices: square corners but the top-left and the bottom-right, cut 4px.
    return white_with(mask_poly(32, 32, cut=4))


def card_line():
    return white_with(mask_poly(32, 32, cut=4, stroke=1))


def shadow():
    # A short, crisp drop: the box 16px in from each side, blurred 3px. 9-sliced with 24px corners.
    size = 64
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rectangle((16, 16, size - 17, size - 17), fill=255)
    m = m.filter(ImageFilter.GaussianBlur(3))
    img = Image.new("RGBA", (size, size))
    px, mp = img.load(), m.load()
    for y in range(size):
        for x in range(size):
            px[x, y] = (0, 0, 0, int(mp[x, y] * 0.8))
    return img


def button():
    # Flat: a 1px corner, the light barely falling (the bottom is 90% of the top).
    return white_with(mask_poly(64, 32, radius=1), lambda x, y: 1 - 0.10 * (y / 31))


def button_soft():
    return white_with(mask_poly(64, 32, radius=1), lambda x, y: 1 - 0.04 * (y / 31))


def button_line():
    return white_with(mask_poly(64, 32, radius=1, stroke=1.4))


def pill():
    # A chip and a tab: square with 2px corners (64x32, 16px caps as the Salão's pill).
    return white_with(mask_poly(64, 32, radius=2))


def pill_line():
    return white_with(mask_poly(64, 32, radius=2, stroke=1.4))


def orb():
    # The crest, the tools, a pin, a glyph: a flat square with 3px corners (64px, as the Salão's sphere).
    return white_with(mask_poly(64, 64, radius=6))


def disc():
    # An avatar's plate: flat, square, 4px corners.
    return white_with(mask_poly(64, 64, radius=6))


def circle():
    return white_with(mask_poly(32, 32, radius=3))


def ring():
    # The plate's edge: 3.2px at 64, as the Salão's ring.
    return white_with(mask_poly(64, 64, radius=6, stroke=3.2))


def ring_dash():
    size = 64
    m = mask_poly(size, size, radius=6, stroke=3.2)
    mp = m.load()
    for y in range(size):
        for x in range(size):
            if ((x // 6) + (y // 6)) % 2 == 1:
                mp[x, y] = 0
    return white_with(m)


ART = {
    "wood": wood, "grain": blank, "glow": blank, "titlebar": titlebar,
    "card": card, "card-line": card_line, "shadow": shadow,
    "button": button, "button-soft": button_soft, "button-line": button_line, "pill": pill, "pill-line": pill_line,
    "orb": orb, "disc": disc, "circle": circle, "ring": ring, "ring-dash": ring_dash, "halo": blank,
}


def main():
    check = "--check" in sys.argv
    png = sys.argv[sys.argv.index("--png") + 1] if "--png" in sys.argv else None
    os.makedirs(OUT, exist_ok=True)
    stale = []
    for name, draw in ART.items():
        img = draw()
        data = tga_bytes(img)
        path = os.path.join(OUT, name + ".tga")
        if png:
            os.makedirs(png, exist_ok=True)
            img.save(os.path.join(png, name + ".png"))
        if check:
            if not os.path.exists(path) or open(path, "rb").read() != data:
                stale.append(name)
        else:
            with open(path, "wb") as f:
                f.write(data)
    if check and stale:
        print("stale: " + ", ".join(stale))
        sys.exit(1)


if __name__ == "__main__":
    main()
