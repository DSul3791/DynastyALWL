extends SceneTree

# A dish for each fruit (QA #202; plan FRUIT_RECIPES_PLAN.md, coordinator picks 1 Jan 2027): every fruit is an ingredient of some recipe other than
# Fruit juice (the Drying rack is not a recipe); any pear stews; damsons make plum jam; sweet or sour cherries make Cherry pie and Cherry
# preserve; Sloe jelly sets sloes with apples; a sour cherry is one cherry (5 g, 3 kcal, sold by the bowl of 20), so a tree's picking is not
# fifty times the food it was.
#   godot --headless --path . --script res://src/worldgen/tools/test_fruit_dishes.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const RecipeTableScript := preload("res://src/shared/recipe_table.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")

var failures: int = 0
var table
var recipes


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func pack_of(items: Dictionary):
	var inv = InventoryScript.pack(table)

	for id in items:
		inv.add(table.number_of(str(id)), int(items[id]))

	return inv


func recipe_number(id: String) -> int:
	for n in recipes.numbers():
		if str(recipes.recipe(int(n)).get("id", "")) == id:
			return int(n)

	return -1


func can_make(id: String, items: Dictionary) -> bool:
	var n: int = recipe_number(id)
	return n > 0 and recipes.can_make(n, pack_of(items))


func _init() -> void:
	table = ItemTableScript.load_default()
	recipes = RecipeTableScript.load_default(table)
	var fruit: Array = json("res://data/items/wood_species.json")["ingredient_groups"]["fruit"]

	# 1. Every fruit is used by a recipe other than Fruit juice.
	for f in fruit:
		var used_in: String = ""
		var inv = pack_of({f: 1000})

		for n in recipes.numbers():
			var r: Dictionary = recipes.recipe(int(n))

			if str(r.get("id", "")) == "fruit_juice":
				continue

			for need in r["needs"]:
				if inv.has_fill(int(need[0]), int(need[1])):
					used_in = str(r.get("id", ""))
					break

			if used_in != "":
				break

		check(used_in != "", "%s goes into a dish (%s)" % [f, used_in])

	# 2. The widened recipes and the new dishes.
	for pear in ["pear_summer", "pear_autumn", "pear_winter", "wild_pears"]:
		check(can_make("cook_stewed_pears", {pear: 4, "honey": 2}), "Stewed pears from 4 %s" % pear)

	check(can_make("cook_plum_jam", {"damsons": 3, "honey": 1}) and can_make("cook_plum_jam", {"plums": 3, "honey": 1}), "Plum jam from plums or damsons")
	check(can_make("cook_preserved_damsons", {"damsons": 3, "honey": 1}) and not can_make("cook_preserved_damsons", {"plums": 3, "honey": 1}), "Preserved damsons still need damsons")

	for cherry in ["cherries", "sour_cherries"]:
		check(can_make("cook_cherry_pie", {cherry: 60, "flour": 1, "animal_fat": 1}), "Cherry pie from 60 %s" % cherry)
		check(can_make("cook_cherry_preserve", {cherry: 60, "honey": 1}), "Cherry preserve from 60 %s" % cherry)

	check(not can_make("cook_cherry_pie", {"cherries": 59, "flour": 1, "animal_fat": 1}), "59 cherries are not enough")
	check(can_make("cook_sloe_jelly", {"sloes": 60, "crab_apples": 2, "honey": 1}) and not can_make("cook_sloe_jelly", {"sloes": 60, "honey": 1}), "Sloe jelly needs apples to set")
	check(not can_make("cook_cherry_pie", {"plums": 60, "flour": 1, "animal_fat": 1}), "plums do not make Cherry pie")

	var looks: Dictionary = json("res://data/items/looks.json")["items"]
	var food: Dictionary = json("res://data/items/vitals.json")["food"]["by_id"]
	var shelf: Dictionary = json("res://data/items/spoilage.json")["by_id"]

	for id in ["cherry_pie", "cherry_preserve", "sloe_jelly"]:
		check(table.number_of(id) > 0 and looks.has(id) and int(food.get(id, 0)) > 0 and int(shelf.get(id, 0)) > 0, "%s is item %d with a look, kcal %d, shelf %d h" % [id, table.number_of(id), int(food.get(id, 0)), int(shelf.get(id, 0))])

	# 3. A sour cherry is one cherry.
	var weights: Dictionary = json("res://data/items/weights.json")["by_id"]
	var tree: Dictionary = json("res://data/items/drops.json")["fruit_tree"]["sour_cherry"]   # what a pick and a town gatherer read (server_items fruit_tree)
	check(is_equal_approx(float(weights["sour_cherries"]), 0.005) and int(food["sour_cherries"]) == 3, "a sour cherry weighs 5 g and feeds 3 kcal (%.3f kg, %d)" % [float(weights["sour_cherries"]), int(food["sour_cherries"])])
	var low: int = int(tree["max"][0]) * int(food["sour_cherries"])
	var high: int = int(tree["max"][1]) * int(food["sour_cherries"])
	check(low >= 1400 and high <= 3800, "a sour cherry tree holds about the food it did (%d to %d kcal; was 30-70 x 52 = 1560 to 3640)" % [low, high])
	check(int(tree["per_pick"]) * float(weights["sour_cherries"]) >= 0.4, "a press picks about half a kilo, as before (%d cherries)" % int(tree["per_pick"]))
	var cherry_row: Dictionary = json("res://data/items/items.json")["items"].get("sour_cherries", {})
	check(int(cherry_row.get("sell_lot", 1)) == 20, "sour cherries sell by the bowl of 20, as cherries")

	print("test_fruit_dishes: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
