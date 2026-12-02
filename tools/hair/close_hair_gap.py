"""Close a gap in a hair glb's hem: add triangles between existing points (tools/hair/prepare_hair.py drops triangles that are pale under every corner,
and on the crew cut one such drop at the back of the neck left a square gap that reaches above the fade line, so the scalp showed as a notch; laptop
pictures 1 Dec 2026). The triangles use the points' own texture coordinates, so the fade carries on across the gap. Winding follows the points' normals.

Usage: python tools/hair/close_hair_gap.py GLB a,b,c [a,b,c ...]   (vertex indices; rewrites GLB in place; its textures are untouched)
"""
import json, struct, sys
import numpy as np
from prepare_hair import Glb


def main(path, tris):
    g = Glb(path)
    j = g.j
    prim = j["meshes"][0]["primitives"][0]
    pos = g.accessor(prim["attributes"]["POSITION"]).astype(float)
    nor = g.accessor(prim["attributes"]["NORMAL"]).astype(float)
    acc = j["accessors"][prim["indices"]]
    assert acc["componentType"] == 5125, "uint32 indices expected"
    old = g.accessor(prim["indices"]).ravel()
    have = {tuple(sorted(t)) for t in old.reshape(-1, 3).tolist()}
    add = []

    for a, b, c in tris:
        if tuple(sorted((a, b, c))) in have:
            print("already there:", a, b, c)
            continue

        face = np.cross(pos[b] - pos[a], pos[c] - pos[a])
        add += [a, b, c] if face.dot(nor[a] + nor[b] + nor[c]) > 0 else [a, c, b]

    if not add:
        return

    body = bytearray(g.bin)
    body += b"\0" * (-len(body) % 4)
    view = {"buffer": 0, "byteOffset": len(body), "byteLength": 4 * (len(old) + len(add)), "target": 34963}
    body += np.concatenate([old, np.array(add, np.uint32)]).astype("<u4").tobytes()
    body += b"\0" * (-len(body) % 4)
    j["bufferViews"].append(view)
    acc["bufferView"] = len(j["bufferViews"]) - 1
    acc.pop("byteOffset", None)
    acc["count"] = len(old) + len(add)
    j["buffers"][0]["byteLength"] = len(body)
    js = json.dumps(j, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)

    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(body)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(body), 0x004E4942) + body)

    print("added", len(add) // 3, "triangles to", path)


if __name__ == "__main__":
    main(sys.argv[1], [tuple(int(x) for x in t.split(",")) for t in sys.argv[2:]])
