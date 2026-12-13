#!/usr/bin/env python3
"""The parts of a grey player body that the skin colour must not tint, as a mask, and the grey its skin is painted in.

Dave 6 Dec 2026 (R-CHAR-STYLES): "make them all gray so we can set their colors". The Meshy culture bodies are painted light grey with beige undergarments
in the same base-colour texture. The game tints the body by skin colour / painted grey (dynasty_body.gd skin_tint), so the undergarments, eyes and anything
else not painted in the skin's grey are marked here (white in the mask) and drawn untinted (dynasty_body.gd dress, the material's detail layer).
The skin is the texture's median colour (most of a body is skin); a pixel more than DIST from it is not skin. A 5 px median filter drops JPEG specks.

It also writes <out_mask>'s "_cloth" twin (QA #55, the loincloth colour): the mask opened by OPEN px, which drops the small eyes and keeps the cloth patches.

Usage: python3 -I tools/character/untint_mask.py <body.glb> <out_mask_untinted.png> [dist]
dist (default DIST); FAR and DIST_OF below pick the rule for the bodies that need another one.
Prints the body_models.gd "painted_skin" line.
"""
import io
import os
import json
import struct
import sys

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

DIST = 0.07
OPEN = 15
CLOTH_MIN = 0.002      # a cloth patch is at least this share of the painted texture
# Judged body by body (12 Dec 2026, simulated tint pictures of all 28 culture bodies):
FAR = {"elf_f_lithe", "elf_f_athletic", "elf_n_slender", "dwa_m_broad", "dwa_n_compact", "dwa_n_stocky", "dwa_f_sturdy", "orc_m_lean",
       "orc_n_strong", "gob_n_stout"}
DIST_OF = {"dwa_m_broad": 0.03, "dwa_n_compact": 0.03, "dwa_n_stocky": 0.03}


def base_colour(path):
    data = open(path, "rb").read()
    json_len = struct.unpack("<I", data[12:16])[0]
    doc = json.loads(data[20:20 + json_len])
    at = 20 + json_len
    bin_len = struct.unpack("<I", data[at:at + 4])[0]
    blob = data[at + 8:at + 8 + bin_len]
    tex = doc["materials"][0]["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    view = doc["bufferViews"][doc["images"][doc["textures"][tex]["source"]]["bufferView"]]
    start = view.get("byteOffset", 0)
    return Image.open(io.BytesIO(blob[start:start + view["byteLength"]])).convert("RGB")


def main():
    img = np.asarray(base_colour(sys.argv[1])).astype(np.float32) / 255.0
    used = img.max(2) > 0.05
    skin = np.median(img[used], 0)
    dist = float(sys.argv[3]) if len(sys.argv) > 3 else DIST
    # Only big patches of paint LIGHTER than the skin are spared (12 Dec 2026, Dave's play test: grey and dark patches on brows, lips, nose and neck): the
    # undergarments are light; brows, lips, eyes and shadows take the tint like the skin round them, and small light specks (painted shine) do too.
    far = np.linalg.norm(img - skin, axis=2)
    stem = os.path.basename(sys.argv[1])[:-4]
    if stem in DIST_OF:
        dist = DIST_OF[stem]
    # Most bodies' cloth is lighter than the skin; a few have cloth about as light as the skin, but another colour (FAR).
    lighter = ((far > dist) if stem in FAR else (img.mean(2) - skin.mean() > dist) & (far > dist)) & used
    untinted = Image.fromarray(lighter.astype(np.uint8) * 255).filter(ImageFilter.MedianFilter(5))
    opened = np.asarray(untinted.filter(ImageFilter.MinFilter(OPEN)).filter(ImageFilter.MaxFilter(OPEN + 4))) > 127
    parts, count = ndimage.label(opened)
    sizes = ndimage.sum(opened, parts, range(1, count + 1))
    big = np.isin(parts, 1 + np.flatnonzero(sizes >= CLOTH_MIN * used.sum()))
    # The cloth's edge reaches paint half as light (its soft rim), never a light rim of raw paint, but not across a UV seam onto skin. The untinted mask is
    # the cloth: the loincloth pass recolours it anyway.
    rim = (far > dist * 0.5) & used
    cloth = Image.fromarray((big & rim).astype(np.uint8) * 255).filter(ImageFilter.MedianFilter(3))
    cloth.save(sys.argv[2])
    cloth.save(sys.argv[2].replace("_untinted.png", "_cloth.png"))
    print('"painted_skin": Color(%.3f, %.3f, %.3f)' % tuple(skin))


if __name__ == "__main__":
    main()
