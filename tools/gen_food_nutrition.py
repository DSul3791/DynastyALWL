#!/usr/bin/env python3
"""Food nutrients, kcal, servings and effect bands from data/items/nutrition.json (FOOD_WHOLE_SYSTEM_PLAN v2.0, slice N1).

Run from the repo root:  python3 tools/gen_food_nutrition.py [--item ID ...] [--csv PATH]
Slice N1 is a report only: it reads the data files and writes nothing into data/ (the game does not change).
- A raw food has a kind row: nutrients per 100 g x its weights.json kg. by_id wins; a by_suffix match counts only for an
  item no recipe makes (dried_berries and roast_roots are made, not "berries" and "roots").
- A made item takes its nutrients from the recipe that gives it (recipes.json; cooking.json cooks_into for roasts).
  A recipe with "also" outputs splits its inputs by output weight. A meal (dishes.json dish or roast) at a meal
  station gives meal.kcal_mult x the inputs' p, f, c, s (v and m not scaled); everything else keeps 100 %.
- Servings of a meal = clamp(round(kcal / serving_kcal), station range). Bands per serving from nutrition.json bands.
"""
import argparse
import json
import os
import sys

KEYS = ("p", "f", "c", "s", "v", "m")
KCAL = {"p": 4, "f": 9, "c": 4, "s": 4}
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


def load(rel):
	return json.load(open(os.path.join(ROOT, rel), encoding="utf-8"))


def kcal_of(n):
	return sum(n.get(k, 0.0) * KCAL[k] for k in KCAL)


def add(a, b, x=1.0):
	for k in KEYS:
		a[k] = a.get(k, 0.0) + b.get(k, 0.0) * x


