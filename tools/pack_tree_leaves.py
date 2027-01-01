#!/usr/bin/env python3
"""World looks W5 (WORLD_LOOKS_PLAN.md 4.3 T2): builds leaf cards from CC0 leaf photo sets (listed in assets/trees/CREDITS_TREES.csv).

Run: python3 tools/pack_tree_leaves.py <folder with one sub-folder per set: color.jpg, normal.jpg, opacity.jpg>   (needs numpy and Pillow)
The sets were downloaded by a Lane A job (the cloud proxy blocks the site); copies: /mnt/project-files/world-looks/w5/candidates2/.
Only where the photo's leaf shape fits the tree kind (coordinator, 1 Jan 2027); the other cards stay painted (assets/trees/make_tree_textures.py).
Each card keeps the painted card's name, size and layout (leaf count, spread, sizes, angles, shades), so the trees keep their shape:
  <name>.png         RGBA: RGB the leaf photo in neutral grey (flora_view.gd tints it per species and season), A the leaf cut-out.
  <name>_normal.png  RGB: the photo's OpenGL normal, turned with each leaf; flat (128, 128, 255) between leaves.
"""
import math
import os
import random
import sys
from collections import deque
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
TREES = os.path.join(HERE, "..", "assets", "trees")
CONTRAST = 0.65   # light and dark inside a leaf, softened: dark blotches in autumn photos read as holes once tinted
SS = 2   # drawn at twice the size, then shrunk (as the painter does)
# Photo set: (direction from stem to tip in the photo, degrees, y down).
SETS = {
    "LeafSet024": -90.0,   # beech: oval, toothed, stem down
    "LeafSet022": -90.0,   # oval, smooth edged, stem down
    "LeafSet027": -90.0,   # sugar maple: five lobes, stem down
    "LeafSet019": 0.0,     # flat evergreen spray, base at the left
}


def load_set(src, name):
    col = Image.open(os.path.join(src, name, "color.jpg")).convert("RGB")
    nor = Image.open(os.path.join(src, name, "normal.jpg")).convert("RGB")
    opa = Image.open(os.path.join(src, name, "opacity.jpg")).convert("L")
    return col, nor, opa


