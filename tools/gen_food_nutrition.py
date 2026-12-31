#!/usr/bin/env python3
"""Food nutrients, kcal, servings and effect bands from data/items/nutrition.json (FOOD_WHOLE_SYSTEM_PLAN v2.0, slice N1).

Run from the repo root:  python3 tools/gen_food_nutrition.py [--item ID ...] [--csv PATH] [--write]
Without --write it is a report and writes nothing into data/.
--write (slice N2) puts the plan's numbers into the game data, as small text edits that keep each file's layout
(tools/gen_dishes.py rewrites whole files in another layout, so it is not run):
  dishes.json  a meal dish's food ingredients scale so one batch gives meal.batch_kcal (only up, when under
               target / meal.batch_slack; meal.no_scale items such as water, salt and herbs stay); then "gives" = its servings and "kcal" = kcal a serving (a dish at a non-meal station keeps its gives);
  recipes.json the dish's cook_, prep_ and also_cook recipes follow the new gives; any other recipe that makes a food
               (a dish, or an item several recipes make) gives floor(its batch kcal / the item's kcal); under 1 its needs rise;
  vitals.json  food.by_id kcal for every food: the plan's kcal rounded, at least 1 (VitalsRules.food_value is an int and
               0 means "not food"); raw_feeds_zero grain stays 0; a food with no row keeps its number;
  cooking.json cooks_need: raw items one campfire roast takes (a radish into roast_roots takes 8).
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
- A roast_portion_kg item (roast_fish, roast_fish_large) is one steak: the server cooks a weighed fish into one per
  fishing.json portion_g (400 g), so its kcal are that much of its LEANEST raw fish's kind row x kcal_mult (a lean
  perch never gains kcal; an oily salmon loses some). An unweighed fish (town and home cooks) roasts by cooking.json
  cooks_give: floor(raw kcal x kcal_mult / steak kcal) steaks, when above 1.
- A cooks_into target is always a roast of ONE raw item (the mean when several raw foods roast into it), even when a
  dish recipe also makes it (roast_roots, baked_potato): that recipe then gives floor(batch kcal / item kcal).
- Servings of a meal = clamp(round(batch kcal / serving_kcal), station range). Bands per serving from nutrition.json.
"""
import argparse
import math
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
		self.roast_targets = set(self.cooks_into.values())
		# The Drying rack (data/items/drying.json): a raw item or group row dries into a dried item, 100 % of the kcal.
		self.drying = load("data/items/drying.json")
		self.dries = {}  # raw id -> its row
		for key, row in self.drying["rows"].items():
			for raw in self.groups.get(key, [key]):
				if raw != row["into"]:
					self.dries[raw] = row
		for raw, row in self.dries.items():
			self.makers.setdefault(row["into"], []).append(("dry", raw, {"needs": [[raw, 1]], "gives": [row["into"], 1], "station": "drying_rack"}))
		self.dry_targets = {row["into"] for row in self.dries.values()}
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
		elif item in self.nut.get("roast_portion_kg", {}):  # a fish steak: one portion of its raw fish's kind (fishing.json portion_g)
			kg = float(self.nut["roast_portion_kg"][item])
			raws = [m[1] for m in self.makers[item] if m[0] == "roast"]
			out = zero()
			row = min((self.nut["kinds"][self.kind(raw)] for raw in raws), key=kcal_of)  # the leanest: no fish gains kcal
			for k in KEYS:
				out[k] = row[k] * kg * 10.0 * (float(self.meal["kcal_mult"]) if k in KCAL else 1.0)
			out.update(how="meal", src=item, station="campfire", gives=1, in_kcal=kcal_of(out) / float(self.meal["kcal_mult"]), meal_inputs=[], roast=True)
		elif item in self.roast_targets:  # a campfire roast of one raw item, even when a dish recipe also makes it
			ways = [self._made(item, *m) for m in self.makers[item] if m[0] == "roast"]
			out = dict(ways[0])  # a roast from several raw foods (roast_fish: trout, perch ...) is their mean
			for k in KEYS:
				out[k] = sum(w[k] for w in ways) / len(ways)
			out["in_kcal"] = sum(w["in_kcal"] for w in ways) / len(ways)
		elif item in self.dry_targets:  # a dried item: its leanest raw food per dried kg (no raw food gains kcal on the rack)
			best = None
			for raw, row in self.dries.items():
				if row["into"] != item:
					continue
				n = self.item(raw)
				scale = self.kg(item) / max(self.kg(raw) * float(row["keep"]), 1e-9)
				cand = {k: n[k] * scale for k in KEYS}
				if kcal_of(n) > 0 and (best is None or kcal_of(cand) < kcal_of(best)):
					best = cand
			out = dict(best or zero(), how="made", src="drying_rack", station="drying_rack", gives=1, meal_inputs=[])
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
		if item in self.roast_targets:  # one item = one roasted raw item; a dish recipe gives by kcal kept
			per = {k: n[k] for k in KEYS}
			recipe = [m for m in self.makers[item] if m[0] == "recipe"]
			if not recipe or kcal_of(n) <= 0:
				return 1, kcal_of(n), per
			b = self.recipe_batch(item, recipe[0])
			return max(1, int(round(kcal_of(b) / kcal_of(n)))), kcal_of(n), per
		batch = kcal_of(n) * n["gives"]
		rng = self.meal["servings"]["roast"] if n["roast"] else \
			self.meal["servings"].get(n["station"], self.meal["servings"]["default"])
		sv = max(rng[0], min(rng[1], int(round(batch / float(self.meal["serving_kcal"])))))
		per = {k: n[k] * n["gives"] / sv for k in KEYS}
		return sv, batch / sv, per

	def recipe_batch(self, item, maker):
		"""Nutrients of one whole batch of maker (how, rid, r) for item, with the meal rule."""
		how, rid, r = maker
		total, _ = self._sum(r)
		mult = float(self.meal["kcal_mult"]) if self.is_meal(item, how, r) else 1.0
		return {k: total[k] * (mult if k in KCAL else 1.0) for k in KEYS}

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
		ids |= {row["into"] for raw, row in self.dries.items() if self.current_kcal(raw) > 0}   # dried herbs stay seasoning, as fresh herbs
		ids |= {raw for raw, row in self.dries.items() if self.current_kcal(row["into"]) > 0 and kcal_of(self.item(raw)) > 0}   # what dries into a food feeds too (sloes, puffball)
		ids |= {i for i in self.item_ids if any(i.endswith(s) for s in self.vitals["by_suffix"])}
		return sorted(ids)


