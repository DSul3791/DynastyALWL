#!/usr/bin/env python3
"""World looks W5 (WORLD_LOOKS_PLAN.md 4.3 T1): builds the tree bark textures from CC0 photo sets (listed in assets/trees/CREDITS_TREES.csv).

Run: python3 tools/pack_tree_bark.py <folder with one sub-folder per set: color.jpg, normal.jpg, rough.jpg>   (needs numpy and Pillow)
The sets were downloaded by a Lane A job (the cloud proxy blocks the sites); copies: /mnt/project-files/world-looks/w5/candidates/.
Writes into assets/trees/, same names as the painted stand-ins they replace (Dave 31 Dec 2026, Q2 "yes"):
  <name>.png         512x1024 RGBA: RGB mostly neutral light grey (flora_view.gd BARK_SHADER tints it per species), same average brightness as the
                     painted texture; A the furrow map (dark furrows, light ridges), which the shader already reads.
  <name>_normal.png  512x1024 RGBA: RGB the photo's OpenGL normal, A its roughness.
The square photo is laid twice up the 1:2 tile (tree_builder.gd wraps u twice round a trunk and v once per 2 m).
"""
import os
import sys
import numpy as np
from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
TREES = os.path.join(HERE, "..", "assets", "trees")
# texture name: (photo set, the painted texture's average RGB, its furrow mean and spread)
PICKS = {
    "bark": ("Bark001", 0.652, 0.553, 0.15),          # rough furrowed plates: oak, maple, most hardwoods
    "bark_pine": ("Bark004", 0.652, 0.553, 0.22),     # scaly plates: pines and other softwoods (coordinator 1 Jan 2027: pine and oak must not share one bark); plates are small, so a wider furrow spread (W5 picture review: flat at tree distance)
    # bark_smooth (Bark010) was tried and left out: W5 round 3 picture review, flatter than the painted bark on beech and rowan.
}
SATURATION = 0.2   # a trace of the photo's own hue; the rest comes from the species tint


def load(path, mode):
    return np.asarray(Image.open(path).convert(mode), dtype=np.float32) / 255.0


def tile_512x1024(arr):
    im = Image.fromarray((np.clip(arr, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)).resize((512, 512), Image.LANCZOS)
    both = Image.new(im.mode, (512, 1024))
    both.paste(im, (0, 0))
    both.paste(im, (0, 512))
    return both


def build(src, name, rgb_mean, furrow_mean, furrow_std):
    col = load(os.path.join(src, "color.jpg"), "RGB")
    nor = load(os.path.join(src, "normal.jpg"), "RGB")
    rough = load(os.path.join(src, "rough.jpg"), "L")
    lum = col @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
    grey = lum[..., None] + (col - lum[..., None]) * SATURATION
    # The darkest tail lifted softly: near-black pinholes at plate edges read as black dots once tinted and furrow-shaded (Bark010 on the sheet).
    floor = np.percentile(lum, 3.0)
    grey *= (np.where(lum < floor, floor - (floor - lum) * 0.35, lum) / np.maximum(lum, 1e-4))[..., None]
    grey *= rgb_mean / max(float(grey.mean()), 1e-4)
    blur = np.asarray(Image.fromarray((lum * 255.0).astype(np.uint8)).filter(ImageFilter.GaussianBlur(24)), dtype=np.float32) / 255.0
    z = (lum - blur - (lum - blur).mean()) / max(float((lum - blur).std()), 1e-4)
    furrow = np.clip(furrow_mean + np.tanh(z / 2.0) * 2.0 * furrow_std, 0.03, 1.0)   # soft clip: no run of furrow pixels pinned at 0
    tile_512x1024(np.dstack([np.clip(grey, 0.0, 1.0), furrow])).save(os.path.join(TREES, name + ".png"), optimize=True)
    tile_512x1024(np.dstack([nor, rough])).save(os.path.join(TREES, name + "_normal.png"), optimize=True)
    print("%-12s from %s: rgb mean %.3f, furrow mean %.3f" % (name, os.path.basename(src), float(grey.mean()), float(furrow.mean())))


if __name__ == "__main__":
    root = sys.argv[1]
    for name, (folder, rgb_mean, furrow_mean, furrow_std) in PICKS.items():
        build(os.path.join(root, folder), name, rgb_mean, furrow_mean, furrow_std)
