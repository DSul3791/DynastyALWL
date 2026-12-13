#!/usr/bin/env python3
"""Write each animal model look's ground offset into data/animals/models.json from a ground check report.

tools/ground_check.gd (run on a PC with a window) measures how far each model look's lowest foot stands off the ground as the game
draws it. Its report has one line per look and role:
    GROUND <kind> look <n> <role>[ <clip>] lowest <+m> m (min over the clip) bone_low <+m> m
This writes, per look (the row, or its variants[n]):
- "ground_m": the look's ground_m so far (the check draws the model with it) minus the lowest point in the graze/stand role "0" (the rest pose if the model has no role 0), so the foot is on the ground.
- "ground_clips": {clip: metres} for a standing clip (alert, not the walk) whose own lowest point differs from role 0's by more than
  CLIP_M, so that clip is put on the ground too (the crow's Look2).
A "<kind>_young" look (the calf) is written into that kind's "young_model".
--write changes only the values it sets, in place: the rest of models.json keeps its own layout (one-line rows stay one line).
Rows sized by height (height_m, the goblins) are left alone: each one's size is rolled, and they stand within 3 cm.
  python3 tools/ground_offsets.py /mnt/project-files/ground_check.txt [--write]
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "data/animals/models.json"
CLIP_M = 0.02
LINE = re.compile(r"^GROUND (\S+) look (\d+) (\S+)(?: (.+?))? lowest ([+-][0-9.]+) m")


def read(report: Path) -> dict:
    looks: dict = {}
    for line in report.read_text(encoding="utf-8", errors="replace").splitlines():
        m = LINE.match(line.strip())
        if m:
            kind, look, role, clip, low = m.group(1), int(m.group(2)), m.group(3), (m.group(4) or "").strip(), float(m.group(5))
            looks.setdefault((kind, look), {})[role] = (clip, low)
    return looks


def offsets(roles: dict) -> tuple:
    base = roles.get("0", roles.get("rest"))[1]
    clips = {}
    for role, (clip, low) in roles.items():
        if role in ("rest", "0", "walk") or clip == "":
            continue   # a walk's lowest point over the stride is one hoof's toe dip: lifting the body for it floats the planted feet (Lane A pr1967_walk_a)
        if abs(low - base) > CLIP_M:
            clips[clip] = round(-(low - base), 3)
    return round(-base, 3), clips


def spans(text: str) -> dict:
    """Every object in the JSON text by its path: {path: (open brace index, [(key, key start, value start, value end), ...])}."""
    out: dict = {}
    dec = json.JSONDecoder()

    def skip(i: int) -> int:
        while text[i] in " \t\r\n":
            i += 1
        return i

    def value(i: int, path: tuple) -> int:
        i = skip(i)
        if text[i] == "{":
            members = []
            out[path] = (i, members)
            i = skip(i + 1)
            if text[i] == "}":
                return i + 1
            while True:
                key, j = dec.raw_decode(text, i)
                j = skip(j)   # the ':'
                start = skip(j + 1)
                end = value(start, path + (key,))
                members.append((key, i, start, end))
                i = skip(end)
                if text[i] == "}":
                    return i + 1
                i = skip(i + 1)   # the ','
        if text[i] == "[":
            i = skip(i + 1)
            n = 0
            if text[i] == "]":
                return i + 1
            while True:
                end = value(i, path + (n,))
                n += 1
                i = skip(end)
                if text[i] == "]":
                    return i + 1
                i = skip(i + 1)
        return dec.raw_decode(text, i)[1]

    value(0, ())
    return out


def patch(text: str, edits: list) -> str:
    """Apply [(object path, key, value or None to drop it)] to the JSON text, touching only those members."""
    where = spans(text)
    cuts = []   # (start, end, new text)
    for path, key, val in edits:
        brace, members = where[path]
        found = [m for m in members if m[0] == key]
        if found and val is not None:
            cuts.append((found[0][2], found[0][3], json.dumps(val, ensure_ascii=False)))
        elif found:
            k = members.index(found[0])
            if k > 0:
                cuts.append((members[k - 1][3], found[0][3], ""))
            elif len(members) > 1:
                cuts.append((found[0][1], members[1][1], ""))
            else:
                cuts.append((found[0][1], found[0][3], ""))
        elif val is not None:
            pair = json.dumps(key) + ": " + json.dumps(val, ensure_ascii=False)
            if members:
                last = members[-1]
                gap = members[-2][3] if len(members) > 1 else brace + 1
                lead = text[gap:last[1]].lstrip(",") or " "   # the same line break and indent as the member before
                cuts.append((last[3], last[3], "," + lead + pair))
            else:
                cuts.append((brace + 1, brace + 1, pair))
    for start, end, new in sorted(cuts, reverse=True):
        text = text[:start] + new + text[end:]
    return text


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    looks = read(Path(sys.argv[1]))
    text = MODELS.read_text(encoding="utf-8")
    data = json.loads(text)
    species = data["species"]
    edits = []
    done = 0
    for (kind, look), roles in sorted(looks.items()):
        young = kind.endswith("_young")
        row = species.get(kind[: -len("_young")] if young else kind)
        if not isinstance(row, dict) or "height_m" in row or not ("0" in roles or "rest" in roles):
            continue
        base = ("species", kind[: -len("_young")] if young else kind)
        if young:
            if not isinstance(row.get("young_model"), dict):
                continue
            target, path = row["young_model"], base + ("young_model",)
        else:
            wild = [n for n, v in enumerate(row.get("variants", [])) if v.get("wild", True)]
            if not wild and look > 0:
                continue
            n = wild[look % len(wild)] if wild else -1
            target, path = (row["variants"][n], base + ("variants", n)) if wild else (row, base)
        g, clips = offsets(roles)
        g = round(float(target.get("ground_m", 0.0)) + g, 3)   # the check draws each model with its ground_m already on: what it finds is left over
        if target.get("ground_m") != g:
            edits.append((path, "ground_m", g))
        if clips and target.get("ground_clips") != clips:
            edits.append((path, "ground_clips", clips))
        elif not clips and "ground_clips" in target:
            edits.append((path, "ground_clips", None))
        target["ground_m"] = g
        if clips:
            target["ground_clips"] = clips
        else:
            target.pop("ground_clips", None)
        done += 1
        print(f"{kind:14s} look {look}  ground_m {g:+.3f}  {clips if clips else ''}")
    print(f"{done} looks")
    if "--write" in sys.argv:
        last = {(path, key): val for path, key, val in edits}   # two looks on one variant: the later one wins, once
        out = patch(text, [(path, key, val) for (path, key), val in last.items()])
        assert json.loads(out) == data, "the in-place edit does not match the new values"
        MODELS.write_text(out, encoding="utf-8")
        print("written", MODELS)
    return 0


if __name__ == "__main__":
    sys.exit(main())
