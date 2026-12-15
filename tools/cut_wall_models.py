#!/usr/bin/env python3
"""Cut the Wall 2x2 and Wall 2x1 models from each tier's wall model (docs/design/newWallPlan.md section 5 items 1, 2).

Each tier's wall GLB (2.4 m, one mesh, one material, textures embedded) gives <pre>_wall_2x2.glb (lower 2.0 m) and
<pre>_wall_2x1.glb (lower 1.0 m) in the same folder. Cut rules (plan section 5 and risk 4):
- cut on a course line (a log, bundle or block edge, or a mortar or plank line of the texture) and scale the height by at
  most 5 % to land on exactly 2.0 or 1.0 m; where no course line is that close, cut at the height itself, through the course;
- close the cut with a flat cap, so no hollow shows; the cap takes the texture of the cut course (the face just under the
  cut, mapped onto the cap at true scale where the course is deep enough);
- kept faces keep their UVs and normals (normals corrected for the height scale);
- the textures are the tier wall's own JPEG bytes, copied unchanged (1k, baseline, no ICC, as exported).
Log walls keep whole logs for 2x2 (the course line lies inside the log overlap); the top log's top faces take the
UVs of the dropped log above it, whose top was not shaded.
A face lying up on the cut was covered by the course above (baked shade), so the cap replaces it.
The course lines in CUTS were measured from the models (box and log edges) and from their front textures (dark line rows).

    pip install numpy pillow shapely mapbox_earcut trimesh
    python3 tools/cut_wall_models.py [--root assets/models] [--check DIR]   # --check: front, back, 3/4 and top pictures
"""
import argparse
import json
import os
import struct

import numpy as np
import shapely
import trimesh
from shapely.geometry import LineString, Polygon
from shapely.ops import polygonize, unary_union

# pre: (tier wall file under root, {height: (course line cut, mode)}). mode: "plane" cuts at the line; "whole" keeps whole parts
# whose middle is under the line (logs). A cut line equal to the height means no course line was within 5 %.
CUTS = {
    "thatch": ("building_thatch/thatch_wall.glb", {2.0: (2.1, "plane"), 1.0: (1.0, "plane")}),       # bundles 0.3 m
    "log": ("building_log/log_wall.glb", {2.0: (2.1, "whole"), 1.0: (1.0, "plane")}),                 # logs 0.3 m
    "wooden": ("building_wood/wall_section.glb", {2.0: (2.0, "plane"), 1.0: (1.0, "plane")}),         # upright boards
    "stone": ("building_stone/stone_wall.glb", {2.0: (2.07, "plane"), 1.0: (1.0, "plane")}),          # blocks 0.23 m
    "brick": ("building_brick/brick_wall.glb", {2.0: (2.0, "plane"), 1.0: (0.967, "plane")}),         # mortar lines ~0.074 m
    "engineered": ("building_concrete/engineered_wall.glb", {2.0: (1.95, "plane"), 1.0: (1.05, "plane")}),  # panel lines 0.15 m
    "fortified": ("building_concrete/fortified_wall.glb", {2.0: (1.95, "plane"), 1.0: (1.05, "plane")}),    # plank lines 0.15 m
}
MAX_SCALE = 0.05
EPS = 1e-5

CT = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def read_glb(path):
    b = open(path, "rb").read()
    jl = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + jl])
    bl = struct.unpack("<I", b[20 + jl:24 + jl])[0]
    return j, b[28 + jl:28 + jl + bl]


def accessor(j, binb, i):
    a = j["accessors"][i]
    bv = j["bufferViews"][a["bufferView"]]
    n, dt = NC[a["type"]], CT[a["componentType"]]
    size = n * np.dtype(dt).itemsize
    off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride") or size
    raw = np.frombuffer(binb, np.uint8, count=stride * (a["count"] - 1) + size, offset=off)
    arr = np.lib.stride_tricks.as_strided(raw, (a["count"], size), (stride, 1)).copy().view(dt)
    return arr.reshape(-1, n) if n > 1 else arr.reshape(-1)


def load(path):
    j, binb = read_glb(path)
    assert len(j["meshes"]) == 1 and len(j["meshes"][0]["primitives"]) == 1 and len(j["nodes"]) == 1, path
    node = j["nodes"][0]
    assert not any(k in node for k in ("matrix", "rotation", "scale", "translation")), "node transform not handled"
    p = j["meshes"][0]["primitives"][0]
    get = lambda k: accessor(j, binb, p["attributes"][k]).astype(np.float64)
    tris = accessor(j, binb, p["indices"]).astype(np.int64).reshape(-1, 3)
    return j, binb, get("POSITION"), get("NORMAL"), get("TEXCOORD_0"), tris


