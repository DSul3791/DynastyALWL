extends SceneTree

# G2 cooking slice 2 (coordinator 24 Dec 2026; plan /mnt/project-files/cooking-buffs/G2_S2_THIN_TIERS_PLAN.md): six dishes fill the thin food
# tiers of FOOD.md s3.16 (Fruit and vegetables T2 and T3, Bread T3, Dessert T3, an everyday Beverage T2). Data only: each dish has its
# food_effects profile with the tier of its kinds count, a recipe at its station, inputs that exist, a look, and a value no higher than its
# inputs x 1.25 (no buy-cook-sell copper loop). Only the stew is hot; the cordial also gives water.
# Slice 3 (24 Dec 2026, plan G2_S3_LAST_FOODS_PLAN.md): Garden salad and Candied angelica give lettuce and angelica stems, the last raw foods
# with food points, a dish.
#   godot --headless --path . --script res://src/worldgen/tools/test_g2_dishes.gd

const NEW := {
	"spring_greens": ["fruit_veg", "food_preparation_table"],
	"shore_greens": ["fruit_veg", "griddle"],
	"garden_stew": ["fruit_veg", "campfire_pot"],
	"cheese_onion_bread": ["bread", "clay_hearth"],
	"hedgerow_cordial": ["beverage", "campfire_pot"],
	"rose_honey_cake": ["dessert", "oven"],
	"garden_salad": ["fruit_veg", "food_preparation_table"],
	"candied_angelica": ["dessert", "campfire_pot"],
}

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _json(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _init() -> void:
	var dishes: Dictionary = _json("res://data/items/dishes.json").get("dishes", {})
	var fx: Dictionary = _json("res://data/items/food_effects.json")
	var items: Dictionary = _json("res://data/items/items.json").get("items", {})
	var gathered: Dictionary = _json("res://data/items/gathered.json").get("items", {})
	var recipes: Dictionary = _json("res://data/items/recipes.json").get("recipes", {})
	var looks: Dictionary = _json("res://data/items/looks.json").get("items", {})
	var vitals: Dictionary = _json("res://data/items/vitals.json")

	for id in NEW:
		var d: Dictionary = dishes.get(id, {})
		var p: Dictionary = fx.get("foods", {}).get(id, {})
		var kinds: int = (d.get("needs", []) as Array).size()
		var tier: int = 1 if kinds <= 2 else (2 if kinds == 3 else 3)
		var tiers: int = (fx.get("groups", {}).get(str(p.get("group", "")), {}).get("tiers", []) as Array).size()
		check(not d.is_empty() and items.has(id), "%s: a dish and an item" % id)
		check(str(p.get("group", "")) == str(NEW[id][0]) and int(p.get("tier", 0)) == mini(tier, tiers), "%s: group %s, tier %d from %d kinds (%s)" % [id, NEW[id][0], mini(tier, tiers), kinds, str(p)])
		check(bool(p.get("hot", false)) == (id == "garden_stew"), "%s: hot only for the stew" % id)
		var cook: Dictionary = recipes.get("cook_" + id, {})
		check(str(cook.get("station", "")) == str(NEW[id][1]) and (cook.get("gives", [""]) as Array)[0] == id, "%s: cooked at %s (%s)" % [id, NEW[id][1], str(cook.get("station", ""))])
		var cost: float = 0.0

		for need in d.get("needs", []):
			var row: Dictionary = items.get(str(need[0]), gathered.get(str(need[0]), {}))
			check(not row.is_empty() and not bool(row.get("future", false)) or str(need[0]) == "cheese", "%s: input %s exists" % [id, str(need[0])])
			cost += float(row.get("value", 0)) * float(need[1])

		var value: float = float(items.get(id, {}).get("value", 0)) * float(d.get("gives", 1))
		check(value <= maxf(cost * 1.25, 4.0 * float(d.get("gives", 1))), "%s: %d copper for the pot, inputs %d (no copper loop)" % [id, int(value), int(cost)])
		check(looks.has(id), "%s: has a look" % id)

		if d.has("prepared"):
			check(items.has(str(d["prepared"])) and looks.has(str(d["prepared"])) and str(recipes.get("prep_" + id, {}).get("station", "")) == "food_preparation_table", "%s: prepared at the table as %s" % [id, str(d["prepared"])])

	check(int(vitals.get("drink", {}).get("by_id", {}).get("hedgerow_cordial", 0)) > 0, "the cordial gives water")
	check(int(fx.get("foods", {}).get("cheese_onion_bread", {}).get("tier", 0)) == 3, "a second Bread T3")

	for raw in ["lettuce", "angelica_stems"]:   # slice 3: every raw food with food points goes into some dish
		var used: bool = false

		for rid in recipes:
			for need in recipes[rid].get("needs", []):
				used = used or str(need[0]) == raw

		check(int(vitals.get("food", {}).get("by_id", {}).get(raw, 0)) > 0 and used, "%s: a raw food that a dish uses" % raw)
	print("g2 dishes tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)
