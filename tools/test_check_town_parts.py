#!/usr/bin/env python3
"""tools/check_town_parts.py's own test: the real data follows costs and passes; an injected part with no source, a pedlar-only part and a
make part whose only recipe input has no source each fail; a retired recipe is skipped; a plan piece is followed.
  python3 -I tools/test_check_town_parts.py
"""
import copy
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_town_parts as ctp   # noqa: E402

failures = 0


def check(ok, what):
    global failures
    if not ok:
        failures += 1
        print("FAIL", what)


town = {"works": {"shed": {"plan": "res://shed.json"}, "hut": {"bp": "hut"}}, "gather_goods": ["stick"], "make_parts": ["widget"], "fit_later": [],
    "houses": {"works": {"plan": "res://house.json"}}}
bps = {"hut": {"number": 1, "name": "Hut", "cost": [["lumber", 2], ["stick", 3]]},
    "lamp": {"number": 2, "name": "Lamp", "cost": [["widget", 1]]},
    "door": {"number": 3, "name": "Door", "cost": [["nails", 4]]}}
recipes = {"widget_old": {"number": 5, "gives": ["widget", 1], "needs": [["unobtainium", 1]], "retired": True},
    "widget": {"number": 6, "gives": ["widget", 1], "needs": [["stick", 2]]}}
shops = {"durgrim": {"stock": ["nails"]}, "odran": {"stock": ["glass_pane"]}}
plans = {"res://shed.json": {"pieces": [{"bp": 2}, {"bp": 3}]}, "res://house.json": {"pieces": [{"bp": 1}]}}

fails, checked = ctp.audit(town, bps, recipes, shops, lambda res: plans[res])
check(fails == [] and checked == 3, "sourced goods pass; a retired recipe is skipped; the house plan is followed (%s, %d)" % (fails, checked))

b2 = copy.deepcopy(bps)
b2["door"]["cost"].append(["unobtainium", 1])
fails, _ = ctp.audit(town, b2, recipes, shops, lambda res: plans[res])
check(len(fails) == 1 and "shed: unobtainium" in fails[0], "a plan piece's good with no source fails (%s)" % fails)

b3 = copy.deepcopy(bps)
b3["hut"]["cost"].append(["glass_pane", 2])
fails, _ = ctp.audit(town, b3, recipes, shops, lambda res: plans[res])
check(len(fails) == 2 and all("pedlar" in f for f in fails), "a good only the pedlar sells fails (hut and the house) (%s)" % fails)

r4 = copy.deepcopy(recipes)
r4["widget"]["needs"] = [["unobtainium", 1]]
fails, _ = ctp.audit(town, bps, r4, shops, lambda res: plans[res])
check(len(fails) == 1 and "widget" in fails[0] and "unobtainium" in fails[0], "a make part whose input has no source fails (%s)" % fails)

real = ctp.main()
check(real == 0, "the game's own data: every town part has a source")
print("test_check_town_parts: %d failure(s)" % failures)
sys.exit(1 if failures else 0)