def parts_of(pos, tris):
    """Connected parts (faces sharing a vertex position) -> part id per face."""
    key = {tuple(k): i for i, k in enumerate(np.unique(np.round(pos, 5), axis=0).tolist())}
    vid = np.array([key[tuple(k)] for k in np.round(pos, 5).tolist()])
    parent = list(range(len(key)))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    for f in vid[tris]:
        for a in f[1:]:
            ra, rb = find(f[0]), find(a)
            if ra != rb:
                parent[ra] = rb
    return np.array([find(v) for v in vid[tris][:, 0]])


def clip_below(pos, nrm, uv, tris, h):
    """Keep the parts of triangles at or under y = h; interpolate position, normal and UV on cut edges."""
    P, N, U, out_tris, segs = [], [], [], [], []
    for f in tris:
        d = pos[f, 1] - h
        on = np.abs(d) <= EPS
        if np.all(d <= EPS):
            if np.all(on) and nrm[f, 1].mean() < 0:
                continue        # a face lying on the cut that looks down belongs to the part above
            base = len(P)
            P.extend(pos[f]); N.extend(nrm[f]); U.extend(uv[f])
            out_tris.append([base, base + 1, base + 2])
            if not np.all(on) and on.sum() == 2:
                segs.append(pos[f][on][:, [0, 2]])
            continue
        if np.all(d >= -EPS):
            continue
        poly = []   # Sutherland-Hodgman against y <= h
        cut_pts = []
        for i in range(3):
            a, b = f[i], f[(i + 1) % 3]
            da, db = d[i], d[(i + 1) % 3]
            if da <= EPS:
                poly.append((pos[a], nrm[a], uv[a]))
                if abs(da) <= EPS:
                    cut_pts.append(pos[a])
            if (da < -EPS and db > EPS) or (da > EPS and db < -EPS):
                t = da / (da - db)
                n = nrm[a] + t * (nrm[b] - nrm[a])
                p = pos[a] + t * (pos[b] - pos[a])
                p[1] = h
                poly.append((p, n / (np.linalg.norm(n) + 1e-12), uv[a] + t * (uv[b] - uv[a])))
                cut_pts.append(p)
        if len(cut_pts) == 2:
            segs.append(np.array(cut_pts)[:, [0, 2]])
        for k in range(1, len(poly) - 1):
            base = len(P)
            for q in (poly[0], poly[k], poly[k + 1]):
                P.append(q[0]); N.append(q[1]); U.append(q[2])
            out_tris.append([base, base + 1, base + 2])
    return np.array(P), np.array(N), np.array(U), np.array(out_tris, dtype=np.int64), segs


def cap_region(pos, nrm, tris, segs, h):
    """The area inside the cut outline (all closed loops filled, overlaps joined) and the faces lying up on the cut.
    Those faces were covered by the course above (their texture has its baked shade), so the cap replaces them."""
    segs = [np.round(s, 4) for s in segs]   # cut points of neighbouring faces meet to 0.1 mm
    lines = unary_union([LineString(s) for s in segs if np.linalg.norm(s[1] - s[0]) > 1e-6])
    covered = [i for i, f in enumerate(tris) if np.all(np.abs(pos[f, 1] - h) <= EPS) and nrm[f, 1].mean() > 0]
    tops = [Polygon(pos[tris[i]][:, [0, 2]]) for i in covered]
    region = unary_union(list(polygonize(lines)) + [t for t in tops if t.area > 1e-9])
    return region.buffer(0), covered


def tri_affine(p2, uv):
    """(x, y) -> uv affine map of one triangle; None when the triangle is edge-on."""
    A = np.c_[p2, np.ones(3)]
    if abs(np.linalg.det(A)) < 1e-10:
        return None
    return np.linalg.solve(A, uv)


