#!/usr/bin/env python3
"""Food kcal check (FOOD_WHOLE_SYSTEM_PLAN v2.0, slice N1). Report mode: exit 0 unless --strict.

Run from the repo root:  python3 tools/check_food_kcal.py [--strict] [--selftest]
Lists:
  FROM_NOTHING  a food recipe whose output kcal in vitals.json is over meal.kcal_mult x its inputs' kcal by the plan
                (x1.05 slack + 1 kcal for the 1 kcal floor), or whose inputs give 0 (the fault plan 3.5 removes).
  MEAL_IN_MEAL  a meal recipe with a meal as an input (125 % would compound; plan 3.5).
  NO_ROW        a food the game feeds now that has no nutrition row and no recipe.
  ZERO_KCAL     a food the game feeds now that comes to 0 kcal by the plan (its recipe inputs give nothing), except
                raw_feeds_zero grain.
  NO_ROW_INPUT  an ingredient (at any depth of a food's first live recipe) with no row, group or recipe; mark a
                non-food ingredient "none" in nutrition.json by_id.
  NO_WEIGHT     a food with a nutrition row but no weights.json row (it uses default_kg).
  ROAST_SPREAD  a roast made from several raw foods whose planned kcal differ by more than 25 %.
Every live recipe that gives a food is checked, not only the first. A campfire roast takes cooking.json cooks_need raw
items and gives cooks_give roasts (an unweighed fish's steaks). --strict exits 1 when MEAL_IN_MEAL, NO_ROW, NO_ROW_INPUT
or FROM_NOTHING lines exist.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gen_food_nutrition import Food, kcal_of, load  # noqa: E402


def selftest():
	f = Food()
	# Plan 3.5 worked example, one stew serving: protein 36 g, fat 9, carbs 11, sugar 8, vitamins 10.8, minerals 10.7.
	got = f.bands({"p": 36, "f": 9, "c": 11, "s": 8, "v": 10.8, "m": 10.7})
	assert got == {"p": 3, "v": 2, "m": 2}, got
	assert kcal_of({"p": 22, "f": 6}) == 142
	# A raw food: kind row x weight. 0.2 kg turnip = 88 kcal.
	assert abs(f.eat_kcal("turnip") - 88.0) < 0.01, f.eat_kcal("turnip")
	# Weight as the game counts it: a weights.json by_suffix row (burdock_roots: "roots" 0.25 kg).
	assert f.kg("burdock_roots") == 0.25, f.kg("burdock_roots")
	# Raw grain feeds 0 (F1), but flour carries its kcal.
	assert f.eat_kcal("wheat") == 0.0 and f.item("flour")["how"] == "made" and kcal_of(f.item("flour")) > 0
	# A made item never takes a suffix row: roast_roots is a meal, dried_berries is made at 100 %.
	assert f.item("roast_roots")["how"] == "meal", f.item("roast_roots")
	assert f.item("dried_berries")["how"] == "made", f.item("dried_berries")
	# A roast: 125 % of p and f, v and m not scaled (raw_meat 0.5 kg: p 110, v 15).
	rm = f.item("roast_meat")
	assert abs(rm["p"] - 137.5) < 0.01 and abs(rm["v"] - 15.0) < 0.01, rm
	# A nut roast made by a recipe counts as a roast; jam keeps 100 %.
	assert f.item("hazelnuts_roasted")["how"] == "meal", f.item("hazelnuts_roasted")
	assert f.item("blueberry_jam")["how"] == "made", f.item("blueberry_jam")
	# Ingredient groups are the mean of their members: "berries" weighs as real berries, "herbs" and "fish" feed.
	assert 0 < kcal_of(f.item("berries")) < 5 and kcal_of(f.item("fish")) > 0 and f.item("herbs")["how"] == "group"
	# An "also" by-product gets its share: blueberry pulp has the berries' sugar, seeds + pulp = the berries.
	pulp, seed = f.item("blueberry_pulp"), f.item("blueberry_seed")
	berries = kcal_of(f.item("blueberries")) * 30
	assert pulp["s"] > 0 and abs(kcal_of(pulp) * 4 + kcal_of(seed) * 40 - berries) < 0.01, (pulp, seed, berries)
	# Station gate: a dish at a non-meal station keeps 100 %; the same dish at a meal station is a meal.
	assert not f.is_meal("berry_compote", "recipe", {"station": "drying_rack"})
	assert f.is_meal("berry_compote", "recipe", {"station": "campfire_pot"})
	# A beehive by-product keeps its own row: honeycomb is honey, not 0 from the hive.
	assert kcal_of(f.item("honeycomb")) > 0, f.item("honeycomb")
	# Servings stay in the station range: a campfire_pot dish has 4 to 8.
	sv = f.servings("berry_compote")
	assert sv and 4 <= sv[0] <= 8, sv
	# A fish steak is one 400 g portion of its leanest fish's kind: roast_fish_large (carp, cod, pike: lean) = 425 kcal.
	assert abs(kcal_of(f.item("roast_fish_large")) - 0.4 * 10 * 85 * 1.25) < 0.01, f.item("roast_fish_large")
	# The checks find an injected fault: a meal made from a meal, and a fed food with no row.
	f2 = Food()
	f2.dishes["test_meal_pie"] = {}
	f2.makers["test_meal_pie"] = [("recipe", "test_pie", {"needs": [["roast_meat", 1]], "gives": ["test_meal_pie", 1], "station": "oven"})]
	f2.vitals["by_id"]["test_mystery"] = 50
	f2.vitals["by_id"]["test_empty_dish"] = 50
	f2.makers["test_empty_dish"] = [("recipe", "test_empty", {"needs": [["water", 1]], "gives": ["test_empty_dish", 1], "station": "oven"})]
	f2.groups["test_group"] = ["test_group_member"]
	f2.makers["test_meal_pie"][0][2]["needs"].append(["test_group", 1])
	f2.makers["test_meal_pie"][0][2]["needs"].append(["test_unknown_seed", 1])
	tags = {t for t, _, _ in run(f2)}
	assert {"MEAL_IN_MEAL", "NO_ROW", "NO_ROW_INPUT", "ZERO_KCAL"} <= tags, tags
	assert ("NO_ROW_INPUT", "test_group_member", "in group test_group") in run(f2)
	real = run(Food())
	assert not [x for x in real if x[0] == "FROM_NOTHING"], [x for x in real if x[0] == "FROM_NOTHING"][:3]
	cook = load("data/items/cooking.json")
	assert cook["cooks_need"]["radish"] >= 8 and cook["cooks_give"]["cod"] >= 2, "cooks_need / cooks_give written"
	print("selftest ok")


def run(f):
	"""The check lines (tag, item, why) for one Food."""
	out = []
	cooking = load("data/items/cooking.json")
	for item in f.foods():
		n = f.item(item)
		now = f.current_kcal(item)
		for how, rid, r in f.makers.get(item, []) if n["how"] in ("meal", "made") else []:
			if how == "also":
				continue
			if now > 0:
				src = cooking.get("cooks_need", {}), cooking.get("cooks_give", {})
				if how == "dry":  # the Drying rack: drying.json need / give
					src = f.drying.get("need", {}), f.drying.get("give", {})
				need = int(src[0].get(rid, 1)) if how in ("roast", "dry") else 1
				give = int(src[1].get(rid, 1)) if how in ("roast", "dry") else 1
				inputs = sum((f.current_kcal(x[0]) if how == "dry" else kcal_of(f.item(x[0]))) * float(x[1]) * need for x in r.get("needs", []))   # the rack: what the game feeds (rounded, at least 1)
				out_now = now * float(r["gives"][1]) * give
				slack = 1.0 if how == "dry" else float(f.meal["kcal_mult"]) * 1.05   # a Drying rack keeps kcal, no meal rule
				if inputs <= 0 or out_now > inputs * slack + (0.0 if how == "dry" else 1.0):
					out.append(("FROM_NOTHING", item, "%s: inputs %.0f kcal by the plan, output %.0f in vitals.json" % (rid, inputs, out_now)))
			if f.is_meal(item, how, r):
				meals = [x[0] for x in r.get("needs", []) if f.item(x[0]).get("how") == "meal"]
				if meals:
					out.append(("MEAL_IN_MEAL", item, "%s uses %s" % (rid, ", ".join(meals))))
		if n["how"] == "none" and now > 0:
			out.append(("NO_ROW", item, "feeds %.0f kcal now" % now))
		elif now > 0 and kcal_of(n) <= 0 and item not in f.nut["raw_feeds_zero"]:
			out.append(("ZERO_KCAL", item, "feeds %.0f kcal now, 0 by the plan (%s)" % (now, n.get("src", ""))))
	seen, todo = set(), list(f.foods())
	while todo:
		item = todo.pop()
		if item in seen:
			continue
		seen.add(item)
		if item in f.groups and item not in f.nut["by_id"]:
			for mem in f.groups[item]:
				todo.append(mem)
				if f.item(mem)["how"] == "none" and f.kind(mem) is None:
					out.append(("NO_ROW_INPUT", mem, "in group %s" % item))
			continue
		for _, rid, r in f.makers.get(item, [])[:1]:
			for need in r.get("needs", []):
				todo.append(need[0])
				if f.item(need[0])["how"] == "none" and f.kind(need[0]) is None:
					out.append(("NO_ROW_INPUT", need[0], "in %s" % rid))
	for item, n in sorted(f.memo.items()):  # every raw food reached, inputs included
		if n["how"] == "raw" and item not in f.nut["per_item"] and not f.has_kg(item) and f.kind(item) != "none":
			out.append(("NO_WEIGHT", item, "uses default_kg %.3f" % f.kg(item)))
	by_roast = {}
	for raw, roast in f.cooks_into.items():
		by_roast.setdefault(roast, []).append(raw)
	for roast, raws in sorted(by_roast.items()):
		if len(raws) < 2 or roast in f.nut.get("roast_portion_kg", {}):
			continue
		ks = [(kcal_of(f.item(x)) * float(f.meal["kcal_mult"]), x) for x in raws]
		lo, hi = min(ks), max(ks)
		if lo[0] > 0 and hi[0] > lo[0] * 1.25:
			out.append(("ROAST_SPREAD", roast, "%.0f (%s) to %.0f (%s) kcal" % (lo[0], lo[1], hi[0], hi[1])))
	return out


def main(argv):
	if "--selftest" in argv:
		selftest()
		return 0
	out = run(Food())
	for tag, item, why in sorted(out):
		print("%s\t%s\t%s" % (tag, item, why))
	counts = {}
	for tag, _, _ in out:
		counts[tag] = counts.get(tag, 0) + 1
	print("total: " + (", ".join("%s %d" % kv for kv in sorted(counts.items())) or "none"))
	if "--strict" in argv and (counts.get("MEAL_IN_MEAL") or counts.get("NO_ROW") or counts.get("NO_ROW_INPUT") or counts.get("FROM_NOTHING")):
		return 1
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
