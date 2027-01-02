#!/usr/bin/env python3
"""Keeps the copied text files in step with the files the game loads (coordinator 22 Dec 2026: "add a check so they cannot drift again").

Two files hold copies of text that the game reads from somewhere else:

1. data/items/gathered_text.json: the inspect texts that tools/gen_gathered_items.py merges into gathered.json. gathered.json is what
   the game loads, so it is the truth: a text edited there by hand is copied back here, or the next generator run would undo the edit.
2. data/items/encyclopedia.json: nothing in the game reads it, but the tester site's A-Z list (tools/wiki_howto.py) reads its world
   lines ("Found in...", "Dropped by..."). For each live item:
   - description = the item's own description (items.json or gathered.json);
   - the made lines in how_to_get (old "Craft ...", "Build with ..." lines) = the lines tools/wiki_howto.py makes from recipes.json,
     cooking.json and blueprints.json; the world lines stay as written;
   - the "Used in X" lines in used_for = one line for each live recipe or blueprint that spends it; other lines stay.
   Retired and planned entries are left alone.

Usage:
    python3 tools/sync_text_sources.py           # list what is out of step, change nothing (exit 1 when anything is)
    python3 tools/sync_text_sources.py --write   # rewrite the two files
tools/check_player_text.py calls drift() and fails on any line it returns.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
D = ROOT / "data" / "items"
sys.path.insert(0, str(ROOT / "tools"))
import wiki_howto  # noqa: E402

MADE_LINE = wiki_howto.MADE_LINE
USED_LINE = re.compile(r"Used (in|to build) ")   # "Used to build X" is an older form of the same line
ADDON_LINE = re.compile(r"(Raises a .* one level|Opens at level \d+: )")   # a station add-on's lines (QA #236), made here from the data


def _addon_lines():
    """item key -> the used_for lines of a station add-on (structures.json addon_of; QA #236 "what do vice and toolrack do?"): what it raises and,
    for each level it can reach, the recipes that level opens. Its kit item gets the same lines."""
    structures = _load("structures.json")["structures"]
    recipes = [r for r in _load("recipes.json")["recipes"].values() if isinstance(r, dict) and not r.get("retired")]
    out = {}
    for kind, d in structures.items():
        station = d.get("addon_of")
        if not station or d.get("adds_level", True) is False or d.get("retired"):
            continue
        reach = int(max((float(s.get("addon_reach_m", 5.0)) for s in structures.values() if s.get("station") == station), default=5.0))
        kinds = sum(1 for s in structures.values() if s.get("addon_of") == station and s.get("adds_level", True) is not False and not s.get("retired"))
        lines = ["Raises a %s within %d m one level (different add-ons add up, %d in all)" % (station, reach, kinds)]
        for level in range(2, 2 + kinds):
            names = sorted({r.get("name", "") for r in recipes if r.get("station") == station and int(r.get("station_level", 1)) == level})
            if names:
                lines.append("Opens at level %d: %s" % (level, ", ".join(names)))
        for key in (d.get("item", kind), d.get("kit")):
            if key:
                out[key] = lines
    return out


def _load(name):
    with open(D / name, encoding="utf8") as f:
        return json.load(f)


def _synced():
    """Returns (gathered_text, encyclopedia) as they should be, and the list of differences from the files on disk."""
    gathered = _load("gathered.json")["items"]
    items = _load("items.json")["items"]
    text = _load("gathered_text.json")
    enc = _load("encyclopedia.json")
    diffs = []

    for key, old in text["descriptions"].items():
        new = gathered.get(key, {}).get("description")
        if new and new != old:
            diffs.append("gathered_text.json %s: %r is not the game's %r" % (key, old, new))
            text["descriptions"][key] = new

    game = dict(gathered, **items)
    made, used = wiki_howto.made_and_used(_load, game)
    addon = _addon_lines()
    for key, e in enc["items"].items():
        it = game.get(key)
        if it is None or it.get("retired") or e.get("status") in ("retired", "planned"):
            continue
        desc = it.get("description")
        if desc and e.get("description") != desc:
            diffs.append("encyclopedia.json %s description: %r is not the game's %r" % (key, e.get("description"), desc))
            e["description"] = desc
        twins = [k for k, v in items.items() if v.get("name") == it.get("name") and not v.get("retired")] or [key]
        lines = list(dict.fromkeys(sum((made.get(k, []) for k in twins), [])))
        world = [h for h in e.get("how_to_get", []) if not MADE_LINE.match(h) and not h.startswith("Not yet")]
        get = lines + world
        if get != e.get("how_to_get", []):
            diffs.append("encyclopedia.json %s how_to_get: %s is not %s" % (key, e.get("how_to_get"), get))
            e["how_to_get"] = get
        spent = sorted(set(sum((used.get(k, []) for k in twins), [])) - {it.get("name")})
        other = [u for u in e.get("used_for", []) if not USED_LINE.match(u) and not ADDON_LINE.match(u)]
        use = addon.get(key, []) + ["Used in " + n for n in spent] + other
        if use != e.get("used_for", []):
            diffs.append("encyclopedia.json %s used_for: %s is not %s" % (key, e.get("used_for"), use))
            e["used_for"] = use
    return text, enc, diffs


def drift():
    return _synced()[2]


def main():
    text, enc, diffs = _synced()
    if "--write" in sys.argv:
        for name, table in (("gathered_text.json", text), ("encyclopedia.json", enc)):
            (D / name).write_text(json.dumps(table, indent="\t", ensure_ascii=False) + "\n", encoding="utf8")
        print("sync_text_sources: %d change(s) written" % len(diffs))
        return 0
    for d in diffs:
        print(d)
    print("sync_text_sources: %d difference(s)" % len(diffs))
    return 1 if diffs else 0


if __name__ == "__main__":
    sys.exit(main())
