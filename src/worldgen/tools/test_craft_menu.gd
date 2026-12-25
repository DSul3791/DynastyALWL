extends SceneTree

# Craft menu categories and search (Dave 25 Oct): every recipe has one of the category tabs, search filters by name as you type,
# a tab shows only its recipes, All shows every recipe, and no recipe number or name changed.
#   godot --headless --path . --script res://src/worldgen/tools/test_craft_menu.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const RecipeFilter := preload("res://src/client/recipe_filter.gd")
const CraftStock := preload("res://src/shared/craft_stock.gd")
const HammerBlueprints := preload("res://src/client/hammer_blueprints.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var table = ItemTableScript.load_default()
	var recipes = load("res://src/shared/recipe_table.gd").load_default(table)
	var all: Array = []

	for number in recipes.numbers():
		all.append(recipes.recipe(number))

	check(all.size() >= 100, "the recipe list is whole (%d recipes)" % all.size())
	var unsorted: int = all.filter(func(r): return not RecipeFilter.CATEGORIES.has(str(r["category"]))).size()
	check(unsorted == 0, "every recipe has a category tab (%d without)" % unsorted)
	check(all.filter(func(r): return RecipeFilter.shown(r, "", "")).size() == all.size(), "All with no text shows every recipe")

	var tw: Array = all.filter(func(r): return RecipeFilter.shown(r, "", "tw"))
	check(tw.any(func(r): return str(r["name"]) == "Twine"), "typing 'tw' shows Twine")
	check(tw.all(func(r): return str(r["name"]).to_lower().contains("tw")), "typing 'tw' shows only names with tw")
	check(RecipeFilter.shown(recipes.recipe(1), "", "  TWINE "), "search ignores case and spaces")
	check(not RecipeFilter.shown(recipes.recipe(1), "", "axe"), "typing 'axe' hides Twine")
	check(RecipeFilter.shown(recipes.recipe(2), "Tools", "axe") and RecipeFilter.shown(recipes.recipe(2), "Weapons", "axe"), "a search looks in every tab, whichever is chosen (Dave 19 Nov 2026)")

	for category in RecipeFilter.CATEGORIES:
		var inside: Array = all.filter(func(r): return RecipeFilter.shown(r, category, ""))
		check(not inside.is_empty(), "the %s tab is not empty" % category)
		check(inside.all(func(r): return str(r["category"]) == category), "the %s tab shows only %s" % [category, category])

	var carpenters: Array = all.filter(func(r): return str(r["category"]) == "Carpenter's").map(func(r): return str(r["id"]))
	carpenters.sort()
	check(carpenters == ["hardwood_board_by_hand", "lumber_by_hand", "saw_blocks"], "the Carpenter's tab lists what a saw makes by hand: Wooden block, Planks, Hardwood boards (%s; Dave 17 Nov 2026)" % str(carpenters))
	var saw_n: int = table.number_of("saw")
	check(all.all(func(r): return CraftStock.hand_tools(r, table).has(saw_n) == (str(r["category"]) == "Carpenter's")), "every sawing recipe, and only those, is in Carpenter's and needs a saw in hand")
	var kept_by: Callable = func(id: String) -> Array: return all.filter(func(r): return not bool(r.get("retired", false)) and (r["keeps"] as Array).any(func(k): return int(k[0]) == table.number_of(id)))
	check(not kept_by.call("sewing_needle").is_empty() and kept_by.call("sewing_needle").all(func(r): return CraftStock.hand_tools(r, table).size() == 1), "a needle recipe needs the needle in hand (Dave 17 Nov 2026: a tool it requires must be in your hand)")
	check(not kept_by.call("knife").is_empty() and kept_by.call("knife").all(func(r): return CraftStock.hand_words(r, table) == table.cost_sentence(table.number_of("knife" if int(r.get("hand_keep", -1)) < 0 else "copper_chisel"))), "a knife recipe needs any knife in hand (the bowl and platter: their chisel, Dave 18 Nov 2026)")
	check(kept_by.call("clay_griddle").is_empty() and kept_by.call("iron_cauldron").is_empty() and kept_by.call("stone").all(func(r): return CraftStock.hand_tools(r, table).is_empty()), "no recipe keeps cookware (Dave 17 Nov 2026: cooking stations) and a kept Stone is not held (W-32)")
	check(all.all(func(r): return CraftStock.hand_tools(r, table).size() <= 1), "no recipe keeps two tools for the one hand")
	check(all.filter(func(r): return str(r["category"]) == "Carpenter's").all(func(r): return bool(r.get("sawbuck", false))), "a Sawbuck speeds every Carpenter's recipe (W-33)")
	check(str(recipes.recipe(2)["category"]) == "Tools" and str(recipes.recipe(1)["category"]) == "Materials", "axe is Tools, twine Materials")
	check(recipes.recipe(165).is_empty() and recipes.recipe(1)["id"] == "twine" and recipes.recipe(170)["id"] == "wooden_bow" and recipes.recipe(9999).is_empty(), "no recipe number or name moved")
	_build_rows(table)
	print("craft menu tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# The inventory Make list lists what the hammer and the knife make too (Dave 24 Dec 2026; recipe_list.gd build rows): the book holds both tools'
# rows, every live blueprint group maps to a recipe tab, and a search finds a knife row by name.
func _build_rows(table) -> void:
	var builds = HammerBlueprints.new()
	builds.setup(table, null, null, "")
	var book: Array = builds.book()
	var hammer: Array = book.filter(func(row): return str(row["tool"]) == "hammer")
	var knife: Array = book.filter(func(row): return str(row["tool"]) == "knife").map(func(row): return str(row["id"]))
	knife.sort()
	check(hammer.size() > 100, "the book holds the hammer's blueprints (%d)" % hammer.size())
	check(knife.has("tool_rack") and knife.has("wicker_basket") and knife.has("wooden_shelf") and not hammer.any(func(row): return knife.has(str(row["id"]))), "the book holds the knife's blueprints, Tool rack, Wicker basket and Shelf among them, apart from the hammer's (%s)" % str(knife))
	var no_tab: Array = book.filter(func(row): return RecipeFilter.build_tab(str(row["category"])) == "" or not RecipeFilter.CATEGORIES.has(RecipeFilter.build_tab(str(row["category"])))).map(func(row): return str(row["category"]))
	check(no_tab.is_empty(), "every blueprint group shows under a recipe tab (%s without)" % str(no_tab))
	check(RecipeFilter.build_tab("Walls and doors") == "Shelter and building" and RecipeFilter.build_tab("Furniture") == "Containers and furniture" and RecipeFilter.build_tab("Workshops and stations") == "Workshops and stations", "walls go under Shelter and building, furniture under Containers and furniture, stations under Workshops and stations")
	check(RecipeFilter.build_tab("No such group") == "", "an unknown group maps to no tab")
	check(book.all(func(row): return not bool(row.get("retired", false)) and bool(row.get("known", true))), "no retired or unknown blueprint is in the book")
	var shelf: Array = book.filter(func(row): return RecipeFilter.matches("%s %s" % [row["shown_name"], row["name"]], "shelf"))
	check(shelf.any(func(row): return str(row["id"]) == "wooden_shelf"), "typing 'shelf' finds the knife's Shelf")
	var sturdy: Array = book.filter(func(row): return str(row["name"]).begins_with("Sturdy - Wall"))
	check(not sturdy.is_empty() and RecipeFilter.matches("%s %s" % [sturdy[0]["shown_name"], sturdy[0]["name"]], "wall sturdy"), "a search matches the build screen's name (Wall - Sturdy) as well as the catalog name")
