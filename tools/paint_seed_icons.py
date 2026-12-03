#!/usr/bin/env python3
"""Paint every tree and plant seed its own icon (Dave 3 Dec 2026: "no more blocks for everything"; before this every seed borrowed
the one seed pile). Each icon is the same layout as the grain seeds (tools/paint_item_icons.py): the seed itself at the front left, drawn
as what it is (tiny seeds, apple pips, cherry stones, nuts, cones, maple keys, pods, fluff), and what it comes from behind it on the
right: the crop's own yield icon (crops.json), the tree's fruit or nut, or for a timber tree its log. The thing behind is the item's
existing icon, so the seed always matches the plant's art; run after those are painted or baked.

    python3 tools/paint_seed_icons.py [--out assets/ui/item_icons] [--only id,id] [--sheet sheet.png]
"""
import argparse
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageEnhance

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from paint_basic_icons import rot_x, rot_y, rot_z   # noqa: E402  (the shared rig)
from paint_item_icons import GRAINS, VEG, blob   # noqa: E402
from paint_structure_icons import moved, render, shade   # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONS = os.path.join(ROOT, "assets", "ui", "item_icons")
CROPS = os.path.join(ROOT, "data", "items", "crops.json")
LOOKS = json.load(open(os.path.join(ROOT, "data", "items", "looks.json")))["items"]
SIZE = 128
SEED_VIEW = rot_y(math.radians(30.0))

# What each seed looks like: (shape, colour). Shapes are drawn by seed_heap below.
TINY = ("tiny", (128, 94, 58))          # most herb and flower seed: a heap of tiny dark seeds
PIP = ("pip", (86, 52, 28))            # apple, pear, quince, medlar, citrus pips
STONE = ("stone", (196, 160, 116))     # cherry, plum, damson, olive, date, mango stones
FLUFF = ("fluff", (236, 232, 220))     # willow, cattail, cotton grass, dandelion: seed on white down
SPORE = ("spore", (120, 112, 62))      # moss spores: a fine green-brown dust

# Trees and shrubs (not crops): seed id -> (shape, colour, the icon behind). Shapes beyond the five above: nut, cone, key, pod, propagule.
TREES = {
    "oak_seed": (("nut", (150, 108, 52)), "log_oak"),
    "beech_seed": (("nut", (122, 82, 50)), "log_beech"),
    "sweet_chestnut_seed": (("nut", (112, 62, 34)), "chestnuts"),
    "walnut_seed": (("nut", (156, 120, 78)), "walnuts"),
    "coconut_palm_seed": (("nut", (120, 84, 50)), "coconuts"),
    "pine_cones": (("cone", (126, 88, 52)), "log_scots_pine"),
    "spruce_cones": (("cone", (140, 98, 58)), "log_spruce"),
    "fir_cones": (("cone", (110, 84, 64)), "everember_needles"),
    "alder_cones": (("cone", (84, 58, 40)), "log_birch"),
    "wardpine_seed": (("cone", (96, 104, 120)), "wardpine_wood"),
    "everember_seed": (("cone", (150, 60, 40)), "everember_needles"),
    "maple_keys": (("key", (186, 150, 84)), "log_maple"),
    "acacia_pods": (("pod", (120, 86, 50)), None),
    "hardwood_seeds": (("pod", (110, 64, 40)), "log_tropical_hardwood"),
    "mangrove_propagules": (("propagule", (96, 120, 56)), None),
    "birch_seeds": (("tiny", (150, 122, 84)), "birch_bark"),
    "willow_seeds": (FLUFF, "willow_bark"),
    "rowan_seed": (TINY, "rowan_berries"),
    "mirrorbark_seed": (TINY, "mirrorbark_bark"),
    "hearthwood_seed": (("nut", (160, 72, 36)), "hearthwood_logs"),
    "witness_tree_seed": (("nut", (180, 170, 140)), "witness_leaves"),
    "apple_early_seed": (PIP, "apple_early"), "apple_summer_seed": (PIP, "apple_summer"), "apple_autumn_seed": (PIP, "apple_autumn"),
    "apple_keeping_seed": (PIP, "apple_keeping"), "apple_cooking_seed": (PIP, "apple_cooking"),
    "wild_apple_seed": (PIP, "crab_apples"), "wild_apple_sweet_seed": (PIP, "wild_apples"),
    "pear_summer_seed": (PIP, "pear_summer"), "pear_autumn_seed": (PIP, "pear_autumn"), "pear_winter_seed": (PIP, "pear_winter"),
    "wild_pear_seed": (PIP, "wild_pears"), "quince_seed": (PIP, "quince"), "medlar_seed": (PIP, "medlar"),
    "pomegranate_seed": (("pip", (190, 40, 60)), "pomegranates"), "fig_seed": (TINY, "figs"),
    "wild_cherry_seed": (STONE, "cherries"), "sour_cherry_seed": (STONE, "sour_cherries"), "plum_seed": (STONE, "plums"),
    "damson_seed": (STONE, "damsons"), "olive_seed": (STONE, "olives"), "date_palm_seed": (("stone", (150, 110, 70)), "dates"),
}

