#!/usr/bin/env python3
"""Join each tier's 2.4 m doorway model with a top piece cut from its wall, so the doorway reaches 4.0 m without scaling
(docs/design/newWallPlan.md section 5 item 4 and section 15: a doorway's opening keeps its size, so the doors still fit).

For <tier>_doorway, _double_doorway, _arched_doorway and _double_arched_doorway (wood: doorway_section, double_doorway) the output
<name>_2x4.glb has two primitives: the doorway model unchanged, and on its top (its highest point, J) the lower part of the tier's plain
wall (cut_wall_models.cut, a flat closed top) up to y = 4.0. A double doorway (4 m wide) takes two wall pieces side by side.
Each primitive keeps its own material and its own JPEG bytes (copied unchanged).

    python3 tools/join_doorway_models.py --src /mnt/project-files/assets --out DIR/assets/models [--check DIR]
"""
import argparse
import copy
import json
import os
import struct
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cut_wall_models as C

STOREY = 4.0
# tier: (group, folder of the source exports under --src, wall file, [(doorway file, output name), ...])
WHOLE = {"log_wall": 1.5}   # a log wall's piece keeps whole logs (the top of five logs, as cut_wall_models CUTS), then is set to the exact height
FOLDER = {"building_wood": "final_clean"}   # the others' exports are in low_final (model_files.json "import")
TIERS = {
    "wooden": ("building_wood", "wall_section", ["doorway_section", "double_doorway"]),
    "stone": ("building_stone", "stone_wall", ["stone_doorway", "stone_double_doorway", "stone_arched_doorway", "stone_double_arched_doorway"]),
    "brick": ("building_brick", "brick_wall", ["brick_doorway", "brick_double_doorway", "brick_arched_doorway", "brick_double_arched_doorway"]),
    "log": ("building_log", "log_wall", ["log_doorway", "log_double_doorway", "log_arched_doorway", "log_double_arched_doorway"]),
    "thatch": ("building_thatch", "thatch_wall", ["thatch_doorway", "thatch_double_doorway", "thatch_arched_doorway", "thatch_double_arched_doorway"]),
    "engineered": ("building_concrete", "engineered_wall", ["engineered_doorway", "engineered_double_doorway", "engineered_arched_doorway", "engineered_double_arched_doorway"]),
    "fortified": ("building_concrete", "fortified_wall", ["fortified_doorway", "fortified_double_doorway", "fortified_arched_doorway", "fortified_double_arched_doorway"]),
}


def merge(a_j, a_bin, b_j, b_bin):
    """Append the primitive of b (its own accessors, images, textures and material) to the one mesh of a."""
    j = copy.deepcopy(a_j)
    binb = a_bin + b"\0" * (-len(a_bin) % 4)
    off, nv, na, ni = len(binb), len(j["bufferViews"]), len(j["accessors"]), len(j.get("images", []))
    nt, nm, ns = len(j.get("textures", [])), len(j.get("materials", [])), len(j.get("samplers", []))
    for v in b_j["bufferViews"]:
        j["bufferViews"].append({**v, "byteOffset": v.get("byteOffset", 0) + off})
    for a in b_j["accessors"]:
        j["accessors"].append({**a, "bufferView": a["bufferView"] + nv})
    j.setdefault("images", []).extend({**im, "bufferView": im["bufferView"] + nv} for im in b_j["images"])
    j.setdefault("samplers", []).extend(b_j.get("samplers", []))
    for t in b_j["textures"]:
        t = dict(t)
        t["source"] += ni
        if "sampler" in t:
            t["sampler"] += ns
        j.setdefault("textures", []).append(t)

    def shift(m):
        for k, v in m.items():
            if isinstance(v, dict):
                if "index" in v and k.endswith("Texture"):
                    v["index"] += nt
                else:
                    shift(v)
    for m in b_j["materials"]:
        m = copy.deepcopy(m)
        shift(m)
        j.setdefault("materials", []).append(m)
    p = copy.deepcopy(b_j["meshes"][0]["primitives"][0])
    p["attributes"] = {k: v + na for k, v in p["attributes"].items()}
    p["indices"] += na
    p["material"] = p.get("material", 0) + nm
    j["meshes"][0]["primitives"].append(p)
    binb += b_bin
    j["buffers"] = [{"byteLength": len(binb)}]
    return j, binb


def write(j, binb, path):
    js = json.dumps(j, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    binb += b"\0" * (-len(binb) % 4)
    with open(path, "wb") as fh:
        fh.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(binb)))
        fh.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        fh.write(struct.pack("<II", len(binb), 0x004E4942) + binb)


def join(door, wall, out, tmp):
    dj, dbin, dpos, _, _, _ = C.load(door)
    j, binb, wpos, _, _, _ = C.load(wall)
    top = float(dpos[:, 1].max())               # J: the doorway's highest point (a coping or an arch's cap included)
    bmin = float(wpos[:, 1].min())              # a log wall's foot is 0.02 m under the ground
    half_w, half_d = float(np.abs(dpos[:, 0]).max()), float(np.abs(wpos[:, 0]).max())
    height = round(STOREY - top + bmin, 4)       # the piece's own height, its foot on J
    line = WHOLE.get(os.path.basename(wall)[:-4])
    P, N, U, T, info = C.cut(wall, height, line or height, "whole" if line else "plane")[2:]
    if line:
        P = P * [1.0, height / P[:, 1].max(), 1.0]
    # a double doorway is two walls wide: each piece's outer end on the doorway's end
    shifts = [0.0] if half_w < 1.5 * half_d else [-(half_w - half_d), half_w - half_d]
    parts = [(P + [s, top - bmin, 0.0], N, U, T + k * len(P)) for k, s in enumerate(shifts)]
    P2, N2, U2, T2 = (np.vstack([q[i] for q in parts]) for i in range(4))
    C.write_glb(j, binb, P2, N2, U2, T2, tmp, os.path.basename(out))
    tj, tbin = C.read_glb(tmp)
    mj, mbin = merge(dj, dbin, tj, tbin)
    write(mj, mbin, out)
    return top, height, info


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--src", default="/mnt/project-files/assets")
    ap.add_argument("--out", required=True)
    ap.add_argument("--check", help="folder for check pictures (--only: one name)")
    ap.add_argument("--only", help="a doorway name, for the check pictures")
    a = ap.parse_args()
    tmp = os.path.join(a.out, "_top.glb")
    for tier, (group, wall, doors) in TIERS.items():
        folder = os.path.join(a.src, group, FOLDER.get(group, "low_final"))
        os.makedirs(os.path.join(a.out, group), exist_ok=True)
        for d in doors:
            if a.only and d != a.only:
                continue
            out = os.path.join(a.out, group, d + "_2x4.glb")
            top, height, info = join(os.path.join(folder, d + ".glb"), os.path.join(folder, wall + ".glb"), out, tmp)
            print("%-34s doorway top %.3f + wall piece %.3f m, cap %.3f m2, %d bytes" % (d, top, height, info["cap_m2"], os.path.getsize(out)))
            if a.check:
                os.makedirs(a.check, exist_ok=True)
                C.render_check(out, os.path.join(a.check, d + "_2x4.png"))
    if os.path.exists(tmp):
        os.remove(tmp)


if __name__ == "__main__":
    main()