def _span(text, start_pat):
	"""(start, end) of the JSON object that follows start_pat (first match): end is just after its closing brace."""
	i = text.index(start_pat)
	j = text.index("{", i)
	depth = 0
	for k in range(j, len(text)):
		if text[k] == "{":
			depth += 1
		elif text[k] == "}":
			depth -= 1
			if depth == 0:
				return j, k + 1
	raise ValueError(start_pat)


def set_count(text, rid, field, item, n):
	"""In recipes.json text, set the count after "item" in recipe rid's first "field" list ("gives" or "needs")."""
	import re
	a, b = _span(text, '\n\t\t"%s": {' % rid)
	body = text[a:b]
	pat = re.compile(r'("%s": \[\s*(?:\[\s*)?"%s",\s*)(\d+)' % (field, re.escape(item)))
	m = pat.search(body)
	if not m:
		raise ValueError("%s: no %s %s" % (rid, field, item))
	return text[:a] + body[:m.start(2)] + str(n) + body[m.end(2):] + text[b:]


def set_need(text, rid, item, n):
	"""In a recipes.json or dishes.json text, set the count of item in entry rid's "needs" list."""
	import re
	a, b = _span(text, '\n\t\t"%s": {' % rid)
	body = text[a:b]
	i = body.index('"needs": [')
	depth, j = 0, i + len('"needs": ')
	for k in range(j, len(body)):
		depth += {"[": 1, "]": -1}.get(body[k], 0)
		if depth == 0:
			j = k + 1
			break
	lst = body[i:j]
	m = re.search(r'(\[\s*"%s",\s*)(\d+)' % re.escape(item), lst)
	if not m:
		raise ValueError("%s: no need %s" % (rid, item))
	lst = lst[:m.start(2)] + str(n) + lst[m.end(2):]
	return text[:a] + body[:i] + lst + body[j:] + text[b:]