# Crop seeds whose kind of seed is not a plain heap of tiny seeds, or whose crop yields nothing with an icon.
CROP_SHAPES = {
    "cattail_seed": FLUFF, "cotton_grass_seed": FLUFF, "dandelion_seed": FLUFF, "moss_hummock_seed": SPORE,
    "blackthorn_seed": STONE, "sea_buckthorn_seed": STONE, "hawthorn_seed": STONE, "elder_seed": TINY,
    "wild_rose_seed": ("pip", (176, 120, 60)), "prickly_pear_seed": ("pip", (60, 46, 30)), "wild_banana_seed": ("pip", (30, 26, 22)),
}
CROP_BEHIND = {"cattail_seed": "reed_stems"}   # no yield icon of its own: the nearest plant
OWN = ("hazelnuts", "henbane_seeds", "stillwater_seeds")   # crop seeds with icons of their own from the other painters: left alone


def _heap(n, radius, height, part, seed):
    """n copies of part() piled in a low mound at the origin."""
    rng = np.random.default_rng(seed)
    faces = []

    for k in range(n):
        a, r = rng.uniform(0, 2 * math.pi), radius * math.sqrt(rng.uniform(0, 1))
        y = height * (1.0 - r / radius) + rng.uniform(0, height * 0.15)
        faces += moved(part(k), turn=rot_y(rng.uniform(0, math.pi)) @ rot_z(rng.uniform(-0.3, 0.3)), shift=(r * math.cos(a), y, r * math.sin(a)))
    return faces


def seed_heap(shape, colour, seed):
    """The seed itself, at its own size relative to a heap, so a pip, a stone and a cone read apart at 23 px."""
    tint = lambda k: shade(colour, 0.88 + 0.2 * ((k * 37) % 11) / 10.0)

    if shape == "tiny":
        return _heap(45, 0.55, 0.3, lambda k: blob((0, 0, 0), (0.07, 0.05, 0.06), tint(k), seed=seed + k, seg=5, rings=3), seed)
    if shape == "spore":
        return _heap(90, 0.6, 0.22, lambda k: blob((0, 0, 0), (0.035, 0.03, 0.035), tint(k), seed=seed + k, seg=4, rings=3, rough=0.2), seed)
    if shape == "pip":
        return _heap(18, 0.5, 0.2, lambda k: blob((0, 0, 0), (0.13, 0.05, 0.075), tint(k), seed=seed + k, seg=8, rings=4, rough=0.04), seed)
    if shape == "stone":
        return _heap(9, 0.5, 0.22, lambda k: blob((0, 0, 0), (0.15, 0.11, 0.12), tint(k), seed=seed + k, seg=8, rings=5, rough=0.12), seed)
    if shape == "nut":
        def nut(k):
            body = blob((0, 0, 0), (0.2, 0.17, 0.17), tint(k), seed=seed + k, seg=9, rings=5, rough=0.05)
            return body + blob((-0.15, 0.0, 0.0), (0.08, 0.13, 0.13), shade(colour, 0.65), seed=seed + k, seg=7, rings=4, rough=0.1)   # the cap or scar
        return _heap(5, 0.45, 0.25, nut, seed)
    if shape == "cone":
        def cone(k):
            faces = blob((0, 0, 0), (0.34, 0.12, 0.12), shade(colour, 0.8), seed=seed + k, seg=8, rings=5)
            for ring in range(6):   # rows of scales standing out from the core
                x = -0.28 + 0.11 * ring
                r = 0.13 * math.sin(math.pi * (ring + 0.7) / 6.6)
                for s in range(6):
                    a = 2 * math.pi * s / 6 + 0.5 * ring
                    faces += blob((x, r * math.cos(a), r * math.sin(a)), (0.06, 0.045, 0.06), tint(ring * 6 + s), seed=seed + ring * 6 + s, seg=5, rings=3)
            return faces
        return _heap(3, 0.35, 0.18, cone, seed)
    if shape == "key":
        def key(k):   # a maple key: two seeds joined, each with a thin wing swept out
            faces = []
            for side in (-1.0, 1.0):
                faces += blob((0.0, 0.0, 0.08 * side), (0.08, 0.06, 0.07), shade(colour, 0.8), seed=seed + k, seg=6, rings=4)
                faces += moved(blob((0, 0, 0), (0.3, 0.012, 0.1), tint(k), seed=seed + k, seg=8, rings=3, rough=0.02),
                               turn=rot_y(side * 0.5), shift=(0.24, 0.0, 0.2 * side))
            return faces
        return _heap(4, 0.4, 0.14, key, seed)
    if shape == "pod":
        return _heap(4, 0.4, 0.15, lambda k: moved(blob((0, 0, 0), (0.5, 0.05, 0.13), tint(k), seed=seed + k, seg=10, rings=4, rough=0.05),
                                                  turn=rot_y(0.3 * k)), seed)
    if shape == "propagule":
        return _heap(4, 0.35, 0.12, lambda k: blob((0, 0, 0), (0.6, 0.06, 0.06), tint(k), seed=seed + k, seg=8, rings=5, rough=0.03), seed)
    if shape == "fluff":
        def tuft(k):   # a dark seed in a ball of white down
            return blob((0, 0, 0), (0.035, 0.03, 0.035), (70, 56, 40), seed=seed + k, seg=4, rings=3) + \
                blob((0, 0.05, 0), (0.14, 0.11, 0.14), tint(k), seed=seed + k, seg=7, rings=4, rough=0.25)
        return _heap(14, 0.5, 0.22, tuft, seed)
    raise KeyError(shape)


