#!/usr/bin/env python3
"""Recolours a body's painted base-colour texture to browns and blacks, keeping skin, hair and every painted crease.

Dave 28 Nov 2026, of Slayer Steve: "recolor him anything else. like as brown and black as possible". Each pixel is sorted by hue, saturation and value:
skin (warm, mid saturation, light) and anything already brown or black stays; navy cloth becomes near-black brown, teal becomes dark leather, white and cream
plates become mid leather, gold becomes dark bronze. The new colour keeps the pixel's own brightness pattern (its value relative to its class), so seams,
stitches and engraving still read. Writes a 2048 px PNG.

Usage: python3 -I tools/character/recolor_brown.py <texture_0.png from the glb> <out.png>
"""
import sys

import numpy as np
from PIL import Image

TARGETS = {          # class -> brown or black it becomes (linear-ish sRGB 0..1)
    "navy": (0.10, 0.075, 0.055),
    "teal": (0.26, 0.16, 0.09),
    "white": (0.42, 0.28, 0.16),
    "gold": (0.30, 0.20, 0.10),
}


def recolour(rgb):
    img = rgb.astype(np.float32) / 255.0
    r, g, b = img[..., 0], img[..., 1], img[..., 2]
    mx, mn = img.max(-1), img.min(-1)
    v, s = mx, np.where(mx > 1e-4, (mx - mn) / np.maximum(mx, 1e-4), 0.0)
    d = np.maximum(mx - mn, 1e-4)
    h = np.where(mx == r, ((g - b) / d) % 6, np.where(mx == g, (b - r) / d + 2, (r - g) / d + 4)) * 60.0
    skin = (h >= 5) & (h <= 35) & (s >= 0.3) & (s <= 0.65) & (v >= 0.45)
    classes = {
        "navy": (h >= 200) & (h <= 270) & (s >= 0.25) & ~skin,
        "teal": (h >= 160) & (h < 200) & (s >= 0.25) & ~skin,
        "white": (s < 0.3) & (v >= 0.3) & ~skin,
        "gold": (h > 35) & (h <= 70) & (s >= 0.3) & (v >= 0.3) & ~skin,
    }
    out = img.copy()

    for name, mask in classes.items():
        if not mask.any():
            continue

        shade = v[mask] / max(float(np.median(v[mask])), 1e-3)      # the pixel's own light and dark, around 1
        out[mask] = np.clip(np.outer(shade, TARGETS[name]), 0.0, 1.0)

    return (out * 255.0 + 0.5).astype(np.uint8)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    im = Image.open(src).convert("RGB").resize((2048, 2048), Image.LANCZOS)
    Image.fromarray(recolour(np.asarray(im))).save(dst, optimize=True)


if __name__ == "__main__":
    main()
