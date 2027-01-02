#!/usr/bin/env python3
"""Every part a town building needs has a source (live 16460: the hall stalled on glass_pane and metal_window that nobody sold or made).

For each town work with a plan (data/npcs/plans/*.json) or a blueprint (works.<w>.bp / bp_n), each blueprint cost good is followed down as
ServerTown._raw_needs and _no_source do: lumber and logs; hand-gathered goods (gather_goods); parts the workers make (make_parts, their recipe's
goods); the smiths' parts (works.blacksmith/blacksmithy.makes, their recipe's goods); smelted goods (a smelter's smelt table: its ore must
have a source); charcoal (the kiln); boards (the sawyer); dug goods (dig_pits); mined goods (the miners); a trader's shelf (shops.json, not
the town's own warehouse). A good with none fails. So does a good only the travelling pedlar sells: the town never buys from a visitor
(ServerTrade.traders). fit_later goods (left out until the town makes them) count when the smith makes them. The houses (houses.works.plan)
are followed too. Retired recipes are skipped, as the game skips them (recipe_table.gd).

  python3 tools/check_town_parts.py          # exit 1 when a part has no source
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return json.load(f)


def audit(town, bps, recipes, shops, plan_of):
    """[fail lines] for the data given (tools/test_check_town_parts.py calls it with its own)."""
    by_number = {int(b["number"]): b for b in bps.values() if isinstance(b, dict) and "number" in b}
    works = dict(town["works"])
    if isinstance(town.get("houses", {}).get("works"), dict):
        works["house"] = town["houses"]["works"]

    def recipe_of(item):
        own = town.get("part_recipes", {}).get(item)
        if own:
            return own.get("needs", [])
        for r in sorted((r for r in recipes.values() if isinstance(r, dict) and not r.get("retired") and isinstance(r.get("gives"), list) and r["gives"][0] == item), key=lambda r: int(r.get("number", 0))):
            return r.get("needs", [])
        return None

    shelf = {}   # item -> [trader ids]
    for npc, d in shops.items():
        if not isinstance(d, dict) or "stock" not in d or npc.startswith("warehouse"):
            continue
        for it in d["stock"]:
            shelf.setdefault(it, []).append(npc)
    pedlars = {"odran"}   # world_events.json pedlar: a visitor, away most days (ServerTrade.traders)

    smith = set(works.get("blacksmith", {}).get("makes", [])) | set(works.get("blacksmithy", {}).get("makes", []))
    smelt = {}
    for w in ("smelter", "improved_smelter"):
        for out, s in works.get(w, {}).get("smelt", {}).items():
            smelt[out] = s["ore"]
    gathered = set(town.get("gather_goods", [])) | set(town.get("free_goods", [])) | set(town.get("camp", {}).get("gather", []))
    dug = set()
    for k, v in town.get("dig_pits", {}).items():
        if isinstance(v, dict):
            dug.add(k)
    dug |= {"sand", "clay"}
    mined = {"stone", "copper_ore", "tin_ore", "iron_ore", "coal"}   # the miners' rocks (world-dependent: a guess that the world has them)
    make_parts = set(town.get("make_parts", []))
    fit_later = set(town.get("fit_later", []))

    memo = {}

    def source(item, depth=0, path=()):
        """'' when it has a source, 'pedlar' when only the pedlar sells it, else the first good with none."""
        if item in memo:
            return memo[item]
        if depth > 6 or item in path:
            return ""
        if item in ("lumber", "log") or item.startswith("log_") or item in gathered or item in dug or item in mined:
            memo[item] = ""
            return ""
        if item == "charcoal" or item == "hardwood_board":
            memo[item] = ""   # the kiln; the sawyer
            return ""
        got = None
        if item in smelt:
            got = source(smelt[item], depth + 1, path + (item,))
        elif item in make_parts or item in smith:
            needs = recipe_of(item)
            if needs is not None:
                got = ""
                for n in needs:
                    s = source(str(n[0]), depth + 1, path + (item,))
                    if s not in ("", "pedlar"):
                        got = s
                        break
                    if s == "pedlar":
                        got = "pedlar"
        if got == "" or (got is None and any(t not in pedlars for t in shelf.get(item, []))):
            memo[item] = ""
            return ""
        if got is None and shelf.get(item):
            memo[item] = "pedlar"
            return "pedlar"
        memo[item] = got if got else item
        return memo[item]

    fails = []
    for w, wc in works.items():
        if not isinstance(wc, dict):
            continue
        costs = []
        if wc.get("plan"):
            plan = plan_of(wc["plan"])
            for p in plan.get("pieces", []):
                b = by_number.get(int(p.get("bp", -1)))
                if b:
                    costs.append((b.get("name", "?"), b.get("cost", [])))
        elif wc.get("bp") and wc["bp"] in bps:
            costs.append((bps[wc["bp"]].get("name", "?"), bps[wc["bp"]].get("cost", [])))
        elif wc.get("bp_n") and int(wc["bp_n"]) in by_number:
            b = by_number[int(wc["bp_n"])]
            costs.append((b.get("name", "?"), b.get("cost", [])))
        seen = set()
        for name, cost in costs:
            for row in cost:
                item = str(row[0])
                if (w, item) in seen:
                    continue
                seen.add((w, item))
                s = source(item)
                if s == "pedlar":
                    fails.append("%s: %s (in %s) only from the travelling pedlar: the town never buys from him" % (w, item, name))
                elif s:
                    note = " (fit_later: left out until the town makes it)" if item in fit_later else ""
                    fails.append("%s: %s (in %s) has no source: %s%s" % (w, item, name, s, note))

    checked = len([w for w in works if isinstance(works[w], dict)])
    return fails, checked


def main():
    fails, checked = audit(load("data/npcs/town.json"), load("data/items/blueprints.json")["blueprints"], load("data/items/recipes.json")["recipes"],
        load("data/npcs/shops.json"), lambda res: load(res.replace("res://", "")))
    for line in fails:
        print("FAIL " + line)
    print("town parts: %d works, %d without a source" % (checked, len(fails)))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
