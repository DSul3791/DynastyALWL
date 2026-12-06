#!/usr/bin/env python3
"""The parts of a grey player body that the skin colour must not tint, as a mask, and the grey its skin is painted in.

Dave 6 Dec 2026 (R-CHAR-STYLES): "make them all gray so we can set their colors". The Meshy culture bodies are painted light grey with beige undergarments
in the same base-colour texture. The game tints the body by skin colour / painted grey (dynasty_body.gd skin_tint), so the undergarments, eyes and anything
else not painted in the skin's grey are marked here (white in the mask) and drawn untinted (dynasty_body.gd dress, the material's detail layer).
The skin is the texture's median colour (most of a body is skin); a pixel more than DIST from it is not skin. A 5 px median filter drops JPEG specks.

Usage: python3 -I tools/character/untint_mask.py <body.glb> <out_mask.png>
Prints the body_models.gd "painted_skin" line.
"""
import io
import json
import struct
import sys

import numpy as np
from PIL import Image, ImageFilter

DIST = 0.07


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
    mask = ((np.linalg.norm(img - skin, axis=2) > DIST) & used).astype(np.uint8) * 255
    Image.fromarray(mask).filter(ImageFilter.MedianFilter(5)).save(sys.argv[2])
    print('"painted_skin": Color(%.3f, %.3f, %.3f)' % tuple(skin))


if __name__ == "__main__":
    main()
