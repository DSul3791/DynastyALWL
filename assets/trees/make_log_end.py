"""Paints log_end.png: the one cut-wood face for every lying log's ends (src/client/inventory_view.gd cut_end_material).

Run: python3 assets/trees/make_log_end.py   (needs numpy and Pillow)
Dave 1 Jan 2027 ("I want normal logs"): plain pale wood, faint growth rings, a heart only a little darker with a soft edge (never a dark
hole), a few fine drying checks from the centre and a thin bark rim at the edge. The mesh maps the end's radius to the texture's half width.
"""
import os
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
PX = 256


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def main():
    rng = np.random.default_rng(20270101)
    y, x = np.mgrid[0:PX, 0:PX]
    p = (np.stack([x, y], -1) + 0.5) / PX * 2.0 - 1.0
    d = np.linalg.norm(p, axis=-1)
    a = np.arctan2(p[..., 1], p[..., 0])
    wood = np.array([0.74, 0.60, 0.42])
    heart = np.array([0.66, 0.52, 0.35])
    bark = np.array([0.33, 0.25, 0.18])
    c = wood + (heart - wood) * (1.0 - smoothstep(0.15, 0.55, d))[..., None]
    rings = 0.5 + 0.5 * np.sin(d * np.pi * 2.0 * 9.0 + 0.6 * np.sin(a * 3.0) + 0.3 * np.sin(a * 7.0 + 1.0))
    c *= (1.0 - 0.045 * rings)[..., None]
    grain = rng.normal(0.0, 0.012, (PX, PX))
    c *= (1.0 + grain)[..., None]
    for k in (0.7, 2.6, 4.4):
        diff = np.abs(np.angle(np.exp(1j * (a - k))))
        crack = (diff * d < 0.01) & (d < 0.6)
        c[crack] *= (1.0 - 0.18 * (1.0 - d[crack] / 0.6))[..., None]
    c = c + (bark - c) * smoothstep(0.9, 0.95, d)[..., None]
    Image.fromarray(np.clip(c * 255.0 + 0.5, 0, 255).astype(np.uint8), "RGB").save(os.path.join(HERE, "log_end.png"), optimize=True)


if __name__ == "__main__":
    main()
