"""Paints the tree textures (hand-painted style, made in code).

Run: python3 assets/trees/make_tree_textures.py
Writes leaf_broad.png, leaf_conifer.png, leaf_palm.png, bark.png, bark_birch.png
twig_birch.png, leaf_oak.png, bark_smooth.png, leaf_willow.png, leaf_rowan.png, leaf_maple.png, leaf_witness.png and its glow mask leaf_witness_veins.png next to this file.
Foliage and bark are painted in light neutral values; the tree shader multiplies
them by a per-tree color (autumn leaf color, species green, bark brown).
Replace with real hand-painted art under the same names and sizes any time.
"""
import math
import os
import random
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
SS = 4


def finish(rgb, alpha, name, size, wrap=False):
    rgb = rgb.resize(size, Image.LANCZOS)
    alpha = alpha.resize(size, Image.LANCZOS)
    img = rgb.convert("RGBA")
    img.putalpha(alpha)
    img.save(os.path.join(HERE, name))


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
    mid = [(cx + x * ca, cy + x * sa) for x in (0, length)]
    rd.line(mid, fill=grey(shade * 0.72), width=max(1, int(width * 0.06)))
    # light upper half
    half = [(cx + x * ca - y * sa, cy + x * sa + y * ca) for x, y in pts[: n + 1]]
    rd.line(half, fill=grey(min(shade * 1.18, 255)), width=max(1, int(width * 0.05)))


def broad(name, size, seed):
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(150))
    alpha = Image.new("L", (w, h), 0)
    rd, ad = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)
    for n in range(300):
        # Denser toward the middle so the card reads as a leafy clump.
        r = rng.random() ** 0.55 * 0.46
        a = rng.uniform(0, math.tau)
        cx, cy = w * (0.5 + r * math.cos(a)), h * (0.5 + r * math.sin(a))
        length = w * rng.uniform(0.11, 0.18)
        width = length * rng.uniform(0.42, 0.6)
        angle = rng.uniform(0, math.tau)
        shade = rng.uniform(120, 235) * (1.0 - 0.3 * r)
        leaf(rd, ad, cx - math.cos(angle) * length / 2, cy - math.sin(angle) * length / 2, length, width, angle, shade)
    finish(rgb, alpha, name, size)


def conifer(name, size, seed):
    # A fir bough: a stem across the card with layered needle fronds.
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(140))
    alpha = Image.new("L", (w, h), 0)
    rd, ad = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)
    stem_y = h * 0.5
    for side in (-1, 1):
        for k in range(36):
            t = k / 35.0
            x = w * (0.04 + 0.92 * t)
            length = h * 0.5 * (1.0 - 0.55 * abs(t - 0.5) * 2.0) * rng.uniform(0.8, 1.05)
            for j in range(4):
                spread = 0.55 + 0.25 * j
                ang = side * (math.pi / 2 - spread * 0.5 + rng.uniform(-0.1, 0.1)) 
                ex = x + math.sin(ang) * length * 0.35 * (j + 1) * 0.5
                ey = stem_y + side * length * (0.45 + 0.18 * j) * math.cos(0.3)
                shade = rng.uniform(110, 225) * (0.75 + 0.25 * (1 - abs(side) * 0.3))
                rd.line([(x, stem_y), (ex, ey)], fill=grey(shade), width=int(w * 0.026))
                ad.line([(x, stem_y), (ex, ey)], fill=255, width=int(w * 0.026))
    rd.line([(0, stem_y), (w, stem_y)], fill=grey(90), width=int(h * 0.012))
    ad.line([(0, stem_y), (w, stem_y)], fill=255, width=int(h * 0.012))
    finish(rgb, alpha, name, size)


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
    finish(rgb, alpha, name, size)


def bark(name, size, seed):
    # Vertical bark ridges; fully opaque; tiles vertically (ridges wrap).
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(150))
    d = ImageDraw.Draw(rgb)
    for n in range(46):
        x = rng.uniform(0, w)
        y0 = rng.uniform(0, h)
        length = rng.uniform(0.2, 0.7) * h
        width = rng.uniform(0.012, 0.04) * w
        shade = rng.uniform(115, 190)
        for dx in (-w, 0, w):
            for dy in (-h, 0, h):
                x0 = x + dx + math.sin(y0 * 0.01) * 6
                d.line([(x0, y0 + dy), (x0 + rng.uniform(-6, 6), y0 + dy + length)], fill=grey(shade), width=int(width))
    alpha = Image.new("L", (w, h), 255)
    finish(rgb, alpha, name, size)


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
    finish(rgb, alpha, name, size)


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
    finish(rgb, alpha, name, size)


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
    finish(rgb, alpha, name, size)


def maple_leaf(rd, ad, cx, cy, size, angle, shade):
    # A sugar maple leaf: five pointed lobes on a broad palm, the stalk at the bottom.
    pts = []
    n = 120
    for i in range(n):
        t = i / n * math.tau
        # Lobe tips at -90 (top), -90 +/- 60 and -90 +/- 120 degrees; a notch at the stalk.
        rel = (t + math.pi / 2) % math.tau
        if rel > math.pi:
            rel -= math.tau
        lobe = abs(math.cos(rel * 2.5))
        r = size * (0.6 + 0.4 * lobe ** 2)
        if abs(rel) > 2.3:
            r = size * 0.3
        pts.append((r * math.cos(t), r * math.sin(t)))
    ca, sa = math.cos(angle), math.sin(angle)
    poly = [(cx + x * ca - y * sa, cy + x * sa + y * ca) for x, y in pts]
    rd.polygon(poly, fill=grey(shade))
    ad.polygon(poly, fill=255)
    for k in (-2, -1, 0, 1, 2):
        a = -math.pi / 2 + k * math.pi / 3 + angle
        rd.line([(cx, cy), (cx + math.cos(a) * size * 0.8, cy + math.sin(a) * size * 0.8)], fill=grey(shade * 0.75), width=2)