def sprites(src, name):
    # Cuts each whole leaf out of the atlas: connected parts of the opacity (found at quarter size), less specks and parts cut by the edge.
    col, nor, opa = load_set(src, name)
    W, H = opa.size
    q = 4
    small = np.asarray(opa.resize((W // q, H // q), Image.BILINEAR)) > 100
    seen = np.zeros_like(small, dtype=bool)
    parts = []
    h, w = small.shape
    for y0 in range(h):
        for x0 in range(w):
            if not small[y0, x0] or seen[y0, x0]:
                continue
            todo = deque([(y0, x0)])
            seen[y0, x0] = True
            xs, ys, n = [x0, x0], [y0, y0], 0
            while todo:
                y, x = todo.popleft()
                n += 1
                xs[0], xs[1], ys[0], ys[1] = min(xs[0], x), max(xs[1], x), min(ys[0], y), max(ys[1], y)
                for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    ny, nx = y + dy, x + dx
                    if 0 <= ny < h and 0 <= nx < w and small[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        todo.append((ny, nx))
            if xs[0] == 0 or ys[0] == 0 or xs[1] == w - 1 or ys[1] == h - 1:
                continue
            parts.append((n, (max(0, xs[0] * q - q), max(0, ys[0] * q - q), min(W, xs[1] * q + 2 * q), min(H, ys[1] * q + 2 * q))))
    big = max(n for n, _ in parts)
    out = []
    for n, box in parts:
        if n < big * 0.25:
            continue
        c = np.asarray(col.crop(box), dtype=np.float32) / 255.0
        a = np.asarray(opa.crop(box), dtype=np.float32) / 255.0
        lum = c @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
        mean = float((lum * a).sum() / max(a.sum(), 1e-4))
        lum = 1.0 + (lum / max(mean, 1e-4) - 1.0) * CONTRAST
        out.append((lum, np.asarray(nor.crop(box), dtype=np.float32) / 255.0, a))
    return out


def stamp(card, sprite, base_deg, cx, cy, length, angle, shade):
    # Lays one photo leaf on the card: centred on (cx, cy), stem to tip along angle (radians, y down), length px along its axis, mean grey shade.
    lum, nor, a = sprite
    rgb, nmap, alpha = card
    hh, ww = a.shape
    along = ww if abs(math.cos(math.radians(base_deg))) > 0.5 else hh
    k = length / along
    size = (max(1, int(ww * k)), max(1, int(hh * k)))
    turn = base_deg - math.degrees(angle)   # PIL turns anticlockwise as seen
    def go(arr, mode_fill):
        im = Image.fromarray((np.clip(arr, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)).resize(size, Image.LANCZOS)
        return np.asarray(im.rotate(turn, Image.BICUBIC, expand=True, fillcolor=mode_fill), dtype=np.float32) / 255.0
    g = go(np.clip(lum * shade / 255.0 * 0.5, 0.0, 1.0), 0) * 2.0   # kept in 0..1 for the shrink, above-mean leaf parts up to twice the shade
    n = go(nor, (128, 128, 255)) * 2.0 - 1.0
    t = math.radians(turn)
    nx, ny = n[..., 0] * math.cos(t) - n[..., 1] * math.sin(t), n[..., 0] * math.sin(t) + n[..., 1] * math.cos(t)
    n = np.dstack([nx, ny, n[..., 2]])
    m = go(a, 0)
    H, W = alpha.shape
    x0, y0 = int(cx - m.shape[1] / 2), int(cy - m.shape[0] / 2)
    sx0, sy0 = max(0, -x0), max(0, -y0)
    x1, y1 = min(W, x0 + m.shape[1]), min(H, y0 + m.shape[0])
    if x1 <= max(0, x0) or y1 <= max(0, y0):
        return
    sl = (slice(max(0, y0), y1), slice(max(0, x0), x1))
    ss = (slice(sy0, sy0 + y1 - max(0, y0)), slice(sx0, sx0 + x1 - max(0, x0)))
    mm = m[ss][..., None]
    rgb[sl] = rgb[sl] * (1.0 - mm[..., 0]) + g[ss] * mm[..., 0]
    nmap[sl] = nmap[sl] * (1.0 - mm) + n[ss] * mm
    alpha[sl] = np.maximum(alpha[sl], m[ss])


def new_card(size):
    w, h = size[0] * SS, size[1] * SS
    rgb = np.full((h, w), 150.0 / 255.0, dtype=np.float32)   # the painter's grey under the cut-out, so mipmaps do not darken the edges
    nmap = np.zeros((h, w, 3), dtype=np.float32)
    nmap[..., 2] = 1.0
    return rgb, nmap, np.zeros((h, w), dtype=np.float32)


def save(card, name, size):
    rgb, nmap, alpha = card
    nmap = nmap / np.maximum(np.linalg.norm(nmap, axis=-1, keepdims=True), 1e-4)
    g = Image.fromarray((np.clip(rgb, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)).resize(size, Image.LANCZOS)
    a = Image.fromarray((np.clip(alpha, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)).resize(size, Image.LANCZOS)
    img = Image.merge("RGBA", (g, g, g, a))
    img.save(os.path.join(TREES, name + ".png"), optimize=True)
    n = Image.fromarray(((nmap * 0.5 + 0.5) * 255.0 + 0.5).astype(np.uint8), "RGB").resize(size, Image.LANCZOS)
    n.save(os.path.join(TREES, name + "_normal.png"), optimize=True)
    print("%-14s %dx%d, cover %.2f" % (name, size[0], size[1], float(np.asarray(a).mean()) / 255.0))


def broad(pool, size, seed):
    # Same layout as make_tree_textures.broad. Leaf size and tone spread as the painter's card (W5 picture review, 1 Jan 2027: leaves 0.14-0.2 of
    # the card read as big round blotches on the beech; the painter's are about 0.1-0.14, with dark and light leaves side by side).
    rng = random.Random(seed)
    card = new_card(size)
    w, h = size[0] * SS, size[1] * SS
    for n in range(620):
        r = rng.random() ** 0.55 * 0.43
        a = rng.uniform(0, math.tau)
        cx, cy = w * (0.5 + r * math.cos(a)), h * (0.5 + r * math.sin(a))
        name, sp = rng.choice(pool)
        stamp(card, sp, SETS[name], cx, cy, w * rng.uniform(0.1, 0.14), rng.uniform(0, math.tau), rng.uniform(100, 250) * (1.0 - 0.25 * r))
    save(card, "leaf_broad", size)


def maple(pool, size, seed):
    rng = random.Random(seed)
    card = new_card(size)
    w, h = size[0] * SS, size[1] * SS
    for n in range(90):
        r = rng.random() ** 0.55 * 0.36   # kept off the card edge: a leaf cut by the edge shows a straight line
        a = rng.uniform(0, math.tau)
        cx, cy = w * (0.5 + r * math.cos(a)), h * (0.5 + r * math.sin(a))
        name, sp = rng.choice(pool)
        stamp(card, sp, SETS[name], cx, cy, w * rng.uniform(0.17, 0.23), -math.pi / 2 + rng.uniform(-0.8, 0.8), rng.uniform(120, 235) * (1.0 - 0.3 * r))
    save(card, "leaf_maple", size)


def conifer(pool, size, seed):
    # A bough across the card, as the painter's: sprays from a stem along the middle, both sides, swept toward the tip.
    rng = random.Random(seed)
    card = new_card(size)
    w, h = size[0] * SS, size[1] * SS
    for k in range(40):
        t = k / 39.0
        for side in (-1, 1):
            name, sp = rng.choice(pool)
            ang = side * rng.uniform(0.35, 0.8) * (1.0 - 0.4 * t)
            length = h * 0.8 * (1.0 - 0.55 * abs(t - 0.5) * 2.0) * rng.uniform(0.85, 1.05)
            x, y = w * (0.03 + 0.8 * t), h * 0.5
            stamp(card, sp, SETS[name], x + math.cos(ang) * length * 0.5, y + math.sin(ang) * length * 0.5, length, ang, rng.uniform(140, 225))
            if k % 2 == 0:   # a second, flatter spray between the first ones: the painted card's cover (0.59) without its solid block
                name, sp = rng.choice(pool)
                ang2 = ang * 0.45
                stamp(card, sp, SETS[name], x + math.cos(ang2) * length * 0.45, y + math.sin(ang2) * length * 0.45, length * 0.9, ang2, rng.uniform(130, 210))
    name, sp = rng.choice(pool)
    stamp(card, sp, SETS[name], w * 0.49, h * 0.5, w * 0.94, 0.0, 170)   # the main spray along the stem
    save(card, "leaf_conifer", size)


if __name__ == "__main__":
    root = sys.argv[1]
    pools = {name: [(name, s) for s in sprites(root, name)] for name in SETS}
    for name, pool in pools.items():
        print("%s: %d leaves" % (name, len(pool)))
    # W5 round 3 (fresh picture review 1 Jan 2027): the photo broad and conifer cards read worse than the painted ones in play (blobs, no
    # needles), so the game keeps the painted leaf_broad.png and leaf_conifer.png. broad() and conifer() stay here for a later try; they are not run.
    maple(pools["LeafSet027"], (512, 512), 29)