def make_cap(region, pos, nrm, uv, tris, h):
    """Flat cap triangles at y = h with UVs from the face of the cut course under each piece (front or back by side)."""
    if region.is_empty:
        return np.zeros((0, 3)), np.zeros((0, 3)), np.zeros((0, 2))
    xs = np.unique(np.round(np.concatenate([np.array(g.exterior.coords)[:, 0] for g in getattr(region, "geoms", [region])]), 4))
    # split the cap into slabs at every outline x and at z = 0, so each piece maps from one face of the course under it
    pieces = []
    for g in getattr(region, "geoms", [region]):
        for x0, x1 in zip(xs[:-1], xs[1:]):
            for z0, z1 in ((-9.0, 0.0), (0.0, 9.0)):
                c = g.intersection(shapely.box(x0, z0, x1, z1))
                pieces += [q for q in getattr(c, "geoms", [c]) if isinstance(q, Polygon) and q.area > 1e-9]
    lo = tris[np.max(pos[tris, 1], axis=1) >= h - 0.02]   # faces reaching the cut line
    P, U = [], []
    for q in pieces:
        v2, f2 = trimesh.creation.triangulate_polygon(q, engine="earcut")
        cx, cz = np.array(q.representative_point().coords[0])
        side = 1.0 if cz >= 0 else -1.0
        best, near = None, None
        for f in lo:
            if np.mean(nrm[f, 2]) * side < 0.3:
                continue
            xy = pos[f][:, :2]
            m = tri_affine(xy, uv[f])
            if m is None:
                continue
            w = np.linalg.solve(np.c_[xy, np.ones(3)].T, np.array([cx, h - 0.004, 1.0]))
            zf = float(w @ pos[f][:, 2])
            if np.all(w >= -1e-6):
                if best is None or zf * side > best[0] * side:
                    best = (zf, m, xy[:, 1].min())
            dist = np.linalg.norm(xy.mean(0) - [cx, h - 0.004])
            if near is None or dist < near[0]:   # a cap piece past every face edge: the nearest face of its side
                near = (dist, (float(pos[f][:, 2].mean()), m, xy[:, 1].min()))
        best = best or (near and near[1])
        if best is None:
            raise RuntimeError("no course face under cap piece at x %.3f z %.3f" % (cx, cz))
        zf, m, ymin = best
        k = float(np.clip((h - ymin - 0.005) / max(abs(zf), 1e-3), 0.1, 1.0))   # true scale if the course is deep enough
        for t in f2:
            for x, z in v2[t]:
                P.append([x, h, z])
                U.append(np.array([x, h - 0.003 - k * abs(zf - z), 1.0]) @ m)
    P = np.array(P)
    return P, np.tile([0.0, 1.0, 0.0], (len(P), 1)), np.array(U)