def set_vital(text, item, kcal):
	"""In vitals.json text, set food.by_id[item] = kcal (insert it at the end of by_id when missing)."""
	import re
	fa, fb = _span(text, '\n\t"food": {')
	a, b = _span(text[fa:fb], '"by_id": {')
	a, b = a + fa, b + fa
	body = text[a:b]
	pat = re.compile(r'(\n\t\t\t"%s": )-?[\d.]+' % re.escape(item))
	if pat.search(body):
		body = pat.sub(lambda m: m.group(1) + str(kcal), body, count=1)
	else:
		close = body.rstrip().rfind("}")
		head = body[:close].rstrip()
		body = head + ',\n\t\t\t"%s": %d\n\t\t' % (item, kcal) + body[close:]
	return text[:a] + body + text[b:]


def vitals_kcal(f, item):
	"""kcal vitals.json gives item now (VitalsRules.food_value: by_id, else the first by_suffix match), as a float."""
	v = f.vitals
	if item in v["by_id"]:
		return float(v["by_id"][item])
	for suf, k in v["by_suffix"].items():
		if item.endswith(suf):
			return float(k)
	return 0.0


def write():
	f = Food()
	path = lambda rel: os.path.join(ROOT, rel)
	dishes_txt = open(path("data/items/dishes.json"), encoding="utf-8").read()
	rec_txt = open(path("data/items/recipes.json"), encoding="utf-8").read()
	# 1. Scale each meal dish's food ingredients so a batch gives meal.batch_kcal (plan 3.5; Dave's 1,000 blueberries
	#    for 4 servings): only up, when the batch is under target / meal.batch_slack; water, salt and herbs stay.
	m = f.meal
	for dish, d in f.dishes.items():
		n = f.item(dish)
		if n.get("how") != "meal" or dish in f.roast_targets:
			continue
		batch = kcal_of(n) * n["gives"]
		target = float(m["batch_kcal"].get(n["station"], m["batch_kcal"]["default"]))
		if batch <= 0 or target / batch <= m["batch_slack"]:  # up only: a big batch gives more or larger servings
			continue
		x = target / batch
		food_kg = sum(f.kg(i) * float(c) for i, c in d["needs"] if i not in m["no_scale"] and kcal_of(f.item(i)) > 0)
		most = float(m["batch_max_kg"].get(n["station"], m["batch_max_kg"]["default"]))
		if food_kg > 0:  # a light food (greens) stops at batch_max_kg of food, not at the kcal target
			x = min(x, max(1.0, most / food_kg))
		if x <= 1.0:
			continue
		own = {"cook_" + dish: 1}
		for way in d.get("also_cook", []):
			own["cook_%s_%s" % (dish, way["station"])] = int(way.get("times", 1))
		prepared = d.get("prepared", "")
		for item, count in d["needs"]:
			if item in m["no_scale"] or kcal_of(f.item(item)) <= 0:
				continue
			new = max(1, int(round(float(count) * x)))
			dishes_txt = set_need(dishes_txt, dish, item, new)
			if prepared:
				if "prep_" + dish in f.recipes:
					rec_txt = set_need(rec_txt, "prep_" + dish, item, new)
				continue
			for rid, times in own.items():
				if rid in f.recipes:
					rec_txt = set_need(rec_txt, rid, item, new * times)
	open(path("data/items/dishes.json"), "w", encoding="utf-8").write(dishes_txt)
	open(path("data/items/recipes.json"), "w", encoding="utf-8").write(rec_txt)
	f = Food()
	# 2. Servings and kcal a serving.
	per_serving = {}
	for dish, d in f.dishes.items():
		n = f.item(dish)
		sv = f.servings(dish)
		if sv:
			gives, k = sv[0], max(1, int(round(sv[1])))
		elif kcal_of(n) > 0:
			gives, k = int(d["gives"]), max(1, int(round(kcal_of(n))))
		else:
			continue
		per_serving[dish] = sv[1] if sv else kcal_of(n)
		import re
		a, b = _span(dishes_txt, '\n\t\t"%s": {' % dish)
		body = re.sub(r'"gives": \d+', '"gives": %d' % gives, dishes_txt[a:b], count=1)
		body = re.sub(r'"kcal": \d+', '"kcal": %d' % k, body, count=1)
		dishes_txt = dishes_txt[:a] + body + dishes_txt[b:]
		prepared = d.get("prepared", "")
		own = {"cook_" + dish: 1}
		for way in d.get("also_cook", []):
			own["cook_%s_%s" % (dish, way["station"])] = int(way.get("times", 1))
		for rid, times in own.items():
			if rid not in f.recipes:
				continue
			rec_txt = set_count(rec_txt, rid, "gives", dish, gives * times)
			if prepared:
				rec_txt = set_count(rec_txt, rid, "needs", prepared, gives * times)
		if prepared and "prep_" + dish in f.recipes:
			rec_txt = set_count(rec_txt, "prep_" + dish, "gives", prepared, gives)
		for how, rid, r in f.makers.get(dish, []):
			if how != "recipe" or rid in own or rid == "prep_" + dish:
				continue
			total, _ = f._sum(r)
			mult = float(f.meal["kcal_mult"]) if f.is_meal(dish, how, r) else 1.0
			rec_txt = set_count(rec_txt, rid, "gives", dish, max(1, int(kcal_of(total) * mult / per_serving[dish] + 0.01)))
	open(path("data/items/dishes.json"), "w", encoding="utf-8").write(dishes_txt)
	open(path("data/items/recipes.json"), "w", encoding="utf-8").write(rec_txt)
	f = Food()  # again, with the new gives
	# 3. A food that several recipes make has one kcal an item (its first recipe, or its roast): every other recipe
	#    gives floor(its batch kcal / that). When that is under 1, the recipe's needs rise until one item is paid for
	#    (dried_mushrooms from morels, boiled_egg from pheasant eggs), so no recipe makes kcal from nothing.
	for item in f.foods():
		if item in f.dishes:
			continue
		ways = [mk for mk in f.makers.get(item, []) if mk[0] == "recipe" and not mk[2].get("also")]
		others = ways if item in f.roast_targets else ways[1:]
		k = kcal_of(f.item(item))
		if k <= 0:
			continue
		for mk in others:
			batch = kcal_of(f.recipe_batch(item, mk))
			if batch <= 0:
				continue
			gives = int(batch / k + 0.01)   # 0.01: a float hair under a whole number
			if gives < 1:
				up = math.ceil(k / batch - 0.01)
				for nid, cnt in mk[2].get("needs", []):
					if f.eat_kcal(nid) > 0 or kcal_of(f.item(nid)) > 0:
						rec_txt = set_need(rec_txt, mk[1], nid, int(cnt) * up)
				gives = int(batch * up / k + 0.01)
			if gives != int(mk[2]["gives"][1]):
				rec_txt = set_count(rec_txt, mk[1], "gives", item, gives)
	open(path("data/items/recipes.json"), "w", encoding="utf-8").write(rec_txt)
	f = Food()
	vit_txt = open(path("data/items/vitals.json"), encoding="utf-8").read()
	written = {}
	for item in f.foods():
		n = f.item(item)
		if n["how"] == "none":
			continue
		kcal = 0 if item in f.nut["raw_feeds_zero"] else max(1, int(round(kcal_of(n))))
		if kcal_of(n) <= 0 and item not in f.nut["raw_feeds_zero"]:
			continue
		vit_txt = set_vital(vit_txt, item, kcal)
		written[item] = kcal
	# A made food at 100 % (a platter of dishes, a preserve) feeds at most what its inputs feed as written: the floor of their
	# whole kcal over its gives, so rounding never makes a kcal (test_serving_platter: a board <= its dishes).
	for item in f.foods():
		n = f.item(item)
		if n["how"] != "made" or item not in f.makers:
			continue
		how, rid, r = f.makers[item][0]
		ins = [written.get(x[0], vitals_kcal(f, x[0])) * float(x[1]) for x in r.get("needs", [])]
		if how == "recipe" and not r.get("also") and all(v > 0 for v in ins):
			kcal = max(1, int(sum(ins) // float(r["gives"][1])))
			if kcal < written.get(item, 1 << 30):
				vit_txt = set_vital(vit_txt, item, kcal)
				written[item] = kcal
	open(path("data/items/vitals.json"), "w", encoding="utf-8").write(vit_txt)
	# A dish row's "kcal" is what the item feeds (vitals.json), after the floor above (test_cooking_loop 1: berry_jam 264 vs 239).
	import re
	dishes_txt = open(path("data/items/dishes.json"), encoding="utf-8").read()
	for dish in f.dishes:
		if dish in written:
			a, b = _span(dishes_txt, '\n\t\t"%s": {' % dish)
			dishes_txt = dishes_txt[:a] + re.sub(r'"kcal": \d+', '"kcal": %d' % written[dish], dishes_txt[a:b], count=1) + dishes_txt[b:]
	open(path("data/items/dishes.json"), "w", encoding="utf-8").write(dishes_txt)
	# 4. cooking.json cooks_need: how many of a raw food one campfire roast takes, so a roast never makes kcal (a radish of
	#    9 kcal into roast_roots of 86 takes 8). Steaks (roast_portion_kg) follow the fish's weight instead. The server reads
	#    it once the server_items patch lands (food/nutrition/cooks_need_server_items.patch).
	#    Rounded up (5 % slack), so a roast never holds more than its raw items x kcal_mult. cooks_give: steaks an
	#    unweighed fish gives (a town cook's cod: 3), rounded down.
	need, give = {}, {}
	for raw, roast in sorted(f.cooks_into.items()):
		rk = kcal_of(f.item(raw)) * float(f.meal["kcal_mult"])
		rt = kcal_of(f.item(roast))
		if rk <= 0 or rt <= 0:
			continue
		if roast in f.nut.get("roast_portion_kg", {}) and int(rk / rt + 0.01) > 1:
			give[raw] = int(rk / rt + 0.01)
			continue
		n = max(1, math.ceil(rt / (rk * 1.05) - 0.01))
		if n > 1:
			need[raw] = n
	cook_txt = open(path("data/items/cooking.json"), encoding="utf-8").read()
	import re
	for key, vals in (("cooks_need", need), ("cooks_give", give)):
		block = '\t"%s": {%s},\n' % (key, ", ".join('"%s": %d' % kv for kv in sorted(vals.items())))
		if '\t"%s": {' % key in cook_txt:
			cook_txt = re.sub(r'\t"%s": \{[^}]*\},\n' % key, lambda _m: block, cook_txt, count=1)
		else:
			cook_txt = cook_txt.replace('\t"cooks_into": {', block + '\t"cooks_into": {', 1)
	open(path("data/items/cooking.json"), "w", encoding="utf-8").write(cook_txt)
	# 5. drying.json need and give, as cooks_need / cooks_give: need raw items give `give` dried items, need rounded up and give
	#    down (5 % slack), so a Drying rack never makes kcal.
	f = Food()
	need, give = {}, {}
	for raw, row in sorted(f.dries.items()):
		rk = vitals_kcal(f, raw)   # the game feeds the written, rounded kcal
		dk = vitals_kcal(f, row["into"])
		if rk <= 0 or dk <= 0:
			continue
		if rk >= dk:
			g = int(rk / dk + 0.01)
			if g > 1:
				give[raw] = g
		else:
			n = max(1, math.ceil(dk / rk - 0.0001))
			if n > 1:
				need[raw] = n
	dry_txt = open(path("data/items/drying.json"), encoding="utf-8").read()
	for key, vals in (("need", need), ("give", give)):
		block = '\t"%s": {%s}' % (key, ", ".join('"%s": %d' % kv for kv in sorted(vals.items())))
		dry_txt = re.sub(r'\t"%s": \{[^}]*\}' % key, lambda _m: block, dry_txt, count=1)
	open(path("data/items/drying.json"), "w", encoding="utf-8").write(dry_txt)


def main(argv):
	ap = argparse.ArgumentParser()
	ap.add_argument("--item", nargs="*")
	ap.add_argument("--csv")
	ap.add_argument("--write", action="store_true")
	a = ap.parse_args(argv)
	if a.write:
		write()
		return 0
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
