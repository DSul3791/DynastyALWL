"""Paints the tree textures (hand-painted style, made in code).

Run: python3 assets/trees/make_tree_textures.py
Writes leaf_oak.png (and leaf_oak_normal.png) next to this file.
W5 round 3 (fresh picture review 1 Jan 2027): the game keeps the older leaf_palm, leaf_willow, leaf_rowan, twig_birch and bark_birch pictures
(the 512 px redraws were not proven better in play). Their functions below are kept for a later try and are not run; the older versions are in git history.
Foliage and bark are painted in light neutral values; the tree shader multiplies
them by a per-tree color (autumn leaf color, species green, bark brown).
Replace with real hand-painted art under the same names and sizes any time.
World looks W5 (Dave 30 Dec 2026 / 1 Jan 2027, WORLD_LOOKS_PLAN.md 4.3 T2): leaf cards at 512 px with side veins, a lighter and a darker
half to each leaf, fine mottling, and a <name>_normal.png beside each card. The rough and pine bark are photo sets now (smooth bark stays painted, tools/make_bark_textures.py)
(tools/pack_tree_bark.py), and so is the maple leaf card (tools/pack_tree_leaves.py). The older painted leaf_broad and leaf_conifer came from
this script's earlier version (git history); this script no longer writes them. Needs numpy and Pillow.
"""
import math
import os
import random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
SS = 4


def finish(rgb, alpha, name, size, wrap=False, normal=False):
    rgb = rgb.resize(size, Image.LANCZOS)
    alpha = alpha.resize(size, Image.LANCZOS)
    if normal:
        rgb = mottle(rgb, alpha, name)
    img = rgb.convert("RGBA")
    img.putalpha(alpha)
    img.save(os.path.join(HERE, name))
    if normal:
        leaf_normal(rgb, alpha).save(os.path.join(HERE, name.replace(".png", "_normal.png")))