def cut(path, height, line, mode):
    j, binb, pos, nrm, uv, tris = load(path)
    if abs(height / line - 1.0) > MAX_SCALE + 1e-9:
        raise ValueError("%s: line %.3f is more than 5 %% from %.1f m" % (path, line, height))
    if mode == "whole":
        part = parts_of(pos, tris)
        mid = {p: (pos[tris[part == p]][..., 1].min() + pos[tris[part == p]][..., 1].max()) / 2 for p in set(part)}
        keep = tris[np.array([mid[p] < line for p in part])]
        P, N, U = pos[keep.reshape(-1)], nrm[keep.reshape(-1)], uv[keep.reshape(-1)]
        T = np.arange(len(P)).reshape(-1, 3)
        # The top log's top faces are shaded where the log above lay: give them the UVs of the top faces of the lowest
        # dropped log (the same faces, by end and depth), which were the wall's open top.
        drop = [p for p in set(part) if mid[p] >= line]
        above = tris[part == min(drop, key=lambda p: mid[p])]
        top = P[:, 1].max()
        donor = {}
        for f in above:   # key by end, depth and face side: the two top faces share the ridge vertices (z = 0)
            if nrm[f, 1].mean() > 0.85:
                for v in f:
                    donor[(np.sign(pos[v, 0]), round(pos[v, 2], 3), np.sign(nrm[f, 2].mean()))] = uv[v]
        for f in T:
            if N[f, 1].mean() > 0.85 and P[f, 1].max() >= top - 1e-4:
                for v in f:
                    U[v] = donor[(np.sign(P[v, 0]), round(P[v, 2], 3), np.sign(N[f, 2].mean()))]
        h, region, covered = line, Polygon(), []
    else:
        P, N, U, T, segs = clip_below(pos, nrm, uv, tris, line)
        h = line
        region, covered = cap_region(P, N, T, segs, h)
    capP, capN, capU = make_cap(region, P, N, U, T, h)
    T = np.delete(T, covered, axis=0)
    area = region.area
    if len(capP):
        T = np.vstack([T, np.arange(len(capP)).reshape(-1, 3) + len(P)])
        P, N, U = np.vstack([P, capP]), np.vstack([N, capN]), np.vstack([U, capU])
    s = height / line
    P = P * [1.0, s, 1.0]
    N = N * [1.0, 1.0 / s, 1.0]
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
    return j, binb, P, N, U, T, {"line": line, "scale_pct": round((s - 1) * 100, 2), "cap_m2": round(area, 3), "cap_tris": len(capP) // 3}


def weld(P, N, U, T):
    key = np.round(np.hstack([P, N, U]), 6)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    return P[first], N[first], U[first], inv.reshape(-1)[T]


def write_glb(src_j, src_bin, P, N, U, T, out_path, name):
    P, N, U, T = weld(P, N, U, T)
    blobs, views, accs = [], [], []

    def add(arr, target, comp, typ, minmax=False):
        data = arr.tobytes()
        off = sum(len(b) for b in blobs)
        views.append({"buffer": 0, "byteOffset": off, "byteLength": len(data), **({"target": target} if target else {})})
        blobs.append(data + b"\0" * (-len(data) % 4))
        a = {"bufferView": len(views) - 1, "componentType": comp, "count": len(arr), "type": typ}
        if minmax:
            a["min"], a["max"] = arr.min(0).tolist(), arr.max(0).tolist()
        accs.append(a)
        return len(accs) - 1
    ip = add(P.astype(np.float32), 34962, 5126, "VEC3", True)
    inn = add(N.astype(np.float32), 34962, 5126, "VEC3")
    iu = add(U.astype(np.float32), 34962, 5126, "VEC2")
    ii = add(T.reshape(-1).astype(np.uint32), 34963, 5125, "SCALAR")
    j = {k: v for k, v in src_j.items() if k not in ("accessors", "bufferViews", "buffers", "meshes", "nodes", "scenes", "scene")}
    images = []
    for im in src_j.get("images", []):   # the tier's own JPEG bytes, unchanged
        bv = src_j["bufferViews"][im["bufferView"]]
        data = src_bin[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]]
        off = sum(len(b) for b in blobs)
        views.append({"buffer": 0, "byteOffset": off, "byteLength": len(data)})
        blobs.append(data + b"\0" * (-len(data) % 4))
        images.append({**{k: v for k, v in im.items() if k != "bufferView"}, "bufferView": len(views) - 1, "name": im.get("name", name)})
    prim = {k: v for k, v in src_j["meshes"][0]["primitives"][0].items() if k in ("material", "mode")}
    prim.update({"attributes": {"POSITION": ip, "NORMAL": inn, "TEXCOORD_0": iu}, "indices": ii})
    binb = b"".join(blobs)
    j.update({"accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(binb)}], "images": images,
              "meshes": [{"name": name, "primitives": [prim]}], "nodes": [{"mesh": 0, "name": name}],
              "scenes": [{"nodes": [0]}], "scene": 0})
    j["asset"] = {"version": "2.0", "generator": "tools/cut_wall_models.py"}
    js = json.dumps(j, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    with open(out_path, "wb") as fh:
        fh.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(binb)))
        fh.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        fh.write(struct.pack("<II", len(binb), 0x004E4942) + binb)
    return len(T)


def _prims(path):
    """Every primitive of a one-mesh GLB as (positions, normals, uvs, triangles, base colour texture array)."""
    import io
    from PIL import Image
    j, binb = read_glb(path)
    out = []
    for p in j["meshes"][0]["primitives"]:
        get = lambda k: accessor(j, binb, p["attributes"][k]).astype(np.float64)
        mat = j["materials"][p.get("material", 0)]
        src = j["textures"][mat["pbrMetallicRoughness"]["baseColorTexture"]["index"]]["source"]
        bv = j["bufferViews"][j["images"][src]["bufferView"]]
        tex = np.asarray(Image.open(io.BytesIO(binb[bv.get("byteOffset", 0):][:bv["byteLength"]])).convert("RGB"), np.float32) / 255
        out.append((get("POSITION"), get("NORMAL"), get("TEXCOORD_0"), accessor(j, binb, p["indices"]).astype(np.int64).reshape(-1, 3), tex))
    return out


