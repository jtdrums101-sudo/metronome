#!/usr/bin/env python3
"""Draws the MetronomeX app icon: the app's metronome (same silhouette and palette as the
in-app backdrop) with lit gradients, an inset face panel, a tempo scale, a tapered pendulum
and a soft shadow, on a maroon-black background with a faint glow and dial rings.

Usage: python3 tools/make_icon.py app/assets/icon
Writes icon.png (full square, for legacy launchers and Windows) and
icon_foreground.png (transparent, scaled to the Android adaptive-icon safe zone).
Needs Pillow only. Drawn at 3x and scaled down, so edges are smooth.
"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

S = 3072  # supersampled canvas, scaled down at the end
BG = (10, 4, 4, 255)            # near black with a maroon tint (the app's background family)
BG_GLOW = (44, 15, 13, 255)     # warm centre of the background
RED = (153, 21, 5)              # logo red #991505
RED_DARK = (92, 11, 3)
RED_BRIGHT = (202, 28, 7)       # #CA1C07
TINT = (235, 89, 71)            # #EB5947
CORAL = (255, 141, 121)         # #FF8D79
LIGHT = (246, 222, 216)         # pendulum arm: lightest, so it pops against the red
INK = (14, 6, 6)


def u(v):  # 1024-unit design coordinates -> supersampled pixels
    return v * S / 1024


def blank():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


def mask_poly(pts):
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    return m


def rounded(mask, radius):
    """Rounds the corners of a filled shape (blur, then threshold)."""
    m = mask.filter(ImageFilter.GaussianBlur(u(radius)))
    return m.point(lambda p: 255 if p > 127 else 0).filter(ImageFilter.GaussianBlur(S / 2048))


def grad_mask(bbox, v0, v1, horizontal=False):
    """An L image of canvas size whose value runs v0 -> v1 across bbox (top->bottom or left->right)."""
    x0, y0, x1, y1 = [int(v) for v in bbox]
    g = Image.linear_gradient("L")  # 256x256, black at the top, white at the bottom
    if horizontal:
        g = g.rotate(90)  # black at the left now... rotate is counter-clockwise: top -> left
    g = g.resize((max(1, x1 - x0), max(1, y1 - y0)), Image.BILINEAR)
    g = g.point(lambda p: int(v0 + (v1 - v0) * p / 255))
    out = Image.new("L", (S, S), int(v0))
    out.paste(g, (x0, y0))
    if v1 != v0:  # beyond the box keep the end value
        if horizontal:
            out.paste(int(v1), (x1, 0, S, S))
        else:
            out.paste(int(v1), (0, y1, S, S))
    return out


def fill(layer, mask, c0, c1, bbox, horizontal=False, alpha=255):
    """Fills mask with a gradient c0 -> c1 across bbox (and an optional constant opacity)."""
    t = grad_mask(bbox, 0, 255, horizontal)
    col = Image.composite(Image.new("RGBA", (S, S), c1 + (255,)), Image.new("RGBA", (S, S), c0 + (255,)), t)
    a = mask if alpha == 255 else mask.point(lambda p: p * alpha // 255)
    col.putalpha(a)
    layer.alpha_composite(col)


def tint(layer, mask, color, alpha):
    c = Image.new("RGBA", (S, S), color + (255,))
    c.putalpha(mask.point(lambda p: p * alpha // 255))
    layer.alpha_composite(c)


def rim(mask, width):
    """The thin band just inside a shape's edge."""
    inner = mask.filter(ImageFilter.MinFilter(max(3, int(u(width)) // 2 * 2 + 1)))
    return ImageChops.subtract(mask, inner)


def shadow(layer, mask, dy, blur, alpha):
    sh = ImageChops.offset(mask, 0, int(u(dy))).filter(ImageFilter.GaussianBlur(u(blur)))
    tint(layer, sh, (0, 0, 0), alpha)


def metronome(scale=1.0):
    """Returns an RGBA layer (transparent background) with the metronome."""
    layer = blank()
    cx, cy = 512, 512 + 27.5 * scale

    def T(x, y):  # design coords around the icon centre, scaled
        return (u(cx + (x - 512) * scale), u(cy + (y - 520) * scale))

    def box(*pts):
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        return (min(xs), min(ys), max(xs), max(ys))

    # ---- case -------------------------------------------------------------------------
    body_pts = [T(372, 215), T(652, 215), T(790, 800), T(234, 800)]
    body = rounded(mask_poly(body_pts), 30 * scale)
    bb = box(*body_pts)
    # soft contact shadow on the surface it stands on
    floor = Image.new("L", (S, S), 0)
    ImageDraw.Draw(floor).ellipse([*T(150, 836), *T(874, 912)], fill=255)
    tint(layer, floor.filter(ImageFilter.GaussianBlur(u(26 * scale))), (0, 0, 0), 210)
    shadow(layer, body, 14 * scale, 22 * scale, 150)
    # lit from the left: bright red to deep red across, a little lighter at the top
    fill(layer, body, RED_BRIGHT, RED_DARK, bb, horizontal=True)
    top_light = grad_mask(bb, 70, 0)
    tint(layer, ImageChops.multiply(body, top_light), CORAL, 70)
    # bright edge along the top and left, fading down
    edge = rim(body, 7 * scale)
    edge_fade = grad_mask(bb, 255, 0)
    tint(layer, ImageChops.multiply(edge, edge_fade), CORAL, 215)
    # darker edge on the right/bottom gives volume
    dark_edge = ImageChops.multiply(rim(body, 9 * scale), grad_mask(bb, 0, 255))
    tint(layer, dark_edge, INK, 150)

    # ---- face panel (inset) ---------------------------------------------------------------
    face_pts = [T(404, 248), T(620, 248), T(742, 764), T(282, 764)]
    face = rounded(mask_poly(face_pts), 20 * scale)
    fb = box(*face_pts)
    fill(layer, face, (58, 8, 3), (28, 4, 2), fb, horizontal=True)
    # inner shadow at the top/left: the panel is sunk into the case
    tint(layer, ImageChops.multiply(rim(face, 10 * scale), grad_mask(fb, 255, 40)), INK, 190)
    tint(layer, ImageChops.multiply(rim(face, 4 * scale), grad_mask(fb, 0, 255)), CORAL, 55)

    # ---- slot and tempo scale -----------------------------------------------------------------
    slot_pts = [T(488, 262), T(536, 262), T(566, 742), T(458, 742)]
    slot = rounded(mask_poly(slot_pts), 10 * scale)
    fill(layer, slot, (6, 2, 2), (22, 5, 4), box(*slot_pts), horizontal=True)
    d = ImageDraw.Draw(layer)
    for i in range(13):
        y = 300 + i * 36.0
        t = (y - 262) / 480
        left = 488 + (458 - 488) * t
        right = 536 + (566 - 536) * t
        long = i % 3 == 0
        ln = 36.0 if long else 20.0
        w = int(u((6.0 if long else 4.0) * scale))
        col = TINT + (235,) if long else CORAL + (150,)
        for sign, x0 in ((-1, left - 14), (1, right + 14)):
            a, b = T(x0, y), T(x0 + sign * ln, y)
            d.line([a, b], fill=col, width=w)
            r = w / 2  # round caps
            d.ellipse([a[0] - r, a[1] - r, a[0] + r, a[1] + r], fill=col)
            d.ellipse([b[0] - r, b[1] - r, b[0] + r, b[1] + r], fill=col)

    # ---- base ---------------------------------------------------------------------------------
    base_box = (*T(196, 770), *T(828, 852))
    base = Image.new("L", (S, S), 0)
    ImageDraw.Draw(base).rectangle(base_box, fill=255)
    base = rounded(base, 34 * scale)
    shadow(layer, base, 10 * scale, 14 * scale, 160)
    fill(layer, base, RED_BRIGHT, RED_DARK, base_box)
    tint(layer, ImageChops.multiply(rim(base, 6 * scale), grad_mask(base_box, 255, 0)), CORAL, 190)
    tint(layer, ImageChops.multiply(rim(base, 8 * scale), grad_mask(base_box, 0, 255)), INK, 130)

    # ---- pendulum: tapered arm, sliding weight, pivot -----------------------------------------
    px, py = 512, 735
    ang = math.radians(-24)
    ln = 640
    dx, dy = math.sin(ang), -math.cos(ang)
    nx, ny = math.cos(ang), math.sin(ang)  # across the arm
    tip = (px + dx * ln, py + dy * ln)

    def edge_pt(base_pt, off):
        return (base_pt[0] + nx * off, base_pt[1] + ny * off)

    arm_pts = [T(*edge_pt((px, py), 25)), T(*edge_pt(tip, 12)), T(*edge_pt(tip, -12)), T(*edge_pt((px, py), -25))]
    arm = mask_poly(arm_pts)
    tip_cap = Image.new("L", (S, S), 0)
    ImageDraw.Draw(tip_cap).ellipse([*T(tip[0] - 12, tip[1] - 12), *T(tip[0] + 12, tip[1] + 12)], fill=255)
    arm = ImageChops.lighter(arm, tip_cap).filter(ImageFilter.GaussianBlur(S / 2048))
    arm = arm.point(lambda p: 255 if p > 127 else 0).filter(ImageFilter.GaussianBlur(S / 2048))
    shadow(layer, arm, 8 * scale, 8 * scale, 170)
    fill(layer, arm, LIGHT, (214, 170, 160), box(*arm_pts), horizontal=True)

    wx, wy = px + dx * 330, py + dy * 330
    wt = Image.new("L", (S, S), 0)
    ImageDraw.Draw(wt).rounded_rectangle(
        [*T(wx - 74, wy - 62), *T(wx + 74, wy + 62)], radius=u(24 * scale), fill=255)
    wt = wt.rotate(24, resample=Image.BICUBIC, center=T(wx, wy))
    wb = (T(wx, wy)[0] - u(110 * scale), T(wx, wy)[1] - u(110 * scale),
          T(wx, wy)[0] + u(110 * scale), T(wx, wy)[1] + u(110 * scale))
    shadow(layer, wt, 10 * scale, 10 * scale, 190)
    fill(layer, wt, CORAL, (205, 60, 44), wb)
    tint(layer, ImageChops.multiply(rim(wt, 5 * scale), grad_mask(wb, 255, 0)), (255, 235, 228), 170)
    tint(layer, ImageChops.multiply(rim(wt, 6 * scale), grad_mask(wb, 0, 255)), INK, 110)
    # a thin groove across the weight, like the real thing
    gv = Image.new("L", (S, S), 0)
    ImageDraw.Draw(gv).rounded_rectangle(
        [*T(wx - 62, wy - 4), *T(wx + 62, wy + 4)], radius=u(4 * scale), fill=255)
    gv = gv.rotate(24, resample=Image.BICUBIC, center=T(wx, wy))
    tint(layer, ImageChops.multiply(gv, wt), INK, 95)

    pv = Image.new("L", (S, S), 0)
    ImageDraw.Draw(pv).ellipse([*T(px - 50, py - 50), *T(px + 50, py + 50)], fill=255)
    pvb = (*T(px - 50, py - 50), *T(px + 50, py + 50))
    shadow(layer, pv, 6 * scale, 6 * scale, 190)
    fill(layer, pv, (255, 240, 235), (206, 168, 158), pvb)
    pin = Image.new("L", (S, S), 0)
    ImageDraw.Draw(pin).ellipse([*T(px - 19, py - 19), *T(px + 19, py + 19)], fill=255)
    fill(layer, pin, RED_BRIGHT, RED_DARK, (*T(px - 19, py - 19), *T(px + 19, py + 19)))
    return layer


def background():
    """Maroon-black with a warm glow behind the metronome and faint dial rings in the corner."""
    bg = Image.new("RGBA", (S, S), BG)
    glow = Image.radial_gradient("L").resize((S, S), Image.BILINEAR)  # black centre, white edge
    glow = glow.point(lambda p: max(0, 255 - int(p * 1.25)))
    centre = Image.new("RGBA", (S, S), BG_GLOW)
    centre.putalpha(glow.filter(ImageFilter.GaussianBlur(S / 40)).point(lambda p: p * 200 // 255))
    bg.alpha_composite(centre)
    rings = blank()
    d = ImageDraw.Draw(rings)
    ox, oy = u(80), u(70)
    for i, r in enumerate((330, 470, 610, 750, 890)):
        a = 64 if i % 2 == 0 else 38
        d.ellipse([ox - u(r), oy - u(r), ox + u(r), oy + u(r)], outline=TINT + (a,), width=int(u(3)))
    bg.alpha_composite(rings)
    # darker corners
    vig = Image.radial_gradient("L").resize((S, S), Image.BILINEAR).point(lambda p: max(0, p - 140) * 2)
    dark = Image.new("RGBA", (S, S), (0, 0, 0, 255))
    dark.putalpha(vig.filter(ImageFilter.GaussianBlur(S / 30)).point(lambda p: p * 150 // 255))
    bg.alpha_composite(dark)
    return bg


def save(img, path, size=1024):
    img.resize((size, size), Image.LANCZOS).save(path)


def main(out):
    os.makedirs(out, exist_ok=True)
    # full icon: dark square, metronome nearly filling it
    full = background()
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