def _behind(folder, item_id):
    path = os.path.join(folder, (item_id or "") + ".png")
    return Image.open(path).convert("RGBA") if item_id and os.path.exists(path) else None


def compose(pile, back):
    """The plant's icon at 74 % in the back right, a little darker, and the seed heap at 66 % in the front left over it (alone, full size)."""
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))

    if back is None:
        canvas.alpha_composite(pile)
        return canvas

    side = int(SIZE * 0.74)
    behind = ImageEnhance.Brightness(back.resize((side, side), Image.LANCZOS)).enhance(0.86)
    canvas.alpha_composite(behind, (SIZE - side, 0))
    small = int(SIZE * 0.66)
    canvas.alpha_composite(pile.resize((small, small), Image.LANCZOS), (0, SIZE - small))
    return canvas


def plan(folder):
    """item -> ((shape, colour), the icon id behind it or None): the trees above, and every crop seed in crops.json."""
    crops = json.load(open(CROPS))["crops"]
    out = dict(TREES)

    for crop in crops.values():
        if not isinstance(crop, dict) or not crop.get("seed") or crop["seed"] in out or crop["seed"] in GRAINS or crop["seed"] in VEG or crop["seed"] in OWN:   # grains and vegetables: paint_item_icons
            continue

        seed = crop["seed"]
        yields = [y[0] for y in crop.get("yields", []) if os.path.exists(os.path.join(folder, y[0] + ".png"))]
        yields.sort(key=lambda y: LOOKS.get(y, {}).get("shape") == "bottle")   # the plant, not a drink made from it
        out[seed] = (CROP_SHAPES.get(seed, TINY), CROP_BEHIND.get(seed, yields[0] if yields else None))
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=ICONS)
    parser.add_argument("--only", default="")
    parser.add_argument("--sheet", default="")
    args = parser.parse_args()
    only = set(filter(None, args.only.split(",")))
    done = []

    for item, ((shape, colour), back) in plan(ICONS).items():
        if only and item not in only:
            continue

        pile = render(seed_heap(shape, colour, len(item)), SEED_VIEW, colour_jitter=0.03, seed=len(item))
        icon = compose(pile, _behind(ICONS, back))
        icon.save(os.path.join(args.out, item + ".png"))
        done.append(icon)
        print("painted", item, "behind:", back)

    if args.sheet and done:
        cols = 10
        sheet = Image.new("RGBA", (SIZE * cols, SIZE * ((len(done) + cols - 1) // cols)), (0x2A, 0x1F, 0x16, 255))

        for k, icon in enumerate(done):
            sheet.alpha_composite(icon, ((k % cols) * SIZE, (k // cols) * SIZE))
        sheet.save(args.sheet)


if __name__ == "__main__":
    main()
