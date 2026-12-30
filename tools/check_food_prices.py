#!/usr/bin/env python3
"""Food price check (food plan slice F3, /mnt/project-files/design/FOOD_SYSTEM_PLAN.md section 8). Report only: it changes no file.

1. Preserving pays: for each recipe that turns food into a reserve food (keeps min_days game days or more: spoilage.json shelf x gentle_mult,
   or never spoils), the output's W x count must be above its inputs' W x 1.1 (M) plus fuel_copper.
2. Cooking pays: for each inn kitchen row (town.json inn_staff.rows), the dish's R (W x trades.markup) x gives must be above its
   ingredients at M plus fuel_copper (fire rows). A group need (fruit, herbs) is priced at its cheapest member.
W = items.json value / sell_lot. fuel_copper: the thread's pick for one batch of fuel (a share of a log or a few sticks).

    python3 tools/check_food_prices.py [--fuel 1]
Exit 0 always; lines start "ok", "LOW" or "skip".
"""
import argparse
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return json.load(f)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--fuel", type=float, default=1.0)
    args = ap.parse_args()
    items = dict(load("data/items/gathered.json")["items"])
    items.update(load("data/items/items.json")["items"])   # gathered goods (berries, roots, herbs) are a second item table
    recipes = load("data/items/recipes.json")["recipes"]
    spoil = load("data/items/spoilage.json")
    town = load("data/npcs/town.json")
    groups = load("data/items/wood_species.json").get("ingredient_groups", {})
    min_days = float(town.get("reserve", {}).get("min_days", 60))
    markup = float(town.get("trades", {}).get("markup", 1.2))

    def w(item):
        row = items.get(item)
        if row is None:
            return None
        return float(row.get("value", 0)) / max(float(row.get("sell_lot", 1)), 1.0)

    def w_need(item):
        members = groups.get(item)
        if isinstance(members, list) and members:
            vals = [w(m) for m in members if w(m) is not None]
            return min(vals) if vals else None
        return w(item)

    def shelf_h(item):
        by_id = spoil.get("by_id", {})
        base = by_id.get(item)
        if base is None:
            for suffix, h in spoil.get("by_suffix", {}).items():
                if item.endswith(suffix):
                    base = h
                    break
        return None if not base else float(base) * float(spoil.get("gentle_mult", 1))

    def keeps(item):
        h = shelf_h(item)
        return h is None or h >= min_days * 24.0

    def is_food(item):
        return str(items.get(item, {}).get("kind", "")) == "food"

    low = 0
    print("1. Preserving (output W vs inputs at M + fuel %.1f)" % args.fuel)
    for rid, r in sorted(recipes.items()):
        if not isinstance(r, dict) or not r.get("gives") or not r.get("needs"):
            continue
        out, n = str(r["gives"][0]), int(r["gives"][1])
        needs = [(str(x[0]), int(x[1])) for x in r["needs"]]
        if not is_food(out) or not keeps(out) or not any(is_food(i) and not keeps(i) for i, _ in needs):
            continue
        costs = [w_need(i) for i, _ in needs]
        if any(c is None for c in costs) or w(out) is None:
            print("skip %s: an item has no value" % rid)
            continue
        cost = sum(c * k for c, (_, k) in zip(costs, needs)) * 1.1 + args.fuel
        got = w(out) * n
        tag = "ok  " if got > cost else "LOW "
        low += tag == "LOW "
        print("%s %s: %d %s W %.2f vs inputs %.2f" % (tag, rid, n, out, got, cost))

    print("2. Inn kitchen rows (dish R vs ingredients at M + fuel)")
    for dish, row in sorted(town.get("inn_staff", {}).get("rows", {}).items()):
        needs = [(str(x[0]), int(x[1])) for x in row.get("needs", [])]
        costs = [w_need(i) for i, _ in needs]
        if any(c is None for c in costs) or w(dish) is None:
            print("skip %s: no value for %s" % (dish, ", ".join(i for (i, _), c in zip(needs, costs) if c is None) or dish))
            continue
        fuel = args.fuel if str(row.get("station", "fire")) == "fire" else 0.0
        cost = sum(c * k for c, (_, k) in zip(costs, needs)) * 1.1 + fuel
        got = w(dish) * markup * int(row.get("gives", 1))
        tag = "ok  " if got > cost else "LOW "
        low += tag == "LOW "
        print("%s %s: %d x R %.2f = %.2f vs %.2f" % (tag, dish, int(row.get("gives", 1)), w(dish) * markup, got, cost))

    print("check_food_prices: %d LOW" % low)


if __name__ == "__main__":
    main()
