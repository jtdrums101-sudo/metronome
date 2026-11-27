#!/usr/bin/env python3
"""Draws the Metronomex app icon: a bold metronome in the logo red on near-black.

Usage: python3 tools/make_icon.py app/assets/icon
Writes icon.png (full square, for legacy launchers and Windows) and
icon_foreground.png (transparent, scaled to the Android adaptive-icon safe zone).
Needs Pillow only. The shapes are simple on purpose: the icon has to read at 48 px.
"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

S = 4096          # supersampled canvas, scaled down at the end
BG = (10, 4, 4, 255)            # near black with a maroon tint (the app's background family)
RED = (153, 21, 5, 255)         # logo red #991505
RED_BRIGHT = (202, 28, 7, 255)  # #CA1C07
TINT = (235, 89, 71, 255)       # #EB5947
LIGHT = (246, 222, 216, 255)    # pendulum arm: lightest, so it pops against the red


def u(v):  # 1024-unit design coordinates -> supersampled pixels
    return v * S / 1024


def rounded(mask, radius):
    """Rounds the corners of a filled shape (blur, then threshold)."""
    m = mask.filter(ImageFilter.GaussianBlur(u(radius)))
    return m.point(lambda p: 255 if p > 127 else 0)


def metronome(scale=1.0):
    cx, cy = 512, 512 + 27.5 * scale  # centres the drawing (its middle is at y=492)
    """Returns an RGBA layer (transparent background) with the metronome."""
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    def T(x, y):  # design coords around the icon centre, scaled
        return (u(cx + (x - 512) * scale), u(cy + (y - 520) * scale))

    # body: a trapezoid, narrow at the top
    body_pts = [T(372, 215), T(652, 215), T(790, 800), T(234, 800)]
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon(body_pts, fill=255)
    mask = rounded(mask, 26 * scale)
    layer.paste(RED, (0, 0), mask)
    # a brighter edge along the left side gives it some volume
    edge = Image.new("L", (S, S), 0)
    ImageDraw.Draw(edge).polygon([T(372, 215), T(420, 215), T(300, 800), T(234, 800)], fill=255)
    edge = ImageChops.multiply(edge, mask)
    layer.paste(RED_BRIGHT, (0, 0), edge)

    d = ImageDraw.Draw(layer)
    # the slot the pendulum swings in
    slot = Image.new("L", (S, S), 0)
    ImageDraw.Draw(slot).polygon([T(488, 260), T(536, 260), T(566, 740), T(458, 740)], fill=255)
    slot = rounded(slot, 14 * scale)
    layer.paste(BG, (0, 0), slot)
    # scale marks either side of the slot
    for i, y in enumerate((330, 410, 490, 570, 650)):
        w = 38 + i * 6  # the body widens downwards
        half = 24 + (y - 215) * 0.236  # centre of the body's half-width at this height
        for sign in (-1, 1):
            x0 = 512 + sign * (half * 0.52)
            d.line([T(x0, y), T(x0 + sign * w * 0.5, y)], fill=BG, width=int(u(14 * scale)))
    # base
    base = Image.new("L", (S, S), 0)
    ImageDraw.Draw(base).rectangle([*T(196, 770), *T(828, 850)], fill=255)
    base = rounded(base, 30 * scale)
    layer.paste(RED, (0, 0), base)
    d.line([T(236, 776), T(788, 776)], fill=RED_BRIGHT, width=int(u(6 * scale)))

    # pendulum: from a pivot low in the slot, tilted, reaching above the body
    px, py = 512, 735
    ang = math.radians(-24)
    ln = 640
    tip = (px + math.sin(ang) * ln, py - math.cos(ang) * ln)
    arm_w = 46 * scale
    d.line([T(px, py), T(*tip)], fill=LIGHT, width=int(u(arm_w)))
    d.ellipse([*T(tip[0] - 23, tip[1] - 23), *T(tip[0] + 23, tip[1] + 23)], fill=LIGHT)
    # the sliding weight
    wx, wy = px + math.sin(ang) * 330, py - math.cos(ang) * 330
    wt = Image.new("L", (S, S), 0)
    ImageDraw.Draw(wt).rounded_rectangle([*T(wx - 78, wy - 66), *T(wx + 78, wy + 66)], radius=u(24 * scale), fill=255)
    wt = wt.rotate(24, resample=Image.BICUBIC, center=T(wx, wy))
    layer.paste(TINT, (0, 0), wt)
    d = ImageDraw.Draw(layer)
    # pivot
    d.ellipse([*T(px - 48, py - 48), *T(px + 48, py + 48)], fill=LIGHT)
    d.ellipse([*T(px - 18, py - 18), *T(px + 18, py + 18)], fill=RED)
    return layer


def save(img, path, size=1024):
    img.resize((size, size), Image.LANCZOS).save(path)


def main(out):
    os.makedirs(out, exist_ok=True)
    # full icon: dark square, metronome nearly filling it
    full = Image.new("RGBA", (S, S), BG)
    full.alpha_composite(metronome(scale=1.2))
    save(full, os.path.join(out, "icon.png"))
    # adaptive foreground: transparent, inside the central 66% so any mask shape fits
    fg = metronome(scale=0.85)
    save(fg, os.path.join(out, "icon_foreground.png"))
    # a preview sheet at the sizes that matter
    sheet = Image.new("RGBA", (880, 300), (60, 60, 60, 255))
    x = 20
    for size in (256, 128, 96, 64, 48, 32):
        sheet.alpha_composite(full.resize((size, size), Image.LANCZOS), (x, 20))
        x += size + 14
    sheet.save(os.path.join(out, "_preview.png"))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "app/assets/icon")
