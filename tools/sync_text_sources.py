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
import ast
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
D = ROOT / "data" / "items"
sys.path.insert(0, str(ROOT / "tools"))
import wiki_howto  # noqa: E402

MADE_LINE = re.compile(r"(Craft|Build with|Make |Cook |Hold a (hammer|knife), right click and pick )")
USED_LINE = re.compile(r"Used in ")


def _load(name):
    with open(D / name, encoding="utf8") as f:
        return json.load(f)


def _always_known():
    """The first-hour texts gen_gathered_items.py writes over gathered_text.json (its ALWAYS_KNOWN dict, read without running it)."""
    src = (ROOT / "tools" / "gen_gathered_items.py").read_text(encoding="utf8")
    m = re.search(r"^ALWAYS_KNOWN = (\{.*?^\})", src, re.S | re.M)
    return set(ast.literal_eval(m.group(1))) if m else set()


def _synced():
    """Returns (gathered_text, encyclopedia) as they should be, and the list of differences from the files on disk."""
    gathered = _load("gathered.json")["items"]
    items = _load("items.json")["items"]
    text = _load("gathered_text.json")
    enc = _load("encyclopedia.json")
    diffs = []

    keep_out = _always_known()
    for key, old in text["descriptions"].items():
        new = gathered.get(key, {}).get("description")
        if new and key not in keep_out and new != old:
            diffs.append("gathered_text.json %s: %r is not the game's %r" % (key, old, new))
            text["descriptions"][key] = new

    game = dict(gathered, **items)
    made, used = wiki_howto.made_and_used(_load, game)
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
        if get and get != e.get("how_to_get", []):
            diffs.append("encyclopedia.json %s how_to_get: %s is not %s" % (key, e.get("how_to_get"), get))
            e["how_to_get"] = get
        spent = sorted(set(sum((used.get(k, []) for k in twins), [])) - {it.get("name")})
        other = [u for u in e.get("used_for", []) if not USED_LINE.match(u)]
        use = ["Used in " + n for n in spent] + other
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
