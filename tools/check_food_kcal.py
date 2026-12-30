#!/usr/bin/env python3
"""Food kcal check (FOOD_WHOLE_SYSTEM_PLAN v2.0, slice N1). Report mode: exit 0 unless --strict.

Run from the repo root:  python3 tools/check_food_kcal.py [--strict] [--selftest]
Lists:
  FROM_NOTHING  a food recipe whose current output kcal (vitals.json) is over meal.kcal_mult x its inputs' current kcal
                (x1.05 slack), or whose inputs have 0 kcal now (the fault plan 3.5 removes).
  MEAL_IN_MEAL  a meal recipe with a meal as an input (125 % would compound; plan 3.5).
  NO_ROW        a food the game feeds now that has no nutrition row and no recipe.
  NO_WEIGHT     a food with a nutrition row but no weights.json row (it uses default_kg).
  ROAST_SPREAD  a roast made from several raw foods whose planned kcal differ by more than 25 %.
--strict (slice N2) exits 1 when MEAL_IN_MEAL or NO_ROW lines exist.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gen_food_nutrition import Food, KEYS, kcal_of  # noqa: E402


def selftest():
	f = Food()
	# Plan 3.5 worked example, one stew serving: protein 36 g, fat 9, carbs 11, sugar 8, vitamins 10.8, minerals 10.7.
	got = f.bands({"p": 36, "f": 9, "c": 11, "s": 8, "v": 10.8, "m": 10.7})
	assert got == {"p": 3, "v": 2, "m": 2}, got
	assert kcal_of({"p": 22, "f": 6}) == 142
	# A raw food: kind row x weight. 0.2 kg turnip = 88 kcal.
	assert abs(f.eat_kcal("turnip") - 88.0) < 0.01, f.eat_kcal("turnip")
	# Raw grain feeds 0 (F1), but flour carries its kcal.
	assert f.eat_kcal("wheat") == 0.0 and f.item("flour")["how"] == "made" and kcal_of(f.item("flour")) > 0
	# A made item never takes a suffix row: roast_roots is a meal, dried_berries is made at 100 %.
	assert f.item("roast_roots")["how"] == "meal", f.item("roast_roots")
	assert f.item("dried_berries")["how"] == "made", f.item("dried_berries")
	print("selftest ok")


def main(argv):
	if "--selftest" in argv:
		selftest()
		return 0
	f = Food()
	out = []
	for item in f.foods():
		n = f.item(item)
		now = f.current_kcal(item)
		if n["how"] in ("meal", "made") and now > 0:
			how, rid, r = f.maker[item]
			inputs_now = sum(f.current_kcal(x[0]) * float(x[1]) for x in r.get("needs", []))
			out_now = now * float(r["gives"][1])
			if inputs_now <= 0 or out_now > inputs_now * float(f.meal["kcal_mult"]) * 1.05:
				out.append(("FROM_NOTHING", item, "%s: inputs %.0f kcal now, output %.0f" % (rid, inputs_now, out_now)))
		if n["how"] == "meal" and n.get("meal_inputs"):
			out.append(("MEAL_IN_MEAL", item, "%s uses %s" % (n["src"], ", ".join(n["meal_inputs"]))))
		if n["how"] == "none" and now > 0:
			out.append(("NO_ROW", item, "feeds %.0f kcal now" % now))
	for item, n in sorted(f.memo.items()):  # every raw food reached, inputs included
		if n["how"] == "raw" and item not in f.nut["per_item"] and not f.has_kg(item) and f.kind(item) != "none":
			out.append(("NO_WEIGHT", item, "uses default_kg %.3f" % f.kg(item)))
	by_roast = {}
	for raw, roast in f.cooks_into.items():
		by_roast.setdefault(roast, []).append(raw)
	for roast, raws in sorted(by_roast.items()):
		if len(raws) < 2:
			continue
		ks = [(kcal_of(f.item(x)) * float(f.meal["kcal_mult"]), x) for x in raws]
		lo, hi = min(ks), max(ks)
		if lo[0] > 0 and hi[0] > lo[0] * 1.25:
			out.append(("ROAST_SPREAD", roast, "%.0f (%s) to %.0f (%s) kcal" % (lo[0], lo[1], hi[0], hi[1])))
	for tag, item, why in sorted(out):
		print("%s\t%s\t%s" % (tag, item, why))
	counts = {}
	for tag, _, _ in out:
		counts[tag] = counts.get(tag, 0) + 1
	print("total: " + (", ".join("%s %d" % kv for kv in sorted(counts.items())) or "none"))
	if "--strict" in argv and (counts.get("MEAL_IN_MEAL") or counts.get("NO_ROW")):
		return 1
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
