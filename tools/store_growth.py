#!/usr/bin/env python3
"""What a server store holds and what grows (save size and join time as a town grows, 22 Dec 2026).

   store_growth.py STORE            one store: file sizes, ground edits, world items by kind, town.json by part
   store_growth.py OLD NEW          two stores of the same world: the same report with NEW minus OLD beside each line

   Python only, no Godot: a lane runs it on kept stores. Read-only."""
import json
import os
import struct
import sys
from collections import Counter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import item_numbers  # noqa: E402

TOP = 25


def _size(path):
    if os.path.isdir(path):
        return sum(_size(os.path.join(path, name)) for name in os.listdir(path))
    return os.path.getsize(path) if os.path.exists(path) else 0


def _json(path):
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return None


def _bytes(value):
    return len(json.dumps(value, separators=(",", ":")))


def files(store):
    out = Counter()
    for name in os.listdir(store):
        if name.endswith(".prev") or name.endswith(".tmp"):
            continue
        out["file " + name] = _size(os.path.join(store, name))
    return out


def ground_edits(store):
    """digs.dat (ground_ops.gd DIGS2: 5-byte magic, then 24-byte records): edits by kind and the busiest 16 m columns."""
    out = Counter()
    path = os.path.join(store, "digs.dat")
    if not os.path.exists(path):
        return out
    with open(path, "rb") as handle:
        data = handle.read()
    columns = Counter()
    for at in range(5, len(data) - 23, 24):
        _n, kind, _shape, _material, x, _y, z, _r = struct.unpack_from("<iBBHffff", data, at)
        out["edits " + ("dig" if kind == 0 else "fill")] += 1
        columns[(int(x // 16), int(z // 16))] += 1
    out["edits all"] = sum(columns.values())
    for (cx, cz), n in columns.most_common(5):
        out["edits in 16 m column %d,%d (x %d, z %d)" % (cx, cz, cx * 16, cz * 16)] = n
    return out


def world_items(store, names):
    """The world item rows (server_items.gd _world_item_row): row 0 the item number, row 9 a placed piece's kind."""
    out = Counter()
    head = _json(os.path.join(store, "world_items.json"))
    if not isinstance(head, dict):
        return out
    rows = list(head.get("items", []))
    for key in head.get("areas", []):
        area = _json(os.path.join(store, "world_items", "%s.json" % key))
        if isinstance(area, dict):
            rows.extend(area.get("items", []))
    out["world items all"] = len(rows)
    kinds = Counter()
    for row in rows:
        if len(row) > 9 and isinstance(row[9], str) and row[9]:
            kinds["piece " + row[9]] += 1
        else:
            kinds["item " + names.get(row[0], str(row[0]))] += 1
    for kind, n in kinds.most_common(TOP):
        out["world " + kind] = n
    return out


def town(store):
    """town.json: bytes by part, so the part that grows is named."""
    out = Counter()
    data = _json(os.path.join(store, "town.json"))
    if not isinstance(data, dict):
        return out
    out["town bytes staff"] = _bytes(data.get("staff", {}))
    out["town staff rows"] = len(data.get("staff", {}))
    for t in data.get("towns", []):
        for key, value in t.items():
            out["town bytes %s" % key] += _bytes(value)
        for job in t.get("jobs", []):
            kind = str(job.get("kind", "?"))
            out["town jobs %s (%s)" % (kind, job.get("state", "?"))] += 1
            out["town job bytes %s" % kind] += _bytes(job)
            for key, value in job.items():
                if isinstance(value, (list, dict)) and _bytes(value) > 2000:
                    out["town job bytes %s.%s" % (kind, key)] += _bytes(value)
    return out


def report(store, names):
    out = Counter()
    for part in (files(store), ground_edits(store), world_items(store, names), town(store)):
        out.update(part)
    return out


def main(argv):
    if len(argv) not in (2, 3):
        print(__doc__)
        return 2
    names = {number: name for name, number in item_numbers.load_numbers().items()}
    old = report(argv[1], names)
    new = report(argv[2], names) if len(argv) == 3 else None
    for key in sorted(set(old) | set(new or {})):
        if new is None:
            print("%12d  %s" % (old[key], key))
        else:
            print("%12d %12d %+12d  %s" % (old[key], new[key], new[key] - old[key], key))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