def maple(name, size, seed):
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(150))
    alpha = Image.new("L", (w, h), 0)
    rd, ad = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)
    for n in range(80):
        r = rng.random() ** 0.55 * 0.42
        a = rng.uniform(0, math.tau)
        cx, cy = w * (0.5 + r * math.cos(a)), h * (0.5 + r * math.sin(a))
        shade = rng.uniform(120, 235) * (1.0 - 0.3 * r)
        maple_leaf(rd, ad, cx, cy, w * rng.uniform(0.08, 0.12), rng.uniform(-0.8, 0.8), shade)
    finish(rgb, alpha, name, size)


def smooth_bark(name, size, seed):
    # Beech: smooth, pale elephant-gray bark with soft mottling and a few faint
    # horizontal wrinkles; fully opaque, tiles both ways.
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(196))
    d = ImageDraw.Draw(rgb)
    for n in range(90):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        rx, ry = rng.uniform(0.05, 0.22) * w, rng.uniform(0.02, 0.07) * h
        shade = rng.uniform(165, 220)
        for dx in (-w, 0, w):
            for dy in (-h, 0, h):
                d.ellipse([x + dx - rx, y + dy - ry, x + dx + rx, y + dy + ry], fill=grey(shade))
    for n in range(30):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        length = rng.uniform(0.05, 0.18) * w
        for dx in (-w, 0, w):
            for dy in (-h, 0, h):
                d.line([(x + dx, y + dy), (x + dx + length, y + dy + rng.uniform(-2, 2))], fill=grey(rng.uniform(140, 170)), width=2)
    alpha = Image.new("L", (w, h), 255)
    finish(rgb, alpha, name, size)


def birch_bark(name, size, seed):
    # Paper birch: chalk-white bark ringed with thin dark lenticel dashes, and
    # black wedge-shaped patches below old branch scars; fully opaque, tiles
    # both ways (owner's photos, 2026-10-18).
    rng = random.Random(seed)
    w, h = size[0] * SS, size[1] * SS
    rgb = Image.new("RGB", (w, h), grey(236, 1.0))
    d = ImageDraw.Draw(rgb)

    def tiled(draw_fn):
        for dx in (-w, 0, w):
            for dy in (-h, 0, h):
                draw_fn(dx, dy)

    # Faint cream and gray mottling, so the white is not flat.
    for n in range(70):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        rx, ry = rng.uniform(0.05, 0.2) * w, rng.uniform(0.01, 0.04) * h
        shade = rng.uniform(205, 248)
        tiled(lambda dx, dy: d.ellipse([x + dx - rx, y + dy - ry, x + dx + rx, y + dy + ry], fill=grey(shade, 1.0)))
    # Lenticels: thin horizontal dashes running around the trunk.
    for n in range(100):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        length = rng.uniform(0.04, 0.22) * w
        thick = max(2, int(rng.uniform(0.004, 0.011) * h))
        shade = rng.uniform(40, 110)
        tiled(lambda dx, dy: d.line([(x + dx, y + dy), (x + dx + length, y + dy + rng.uniform(-3, 3))], fill=grey(shade), width=thick))
    # Black patches: wide on top, tapering down, rough edged.
    for n in range(9):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        half = rng.uniform(0.07, 0.2) * w
        tall = rng.uniform(0.04, 0.1) * h
        pts = []
        for k in range(9):
            t = k / 8.0
            pts.append((x - half + 2 * half * t, y + rng.uniform(-0.15, 0.15) * tall))
        for k in range(6):
            t = k / 5.0
            pts.append((x + half * (1 - 2 * t) * 0.6, y + tall * (0.6 + 0.4 * math.sin(t * math.pi)) + rng.uniform(-0.2, 0.2) * tall))
        shade = rng.uniform(25, 55)
        tiled(lambda dx, dy: d.polygon([(px + dx, py + dy) for px, py in pts], fill=grey(shade)))
    alpha = Image.new("L", (w, h), 255)
    finish(rgb, alpha, name, size)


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
    finish(rgb, alpha, name, size)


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
    broad("leaf_broad.png", (256, 256), 11)
    conifer("leaf_conifer.png", (256, 128), 5)
    palm("leaf_palm.png", (256, 128), 3)
    bark("bark.png", (128, 256), 2)
    birch_bark("bark_birch.png", (128, 256), 7)
    twig_birch("twig_birch.png", (256, 256), 9)
    oak("leaf_oak.png", (256, 256), 13)
    smooth_bark("bark_smooth.png", (128, 256), 17)
    willow("leaf_willow.png", (256, 256), 19)
    rowan("leaf_rowan.png", (256, 256), 23)
    maple("leaf_maple.png", (256, 256), 29)
    witness("leaf_witness.png", (256, 256), 31)
    print("wrote tree textures to", HERE)