def mottle(rgb, alpha, name):
    # Fine light and dark inside each leaf (cells about 3 px and 12 px), so a blade is not one flat grey. Fixed seed per card.
    seed = sum(ord(c) for c in name)
    rng = np.random.default_rng(seed)
    w, h = rgb.size
    fine = np.asarray(Image.fromarray((rng.random((h // 3 + 1, w // 3 + 1)) * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC), dtype=np.float32) / 255.0
    broad = np.asarray(Image.fromarray((rng.random((h // 12 + 1, w // 12 + 1)) * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC), dtype=np.float32) / 255.0
    f = 1.0 + 0.07 * (fine - 0.5) * 2.0 + 0.06 * (broad - 0.5) * 2.0
    a = np.asarray(rgb, dtype=np.float32) * f[..., None]
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def leaf_normal(rgb, alpha, strength=2.2):
    # A leaf card's normal map (OpenGL, +y up the picture): each blade domes up from its edge (the alpha, blurred), and the veins and
    # darker half sink a little (the brightness, high-passed). RGB in 0..255 with 128 flat.
    a = np.asarray(alpha.filter(ImageFilter.GaussianBlur(2.5)), dtype=np.float32) / 255.0
    lum = np.asarray(rgb.convert("L"), dtype=np.float32) / 255.0
    hp = lum - np.asarray(rgb.convert("L").filter(ImageFilter.GaussianBlur(4)), dtype=np.float32) / 255.0
    height = 0.6 * a + 0.8 * hp
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * strength
    gy = (np.roll(height, 1, 0) - np.roll(height, -1, 0)) * 0.5 * strength
    n = np.dstack([-gx, -gy, np.ones_like(gx)])
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return Image.fromarray(((n * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8), "RGB")


def grey(v, warm=0.0):
    v = max(0, min(255, int(v)))
    return (v, int(v * (0.98 + 0.02 * warm)), int(v * (0.92 + 0.06 * (1 - warm))))


def leaf(rd, ad, cx, cy, length, width, angle, shade):
    # A pointed leaf with a darker midrib and a lighter edge.
    pts = []
    n = 10
    for i in range(n + 1):
        t = i / n
        w = math.sin(t * math.pi) ** 0.8 * width * 0.5
        pts.append((t * length, -w))
    for i in range(n, -1, -1):
        t = i / n
        w = math.sin(t * math.pi) ** 0.8 * width * 0.5
        pts.append((t * length, w))
    ca, sa = math.cos(angle), math.sin(angle)
    poly = [(cx + x * ca - y * sa, cy + x * sa + y * ca) for x, y in pts]
    rd.polygon(poly, fill=grey(shade))
    ad.polygon(poly, fill=255)
    half = [(cx + x * ca - y * sa, cy + x * sa + y * ca) for x, y in pts[: n + 1]]
    rd.polygon(half, fill=grey(min(shade * 1.1, 255)))   # the half toward the light, folded along the midrib
    for k in range(1, 6):   # side veins, swept toward the tip
        t = 0.12 + 0.14 * k
        w = math.sin(min(t + 0.1, 0.95) * math.pi) ** 0.8 * width * 0.42
        for side in (-1, 1):
            a0 = (cx + t * length * ca, cy + t * length * sa)
            x1, y1 = (t + 0.13) * length, side * w
            rd.line([a0, (cx + x1 * ca - y1 * sa, cy + x1 * sa + y1 * ca)], fill=grey(shade * 0.82), width=max(1, int(width * 0.025)))
    mid = [(cx + x * ca, cy + x * sa) for x in (0, length)]
    rd.line(mid, fill=grey(shade * 0.72), width=max(1, int(width * 0.06)))
    rd.line(half, fill=grey(min(shade * 1.18, 255)), width=max(1, int(width * 0.05)))   # light upper edge


def palm(name, size, seed):
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(140))
    alpha = Image.new("L", (w, h), 0)
    rd, ad = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)
    my = h * 0.5
    rd.line([(0, my), (w, my)], fill=grey(90), width=int(h * 0.016))
    ad.line([(0, my), (w, my)], fill=255, width=int(h * 0.016))
    for k in range(22):
        t = k / 21.0
        x = w * (0.03 + 0.94 * t)
        length = h * 0.46 * math.sin(math.pi * (0.12 + 0.82 * t)) 
        for side in (-1, 1):
            ex = x + w * 0.05
            ey = my + side * length
            shade = rng.uniform(130, 230)
            rd.line([(x, my), (ex, ey)], fill=grey(shade), width=int(w * 0.016))
            ad.line([(x, my), (ex, ey)], fill=255, width=int(w * 0.016))
    finish(rgb, alpha, name, size, normal=True)


def oak_leaf(rd, ad, cx, cy, length, angle, shade, rng):
    # A white-oak leaf (owner's leaf photos, 2026-10-18): long and narrow, a
    # tapered base, and deep rounded lobes, three or four a side.
    pts_l, pts_r = [], []
    lobes = rng.choice((3, 4))
    n = 60
    for i in range(n + 1):
        t = i / n
        envelope = math.sin(min(t * 1.15, 1.0) * math.pi) ** 0.7
        lobe = 0.22 + 0.78 * abs(math.sin((t * (lobes + 0.5)) * math.pi)) ** 0.6
        half = length * 0.3 * envelope * lobe
        pts_l.append((t * length, -half))
        pts_r.append((t * length, half * (0.9 + 0.2 * rng.random())))
    pts = pts_l + pts_r[::-1]
    ca, sa = math.cos(angle), math.sin(angle)
    poly = [(cx + x * ca - y * sa, cy + x * sa + y * ca) for x, y in pts]
    rd.polygon(poly, fill=grey(shade))
    ad.polygon(poly, fill=255)
    top = [(cx + x * ca - y * sa, cy + x * sa + y * ca) for x, y in pts_l] + [(cx + length * ca, cy + length * sa), (cx, cy)]
    rd.polygon(top, fill=grey(min(shade * 1.1, 255)))   # the half toward the light
    for k in range(lobes):   # a side vein into each lobe
        t = (k + 0.75) / (lobes + 0.5)
        half = length * 0.3 * math.sin(min(t * 1.15, 1.0) * math.pi) ** 0.7 * 0.8
        for side in (-1, 1):
            x1, y1 = (t + 0.06) * length, side * half
            rd.line([(cx + t * length * 0.9 * ca, cy + t * length * 0.9 * sa), (cx + x1 * ca - y1 * sa, cy + x1 * sa + y1 * ca)], fill=grey(shade * 0.82), width=max(1, int(length * 0.012)))
    rd.line([(cx, cy), (cx + length * ca, cy + length * sa)], fill=grey(shade * 0.75), width=max(1, int(length * 0.025)))


def oak(name, size, seed):
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(150))
    alpha = Image.new("L", (w, h), 0)
    rd, ad = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)
    for n in range(70):
        r = rng.random() ** 0.55 * 0.42
        a = rng.uniform(0, math.tau)
        cx, cy = w * (0.5 + r * math.cos(a)), h * (0.5 + r * math.sin(a))
        length = w * rng.uniform(0.22, 0.3)
        angle = rng.uniform(0, math.tau)
        shade = rng.uniform(120, 235) * (1.0 - 0.3 * r)
        oak_leaf(rd, ad, cx - math.cos(angle) * length / 2, cy - math.sin(angle) * length / 2, length, angle, shade, rng)
    finish(rgb, alpha, name, size, normal=True)


def willow(name, size, seed):
    # Weeping willow: long hanging strands from the top edge, hung with narrow
    # pointed leaves angled downward (owner's photos, 2026-10-18).
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(150))
    alpha = Image.new("L", (w, h), 0)
    rd, ad = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)
    for n in range(14):
        x = rng.uniform(0.06, 0.94) * w
        drift = rng.uniform(-0.04, 0.04) * w
        end = h * rng.uniform(0.7, 0.99)
        rd.line([(x, 0), (x + drift, end)], fill=grey(110), width=max(2, int(w * 0.006)))
        ad.line([(x, 0), (x + drift, end)], fill=255, width=max(2, int(w * 0.006)))
        y = rng.uniform(0.0, 0.04) * h
        side = 1
        while y < end - h * 0.02:
            t = y / end
            sx = x + drift * t
            length = w * rng.uniform(0.07, 0.1)
            angle = math.pi / 2 + side * rng.uniform(0.25, 0.55)   # hanging down and out
            width = length * 0.22
            leaf(rd, ad, sx, y, length, width, angle, rng.uniform(130, 235))
            side = -side
            y += h * rng.uniform(0.025, 0.04)
    finish(rgb, alpha, name, size, normal=True)


def rowan(name, size, seed):
    # Rowan: compound leaves, a stalk with six or seven pairs of narrow,
    # pointed leaflets and one at the tip (owner's photos, 2026-10-18).
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(150))
    alpha = Image.new("L", (w, h), 0)
    rd, ad = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)
    for n in range(16):
        r = rng.random() ** 0.6 * 0.3
        a = rng.uniform(0, math.tau)
        cx, cy = w * (0.5 + r * math.cos(a)), h * (0.5 + r * math.sin(a))
        angle = rng.uniform(0, math.tau)
        length = w * rng.uniform(0.38, 0.5)
        x0, y0 = cx - math.cos(angle) * length / 2, cy - math.sin(angle) * length / 2
        ca, sa = math.cos(angle), math.sin(angle)
        # The stalk 0.011 of the card wide (was 0.006, under a texel at a few metres): thinner, the alpha cut lost it and the outer leaflets
        # floated in the sky, not joined to the crown (W5 picture review, 1 Jan 2027).
        rd.line([(x0, y0), (x0 + ca * length, y0 + sa * length)], fill=grey(110), width=max(3, int(w * 0.011)))
        ad.line([(x0, y0), (x0 + ca * length, y0 + sa * length)], fill=255, width=max(3, int(w * 0.011)))
        pairs = rng.choice((6, 7))
        for k in range(pairs):
            t = 0.12 + 0.8 * k / pairs
            px, py = x0 + ca * length * t, y0 + sa * length * t
            ll = length * 0.24
            for side in (-1, 1):
                la = angle + side * 1.05
                leaf(rd, ad, px, py, ll, ll * 0.3, la, rng.uniform(130, 235))
        leaf(rd, ad, x0 + ca * length * 0.92, y0 + sa * length * 0.92, length * 0.22, length * 0.066, angle, rng.uniform(130, 235))
    finish(rgb, alpha, name, size, normal=True)


def birch_bark(name, size, seed):
    # Paper birch (owner's photos, 2026-10-18; redrawn W5, coordinator 1 Jan 2027: real proportions, soft peel edges, no hard black shapes).
    # W5 picture review (1 Jan 2027, w5_7c31b94e): the first redraw lost the white-and-black read at tree distance, so the scars and lenticels are
    # near black again (soft edged, not stencils), with twice as many scars and bolder lenticels.
    # Tiles both ways. Sizes are in real units: one tile is about 0.5 m round a 30 cm trunk and 2 m up it (tree_builder.gd: u 0..2 round, v = height / 2),
    # so a pixel is about 1 mm across and 2 mm up at 512x1024. Chalk white with faint cream and grey mottling; thin lens-shaped lenticels
    # 2-8 cm long; a few curled peel strips, warm underneath with a soft lit lip and a soft shadow; soft grey-brown scar patches with rough,
    # blurred edges. RGB mean matches the painted texture's brightness once the shader's furrow term (A) is applied. Writes <name>_normal.png too.
    rng = random.Random(seed)
    w, h = size[0] * 2, size[1] * 2
    mx, my = w / 0.5, h / 2.0   # pixels per metre across and up

    def layer(fill=0.0):
        return Image.new("F", (w, h), fill)

    def tiled(draw, fn):
        for dx in (-w, 0, w):
            for dy in (-h, 0, h):
                fn(draw, dx, dy)

    def wrap_blur(arr, r):
        big = Image.fromarray((np.clip(np.tile(arr, (3, 3)), 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8))   # blur works on 8-bit pictures only
        out = np.asarray(big.filter(ImageFilter.GaussianBlur(r)), dtype=np.float32) / 255.0
        return out[h:2 * h, w:2 * w]

    nprng = np.random.default_rng(seed)
    def noise(cells_x, cells_y):
        g = nprng.random((cells_y, cells_x)).astype(np.float32)
        g = np.tile(g, (3, 3))
        im = Image.fromarray(g).resize((w * 3, h * 3), Image.BICUBIC)
        return np.asarray(im, dtype=np.float32)[h:2 * h, w:2 * w]

    white = 0.93 + 0.04 * (noise(6, 10) - 0.5) + 0.03 * (noise(24, 60) - 0.5)   # broad and fine mottling, stretched round the trunk
    warm = noise(5, 8)
    furrow = 0.92 + 0.05 * (noise(40, 160) - 0.5)
    dark = np.zeros((h, w), dtype=np.float32)   # how far toward the lenticel and scar colour
    peel = np.zeros((h, w), dtype=np.float32)

    # Scar patches under old branches: wide on top, tapering down, rough edged, then blurred soft.
    scar = layer()
    d = ImageDraw.Draw(scar)
    for n in range(12):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        half = rng.uniform(0.06, 0.14) * mx
        tall = rng.uniform(0.05, 0.11) * my
        pts = [(x - half + 2 * half * k / 10 + rng.uniform(-0.05, 0.05) * half, y + rng.uniform(-0.2, 0.2) * tall) for k in range(11)]
        pts += [(x + half * (1 - 2 * k / 6) * 0.55, y + tall * (0.55 + 0.45 * math.sin(k / 6 * math.pi)) + rng.uniform(-0.2, 0.2) * tall) for k in range(7)]
        v = rng.uniform(0.9, 1.0)
        tiled(d, lambda dd, dx, dy: dd.polygon([(px + dx, py + dy) for px, py in pts], fill=v))
    scar_a = wrap_blur(np.asarray(scar, dtype=np.float32), 0.0025 * mx) * (0.88 + 0.24 * noise(16, 30))
    dark = np.maximum(dark, np.clip(scar_a, 0, 1))

    # Lenticels: thin horizontal lenses, thickest in the middle.
    len_l = layer()
    d = ImageDraw.Draw(len_l)
    for n in range(420):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        length = rng.uniform(0.02, 0.09) * mx
        thick = rng.uniform(0.004, 0.009) * my
        v = rng.uniform(0.75, 1.0)
        pts = [(x + length * k / 8, y - thick * 0.5 * math.sin(math.pi * k / 8) ** 0.7) for k in range(9)]
        pts += [(x + length * k / 8, y + thick * 0.5 * math.sin(math.pi * k / 8) ** 0.7) for k in range(8, -1, -1)]
        tiled(d, lambda dd, dx, dy: dd.polygon([(px + dx, py + dy) for px, py in pts], fill=v))
    len_a = wrap_blur(np.asarray(len_l, dtype=np.float32), 1.2)
    dark = np.maximum(dark, np.clip(len_a, 0, 1))

    # Peel strips: a band of lifted paper, warm underneath, a lit lip on top, a soft shadow below.
    strip = layer()
    d = ImageDraw.Draw(strip)
    for n in range(7):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        length = rng.uniform(0.1, 0.35) * mx
        tall = rng.uniform(0.015, 0.045) * my
        pts = [(x + length * k / 12, y + rng.uniform(-0.15, 0.15) * tall) for k in range(13)]
        pts += [(x + length * k / 12, y + tall * (0.6 + 0.4 * math.sin(math.pi * k / 12)) + rng.uniform(-0.15, 0.15) * tall) for k in range(12, -1, -1)]
        tiled(d, lambda dd, dx, dy: dd.polygon([(px + dx, py + dy) for px, py in pts], fill=1.0))
    peel = np.clip(wrap_blur(np.asarray(strip, dtype=np.float32), 2.0), 0, 1)
    lip = np.clip(peel - np.roll(peel, 4, axis=0), 0, 1)        # the top edge of each strip
    shadow = np.clip(np.roll(peel, 6, axis=0) - peel, 0, 1)      # just below it

    lum = white * (1.0 - 0.86 * dark) * (1.0 - 0.1 * peel)   # the darkest mark about a seventh of the white: near black, as the base card read
    lum = lum * (1.0 - 0.3 * shadow) + 0.12 * lip
    r = lum.copy(); g = lum.copy(); b = lum.copy()
    # Cream warmth in broad patches; the peel underside warm tan; the dark marks grey-brown, not black.
    r += 0.02 * warm; b -= 0.03 * warm
    r += peel * 0.02; g -= peel * 0.05; b -= peel * 0.14
    g -= dark * 0.02; b -= dark * 0.05
    rgb = np.dstack([r, g, b])
    rgb *= 0.816 / max(float(rgb.mean()), 1e-4)
    furrow = furrow * (1.0 - 0.6 * dark) * (1.0 - 0.25 * shadow) + 0.05 * lip
    furrow = np.clip(furrow, 0.05, 1.0)
    img = np.dstack([np.clip(rgb, 0, 1), furrow])
    out = Image.fromarray((img * 255 + 0.5).astype(np.uint8), "RGBA").resize(size, Image.LANCZOS)
    out.save(os.path.join(HERE, name))
    # The normal map: the furrow term as height (lenticels and scars sink, peel lips stand up), wrapped at the edges.
    height = furrow + 0.3 * peel
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * 6.0
    gy = (np.roll(height, 1, 0) - np.roll(height, -1, 0)) * 0.5 * 6.0
    n = np.dstack([-gx, -gy, np.ones_like(gx)])
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    nm = np.dstack([n * 0.5 + 0.5, np.full_like(gx, 0.9)])
    Image.fromarray((nm * 255 + 0.5).astype(np.uint8), "RGBA").resize(size, Image.LANCZOS).save(os.path.join(HERE, name.replace(".png", "_normal.png")))


def twig_birch(name, size, seed):
    # A curtain of fine birch twigs hanging from the top edge, for bare winter
    # crowns: thin dark lines, branching and drooping; light neutral values so
    # the shader tint gives the twig color.
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(140))
    alpha = Image.new("L", (w, h), 0)
    rd, ad = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)

    def twig(x, y, ang, length, width, depth):
        steps = 6
        for s in range(steps):
            nx = x + math.sin(ang) * length / steps
            ny = y + math.cos(ang) * length / steps
            shade = rng.uniform(110, 170)
            rd.line([(x, y), (nx, ny)], fill=grey(shade), width=max(1, int(width)))
            ad.line([(x, y), (nx, ny)], fill=255, width=max(1, int(width)))
            x, y = nx, ny
            ang += rng.uniform(-0.12, 0.12) - ang * 0.08   # bend toward hanging straight down
            width *= 0.9
            if depth > 0 and rng.random() < 0.45:
                twig(x, y, ang + rng.choice((-1, 1)) * rng.uniform(0.3, 0.7), length * rng.uniform(0.35, 0.6), width * 0.8, depth - 1)

    for n in range(10):
        x0 = rng.uniform(0.05, 0.95) * w
        twig(x0, 0, rng.uniform(-0.35, 0.35), h * rng.uniform(0.6, 0.98), w * 0.008, 2)
    finish(rgb, alpha, name, size, normal=True)


def witness_leaf(rd, ad, md, cx, cy, length, width, angle, shade, rng, mid=0.06, side_w=0.04, pairs=4):
    # Witness tree (owner, 2026-10-18; Dave's picture 25 Nov 2026, art/references/witness_tree_dave_2026-11-25.jpg):
    # an oval, finely toothed leaf whose veins are barely seen by day and glow at night as a clear feather: one
    # midrib and four pairs of thin side veins on a big dark blade (numbers from tools/score_witness_night.py). The albedo vein is only a
    # shade paler than the blade; md (leaf_witness_veins.png) is the glow: 255 on a thin core at the centre of a
    # vein line, 150 over the rest of the line (violet, not white), and a faint 5 over the blade inside a dark rim, so at
    # night each leaf still reads as a broad dark shape round its veins, not only a skeleton (Lane A, 25 Nov 2026).
    # Each leaf covers the mask under it, so a leaf in front hides the veins of the leaves behind.
    ca, sa = math.cos(angle), math.sin(angle)
    def at(x, y):
        return (cx + x * ca - y * sa, cy + x * sa + y * ca)
    n = 24
    pts = []
    for i in range(n + 1):
        t = i / n
        w = math.sin(t * math.pi) ** 0.7 * width * 0.5 * (1.06 if i % 2 else 0.97)
        pts.append(at(t * length, -w))
    for i in range(n, -1, -1):
        t = i / n
        w = math.sin(t * math.pi) ** 0.7 * width * 0.5 * (1.06 if i % 2 else 0.97)
        pts.append(at(t * length, w))
    rd.polygon(pts, fill=grey(shade))
    ad.polygon(pts, fill=255)
    md.polygon(pts, fill=5, outline=0, width=max(1, int(width * 0.05)))   # a dark rim parts it from the leaves behind
    vein = (int(min(255, shade * 1.06)), int(min(255, shade * 1.02)), int(min(255, shade * 1.08)))   # a shade paler: barely seen by day
    lines = [(at(length * 0.04, 0), at(length * 0.88, 0), mid)]
    step = 0.68 / pairs
    for k in range(1, pairs + 1):   # side veins swept toward the tip, thin lines on a big dark blade (scored against Dave's picture)
        x = length * (0.06 + step * k)
        w = math.sin(min(0.95, x / length + 0.12) * math.pi) ** 0.7 * width * 0.38
        for side in (-1, 1):
            lines.append((at(x - length * 0.02, 0), at(x + length * 0.18, side * w), side_w))
    for a, b, frac in lines:
        rd.line([a, b], fill=vein, width=max(1, int(width * frac)))
    for a, b, frac in lines:   # the glow: the violet line, then a thin bright core
        md.line([a, b], fill=150, width=max(1, int(width * frac * 1.4)))
    for a, b, frac in lines:
        md.line([a, b], fill=255, width=max(SS, int(width * frac * 0.5)))   # wide enough to stay near white after the shrink to 256


def witness(name, size, seed, leaves=4, span=(0.52, 0.58), mid=0.05, side_w=0.022, pairs=4):
    # A spray of a few big leaves fanning out from the card's centre, with dark gaps between them (scored against
    # Dave's picture by tools/score_witness_night.py, 26 Nov 2026: 48 small leaves per card made the crown one
    # lit mesh, about twice as many leaves across the crown and twice the lit share of the picture).
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(150))
    alpha = Image.new("L", (w, h), 0)
    mask = Image.new("L", (w, h), 0)
    rd, ad, md = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha), ImageDraw.Draw(mask)
    turn = math.pi / 4   # toward the corners, where a long leaf has room
    for n in range(leaves):
        angle = turn + math.tau * n / leaves + rng.uniform(-0.15, 0.15)
        start = w * rng.uniform(0.02, 0.06)
        cx, cy = w * 0.5 + math.cos(angle) * start, h * 0.5 + math.sin(angle) * start
        length = w * rng.uniform(*span)
        width = length * rng.uniform(0.5, 0.58)
        shade = rng.uniform(150, 240)
        witness_leaf(rd, ad, md, cx, cy, length, width, angle, shade, rng, mid, side_w, pairs)
    finish(rgb, alpha, name, size)
    mask.resize(size, Image.LANCZOS).save(os.path.join(HERE, name.replace(".png", "_veins.png")))


if __name__ == "__main__":
    # leaf_maple is a photo card (tools/pack_tree_leaves.py); leaf_broad and leaf_conifer are the older painted cards (W5 round 3).
    oak("leaf_oak.png", (512, 512), 13)
    print("wrote tree textures to", HERE)