def render_check(path, out):
    """Front, back, 3/4 from above and top: an orthographic textured picture (numpy z-buffer), to look at the cut. Every primitive is drawn with its own texture."""
    from PIL import Image, ImageDraw
    prims = _prims(path)
    pos = np.vstack([q[0] for q in prims])
    nrm = np.vstack([q[1] for q in prims])
    uv = np.vstack([q[2] for q in prims])
    base = np.cumsum([0] + [len(q[0]) for q in prims])
    tris = np.vstack([q[3] + base[i] for i, q in enumerate(prims)])
    tid = np.concatenate([np.full(len(q[3]), i) for i, q in enumerate(prims)])
    L = np.array([0.4, 0.6, 0.7]) / np.linalg.norm([0.4, 0.6, 0.7])

    def rot(yaw, pitch):
        y, p = np.radians(yaw), np.radians(pitch)
        return (np.array([[1, 0, 0], [0, np.cos(p), -np.sin(p)], [0, np.sin(p), np.cos(p)]])
                @ np.array([[np.cos(y), 0, np.sin(y)], [0, 1, 0], [-np.sin(y), 0, np.cos(y)]]))
    shots = []
    for title, view in (("front", rot(0, 0)), ("back", rot(180, 0)), ("3/4 above", rot(-35, 35)), ("top", rot(0, 90))):
        S, Nv, ppm = pos @ view.T, nrm @ view.T, 220
        lo, hi = S[:, :2].min(0) - 0.08, S[:, :2].max(0) + 0.08
        W, H = int((hi[0] - lo[0]) * ppm), int((hi[1] - lo[1]) * ppm)
        col, zb = np.full((H, W, 3), 0.85, np.float32), np.full((H, W), -1e9)
        for fi, f in enumerate(tris):
            tex = prims[tid[fi]][4]
            th, tw = tex.shape[:2]
            sx, sy = (S[f, 0] - lo[0]) * ppm, (hi[1] - S[f, 1]) * ppm
            x0, x1 = max(0, int(sx.min())), min(W - 1, int(np.ceil(sx.max())))
            y0, y1 = max(0, int(sy.min())), min(H - 1, int(np.ceil(sy.max())))
            d = (sy[1] - sy[2]) * (sx[0] - sx[2]) + (sx[2] - sx[1]) * (sy[0] - sy[2])
            if x1 < x0 or y1 < y0 or abs(d) < 1e-12:
                continue
            xs, ys = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
            w0 = ((sy[1] - sy[2]) * (xs - sx[2]) + (sx[2] - sx[1]) * (ys - sy[2])) / d
            w1 = ((sy[2] - sy[0]) * (xs - sx[2]) + (sx[0] - sx[2]) * (ys - sy[2])) / d
            w = np.stack([w0, w1, 1 - w0 - w1], -1)
            m = np.all(w >= -1e-6, -1)
            z = w @ S[f, 2]
            m &= z > zb[y0:y1 + 1, x0:x1 + 1]
            if not m.any():
                continue
            wm = w[m]
            t = wm @ uv[f]
            n = wm @ Nv[f]
            n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-9
            c = tex[np.clip(((t[:, 1] % 1) * th).astype(int), 0, th - 1), np.clip(((t[:, 0] % 1) * tw).astype(int), 0, tw - 1)]
            col[y0:y1 + 1, x0:x1 + 1][m] = c * (0.45 + 0.55 * np.abs(n @ L))[:, None]
            zb[y0:y1 + 1, x0:x1 + 1][m] = z[m]
        shots.append((title, Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8))))
    sheet = Image.new("RGB", (sum(s.width + 10 for _, s in shots), max(s.height for _, s in shots) + 20), (255, 255, 255))
    draw, x = ImageDraw.Draw(sheet), 0
    for title, s in shots:
        sheet.paste(s, (x, 20))
        draw.text((x + 4, 4), title, fill=(0, 0, 0))
        x += s.width + 10
    draw.text((x - 300, 4), os.path.basename(path), fill=(200, 0, 0))
    sheet.save(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--root", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "models"))
    ap.add_argument("--check", help="folder for check pictures")
    a = ap.parse_args()
    for pre, (src, heights) in CUTS.items():
        for height, (line, mode) in heights.items():
            name = "%s_wall_2x%d" % (pre, round(height))
            out = os.path.join(a.root, os.path.dirname(src), name + ".glb")
            j, binb, P, N, U, T, info = cut(os.path.join(a.root, src), height, line, mode)
            n = write_glb(j, binb, P, N, U, T, out, name)
            print("%-20s %s line %.3f scale %+.2f%% cap %.3f m2 (%d tris) %d tris y %.3f..%.3f x %.3f..%.3f z %.3f..%.3f" % (
                name, mode, line, info["scale_pct"], info["cap_m2"], info["cap_tris"], n,
                P[:, 1].min(), P[:, 1].max(), P[:, 0].min(), P[:, 0].max(), P[:, 2].min(), P[:, 2].max()))
            if a.check:
                os.makedirs(a.check, exist_ok=True)
                render_check(out, os.path.join(a.check, name + ".png"))


if __name__ == "__main__":
    main()