class Food:
	def __init__(self):
		self.nut = load("data/items/nutrition.json")
		self.weights = load("data/items/weights.json")
		self.recipes = load("data/items/recipes.json")["recipes"]
		self.dishes = load("data/items/dishes.json")["dishes"]
		cooking = load("data/items/cooking.json")
		self.cooks_into = cooking["cooks_into"]
		self.vitals = load("data/items/vitals.json")["food"]
		self.meal = self.nut["meal"]
		self.maker = {}  # item -> (kind, recipe id or raw id, recipe dict)
		for rid, r in self.recipes.items():
			g = r.get("gives")
			if isinstance(g, list) and g and g[0] not in self.maker:
				self.maker[g[0]] = ("recipe", rid, r)
		for raw, roast in self.cooks_into.items():
			if roast not in self.maker:
				self.maker[roast] = ("roast", raw, {"needs": [[raw, 1]], "gives": [roast, 1], "station": "campfire"})
		self.memo = {}
		self.stack = set()

	def kg(self, item):
		w = self.weights
		return float(w.get("by_id", {}).get(item, w.get("default_kg", 0.05)))

	def has_kg(self, item):
		return item in self.weights.get("by_id", {})

	def kind(self, item):
		if item in self.nut["by_id"]:
			return self.nut["by_id"][item]
		best = ""
		for suf in self.nut["by_suffix"]:
			if item.endswith(suf) and len(suf) > len(best):
				best = suf
		return self.nut["by_suffix"][best] if best else None

	def current_kcal(self, item):
		v = self.vitals
		if item in v["by_id"]:
			return float(v["by_id"][item])
		best = ""
		for suf in v["by_suffix"]:
			if item.endswith(suf) and len(suf) > len(best):
				best = suf
		return float(v["by_suffix"][best]) if best else 0.0

	def is_meal(self, item, how, r):
		if any(item.startswith(p) for p in self.meal["keep_100_prefix"]) or item in self.meal["keep_100"]:
			return False
		if r.get("station", "campfire" if how == "roast" else None) not in self.meal["stations"]:
			return False
		if how == "roast":
			return True
		return item in self.dishes

	def item(self, item):
		"""Nutrients of ONE item: dict p f c s v m plus how ('raw', 'meal', 'made', 'none') and the recipe id."""
		if item in self.memo:
			return self.memo[item]
		if item in self.nut["per_item"]:
			out = dict(self.nut["per_item"][item], how="raw", src=item)
		elif item in self.nut["by_id"] or (self.kind(item) is not None and item not in self.maker):
			row = self.nut["kinds"][self.kind(item)]
			x = self.kg(item) * 10.0
			out = {k: row[k] * x for k in KEYS}
			out.update(how="raw", src=item)
		elif item in self.maker and item not in self.stack:
			out = self._made(item)
		else:
			out = {k: 0.0 for k in KEYS}
			out.update(how="none", src="")
		self.memo[item] = out
		return out

	def _made(self, item):
		how, rid, r = self.maker[item]
		self.stack.add(item)
		total = {k: 0.0 for k in KEYS}
		meal_inputs = []
		for need in r.get("needs", []):
			n = self.item(need[0])
			add(total, n, float(need[1]))
			if n.get("how") == "meal":
				meal_inputs.append(need[0])
		self.stack.discard(item)
		gives_n = float(r["gives"][1])
		share = 1.0
		also = r.get("also")
		if isinstance(also, list) and len(also) >= 2:
			mine = self.kg(item) * gives_n
			other = self.kg(also[0]) * float(also[1])
			share = mine / (mine + other) if mine + other > 0 else 1.0
		meal = self.is_meal(item, how, r)
		mult = float(self.meal["kcal_mult"]) if meal else 1.0
		out = {}
		for k in KEYS:
			out[k] = total[k] * share * (mult if k in KCAL else 1.0) / gives_n
		out.update(how="meal" if meal else "made", src=rid, station=r.get("station", "campfire" if how == "roast" else ""),
			gives=int(gives_n), in_kcal=kcal_of(total) * share, meal_inputs=meal_inputs)
		return out

	def servings(self, item):
		"""(servings, kcal per serving, nutrients per serving) of one batch of a meal; None for other items."""
		n = self.item(item)
		if n.get("how") != "meal":
			return None
		batch = kcal_of(n) * n["gives"]
		rng = self.meal["servings"]["roast"] if self.maker[item][0] == "roast" else \
			self.meal["servings"].get(n["station"], self.meal["servings"]["default"])
		sv = max(rng[0], min(rng[1], int(round(batch / float(self.meal["serving_kcal"])))))
		per = {k: n[k] * n["gives"] / sv for k in KEYS}
		return sv, batch / sv, per

	def bands(self, per):
		out = {}
		for k in KEYS:
			b = 0
			for i, edge in enumerate(self.nut["bands"][k]):
				if per.get(k, 0.0) >= edge:
					b = i + 1
			if b:
				out[k] = b
		return out

	def eat_kcal(self, item):
		if item in self.nut["raw_feeds_zero"]:
			return 0.0
		return kcal_of(self.item(item))

	def foods(self):
		"""Every item the game feeds now (vitals) or that a food recipe makes."""
		ids = set(self.vitals["by_id"]) | set(self.dishes) | set(self.cooks_into) | set(self.cooks_into.values())
		return sorted(ids)


def main(argv):
	ap = argparse.ArgumentParser()
	ap.add_argument("--item", nargs="*")
	ap.add_argument("--csv")
	a = ap.parse_args(argv)
	f = Food()
	ids = a.item or f.foods()
	rows = []
	for i in ids:
		n = f.item(i)
		sv = f.servings(i)
		per = sv[2] if sv else n
		rows.append([i, n["how"], round(f.current_kcal(i), 1), round(f.eat_kcal(i), 1),
			sv[0] if sv else "", round(sv[1], 1) if sv else "",
			", ".join("%s %d" % (f.nut["effects"][k], b) for k, b in f.bands(per).items()) if n["how"] in ("meal",) or sv else "",
			" ".join("%s=%.1f" % (k, per[k]) for k in KEYS)])
	head = ["item", "how", "kcal_now", "kcal_plan", "servings", "kcal_serving", "bands", "per_item_or_serving"]
	if a.csv:
		import csv
		with open(a.csv, "w", newline="", encoding="utf-8") as fh:
			w = csv.writer(fh)
			w.writerow(head)
			w.writerows(rows)
	for r in rows:
		print("\t".join(str(x) for x in r))
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
