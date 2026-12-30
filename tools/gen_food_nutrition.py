#!/usr/bin/env python3
"""Food nutrients, kcal, servings and effect bands from data/items/nutrition.json (FOOD_WHOLE_SYSTEM_PLAN v2.0, slice N1).

Run from the repo root:  python3 tools/gen_food_nutrition.py [--item ID ...] [--csv PATH]
Slice N1 is a report only: it reads the data files and writes nothing into data/ (the game does not change).
- Weight of one item as the game counts it (carry_rules.gd weight_of): weights.json by_id, else the first by_suffix
  match, else default_kg.
- Order: nutrition.json per_item (fixed values a piece), by_id kind row, a recipe ingredient group (wood_species.json
  ingredient_groups: "fish", "berries", "herbs" ... = the mean of its members), the recipe that makes the item, and
  last a by_suffix kind row (so dried_berries and roast_roots are made, not "berries" and "roots").
- A kind row is nutrients per 100 g x the item's kg x 10.
- A made item takes its inputs' sum. Retired recipes are skipped; the first live recipe that gives the item counts.
  A recipe with an "also" output splits its inputs by output weight, and the by-product gets its share.
- A meal (a dishes.json dish, a cooking.json cooks_into roast, or an id ending in a meal.meal_suffix such as
  "_roasted") made at a meal station gives meal.kcal_mult x the inputs' p, f, c, s; v and m are not scaled.
  keep_100 ids, prefixes and suffixes (intermediates and preserves) keep 100 %.
- Servings of a meal = clamp(round(batch kcal / serving_kcal), station range). Bands per serving from nutrition.json.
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


def zero():
	return {k: 0.0 for k in KEYS}


class Food:
	def __init__(self):
		self.nut = load("data/items/nutrition.json")
		self.weights = load("data/items/weights.json")
		self.recipes = load("data/items/recipes.json")["recipes"]
		self.dishes = load("data/items/dishes.json")["dishes"]
		self.cooks_into = load("data/items/cooking.json")["cooks_into"]
		self.vitals = load("data/items/vitals.json")["food"]
		self.groups = {k: v for k, v in load("data/items/wood_species.json")["ingredient_groups"].items() if isinstance(v, list)}
		self.item_ids = set(load("data/items/items.json")["items"]) | set(load("data/items/gathered.json")["items"])
		self.meal = self.nut["meal"]
		self.makers = {}  # item -> [(how, recipe id, recipe dict)]: how is recipe, also or roast
		for rid, r in self.recipes.items():
			if r.get("retired"):
				continue
			g = r.get("gives")
			if isinstance(g, list) and g:
				self.makers.setdefault(g[0], []).append(("recipe", rid, r))
			also = r.get("also")
			if isinstance(also, list) and len(also) >= 2:
				self.makers.setdefault(also[0], []).append(("also", rid, r))
		for raw, roast in self.cooks_into.items():
			self.makers.setdefault(roast, []).append(("roast", raw, {"needs": [[raw, 1]], "gives": [roast, 1], "station": "campfire"}))
		self.memo = {}
		self.stack = set()
		self.cut = False

	def kg(self, item):
		w = self.weights
		if item in w.get("by_id", {}):
			return float(w["by_id"][item])
		for suf, kg in w.get("by_suffix", {}).items():
			if item.endswith(suf):
				return float(kg)
		return float(w.get("default_kg", 0.1))

	def has_kg(self, item):
		w = self.weights
		return item in w.get("by_id", {}) or any(item.endswith(s) for s in w.get("by_suffix", {}))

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

	def keeps_100(self, item):
		m = self.meal
		return item in m["keep_100"] or any(item.startswith(p) for p in m["keep_100_prefix"]) \
			or any(item.endswith(s) for s in m["keep_100_suffix"])

	def is_meal(self, item, how, r):
		if how == "also" or self.keeps_100(item):
			return False
		if r.get("station", "campfire" if how == "roast" else None) not in self.meal["stations"]:
			return False
		return how == "roast" or item in self.dishes or any(item.endswith(s) for s in self.meal["meal_suffix"])

	def item(self, item):
		"""Nutrients of ONE item: p f c s v m plus how ('raw', 'group', 'meal', 'made', 'none') and src."""
		if item in self.memo:
			return self.memo[item]
		if item in self.stack:  # a cycle: count it as nothing, and memoise nothing that depended on it
			self.cut = True
			return dict(zero(), how="none", src="cycle")
		outer, self.cut = self.cut, False
		self.stack.add(item)
		if item in self.nut["per_item"]:
			out = dict(zero(), **self.nut["per_item"][item])
			out.update(how="raw", src=item)
		elif item in self.nut["by_id"] or (item not in self.groups and item not in self.makers and self.kind(item)):
			row = self.nut["kinds"][self.kind(item)]
			x = self.kg(item) * 10.0
			out = {k: row[k] * x for k in KEYS}
			out.update(how="raw", src=item)
		elif item in self.groups:
			out = zero()
			members = self.groups[item]
			for mem in members:
				n = self.item(mem)
				for k in KEYS:
					out[k] += n[k] / len(members)
			out.update(how="group", src=item)
		elif item in self.makers:
			out = self._made(item, *self.makers[item][0])
		else:
			out = dict(zero(), how="none", src="")
		self.stack.discard(item)
		if not self.cut:
			self.memo[item] = out
		self.cut = self.cut or outer
		return out

	def _sum(self, r):
		total = zero()
		meal_inputs = []
		for need in r.get("needs", []):
			n = self.item(need[0])
			for k in KEYS:
				total[k] += n[k] * float(need[1])
			if n.get("how") == "meal":
				meal_inputs.append(need[0])
		return total, meal_inputs

	def _made(self, item, how, rid, r):
		total, meal_inputs = self._sum(r)
		main, main_n = r["gives"][0], float(r["gives"][1])
		share, count = 1.0, main_n
		also = r.get("also")
		if isinstance(also, list) and len(also) >= 2:
			mine = self.kg(main) * main_n
			other = self.kg(also[0]) * float(also[1])
			share = mine / (mine + other) if mine + other > 0 else 1.0
			if how == "also":
				share, count = 1.0 - share, float(also[1])
		meal = self.is_meal(item, how, r)
		mult = float(self.meal["kcal_mult"]) if meal else 1.0
		out = {k: total[k] * share * (mult if k in KCAL else 1.0) / count for k in KEYS}
		out.update(how="meal" if meal else "made", src=rid, station=r.get("station", "campfire" if how == "roast" else ""),
			gives=int(count), in_kcal=kcal_of(total) * share, meal_inputs=meal_inputs, roast=how == "roast")
		return out

	def servings(self, item):
		"""(servings, kcal per serving, nutrients per serving) of one batch of a meal; None for other items."""
		n = self.item(item)
		if n.get("how") != "meal":
			return None
		batch = kcal_of(n) * n["gives"]
		rng = self.meal["servings"]["roast"] if n["roast"] else \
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
		"""Every item the game feeds now (vitals by_id, or an item id a vitals by_suffix matches) or that a food recipe makes."""
		ids = set(self.vitals["by_id"]) | set(self.dishes) | set(self.cooks_into) | set(self.cooks_into.values())
		ids |= {i for i in self.item_ids if any(i.endswith(s) for s in self.vitals["by_suffix"])}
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
			", ".join("%s %d" % (f.nut["effects"][k], b) for k, b in f.bands(per).items()) if sv else "",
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
