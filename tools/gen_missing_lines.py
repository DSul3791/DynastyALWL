#!/usr/bin/env python3
"""Write inner_voice.json "missing": one line per ingredient, tool kept or building material that a craft or a blueprint can be short of
(Dave 18 Dec 2026: "if someone tries to build something and it fails because they don't have something ... the inner voice should say
Im missing xxxx for that recipe"). The server says the same text (server_items.gd _think_missing: MISSING_LINE % ItemTable.cost_sentence), so
the line id (md5) finds the recording. The names follow item_table.gd cost_name: a labelled group reads under its label, else the item's name,
then in_sentence (" - " dropped, lower case), a leading "any " dropped. Run it after recipes or blueprints change, then tools/gen_inner_voice.py renders the new lines.

  python3 tools/gen_missing_lines.py
"""
import json, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINE = "I'm missing the %s for that recipe."   # server_items.gd MISSING_LINE


def load(name):
    return json.load(open(os.path.join(ROOT, "data/items", name)))


def main():
    names = {}

    for f in ("items.json", "gathered.json"):
        for item_id, row in load(f)["items"].items():
            names[item_id] = row.get("name", "Unknown")

    groups = load("wood_species.json")
    labels = {k: v for k, v in groups.get("group_labels", {}).items() if k in groups.get("ingredient_groups", {}) and isinstance(v, str)}
    ids = set()

    for r in load("recipes.json")["recipes"].values():
        if not r.get("retired"):
            ids.update(str(n[0]) for n in r.get("needs", []) + r.get("keeps", []))

    for b in load("blueprints.json")["blueprints"].values():
        if not b.get("retired"):
            ids.update(str(n[0]) for n in b.get("cost", []))

    out = {}

    for item_id in sorted(ids):
        if item_id in names:
            name = labels.get(item_id, names[item_id]).replace(" - ", " ").lower()
            out[item_id] = LINE % (name[4:] if name.startswith("any ") else name)   # "Any knife" reads "the knife"

    path = os.path.join(ROOT, "data/items/inner_voice.json")
    voice = json.load(open(path))
    voice["missing"] = out
    text = json.dumps(voice, indent="\t", ensure_ascii=False) + "\n"
    open(path, "w", encoding="utf-8", newline="\n").write(text)
    print("missing lines: %d" % len(out))


if __name__ == "__main__":
    main()
